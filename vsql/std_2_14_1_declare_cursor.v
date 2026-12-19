module vsql

import time

// ISO/IEC 9075-2:2023, 14.1, <declare cursor>
//
// This file contains DECLARE CURSOR.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.40, Cursors

// DeclareCursor is a <declare cursor>. The standard permits a <declare cursor>
// only in an SQL-client module. Thus, a DECLARE CURSOR that a connection
// executes is a vsql extension (V108-01). The cursor is part of the connection
// (the SQL-session) until the connection closes.
struct DeclareCursor {
	name         string
	hold         bool
	scroll       bool
	query        QueryExpression
	updatability ?UpdatabilityClause
}

// CursorProperties are the <cursor properties> of a DECLARE CURSOR. A cursor is
// NO SCROLL and WITHOUT HOLD unless it says otherwise. scrollability is true
// if SCROLL or NO SCROLL is specified.
//
// ISO/IEC 9075-2:2023, 14.2, <cursor properties>, Syntax Rules, 2 and 3
// ISO/IEC 9075-2:2023, 14.2, <cursor properties>, General Rules, 1.b and 1.c
struct CursorProperties {
	scroll        bool
	scrollability bool
	hold          bool
}

fn new_declare_cursor(name string, properties CursorProperties, query QueryExpression, updatability ?UpdatabilityClause) DeclareCursor {
	return DeclareCursor{
		name:         name
		hold:         properties.hold
		scroll:       properties.scroll
		query:        query
		updatability: updatability
	}
}

// UpdatabilityClause is "FOR READ ONLY" (for_update is false), or "FOR UPDATE"
// with an optional list of the columns that a positioned UPDATE can change.
struct UpdatabilityClause {
	for_update bool
	columns    []Identifier
}

// new_cursor_specification is a query with an <updatability clause>, which is a
// <dynamic select statement>.
//
// ISO/IEC 9075-2:2023, 14.3, <cursor specification>, Format
fn new_cursor_specification(query QueryExpression, updatability UpdatabilityClause) QueryExpression {
	return QueryExpression{
		...query
		updatability: updatability
	}
}

// Cursor is the cursor declaration descriptor and also the cursor instance
// descriptor of a standing cursor (ISO/IEC 9075-2:2023, 4.40.2). The rows of an
// open cursor are a copy. Thus, a change by a different statement is not
// visible through the cursor, and vsql does not disallow a change.
//
// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>, General Rules, 4
// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 4
// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 4
struct Cursor {
	name string
	hold bool
	// scroll is true for a SCROLL cursor. A FETCH of a SCROLL cursor can go in
	// all directions (see FetchOrientation), not only NEXT.
	scroll bool
	query  QueryExpression
	// params are the values of the dynamic parameters of the DECLARE CURSOR.
	// vsql uses them each time that it opens the cursor. writes is true if the
	// query contains a NEXT VALUE FOR (see PreparedStmt.writes).
	params map[string]Value
	writes bool
	// table is the table that a positioned DELETE or UPDATE changes, or none if
	// the cursor is not updatable. If update_columns is not empty, a positioned
	// UPDATE can change only those columns. A positioned UPDATE cannot change
	// sort_columns (see DeclareCursor.sort_columns).
	table          ?Identifier
	update_columns []string
	sort_columns   []string
	// base_table is the table that a positioned DELETE or UPDATE changes at the
	// end. If table is a view, this is the base table of the view (see
	// updatable_view).
	base_table Identifier
mut:
	// arena has the declaration of the cursor (-d vsql_arena, see
	// PreparedStmt.declare_cursor). rows_arena has the rows of the cursor
	// when it is open (see OpenStatement.execute). vsql frees them when it
	// removes the cursor (see Connection.remove_cursor) or closes it (see
	// Cursor.close). Each of them can be nil.
	arena      voidptr
	rows_arena voidptr
	// When the cursor is open, these fields are set:
	//
	// - rows are all of the rows of the result. vsql finds them when it opens
	//   the cursor.
	// - position is the current row. It is -1 before the first row, and
	//   rows.len after the last row.
	// - on_row is false when the cursor is not on a row. This is also true
	//   after a DELETE of the current row (then the cursor is before the next
	//   row, see Cursor.move).
	is_open bool
	columns Columns
	// isolation_level is the isolation level of the SQL-transaction that opened
	// the cursor. A holdable cursor that is still open needs the same isolation
	// level (see Connection.check_held_cursors).
	isolation_level IsolationLevel
	rows            []Row
	position        int
	on_row          bool
	// fetched is true after a FETCH of the cursor in the current transaction.
	// A positioned DELETE or UPDATE of a holdable cursor needs a FETCH in the
	// same transaction first (ISO/IEC 9075-2:2023, 15.6, General Rules, 7).
	fetched bool
	// row_states tells what occurred to each row in rows after vsql opened the
	// cursor (see Connection.note_row_changes).
	row_states []CursorRowState
}

