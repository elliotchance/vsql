module vsql

import time

// ISO/IEC 9075-2:2023, 11.32, <view definition>
//
// This file contains CREATE VIEW.
//
// ISO/IEC 9075-1:2023, 4.8.6, View definitions
//
// The file has the text of the <query expression> of a view. vsql plans the
// query again each time that it reads the view, as a derived table with the
// name of the view (General Rules, 2.b.iii, see create_view_plan). vsql
// resolves the names in the query in the schema of the view, when it creates
// the view and when it reads the view. Thus, a view means the same thing for
// all current schemas.
//
// CREATE VIEW sets the columns of a view, and they do not change. If an ALTER
// TABLE adds columns to a table that the query reads with *, the view does not
// get them. A statement can change a view that is simply updatable (see
// updatable_view). Without CASCADE, you cannot drop the tables, views and
// columns that the view uses (see ViewUsage). CASCADE also drops the view (see
// dependent_views).

const view_file_format_version = u16(5)

// ViewDefinition is a CREATE VIEW. text is its <query expression> as the SQL
// has it. The file has this text (see View.bytes).
struct ViewDefinition {
	table_name   Identifier
	columns      []Identifier
	query        QueryExpression
	text         string
	check_option string
	// is_temporary is a CREATE TEMPORARY VIEW (V123-01), see
	// v103_temporary_objects.v.
	is_temporary bool
}

// View is a view that CREATE VIEW created.
struct View {
	name    Identifier
	columns []string
	// query is the text of the <query expression>, as it was written.
	query string
	// check_option is "CASCADED" or "LOCAL" for WITH CHECK OPTION, or empty
	// without WITH CHECK OPTION (see check_view_option).
	//
	// ISO/IEC 9075-2:2023, 11.32, <view definition>, General Rules, 1.g
	check_option string
	tid          u64
}

fn (stmt ViewDefinition) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	if stmt.is_temporary {
		conn.open_temporary_write_connection()!
		defer {
			conn.release_temporary_write_connection()
		}

		stmt.create(mut conn)!
		// The other connections must know the name before this connection
		// unlocks the file.
		conn.publish_temporary_names()!
	} else {
		conn.open_write_connection()!
		defer {
			conn.release_write_connection()
		}

		stmt.create(mut conn)!
	}

	return new_result_msg('CREATE VIEW 1', elapsed_parse, t.elapsed())
}

// create creates the view. The caller must have the write connection open. For a
// temporary view, it can be open_temporary_write_connection.
fn (stmt ViewDefinition) create(mut conn Connection) ! {
	name := conn.new_object_name(stmt.table_name, stmt.is_temporary)!
	mut catalog := conn.catalog_for(name)

	// A view has the same names as tables.
	//
	// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 4
	if conn.has_table(name)! {
		return sqlstate_42p07_table(name) // duplicate table
	}
	conn.check_name_of_other_connections([`T`, `W`], name)!

	// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 2
	for token in tokenize(stmt.text)! {
		if token.token == token_operator_question_mark {
			return sqlstate_42601("a view can't contain a parameter")
		}
	}

	// A top-level ORDER BY, OFFSET and FETCH FIRST (F852, F864 and F859) are
	// planned like they are in a derived table.
	//
	// ISO/IEC 9075-2:2023, 11.32, <view definition>, Conformance Rules, 6 to 8
	subplan := conn.plan(view_query_plan(mut conn, name, stmt.query, map[string]Value{})!)
	query_columns := subplan.columns()

	// A view column list is needed for a column with an implementation-dependent
	// name (such as COL1), or two columns with the same name.
	//
	// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 14 and 24.a
	mut columns := []string{}
	if stmt.columns.len > 0 {
		if stmt.columns.len != query_columns.len {
			return sqlstate_42601('view ${name} has ${stmt.columns.len} columns, but its query has ${query_columns.len}')
		}
		columns = stmt.columns.map(it.sub_entity_name)
	} else {
		for i, column in query_columns {
			if column.unnamed {
				return sqlstate_42601('column ${i + 1} of the query needs a name, or a view column list is needed')
			}
			columns << column.name.sub_entity_name
		}
	}
	for i, column in columns {
		if column in columns[..i] {
			return sqlstate_42601('column ${column} is specified more than once')
		}
	}

	view := View{
		name:         Identifier{
			schema_name: name.schema_name
			entity_name: name.entity_name
		}
		columns:      columns
		query:        stmt.text
		check_option: stmt.check_option
	}

	// A view with CHECK OPTION must be updatable, because vsql does the check
	// when a statement changes the view. Without T111, a statement can change
	// only a simply updatable view. LOCAL needs this. A simply updatable view
	// is also effectively updatable, which CASCADED needs.
	//
	// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 17 and 18
	if stmt.check_option != '' {
		conn.updatable_view(view, name.catalog_name, map[string]Value{})!
		conn.check_view_deterministic(view, name)!
	}

	// ISO/IEC 9075-2:2023, 11.32, <view definition>, General Rules, 1
	catalog.storage.create_view(name, view)!
}

