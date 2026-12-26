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
	// nondeterministic is set if the subquery has a non-deterministic
	// function. Then its result can be different also for the same row of the
	// containing query (see nondeterministic_subqueries).
	nondeterministic bool
	// outer_keys are the outer references of the subquery, and of the
	// subqueries in it (see add_outer_key).
	outer_keys []OuterKey
}

// An OuterKey is an outer reference of a correlated subquery. expr is the
// column of the query of the scope at index scope, and name identifies it.
// The values of the outer keys identify a result of the subquery (see
// OuterCache).
struct OuterKey {
	scope int
	name  string
	expr  BoundExpr
}

// The scope stack is Connection.subquery_scopes. It has the scope of each
// query that contains the expression that vsql compiles or evaluates now. The
// innermost query is last. A name that is not in the Compiler is in one of
// these scopes (an outer reference). push_subquery_scope and
// pop_subquery_scope add and remove a scope, take_subquery_scopes and
// put_subquery_scopes hide all of them, and compile_outer hides the inner
// scopes.

// outer_scope is the index of the innermost scope that has the column e, when e
// is not a column of the Compiler (see Identifier.compile_column).
fn (c &Compiler) outer_scope(e Identifier) ?int {
	if c.conn.subquery_scopes.len == 0 || e.is_column_of(c.conn, c.tables, c.context) {
		return none
	}
	for i := c.conn.subquery_scopes.len - 1; i >= 0; i-- {
		scope := c.conn.subquery_scopes[i]
		if e.is_column_of(c.conn, scope.tables, scope.context) {
			return i
		}
	}

	return none
}