// CursorRowState tells what occurred to a row of an open cursor. The row (in
// Cursor.rows) has the id and tid of the current version of the row in the
// table.
struct CursorRowState {
mut:
	// changed is true if a statement changed the row, and the statement is not
	// a positioned DELETE or UPDATE of this cursor.
	changed bool
	// positioned is true if a positioned DELETE or UPDATE of this cursor
	// changed the row.
	positioned bool
	// deleted is true if the row is not in the table now. A different row with
	// the same PRIMARY KEY gets the same id, but it is not this row. changed is
	// false if a DELETE through this cursor removed the row.
	deleted bool
}

fn (stmt DeclareCursor) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration, writes bool) !Result {
	t := start_timer()

	if stmt.name in conn.cursors {
		return sqlstate_42p03(stmt.name)
	}

	// Plan the query to find errors (such as a table that does not exist)
	// before vsql declares the cursor.
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	mut plan := create_plan(stmt.query, params, mut conn)!
	// -autofree does not free this plan, so the statement frees it (see
	// Plan.free).
	defer {
		plan.free()
	}
	simply_updatable := stmt.simply_updatable(plan, params, mut conn)!

	// A cursor is updatable if it is FOR UPDATE. A cursor is also updatable if
	// all of these are true:
	//
	// - It has no <updatability clause>.
	// - It is not SCROLL.
	// - It has no ORDER BY.
	// - The query is simply updatable.
	//
	// A SCROLL cursor that is FOR UPDATE is updatable (F832). The columns of
	// FOR UPDATE OF must be in the table.
	//
	// ISO/IEC 9075-2:2023, 14.3, <cursor specification>, Syntax Rules, 4 to 9
	mut table := ?Identifier(none)
	mut base_table := Identifier{}
	mut update_columns := []string{}
	if updatability := stmt.updatability {
		if updatability.for_update {
			if !simply_updatable {
				return sqlstate_42601('cursor ${stmt.name} is not updatable')
			}
			table_name := stmt.table_name(mut conn)!
			column_names := stmt.column_names(table_name, mut conn)
			for column in updatability.columns {
				if column.sub_entity_name !in column_names {
					return sqlstate_42703(table_name, column.sub_entity_name) // column does not exist
				}
				update_columns << column.sub_entity_name
			}
			table = table_name
			base_table = stmt.base_table(params, mut conn)!
		}
	} else if simply_updatable && !stmt.scroll && stmt.query.order.len == 0 {
		table = stmt.table_name(mut conn)!
		base_table = stmt.base_table(params, mut conn)!
	}

	mut sort_columns := []string{}
	if cursor_table := table {
		sort_columns = stmt.sort_columns(cursor_table, params, mut conn)!
	}

	cursor := &Cursor{
		name:           stmt.name
		hold:           stmt.hold
		scroll:         stmt.scroll
		query:          stmt.query
		params:         params
		writes:         writes
		table:          table
		update_columns: update_columns
		sort_columns:   sort_columns
		base_table:     base_table
	}
	// The map of cursors stays after the statement ends (see arena_pause).
	h := arena_pause()
	conn.cursors[stmt.name] = cursor
	arena_resume(h)

	return new_result_msg('DECLARE CURSOR', elapsed_parse, t.elapsed())
}

// declare_cursor executes a DECLARE CURSOR (or the DECLARE CURSOR that
// open_cursor makes for a query). The cursor keeps its query until vsql removes
// the cursor. Thus, with -d vsql_arena, vsql parses the statement again. Then
// it declares the cursor in an arena that only the cursor uses (see
// kept_arena_begin), with copies of the parameters. The parse does not use the
// statement cache, because the copies in the cache share memory with its
// statements.
fn (mut p PreparedStmt) declare_cursor(stmt DeclareCursor, params map[string]Value) !Result {
	h, paused := kept_arena_begin()
	if isnil(h) || p.sql == '' {
		kept_arena_end(h, paused)
		arena_free_handle(h)
		return stmt.execute(mut p.c, params, p.elapsed_parse, p.writes)
	}
	reparsed := p.c.parse_uncached(p.sql) or { return p.c.kept_arena_fail(h, paused, err) }
	declare := match reparsed {
		DeclareCursor {
			reparsed
		}
		QueryExpression {
			DeclareCursor{
				name:         stmt.name.clone()
				hold:         stmt.hold
				query:        reparsed
				updatability: reparsed.updatability
			}
		}
		else {
			return p.c.kept_arena_fail(h, paused, sqlstate_42601('not a cursor: ${p.sql}'))
		}
	}
	mut copied_params := map[string]Value{}
	for name, value in params {
		copied_params[name.clone()] = value.detached()
	}
	result := declare.execute(mut p.c, copied_params, p.elapsed_parse, p.writes) or {
		return p.c.kept_arena_fail(h, paused, err)
	}
	kept_arena_end(h, paused)
	if mut cursor := p.c.cursors[declare.name] {
		cursor.arena = h
	}

	return result
}