fn (stmt ViewDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE VIEW')
}

// check_view_deterministic returns an error if the query of a view with CHECK
// OPTION has a potential source of non-determinism (also in a view that it
// reads). Thus, a row that is visible through the view at the check stays
// visible through it later. With LOCAL, the view in its FROM (its leaf
// underlying table) can be non-deterministic, but not a view in a subquery.
// vsql plans a subquery (and compiles its expressions) when it collects the
// tables that the subquery reads.
//
// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 20
// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.p
fn (mut conn Connection) check_view_deterministic(view View, name Identifier) ! {
	nondeterministic_not_allowed := conn.nondeterministic_not_allowed
	nondeterministic_leaf_allowed := conn.nondeterministic_leaf_allowed
	conn.nondeterministic_not_allowed = 'a view with CHECK OPTION'
	conn.nondeterministic_leaf_allowed = view.check_option == 'LOCAL'
	defer {
		conn.nondeterministic_not_allowed = nondeterministic_not_allowed
		conn.nondeterministic_leaf_allowed = nondeterministic_leaf_allowed
	}

	query := view.query_expression()!
	view_query_plan(mut conn, name, query, map[string]Value{})!

	scope := conn.enter_view(name)
	defer {
		conn.leave_view(scope)
	}
	if query.body is QuerySpecification {
		conn.tables_of_subqueries(query.body, map[string]Value{})!
	}
}

// view_query_plan plans the query of the view called name. vsql resolves its
// names in the schema of the view when it plans the query, and when it
// executes the query (see Plan.execute).
fn view_query_plan(mut conn Connection, name Identifier, query QueryExpression, params map[string]Value) !PlanId {
	scope := conn.enter_view(name)
	defer {
		conn.leave_view(scope)
	}

	mut plan := conn.plan(create_query_expression_plan(query, params, mut conn, Correlation{})!)
	plan.view = PlanView{name, conn}

	return plan.id
}

// view_query_plan_without_usage is view_query_plan for a query that reads the
// view. The objects that the query of the view uses are not objects that the
// query that reads the view uses (see Connection.view_usage).
fn view_query_plan_without_usage(mut conn Connection, name Identifier, query QueryExpression, params map[string]Value) !PlanId {
	usage := conn.view_usage
	conn.view_usage = unsafe { nil }
	defer {
		conn.view_usage = usage
	}

	return view_query_plan(mut conn, name, query, params)!
}

// ViewScope is how the connection resolved names before it started on the query
// of a view (see enter_view).
struct ViewScope {
	catalog                string
	schema                 string
	next_value_not_allowed string
	in_derived_table       bool
	in_saved_definition    bool
}

// enter_view resolves the names that follow in the schema of the view called
// name, until leave_view.
fn (mut conn Connection) enter_view(name Identifier) ViewScope {
	return conn.enter_routine(name, 'a view', true)
}

// enter_routine resolves the names that follow in the schema of the routine
// called name, until leave_view. kind is the routine in an error (such as "a
// view"), and in_derived_table is Connection.in_derived_table (the query of a
// view is like a derived table, but the body of a procedure is a statement).
fn (mut conn Connection) enter_routine(name Identifier, kind string, in_derived_table bool) ViewScope {
	scope := ViewScope{conn.current_catalog, conn.current_schema, conn.next_value_not_allowed, conn.in_derived_table, conn.in_saved_definition}
	conn.current_catalog = if name.catalog_name != '' {
		permanent_catalog_name(name.catalog_name)
	} else {
		scope.catalog
	}
	conn.current_schema = name.schema_name
	conn.next_value_not_allowed = kind
	conn.in_derived_table = in_derived_table
	conn.in_saved_definition = !name.is_temporary()

	return scope
}

