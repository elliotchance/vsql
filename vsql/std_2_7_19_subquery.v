module vsql

// ISO/IEC 9075-2:2023, 7.19, <subquery>
//
// This file contains the subqueries, which are a value, a row or a table from a
// <query expression>.

type TablePrimaryBody = Identifier
	| JsonTable
	| QueryExpression
	| RecursiveQueryReference
	| TableFunction

// A Subquery is a <query expression> in an expression, such as in EXISTS or IN.
// In a value expression, it is a <scalar subquery>. query is a reference,
// because a QueryExpression can contain a Subquery, and V keeps the value of a
// sum type inline.
struct Subquery {
	query &QueryExpression
}

// new_subquery is a subquery of the statement that p reads. The statement
// owns the query (see Parser.box).
fn (mut p Parser) new_subquery(query QueryExpression) Subquery {
	return Subquery{p.box(query)}
}

fn (e Subquery) pstr(params map[string]Value) string {
	return '(${e.query.pstr(params)})'
}

// A SubqueryScope is the query that contains a subquery, so that the subquery
// can refer to its columns (a correlated subquery, such as
// "SELECT * FROM t1 WHERE EXISTS (SELECT * FROM t2 WHERE t2.x = t1.x)").
//
// While vsql plans the subquery, the scope is on Connection.subquery_scopes.
// Thus, vsql can find a column that is not in the subquery in a query that
// contains it (the innermost first, see Identifier.compile_outer). Each time
// that vsql evaluates the subquery, it puts the scope on the stack again, with
// the row of the containing query.
//
// A scope owns copies of tables, context, grouping_columns and row, and the
// array of aggregates (see free). Thus, each scope on
// Connection.subquery_scopes is a copy (see clone and for_row).
//
// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 8
struct SubqueryScope {
	tables  map[string]&Table
	context Identifier
	// grouping_columns is set when the subquery is in the select list (or
	// HAVING) of a grouped query. Then an outer reference must be one of these
	// columns.
	grouping_columns ?[]Column
	// aggregation_query is set when the subquery is in a VALUES, which is not a
	// query specification (see values_aggregation_query).
	aggregation_query ?int
mut:
	row Row
	// aggregates collects the aggregate functions in the subquery that are of
	// the containing query, see Compiler.aggregation_scope.
	aggregates []GroupAggregate
	// varies is set (while vsql plans or evaluates the subquery) if its result
	// can be different each time that a statement evaluates it. The reason is
	// that it refers to a query that contains it (see vary_subqueries), or it
	// has a non-deterministic function. If not, vsql evaluates it only one time
	// for each statement (see run_subquery).
	varies bool
}

// free frees what a scope owns: its copies of tables, context,
// grouping_columns and row, and the array of aggregates. V calls only this
// function when it frees a scope, and not the frees of the fields. Code that reads a scope on
// Connection.subquery_scopes uses a reference, not a copy. With the statement
// arena (-d vsql_arena), the arena frees the scope instead.
@[unsafe]
fn (mut s SubqueryScope) free() {
	$if autofree {
		$if !vsql_arena ? {
			unsafe {
				s.aggregates.free()
				free_map(&s.tables)
			}
			drop_identifier(&s.context)
			if columns := s.grouping_columns {
				drop_columns(&columns)
			}
			drop_row(&s.row)
		}
	}
}

// clone is a copy of s with its own array of aggregates (see free).
fn (s SubqueryScope) clone() SubqueryScope {
	return SubqueryScope{
		tables:            s.tables
		context:           s.context
		grouping_columns:  s.grouping_columns
		aggregation_query: s.aggregation_query
		row:               s.row
		aggregates:        s.aggregates.clone()
		varies:            s.varies
	}
}

// for_row is a new scope with the borrows of s, for an evaluation of the
// subquery with the row of the query that contains it (see run_subquery).
fn (s SubqueryScope) for_row(row Row) SubqueryScope {
	return SubqueryScope{
		tables:            s.tables
		context:           s.context
		grouping_columns:  s.grouping_columns
		aggregation_query: s.aggregation_query
		row:               row
	}
}