// simply_updatable is true if the query is a simply updatable
// <query specification>, which a positioned DELETE or UPDATE can change:
//
// - It must select from one table.
// - It cannot have a GROUP BY, an aggregate function, DISTINCT, OFFSET or
//   FETCH FIRST.
// - Each item of the select list must be a different column of the table.
// - A subquery in the WHERE cannot read the table.
//
// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 22 to 27
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 7 and 9
fn (stmt DeclareCursor) simply_updatable(plan Plan, params map[string]Value, mut conn Connection) !bool {
	body := stmt.query.body
	if body !is QuerySpecification || stmt.query.offset != none || stmt.query.fetch != none {
		return false
	}

	query := body as QuerySpecification
	from_clause := query.table_expression.from_clause
	if from_clause !is TablePrimary || (from_clause as TablePrimary).body !is Identifier {
		return false
	}

	// A view must be simply updatable too.
	if view, catalog_name := conn.find_view((from_clause as TablePrimary).body as Identifier) {
		conn.updatable_view(view, catalog_name, params) or { return false }
	}

	for operation in plan.operations {
		if operation is GroupOperation || operation is DistinctOperation
			|| operation is VirtualTableOperation || operation is SingleRowOperation {
			return false
		}
	}

	if !query.has_only_distinct_columns() {
		return false
	}

	if query.table_expression.where_clause != none {
		// Locals, because -autofree does not free the results of a chain of
		// calls.
		base_table := stmt.base_table(params, mut conn)!
		base_id := base_table.id()
		subquery_tables := conn.tables_of_subqueries(query, params)!
		return base_id !in subquery_tables
	}

	return true
}

// has_only_distinct_columns is true if each item of the select list is a column
// reference, and each column is in the select list only one time. A qualified
// asterisk is all of the columns of the only table. Thus, it cannot be in the
// select list with a different item.
//
// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 22.b, 23.a and 25.c
fn (e QuerySpecification) has_only_distinct_columns() bool {
	match e.exprs {
		AsteriskExpr {
			return true
		}
		[]SelectSublist {
			mut columns := []string{}
			for item in e.exprs {
				match item {
					DerivedColumn {
						column := item.column_reference() or { return false }
						if column.sub_entity_name in columns {
							return false
						}
						columns << column.sub_entity_name
					}
					QualifiedAsteriskExpr {
						if e.exprs.len > 1 {
							return false
						}
					}
				}
			}

			return true
		}
	}
}

// tables_of_subqueries returns the id of each table that a subquery of a simply
// updatable query reads, at all levels (for example, in a join or in a derived
// table of the subquery). vsql plans the query again, because this is the only
// method to find these tables. The plan does not have the ORDER BY, because
// only the WHERE is important. The WHERE is the only other part of the query
// that can contain a subquery.
//
// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 25.d
fn (mut conn Connection) tables_of_subqueries(query QuerySpecification, params map[string]Value) ![]string {
	conn.collect_subquery_tables = true
	defer {
		conn.collect_subquery_tables = false
		// -autofree does not free the old value of a field that an
		// assignment replaces.
		$if autofree {
			$if !vsql_arena ? {
				unsafe { conn.subquery_tables.free() }
			}
		}
		conn.subquery_tables = []
	}

	create_plan(QueryExpression{ body: query }, params, mut conn)!

	return conn.subquery_tables.clone()
}

// table_name is the table (or view) of a simply updatable query.
fn (stmt DeclareCursor) table_name(mut conn Connection) !Identifier {
	// A local, because -autofree does not free a call result that is an
	// argument.
	name := stmt.from_name()
	return conn.resolve_target_identifier(name)
}

// from_name is the name of the table (or view) of a simply updatable query.
fn (stmt DeclareCursor) from_name() Identifier {
	body := stmt.query.body as QuerySpecification
	from_clause := body.table_expression.from_clause as TablePrimary

	return from_clause.body as Identifier
}

// base_table is the base table of a simply updatable query, which a view
// changes (see updatable_view).
fn (stmt DeclareCursor) base_table(params map[string]Value, mut conn Connection) !Identifier {
	// Locals, because -autofree does not free a call result that is an
	// argument, or the rest of a call result when a field of it is returned.
	name := stmt.from_name()
	if view, catalog_name := conn.find_view(name) {
		// -autofree does not free the second value of an if guard.
		defer {
			$if autofree {
				$if !vsql_arena ? {
					unsafe { catalog_name.free() }
				}
			}
		}
		updatable := conn.updatable_view(view, catalog_name, params)!
		return updatable.table.clone()
	}

	return conn.resolve_table_identifier(name, false)
}

// column_names are the names of the columns of the table (or view) of a simply
// updatable query.
fn (stmt DeclareCursor) column_names(table_name Identifier, mut conn Connection) []string {
	if view, catalog_name := conn.find_view(table_name) {
		// -autofree frees the view, but not the second value of the if
		// guard.
		$if autofree {
			$if !vsql_arena ? {
				unsafe { catalog_name.free() }
			}
		}
		return view.columns
	}

	// create_plan found the table. The table is a local, because -autofree
	// does not free the receiver of a chained call.
	table := conn.catalog_for(table_name).storage.table_named(table_name)
	return table.column_names()
}