fn (mut conn Connection) leave_view(scope ViewScope) {
	conn.current_catalog = scope.catalog
	conn.current_schema = scope.schema
	conn.next_value_not_allowed = scope.next_value_not_allowed
	conn.in_derived_table = scope.in_derived_table
	conn.in_saved_definition = scope.in_saved_definition
}

// view_table returns a view as a virtual table, for the INFORMATION_SCHEMA. The
// types of its columns are the types of the columns of its query (ISO/IEC
// 9075-11:2006, 6.20, COLUMNS base table, Description, 1.b). These types can
// change when the tables that it reads change. A view that vsql cannot read
// (for example, a table that it reads was dropped) has no columns.
fn view_table(mut conn Connection, catalog_name string, view View) Table {
	name := Identifier{
		...view.name
		catalog_name: catalog_name
	}
	mut columns := []Column{}
	// The query was parsed when the view was created, so it always can be.
	if query := view.query_expression() {
		if plan_id := view_query_plan(mut conn, name, query, map[string]Value{}) {
			query_columns := conn.plan(plan_id).columns()
			if query_columns.len >= view.columns.len {
				for i, column in view.columns {
					columns << Column{
						...query_columns[i]
						name: Identifier{
							...name
							sub_entity_name: column
						}
					}
				}
			}
		}
	}

	_ := conn.updatable_view(view, catalog_name, map[string]Value{}) or {
		return Table{
			name:       name
			columns:    columns
			is_virtual: true
		}
	}

	return Table{
		name:       name
		columns:    columns
		is_virtual: true
		updatable:  true
	}
}

// find_view returns the view that a table name refers to, if it is one, and the
// name of its catalog.
fn (mut conn Connection) find_view(identifier Identifier) ?(View, string) {
	name := conn.temporary_relation(identifier) or {
		conn.resolve_schema_identifier(identifier) or { return none }
	}
	catalog := conn.catalogs[name.catalog_name] or { return none }
	// A view that vsql cannot read is not found. The statement then fails when
	// it reads the table of the same name.
	view, found := catalog.storage.find_view(name.storage_id()) or { View{}, false }
	if !found {
		return none
	}

	return view, name.catalog_name
}

// create_view_plan reads the rows of a view (the table primary is the name of
// the view), as a derived table with the name of the view, or its correlation
// name. A derived column list renames the columns of the view.
//
// ISO/IEC 9075-2:2023, 11.32, <view definition>, General Rules, 2.b.iii
fn create_view_plan(body QuerySpecification, from_clause TablePrimary, view View, params map[string]Value, mut conn Connection, catalog_name string, filter bool, push bool) !(PlanId, Table) {
	// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 20
	nondeterministic_not_allowed := conn.nondeterministic_not_allowed
	if conn.nondeterministic_leaf_allowed && conn.subquery_scopes.len == 0 {
		conn.nondeterministic_not_allowed = ''
	}
	defer {
		conn.nondeterministic_not_allowed = nondeterministic_not_allowed
	}

	mut query := view.query_expression()!
	if conn.without_view_where && query.body is QuerySpecification {
		spec := query.body as QuerySpecification
		query = QueryExpression{
			...query
			body: QuerySpecification{
				...spec
				table_expression: &TableExpression{
					...spec.table_expression
					where_clause: none
				}
			}
		}
	}
	name := Identifier{
		...view.name
		catalog_name: catalog_name
	}
	subplan := conn.plan(view_query_plan_without_usage(mut conn, name, query, map[string]Value{})!)

	// A column that the query no longer has (such as a column of a table that
	// was dropped) is an error, but extra columns (a table read with * that
	// has more columns) are left out, see add_correlation_plan.
	if subplan.columns().len < view.columns.len {
		return sqlstate_42601('view ${name} has ${view.columns.len} columns, but its query has ${subplan.columns().len}')
	}

	mut correlation := Correlation{
		name:    if name.is_temporary() { name } else { view.name }
		columns: view.columns.map(Identifier{
			sub_entity_name: it
		})
		degree:  view.columns.len
	}
	if from_clause.correlation.name.sub_entity_name != '' {
		correlation = Correlation{
			...correlation
			name: from_clause.correlation.name
		}
	}
	if from_clause.correlation.columns.len > 0 {
		correlation = Correlation{
			...correlation
			columns: from_clause.correlation.columns
		}
	}

	mut plan := conn.new_plan()
	mut table := add_correlation_plan(mut plan, correlation.name, subplan, correlation,
		params, mut conn)!
	if !isnil(conn.view_usage) {
		conn.view_usage.add_correlation(table, name, view.columns)
	}

	// The query can use a key of its table for the WHERE clause, see
	// pushed_down_query. vsql already planned the query one time, so it keeps
	// the warnings and recursive_reads from that time.
	if push {
		same_names := name.catalog_name == conn.current_catalog
			&& name.schema_name == conn.current_schema && conn.temporary_catalog(name) == none
		if pushed, all_pushed, pushed_factors := pushed_down_query(query, subplan, body, table, same_names,
			params, mut conn)
		{
			warnings := conn.warnings.clone()
			warning_count := conn.warning_count
			recursive_reads := conn.recursive_reads
			pushed_subplan := conn.plan(view_query_plan_without_usage(mut conn, name, pushed,
				params)!)
			conn.warnings = warnings
			conn.warning_count = warning_count
			conn.recursive_reads = recursive_reads

			plan = conn.new_plan()
			plan.where_pushed = all_pushed
			plan.pushed_factors = pushed_factors
			table = add_correlation_plan(mut plan, correlation.name, pushed_subplan,
				correlation, params, mut conn)!
		}
	}

	if filter {
		add_where_plan(mut plan, body, params, mut conn, {
			table.name.id(): conn.own_table(&Table{
				...table
			})
		}, [])!
	}

	return plan.id, table
}