// SubqueryResult is the rows of a subquery that the statement evaluated. If
// vsql must evaluate it each time, varies is set.
struct SubqueryResult {
	rows   []Row
	varies bool
}

// vary_subqueries marks the subqueries from scope i (and the subqueries in them)
// as subqueries with a result that can be different each time that vsql
// evaluates them. For example, they have a reference to the row of the query
// that contains subquery i.
fn (mut conn Connection) vary_subqueries(i int) {
	for j := i; j < conn.subquery_scopes.len; j++ {
		conn.subquery_scopes[j].varies = true
	}
}

// SubqueryPlan is the plan of a subquery, and the scope of its evaluation.
// contains_agg is true if the subquery has an aggregate function of the
// containing query, which makes that query grouped.
struct SubqueryPlan {
	// plan is borrowed from the statement (see Connection.own_subquery_plan).
	plan         &Plan
	scope        SubqueryScope
	contains_agg bool
	// query identifies the results of the subquery in
	// Connection.subquery_results. It is nil when vsql must evaluate the
	// subquery each time (see SubqueryScope.varies).
	query voidptr
}

// box_subquery_plan is a copy of plan on the heap, for the BoundData of a
// compiled expression. -autofree does not free a reference in a BoundData, so
// the plan of the subquery owns the copy, and frees it with itself (see
// Plan.free). The copy is not used after that plan is freed.
fn box_subquery_plan(plan SubqueryPlan) &SubqueryPlan {
	box := &SubqueryPlan{
		...plan
	}
	$if autofree {
		$if !vsql_arena ? {
			if !isnil(plan.plan) {
				mut owner := unsafe { plan.plan }
				owner.subquery_boxes << box
			}
		}
	}
	return box
}

// free_subquery_box frees a copy that box_subquery_plan made, and its scope.
fn free_subquery_box(box &SubqueryPlan) {
	owned := SubqueryPlanBox{unsafe { *box }}
	_ = owned
	unsafe { free(box) }
}

// SubqueryPlanBox holds a SubqueryPlan, so that free_subquery_box can free its
// scope.
struct SubqueryPlanBox {
	plan SubqueryPlan
}

// plan creates the plan for the subquery. run_subquery evaluates it.
fn (e Subquery) plan(mut c Compiler) !SubqueryPlan {
	// ISO/IEC 9075-2:2023, 11.9, <check constraint definition>, Conformance
	// Rules, 1 (Feature F671)
	// ISO/IEC 9075-2:2023, 11.4, <column definition>, Syntax Rules, 10.f
	if c.is_restricted() {
		return sqlstate_42601('a subquery cannot be used in ${c.restricted}')
	}

	// This is also the <filter clause> of an aggregate function (see
	// compile_filter).
	//
	// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 1
	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 8
	if c.in_aggregate {
		return sqlstate_42601('a subquery cannot be used in an aggregate function')
	}

	if c.conn.collect_columns {
		c.conn.collected_subquery = true
	}

	scope := SubqueryScope{
		tables:            c.tables
		context:           c.context
		grouping_columns:  c.grouping_columns
		aggregation_query: c.aggregation_query
	}
	in_derived_table := c.conn.in_derived_table
	c.conn.in_derived_table = false
	defer {
		c.conn.in_derived_table = in_derived_table
	}
	// An aggregate function of a query that contains this subquery is a value of
	// that query's row (or group), see Compiler.aggregation_scope.
	// A loop, because -autofree does not free the result of map
	// (https://github.com/vlang/v/issues/33831).
	mut outer_aggregates := []int{cap: c.conn.subquery_scopes.len}
	for i in 0 .. c.conn.subquery_scopes.len {
		outer_aggregates << c.conn.subquery_scopes[i].aggregates.len
	}
	// The stack lives longer than the statement, but vsql pops each scope (see
	// arena_pause). A pop can also make the stack smaller.
	c.conn.push_subquery_scope(scope)
	plan := subquery_plan(*e.query, c.params, mut c.conn) or {
		c.conn.pop_subquery_scope()
		return err
	}

	// The aggregate functions of this query are calculated with its other
	// aggregate functions (see GroupOperation). The scope then frees only its
	// array (see SubqueryScope.free).
	top := c.conn.subquery_scopes.len - 1
	count := c.conn.subquery_scopes[top].aggregates.len
	c.aggregates << c.conn.subquery_scopes[top].aggregates
	mut varies := c.conn.subquery_scopes[top].varies || count > 0
	c.conn.pop_subquery_scope()

	for i, outer_count in outer_aggregates {
		if c.conn.subquery_scopes[i].aggregates.len > outer_count {
			varies = true
		}
	}

	query := if varies { unsafe { nil } } else { voidptr(e.query) }

	return SubqueryPlan{plan, scope, count > 0, query}
}