// sort_columns returns the columns of the table of an updatable cursor that are
// "generally underlying columns" of a sort key:
//
// - Each column that a column reference in the sort key identifies, also in a
//   subquery. A column of a different table with the same name is not one.
// - A correlation name can rename the columns.
// - A sort key without a column reference has no underlying columns. Thus,
//   "ORDER BY 1" does not use a column (it is not the first column of the
//   result).
//
// A sort key that is only a name is the column of the result with that name
// (#332). Thus, the columns of that <derived column> are in the list. vsql
// also puts a column of the table with the same name in the list. The standard
// does not require this, because the alias hides that column.
//
// ISO/IEC 9075-2:2023, 6.29, <value expression>, Syntax Rules, 6
// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 5
// ISO/IEC 9075-2:2023, 14.13, <update statement: positioned>, Syntax Rules, 13
fn (stmt DeclareCursor) sort_columns(table_name Identifier, params map[string]Value, mut conn Connection) ![]string {
	if stmt.query.order.len == 0 {
		return []
	}

	conn.collect_columns = true
	defer {
		conn.collect_columns = false
		conn.clear_collected_columns()
	}

	// Plan the tables again, because the plan does not keep them. This also
	// finds the source of the columns of a correlation name. This does not
	// compile a sort key (it compiles the WHERE, for example).
	// The plan owns the tables (see Plan.tables), so it must live until the end.
	plan, tables := create_basic_plan(stmt.query.body, params, mut conn, true, Correlation{})!
	_ = plan
	// The map stays after the statement ends (see arena_pause). Thus, vsql
	// clears the map and does not replace it.
	h := arena_pause()
	conn.collected_columns.clear()
	arena_resume(h)

	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
	}
	for spec in stmt.query.order {
		// A name that is only the alias of a column of the result is not a
		// column of the table.
		is_alias := stmt.compile_result_column(spec, mut c)!
		spec.expr.compile(mut c) or {
			if !is_alias || err !is SQLState42703 {
				return err
			}
			continue
		}
	}

	// The columns of a view are named like the columns of a table (see
	// add_correlation_plan).
	if view, _ := conn.find_view(table_name) {
		return conn.collected_names(table_name, view.columns)
	}

	// create_plan found the table. A local, because -autofree does not free a
	// call result that is an argument.
	table_id := table_name.storage_id()
	table := conn.catalog_for(table_name).storage.table(table_id)

	return conn.collected_table_columns(table.columns)
}

// collected_names are the names of the columns of table_name that are in the
// collected columns. It is a loop, because -autofree does not free a call
// result in the condition of filter().
fn (conn &Connection) collected_names(table_name Identifier, names []string) []string {
	mut found := []string{}
	for name in names {
		column := Identifier{
			schema_name:     table_name.schema_name
			entity_name:     table_name.entity_name
			sub_entity_name: name
		}
		id := column.id()
		if id in conn.collected_columns {
			found << name
		}
	}
	return found
}

// collected_table_columns is collected_names for the columns of a table.
fn (conn &Connection) collected_table_columns(columns []Column) []string {
	mut found := []string{}
	for column in columns {
		id := column.name.id()
		if id in conn.collected_columns {
			found << column.name.sub_entity_name
		}
	}
	return found
}

// compile_result_column compiles the <derived column> with the name of the sort
// key, if there is one. It returns true when it finds one.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 26.d.ii
fn (stmt DeclareCursor) compile_result_column(spec SortSpecification, mut c Compiler) !bool {
	name := DerivedColumn{
		expr: spec.expr
	}.column_reference() or { return false }

	exprs := (stmt.query.body as QuerySpecification).exprs
	mut found := false
	if name.entity_name == '' && exprs is []SelectSublist {
		for item in exprs {
			if item is DerivedColumn && item.as_clause.sub_entity_name == name.sub_entity_name {
				item.expr.compile(mut c)!
				found = true
			}
		}
	}

	return found
}

// collect_column adds the column that a column reference identifies to the
// collected columns. The column is in the innermost query that has a column
// with the name (see Identifier.compile_column).
fn (mut conn Connection) collect_column(e Identifier, tables map[string]&Table) {
	// No list of the maps, because -autofree copies each map that it adds to a
	// list.
	if conn.collect_column_in(e, tables) {
		return
	}
	for i := conn.subquery_scopes.len - 1; i >= 0; i-- {
		if conn.collect_column_in(e, conn.subquery_scopes[i].tables) {
			return
		}
	}
}

// collect_column_in is collect_column for one scope. It is true if the column
// is in tables.
fn (mut conn Connection) collect_column_in(e Identifier, tables map[string]&Table) bool {
	for _, table in tables {
		if e.is_column_of_table(conn, table) {
			column := table.column(e.sub_entity_name) or { continue }
			id := column.name.id()
			conn.collect_column_id(id)
			return true
		}
	}
	return false
}

// collect_column_id adds a column. If it is a column of a correlation name, it
// also adds the source columns. A subquery can use the same correlation name.
// Thus, there can be more than one source, and they can refer to each other.
fn (mut conn Connection) collect_column_id(id string) {
	if id !in conn.collected_columns {
		// The map stays after the statement ends (see arena_pause).
		h := arena_pause()
		conn.collected_columns[id] = true
		arena_resume(h)
		for source in conn.correlated_columns[id] {
			conn.collect_column_id(source)
		}
	}
}

fn (stmt DeclareCursor) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DECLARE CURSOR')
}