// bytes is the definition of the view in the file, see "View Object" in the
// "File Format" docs. Every name is delimited, but the query is kept exactly as
// it was written.
fn (v View) bytes() []u8 {
	columns := v.columns.map(delimit_identifier(it)).join(', ')

	check_option := match v.check_option {
		'' { '' }
		'CASCADED' { ' WITH CHECK OPTION' }
		else { ' WITH ${v.check_option} CHECK OPTION' }
	}

	return 'CREATE VIEW ${v.name.storage_sql()} (${columns}) AS ${escape_definition_strings(v.query)}${check_option}'.bytes()
}

// query_expression parses the query of the view again.
fn (v View) query_expression() !QueryExpression {
	stmt := parse_definition(v.bytes())!

	return (stmt as ViewDefinition).query
}

// new_view_from_bytes reads a View Object, which is only ever a CREATE VIEW.
fn new_view_from_bytes(data []u8, tid u64) !View {
	stmt := parse_definition(data)! as ViewDefinition

	return View{
		name:         Identifier{
			schema_name: stmt.table_name.schema_name
			entity_name: stmt.table_name.entity_name
		}
		columns:      stmt.columns.map(it.sub_entity_name)
		query:        stmt.text
		check_option: stmt.check_option
		tid:          tid
	}
}

fn view_object_key(name Identifier) []u8 {
	return 'W${name.storage_id()}'.bytes()
}

// create_view adds the view to the file. name is its full name, with the
// catalog.
fn (mut f Storage) create_view(name Identifier, view View) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.check_concurrent_name(`T`, name)!
	f.check_concurrent_name(`W`, name)!

	// Older versions of vsql do not know about views, so they can create a
	// table with the same name.
	if f.header.write_version < view_file_format_version {
		f.header.write_version = view_file_format_version
	}
	f.use_character_sets(view.query)!

	stored := View{
		...view
		tid: f.transaction_id
	}
	f.btree.add(new_page_object(view_object_key(view.name), f.transaction_id, 0, stored.bytes()))!

	f.save_schema()
	f.lazy.views[view.name.storage_id()] = stored
	f.lazy.view_ids[view.name.storage_id()] = true
	f.schema_changed()!
}

fn (mut f Storage) delete_view(view View) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.btree.expire(view_object_key(view.name), view.tid, f.transaction_id)!
	f.expire_object_properties(view_object_key(view.name), view.tid)!

	f.save_schema()
	storage_id := view.name.storage_id()
	f.lazy.views.delete(storage_id)
	f.lazy.view_ids[storage_id] = true
	f.schema_changed()!
}

// RecursiveViewHead is a CREATE RECURSIVE VIEW before its query, see
// recursive_view_definition.
struct RecursiveViewHead {
	table_name Identifier
	columns    []Identifier
	query      RecursiveQueryReference
}

// recursive_view_needs_columns is the error for a RECURSIVE view without a view
// column list.
//
// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 9.a
fn recursive_view_needs_columns(table_name Identifier) IError {
	return sqlstate_42601('RECURSIVE view ${table_name} needs a column list')
}