// subquery_plan plans query, the query of a subquery, on the heap. The
// statement owns the plan (see Connection.own_subquery_plan). It is
// @[manualfree], because -autofree must not free the plan that moves to the
// heap.
@[manualfree]
fn subquery_plan(query QueryExpression, params map[string]Value, mut conn Connection) !&Plan {
	plan := heap_plan(create_query_expression_plan(query, params, mut conn, Correlation{})!)
	conn.own_subquery_plan(plan)

	return plan
}

// own_subquery_plan makes the statement the owner of plan, the plan of a
// subquery. The closures of the compiled expression that contains the subquery
// use the plan (see compile_scalar_subquery). V does not free a closure, and
// vsql releases the closures of a statement when its frame ends (see
// run_frame). Thus, vsql frees the plan then (see free_subquery_plans). Outside
// of a frame, the closures stay, and the plan also stays.
fn (mut conn Connection) own_subquery_plan(plan &Plan) {
	$if autofree {
		$if !vsql_arena ? {
			if conn.frame_active || conn.unframed_subquery_plans {
				conn.subquery_plans << plan
			}
		}
	}
}

// own_unframed_subquery_plans makes the statement the owner of the plans of
// subqueries also outside of a frame, until free_unframed_subquery_plans. It
// is for a statement whose plans vsql only checks (such as when it resolves
// the names of a prepared statement), so the closures that use a plan never
// run after that. It returns the mark for free_unframed_subquery_plans.
fn (mut conn Connection) own_unframed_subquery_plans() UnframedPlansMark {
	mark := UnframedPlansMark{conn.unframed_subquery_plans, conn.subquery_plans.len}
	conn.unframed_subquery_plans = true
	return mark
}

// free_unframed_subquery_plans frees the plans of the subqueries that vsql
// made after mark outside of a frame (see own_unframed_subquery_plans). In a
// frame, they are freed when the frame ends.
@[manualfree]
fn (mut conn Connection) free_unframed_subquery_plans(mark UnframedPlansMark) {
	conn.unframed_subquery_plans = mark.owned
	$if autofree {
		$if !vsql_arena ? {
			if !conn.frame_active && !mark.owned && conn.subquery_plans.len > mark.plans {
				for i in mark.plans .. conn.subquery_plans.len {
					free_plan(conn.subquery_plans[i])
				}
				conn.subquery_plans.trim(mark.plans)
			}
		}
	}
}

// UnframedPlansMark is the state that free_unframed_subquery_plans restores.
struct UnframedPlansMark {
	owned bool
	plans int
}

// free_subquery_plans frees the plans of the subqueries of the statement whose
// frame ended (see own_subquery_plan).
@[manualfree]
fn (mut conn Connection) free_subquery_plans() {
	$if autofree {
		$if !vsql_arena ? {
			for plan in conn.subquery_plans {
				free_plan(plan)
			}
			conn.subquery_plans.clear()
		}
	}
}

