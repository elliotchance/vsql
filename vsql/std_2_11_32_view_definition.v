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

// copy is a deep copy of the view (see Storage.find_view).
fn (v View) copy() View {
	return View{
		name:         v.name.clone()
		columns:      v.columns.clone()
		query:        v.query.clone()
		check_option: v.check_option.clone()
		tid:          v.tid
	}
}

fn (stmt ViewDefinition) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	stmt.create(mut conn)!

	return new_result_msg('CREATE VIEW 1', elapsed_parse, t.elapsed())
}

// create creates the view. The caller must have the write connection open.
fn (stmt ViewDefinition) create(mut conn Connection) ! {
	name := conn.resolve_schema_identifier(stmt.table_name)!
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)

	// A view has the same names as tables.
	//
	// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 4
	// A local, because -autofree does not free a call result that is an
	// argument (or the left side of in).
	storage_id := name.storage_id()
	if storage_id in catalog.storage.tables || catalog.storage.is_view(storage_id)!
		|| storage_id in catalog.virtual_tables {
		return sqlstate_42p07_table(name) // duplicate table
	}

	// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 2
	// A local, because -autofree does not free the list of a for-in over a call.
	tokens := tokenize(stmt.text)!
	for token in tokens {
		if token.token == token_operator_question_mark {
			return sqlstate_42601("a view can't contain a parameter")
		}
	}

	// A top-level ORDER BY, OFFSET and FETCH FIRST (F852, F864 and F859) are
	// planned like they are in a derived table.
	//
	// ISO/IEC 9075-2:2023, 11.32, <view definition>, Conformance Rules, 6 to 8
	// A local, because -autofree does not free a map literal that is an
	// argument.
	empty_params := map[string]Value{}
	subplan := view_query_plan(mut conn, name, stmt.query, empty_params)!
	query_columns := plan_columns(subplan.operations)

	// A view column list is needed for a column with an implementation-dependent
	// name (such as COL1), or two columns with the same name.
	//
	// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 14 and 24.a
	mut columns := []string{}
	if stmt.columns.len > 0 {
		if stmt.columns.len != query_columns.len {
			return sqlstate_42601('view ${name} has ${stmt.columns.len} columns, but its query has ${query_columns.len}')
		}
		// A loop, because -autofree does not free the result of map. The
		// names are copies, because -autofree frees query_columns.
		for column in stmt.columns {
			columns << column.sub_entity_name.clone()
		}
	} else {
		for i, column in query_columns {
			if column.unnamed {
				return sqlstate_42601('column ${i + 1} of the query needs a name, or a view column list is needed')
			}
			columns << column.name.sub_entity_name.clone()
		}
	}
	// Indexes, not a slice of columns, because -autofree never frees an array
	// that has a slice.
	for i in 0 .. columns.len {
		for j in 0 .. i {
			if columns[j] == columns[i] {
				return sqlstate_42601('column ${columns[i]} is specified more than once')
			}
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
		conn.check_updatable_view(view, name.catalog_name)!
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

	query, boxes := view.query_expression()!
	defer {
		free_ast_boxes(boxes)
	}
	// Locals, because -autofree does not free an unused call result (it
	// frees the local plan), or a map literal that is an argument.
	empty_params := map[string]Value{}
	plan := view_query_plan(mut conn, name, query, empty_params)!
	_ = plan

	scope := conn.enter_view(name)
	defer {
		conn.leave_view(scope)
	}
	if query.body is QuerySpecification {
		conn.tables_of_subqueries(query.body, empty_params)!
	}
}

// view_query_plan plans the query of the view called name. vsql resolves its
// names in the schema of the view when it plans the query, and when it
// executes the query (see Plan.execute).
fn view_query_plan(mut conn Connection, name Identifier, query QueryExpression, params map[string]Value) !Plan {
	scope := conn.enter_view(name)
	defer {
		conn.leave_view(scope)
	}

	mut plan := create_query_expression_plan(query, params, mut conn, Correlation{})!
	plan.view = PlanView{name, conn}

	return plan
}

// view_query_plan_without_usage is view_query_plan for a query that reads the
// view. The objects that the query of the view uses are not objects that the
// query that reads the view uses (see Connection.view_usage).
fn view_query_plan_without_usage(mut conn Connection, name Identifier, query QueryExpression, params map[string]Value) !Plan {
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
mut:
	catalog                string
	schema                 string
	next_value_not_allowed string
	in_derived_table       bool
	// catalog_changed is true when enter_view set the catalog of the
	// connection to a copy, which leave_view frees.
	catalog_changed bool
}

// enter_view resolves the names that follow in the schema of the view called
// name, until leave_view.
//
// vsql saves the names of the connection and puts them back byte for byte.
// Without this, -autofree copies each name into a local variable, puts the
// copy back, and frees it. There is no small example of this problem yet.
// enter_view and leave_view are @[manualfree], so that nothing frees the saved
// names. The scope is a pointer (leave_view frees it), so the caller also does
// not free the names.
fn (mut conn Connection) enter_view(name Identifier) &ViewScope {
	mut scope := &ViewScope{
		in_derived_table: conn.in_derived_table
	}
	unsafe {
		vmemcpy(&scope.catalog, &conn.current_catalog, int(sizeof(string)))
		vmemcpy(&scope.schema, &conn.current_schema, int(sizeof(string)))
		vmemcpy(&scope.next_value_not_allowed, &conn.next_value_not_allowed, int(sizeof(string)))
	}
	// Not assignments, because an assignment frees the old name, which scope
	// has.
	unsafe {
		if name.catalog_name != '' {
			replace_name(&conn.current_catalog, name.catalog_name)
			scope.catalog_changed = true
		}
		replace_name(&conn.current_schema, name.schema_name)
		not_allowed := 'a view'
		vmemcpy(&conn.next_value_not_allowed, &not_allowed, int(sizeof(string)))
	}
	conn.in_derived_table = true

	return scope
}

// replace_name puts a copy of value in name, and does not free the old value of
// name. The caller saved the old value byte for byte, and puts it back (see
// enter_view and SchemaDefinition.create_elements).
@[manualfree; unsafe]
fn replace_name(name &string, value string) {
	copy := value.clone()
	vmemcpy(name, &copy, int(sizeof(string)))
}

@[manualfree]
fn (mut conn Connection) leave_view(scope &ViewScope) {
	// The names are the copies that enter_view made, and the saved names
	// replace them.
	$if autofree {
		unsafe {
			if scope.catalog_changed {
				conn.current_catalog.free()
			}
			conn.current_schema.free()
		}
	}
	unsafe {
		vmemcpy(&conn.current_catalog, &scope.catalog, int(sizeof(string)))
		vmemcpy(&conn.current_schema, &scope.schema, int(sizeof(string)))
		vmemcpy(&conn.next_value_not_allowed, &scope.next_value_not_allowed, int(sizeof(string)))
	}
	conn.in_derived_table = scope.in_derived_table
	$if autofree {
		unsafe { free(scope) }
	}
}

// view_table returns a view as a virtual table, for the INFORMATION_SCHEMA. The
// types of its columns are the types of the columns of its query (ISO/IEC
// 9075-11:2006, 6.20, COLUMNS base table, Description, 1.b). These types can
// change when the tables that it reads change. A view that vsql cannot read
// (for example, a table that it reads was dropped) has no columns.
fn view_table(mut conn Connection, catalog_name string, view View) Table {
	name := view.name.with_catalog_name(catalog_name)
	// The query was parsed when the view was created, so it always can be.
	columns := view_columns(mut conn, name, view) or {
		drop_error(err)
		[]Column{}
	}

	conn.check_updatable_view(view, catalog_name) or {
		drop_error(err)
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

// view_columns are the columns of the view called name (see view_table).
fn view_columns(mut conn Connection, name Identifier, view View) ![]Column {
	query, boxes := view.query_expression()!
	defer {
		free_ast_boxes(boxes)
	}
	// A local, because -autofree does not free a map literal that is an
	// argument.
	empty_params := map[string]Value{}
	plan := view_query_plan(mut conn, name, query, empty_params)!
	query_columns := plan_columns(plan.operations)
	mut columns := []Column{}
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
	return columns
}

// find_view returns the view that a table name refers to, if it is one, and the
// name of its catalog.
fn (mut conn Connection) find_view(identifier Identifier) ?(View, string) {
	name := conn.resolve_schema_identifier(identifier) or {
		drop_error(err)
		return none
	}
	catalog := conn.catalogs[name.catalog_name] or { return none }
	// A view that vsql cannot read is not found. The statement then fails when
	// it reads the table of the same name.
	// A local, because -autofree does not free a call result that is an
	// argument.
	storage_id := name.storage_id()
	view, found := catalog.storage.find_view(storage_id) or {
		drop_error(err)
		View{}, false
	}
	if !found {
		return none
	}
	// A copy, because -autofree does not free the rest of name when a field
	// of it is returned.
	catalog_name := name.catalog_name.clone()

	return view, catalog_name
}

// is_view is true if a table name refers to a view (see find_view). Use it when
// the view itself is not needed. -autofree does not free the values of an if
// guard with "_" (or the second value of one).
fn (mut conn Connection) is_view(identifier Identifier) bool {
	name := conn.resolve_schema_identifier(identifier) or { return ignored(err, false) }
	catalog := conn.catalogs[name.catalog_name] or { return false }
	view_id := name.storage_id()
	return catalog.storage.is_view(view_id) or { false }
}

// view_correlation is the correlation of a view that a query reads. Its name
// and columns are those of the view, unless correlation (of the table
// reference) has them.
fn view_correlation(view View, correlation Correlation) Correlation {
	return Correlation{
		name:    if correlation.name.sub_entity_name != '' {
			correlation.name
		} else {
			view.name
		}
		columns: if correlation.columns.len > 0 {
			correlation.columns
		} else {
			view.columns.map(Identifier{
				sub_entity_name: it
			})
		}
		degree:  view.columns.len
	}
}

// CorrelationBox holds a correlation, so that drop_correlation can free it.
struct CorrelationBox {
	c Correlation
}

// create_view_plan reads the rows of a view (the table primary is the name of
// the view), as a derived table with the name of the view, or its correlation
// name. A derived column list renames the columns of the view.
//
// ISO/IEC 9075-2:2023, 11.32, <view definition>, General Rules, 2.b.iii
//
// It is @[manualfree], because the plan owns the subplan of the view (see
// add_correlation_plan), and -autofree must not free it.
@[manualfree]
fn create_view_plan(body QuerySpecification, from_clause TablePrimary, view View, params map[string]Value, mut conn Connection, catalog_name string, filter bool, push bool) !(Plan, Table) {
	// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 20
	nondeterministic_not_allowed := conn.nondeterministic_not_allowed
	// The function is manualfree, so it frees the string that each assignment
	// replaces (nondeterministic_not_allowed is a copy).
	if conn.nondeterministic_leaf_allowed && conn.subquery_scopes.len == 0 {
		unsafe { free_unfreed_string(conn.nondeterministic_not_allowed) }
		conn.nondeterministic_not_allowed = ''
	}
	defer {
		unsafe { free_unfreed_string(conn.nondeterministic_not_allowed) }
		conn.nondeterministic_not_allowed = nondeterministic_not_allowed
	}

	mut query, boxes := view.query_expression()!
	// The function is manualfree, so it frees the query (the plan has its own
	// copies of the values, and the plan owns the boxes).
	defer {
		$if autofree {
			drop_query_expression(&query)
		}
	}
	if conn.without_view_where && query.body is QuerySpecification {
		spec := query.body as QuerySpecification
		// The function is manualfree, so the new query takes the values of the
		// old query (they are not copies), and the old query is not freed. The
		// AST boxes have the old table expression.
		new_query := QueryExpression{
			...query
			body: QuerySpecification{
				...spec
				// The plan owns the node (see plan_ref).
				table_expression: conn.plan_ref(TableExpression{
					...spec.table_expression
					where_clause: none
				})
			}
		}
		query = new_query
	}
	// The function is manualfree, so view_name has the strings of view and
	// catalog_name (they are not copies), and name is a copy.
	view_name := Identifier{
		...view.name
		catalog_name: catalog_name
	}
	name := view_name.clone()
	// The function is manualfree, so it frees its copy of the name. The plan
	// of the view has its own copy (see view_query_plan).
	defer {
		$if autofree {
			drop_identifier(&name)
		}
	}
	// A local, because the function is manualfree, so it frees the map.
	empty_params := map[string]Value{}
	defer {
		$if autofree {
			unsafe { free_map(&empty_params) }
		}
	}
	mut subplan := view_query_plan_without_usage(mut conn, name, query, empty_params) or {
		free_ast_boxes(boxes)
		return err
	}
	// The plan of the view uses the nodes of its query.
	subplan.adopt_ast_boxes(boxes)

	// A column that the query no longer has (such as a column of a table that
	// was dropped) is an error, but extra columns (a table read with * that
	// has more columns) are left out, see add_correlation_plan.
	// A local, because -autofree does not free a call result that is a part
	// of an expression.
	// -autofree thinks that the columns are a part of the plan, so the
	// defer frees them.
	mut subplan_columns := subplan.columns()
	defer {
		$if autofree {
			unsafe { subplan_columns.free() }
		}
	}
	if subplan_columns.len < view.columns.len {
		// The function is manualfree, so it frees the subplan on an error.
		subplan.free()
		text := name.str()
		defer {
			unsafe { free_unfreed_string(text) }
		}
		return owned_sqlstate_42601('view ${text} has ${view.columns.len} columns, but its query has ${subplan_columns.len}')
	}

	// The function is manualfree, so it frees the correlation.
	correlation := view_correlation(view, from_clause.correlation)
	defer {
		$if autofree {
			drop_correlation(&correlation)
		}
	}

	mut plan := Plan{}
	// The function is manualfree, so -autofree does not free subplan, and it
	// does not need forget_plan (which makes a new empty plan).
	mut owned_subplan := heap_plan(subplan)
	// The plan owns the subplan (see add_correlation_plan), so the plan is
	// freed on an error.
	mut failed := true
	defer {
		if failed {
			plan.free()
		}
	}
	mut table := add_correlation_plan(mut plan, correlation.name, owned_subplan,
		correlation, params, mut conn)!
	defer {
		if failed {
			unsafe { free_table_fields(&table) }
		}
	}
	if !isnil(conn.view_usage) {
		conn.view_usage.add_correlation(table, view.name, view.columns)
	}

	// The query can use a key of its table for the WHERE clause, see
	// pushed_down_query. vsql already planned the query one time, so it keeps
	// the warnings and recursive_reads from that time.
	if push {
		same_names := name.catalog_name == conn.current_catalog
			&& name.schema_name == conn.current_schema
		if pushed, all_pushed, pushed_factors := pushed_down_query(query, subplan, body, table, same_names,
			params, mut conn)
		{
			// save_warnings moves the warnings (see eval_keeping_warnings).
			warnings := conn.save_warnings()
			warning_count := conn.warning_count
			recursive_reads := conn.recursive_reads
			// The function is manualfree, so it frees the query and the texts.
			defer {
				$if autofree {
					unsafe {
						drop_query_expression(&pushed)
						pushed_factors.free()
					}
				}
			}
			pushed_subplan := view_query_plan_without_usage(mut conn, name, pushed, params)!
			conn.restore_warnings(warnings)
			conn.warning_count = warning_count
			conn.recursive_reads = recursive_reads

			// The pushed query shares the nodes of the query of the view. Thus,
			// the pushed plan takes them from the old subplan before the old
			// plan is freed.
			query_boxes := owned_subplan.ast_boxes
			owned_subplan.ast_boxes = unsafe { nil }
			// The function is manualfree, and the pushed plan replaces the
			// plan (and the subplan that it owns).
			plan.free()
			// The plan owns a copy of pushed_factors and the subplan (on the heap, see add_correlation_plan).
			plan = Plan{
				where_pushed:   all_pushed
				pushed_factors: pushed_factors.clone()
			}
			mut owned_pushed_subplan := heap_plan(pushed_subplan)
			owned_pushed_subplan.adopt_ast_boxes(query_boxes)
			// The function is manualfree, so it frees the old table, which the
			// new table replaces. Nothing else keeps it. The old plan had its
			// own copy, and the usage and the pushed query have their own
			// copies of what they need.
			$if autofree {
				unsafe { free_table_fields(&table) }
			}
			table = add_correlation_plan(mut plan, correlation.name, owned_pushed_subplan,
				correlation, params, mut conn)!
		}
	}

	if filter {
		add_single_table_where_plan(mut plan, body, params, mut conn, table, [])!
	}
	failed = false

	return plan, table
}

// bytes is the definition of the view in the file, see "View Object" in the
// "File Format" docs. Every name is delimited, but the query is kept exactly as
// it was written.
//
// The parts are locals. -autofree does not free the result of a match, or the
// result of delimit_identifiers, because that function is in a later file
// (https://github.com/vlang/v/issues/33647). Thus, the function frees them.
fn (v View) bytes() []u8 {
	name := v.name.storage_sql()
	columns := delimit_identifiers(v.columns)
	query := escape_definition_strings(v.query)
	check_option := match v.check_option {
		'' { '' }
		'CASCADED' { ' WITH CHECK OPTION' }
		else { ' WITH ${v.check_option} CHECK OPTION' }
	}
	definition := 'CREATE VIEW ${name} (${columns}) AS ${query}${check_option}'
	$if autofree {
		unsafe {
			name.free()
			check_option.free()
		}
	}

	return definition.bytes()
}

// query_expression parses the query of the view again. The nodes of the query
// are in the AstBoxes. The caller frees them (see free_ast_boxes) when nothing
// uses the query, or gives them to a plan (see Plan.adopt_ast_boxes).
fn (v View) query_expression() !(QueryExpression, &AstBoxes) {
	data := v.bytes()
	text := data.bytestr()
	tokens := tokenize(text)!
	defer {
		$if autofree {
			// -autofree does not free the tokens (because the lexer had them).
			// The syntax tree has its own copies of their values.
			for token in tokens {
				unsafe { token.str.free() }
			}
			unsafe { tokens.free() }
		}
	}
	parsed := parse_statement_boxes(tokens, text, '', true)!
	// The result is a copy, because -autofree frees the statement at the end,
	// also when the function returns a field of "stmt as ViewDefinition".
	if parsed.stmt is ViewDefinition {
		return own_copy(&parsed.stmt.query), parsed.ast_boxes
	}

	return error('not a view definition')
}

// new_view_from_bytes reads a View Object, which is only ever a CREATE VIEW.
//
// The nodes of the query are in AstBoxes, which the function frees, because
// the View keeps only the text. parse_definition has no owner for the nodes.
fn new_view_from_bytes(data []u8, tid u64) !View {
	text := data.bytestr()
	tokens := tokenize(text)!
	defer {
		$if autofree {
			// -autofree does not free the tokens (see parse_definition).
			for token in tokens {
				unsafe { token.str.free() }
			}
			unsafe { tokens.free() }
		}
	}
	parsed := parse_statement_boxes(tokens, text, '', true)!
	defer {
		free_ast_boxes(parsed.ast_boxes)
	}
	stmt := parsed.stmt as ViewDefinition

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
	finish_recursive_with_element(element)

	name := head.table_name.entity_name
	table_expression := TableExpression{TableReference(p.table_or_query_name_primary(Identifier{ entity_name: name }, Correlation{})), none, []Identifier{}, none}
	// A local, because -autofree does not free an array literal that is an
	// argument.
	elements := [element]
	with_query := p.with_query_expression(elements, QueryExpression{
		body: SimpleTable(QuerySpecification{
			exprs:            SelectList(AsteriskExpr(true))
			// A box, because the address of a local is a copy on the heap,
			// which nothing frees.
			table_expression: p.box(table_expression)
		})
	})

	columns := join_strings(head.columns.map(requote_identifier(it.sub_entity_name)), ', ')
	// A local, because -autofree does not free a call result in an
	// interpolation.
	quoted_name := requote_identifier(name)
	view_text := 'WITH RECURSIVE ${quoted_name} (${columns}) AS (${text}) SELECT * FROM ${quoted_name}'

	return ViewDefinition{
		table_name: head.table_name
		columns:    head.columns
		query:      with_query
		text:       view_text
	}
}

// view_definition is a <view definition>, with the text of its query as it was
// written. A RECURSIVE view (T131) must have a column list, and is the same as
// a WITH RECURSIVE (see recursive_view_definition).
fn (mut p Parser) view_definition() !ViewDefinition {
	p.expect(token_create)!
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
		// A local, because -autofree does not free a call result that is an
		// argument.
		text := p.written_text(first, p.pos - 1)
		return p.recursive_view_definition(head, query, text)!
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