// recursive_view_head puts the name of a RECURSIVE view in scope for its query,
// like the name of a WITH RECURSIVE query.
//
// ISO/IEC 9075-2:2023, 11.32, <view definition>, Conformance Rules, 1
fn (mut p Parser) recursive_view_head(table_name Identifier, columns []Identifier) !RecursiveViewHead {
	p.flag('T131')
	p.start_recursive_with(false)!

	return RecursiveViewHead{
		table_name: table_name
		columns:    columns
		query:      RecursiveQueryReference{
			query: p.add_recursive_query_name(Identifier{
				sub_entity_name: table_name.entity_name
			})!
		}
	}
}

// recursive_view_definition is a CREATE RECURSIVE VIEW. This is the same as a
// view of a WITH RECURSIVE query with the same name and columns, and the file
// has it as that view.
//
// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 9, 9.b and 9.e
fn (mut p Parser) recursive_view_definition(head RecursiveViewHead, query QueryExpression, text string) !ViewDefinition {
	mut recursive_query := head.query.query
	element := p.finish_recursive_with_list_element(mut recursive_query, head.columns,
		TablePrimary{
			body: query
		})!
	finish_recursive_with([element])

	name := head.table_name.entity_name
	table_expression := TableExpression{TableReference(p.table_or_query_name_primary(Identifier{ entity_name: name }, Correlation{})), none, []Identifier{}, none}
	with_query := p.with_query_expression([element], QueryExpression{
		body: SimpleTable(QuerySpecification{
			exprs:            SelectList(AsteriskExpr(true))
			table_expression: &table_expression
		})
	})

	columns := head.columns.map(requote_identifier(it.sub_entity_name)).join(', ')

	return ViewDefinition{
		table_name: head.table_name
		columns:    head.columns
		query:      with_query
		text:       'WITH RECURSIVE ${requote_identifier(name)} (${columns}) AS (${text}) SELECT * FROM ${requote_identifier(name)}'
	}
}

// view_definition is a <view definition>, with the text of its query as it was
// written. A RECURSIVE view (T131) must have a column list, and is the same as
// a WITH RECURSIVE (see recursive_view_definition).
fn (mut p Parser) view_definition() !ViewDefinition {
	p.expect(token_create)!
	is_temporary := p.accept(token_temporary)
	if is_temporary {
		p.flag(vsql_create_temporary_view)
	}
	definition := p.view_definition_body()!

	return ViewDefinition{
		...definition
		is_temporary: is_temporary
	}
}

// view_definition_body is the rest of a view_definition, after CREATE and
// TEMPORARY.
fn (mut p Parser) view_definition_body() !ViewDefinition {
	recursive := p.accept(token_recursive)
	p.expect(token_view)!
	table_name := p.table_name()!
	mut columns := []Identifier{}
	if p.accept(token_operator_left_paren) {
		columns = p.column_name_list()!
		p.expect(token_operator_right_paren)!
	} else if recursive {
		p.expect(token_as)!
		return recursive_view_needs_columns(table_name)
	}
	p.expect(token_as)!

	if recursive {
		head := p.recursive_view_head(table_name, columns)!
		first := p.pos
		query := p.query_expression()!
		return p.recursive_view_definition(head, query, p.written_text(first, p.pos - 1))!
	}

	first := p.pos
	query := p.query_expression()!
	last := p.pos - 1

	// A CHECK OPTION without a <levels clause> is CASCADED. A RECURSIVE view
	// cannot have a CHECK OPTION.
	//
	// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 9.c and 16
	mut check_option := ''
	if p.accept(token_with) {
		check_option = 'CASCADED'
		if p.peek() in [token_cascaded, token_local] {
			// ISO/IEC 9075-2:2023, 11.32, <view definition>, Conformance Rules, 2
			check_option = token_labels[p.peek()]
			p.pos++
			p.flag('F751')
		}
		p.expect(token_check)!
		p.expect(token_option)!

		// A CHECK OPTION on a view whose query contains another query, such as
		// a subquery (a SELECT, VALUES or TABLE after the first one).
		//
		// ISO/IEC 9075-2:2023, 11.32, <view definition>, Conformance Rules, 4
		mut queries := 0
		for token in p.tokens[first..last + 1] {
			if token.token in [token_select, token_values, token_table] {
				queries++
			}
		}
		p.flag_if(queries > 1, 'F751')
	}

	return ViewDefinition{
		table_name:   table_name
		columns:      columns
		query:        query
		text:         p.written_text(first, last)
		check_option: check_option
	}
}