// plan_column is plan for a subquery that must have one column, such as for
// "x IN (SELECT ...)".
fn (e Subquery) plan_column(mut c Compiler) !SubqueryPlan {
	plan := e.plan(mut c)!
	// A local, because -autofree does not free a call result that is a part
	// of an expression.
	// -autofree thinks that the columns are a part of the plan, so the
	// defer frees them.
	mut columns := plan.plan.columns()
	defer {
		unsafe { columns.free() }
	}
	if columns.len != 1 {
		return sqlstate_42601('subquery must return only one column')
	}

	return plan
}

// plan_row is plan for a subquery whose rows are compared with a row of the
// given degree, such as for "(x, y) IN (SELECT ...)".
fn (e Subquery) plan_row(mut c Compiler, degree int) !SubqueryPlan {
	if degree == 1 {
		return e.plan_column(mut c)!
	}

	plan := e.plan(mut c)!
	// A local, because -autofree does not free a call result that is a part
	// of an expression.
	// -autofree thinks that the columns are a part of the plan, so the
	// defer frees them.
	mut columns := plan.plan.columns()
	defer {
		unsafe { columns.free() }
	}
	if columns.len != degree {
		return sqlstate_42601('subquery must return ${degree} columns')
	}

	return plan
}

// run_subquery returns the rows of a subquery, where data is the row of the
// query that contains it.
//
// A subquery that does not refer to the queries that contain it (and does not
// have a non-deterministic function) always has the same result. Thus, vsql
// executes it only the first time that each statement evaluates it.
//
// It is manualfree because the cache keeps rows without a copy, and -autofree
// must not free them. The function returns a copy of the cached rows, because the caller frees them
// (https://github.com/vlang/v/issues/32937).
@[manualfree]
fn run_subquery(mut conn Connection, plan SubqueryPlan, data Row) ![]Row {
	cache := plan.query != unsafe { nil }
	if cache {
		if result := conn.subquery_results[plan.query] {
			if !result.varies {
				return own_array(result.rows)
			}
		}
	}

	// The stack gets its own copy of the scope, and the function is
	// manualfree, so it frees this one.
	mut scope := plan.scope.for_row(data)
	conn.push_subquery_scope(scope)
	unsafe { scope.free() }
	defer {
		conn.pop_subquery_scope()
	}

	mut p := plan.plan
	rows := p.execute([]Row{})!

	// vsql compiles the expressions of a subquery when it plans the subquery,
	// so it usually finds then that the subquery varies. But vsql can compile
	// an expression only when it evaluates it, so it checks the scope again.
	// After the subquery varies, vsql evaluates it each time for the remaining
	// part of the statement, also if it does not compile the expression again.
	// If nothing marked the subquery, its result does not depend on things that
	// can change, so the result is always the same.
	if cache {
		// vsql does not keep the previous result in a variable. If there is no
		// previous result, -autofree frees the variable before its declaration.
		previous_varies := (conn.subquery_results[plan.query] or { SubqueryResult{} }).varies
		// The function is manualfree, so the map gets a copy (own_array) of
		// the rows, and the caller gets these rows.
		conn.subquery_results[plan.query] = SubqueryResult{own_array(rows), previous_varies
			|| conn.subquery_scopes[conn.subquery_scopes.len - 1].varies}
		return rows
	}

	return rows
}

// subquery_has_rows returns true if the subquery has at least one row. The rows
// are a local, because -autofree does not free the result of "call()!" when it
// reads a field of it. The result is also a local, because -autofree does not
// free a local that the return reads.
fn subquery_has_rows(mut conn Connection, plan SubqueryPlan, data Row) !bool {
	rows := run_subquery(mut conn, plan, data)!
	has_rows := rows.len > 0
	return has_rows
}

