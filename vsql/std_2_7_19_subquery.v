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

fn new_subquery(query QueryExpression) Subquery {
	return Subquery{&query}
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
// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 8
struct SubqueryScope {
	tables  map[string]&Table
	context Identifier
	// parameters is true when this is the scope of the parameters of a
	// procedure (see SqlProcedure.enter_parameters) and not a query. Then row
	// has their values, and a reference to one is a constant (see
	// Identifier.compile_outer).
	parameters bool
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
// these scopes (an outer reference). These functions change the stack:
//
// - enter_scope adds the scope of a subquery, and leave_scope removes it.
// - keep_scopes hides the inner scopes, and returns the stack to put back.

fn (mut conn Connection) enter_scope(scope SubqueryScope) {
	conn.subquery_scopes << scope
}

fn (mut conn Connection) leave_scope() SubqueryScope {
	return conn.subquery_scopes.pop()
}

// keep_scopes keeps only the first depth scopes. Then a column of a hidden
// query is not an outer reference. It returns the stack before the change.
fn (mut conn Connection) keep_scopes(depth int) []SubqueryScope {
	previous := conn.subquery_scopes.clone()
	conn.subquery_scopes = previous[..depth].clone()
	return previous
}

// A TrialState has what a trial changes in the connection (see begin_trial).
struct TrialState {
	subquery_scopes []SubqueryScope
	subquery_tables []string
	warnings_muted  bool
	warning_count   u64
}

// begin_trial starts a trial. In a trial, vsql compiles an expression only to
// learn about it, and this must not change the connection. A trial hides all of
// the scopes, so a column of a different query is an unknown column. Call
// end_trial with the result at the end of the trial.
fn (mut conn Connection) begin_trial() TrialState {
	state := TrialState{
		subquery_scopes: conn.subquery_scopes
		subquery_tables: conn.subquery_tables.clone()
		warnings_muted:  conn.mute_warnings()
		warning_count:   conn.warning_count
	}
	conn.subquery_scopes = []
	return state
}

// end_trial puts back what the trial changed.
fn (mut conn Connection) end_trial(state TrialState) {
	conn.subquery_scopes = state.subquery_scopes
	conn.subquery_tables = state.subquery_tables.clone()
	conn.warnings_muted = state.warnings_muted
	conn.warning_count = state.warning_count
}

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
		if !conn.subquery_scopes[j].outer_keys.any(it.scope == i && it.name == name) {
			conn.subquery_scopes[j].outer_keys << OuterKey{i, name, expr}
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
		value := outer.expr.eval(mut conn, conn.subquery_scopes[outer.scope].row, map[string]Value{})!
		text := '${value.typ} ${value.is_null} ${value.str()}'
		key << '${text.len}:${text}'
	}

	return key.join('')
}

// SubqueryPlan is the plan of a subquery, and the scope of its evaluation.
// contains_agg is true if the subquery has an aggregate function of the
// containing query, which makes that query grouped.
struct SubqueryPlan {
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
	outer_aggregates := c.conn.subquery_scopes.map(it.aggregates.len)
	c.conn.enter_scope(scope)
	plan_id := create_query_expression_plan(*e.query, c.params, mut c.conn, Correlation{}) or {
		c.conn.leave_scope()
		return err
	}
	plan := c.conn.plan(plan_id)

	// The aggregate functions of this query are calculated with its other
	// aggregate functions (see GroupOperation).
	planned := c.conn.leave_scope()
	aggregates := planned.aggregates
	c.aggregates << aggregates

	mut varies := planned.varies || aggregates.len > 0
	mut outer_aggregate := false
	for i, count in outer_aggregates {
		if c.conn.subquery_scopes[i].aggregates.len > count {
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
	if varies && !planned.nondeterministic && aggregates.len == 0 && !outer_aggregate
		&& planned.outer_keys.len > 0
		&& c.conn.optimization_enabled(optimization_subquery_outer_cache) {
		outer = &OuterCache{planned.outer_keys}
	}

	return SubqueryPlan{plan, scope, aggregates.len > 0, query, outer}
}

// plan_column is plan for a subquery that must have one column, such as for
// "x IN (SELECT ...)".
fn (e Subquery) plan_column(mut c Compiler) !SubqueryPlan {
	plan := e.plan(mut c)!
	if plan.plan.columns().len != 1 {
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
	if plan.plan.columns().len != degree {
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
fn run_subquery(mut conn Connection, plan SubqueryPlan, data Row) ![]Row {
	cache := plan.query != unsafe { nil }
	if cache {
		if result := conn.subquery_results[plan.query] {
			if !result.varies {
				return result.rows
			}
		}
	}

	conn.enter_scope(SubqueryScope{
		...plan.scope
		row: data
	})
	defer {
		conn.leave_scope()
	}

	mut key := ''
	if !isnil(plan.outer) {
		results := conn.outer_results[voidptr(plan.outer)] or { OuterResults{} }
		if !results.disabled {
			key = outer_key(mut conn, plan.outer)!
			if rows := results.results[key] {
				return rows
			}
		}
	}

	// vsql can keep the rows (see below), so these can be the only warnings of
	// the subquery. Thus, they are not muted, also when it gives the range of a
	// key (see KeyOperation.ranges).
	muted := conn.warnings_muted
	conn.warnings_muted = false
	defer {
		conn.warnings_muted = muted
	}

	mut p := plan.plan
	rows := p.execute_subquery(mut conn)!

	// vsql can compile an expression of the subquery when it evaluates it (see
	// the comment below). Then the subquery can have an outer reference that
	// is not one of its outer keys, or a non-deterministic function. Thus,
	// vsql does not keep its results after that.
	if key != '' {
		mut results := conn.outer_results[voidptr(plan.outer)] or { OuterResults{} }
		results.disabled = conn.subquery_scopes.last().varies
		if !results.disabled && results.results.len < max_outer_results
			&& results.rows + rows.len <= max_outer_rows {
			results.results[key] = rows
			results.rows += rows.len
		}
		conn.outer_results[voidptr(plan.outer)] = results
	}

	// vsql compiles the expressions of a subquery when it plans the subquery,
	// so it usually finds then that the subquery varies. But vsql can compile
	// an expression only when it evaluates it, so it checks the scope again.
	// After the subquery varies, vsql evaluates it each time for the remaining
	// part of the statement, also if it does not compile the expression again.
	// If nothing marked the subquery, its result does not depend on things that
	// can change, so the result is always the same.
	if cache {
		previous := conn.subquery_results[plan.query] or { SubqueryResult{} }
		conn.subquery_results[plan.query] = SubqueryResult{rows, previous.varies
			|| conn.subquery_scopes.last().varies}
	}

	return rows
}

// subquery_values runs the plan of a subquery and returns the values of the
// first (and only) column of every row.
fn subquery_values(mut conn Connection, plan SubqueryPlan, data Row) ![]Value {
	column := plan.plan.columns()[0]
	mut values := []Value{}
	for row in run_subquery(mut conn, plan, data)! {
		values << row.get_column(column)!
	}

	return values
}

// subquery_rows runs the plan of a subquery and returns the values of every
// row.
fn subquery_rows(mut conn Connection, plan SubqueryPlan, data Row) ![][]Value {
	return row_values(plan, run_subquery(mut conn, plan, data)!)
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
	return compile_scalar_subquery(e.plan_column(mut c)!)
}

fn compile_scalar_subquery(plan SubqueryPlan) BoundExpr {
	typ := plan.plan.columns()[0].typ

	// The op is empty, because it is a subquery.
	return BoundExpr{
		eval_fn:      eval_scalar_subquery
		data:         ScalarSubqueryData{&SubqueryPlan{ ...plan }}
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
				data:         ScalarSubqueryData{&SubqueryPlan{ ...plan }}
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
	conn.row_subquery_values = row_subquery_values(mut conn, d.plan, data)!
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
		return plan.plan.columns().map(Value{
			typ:     it.typ
			is_null: true
		})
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