// column_tables are the tables of the query that has the column e. They are
// the tables of the Compiler, or of an outer scope (see outer_scope).
fn (c &Compiler) column_tables(e Identifier) map[string]&Table {
	if i := c.outer_scope(e) {
		return c.conn.subquery_scopes[i].tables.clone()
	}

	return c.tables.clone()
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

// owned_copy is a deep copy of s, which frees its own fields (see free). The
// box of a SubqueryPlan has one (see box_subquery_plan).
fn (s SubqueryScope) owned_copy() SubqueryScope {
	mut grouping_columns := ?[]Column(none)
	if columns := s.grouping_columns {
		mut copies := []Column{cap: columns.len}
		for i in 0 .. columns.len {
			copies << columns[i].clone()
		}
		grouping_columns = copies
	}
	return SubqueryScope{
		tables:            s.tables.clone()
		context:           s.context.clone()
		grouping_columns:  grouping_columns
		aggregation_query: s.aggregation_query
		row:               s.row.clone()
		aggregates:        s.aggregates.clone()
		varies:            s.varies
	}
}

// for_row is a new scope with the borrows of s. It is for an evaluation of the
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

// nondeterministic_subqueries marks all of the subqueries as non-deterministic.
// Their results can be different each time, also for the same row of the
// queries that contain them.
fn (mut conn Connection) nondeterministic_subqueries() {
	conn.vary_subqueries(0)
	for i in 0 .. conn.subquery_scopes.len {
		conn.subquery_scopes[i].nondeterministic = true
	}
}

// add_outer_key adds the outer reference expr (to the column name of the query
// of scope i) to the subqueries from scope i (see vary_subqueries).
fn (mut conn Connection) add_outer_key(i int, name string, expr BoundExpr) {
	conn.vary_subqueries(i)
	for j := i; j < conn.subquery_scopes.len; j++ {
		// A loop, because -autofree does not free a closure.
		mut found := false
		for k in 0 .. conn.subquery_scopes[j].outer_keys.len {
			key := &conn.subquery_scopes[j].outer_keys[k]
			if key.scope == i && key.name == name {
				found = true
				break
			}
		}
		if !found {
			// Each scope has its own copy, because each scope frees its keys
			// (see SubqueryScope.free). The keys move to a new list with room
			// for one more key, because -autofree does not free the buffer that
			// a list outgrows (https://github.com/vlang/v/issues/32977).
			// push_many copies their bytes, and only the old buffer is freed.
			old := unsafe { &conn.subquery_scopes[j].outer_keys }
			mut keys := []OuterKey{cap: old.len + 1}
			unsafe { keys.push_many(old.data, old.len) }
			keys << OuterKey{i, name.clone(), expr}
			unsafe { free_array_buffer(old) }
			conn.subquery_scopes[j].outer_keys = keys
		}
	}
}

// An OuterCache is for a correlated subquery that has a result that is the
// same for the same values of its outer references (optimization Q103-05).
// The results are in Connection.outer_results, by the values of keys.
struct OuterCache {
	keys []OuterKey
}

// OuterResults are the results of a correlated subquery (see OuterCache) in
// the statement that executes now, by the values of its outer references.
// When vsql finds that the subquery varies for a different reason (see
// run_subquery), it is disabled.
struct OuterResults {
mut:
	results  map[string][]Row
	rows     int
	disabled bool
}

// OuterResultsBox holds the results of the correlated subqueries, so that
// clear_outer_results can free them.
struct OuterResultsBox {
	results map[voidptr]OuterResults
}

// clear_outer_results empties the results of the correlated subqueries of the
// previous statement. It frees them, because -autofree does not free a field
// that vsql replaces.
fn (mut conn Connection) clear_outer_results() {
	$if autofree {
		// A dereference, because V copies a field in a struct literal,
		// and then frees only the copy (see clear_subquery_results).
		old := OuterResultsBox{unsafe { *(&conn.outer_results) }}
		_ = old
	}
	conn.outer_results = map[voidptr]OuterResults{}
}

// The cache of a correlated subquery keeps at most max_outer_results results,
// and max_outer_rows rows, for each statement. vsql evaluates the subquery
// for a different value after that, but it does not keep the result.
const max_outer_results = 10000
const max_outer_rows = 100000

// outer_key is the text that identifies the values of the outer references of
// cache. Each value has its type and its exact text, so that two values with
// the same key always give the same result. NULL is a value here.
//
// The scope of the subquery is on the stack, so each row is in a scope.
fn outer_key(mut conn Connection, cache &OuterCache) !string {
	mut key := []string{cap: cache.keys.len}
	for outer in cache.keys {
		value := outer.expr.eval(mut conn, conn.subquery_scopes[outer.scope].row, no_params)!
		text := '${value.typ} ${value.is_null} ${value.str()}'
		// A local, because -autofree does not free a string that "<<" copies.
		part := '${text.len}:${text}'
		key << part
	}

	return key.join('')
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
	// outer is set for a correlated subquery that vsql evaluates one time for
	// each value of its outer references (see OuterCache).
	outer &OuterCache = unsafe { nil }
}

// box_subquery_plan is a copy of plan on the heap, for the BoundData of a
// compiled expression. -autofree does not free a reference in a BoundData, so
// the plan of the subquery owns the copy, and frees it with itself (see
// Plan.free). The copy is not used after that plan is freed.
fn box_subquery_plan(plan SubqueryPlan) &SubqueryPlan {
	// The box has its own scope, because -autofree frees the scope of plan
	// when the caller's local goes out of scope.
	box := &SubqueryPlan{
		plan:         plan.plan
		scope:        plan.scope.owned_copy()
		contains_agg: plan.contains_agg
		query:        plan.query
		outer:        plan.outer
	}
	$if autofree {
		if !isnil(plan.plan) {
			mut owner := unsafe { plan.plan }
			owner.subquery_boxes << box
		}
	}
	return box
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
	restriction := c.clause.restriction()
	if restriction != '' {
		return sqlstate_42601('a subquery cannot be used in ${restriction}')
	}
	// A function is CONTAINS SQL, so its body cannot read SQL-data (see
	// new_sql_function).
	if c.clause == .routine_body {
		return sqlstate_0a000('a subquery cannot be used in a function, because it can only be CONTAINS SQL')
	}

	// This is also the <filter clause> of an aggregate function (see
	// compile_filter).
	//
	// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 1
	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 8
	if c.in_aggregate {
		return sqlstate_42601('a subquery cannot be used in an aggregate function')
	}

	// The columns of the tables of the subquery that it collects are not
	// columns of the queries that contain it. They are in subquery_columns
	// (see used_columns). Its outer references are columns of a query that
	// contains it (see collect_column), so that query reads them.
	collect_columns := c.conn.collect_columns
	collected_columns := c.conn.collected_columns.clone()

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
	// The stack lives longer than the statement, but vsql pops each scope. A
	// pop can also make the stack smaller.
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
	nondeterministic := c.conn.subquery_scopes[top].nondeterministic
	// The keys move from the scope (which pop_subquery_scope frees) to this
	// local, which vsql frees below (the cache gets a copy).
	outer_keys := unsafe { c.conn.subquery_scopes[top].outer_keys }
	c.conn.subquery_scopes[top].outer_keys = []OuterKey{}
	c.conn.pop_subquery_scope()

	mut outer_aggregate := false
	for i, outer_count in outer_aggregates {
		if c.conn.subquery_scopes[i].aggregates.len > outer_count {
			varies = true
			outer_aggregate = true
		}
	}
	if collect_columns {
		for id, _ in c.conn.collected_columns {
			if id !in collected_columns && id !in c.conn.outer_columns {
				c.conn.subquery_columns[id] = true
			}
		}
	}

	query := if varies || !c.conn.optimization_enabled(optimization_subquery_once) {
		unsafe { nil }
	} else {
		voidptr(e.query)
	}

	// A correlated subquery has the same result for the same values of its
	// outer references. But a non-deterministic function, or an aggregate
	// function of a containing query, can change the result.
	mut outer := &OuterCache(unsafe { nil })
	if varies && !nondeterministic && count == 0 && !outer_aggregate && outer_keys.len > 0
		&& c.conn.optimization_enabled(optimization_subquery_outer_cache) {
		outer = &OuterCache{outer_keys}
	}
	// -autofree gives the cache a copy (clone) of the keys, so the keys are
	// always freed here.
	$if autofree {
		unsafe { free_outer_keys(&outer_keys) }
	}

	return SubqueryPlan{plan, scope, count > 0, query, outer}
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
		if !conn.frame_active && !mark.owned && conn.subquery_plans.len > mark.plans {
			for i in mark.plans .. conn.subquery_plans.len {
				free_plan(conn.subquery_plans[i])
			}
			conn.subquery_plans.trim(mark.plans)
		}
	}
}