// subquery_values runs the plan of a subquery and returns the values of the
// first (and only) column of every row.
fn subquery_values(mut conn Connection, plan SubqueryPlan, data Row) ![]Value {
	// -autofree thinks that the columns are a part of the plan, so the
	// defer frees them.
	mut columns := plan.plan.columns()
	defer {
		unsafe { columns.free() }
	}
	column := unsafe { &columns[0] }
	mut values := []Value{}
	// A local, because -autofree does not free a call result that a for-in
	// loop reads. Indexes, because it does not free the copy of each row.
	rows := run_subquery(mut conn, plan, data)!
	for i in 0 .. rows.len {
		values << rows[i].get_column(column)!
	}

	return values
}

// subquery_rows runs the plan of a subquery and returns the values of every
// row.
fn subquery_rows(mut conn Connection, plan SubqueryPlan, data Row) ![][]Value {
	// V does not free a result that it thinks is part of plan, so this frees
	// it.
	mut columns := plan.plan.columns()
	defer {
		unsafe { columns.free() }
	}
	mut rows := [][]Value{}
	// A local, because -autofree does not free a call result that a for-in
	// loop reads. Indexes, because it does not free the copy of each row.
	subquery_rows := run_subquery(mut conn, plan, data)!
	for i in 0 .. subquery_rows.len {
		mut values := []Value{cap: columns.len}
		for j in 0 .. columns.len {
			values << subquery_rows[i].get_column(columns[j])!
		}
		rows << values
	}

	return rows
}

// compile is a <scalar subquery>. It is NULL when there are no rows.
//
// ISO/IEC 9075-2:2023, 7.19, <subquery>, Syntax Rules, 2 and 5
// ISO/IEC 9075-2:2023, 7.19, <subquery>, General Rules, 3
fn (e Subquery) compile(mut c Compiler) !BoundExpr {
	return compile_scalar_subquery(e.plan_column(mut c)!)
}

fn compile_scalar_subquery(plan SubqueryPlan) BoundExpr {
	// -autofree thinks that the columns are a part of the plan, so the
	// defer frees them.
	mut columns := plan.plan.columns()
	defer {
		unsafe { columns.free() }
	}
	typ := columns[0].typ

	// The op is empty, because it is a subquery.
	return BoundExpr{
		eval_fn:      eval_scalar_subquery
		data:         ScalarSubqueryData{box_subquery_plan(plan)}
		typ:          typ
		contains_agg: plan.contains_agg
	}
}

// ScalarSubqueryData is the BoundData of a <scalar subquery>, and of the first
// field of a <row subquery> (see eval_row_subquery).
struct ScalarSubqueryData {
	plan &SubqueryPlan
}

fn eval_scalar_subquery(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as ScalarSubqueryData)
	values := subquery_values(mut conn, d.plan, data)!
	if values.len > 1 {
		return sqlstate_21000()
	}

	if values.len == 0 {
		return Value{
			typ:     e.typ
			is_null: true
		}
	}

	return values[0]
}

// compile_fields is for a subquery that is all of a <row value constructor> or
// <row value constructor predicand>, such as "(a, b) = (SELECT x, y FROM t)".
// The parser cannot tell a <scalar subquery> from a <row subquery> (F641).
// Thus, it is a row subquery when it has more than one column, with a field for
// each column (see RowValueConstructorPredicand.compile_fields).
//
// ISO/IEC 9075-2:2023, 7.1, <row value constructor>, Syntax Rules, 3.a
// ISO/IEC 9075-2:2023, 7.19, <subquery>, Syntax Rules, 3 and 6
fn (e Subquery) compile_fields(mut c Compiler) ![]BoundExpr {
	plan := e.plan(mut c)!
	// V does not free a result that it thinks is part of plan, so this frees
	// it.
	mut columns := plan.plan.columns()
	defer {
		unsafe { columns.free() }
	}
	if columns.len == 1 {
		return [compile_scalar_subquery(plan)]
	}

	// ISO/IEC 9075-2:2023, 7.1, <row value constructor>, Conformance Rules, 4
	if c.conn.flagging {
		c.conn.flag('F641')
	}

	// vsql always evaluates the fields of a row one after the other (see
	// run_fields). Thus, the first field evaluates the subquery (and has its
	// plan), and the other fields come from the same row (see
	// Connection.row_subquery_values).
	mut fields := []BoundExpr{cap: columns.len}
	for i, column in columns {
		// The op is empty, because it is a subquery.
		if i == 0 {
			fields << BoundExpr{
				eval_fn:      eval_row_subquery
				data:         ScalarSubqueryData{box_subquery_plan(plan)}
				typ:          column.typ
				contains_agg: plan.contains_agg
			}
		} else {
			fields << BoundExpr{
				eval_fn:      eval_row_subquery_field
				data:         RowSubqueryField{i}
				typ:          column.typ
				contains_agg: plan.contains_agg
			}
		}
	}

	return fields
}