// cursor returns the declared cursor with the name.
//
// ISO/IEC 9075-2:2023, 14.4, <open statement>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 14.5, <fetch statement>, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 14.6, <close statement>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 14.8, <delete statement: positioned>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 14.13, <update statement: positioned>, Syntax Rules, 1
fn (mut conn Connection) cursor(name string) !&Cursor {
	return conn.cursors[name] or { return sqlstate_34000('cursor ${name} does not exist') }
}

// open_cursor returns the cursor with the name, which must be open.
//
// ISO/IEC 9075-2:2023, 14.5, <fetch statement>, General Rules, 2
// ISO/IEC 9075-2:2023, 15.3, Determination of the current row of a cursor, General Rules, 2
// ISO/IEC 9075-2:2023, 15.4, Effect of closing a cursor, General Rules, 2
fn (mut conn Connection) open_cursor(name string) !&Cursor {
	cursor := conn.cursor(name)!
	if !cursor.is_open {
		return sqlstate_24000(name, 'cursor ${name} is not open')
	}

	return cursor
}

// open_cursor executes a query, like query, and opens a cursor with the name
// on its result. It is the same as a DECLARE CURSOR and OPEN (the cursor is
// holdable if hold is true). So a positioned DELETE or UPDATE (WHERE CURRENT OF
// name) can change the row that the cursor is on (see
// Connection.position_cursor). Use Connection.remove_cursor to remove the
// cursor when it is closed. This is the cursor of a dynamic select statement in
// the SQL/CLI (libvsql).
//
// The cursor closes when the transaction ends (a holdable cursor stays open
// after a commit), so open it in a transaction. The statement must
// be a query, which can end with an <updatability clause> (FOR READ ONLY, or
// FOR UPDATE with an optional list of the columns that a positioned UPDATE can
// set). Without one, the cursor is updatable if the query is simply updatable
// and has no ORDER BY.
//
// ISO/IEC 9075-2:2023, 14.3, <cursor specification>, Syntax Rules, 4 and 6
pub fn (mut p PreparedStmt) open_cursor(name string, hold bool, params map[string]Value) !Result {
	t := start_timer()
	query := p.stmt as QueryExpression
	mut declare_stmt := PreparedStmt{
		...p
		stmt: DeclareCursor{
			name:         name
			hold:         hold
			query:        query
			updatability: query.updatability
		}
	}
	declare_stmt.query(params)!

	mut open_stmt := PreparedStmt{
		...p
		stmt: OpenStatement{name}
	}
	// Remove a cursor that did not open (or that the end of the transaction
	// closed), so that a new cursor can use the name.
	open_stmt.query(params) or {
		p.c.remove_cursor(name)
		return err
	}
	cursor := p.c.open_cursor(name) or {
		p.c.remove_cursor(name)
		return err
	}

	return new_result(cursor.columns, cursor.rows, p.elapsed_parse, t.elapsed())
}

// position_cursor positions an open cursor on a row of its result (the first
// row is 0), or on no row if row is outside of the result. The row is then the
// current row of the cursor for a positioned DELETE or UPDATE. This is for a
// cursor that PreparedStmt.open_cursor opened, and that the SQL/CLI fetched.
pub fn (mut conn Connection) position_cursor(name string, row int) ! {
	mut cursor := conn.open_cursor(name)!
	cursor.position = row
	cursor.on_row = row >= 0 && row < cursor.rows.len
	cursor.fetched = true
}

// close_cursor closes a cursor, if there is one with the name, but the cursor
// is still declared. A positioned DELETE or UPDATE of it is then an invalid
// cursor state (rather than an invalid cursor name), until remove_cursor
// removes it.
// This is for a cursor opened by PreparedStmt.open_cursor.
//
// ISO/IEC 9075-2:2023, 15.4, Effect of closing a cursor, General Rules, 4-6
pub fn (mut conn Connection) close_cursor(name string) {
	mut cursor := conn.cursors[name] or { return }
	cursor.close(mut conn)
}

// remove_cursor closes and removes a cursor, if there is one with the name.
// Another cursor can then be declared (or opened) with the name.
pub fn (mut conn Connection) remove_cursor(name string) {
	if mut cursor := conn.cursors[name] {
		cursor.close(mut conn)
		conn.free_kept_arena(cursor.arena)
		cursor.arena = unsafe { nil }
		conn.cursors.delete(name)
		free_cursor(cursor)
		return
	}
	conn.cursors.delete(name)
}

// free_cursors closes and frees each cursor when the connection closes. With
// -d vsql_arena, the arenas of the connection free them instead.
fn (mut conn Connection) free_cursors() {
	$if autofree {
		$if !vsql_arena ? {
			for _, mut cursor in conn.cursors {
				cursor.close(mut conn)
				free_cursor(cursor)
			}
			conn.cursors.clear()
		}
	}
}

// free_cursor frees a closed cursor that the connection removed. The map of
// cursors has only a pointer, so freeing the map does not free the cursor.
// owned is a copy that the function owns, so -autofree frees its fields at
// the end.
fn free_cursor(cursor &Cursor) {
	$if autofree {
		$if !vsql_arena ? {
			owned := unsafe { *cursor }
			_ = owned
			unsafe { free(cursor) }
		}
	}
}