// UnframedPlansMark is the state that free_unframed_subquery_plans restores.
struct UnframedPlansMark {
	owned bool
	plans int
}

// plan_column is plan for a subquery that must have one column, such as for
// "x IN (SELECT ...)".
fn (e Subquery) plan_column(mut c Compiler) !SubqueryPlan {
	plan := e.plan(mut c)!
	// A local, because -autofree does not free a call result that is a part
	// of an expression.
	columns := plan.plan.columns()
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
	columns := plan.plan.columns()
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

	// The function is manualfree, so it frees the key. It also reads the
	// results in place, because a local would be a copy of all the rows.
	mut key := ''
	defer {
		$if autofree {
			unsafe { key.free() }
		}
	}
	outer := voidptr(plan.outer)
	if !isnil(outer) {
		if outer !in conn.outer_results {
			conn.outer_results[outer] = OuterResults{}
		}
		if !unsafe { conn.outer_results[outer].disabled } {
			key = outer_key(mut conn, plan.outer)!
			// The pointer is only for the read, because the map moves its
			// values when it grows. The rows are a copy, because the caller
			// frees the rows, and the map owns them.
			results := unsafe { &conn.outer_results[outer] }
			if key in results.results {
				return own_array(unsafe { results.results[key] })
			}
		}
	}

	mut p := plan.plan
	rows := p.execute_subquery(mut conn)!

	// vsql can compile an expression of the subquery when it evaluates it (see
	// the comment below). Then the subquery can have an outer reference that
	// is not one of its outer keys, or a non-deterministic function. Thus,
	// vsql does not keep its results after that.
	if key != '' {
		if outer !in conn.outer_results {
			conn.outer_results[outer] = OuterResults{}
		}
		mut results := unsafe { &conn.outer_results[outer] }
		results.disabled = conn.subquery_scopes[conn.subquery_scopes.len - 1].varies
		if !results.disabled && results.results.len < max_outer_results
			&& results.rows + rows.len <= max_outer_rows {
			// A copy (like subquery_results below), because the caller
			// gets these rows.
			results.results[key] = own_array(rows)
			results.rows += rows.len
		}
	}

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
	columns := plan.plan.columns()
	column := unsafe { &columns[0] }
	// A local, because -autofree does not free a call result that a for-in
	// loop reads. Indexes, because it does not free the copy of each row.
	rows := run_subquery(mut conn, plan, data)!
	// The capacity, because -autofree does not free the buffer that the list
	// outgrows.
	mut values := []Value{cap: rows.len}
	for i in 0 .. rows.len {
		values << rows[i].get_column(column)!
	}

	return values
}

// subquery_rows runs the plan of a subquery and returns the values of every
// row.
fn subquery_rows(mut conn Connection, plan SubqueryPlan, data Row) ![][]Value {
	// A local, because -autofree does not free a call result that is an
	// argument.
	rows := run_subquery(mut conn, plan, data)!
	return row_values(plan, rows)
}

// row_values are the values of every row of a subquery (see run_subquery).
fn row_values(plan SubqueryPlan, rows []Row) ![][]Value {
	columns := plan.plan.columns()
	mut values := [][]Value{cap: rows.len}
	for row in rows {
		mut one := []Value{cap: columns.len}
		for column in columns {
			one << row.get_column(column)!
		}
		values << one
	}

	return values
}

// compile is a <scalar subquery>. It is NULL when there are no rows.
//
// ISO/IEC 9075-2:2023, 7.19, <subquery>, Syntax Rules, 2 and 5
// ISO/IEC 9075-2:2023, 7.19, <subquery>, General Rules, 3
fn (e Subquery) compile(mut c Compiler) !BoundExpr {
	// A local, because -autofree frees a local plan (and its scope), but not
	// the result of a call that is an argument.
	plan := e.plan_column(mut c)!
	return compile_scalar_subquery(plan)
}

fn compile_scalar_subquery(plan SubqueryPlan) BoundExpr {
	columns := plan.plan.columns()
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
	columns := plan.plan.columns()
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
		drop_values(&conn.row_subquery_values)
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

// push_subquery_scope puts a copy of scope on top of
// Connection.subquery_scopes. The stack lives longer than the statement. The
// stack owns the copy, and pop_subquery_scope frees it. The caller frees or
// keeps scope. It is manualfree, so that -autofree does not free the copy.
@[manualfree]
fn (mut conn Connection) push_subquery_scope(scope SubqueryScope) {
	own := scope.clone()
	unsafe { conn.subquery_scopes.push_many(&own, 1) }
}

// pop_subquery_scope removes the scope on top of Connection.subquery_scopes.
// -autofree frees it (see SubqueryScope.free) when the function returns.
fn (mut conn Connection) pop_subquery_scope() {
	scope := conn.subquery_scopes.pop()
	_ = scope
}