// eval_row_subquery is the first field of a <row subquery>. It evaluates the
// subquery, and keeps the row for the other fields (see
// eval_row_subquery_field).
fn eval_row_subquery(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as ScalarSubqueryData)
	// -autofree does not free the old values of the field when it is
	// assigned, so they are dropped first.
	values := row_subquery_values(mut conn, d.plan, data)!
	$if autofree {
		$if !vsql_arena ? {
			drop_values(&conn.row_subquery_values)
		}
	}
	conn.row_subquery_values = values
	return conn.row_subquery_values[0]
}

// RowSubqueryField is the BoundData of a field (at index) of a <row
// subquery>, other than the first.
struct RowSubqueryField {
	index int
}

fn eval_row_subquery_field(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as RowSubqueryField)
	return conn.row_subquery_values[d.index]
}

// row_subquery_values returns the value of a <row subquery>. The subquery must
// have one row or no rows. With no rows, all of the values are NULL.
//
// ISO/IEC 9075-2:2023, 7.19, <subquery>, General Rules, 2
fn row_subquery_values(mut conn Connection, plan SubqueryPlan, data Row) ![]Value {
	rows := subquery_rows(mut conn, plan, data)!
	if rows.len > 1 {
		return sqlstate_21000()
	}

	if rows.len == 0 {
		// plan_columns, and not plan.plan.columns(), because -autofree copies
		// the result of the method and does not free it (see plan_columns).
		columns := plan_columns(plan.plan.operations)
		mut values := []Value{cap: columns.len}
		for i in 0 .. columns.len {
			values << Value{
				typ:     columns[i].typ
				is_null: true
			}
		}
		return values
	}

	return rows[0]
}

// table_subquery is a <table subquery> (a <subquery>), which is also a <scalar
// subquery> or a <row subquery> (see new_subquery). The query in parentheses
// can have more parentheses (see parenthesized).
fn (mut p Parser) table_subquery() !TablePrimary {
	query := p.parenthesized_query_expression()!
	p.sort_key_parts << .query_expression
	p.flag_query_expression(query, .subquery)

	return TablePrimary{
		body: query
	}
}

// push_subquery_scope puts a copy of scope on top of Connection.subquery_scopes.
// The stack lives longer than the statement (see arena_pause). The stack owns
// the copy, and pop_subquery_scope frees it. The caller frees or keeps scope.
// It is manualfree, so that -autofree does not free the copy.
@[manualfree]
fn (mut conn Connection) push_subquery_scope(scope SubqueryScope) {
	h := arena_pause()
	own := scope.clone()
	unsafe { conn.subquery_scopes.push_many(&own, 1) }
	arena_resume(h)
}

// pop_subquery_scope removes the scope on top of Connection.subquery_scopes.
// -autofree frees it (see SubqueryScope.free) when the function returns.
fn (mut conn Connection) pop_subquery_scope() {
	h := arena_pause()
	scope := conn.subquery_scopes.pop()
	arena_resume(h)
	_ = scope
}