// end_transaction closes the cursors when a transaction ends. A holdable
// cursor stays open after a commit.
//
// ISO/IEC 9075-2:2023, 17.7, <commit statement>, General Rules, 3
// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 2.e
fn (mut conn Connection) end_transaction(commit bool) {
	// ISO/IEC 9075-2:2023, 17.7, <commit statement>, General Rules, 7
	// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 2.c
	conn.drop_savepoints(0)

	for _, mut cursor in conn.cursors {
		if !commit || !cursor.hold {
			cursor.close(mut conn)
		}
		cursor.fetched = false
	}
}

// close puts the cursor into the closed state, and destroys its result.
//
// ISO/IEC 9075-2:2023, 15.4, Effect of closing a cursor, General Rules, 4-6
fn (mut cursor Cursor) close(mut conn Connection) {
	cursor.is_open = false
	// The rows are in an arena that only they use (see OpenStatement.execute).
	// The cursor stays after the statement ends (see arena_pause).
	h := arena_pause()
	// Without the arena, the cursor owns its rows. An assignment to a field
	// through a reference does not free the old value, so they are freed
	// first.
	$if autofree {
		$if !vsql_arena ? {
			drop_rows(&cursor.rows)
			unsafe { cursor.row_states.free() }
		}
	}
	cursor.rows = []Row{}
	cursor.row_states = []CursorRowState{}
	arena_resume(h)
	conn.free_kept_arena(cursor.rows_arena)
	cursor.rows_arena = unsafe { nil }
	cursor.on_row = false
}

// current_row returns the cursor, which is on the current row, for a
// positioned DELETE or UPDATE of table_name. The cursor must be updatable, and
// table_name must be its table. A holdable cursor needs a FETCH in the current
// transaction.
//
// ISO/IEC 9075-2:2023, 14.8, <delete statement: positioned>, Syntax Rules, 4 and 6
// ISO/IEC 9075-2:2023, 14.13, <update statement: positioned>, Syntax Rules, 4 and 6
// ISO/IEC 9075-2:2023, 15.6, Effect of a positioned delete, General Rules, 6 and 7
// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 6 and 7
fn (mut conn Connection) current_row(name string, table_name Identifier) !&Cursor {
	mut cursor := conn.cursor(name)!
	table := cursor.table or { return sqlstate_34000('cursor ${name} is not updatable') }
	// Locals, because -autofree does not free the results of a chain of
	// calls, or of a call in an expression.
	target := conn.resolve_target_identifier(table_name)!
	target_id := target.id()
	table_id := table.id()
	if target_id != table_id {
		return sqlstate_42601('table ${table_name} is not the table of cursor ${name}')
	}

	if !cursor.is_open {
		return sqlstate_24000(name, 'cursor ${name} is not open')
	}

	if !cursor.on_row {
		return sqlstate_24000(name, 'cursor ${name} is not positioned on a row')
	}

	if cursor.hold && !cursor.fetched {
		return sqlstate_24000(name, 'cursor ${name} has not been fetched in this transaction')
	}

	// The SQL/CLI can scroll back to a row that a DELETE through the cursor
	// removed. If a different statement deleted the row, it is not an
	// exception, but a warning (see note_row_changes).
	state := cursor.row_states[cursor.position]
	if state.deleted && !state.changed {
		return sqlstate_24000(name, 'the current row of cursor ${name} has been deleted')
	}

	return cursor
}

// current_rows returns the row in rows that the cursor (if there is one) is on.
// A positioned DELETE or UPDATE is a searched one that changes only that row.
// If a statement deleted the row, there is no row.
//
// vsql identifies a row by its id, not by its values (the standard lets each
// implementation decide this). Thus, vsql finds and changes a row that a
// different statement updated.
//
// ISO/IEC 9075-2:2023, 15.6, Effect of a positioned delete, General Rules, 9
// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 16
fn current_rows(rows []Row, current_of ?&Cursor) []Row {
	cursor := current_of or { return rows }
	if cursor.row_states[cursor.position].deleted {
		return []Row{}
	}
	id := cursor.rows[cursor.position].id

	return rows.filter(it.id == id)
}

// has_open_cursor is true if any cursor of the connection is open.
fn (conn &Connection) has_open_cursor() bool {
	for _, cursor in conn.cursors {
		if cursor.is_open {
			return true
		}
	}

	return false
}

// A statement calls note_row_changes when it cannot fail after that. rows are
// the rows of table that the statement identified. changes are the rows that it
// deleted or replaced (an UPDATE does not write a row that has the same
// values). current_of is the cursor of a positioned DELETE or UPDATE. It is
// none for a searched DELETE or UPDATE, and for the rows of a referential
// action.
//
// vsql raises the warning 01001 (cursor operation conflict) when:
//
// - A positioned statement changes a row, and a different statement changed
//   that row while the cursor was open. vsql finds this from the records of
//   this function, and from the tid of the row for a transaction of a
//   different connection.
// - A different statement changes a row, and a positioned statement of an
//   open cursor changed that row.
//
// vsql does not know the cursors of a different connection, so it cannot raise
// the warning for them. A later statement cannot change a row that a DELETE
// through the cursor removed. Thus, that row never causes the second case.
// 15.6 and 15.7 do not name a referential action, but it is a change by a
// different statement.
//
// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>, General Rules, 9
// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 8
// ISO/IEC 9075-2:2023, 15.6, Effect of a positioned delete, General Rules, 12
// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 9
// ISO/IEC 9075-2:2023, 15.18, Execution of referential actions, General Rules, 14
fn (mut conn Connection) note_row_changes(table Table, rows []Row, changes []RowChange, current_of ?&Cursor) ! {
	// The cursors stay after the statement ends. But this function changes
	// only their states (in place) and the IDs of their rows (in the arena of
	// the cursor, see OpenStatement.execute). Thus, the maps and copies that
	// this function makes are in the arena of the statement.
	mut own_cursor := ''
	if cursor := current_of {
		own_cursor = cursor.name
		if rows.len == 0 || cursor.row_states[cursor.position].changed
			|| rows[0].tid != cursor.rows[cursor.position].tid {
			conn.add_warning(sqlstate_01001(cursor.name))
		}
	}

	// Look for the rows only in the open cursors.
	if rows.len == 0 || !conn.has_open_cursor() {
		return
	}

	mut identified := map[string]bool{}
	for row in rows {
		identified[row.id.bytestr()] = true
	}
	mut changed := map[string]RowChange{}
	for change in changes {
		changed[change.old.id.bytestr()] = change
	}
	tid := conn.catalog_for(table.name).storage.transaction_id

	for _, mut cursor in conn.cursors {
		if cursor.table == none || !cursor.is_open || cursor.base_table.id() != table.name.id() {
			continue
		}

		is_own := cursor.name == own_cursor
		mut is_conflict := false
		for i, row in cursor.rows {
			id := row.id.bytestr()
			if cursor.row_states[i].deleted || id !in identified {
				continue
			}

			if is_own {
				cursor.row_states[i].positioned = true
			} else {
				is_conflict = is_conflict || cursor.row_states[i].positioned
				cursor.row_states[i].changed = true
			}

			// The rows of the cursor follow the row, so that a change to a
			// PRIMARY KEY does not lose it. This is also true when two rows
			// swap their keys.
			change := changed[id] or { continue }
			if change.is_delete {
				cursor.row_states[i].deleted = true
				if is_own {
					cursor.row_states[i].changed = false
				}
			} else {
				mut new_row := change.new
				new_row.object_key(table)!
				// Keep the ID with the rows of the cursor (see
				// OpenStatement.execute).
				rows_h := kept_arena_push(cursor.rows_arena)
				// An assignment through a reference does not free the old id.
				$if autofree {
					$if !vsql_arena ? {
						unsafe { cursor.rows[i].id.free() }
					}
				}
				cursor.rows[i].id = own_copy(&new_row.id)
				kept_arena_pop(cursor.rows_arena, rows_h)
				cursor.rows[i].tid = tid
			}
		}

		if is_conflict && own_cursor == '' {
			conn.add_warning(sqlstate_01001(cursor.name))
		}
	}
}

// ModuleCursor is a <declare cursor> in an SQL-client module:
//
// - Each SQL-session has a CLI statement for the cursor, with the cursor name.
//   An OPEN executes the query on the CLI statement. sql_name is the name as a
//   delimited identifier, for SQLSetCursorName.
// - The host parameters of the query are the host parameters of the procedure
//   that opens it.
// - index is the position of the cursor in the module.
// - degree is the number of columns of the query, or -1 if vsql cannot know it
//   before the OPEN.
// - The cursor instance of an SQL-session is closed until an OPEN.
//
// A <dynamic declare cursor> has the name of a prepared statement (statement),
// not a query. That prepared statement is its origin.
//
// ISO/IEC 9075-2:2023, 20.15, <dynamic declare cursor>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 20.15, <dynamic declare cursor>, General Rules, 1
// ISO/IEC 9075-2:2023, 14.1, <declare cursor>, Syntax Rules, 1.b and 1.c
// ISO/IEC 9075-2:2023, 14.1, <declare cursor>, General Rules, 1
// ISO/IEC 9075-2:2023, 13.3, <externally-invoked procedure>, General Rules, 9
struct ModuleCursor {
	index     int
	name      string
	sql_name  string
	hold      bool
	query     string
	degree    int
	statement string
	// features are the features that the declaration uses.
	features []string
}

// begin returns the start of the C function of a statement of the cursor (see
// begin). It also sets the cursor name of the diagnostics area to this cursor,
// for an invalid cursor state that the statement raises.
//
// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 4.i
fn (cursor ModuleCursor) begin(command_function string, code int) string {
	return begin(command_function, code) + '  vsql_m_da.cursor_name = ${c_string(cursor.name)};\n'
}

// declare_module_cursor reads the <declare cursor> of a module. It parses the
// text with a "?" for each host parameter, to find syntax errors.
fn declare_module_cursor(text string, index int) !ModuleCursor {
	tokens := tokenize(text)!
	if tokens.any(it.token == token_operator_question_mark) {
		return sqlstate_42601('a module cannot contain a dynamic parameter (?), use a host parameter (:name)')
	}

	// A <dynamic declare cursor> is FOR a <statement name>, which is one
	// identifier. To find its <cursor properties>, vsql parses it with a query
	// in place of the name.
	//
	// ISO/IEC 9075-2:2023, 20.15, <dynamic declare cursor>, General Rules, 1.e
	// ISO/IEC 9075-2:2023, 20.15, <dynamic declare cursor>, Conformance Rules, 1
	query := cursor_specification(text)!
	mut statement := ''
	mut q := new_module_tokens(query)!
	if q.tokens.len == 1 {
		statement = q.identifier('statement name')!
	}
	declaration_text := if statement == '' {
		text
	} else {
		text.runes()[..text.runes().len - query.runes().len].string() + ' SELECT 1 FROM t'
	}

	text_sql, _ := replace_host_parameters(declaration_text, fn (_ string) !string {
		return '?'
	})!
	// The text starts with DECLARE, so it is a <declare cursor> if it parses.
	stmt, mut features := parse_module_sql(text_sql)!
	declaration := stmt as DeclareCursor
	if statement != '' {
		features << 'B031'
	}
	body := declaration.query.body
	degree := if body is QuerySpecification && statement == '' {
		select_list_degree(body.exprs)
	} else {
		-1
	}

	return ModuleCursor{
		index:     index
		name:      declaration.name
		sql_name:  '"' + declaration.name.replace('"', '""') + '"'
		hold:      declaration.hold
		query:     if statement == '' { query } else { '' }
		degree:    degree
		statement: statement
		features:  features
	}
}

// cursor_specification returns the text after the first FOR of a
// <declare cursor> that is not in a delimited identifier or a comment. This is
// the query, with its <updatability clause> (the SQL/CLI opens a cursor with
// it, see PreparedStmt.open_cursor). A literal cannot come before the FOR.
fn cursor_specification(text string) !string {
	cs := text.runes()
	mut i := 0
	for i < cs.len {
		if is_comment(cs, i) {
			i = skip_comment(cs, i)!
		} else if cs[i] == `"` {
			i = skip_delimited_identifier(cs, i)
		} else if is_identifier_char(cs[i], false) {
			start := i
			for i < cs.len && is_identifier_char(cs[i], true) {
				i++
			}
			if runes_string(cs[start..i]).to_upper() == 'FOR' {
				break
			}
		} else {
			i++
		}
	}

	return runes_string(cs[i..])
}

// find_module_cursor returns the cursor with the name, from the cursors that
// the module declares before the procedure.
//
// ISO/IEC 9075-2:2023, 13.1, <SQL-client module definition>, Syntax Rules, 11 and 12
fn find_module_cursor(cursors []ModuleCursor, name string, p ExternallyInvokedProcedure) !ModuleCursor {
	for cursor in cursors {
		if cursor.name == name {
			return cursor
		}
	}

	return sqlstate_42601('procedure ${p.name}: cursor ${name} must be declared before it is used')
}

// module_cursor reads the <cursor name> of an OPEN, FETCH or CLOSE in a module.
fn (mut t ModuleTokens) module_cursor(p ExternallyInvokedProcedure, cursors []ModuleCursor) !ModuleCursor {
	return find_module_cursor(cursors, t.identifier('cursor name')!, p)
}

// end_of_statement checks that there is nothing after the statement.
fn (t ModuleTokens) end_of_statement(p ExternallyInvokedProcedure) ! {
	if t.pos < t.tokens.len {
		return sqlstate_42601('procedure ${p.name}: unexpected${t.near()}')
	}
}

// declare_cursor is a <declare cursor>. Outside of a module or embedded SQL,
// it is not in the standard (V108-01).
fn (mut p Parser) declare_cursor() !Stmt {
	p.expect(token_declare)!
	name := p.cursor_name()!
	properties := p.cursor_properties()!
	p.expect(token_for)!
	query := p.query_expression()!
	p.flag(vsql_declare_cursor)
	p.flag_query_expression(query, .cursor)
	if p.peek() != token_for {
		return Stmt(new_declare_cursor(name, properties, query, none))
	}

	updatability := p.updatability_clause()!
	p.flag_updatability_clause(query, properties, updatability)

	return Stmt(new_declare_cursor(name, properties, query, updatability))
}

// cursor_properties is the <cursor properties> of a <declare cursor>: an
// optional <cursor scrollability>, CURSOR and an optional
// <cursor holdability>. A <cursor scrollability> is flagged with F438, and
// WITHOUT HOLD is flagged with T551.
//
// ISO/IEC 9075-2:2023, 14.2, <cursor properties>
// ISO/IEC 9075-2:2023, 14.2, <cursor properties>, Conformance Rules, 4
fn (mut p Parser) cursor_properties() !CursorProperties {
	mut properties := CursorProperties{}
	if p.accept(token_scroll) {
		p.flag('F438')
		properties = CursorProperties{
			scroll:        true
			scrollability: true
		}
	} else if p.accept(token_no) {
		p.expect(token_scroll)!
		p.flag('F438')
		properties = CursorProperties{
			scrollability: true
		}
	}
	p.expect(token_cursor)!
	if p.accept(token_with) {
		p.expect(token_hold)!
		// A local, because -autofree frees properties after a spread only when the
		// spread is not returned.
		retyped := CursorProperties{
			...properties
			hold: true
		}
		return retyped
	}
	if p.accept(token_without) {
		p.expect(token_hold)!
		p.flag('T551')
	}

	return properties
}
