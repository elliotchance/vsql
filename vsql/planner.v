// planner.v has the query planner, which finds the best way to get the rows
// of a query, DELETE or UPDATE. A plan is a list of operations. Each operation
// can take rows from the operation before it, and always gives rows to the
// next operation.

module vsql

import time
import math

interface PlanOperation {
	str() string
	// columns returns the columns (and their types) of the result of the
	// operation, which can be different from the columns of its input rows.
	// You can call it before execute(), and more than one time.
	columns() Columns
	// step_stats are what happened when the step ran (see StepStats). It is
	// a method, not a field of the interface. A field of an interface points
	// into the value that it had when it was made.
	step_stats() &StepStats
	// connection is the connection that runs the step. vsql adds the work of
	// the step to its step (see StepWork). It is a method for the same reason
	// as step_stats.
	connection() &Connection
mut:
	execute(row []Row) ![]Row
}

fn create_plan(stmt Stmt, params map[string]Value, mut conn Connection) !PlanId {
	match stmt {
		DeleteStatementSearched {
			return create_delete_plan(stmt, params, mut conn)
		}
		QueryExpression {
			return create_query_expression_plan(stmt, params, mut conn, Correlation{})
		}
		UpdateStatementSearched {
			return create_update_plan(stmt, params, mut conn)
		}
		else {
			// The error has the type of the statement, not the statement. V
			// puts the code that makes the text of a Stmt into this function.
			// That code has a variable for each type of statement. Without
			// optimization, the stack frame of create_plan was 170 KB. Thus, a
			// query on a thread with a 512 KB stack had a stack overflow.
			return sqlstate_xx000('cannot create plan for ${stmt.type_name()}')
		}
	}
}

// PlanMemory has all of the plans that vsql makes for a statement, and the
// operations, the tables and the subqueries that they use. The statement owns it until it ends
// (see end_plans). All other code only borrows these objects.
//
// The plan cache owns the PlanMemory of a plan that it keeps (see
// CachedPlan.memory).
struct PlanMemory {
mut:
	plans []&Plan
	// tables are the tables in a map of tables, such as Compiler.tables. See
	// own_table.
	tables []&Table
	// subqueries are the subqueries of compiled expressions. See
	// box_subquery_plan.
	subqueries []&SubqueryPlan
	// operations are the operations of the plans. See own_operation.
	operations []PlanOperation
}

// PlanId is the position of a plan in PlanMemory.plans. A function that makes a
// plan returns its PlanId, and not a reference. -autofree does not permit it to
// return a reference, because the plan can refer to the parameters of the
// function.
type PlanId = int

// no_plan_id is the PlanId when there is no plan.
const no_plan_id = PlanId(-2)

// own_plan makes the statement the owner of plan, see PlanMemory.
fn (mut conn Connection) own_plan(plan &Plan) &Plan {
	mut owned := unsafe { plan }
	owned.id = conn.memory.plans.len
	conn.memory.plans << owned
	return owned
}

// own_table makes the statement the owner of table, see PlanMemory.
fn (mut conn Connection) own_table(table &Table) &Table {
	conn.memory.tables << table
	return table
}

// own_operation makes the statement the owner of operation, see PlanMemory.
// Thus, more than one plan can have the operation. The planner can also replace
// it in a plan, or not use it.
//
// The statement keeps the operation until it ends. Thus, do not use this for an
// operation that vsql makes for each row or group.
fn (mut conn Connection) own_operation[T](operation &T) &T {
	conn.memory.operations << PlanOperation(operation)
	return operation
}

// plan returns the plan of the statement that runs now with id.
fn (conn &Connection) plan(id PlanId) &Plan {
	if id == kept_plan_id {
		return conn.plan_cache.running_plan
	}
	return conn.memory.plans[id]
}

// new_plan returns an empty plan, see PlanMemory.
fn (mut conn Connection) new_plan() &Plan {
	return conn.own_plan(&Plan{})
}

// new_operation_plan returns a plan with only operation, see PlanMemory.
fn (mut conn Connection) new_operation_plan(operation PlanOperation) &Plan {
	return conn.own_plan(&Plan{
		operations: [operation]
	})
}

// end_plans forgets the plans of the outermost statement when it ends.
// vsql.last_explain keeps the plan that it shows.
fn (mut conn Connection) end_plans() {
	conn.memory = &PlanMemory{}
}

fn create_basic_plan(body SimpleTable, params map[string]Value, mut conn Connection, allow_virtual bool, correlation Correlation) !(PlanId, map[string]&Table) {
	match body {
		QuerySpecification {
			return create_select_plan(body, params, mut conn, allow_virtual)
		}
		// VALUES
		[]RowValueConstructor {
			mut plan := conn.new_plan()

			plan.operations << new_values_operation(body, correlation, mut
				conn, params)!

			return plan.id, map[string]&Table{}
		}
		SetOperation {
			// Only a query specification that is the whole query can contain a
			// NEXT VALUE FOR, not one on a side of a UNION, EXCEPT or
			// INTERSECT.
			//
			// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 1
			next_value_not_allowed := conn.next_value_not_allowed
			if next_value_not_allowed == '' {
				conn.next_value_not_allowed = body.op
			}
			defer {
				conn.next_value_not_allowed = next_value_not_allowed
			}

			mut plan := conn.new_plan()
			before_left := conn.recursive_reads
			left := conn.plan(create_query_expression_plan(*body.left, params, mut conn, Correlation{})!)
			before_right := conn.recursive_reads
			right := conn.plan(create_query_expression_plan(*body.right, params, mut conn, Correlation{})!)

			// In its own query, a different query cannot remove the rows of a
			// WITH RECURSIVE query, or only some of its duplicates.
			//
			// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.j.ix.5.D
			// and 3.j.ix.5.E
			reads_left := before_right > before_left
			reads_right := conn.recursive_reads > before_right
			if body.op == 'EXCEPT' && reads_right {
				return sqlstate_42601('the right side of EXCEPT cannot read a WITH RECURSIVE query in its own query')
			}
			if body.all && body.op != 'UNION' && (reads_left || reads_right) {
				return sqlstate_42601('${body.op} ALL cannot read a WITH RECURSIVE query in its own query')
			}

			// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.af and 1.ag
			left_columns := left.columns()
			right_columns := right.columns()
			for i, left_column in left_columns {
				right_column := right_columns[i] or { continue }
				if (left_column.typ.typ.is_datetime() && right_column.typ.typ.is_datetime()
					&& left_column.typ.has_time_zone() != right_column.typ.has_time_zone())
					|| ((body.op != 'UNION' || !body.all)
						&& (is_nondeterministic_type(left_column.typ) || is_nondeterministic_type(right_column.typ))) {
					conn.check_deterministic('${body.op} of ${left_column.typ} and ${right_column.typ}')!
				}
			}

			plan.operations << new_set_operation_operation(body, left, right, mut conn)!
			plan.subplans['\$1'] = left
			plan.subplans['\$2'] = right

			return plan.id, map[string]&Table{}
		}
		ParenthesizedQueryExpression {
			return create_query_expression_plan(*body.expr, params, mut conn, correlation)!, map[string]&Table{}
		}
	}
}

fn create_select_plan(body QuerySpecification, params map[string]Value, mut conn Connection, allow_virtual bool) !(PlanId, map[string]&Table) {
	from_clause := body.table_expression.from_clause
	recursive_reads := conn.recursive_reads

	mut plan := conn.new_plan()
	mut tables := map[string]&Table{}

	match from_clause {
		TablePrimary {
			if body.without_from {
				// The table is in scope, even though it has no columns, so that a
				// column reference is an unknown column.
				table := Table{
					name: Identifier{
						custom_id: '\$1'
					}
				}
				plan.operations << conn.own_operation(&SingleRowOperation{
					conn: conn
				})
				tables[table.name.id()] = conn.own_table(&Table{
					...table
				})
			} else {
				table_plan_id, table := create_select_plan_without_join(body, from_clause,
					params, mut conn, allow_virtual, true, true)!
				table_plan := conn.plan(table_plan_id)
				plan = table_plan
				tables[table.name.id()] = conn.own_table(&Table{
					...table
					columns: table.result_columns()
				})
			}
		}
		QualifiedJoin {
			// Q305-03 can change the order of the tables of a comma join. The
			// range variables stay in the order after FROM, which is the order
			// of the columns of "SELECT *".
			if join, names := comma_join_order(body, from_clause, params, mut conn, allow_virtual) {
				plan = conn.plan(create_join_plan(body, join, params, mut conn, allow_virtual, mut
					tables, true)!)
				mut ordered := map[string]&Table{}
				for name in names {
					if table := tables[name] {
						ordered[name] = table
					}
				}
				tables = ordered.move()
				plan.add_optimization(plan.operations.len - 1, optimization_comma_join_order)
			} else {
				plan = conn.plan(create_join_plan(body, from_clause, params, mut conn, allow_virtual, mut
					tables, true)!)
			}

			// The WHERE clause applies to the joined rows, so vsql applies it
			// after the join. vsql also uses it to read fewer rows of the
			// tables that are never NULL-extended. It is also part of the
			// condition of a comma join (see create_join_plan).
			add_where_plan(mut plan, body, params, mut conn, tables, [])!
		}
	}

	// GROUP BY. An asterisk is the same as a list of all of the columns, so
	// each column must be a grouping column.
	mut select_exprs := []DerivedColumn{}
	match body.exprs {
		[]SelectSublist {
			for item in body.exprs {
				match item {
					DerivedColumn {
						select_exprs << item
					}
					QualifiedAsteriskExpr {
						for table in qualified_asterisk_tables(item, mut conn, tables)! {
							conn.flag_asterisk(table)
							for column in table.columns {
								select_exprs << column_derived_column(mut conn, column)
							}
						}
					}
				}
			}
		}
		AsteriskExpr {
			for _, table in tables {
				conn.flag_asterisk(table)
				for column in table.columns {
					select_exprs << column_derived_column(mut conn, column)
				}
			}
		}
	}

	has_aggregate := add_group_by_plan(mut plan, body.table_expression.group_clause,
		body.table_expression.having_clause, select_exprs, params, mut conn, tables)!

	// A query that reads a WITH RECURSIVE query in its own query can read it
	// only one time (it is linearly recursive). It cannot have an aggregate
	// function in its select list or HAVING. There are no window functions.
	//
	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.j.ix.5.C,
	// 3.j.ix.5.C.I, 3.j.ix.5.C.II and 3.j.x
	reads := conn.recursive_reads - recursive_reads
	if reads > 1 {
		return sqlstate_42601('a query can only read a WITH RECURSIVE query once in its own query')
	}
	if reads > 0 && has_aggregate {
		return sqlstate_42601('a query that reads a WITH RECURSIVE query in its own query cannot use an aggregate function')
	}

	if has_aggregate && from_clause is TablePrimary {
		use_min_max_key(mut plan, body, select_exprs, params, mut conn, tables)!
	}

	if body.distinct {
		// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.ab
		for column in plan.columns() {
			if is_nondeterministic_type(column.typ) {
				conn.check_deterministic('SELECT DISTINCT of ${column.typ}')!
			}
		}
		plan.operations << new_distinct_operation(mut conn, params, body.exprs, tables,
			plan.columns())!
	}

	return plan.id, tables
}

// create_join_plan joins two table references. Each side can also be a join,
// such as "t1 LEFT JOIN t2 ON ... LEFT JOIN t3 ON ...". It adds each table
// that it uses to tables.
//
// The join condition can see only the tables of this join. The other tables
// in FROM are not in scope, such as t1 in "FROM t1, t2 JOIN t3 ON ...".
//
// ISO/IEC 9075-2:2023, 7.5, <from clause>, Syntax Rules, 2
//
// preserved is true when an outer join that contains this join never makes
// NULL-extended rows of it. Thus, a row that this join does not include cannot
// be in the result of the FROM clause. Then vsql can use the WHERE clause to
// read fewer rows of a table on a side of the join that is also not
// NULL-extended. vsql still applies the WHERE clause to all of the joined
// rows (see create_table_reference_plan).
fn create_join_plan(body QuerySpecification, join QualifiedJoin, params map[string]Value, mut conn Connection, allow_virtual bool, mut tables map[string]&Table, preserved bool) !PlanId {
	outside_join := tables.keys()

	mut plan := conn.new_plan()
	before_left := tables.keys()
	first_table := tables.len
	reads_before_left := conn.recursive_reads
	left := conn.plan(create_table_reference_plan(body, join.left_table,
		params, mut conn, allow_virtual, mut tables, preserved && join.join_type !in [
			.right,
			.full,
		])!)
	before_right := tables.keys()
	reads_before_right := conn.recursive_reads
	lateral_hidden := conn.lateral_hidden.clone()
	if join.join_type in [.right, .full] {
		conn.lateral_hidden << before_right.filter(it !in before_left)
	}
	right := conn.plan(create_table_reference_plan(body, join.right_table,
		params, mut conn, allow_virtual, mut tables, preserved && join.join_type !in [
			.left,
			.full,
		])!)
	conn.lateral_hidden = lateral_hidden

	// In its own query, a WITH RECURSIVE query cannot be on the NULL-extended
	// side of an outer join (also a NATURAL join).
	//
	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.j.ix.5.F,
	// 3.j.ix.5.F.I, 3.j.ix.5.F.II, 3.j.ix.5.F.III, 3.j.ix.5.G, 3.j.ix.5.G.I,
	// 3.j.ix.5.G.II and 3.j.ix.5.G.III
	reads_left := reads_before_right > reads_before_left
	reads_right := conn.recursive_reads > reads_before_right
	if (join.join_type in [.left, .full] && reads_right)
		|| (join.join_type in [.right, .full] && reads_left) {
		return sqlstate_42601('a WITH RECURSIVE query cannot be read in its own query on the side of an outer join that has NULLs added')
	}
	left_columns := left.columns()
	right_columns := right.columns()
	plan.subplans['\$1'] = left
	plan.subplans['\$2'] = right

	range_variable := '\$USING${tables.len}'
	mut common_columns := []CommonColumn{}
	mut specification := match join.specification {
		BooleanValueExpression {
			join.specification
		}
		NaturalJoin {
			common_columns = new_common_columns(natural_join_columns(left_columns, right_columns),
				join.join_type, left_columns, right_columns, range_variable)!
			join_equalities(common_columns, mut conn)
		}
		[]Identifier {
			common_columns = new_common_columns(join.specification, join.join_type, left_columns,
				right_columns, range_variable)!
			join_equalities(common_columns, mut conn)
		}
	}

	mut join_tables := tables.clone()
	for name in outside_join {
		join_tables.delete(name)
	}

	// A WHERE condition that compares a column of each side can also be a
	// condition of a comma join (or CROSS JOIN), which is an INNER join. Then
	// the join can use a key or a hash table for it, instead of making every
	// pair of rows (see add_where_join_condition).
	mut where_join_condition := false
	if join.cross && preserved && conn.optimization_enabled(optimization_where_join_condition) {
		specification, where_join_condition = add_where_join_condition(specification, body,
			params, left_columns, right_columns, mut conn)
	}

	// Like WHERE, vsql compiles the condition to find errors when there are no
	// rows. An aggregate function of an outer query (which is a value here) is
	// permitted.
	//
	// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 6
	// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
	mut c := Compiler{
		conn:   conn
		params: params
		tables: join_tables
		clause: .join_condition
	}
	check_no_aggregate(c.compile_boolean(specification)!.contains_agg,
		'a join condition')!

	left_names := before_right.filter(it !in before_left)
	right_names := tables.keys().filter(it !in before_right)
	// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 5
	lateral := join.join_type in [.inner, .left] && contains_json_table(join.right_table)
	side := choose_join_side(join, left, right, lateral, conn)
	lookup, outer_is_right := find_join_lookup(join, side, left_names, right_names, specification,
		lateral, tables, params, mut conn, allow_virtual)
	mut scan_plan := ?&Plan(none)
	if l := lookup {
		// EXPLAIN shows the lookup instead of reading the whole table.
		mut inner_plan := if outer_is_right { left } else { right }
		scan_plan = inner_plan.use_lookup(l, mut conn)
	}

	// The tables on the side that is not preserved can be all NULLs, for all
	// declared types of their columns.
	if join.join_type in [.right, .full] {
		add_possible_nulls(left_names, mut tables, mut conn)
	}
	if join.join_type in [.left, .full] {
		add_possible_nulls(right_names, mut tables, mut conn)
	}

	mut join_operation := new_join_operation(left_columns, join.join_type, right_columns,
		specification, common_columns, params, mut conn, plan, join_tables, lookup, lateral,
		outer_is_right)
	join_operation.scan_plan = scan_plan
	join_operation.fewer_rows_first = side == .right_has_fewer_rows && outer_is_right
	plan.operations << join_operation
	if where_join_condition {
		plan.add_optimization(plan.operations.len - 1, optimization_where_join_condition)
	}

	if common_columns.len > 0 {
		tables = add_common_columns_range_variable(tables, first_table, range_variable,
			common_columns, mut conn)
	}

	return plan.id
}

// JoinSide is the side of a join that vsql reads first, and why. When the
// other side has no lookup, vsql reads the left side first (see
// find_join_lookup).
enum JoinSide {
	left
	// right is a RIGHT join, which keeps all of the rows of the right side.
	right
	// right_has_key is an INNER join where only the right side has a key that
	// the WHERE clause can use. vsql reads the rows of the right side first. For
	// each of them, it finds the rows of the left side with a lookup, and does
	// not read all of the left side. An example is "FROM t1 JOIN t2 ON
	// t1.x = t2.y WHERE t2.z = 1", with a PRIMARY KEY on x and an index on z
	// (see Q305-01).
	right_has_key
	// right_has_fewer_rows is an INNER join where the statistics estimate fewer
	// rows for the right side (see Q305-02). Thus, the join finds the rows of
	// the larger side with fewer lookups.
	right_has_fewer_rows
}

// choose_join_side is the side of the join that vsql reads first. left and
// right are the plans of the sides.
fn choose_join_side(join QualifiedJoin, left &Plan, right &Plan, lateral bool, conn &Connection) JoinSide {
	if join.join_type == .right {
		return .right
	}
	if join.join_type != .inner || lateral {
		return .left
	}
	if reads_by_key(right) && !reads_by_key(left)
		&& conn.optimization_enabled(optimization_join_order) {
		return .right_has_key
	}
	if !conn.keep_join_order && conn.optimization_enabled(optimization_join_order_rows)
		&& has_fewer_rows(right, left) {
		return .right_has_fewer_rows
	}

	return .left
}

// find_join_lookup returns the lookup that finds the rows of the inner side for
// each row of the outer side, if there is one. It also returns true if the outer
// side is the right side.
//
// A FULL join needs all of the rows of the right side to find the rows that did
// not match. Thus, it does not use a lookup. A JSON_TABLE on the right side of
// an INNER or LEFT join can refer to the left side. Thus, vsql reads the right
// side again for each row of the left side (lateral).
fn find_join_lookup(join QualifiedJoin, side JoinSide, left_names []string, right_names []string, specification BooleanValueExpression, lateral bool, tables map[string]&Table, params map[string]Value, mut conn Connection, allow_virtual bool) (?JoinLookup, bool) {
	if join.join_type == .full || lateral {
		return none, false
	}
	if side != .left {
		lookup := join_lookup(join.left_table, left_names, right_names, specification,
			tables, params, mut conn, allow_virtual)
		if lookup != none || side == .right {
			return lookup, true
		}
	}

	return join_lookup(join.right_table, right_names, left_names, specification, tables,
		params, mut conn, allow_virtual), false
}

// use_lookup changes the plan of the inner side of a join, so that it reads its
// table with the lookup. It returns a plan that reads all of the table in the
// same order as the lookup, if there is one (see JoinOperation.scan_plan).
fn (mut plan Plan) use_lookup(l JoinLookup, mut conn Connection) ?&Plan {
	mut scan_plan := ?&Plan(none)
	if l.table.name.id() == l.base_table.name.id() {
		// A PRIMARY KEY lookup reads the rows in the same order as reading
		// the table. Thus, the join can read the table instead, see
		// JoinOperation.scan_plan.
		if l.operation.index == none && plan.operations.len == 1
			&& plan.subplans.len == 0 {
			mut scan := conn.new_plan()
			scan.operations = plan.operations.clone()
			scan.params = plan.params
			scan_plan = scan
		}
		plan.operations[0] = l.operation
	} else {
		// The TableOperation gets its rows from its own subplans, which
		// are the subplans of plan. The lookup replaces the table
		// there (below). Thus, the TableOperation of scan_plan needs its
		// own subplans, or it would read the table with the lookup
		// (without a row, so it would read all of the rows).
		first := plan.operations[0]
		if l.operation.index == none && plan.operations.len == 1
			&& plan.subplans.len == 1 && first is TableOperation {
			if table_plan := plan.subplans[l.table.name.id()] {
				subplans := {
					l.table.name.id(): table_plan
				}
				mut scan := conn.new_operation_plan(conn.own_operation(&TableOperation{
					...first as TableOperation
					subplans: subplans
				}))
				scan.params = plan.params
				scan.subplans = subplans.clone()
				scan_plan = scan
			}
		}
		plan.subplans[l.table.name.id()] = conn.new_operation_plan(l.operation)
	}

	return scan_plan
}

// add_possible_nulls changes the tables with the names, so that each of their
// columns can be NULL. An outer join does this for the side that is not
// preserved.
fn add_possible_nulls(names []string, mut tables map[string]&Table, mut conn Connection) {
	for name in names {
		if table := tables[name] {
			tables[name] = conn.own_table(&Table{
				...table
				columns: possibly_nullable_columns(table.columns)
			})
		}
	}
}

// add_where_join_condition adds the WHERE conditions to the join condition. A
// condition is added when it compares a column of one side of a join with a
// column of the other side. It returns the condition and true if it added one.
//
// They are conditions of the join too, so the join can use a key or a hash
// table for them (see join_lookup and join_hash_keys). Thus, it does not make
// every pair of rows. It is only for an INNER join, which does not make
// NULL-extended rows (see create_join_plan). The condition of an INNER join is
// the same as a WHERE condition. vsql still applies the WHERE clause after the
// join.
fn add_where_join_condition(specification BooleanValueExpression, body QuerySpecification, params map[string]Value, left_columns Columns, right_columns Columns, mut conn Connection) (BooleanValueExpression, bool) {
	// The specification of a comma join is always TRUE (see new_cross_join), so
	// the equalities are the whole condition.
	where := body.table_expression.where_clause or { return specification, false }

	mut term := ?BooleanTerm(none)
	for factor in and_factors(where) {
		if !is_join_equality(factor, left_columns, right_columns, params) {
			continue
		}
		term = if t := term {
			new_boolean_and(conn.plan_ref(t), factor)
		} else {
			BooleanTerm{
				factor: factor
			}
		}
	}

	t := term or { return specification, false }
	return BooleanValueExpression{
		term: t
	}, true
}

// is_join_equality is true when test is "column = column". One column is on the
// left side of the join and the other is on the right side.
fn is_join_equality(test BooleanTest, left_columns Columns, right_columns Columns, params map[string]Value) bool {
	if _ := test.value {
		return false
	}
	if test.inverse {
		return false
	}
	primary := *test.expr
	if primary !is ComparisonPredicate {
		return false
	}
	comparison := primary as ComparisonPredicate
	if comparison.op != .equal {
		return false
	}
	left_side, _ := join_side(comparison.left, left_columns, right_columns, params)
	right_side, _ := join_side(comparison.right, left_columns, right_columns, params)

	return (left_side == 1 && right_side == 2) || (left_side == 2 && right_side == 1)
}

// A CommaJoinTable is a table of a comma join, with the plan that reads it
// alone (see comma_join_order).
struct CommaJoinTable {
	reference TablePrimary
	plan      &Plan
	// names are the range variables of the table.
	names []string
}

// An ExtraPlanState has what an extra plan changes in the connection (see
// begin_extra_plan).
struct ExtraPlanState {
	recursive_reads int
	warnings_muted  bool
	warning_count   u64
}

// begin_extra_plan starts an extra plan, which is another plan of a query that
// vsql plans one time anyway. It does not count the reads of a WITH RECURSIVE
// query (see Connection.recursive_reads) or add warnings. Call end_extra_plan
// with the result at the end.
fn (mut conn Connection) begin_extra_plan() ExtraPlanState {
	return ExtraPlanState{
		recursive_reads: conn.recursive_reads
		warnings_muted:  conn.mute_warnings()
		warning_count:   conn.warning_count
	}
}

// end_extra_plan puts back what the extra plan changed.
fn (mut conn Connection) end_extra_plan(state ExtraPlanState) {
	conn.recursive_reads = state.recursive_reads
	conn.warnings_muted = state.warnings_muted
	conn.warning_count = state.warning_count
}

// create_pushed_query_plan is the plan of a query that has the conditions of
// the query that contains it (see pushed_down_query).
fn create_pushed_query_plan(query QueryExpression, params map[string]Value, mut conn Connection, correlation Correlation) !PlanId {
	state := conn.begin_extra_plan()
	defer {
		conn.end_extra_plan(state)
	}
	return create_query_expression_plan(query, params, mut conn, correlation)!
}

// create_pushed_view_plan is the plan of the query of a view that has the
// conditions of the query that reads the view (see pushed_down_query).
fn create_pushed_view_plan(mut conn Connection, name Identifier, query QueryExpression, params map[string]Value) !PlanId {
	state := conn.begin_extra_plan()
	defer {
		conn.end_extra_plan(state)
	}
	return view_query_plan_without_usage(mut conn, name, query, params)!
}

// comma_join_order changes the order of the tables of a comma join (or CROSS
// JOIN) of three or more tables (see Q305-03). It returns the new join and the
// range variables of the tables in their order after FROM. It is none when
// the order does not change.
//
// Q305-01 and Q305-02 can only change the order of the two sides of each
// join. A comma join is left associative, such as "((t1, t2), t3), t4". Thus,
// when only t4 has a key for the WHERE clause, they cannot read t4 first. An
// INNER join of tables can join them in any order, with the same rows. Thus,
// vsql starts with the table that has a key for the WHERE clause. Then it
// joins each next table that it can find by a key, with the equalities of the
// WHERE clause (see add_where_join_condition and join_lookup).
//
// Each table must be a stored table (not a view or a derived table), because
// vsql plans each table two times.
fn comma_join_order(body QuerySpecification, join QualifiedJoin, params map[string]Value, mut conn Connection, allow_virtual bool) ?(QualifiedJoin, []string) {
	if conn.keep_join_order || !conn.optimization_enabled(optimization_comma_join_order) {
		return none
	}

	mut references := []TablePrimary{}
	mut node := TableReference(join)
	for {
		match node {
			QualifiedJoin {
				if !node.cross {
					return none
				}
				right := *node.right_table
				if right !is TablePrimary {
					return none
				}
				references.prepend(right as TablePrimary)
				node = *node.left_table
			}
			TablePrimary {
				references.prepend(node)
				break
			}
		}
	}
	if references.len < 3 {
		return none
	}

	// The plans of the tables here are only to choose the order. Thus, they do
	// not count the reads of a WITH RECURSIVE query (see
	// Connection.recursive_reads) or add warnings.
	state := conn.begin_extra_plan()
	defer {
		conn.end_extra_plan(state)
	}

	mut tables := map[string]&Table{}
	mut items := []CommaJoinTable{}
	for reference in references {
		name := match reference.body {
			Identifier { reference.body }
			QueryExpression, TableFunction, RecursiveQueryReference, JsonTable { return none }
		}
		if _, _ := conn.find_view(name) {
			return none
		}
		resolved := conn.resolve_table_identifier(name, allow_virtual) or { return none }
		catalog := conn.catalogs[resolved.catalog_name] or { return none }
		if resolved.storage_id() !in catalog.storage.tables {
			return none
		}
		before := tables.keys()
		plan_id := create_table_reference_plan(body, reference, params, mut conn, allow_virtual, mut
			tables, true) or { return none }
		plan := conn.plan(plan_id)
		items << CommaJoinTable{reference, plan, tables.keys().filter(it !in before)}
	}

	// The first table has a key for the WHERE clause. With statistics, it is
	// the table that has the fewest estimated rows of them.
	mut first := -1
	for i, item in items {
		if reads_by_key(item.plan) && (first < 0 || has_fewer_rows(item.plan, items[first].plan)) {
			first = i
		}
	}
	if first < 0 {
		return none
	}

	mut order := [first]
	mut columns := []Column{}
	columns << items[first].plan.columns()
	for order.len < items.len {
		mut next := -1
		for i, item in items {
			if i in order {
				continue
			}
			specification, joined := add_where_join_condition(true_condition(conn.plan_ref(true_primary())), body,
				params, columns, item.plan.columns(), mut conn)
			if !joined {
				continue
			}
			mut outer_names := []string{}
			for j in order {
				outer_names << items[j].names
			}
			if _ := join_lookup(item.reference, item.names, outer_names, specification,
				tables, params, mut conn, allow_virtual)
			{
				next = i
				break
			}
			if next < 0 {
				next = i
			}
		}
		// When no other table has an equality with the tables before it, the
		// next table is the first other table after FROM (a cross join).
		if next < 0 {
			for i in 0 .. items.len {
				if i !in order {
					next = i
					break
				}
			}
		}
		order << next
		columns << items[next].plan.columns()
	}

	if order == []int{len: items.len, init: index} {
		return none
	}

	mut reordered := conn.new_cross_join(conn.plan_ref[TableReference](items[order[0]].reference),
		conn.plan_ref[TableReference](items[order[1]].reference))
	for i in order[2..] {
		reordered = conn.new_cross_join(conn.plan_ref[TableReference](reordered), conn.plan_ref[TableReference](items[i].reference))
	}
	mut names := []string{}
	for item in items {
		names << item.names
	}

	return reordered, names
}

// join_lookup finds the rows of the inner side of a join (inner_reference) for
// each row of the outer side. The inner side must be a table with an index (or
// PRIMARY KEY) that the join condition can use. An example is an index on y
// for "t1 JOIN t2 ON t2.y = t1.x" (see best_key_operation).
//
// The values that vsql compares with the columns of the index can use only
// the columns of the outer side (the tables in outer_names). inner_names are
// the names of the inner side. It is none when there is no such index, such as
// when the inner side is a derived table or a different join.
fn join_lookup(inner_reference TableReference, inner_names []string, outer_names []string, specification BooleanValueExpression, tables map[string]&Table, params map[string]Value, mut conn Connection, allow_virtual bool) ?JoinLookup {
	inner := match inner_reference {
		TablePrimary { inner_reference }
		QualifiedJoin { return none }
	}
	name := match inner.body {
		Identifier { inner.body }
		QueryExpression, TableFunction, RecursiveQueryReference, JsonTable { return none }
	}

	inner_name := conn.resolve_table_identifier(name, allow_virtual) or { return none }
	table_name_id := inner_name.storage_id()
	mut catalog := conn.catalogs[inner_name.catalog_name] or { return none }
	if (allow_virtual && table_name_id in catalog.virtual_tables)
		|| table_name_id !in catalog.storage.tables {
		return none
	}

	mut value_tables := map[string]&Table{}
	for table_name, outer_table in tables {
		if table_name in outer_names {
			value_tables[table_name] = outer_table
		}
	}
	base_table := catalog.storage.table(table_name_id)
	table := tables[inner_names[0]] or { return none }
	// The lookup reads a range of the key, so it also needs the optimization of
	// that range.
	keys := KeyChoice{
		primary_key: conn.optimization_enabled(optimization_primary_key_join)
			&& conn.optimization_enabled(optimization_primary_key_range)
		indexes:     conn.optimization_enabled(optimization_index_join)
			&& conn.optimization_enabled(optimization_index_range)
	}
	choice := best_key_operation(and_factors(specification), base_table, table,
		value_tables, none, params, keys, mut conn)
	operation := choice.operation or { return none }

	return JoinLookup{base_table, table, operation}
}

// add_common_columns_range_variable moves the common columns of a named columns
// join to a new range variable with an implementation-dependent name. It
// removes them from the range variables of the two sides. Thus, only an
// unqualified name can refer to a common column, and "t.*" does not include it.
// The new range variable is in front of the tables of the join (from
// first_table), because its columns are first in "SELECT *".
//
// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 10.a.ii, 10.f.iv and 11.a.i
fn add_common_columns_range_variable(tables map[string]&Table, first_table int, range_variable string, common_columns []CommonColumn, mut conn Connection) map[string]&Table {
	mut hidden := map[string]bool{}
	for common in common_columns {
		hidden[common.left.name.id()] = true
		hidden[common.right.name.id()] = true
	}

	mut new_tables := map[string]&Table{}
	mut i := 0
	for name, table in tables {
		if i == first_table {
			new_tables[range_variable] = conn.own_table(&Table{
				name:    Identifier{
					custom_id: range_variable
				}
				columns: common_columns.map(it.column)
			})
		}
		new_tables[name] = conn.own_table(&Table{
			...table
			columns: table.columns.filter(it.name.id() !in hidden)
		})
		i++
	}

	return new_tables
}

// reads_stored_table is true when op reads the rows of a table (not a view,
// which vsql reads from a subplan).
// correlated_stored_table is the stored table of a table with a correlation
// name, such as t in "t AS x", when plan only reads the table (see
// create_select_plan_without_join). It is none for a view, which has no key.
fn correlated_stored_table(table_reference TablePrimary, plan &Plan, table Table, mut conn Connection) ?Table {
	body := table_reference.body
	if body !is Identifier || table_reference.correlation.name.sub_entity_name == '' {
		return none
	}
	if _, _ := conn.find_view(body as Identifier) {
		return none
	}
	// add_correlation_plan always reads the table from a subplan.
	subplan := plan.subplans[table.name.id()] or { return none }
	if subplan.operations.len != 1 || !reads_stored_table(subplan.operations[0]) {
		return none
	}

	return (subplan.operations[0] as TableOperation).table
}

// reads_by_key is true when plan reads only some of the rows of its table with
// a key that the WHERE clause chose (see create_table_reference_plan). The key
// can also be in the subplan of a table with a correlation name.
fn reads_by_key(plan &Plan) bool {
	first := plan.operations[0] or { return false }
	if first is KeyOperation {
		return true
	}
	if first is TableOperation && first.table_is_subplan && plan.subplans.len == 1 {
		for _, subplan in plan.subplans {
			return subplan.operations.len > 0 && subplan.operations[0] is KeyOperation
		}
	}

	return false
}

// has_fewer_rows is true when the estimate of the rows of a is smaller than
// the estimate of the rows of b (see estimate_step). It is false when vsql
// does not know an estimate, such as for a table without statistics.
fn has_fewer_rows(a &Plan, b &Plan) bool {
	a_rows := estimated_rows(a) or { return false }
	b_rows := estimated_rows(b) or { return false }

	return a_rows < b_rows
}

// estimated_rows is the estimate of the rows of the last step of plan.
fn estimated_rows(plan &Plan) ?f64 {
	steps := plan.plan_steps()
	last := steps[steps.len - 1] or { return none }

	return last.estimate.rows
}

fn reads_stored_table(op PlanOperation) bool {
	if op is TableOperation {
		return !op.table_is_subplan
	}

	return false
}

fn create_table_reference_plan(body QuerySpecification, table_reference TableReference, params map[string]Value, mut conn Connection, allow_virtual bool, mut tables map[string]&Table, preserved bool) !PlanId {
	match table_reference {
		TablePrimary {
			// A JSON_TABLE can refer to the tables before it, except the
			// tables on the left of a RIGHT or FULL join that contains it.
			//
			// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 20.a
			if table_reference.body is JsonTable {
				conn.lateral_tables = tables.clone()
				for name in conn.lateral_hidden {
					conn.lateral_tables.delete(name)
				}
			}
			plan_id, table := create_select_plan_without_join(body, table_reference,
				params, mut conn, allow_virtual, false, preserved
					&& conn.optimization_enabled(optimization_filter_before_join))!
			mut plan := conn.plan(plan_id)

			// vsql applies the WHERE clause after the join. But when the rows
			// of the table cannot be NULL-extended (see create_join_plan), vsql
			// can use a key. It then reads only the rows that the WHERE clause
			// can be true for. vsql reads a view from a subplan, so a view has
			// no key.
			if preserved && plan.operations.len == 1 {
				first := plan.operations[0]
				if reads_stored_table(first) && table_reference.correlation.name.sub_entity_name == '' {
					choice := key_operation(body, table, table, params, mut conn)
					if operation := choice.read_operation() {
						plan.operations = [operation]
					}
					plan.add_scan_choice(choice, table_reference.correlation.name)
				} else if base_table := correlated_stored_table(table_reference, plan, table, mut
					conn)
				{
					// A table with a correlation name, such as "t AS x", reads
					// the table in a subplan, so that its rows use the new
					// names (see create_select_plan_without_join).
					choice := key_operation(body, base_table, table, params, mut conn)
					if operation := choice.read_operation() {
						plan = conn.new_plan()
						add_correlation_plan(mut plan, table_reference.correlation.name,
							conn.new_operation_plan(operation), table_reference.correlation, params, mut conn)!
					}
					plan.add_scan_choice(choice, table_reference.correlation.name)
				}
			}

			// A row keeps each value by its table and column name, so a query
			// cannot use the same table two times. A correlation name also
			// cannot be the unqualified name of a different table.
			//
			// ISO/IEC 9075-2:2023, 7.5, <from clause>, Syntax Rules, 6.c
			if table.name.id() in tables {
				// Subqueries without a correlation name all use the same name.
				if table.name.custom_id != '' {
					return sqlstate_42601('each subquery in FROM needs its own correlation name')
				}

				return sqlstate_42601('table name ${table.name} specified more than once')
			}
			for _, other in tables {
				if is_same_range_variable(table.name, other.name) {
					return sqlstate_42601('table name ${unqualified_range_variable(table.name)} specified more than once')
				}
			}
			tables[table.name.id()] = conn.own_table(&Table{
				...table
				columns: table.result_columns()
			})
			if preserved {
				add_table_where_plan(mut plan, body, params, mut conn, tables[table.name.id()] or {
					&Table{}
				})
			}

			return plan.id
		}
		QualifiedJoin {
			return create_join_plan(body, table_reference, params, mut conn,
				allow_virtual, mut tables, preserved)
		}
	}
}

// add_table_where_plan filters the rows of one table of a join. It uses the AND
// factors of the WHERE clause that use only the columns of that table. Thus,
// the join has fewer rows to join. The table is never NULL-extended (see
// create_join_plan), so a row that one of these factors is not true for cannot
// be in the result. vsql still applies the whole WHERE clause after the join.
//
// vsql does not use a factor:
//
// - That does not compile with only this table in scope. It uses a different
//   table of the join, or a column of an outer query.
// - That has a subquery, a parameter or a possible source of non-determinism
//   (see Clause.restriction). Thus, the factor has the same value for a row
//   before and after the join.
// - That uses no column. It has the same value for each row.
// - That a key of the table covers.
fn add_table_where_plan(mut plan Plan, body QuerySpecification, params map[string]Value, mut conn Connection, table &Table) {
	if !conn.optimization_enabled(optimization_filter_before_join) {
		return
	}
	where := body.table_expression.where_clause or { return }
	tables := {
		table.name.id(): table
	}

	// Compiling a factor must not change the connection. A warning comes again
	// when vsql compiles the whole WHERE clause.
	muted := conn.mute_warnings()
	scopes := conn.keep_scopes(0)
	defer {
		conn.warnings_muted = muted
		conn.subquery_scopes = scopes
	}

	// A key of the table (see create_table_reference_plan) already reads only
	// the rows that the factors it covers are true for.
	mut covered := []bool{}
	if plan.operations.len == 1 {
		first := plan.operations[0]
		if first is KeyOperation {
			covered = first.covered
		}
	}

	mut term := ?&BooleanTerm(none)
	for i, factor in and_factors(where) {
		if i < covered.len && covered[i] {
			continue
		}

		mut c := Compiler{
			conn:   conn
			params: params
			tables: tables
			clause: .joined_filter
		}
		condition := BooleanValueExpression{
			term: BooleanTerm{
				factor: factor
			}
		}
		compiled := c.compile_boolean(condition) or { continue }
		if compiled.contains_agg || c.check_columns.len == 0 {
			continue
		}
		term = conn.plan_ref(BooleanTerm{
			term:   term
			factor: factor
		})
	}

	filter := term or { return }
	condition := BooleanValueExpression{
		term: *filter
	}
	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
	}
	compiled := c.compile_boolean(condition) or { return }
	last_columns := plan.operations[plan.operations.len - 1].columns()
	mut operation := new_where_operation(condition, params, mut conn, last_columns, tables, [
		compiled,
	], c.folds)
	operation.pushed = plan.pushed_factors
	plan.operations << operation
	plan.add_optimization(plan.operations.len - 1, optimization_filter_before_join)
}

// create_select_plan_without_join reads the rows of one table. When filter is
// true (the table is the whole FROM clause), it also applies the WHERE clause,
// and uses it to choose a primary key lookup.
//
// When push is true, the query of a view or derived table also applies the
// parts of the WHERE clause that it can (see pushed_down_query). It is true
// with filter. It is also true for a table of a join that is never
// NULL-extended (see create_join_plan).
fn create_select_plan_without_join(body QuerySpecification, from_clause TablePrimary, params map[string]Value, mut conn Connection, allow_virtual bool, filter bool, push bool) !(PlanId, Table) {
	mut plan := conn.new_plan()
	mut table := Table{}

	match from_clause.body {
		Identifier {
			if view, catalog_name := conn.find_view(from_clause.body) {
				if !isnil(conn.view_usage) {
					conn.view_usage.add_table(Identifier{
						...view.name
						catalog_name: catalog_name
					})
				}
				return create_view_plan(body, from_clause, view, params, mut conn, catalog_name,
					filter, push)
			}

			// vsql reads a table with a correlation name, such as
			// "t AS x (c1, c2)", like a derived table, so that its rows use the
			// new names.
			if from_clause.correlation.name.sub_entity_name != '' {
				return create_correlated_table_plan(body, from_clause, params, mut conn,
					allow_virtual, filter)
			}

			table = add_table_plan(mut plan, body, from_clause.body, params, mut conn,
				allow_virtual, filter)!
		}
		JsonTable {
			table = json_table_plan(mut plan, from_clause.body, from_clause.correlation,
				params, mut conn)!

			if filter {
				add_only_table_where_plan(mut plan, body, table, params, mut conn, [])!
			}
		}
		TableFunction {
			table = table_function_plan(mut plan, from_clause.body, from_clause.correlation,
				params, mut conn)!

			if filter {
				add_only_table_where_plan(mut plan, body, table, params, mut conn, [])!
			}
		}
		QueryExpression {
			return create_derived_table_plan(body, from_clause, from_clause.body, params, mut
				conn, filter, push)
		}
		RecursiveQueryReference {
			table = add_recursive_query_plan(mut plan, body, from_clause, from_clause.body,
				params, mut conn, filter)!
		}
	}

	return plan.id, table
}

// add_only_table_where_plan adds the operations of the WHERE clause of body to
// plan, when table is the whole FROM clause.
fn add_only_table_where_plan(mut plan Plan, body QuerySpecification, table Table, params map[string]Value, mut conn Connection, covered []bool) ! {
	add_where_plan(mut plan, body, params, mut conn, {
		table.name.id(): conn.own_table(&Table{
			...table
		})
	}, covered)!
}

// create_correlated_table_plan returns the plan that reads a table with a
// correlation name, such as "t AS x (c1, c2)", and the table with its new names.
//
// This is a separate function to keep the stack frame of
// create_select_plan_without_join small, because it calls that function again
// (see add_order_plan).
fn create_correlated_table_plan(body QuerySpecification, from_clause TablePrimary, params map[string]Value, mut conn Connection, allow_virtual bool, filter bool) !(PlanId, Table) {
	mut plan := conn.new_plan()
	subplan_id, base_table := create_select_plan_without_join(body, TablePrimary{
		body: from_clause.body
	}, params, mut conn, allow_virtual, false, false)!
	subplan := conn.plan(subplan_id)
	mut table := add_correlation_plan(mut plan, from_clause.correlation.name,
		subplan, from_clause.correlation, params, mut conn)!
	if !isnil(conn.view_usage) {
		conn.view_usage.add_correlation(table, base_table.name, base_table.column_names())
	}

	// vsql can find the primary key only after the columns have
	// their new names. It then reads the table again with the
	// lookup.
	if filter {
		mut covered := []bool{}
		choice := key_operation(body, base_table, table, params, mut conn)
		if operation := choice.read_operation() {
			plan = conn.new_plan()
			table = add_correlation_plan(mut plan, from_clause.correlation.name,
				conn.new_operation_plan(operation), from_clause.correlation, params, mut conn)!
			covered = choice.covered()
		}
		plan.add_scan_choice(choice, from_clause.correlation.name)

		add_only_table_where_plan(mut plan, body, table, params, mut conn, covered)!
	}

	return plan.id, table
}

// add_table_plan adds the operations that read the table with name to plan, and
// returns the table. It is not a view.
//
// This is a separate function to keep the stack frame of
// create_select_plan_without_join small (see add_order_plan).
fn add_table_plan(mut plan Plan, body QuerySpecification, name Identifier, params map[string]Value, mut conn Connection, allow_virtual bool, filter bool) !Table {
	mut table := Table{}
	mut table_name := conn.resolve_table_identifier(name, allow_virtual)!
	table_name_id := table_name.storage_id()
	mut catalog := conn.catalogs[table_name.catalog_name] or {
		return sqlstate_3d000(table_name.catalog_name)
	}

	if conn.collect_subquery_tables && conn.subquery_scopes.len > 0 {
		conn.subquery_tables << table_name.id()
	}
	// A virtual table (see Connection.create_virtual_table) is not part
	// of the catalog, so the view usage does not include it.
	if !isnil(conn.view_usage) && (table_name_id in catalog.storage.tables
		|| table_name.schema_name in system_schema_names) {
		conn.view_usage.add_table(table_name)
	}

	if allow_virtual && table_name_id in catalog.virtual_tables {
		// The condition above shows that the table is there.
		virtual_table := unsafe { catalog.virtual_tables[table_name_id] }
		plan.operations << conn.own_operation(&VirtualTableOperation{table_name_id, virtual_table, conn.temporary_view(table_name), conn, StepStats{}})
		table = virtual_table.table()
		conn.flag_information_schema_view(table_name)
		if conn.flagging {
			conn.flag(...virtual_table.features)
		}
		if filter {
			add_only_table_where_plan(mut plan, body, table, params, mut conn, [])!
		}
	} else if table_name_id in catalog.storage.tables {
		table = catalog.storage.table(table_name_id)
		conn.flag_subquery_table(table_name)

		mut operation := PlanOperation(conn.own_operation(&TableOperation{table_name, false, table, params, conn, plan.subplans, [], StepStats{}, false, false}))
		mut covered := []bool{}
		mut scan_instead_of_index := false
		if filter {
			choice := key_operation(body, table, table, params, mut conn)
			if key := choice.read_operation() {
				operation = key
				covered = choice.covered()
			} else {
				scan_instead_of_index = choice.scan_instead_of_index
			}
		}
		plan.operations << operation
		if scan_instead_of_index {
			plan.add_optimization(plan.operations.len - 1, optimization_scan_instead_of_index)
		}

		if filter {
			add_only_table_where_plan(mut plan, body, table, params, mut conn, covered)!
		}
	} else {
		return sqlstate_42p01_table(table_name)
	}

	return table
}

// create_derived_table_plan returns the plan that reads query as a derived
// table (or as a WITH query), and the table of its columns.
//
// This is a separate function to keep the stack frame of
// create_select_plan_without_join small (see add_order_plan).
fn create_derived_table_plan(body QuerySpecification, from_clause TablePrimary, query QueryExpression, params map[string]Value, mut conn Connection, filter bool, push bool) !(PlanId, Table) {
	mut plan := conn.new_plan()
	mut table_name := Identifier{
		custom_id: '\$1'
	}

	if from_clause.correlation.name.sub_entity_name != '' {
		table_name = from_clause.correlation.name
	}

	// A derived table also cannot contain a NEXT VALUE FOR.
	//
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 1
	next_value_not_allowed := conn.next_value_not_allowed
	if next_value_not_allowed == '' {
		conn.next_value_not_allowed = 'a derived table'
	}
	defer {
		conn.next_value_not_allowed = next_value_not_allowed
	}

	in_derived_table := conn.in_derived_table
	conn.in_derived_table = true
	defer {
		conn.in_derived_table = in_derived_table
	}

	mut subplan := conn.plan(create_query_expression_plan(query, params, mut
		conn, from_clause.correlation)!)
	subplan.with_result = conn.with_results[from_clause.with_query] or { unsafe { nil } }
	mut table := add_correlation_plan(mut plan, table_name, subplan, from_clause.correlation,
		params, mut conn)!

	// The query can use a key of its table for the WHERE clause, see
	// pushed_down_query. vsql already planned the query one time, so it
	// keeps the warnings and recursive_reads from that time. The WHERE
	// clause cannot change the result of a WITH query that other
	// <query name>s also read (see WithResult.single_read).
	if push && !subplan.shares_result() {
		if pushed, all_pushed, pushed_factors := pushed_down_query(query, subplan,
			body, table, true, params, mut conn)
		{
			mut pushed_subplan := conn.plan(create_pushed_query_plan(pushed, params, mut
				conn, from_clause.correlation)!)
			pushed_subplan.with_result = subplan.with_result

			plan = conn.new_plan()
			plan.where_pushed = all_pushed
			plan.pushed_factors = pushed_factors
			table = add_correlation_plan(mut plan, table_name, pushed_subplan,
				from_clause.correlation, params, mut conn)!
		}
	}

	// A subquery that reads a WITH query by an outer reference reads
	// only the rows of the result that match it (Q103-06).
	if filter && subplan.with_result != unsafe { nil }
		&& conn.optimization_enabled(optimization_with_lookup) {
		mut read := plan.subplans[table_name.id()] or { &Plan{} }
		read.with_lookup = with_lookup(body, table, read.columns(), params, mut
			conn)
	}

	if filter {
		add_only_table_where_plan(mut plan, body, table, params, mut conn, [])!
	}

	return plan.id, table
}

// add_recursive_query_plan adds the operations that read a <query name> of a WITH
// clause to plan, and returns the table of its columns.
//
// This is a separate function to keep the stack frame of
// create_select_plan_without_join small (see add_order_plan).
fn add_recursive_query_plan(mut plan Plan, body QuerySpecification, from_clause TablePrimary, reference RecursiveQueryReference, params map[string]Value, mut conn Connection, filter bool) !Table {
	// A query of the same stratum reads the previous iteration. All
	// other queries read the result of the query, like a derived table
	// when it is not recursive.
	working := reference.working()
	mut correlation := from_clause.correlation
	if correlation.columns.len == 0 {
		correlation = Correlation{
			...correlation
			columns: reference.query.columns
		}
	}
	subplan_id := if working {
		working_table_plan(reference.query, mut conn)!
	} else {
		next_value_not_allowed := conn.next_value_not_allowed
		if next_value_not_allowed == '' {
			conn.next_value_not_allowed = 'a WITH query'
		}
		in_derived_table := conn.in_derived_table
		conn.in_derived_table = true
		defer {
			conn.next_value_not_allowed = next_value_not_allowed
			conn.in_derived_table = in_derived_table
		}

		if reference.query.recursive {
			recursive_query_plan(reference.query, params, mut conn)!
		} else {
			create_query_expression_plan(reference.query.query, params, mut
				conn, correlation)!
		}
	}
	mut subplan := conn.plan(subplan_id)

	if !working {
		subplan.with_result = conn.with_results[from_clause.with_query] or {
			unsafe { nil }
		}
	}
	table := add_correlation_plan(mut plan, correlation.name, subplan, correlation,
		params, mut conn)!

	if filter {
		add_only_table_where_plan(mut plan, body, table, params, mut conn, [])!
	}

	return table
}

// is_same_range_variable returns true if one name is a table, and the other
// name is a correlation name that is the same as its unqualified name. It is
// false for two tables, or two correlation names. The caller compares their
// full names.
//
// ISO/IEC 9075-2:2023, 7.5, <from clause>, Syntax Rules, 5.b and 5.c
fn is_same_range_variable(a Identifier, b Identifier) bool {
	return (a.entity_name != '') != (b.entity_name != '')
		&& unqualified_range_variable(a) == unqualified_range_variable(b)
}

// unqualified_range_variable is the name of a table without its catalog and
// schema, or a correlation name.
fn unqualified_range_variable(name Identifier) string {
	return if name.entity_name != '' { name.entity_name } else { name.sub_entity_name }
}

// add_correlation_plan reads the rows of subplan as the table table_name. A
// derived column list in the correlation renames the columns.
fn add_correlation_plan(mut plan Plan, table_name Identifier, subplan &Plan, correlation Correlation, params map[string]Value, mut conn Connection) !Table {
	plan.subplans[table_name.id()] = subplan

	// A derived column list must have a name for each column, and each name
	// only one time.
	//
	// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 12.b.ii.1
	correlation_columns := correlation.columns
	mut subplan_columns := subplan.columns()
	if correlation.degree > 0 {
		subplan_columns = subplan_columns[..correlation.degree]
	}
	if correlation_columns.len > 0 && correlation_columns.len != subplan_columns.len {
		return sqlstate_42601('ROW provides the wrong number of columns for the correlation')
	}

	mut seen := map[string]bool{}
	for column in correlation_columns {
		if column.sub_entity_name in seen {
			return sqlstate_42601('column ${column.sub_entity_name} is specified more than once')
		}
		seen[column.sub_entity_name] = true
	}

	// Without a derived column list, two columns can have the same name (such
	// as "SELECT a.id, b.id"). The row keeps each of them with a key for its
	// position, and a reference to the name is ambiguous (see
	// is_ambiguous_in).
	//
	// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 12.b.ii.3
	mut names := map[string]int{}
	for col in subplan_columns {
		names[col.name.sub_entity_name]++
	}

	mut columns := []Column{}
	for i, col in subplan_columns {
		name := if correlation_columns.len > 0 {
			correlation_columns[i].sub_entity_name
		} else {
			col.name.sub_entity_name
		}
		// The columns of a view get names like the columns of a table, because
		// a view gets a name like a table (see create_view_plan).
		columns << Column{
			name:           Identifier{
				catalog_name:    table_name.catalog_name
				schema_name:     table_name.schema_name
				entity_name:     if table_name.entity_name != '' {
					table_name.entity_name
				} else {
					table_name.id()
				}
				sub_entity_name: name
				custom_id:       if correlation_columns.len == 0 && names[name] > 1 {
					'${table_name.id()}.${name}\x00${i + 1}'
				} else {
					''
				}
				custom_typ:      col.typ
			}
			typ:            col.typ
			not_null:       col.not_null
			from_aggregate: col.from_aggregate
			features:       col.features
			// A column without a name keeps its implementation-dependent name.
			//
			// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 12.b.ii.3.B
			unnamed:        correlation_columns.len == 0 && col.unnamed
			recursive:      col.recursive
		}
		if conn.collect_columns {
			conn.correlated_columns[columns[i].name.id()] << col.name.id()
		}
	}

	// The value must be in a variable. If it is not, V loses the value
	// (probably a bug in V).
	table := Table{
		name:    table_name
		columns: columns
	}

	plan.operations << conn.own_operation(&TableOperation{table_name, true, table, params, conn, plan.subplans, [], StepStats{}, false, false})

	return table
}

// add_where_plan filters the rows of the last operation with the WHERE clause,
// if there is one. vsql calculates the condition only for each row. Thus, it
// compiles the condition here to find errors also when there are no rows.
//
// covered is true for each part of the AND (see and_factors) that is already
// true for all of the rows of the last operation (a KeyOperation). The filter
// does not include these parts. If all of the parts are covered, there is no
// filter.
fn add_where_plan(mut plan Plan, body QuerySpecification, params map[string]Value, mut conn Connection, tables map[string]&Table, covered []bool) ! {
	if where := body.table_expression.where_clause {
		mut c := Compiler{
			conn:   conn
			params: params
			tables: tables
			clause: .where_clause
		}

		// An aggregate function of an outer query (which is a value here) is
		// permitted.
		//
		// ISO/IEC 9075-2:2023, 7.12, <where clause>, Syntax Rules, 1
		// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
		compiled := c.compile_boolean(where)!
		check_no_aggregate(compiled.contains_agg, 'WHERE')!

		// The filter uses the condition that vsql compiled above, and does not
		// compile it again, unless parts of it are covered.
		mut condition := where
		mut compiled_condition := [compiled]
		if covered.any(it) {
			factors := and_factors(where)
			mut term := ?&BooleanTerm(none)
			for i, factor in factors {
				if !covered[i] {
					term = c.conn.plan_ref(BooleanTerm{
						term:   term
						factor: factor
					})
				}
			}
			uncovered := term or { return }
			condition = BooleanValueExpression{
				term: *uncovered
			}
			compiled_condition = [condition.compile(mut c)!]
		}

		last_columns := plan.operations[plan.operations.len - 1].columns()
		mut operation := new_where_operation(condition, params, mut conn, last_columns,
			tables, compiled_condition, c.folds)
		operation.pushed = plan.pushed_factors
		plan.operations << operation
	}
}

// add_group_by_plan groups the rows for a GROUP BY, or for an aggregate
// function or HAVING without a GROUP BY. It returns true when the select list
// or HAVING contains an aggregate function.
fn add_group_by_plan(mut plan Plan, group_clause []Identifier, having_clause ?BooleanValueExpression, select_exprs []DerivedColumn, params map[string]Value, mut conn Connection, tables map[string]&Table) !bool {
	// The query can have a GROUP BY clause. But if an expression contains an
	// aggregate function (or there is a HAVING), the query has an implicit
	// GROUP BY of all of the rows.
	//
	// ISO/IEC 9075-2:2023, 7.14, <having clause>, Syntax Rules, 1
	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
	}
	mut has_set_function := false
	for e in select_exprs {
		if e.expr.compile(mut c)!.contains_agg {
			has_set_function = true
			break
		}
	}
	has_agg := has_set_function || having_clause != none

	if group_clause.len == 0 && !has_agg {
		return false
	}

	// Each column in the select list must be a grouping column, or be only in
	// an aggregate function. There are no functional dependencies (T301), so
	// no other column is grouped.
	//
	// ISO/IEC 9075-2:2023, 7.14, <having clause>, Conformance Rules, 1 and 2
	mut grouping_columns := []Column{}
	for col in group_clause {
		grouping_columns << group_column(col, tables)!
	}

	c.grouping_columns = grouping_columns
	for e in select_exprs {
		e.expr.compile(mut c)!
	}

	// The HAVING has the same rule, and must be a boolean.
	//
	// ISO/IEC 9075-2:2023, 7.14, <having clause>, Syntax Rules, 3
	if having := having_clause {
		c.clause = .having
		compiled_having := c.compile_boolean(having)!
		has_set_function = has_set_function || compiled_having.contains_agg
		if compiled_having.typ.typ != .is_boolean {
			return sqlstate_42804('in HAVING', 'BOOLEAN', compiled_having.typ.str())
		}
	}

	mut order := []SortSpecification{}
	for col in group_clause {
		primary := conn.plan_ref(BooleanPrimary(BooleanPredicand(NonparenthesizedValueExpressionPrimary(conn.plan_ref(col)))))
		order << SortSpecification{
			expr:        ValueExpression(BooleanValueExpression{
				term: BooleanTerm{
					factor: new_boolean_test(primary, false, none, false)
				}
			})
			is_asc:      true
			nulls_first: true
		}
	}

	// The groups are found with a hash table, and then sorted (see
	// GroupOperation.group_rows). If all of the rows are in the same group (no
	// GROUP BY), vsql does not sort them.
	mut group := new_group_operation(select_exprs, group_clause, having_clause, params, mut
		conn, tables)!
	if group_clause.len > 0 {
		group.order = conn.own_operation(new_order_operation(order, params, conn, plan.columns(),
			tables, {}))
	}
	plan.operations << group

	// The HAVING filters the groups, each of which is now a row.
	//
	// ISO/IEC 9075-2:2023, 7.14, <having clause>, General Rules, 1
	if having := having_clause {
		plan.operations << new_where_operation(having, params, mut conn, plan.columns(),
			tables, [], {})
	}

	return has_set_function
}

fn create_delete_plan(stmt DeleteStatementSearched, params map[string]Value, mut conn Connection) !PlanId {
	select_stmt := QuerySpecification{
		exprs:            AsteriskExpr(true)
		table_expression: conn.plan_ref(TableExpression{
			from_clause:  TablePrimary{
				body:        stmt.table_name
				correlation: Correlation{
					name: stmt.correlation_name
				}
			}
			where_clause: stmt.where
		})
	}

	plan_id, _ := create_select_plan(select_stmt, params, mut conn, false)!
	plan := conn.plan(plan_id)

	return plan.id
}

fn create_update_plan(stmt UpdateStatementSearched, params map[string]Value, mut conn Connection) !PlanId {
	select_stmt := QuerySpecification{
		exprs:            AsteriskExpr(true)
		table_expression: conn.plan_ref(TableExpression{
			from_clause:  TablePrimary{
				body:        stmt.table_name
				correlation: Correlation{
					name: stmt.correlation_name
				}
			}
			where_clause: stmt.where
		})
	}

	plan_id, _ := create_select_plan(select_stmt, params, mut conn, false)!
	plan := conn.plan(plan_id)

	return plan.id
}

fn create_query_expression_plan(stmt QueryExpression, params map[string]Value, mut conn Connection, correlation Correlation) !PlanId {
	// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.ad and 1.ae
	if stmt.offset != none {
		conn.check_deterministic('OFFSET')!
	}
	if stmt.fetch != none {
		conn.check_deterministic('FETCH FIRST')!
	}

	// The ORDER BY gives the peers of WITH TIES, so there must be an ORDER BY.
	//
	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 30
	if fetch := stmt.fetch {
		if fetch.with_ties && stmt.order.len == 0 {
			return sqlstate_42601('FETCH FIRST WITH TIES requires an ORDER BY')
		}
	}

	recursive_query := conn.recursive_query
	conn.recursive_query = unsafe { nil }

	for element in stmt.with_list {
		element.check(params, mut conn)!
	}

	// Each read of a <query name> shares the result of its query.
	mut with_results := []&WithResult{}
	mut with_keys := []voidptr{}
	mut hidden := map[voidptr]&WithResult{}
	for element in stmt.with_list {
		key := element.key()
		with_keys << key
		if previous := conn.with_results[key] {
			hidden[key] = previous
		}
		result := &WithResult{
			single_read: element.with_key != unsafe { nil } && element.with_key.reads == 1
		}
		conn.with_results[key] = result
		with_results << result
	}
	defer {
		for element in stmt.with_list {
			key := element.key()
			if previous := hidden[key] {
				conn.with_results[key] = previous
			} else {
				conn.with_results.delete(key)
			}
		}
	}

	// See Connection.keep_join_order.
	keep_join_order := conn.keep_join_order
	conn.keep_join_order = keep_join_order || stmt.order.len > 0 || stmt.fetch != none
		|| stmt.offset != none
	defer {
		conn.keep_join_order = keep_join_order
	}

	recursive_reads := conn.recursive_reads
	plan_id, tables := if recursive_query != unsafe { nil } {
		create_recursive_union_plan(recursive_query, params, mut conn)!, map[string]&Table{}
	} else {
		create_basic_plan(stmt.body, params, mut conn, true, correlation)!
	}
	mut plan := conn.plan(plan_id)

	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.j.ix.3 and
	// 3.j.ix.4
	if stmt.fetch != none && (recursive_query != unsafe { nil }
		|| conn.recursive_reads > recursive_reads) {
		return sqlstate_42601('a query that reads a WITH RECURSIVE query in its own query cannot have FETCH FIRST')
	}

	plan.add_query_expression_operations(stmt, tables, params, mut conn)!
	plan.with_results = with_results
	if with_results.len > 0 {
		plan.with_keys = with_keys
		plan.with_conn = conn
	}

	return plan.id
}

// add_query_expression_operations adds the operations that come after the body of
// stmt, such as ORDER BY and FETCH FIRST. body_tables are the tables of the body.
//
// This is a separate function so that its variables are not on the stack while
// vsql plans the body (see add_order_plan).
fn (mut plan Plan) add_query_expression_operations(stmt QueryExpression, body_tables map[string]&Table, params map[string]Value, mut conn Connection) ! {
	mut tables := body_tables.clone()

	// Only a query specification has its own tables. For all other queries,
	// the ORDER BY can use only the columns of the result. A sort key can have
	// no column reference, and it can contain a subquery or an aggregate
	// function (V202-01, V202-02 and V202-03).
	//
	// A column that is not in the select list is an extended sort key column.
	// A grouped query cannot have one, so the column must be a grouping
	// column.
	//
	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 26
	if stmt.body !is QuerySpecification {
		tables = {
			'': conn.own_table(&Table{
				columns: plan.columns()
			})
		}
	}

	// The query specification gets a value of each NEXT VALUE FOR in its
	// select list for each of its rows. It gets them before OFFSET and FETCH
	// (which belong to the query expression) remove some of the rows.
	//
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, General Rules, 1.a
	next_value_exprs := limited_next_value_exprs(stmt, tables, params, mut conn)!
	if next_value_exprs.len > 0 {
		plan.operations << conn.own_operation(&SequenceValuesOperation{
			params:  params
			exprs:   next_value_exprs
			columns: plan.columns()
			tables:  tables
			conn:    conn
		})
	}

	sort_key_names := if stmt.order.len > 0 {
		add_order_plan(mut plan, stmt, tables, next_value_exprs, params, mut conn)!
	} else {
		map[string][]ValueExpression{}
	}

	if stmt.fetch != none || stmt.offset != none {
		mut limit := new_limit_operation(stmt.fetch, stmt.offset, params, mut conn,
			plan.columns())
		limit.order = stmt.order
		limit.tables = tables
		limit.result_columns = sort_key_names
		plan.operations << limit
	}

	if stmt.body is QuerySpecification {
		push_down_order(mut plan, stmt, stmt.body, params, mut conn)
		mut operation := new_expr_operation(mut conn, params, stmt.body.exprs, tables)!
		if !plan.operations.any(it is GroupOperation) {
			set_result_key(mut operation.columns, stmt.body, tables, mut conn)
		}
		plan.operations << conn.own_operation(new_ref(operation))
	}

	plan.leave_out_unused_columns()!
	plan.read_only_needed_columns()!
	plan.count_rows_in_scan()!
	use_join_drive(mut plan, mut conn)
}

// limited_next_value_exprs returns the expressions of the select list that have a
// NEXT VALUE FOR, if stmt has an OFFSET or a FETCH.
fn limited_next_value_exprs(stmt QueryExpression, tables map[string]&Table, params map[string]Value, mut conn Connection) ![]ValueExpression {
	mut next_value_exprs := []ValueExpression{}
	if stmt.body is QuerySpecification && (stmt.fetch != none || stmt.offset != none) {
		for expr in new_expr_operation(mut conn, params, stmt.body.exprs, tables)!.exprs {
			mut c := Compiler{
				conn:   conn
				params: params
				tables: tables
			}
			expr.expr.compile(mut c)!
			if c.uses_next_value {
				next_value_exprs << expr.expr
			}
		}
	}

	return next_value_exprs
}

// add_order_plan adds the operations for the ORDER BY of stmt to plan. It returns
// the expression for each column name of the result that a sort key can use.
//
// This is a separate function to keep the stack frame of
// add_query_expression_operations small. A build without optimization reserves
// stack for every variable of a function. A thread on macOS has only 512 KB of
// stack, and a query with a join needed almost all of it (#2519).
fn add_order_plan(mut plan Plan, stmt QueryExpression, tables map[string]&Table, next_value_exprs []ValueExpression, params map[string]Value, mut conn Connection) !map[string][]ValueExpression {
	// vsql calculates the expressions only when it compares rows. Thus, it
	// compiles them here to find errors (such as an ambiguous column) also
	// when there are no rows.
	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
		clause: .order_by
	}
	result_columns := if stmt.body is QuerySpecification {
		new_expr_operation(mut conn, params, stmt.body.exprs, tables)!.columns()
	} else {
		plan.columns()
	}
	c.set_grouping_columns(stmt.body)!
	mut order := []SortSpecification{}
	c.set_result_columns(stmt.body, result_columns)!
	for spec in stmt.order {
		c.set_distinct_columns(stmt.body, spec.expr)!

		// vsql can calculate an aggregate function only for the groups of
		// its query.
		//
		// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
		compiled := spec.expr.compile(mut c)!
		check_ordering_operand(mut conn, compiled.typ, '${spec.expr.pstr(params)} in ORDER BY')!
		check_no_aggregate(compiled.contains_agg && !(stmt.body is QuerySpecification
			&& plan.operations.any(it is GroupOperation)), 'ORDER BY unless the query is grouped')!

		order << SortSpecification{
			expr:        spec.expr
			is_asc:      spec.is_asc
			nulls_first: spec.nulls_first
		}
	}

	sort_key_names := c.result_columns.clone()
	for mut operation in plan.operations {
		if mut operation is GroupOperation {
			operation.sort_keys = order
			operation.result_columns = c.result_columns.clone()
		}
	}

	// If next_value_exprs is not empty, vsql got the values of the sort
	// keys above, with the other items of the select list.
	if c.next_value_sort_keys.len > 0 && next_value_exprs.len == 0 {
		plan.operations << conn.own_operation(&SequenceValuesOperation{
			params:  params
			exprs:   c.next_value_sort_keys
			columns: plan.columns()
			tables:  tables
			conn:    conn
		})
	}

	// The rows can already be in order, when vsql reads them with a key.
	if c.next_value_sort_keys.len > 0 || stmt.body !is QuerySpecification
		|| !use_key_order(mut plan, order, c.result_columns, params, mut conn) {
		plan.operations << conn.own_operation(new_order_operation(order, params, conn, plan.columns(),
			tables, c.result_columns))
	} else {
		plan.add_optimization(0, key_order_optimization(plan.operations[0]))
	}

	return sort_key_names
}

// A Plan is the list of operations of a query, DELETE or UPDATE. It has the
// same execute and columns methods as a PlanOperation. An operation can read
// a subplan (see subplans).
@[heap]
struct Plan {
mut:
	// id is the position of the plan in PlanMemory.plans.
	id         PlanId
	operations []PlanOperation
	// row_limit is the most rows that the plan needs, or 0 for all of them.
	// A join sets it to find if a table is small (see JoinOperation.scan_plan).
	row_limit int
	// where_pushed is true when the query of the view or derived table that the
	// plan reads applies the whole WHERE clause (see pushed_down_query).
	// pushed_factors are the parts of the WHERE clause (as SQL) that it
	// applies. The WHERE clause applies them again, but the estimate of its
	// rows does not count them again (see WhereOperation.pushed).
	where_pushed   bool
	pushed_factors []string
	params         map[string]Value
	// subplans are the plans of the derived tables, views and joined tables,
	// by name. An operation (such as a TableOperation) reads a subplan by its
	// name.
	subplans map[string]&Plan
	// view is set for the query of a view, see view_query_plan.
	view ?PlanView
	// with_results are the results of the <with list> of the query. vsql
	// clears them each time the plan runs. with_result is set when the plan
	// reads a <query name>. The plan then runs only the first time. See
	// WithResult.
	with_results []&WithResult
	// with_keys are the keys of with_results in Connection.with_results, in
	// the same order (see Plan.execute). with_conn is the connection that has
	// them.
	with_keys   []voidptr
	with_conn   &Connection = unsafe { nil }
	with_result &WithResult = unsafe { nil }
	// with_lookup is set when the plan reads only the rows of with_result that
	// match the outer references of a subquery (see WithLookup).
	with_lookup ?WithLookup
	// optimizations are the codes of the query optimizations of each
	// operation, by its position, that the operation itself does not show (see
	// add_optimization).
	optimizations map[int][]string
	// kept is true when the plan is a plan that vsql kept, and runs again (see
	// PlanCache).
	kept bool
}

// PlanView is the view that a plan is the query of. vsql compiles some
// expressions only when the plan executes (such as a subquery in the select
// list). It then also resolves their names in the schema of the view.
struct PlanView {
	name Identifier
mut:
	conn &Connection
}

// scan_batch_size is the number of rows that Plan.execute_scan reads from a
// table at a time.
const scan_batch_size = 1024

// shares_result is true when the plan is the query of a WITH that more than one
// <query name> reads. They all read the same result (see WithResult). Thus,
// vsql cannot change the plan for only one of them, such as to leave out a
// column that it does not use.
fn (o &Plan) shares_result() bool {
	return o.with_result != unsafe { nil } && !o.with_result.single_read
}

fn (mut o Plan) execute(rows []Row) ![]Row {
	for mut result in o.with_results {
		result.done = false
		result.rows = []Row{}
		result.hash_tables = map[string]WithHashTable{}
	}

	if o.with_keys.len > 0 {
		return o.execute_with_list(rows)
	}

	return o.execute_shared(rows)
}

// execute_with_list runs a plan that has a <with list>. An operation can
// compile an expression only when it runs, such as the select list (see
// ExprOperation). A subquery in the expression is then planned after the plan
// of the query. It must read the same results of the <with list> (see
// WithResult). Thus, they are in Connection.with_results while the plan runs.
fn (mut o Plan) execute_with_list(rows []Row) ![]Row {
	mut hidden := map[voidptr]&WithResult{}
	for i, key in o.with_keys {
		if previous := o.with_conn.with_results[key] {
			hidden[key] = previous
		}
		o.with_conn.with_results[key] = o.with_results[i]
	}
	defer {
		for key in o.with_keys {
			if previous := hidden[key] {
				o.with_conn.with_results[key] = previous
			} else {
				o.with_conn.with_results.delete(key)
			}
		}
	}

	return o.execute_shared(rows)
}

// execute_shared runs the plan, or returns the result of the query of a
// <query name> after its first read (see WithResult).
fn (mut o Plan) execute_shared(rows []Row) ![]Row {
	if o.with_result != unsafe { nil } {
		mut result := o.with_result
		if !result.done {
			result.rows = o.execute_view(rows)!
			result.done = true
		}
		if mut lookup := o.with_lookup {
			return result.lookup(mut lookup)
		}

		return result.rows
	}

	return o.execute_view(rows)
}

fn (mut o Plan) execute_view(rows []Row) ![]Row {
	if mut view := o.view {
		scope := view.conn.enter_view(view.name)
		defer {
			view.conn.leave_view(scope)
		}

		return o.execute_rows(rows)
	}

	return o.execute_rows(rows)
}

fn (mut o Plan) execute_rows(_ []Row) ![]Row {
	mut rows := []Row{}
	mut next := 0

	// A filter (WHERE) and a select list use only one row at a time. When only
	// these operations are after a table, vsql reads the rows of the table some
	// at a time, and sends each batch through them. If not, all of the rows of
	// the table, and of each operation, are in memory at the same time. These
	// operations cannot change the table while vsql reads it. (NEXT VALUE FOR,
	// which writes, is a different operation, SequenceValuesOperation.)
	//
	// A join also sends the joined rows of each outer row through them, when a
	// LIMIT is after them (see JoinOperation.execute_limited).
	if o.operations.len > 1 || o.row_limit > 0 {
		end := o.streamed_end()

		// A LIMIT right after these operations needs only its first rows.
		// Thus, vsql stops reading the table, or joining the rows, when it has
		// them.
		mut max_rows := if o.row_limit > 0 { o.row_limit } else { max_int }
		if end < o.operations.len && o.stop_enabled() {
			mut limit := &o.operations[end]
			if mut limit is LimitOperation {
				max_rows = limit.max_rows()!
			}
		}

		mut first := &o.operations[0]
		if mut first is TableOperation {
			if first.count_only {
				rows = o.execute_count(mut first)!
				next = 2
			} else if (end > 1 || max_rows < max_int) && !first.table_is_subplan {
				rows = o.execute_scan(mut first, end, max_rows)!
				next = end
			}
		} else if mut first is JoinOperation {
			if max_rows < max_int {
				mut after := o.operations[1..end]
				start := time.sys_mono_now()
				previous := first.connection().enter_step(first.step_stats())
				rows = first.execute_limited(mut after, max_rows) or {
					first.connection().leave_step(previous)
					first.step_stats().add(0, start)
					return err
				}
				first.connection().leave_step(previous)
				first.step_stats().add(rows.len, start)
				next = end
			}
		} else if mut first is KeyOperation {
			if max_rows < max_int {
				rows = o.execute_key(mut first, end, max_rows)!
				next = end
			}
		}
	}

	// A sort before a LIMIT needs only the first rows. The LIMIT (with OFFSET)
	// has the number of rows that it keeps. This number can depend on a
	// parameter, so vsql sets it each time the plan runs (see
	// OrderOperation.row_limit).
	if o.operations.len > 1 {
		for i in 0 .. o.operations.len - 1 {
			mut operation := &o.operations[i]
			if mut operation is OrderOperation {
				mut following := &o.operations[i + 1]
				if mut following is LimitOperation {
					limit_rows := following.max_rows() or { max_int }
					operation.row_limit = if limit_rows < max_int { limit_rows } else { 0 }
				}
			}
		}
	}

	// The end of a step is the start of the next one, so each step reads the
	// clock only one time (see StepStats).
	mut start := time.sys_mono_now()
	for i in next .. o.operations.len {
		mut conn := o.operations[i].connection()
		previous := conn.enter_step(o.operations[i].step_stats())
		rows = o.operations[i].execute(rows) or {
			conn.leave_step(previous)
			o.operations[i].step_stats().add(0, start)
			return err
		}
		conn.leave_step(previous)
		start = o.operations[i].step_stats().add(rows.len, start)
	}

	return rows
}

// set_row_limit sets row_limit (0 for all of the rows). A plan that only
// reads a subplan (such as a table with a correlation name, "t AS x") gets
// its rows from the subplan, which reads the table. Thus, the subplan gets
// the same row_limit, so that it also stops reading the table.
fn (mut o Plan) set_row_limit(row_limit int) {
	o.row_limit = row_limit
	if o.operations.len == 1 {
		first := o.operations[0]
		if first is TableOperation && first.table_is_subplan {
			mut subplan := first.subplans[first.table_name.id()] or { return }
			subplan.set_row_limit(row_limit)
		}
	}
}

// streamed_end is the position of the first operation after the first one that
// is not a filter (WHERE) or a select list. execute_rows sends the rows of the
// first operation through the operations before it some at a time.
fn (o Plan) streamed_end() int {
	mut end := 1
	for end < o.operations.len
		&& (o.operations[end] is WhereOperation || o.operations[end] is ExprOperation) {
		end++
	}

	return end
}

// stops_early is true when a LIMIT right after the operations that
// execute_rows streams (see streamed_end) stops the first operation when it has
// its rows. That is a read of a table (not a subplan), or a join. Only a FETCH
// FIRST without a percentage or WITH TIES can stop it. A count that is not
// valid, or is too large, reads all of the rows (see LimitOperation.max_rows).
// The plan must have an operation.
fn (o Plan) stops_early() bool {
	first := o.operations[0]
	if first is TableOperation {
		if first.table_is_subplan {
			return false
		}
	} else if first !is JoinOperation {
		return false
	}
	if !o.stop_enabled() {
		return false
	}

	end := o.streamed_end()
	if end >= o.operations.len {
		return false
	}
	limit := o.operations[end]
	if limit is LimitOperation {
		fetch := limit.fetch or { return false }
		return !fetch.percent && !fetch.with_ties
	}

	return false
}

// stop_enabled is false when the query optimization that lets a LIMIT stop the
// first operation is off (see stops_early). That is Q204-01 for the read of a
// table, and Q304-01 for a join. The plan must have an operation.
fn (o Plan) stop_enabled() bool {
	first := &o.operations[0]
	conn := first.connection()
	return if first is JoinOperation {
		conn.optimization_enabled(optimization_join_stops_early)
	} else {
		conn.optimization_enabled(optimization_scan_stops_early)
	}
}

// needed_columns is true for each column of table that the operations before
// end use. vsql does not read the other columns, because the select list
// (which must be one of the operations) makes new rows from the columns that
// it uses.
//
// It is empty if all of the columns can be necessary:
//
// - There is no select list.
// - An operation uses a column that is not a column of the table. A column of
//   a query that contains this query (an outer reference) is not a problem,
//   because its value does not come from the table. A column of a table of a
//   subquery is also not a problem. The outer references of the subquery are
//   columns that the query uses (see Subquery.plan).
//
// vsql compiled the expressions when it made the plan, so they compile again
// without an error.
//
// The select list can also be after the operations before end, such as after
// the aggregate of "SELECT COUNT(*) FROM t WHERE x > 1". vsql then finds the
// columns that all of the operations use.
//
// unloaded are the needed columns that vsql does not have to load when they are
// a large value (see unloaded_columns).
fn (mut o Plan) needed_columns(mut table TableOperation, end int) !([]bool, []bool) {
	mut operations := o.operations[1..end]
	mut needed := used_columns(table.conn, table.table, operations)!
	if needed.len == 0 && end < o.operations.len {
		operations = o.operations[1..]
		needed = used_columns(table.conn, table.table, operations)!
	}

	return needed, unloaded_columns(table.conn, table.table, operations, needed)!
}

// unloaded_columns is true for each needed column that operations use only in
// an IS [NOT] NULL, such as "WHERE notes IS NOT NULL". The row has the NULL
// flag of a large value, so vsql does not have to read the large value (see
// Storage.resolve_row). It is empty if there are no such columns.
//
// vsql collects the columns again without the columns of each IS [NOT] NULL
// (see Connection.skip_null_tested). A CHARACTER LARGE OBJECT or BINARY LARGE
// OBJECT is never loaded before it is used, so it is not one of them.
fn unloaded_columns(connection &Connection, table Table, operations []PlanOperation, needed []bool) ![]bool {
	if needed.len == 0 || !table.columns.any(it.typ.typ in [.is_varchar, .is_character, .is_varbinary,
		.is_binary]) {
		return []
	}

	// The operations compiled with all of the columns. Thus, they also
	// compile without the columns of IS [NOT] NULL, and give the same number
	// of columns.
	mut conn := unsafe { connection }
	conn.skip_null_tested = true
	defer {
		conn.skip_null_tested = false
	}
	valued := used_columns(connection, table, operations)!

	mut result := []bool{len: needed.len}
	for i, is_needed in needed {
		result[i] = is_needed && !valued[i]
	}
	if true !in result {
		return []
	}

	return result
}

// used_columns is true for each column of table that operations use. It is
// empty if all of the columns can be necessary, see needed_columns. It is also
// empty if one of the operations is not a filter, a select list, an ORDER BY
// or a FETCH FIRST.
fn used_columns(connection &Connection, table Table, operations []PlanOperation) ![]bool {
	ids := table.columns.map(it.name.id())
	collected, ok := collect_used_columns(connection, ids, operations, [])!
	if !ok {
		return []
	}

	return ids.map(it in collected)
}

// collect_used_columns are the ids of the columns that operations and the
// conditions of joins use. ids are the columns of the tables that the
// operations read. ok is false if all of the columns can be necessary (see
// used_columns).
fn collect_used_columns(connection &Connection, ids []string, operations []PlanOperation, joins []JoinOperation) !(map[string]bool, bool) {
	if !operations.any(it is ExprOperation) || operations.any(it !is WhereOperation
		&& it !is ExprOperation && it !is OrderOperation && it !is LimitOperation
		&& it !is GroupOperation) {
		return map[string]bool{}, false
	}

	mut conn := unsafe { connection }
	collect_columns := conn.collect_columns
	collected_columns := conn.collected_columns.clone()
	outer_columns := conn.outer_columns.clone()
	subquery_columns := conn.subquery_columns.clone()
	warnings := conn.warnings.clone()
	// The expressions of a subquery that runs can be compiled here. That must
	// not change its scope, or the subquery does not keep its results (see
	// run_subquery).
	subquery_scopes := conn.subquery_scopes.clone()
	conn.collect_columns = true
	conn.collected_columns = map[string]bool{}
	conn.outer_columns = map[string]bool{}
	conn.subquery_columns = map[string]bool{}
	defer {
		conn.collect_columns = collect_columns
		conn.collected_columns = collected_columns
		conn.outer_columns = outer_columns
		conn.subquery_columns = subquery_columns
		conn.warnings = warnings
		conn.subquery_scopes = subquery_scopes
	}

	for operation in operations {
		if operation is WhereOperation {
			mut c := Compiler{
				conn:   conn
				params: operation.params
				tables: operation.tables
			}
			operation.condition.compile(mut c)!
		} else if operation is ExprOperation {
			for i, expr in operation.exprs {
				// A column that the query above does not use (see
				// Plan.leave_out_unused_columns) does not use its columns.
				if operation.unused.len > 0 && operation.unused[i] {
					continue
				}
				mut c := Compiler{
					conn:   conn
					params: operation.params
					tables: operation.tables
				}
				expr.expr.compile(mut c)!
			}
		} else if operation is OrderOperation {
			compile_sort_keys(conn, operation.order, operation.params, operation.tables,
				operation.result_columns)!
		} else if operation is LimitOperation {
			compile_sort_keys(conn, operation.order, operation.params, operation.tables,
				operation.result_columns)!
		} else if operation is GroupOperation {
			// The columns of a group are its grouping columns, and the arguments
			// of its aggregate functions (in the select list, HAVING and ORDER
			// BY).
			mut c := Compiler{
				conn:   conn
				params: operation.params
				tables: operation.tables
			}
			for column in operation.group_exprs {
				column.compile(mut c)!
			}
			for expr in operation.select_exprs {
				expr.expr.compile(mut c)!
			}
			if having := operation.having {
				having.compile(mut c)!
			}
			compile_sort_keys(conn, operation.sort_keys, operation.params, operation.tables,
				operation.result_columns)!
		}
	}

	for join in joins {
		mut c := Compiler{
			conn:   conn
			params: join.params
			tables: join.tables
			clause: .join_condition
		}
		join.specification.compile(mut c)!
	}

	// A column of a correlation name also collects the columns that it comes
	// from (see collect_column_id). They are not a problem.
	mut known := map[string]bool{}
	mut sources := ids.clone()
	for sources.len > 0 {
		id := sources.pop()
		if id !in known {
			known[id] = true
			sources << conn.correlated_columns[id]
		}
	}
	if conn.collected_columns.keys().any(it !in known && it !in conn.outer_columns
		&& it !in conn.subquery_columns) {
		return map[string]bool{}, false
	}
	collected := conn.collected_columns.clone()

	return collected, true
}

// compile_sort_keys compiles the sort keys of an ORDER BY (or the ORDER BY
// of a FETCH FIRST WITH TIES) the same as OrderOperation.execute.
fn compile_sort_keys(conn &Connection, order []SortSpecification, params map[string]Value, tables map[string]&Table, result_columns map[string][]ValueExpression) ! {
	for spec in order {
		mut c := Compiler{
			conn:           conn
			params:         params
			tables:         tables
			result_columns: result_columns
		}
		spec.expr.compile(mut c)!
	}
}

// leave_out_unused_columns stops the select list of a view or a derived table
// from calculating a column that the query does not use. For example, c in
// "SELECT x FROM (SELECT x, (SELECT ...) AS c FROM t) AS v". The column is
// then NULL (see ExprOperation.unused). The column stays in the rows, because
// TableOperation finds the columns of the subplan by their positions.
//
// vsql leaves out a column only if:
//
// - The view or derived table is a table of FROM. A view or derived table in
//   it can then also leave out columns. In a join, the used columns are also
//   the columns of the join conditions (see leave_out_unused_join_columns).
// - The operations after it are only a WHERE, the select list, an ORDER BY
//   and a FETCH FIRST (see used_columns).
// - The subplan ends with a select list, and it has no DISTINCT, GROUP BY or
//   aggregate function. Without a column, these can give different rows. A
//   set operation (such as UNION) does not end with a select list.
// - The subplan is not the result of a WITH query that other parts of the
//   query also read (see Plan.shares_result).
//
// A column that is left out does not raise its errors, such as a division by
// zero. This is permitted, because the order of evaluation of the parts of a
// query is implementation-dependent.
fn (mut o Plan) leave_out_unused_columns() ! {
	if o.operations.len < 2 {
		return
	}
	if o.operations[0] is JoinOperation {
		o.leave_out_unused_join_columns()!
		return
	}
	if _ := o.column_subplan() {
		table := o.operations[0] as TableOperation
		o.leave_out_columns(used_columns(table.conn, table.table, o.operations[1..])!)!
	}
}

// leave_out_unused_join_columns does leave_out_unused_columns for each view or
// derived table of the joins in the plan. The plan starts with a join. The used
// columns are the columns of the operations after the first join, and of the
// condition of each join (see collect_used_columns). A filter of one side
// before the join is a part of the WHERE clause after the join.
//
// vsql does not do this for a join with common columns (USING or NATURAL),
// because a common column gets its value from columns of the two sides. It also
// does not do this for a join with a JSON_TABLE that can refer to a column of
// the left side.
fn (mut o Plan) leave_out_unused_join_columns() ! {
	joins := plan_joins(o)
	if joins.any(it.common_columns.len > 0 || it.lateral) || !joins.any(it.reads_column_subplan()) {
		return
	}
	mut ids := []string{}
	for _, table in joins[0].tables {
		for column in table.columns {
			ids << column.name.id()
		}
	}
	collected, ok := collect_used_columns(joins[0].conn, ids, o.operations[1..], joins)!
	if !ok {
		return
	}
	for join in joins {
		for name in ['\$1', '\$2'] {
			mut side := join.subplans[name] or { continue }
			if _ := side.column_subplan() {
				table := side.operations[0] as TableOperation
				side.leave_out_columns(table.table.columns.map(it.name.id() in collected))!
			}
		}
	}
}

// reads_column_subplan is true when a side of the join is a view or derived
// table that can leave out columns (see Plan.column_subplan).
fn (o &JoinOperation) reads_column_subplan() bool {
	for _, side in o.subplans {
		if _ := side.column_subplan() {
			return true
		}
	}

	return false
}

// column_subplan is the plan of the view or derived table that the plan reads
// first. It is none if that plan cannot leave out columns (see
// leave_out_unused_columns).
fn (o &Plan) column_subplan() ?&Plan {
	if o.operations.len > 0 && o.operations[0] is TableOperation {
		table := o.operations[0] as TableOperation
		if !table.table_is_subplan || table.table.columns.any(it.name.custom_id != '')
			|| !table.conn.optimization_enabled(optimization_unused_columns) {
			return none
		}
		subplan := o.subplans[table.table_name.id()] or { return none }
		if subplan.shares_result() || subplan.operations.len == 0
			|| subplan.operations.any(it is DistinctOperation || it is GroupOperation
				|| it is SequenceValuesOperation)
			|| subplan.operations.last() !is ExprOperation {
			return none
		}

		return subplan
	}

	return none
}

// leave_out_columns stops the select list of column_subplan from calculating
// the columns that are not needed. needed is empty if all of the columns can be
// necessary.
fn (mut o Plan) leave_out_columns(needed []bool) ! {
	mut subplan := o.column_subplan() or { return }
	if needed.len == 0 {
		return
	}

	mut operation := subplan.operations.last() as ExprOperation
	operation.unused = []bool{len: operation.exprs.len, init: index >= needed.len
		|| !needed[index]}
	if !operation.unused.any(it) {
		return
	}

	// The operations can also be in a different plan (the plan of the view
	// that vsql made the subplan from). Thus, vsql changes only a copy.
	mut operations := subplan.operations.clone()
	mut conn := operation.conn
	operations[operations.len - 1] = conn.own_operation(new_ref(operation))
	subplan.operations = operations

	// The subplan can now read fewer columns of its table (see
	// read_only_needed_columns). It found them before the query left out
	// these columns.
	subplan.read_only_needed_columns()!

	// The subplan can now need fewer columns of its own view or derived table,
	// such as when a view reads a view.
	subplan.leave_out_unused_columns()!
}

// count_rows_in_scan lets the read of a table only count its rows (Q403-01),
// when the plan uses only their number. The plan reads all of one table (not
// a subplan, such as a table with a correlation name), and then has a GROUP
// operation (with no WHERE before it) that only counts the rows (see
// GroupOperation.only_counts). The plan uses no column of the table (see
// read_only_needed_columns).
//
// Each row is a row version that is visible, as for a read of all of the
// table. vsql does not decode the rows, and does not make a row for each (see
// Storage.count_rows).
fn (mut o Plan) count_rows_in_scan() ! {
	if o.operations.len < 2 {
		return
	}
	mut first := &o.operations[0]
	group := o.operations[1]
	if mut first is TableOperation {
		if first.table_is_subplan || first.needed.len == 0 || true in first.needed
			|| group !is GroupOperation
			|| !first.conn.optimization_enabled(optimization_count_rows) {
			return
		}
		first.count_only = (group as GroupOperation).only_counts()!
	}
}

// read_only_needed_columns stops a KeyOperation from reading the columns that
// the plan does not use (see used_columns), as execute_scan does for a table.
// It also does this for a table that is not streamed (see streamed_end).
// This is important for a column with a large value, because vsql reads its
// value from other pages. The KeyOperation is the first operation, or the only
// operation of the subplan of a table with a correlation name, such as
// "t AS x". The subplan has the same columns as the table, at the same
// positions. The only operation of that subplan can also be a read of all of
// the table.
fn (mut o Plan) read_only_needed_columns() ! {
	if o.operations.len < 2 {
		return
	}
	mut first := &o.operations[0]
	if mut first is KeyOperation {
		first.needed = used_columns(first.conn, first.table, o.operations[1..])!
	} else if mut first is TableOperation {
		if !first.table_is_subplan {
			// execute_scan finds the columns when it streams the rows. If no
			// step after the table is streamed (such as a GROUP BY right
			// after it), the table reads all of its rows at one time.
			if o.streamed_end() == 1 {
				first.needed = used_columns(first.conn, first.table, o.operations[1..])!
			}
			return
		}
		mut subplan := o.subplans[first.table_name.id()] or { return }
		if subplan.shares_result() || subplan.operations.len != 1 {
			return
		}
		mut inner := &subplan.operations[0]
		if mut inner is KeyOperation {
			if inner.table.columns.len == first.table.columns.len {
				inner.needed = used_columns(first.conn, first.table, o.operations[1..])!
			}
		} else if mut inner is TableOperation {
			if !inner.table_is_subplan && inner.table.columns.len == first.table.columns.len {
				inner.needed = used_columns(first.conn, first.table, o.operations[1..])!
			}
		}
	} else if mut first is JoinOperation {
		o.read_only_needed_join_columns()!
	}
}

// read_only_needed_join_columns stops the reads of the inner tables of the
// joins in the plan from reading the columns that the plan does not use. The
// plan starts with a join, which can contain more joins. A read is a
// lookup, or a read of all of a small table (see JoinOperation.scan_plan).
//
// The used columns are the columns of the operations after the first join (see
// collect_used_columns), and of the condition of each join. vsql does not do
// this for a join with common columns (USING or NATURAL), because a common
// column gets its value from columns of the two sides. It also does not do
// this for a join with a JSON_TABLE that can refer to a column of the left
// side.
fn (mut o Plan) read_only_needed_join_columns() ! {
	joins := plan_joins(o)
	if joins.any(it.common_columns.len > 0 || it.lateral) {
		return
	}
	mut ids := []string{}
	for _, table in joins[0].tables {
		for column in table.columns {
			ids << column.name.id()
		}
	}
	collected, ok := collect_used_columns(joins[0].conn, ids, o.operations[1..], joins)!
	if ok {
		o.read_only_join_columns(collected)
	}
}

// plan_joins are the join at the start of plan, and the joins of its sides.
fn plan_joins(plan &Plan) []JoinOperation {
	mut joins := []JoinOperation{}
	if plan.operations.len > 0 {
		first := plan.operations[0]
		if first is JoinOperation {
			joins << first
			for name in ['\$1', '\$2'] {
				side := first.subplans[name] or { continue }
				joins << plan_joins(side)
			}
		}
	}

	return joins
}

// read_only_join_columns sets the needed columns of the inner table of each
// join in the plan (see read_only_needed_join_columns). collected are the used
// columns.
fn (mut o Plan) read_only_join_columns(collected map[string]bool) {
	mut first := &o.operations[0]
	if mut first is JoinOperation {
		needed := first.inner_table.columns.map(it.name.id() in collected)
		if needed.len > 0 {
			if mut lookup := first.lookup {
				lookup.needed = needed
			}
			if mut scan := first.scan_plan {
				scan.read_only_scan_columns(needed)
			}
		}
		for name in ['\$1', '\$2'] {
			mut side := first.subplans[name] or { continue }
			if side.operations.len > 0 {
				side.read_only_join_columns(collected)
			}
		}
	}
}

// read_only_scan_columns sets the needed columns of the TableOperation of a
// JoinOperation.scan_plan. With a correlation name, the TableOperation reads
// the table in its subplan, which has the same columns at the same positions.
fn (mut o Plan) read_only_scan_columns(needed []bool) {
	mut first := &o.operations[0]
	if mut first is TableOperation {
		if !first.table_is_subplan {
			first.needed = needed
			return
		}
		mut subplan := o.subplans[first.table_name.id()] or { return }
		mut inner := &subplan.operations[0]
		if mut inner is TableOperation {
			if inner.table.columns.len == needed.len {
				inner.needed = needed
			}
		}
	}
}

// execute_key reads the rows of key some at a time, and sends each batch
// through the operations before end, until it has max_rows rows.
fn (mut o Plan) execute_key(mut key KeyOperation, end int, max_rows int) ![]Row {
	// Each step runs one time, but its stats have the rows and time of all of
	// the batches (see execute_scan).
	o.operations[0].step_stats().loops++
	mut batches := 0

	mut start := time.sys_mono_now()
	mut rows := []Row{}
	mut after := []u8{}
	// The batch grows after each one: an operation after the key can drop rows
	// (such as a FILTER that the key does not cover), and each batch starts the
	// range again. It is at most scan_batch_size, like the batch of a scan.
	mut batch_size := math.min(max_rows - rows.len, scan_batch_size)
	for rows.len < max_rows {
		key.conn.check_canceled()!
		mut batch := key.read_batch(after, batch_size)!
		start = key.step_stats().add_batch(batch.len, start)
		if batch.len == 0 {
			break
		}
		after = key.last_key
		batches++
		for i in 1 .. end {
			if batches == 1 {
				o.operations[i].step_stats().loops++
			}
			previous_step := key.conn.enter_step(o.operations[i].step_stats())
			batch = o.operations[i].execute(batch) or {
				key.conn.leave_step(previous_step)
				o.operations[i].step_stats().add_batch(0, start)
				return err
			}
			key.conn.leave_step(previous_step)
			start = o.operations[i].step_stats().add_batch(batch.len, start)
		}
		rows << batch
		batch_size = math.min(batch_size * 2, scan_batch_size)
	}
	if batches == 0 {
		for i in 1 .. end {
			o.operations[i].step_stats().loops++
		}
	}

	return rows
}

// execute_count counts the rows of table, and returns the result of the GROUP
// operation after it (see count_rows_in_scan). Each step has its stats, also
// when it fails.
fn (mut o Plan) execute_count(mut table TableOperation) ![]Row {
	mut start := time.sys_mono_now()
	mut count := 0
	previous := table.conn.enter_step(table.step_stats())
	defer {
		table.conn.leave_step(previous)
		start = table.stats.add(count, start)
	}
	mut catalog := table.conn.catalog_for(table.table_name)
	count = catalog.storage.count_rows(table.table_name)!

	return o.execute_count_group(count, start)
}

// execute_count_group is the result of the GROUP operation for count rows (see
// execute_count).
fn (mut o Plan) execute_count_group(count int, start u64) ![]Row {
	mut group := &o.operations[1]
	mut rows := []Row{}
	previous := group.connection().enter_step(group.step_stats())
	defer {
		group.connection().leave_step(previous)
		group.step_stats().add(rows.len, start)
	}
	if mut group is GroupOperation {
		rows = group.execute_count(count)!
	}

	return rows
}

// execute_scan reads the rows of table some at a time, and sends each batch
// through the operations before end.
fn (mut o Plan) execute_scan(mut table TableOperation, end int, max_rows int) ![]Row {
	// Each step runs one time, but its stats have the rows and time of all of
	// the batches. A step after the table has a loop when it gets its first
	// batch, or at the end if there were no batches. Thus, it has no loop when
	// a step before it failed.
	o.operations[0].step_stats().loops++
	mut batches := 0

	mut start := time.sys_mono_now()
	mut catalog := table.conn.catalog_for(table.table_name)
	mut needed := table.needed.clone()
	mut unloaded := []bool{}
	if needed.len == 0 {
		needed, unloaded = o.needed_columns(mut table, end)!
	}
	mut scanner := catalog.storage.scan_rows(table.table_name, needed, table.reverse)!
	scanner.unloaded = unloaded
	defer {
		scanner.finish()
	}

	mut rows := []Row{}
	for rows.len < max_rows {
		table.conn.check_canceled()!
		previous := table.conn.enter_step(table.step_stats())
		mut batch := scanner.next_rows(scan_batch_size) or {
			table.conn.leave_step(previous)
			return err
		}
		table.conn.leave_step(previous)
		start = table.step_stats().add_batch(batch.len, start)
		if batch.len == 0 {
			break
		}
		batches++
		for i in 1 .. end {
			if batches == 1 {
				o.operations[i].step_stats().loops++
			}
			previous_step := table.conn.enter_step(o.operations[i].step_stats())
			batch = o.operations[i].execute(batch) or {
				table.conn.leave_step(previous_step)
				o.operations[i].step_stats().add_batch(0, start)
				return err
			}
			table.conn.leave_step(previous_step)
			start = o.operations[i].step_stats().add_batch(batch.len, start)
		}
		rows << batch
	}
	if batches == 0 {
		for i in 1 .. end {
			o.operations[i].step_stats().loops++
		}
	}

	return rows
}

fn (p Plan) columns() Columns {
	// The columns of the plan are always the columns that the last operation
	// returns.
	return p.operations[p.operations.len - 1].columns()
}

// explain is the result of the EXPLAIN statement, which is the same as
// "SELECT step, description FROM EXPLAIN('...') ORDER BY step" (see
// ExplainOperation). explain_rows are already in the order of their steps.
fn (p Plan) explain(elapsed_parse time.Duration, weights CostWeights) Result {
	columns := explain_columns.filter(it.name.sub_entity_name in ['STEP', 'DESCRIPTION'])
	mut rows := []Row{}
	for row in p.explain_rows(LastExplain{ weights: weights }) {
		rows << new_row({
			'STEP':        row.data.value('STEP')
			'DESCRIPTION': row.data.value('DESCRIPTION')
		})
	}

	return new_result(columns, rows, elapsed_parse, 0)
}

// An ExprOperation calculates the expressions of a select list for each row.
struct ExprOperation {
mut:
	conn    &Connection
	params  map[string]Value
	exprs   []DerivedColumn
	columns []Column
	tables  map[string]&Table
	// stats are counted when the step runs, see StepStats.
	stats StepStats
	// unused is true for each expression that the query does not use (see
	// Plan.leave_out_unused_columns). vsql does not calculate it, and its
	// value is NULL. It is empty if the query uses all of the expressions.
	unused []bool
	// kept are the compiled expressions that the next execute uses (see
	// compiled_can_be_kept). It is empty until then.
	kept []BoundExpr
}

fn (o &ExprOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &ExprOperation) connection() &Connection {
	return o.conn
}

fn new_expr_operation(mut conn Connection, params map[string]Value, select_list SelectList, tables map[string]&Table) !ExprOperation {
	mut exprs := []DerivedColumn{}
	mut columns := []Column{}

	match select_list {
		AsteriskExpr {
			for _, table in tables {
				columns << star_columns(table)
				for column in table.columns {
					exprs << column_derived_column(mut conn, column)
				}
			}
		}
		[]SelectSublist {
			for item in select_list {
				match item {
					QualifiedAsteriskExpr {
						for table in qualified_asterisk_tables(item, mut conn, tables)! {
							columns << star_columns(table)
							for column in table.columns {
								exprs << column_derived_column(mut conn, column)
							}
						}
					}
					DerivedColumn {
						// Only a column reference or an AS clause gives a name
						// to the column. All other columns get a name from
						// their position in the result (an
						// implementation-dependent name).
						//
						// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 17
						// ISO/IEC 9075-2:2023, 7.16, <query specification>, Conformance Rules, 6
						mut c := Compiler{
							conn:   conn
							params: params
							tables: tables
						}
						mut reference := item.column_reference()
						if reference == none {
							reference = c.json_chain_column_reference(item)
						}
						mut column_name := 'COL${columns.len + 1}'
						mut unnamed := true
						if item.as_clause.sub_entity_name != '' {
							column_name = item.as_clause.sub_entity_name
							unnamed = false
						} else if column := reference {
							column_name = column.sub_entity_name
							unnamed = false
						}

						expr := item.expr
						col := Identifier{
							sub_entity_name: column_name
						}

						compiled := expr.compile(mut c)!
						columns << Column{
							name:           col
							recursive:      c.recursive_refs > 0
							typ:            compiled.typ
							not_null:       if column := reference {
								column_not_null(column, conn, tables)
							} else {
								false
							}
							unnamed:        unnamed
							from_aggregate: compiled.contains_agg
						}

						exprs << DerivedColumn{expr, col}
					}
				}
			}
		}
	}

	// "t.*" has no columns if t has only common columns of a <joined table>.
	// But a table must have one or more columns.
	//
	// ISO/IEC 9075-2:2023, 4.17, Tables
	// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 10.g.i
	if columns.len == 0 {
		return sqlstate_42601('the select list has no columns')
	}

	// A result can have more than one column with the same name, such as a.id
	// and b.id. The row keeps each column after the first with a different
	// key, see Row.get_column.
	//
	// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 17
	mut seen := map[string]int{}
	for i, expr in exprs {
		name := expr.as_clause.id()
		seen[name]++
		if seen[name] > 1 {
			key := '${name}\x00${seen[name]}'
			exprs[i] = DerivedColumn{expr.expr, Identifier{
				custom_id:       key
				sub_entity_name: expr.as_clause.sub_entity_name
			}}
			columns[i] = Column{
				name:      Identifier{
					...columns[i].name
					custom_id: key
				}
				typ:       columns[i].typ
				not_null:  columns[i].not_null
				unnamed:   columns[i].unnamed
				recursive: columns[i].recursive
			}
		}
	}

	return ExprOperation{conn, params, exprs, columns, tables, StepStats{}, [], []}
}

// column_not_null is true if a column reference in the select list refers to
// a column of tables that cannot be NULL. All other expressions can be NULL,
// because vsql does not support T101. A column of an outer query can also be
// NULL.
//
// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 18 and 19
fn column_not_null(reference Identifier, conn &Connection, tables map[string]&Table) bool {
	for _, table in tables {
		if column := table.column(reference.sub_entity_name) {
			if reference.is_column_of_table(conn, table) {
				return column.not_null
			}
		}
	}

	return false
}

// qualified_asterisk_tables returns the tables of a "t.*", which is only t. For
// a bare "*" with other items in the select list (V204-01), it returns all of
// the tables, the same as AsteriskExpr.
fn qualified_asterisk_tables(e QualifiedAsteriskExpr, mut conn Connection, tables map[string]&Table) ![]Table {
	if e.is_bare() {
		mut all := []Table{}
		for _, table in tables {
			all << *table
		}

		return all
	}

	return [qualified_asterisk_table(e, mut conn, tables)!]
}

// qualified_asterisk_table returns the table that "t.*" refers to.
fn qualified_asterisk_table(e QualifiedAsteriskExpr, mut conn Connection, tables map[string]&Table) !Table {
	// A derived table, such as "(SELECT ...) AS t", has only its correlation
	// name.
	if e.table_name.schema_name == '' {
		if table := tables[e.table_name.entity_name] {
			return table
		}
	}

	table_name := if view, catalog_name := conn.find_view(e.table_name) {
		Identifier{
			...view.name
			catalog_name: catalog_name
		}
	} else {
		conn.resolve_table_identifier(e.table_name, true)!
	}

	// A table that vsql reads from the file does not have the catalog in its
	// name (see new_table_from_bytes).
	for _, table in tables {
		if table.name.schema_name == table_name.schema_name
			&& table.name.entity_name == table_name.entity_name
			&& table.name.catalog_name in ['', table_name.catalog_name] {
			return table
		}
	}

	return sqlstate_42p01_table(table_name)
}

// star_columns are the columns of a table in the result of "*" or "t.*". A
// column of a derived table with a name that is not unique has a key for its
// position (see add_correlation_plan). That key is not the key in the result.
fn star_columns(table Table) []Column {
	return table.columns.map(Column{
		...it
		name: Identifier{
			...it.name
			custom_id: ''
		}
	})
}

// column_derived_column is the select list item for one column of "t.*".
fn column_derived_column(mut conn Connection, column Column) DerivedColumn {
	primary := conn.plan_ref(BooleanPrimary(BooleanPredicand(NonparenthesizedValueExpressionPrimary(conn.plan_ref(column.name)))))
	return DerivedColumn{ValueExpression(BooleanValueExpression{
		term: BooleanTerm{
			factor: new_boolean_test(primary, false, none, false)
		}
	}), Identifier{
		sub_entity_name: column.name.sub_entity_name
	}}
}

fn (o ExprOperation) str() string {
	return 'EXPR (${o.columns()})'
}

fn (o ExprOperation) columns() Columns {
	return o.columns
}

fn (mut o ExprOperation) execute(rows []Row) ![]Row {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}
	mut new_rows := []Row{cap: rows.len}
	// vsql compiles each expression for the first row, and then keeps it for
	// the rows after it. A kept plan can also keep it for the next time that
	// it runs (see kept). vsql replaces compiled with a new array, and never
	// changes the array of kept.
	mut compiled := unsafe { o.kept }

	// All of the rows have the same keys. An expression with the same id as an
	// expression before it replaces its value (slots is the position of each
	// expression).
	mut keys := []string{cap: o.exprs.len}
	mut slots := []int{cap: o.exprs.len}
	for expr in o.exprs {
		id := expr.as_clause.id()
		mut slot := keys.index(id)
		if slot < 0 {
			slot = keys.len
			keys << id
		}
		slots << slot
	}

	// used are the positions of the expressions that vsql calculates. Each
	// other expression is NULL (see unused).
	mut used := []int{cap: o.exprs.len}
	mut nulls := []Value{len: keys.len}
	for i in 0 .. o.exprs.len {
		if o.unused.len > 0 && o.unused[i] {
			nulls[slots[i]] = Value{
				typ:     o.columns[i].typ
				is_null: true
			}
		} else {
			used << i
		}
	}

	for row in rows {
		o.conn.check_canceled()!
		o.conn.begin_row()
		if compiled.len == 0 {
			warnings := o.conn.warning_count
			compiled = []BoundExpr{cap: used.len}
			for i in used {
				compiled << o.exprs[i].expr.compile(mut c)!
			}
			if c.compiled_can_be_kept(warnings) {
				o.kept = compiled
			}
		}
		mut values := nulls.clone()
		o.conn.add_evaluations(compiled.len)
		for i, result in compiled {
			values[slots[used[i]]] = result.eval(mut o.conn, row, o.params)!
		}

		// The new row keeps the id of the row, so that a positioned DELETE or
		// UPDATE can change the current row of a cursor.
		new_rows << Row{row.id, row.tid, RowData{keys, values}}
	}

	return new_rows
}

// pushed_down_query is the query of a view or a derived table, with more parts
// in its WHERE clause. body is the query that reads it. Each new part is a part
// of the WHERE clause of body (see and_factors). That part compares a column of
// query with a value (see pushed_down_factor).
//
// vsql can then use the PRIMARY KEY or an index of the table that query reads
// (see key_operation). It also calculates the select list of query only for
// the rows that it keeps. vsql still applies the whole WHERE clause of body to
// the rows of query.
//
// subplan is the plan of query, and table is its rows as body names them. The
// rows are the same only when query reads one table, and does not group,
// remove duplicate rows or limit the rows. The result is none when there are
// no parts to add. The second result is true when it added all of the parts
// of the WHERE clause of body. The third result is the parts that it added, as
// SQL (see Plan.pushed_factors).
//
// same_names is true when a table name has the same table in query as in
// body. Only then can a part have a subquery (see is_pushed_down_subquery).
// It is false for a view in a different schema, because the query of a view
// uses the schema of the view. It is also false when query has a WITH clause,
// because a name of a WITH query can then be a different table in query.
fn pushed_down_query(query QueryExpression, subplan &Plan, body QuerySpecification, table Table, same_names bool, params map[string]Value, mut conn Connection) ?(QueryExpression, bool, []string) {
	where := body.table_expression.where_clause or { return none }
	spec := if query.body is QuerySpecification { query.body } else { return none }
	if query.fetch != none || query.offset != none || spec.without_from || spec.distinct
		|| spec.offset != none || spec.fetch != none
		|| spec.table_expression.group_clause.len > 0
		|| spec.table_expression.having_clause != none
		|| spec.table_expression.from_clause !is TablePrimary {
		return none
	}

	// The select list, with each asterisk replaced by its columns (see
	// new_expr_operation). A query with an aggregate function (and without
	// GROUP BY) has a GroupOperation.
	mut exprs := []DerivedColumn{}
	for operation in subplan.operations {
		if operation is GroupOperation || operation is SequenceValuesOperation {
			return none
		}
		if operation is ExprOperation {
			exprs = operation.exprs.clone()
		}
	}

	mut factors := []BooleanTest{}
	mut texts := []string{}
	all_factors := and_factors(where)
	for factor in all_factors {
		if pushed := pushed_down_factor(factor, exprs, table, same_names
			&& query.with_list.len == 0, params, mut conn)
		{
			factors << pushed
			texts << factor.pstr(params)
		}
	}
	if factors.len == 0 {
		return none
	}

	// The new parts are after the parts of the WHERE clause of query. If that
	// WHERE clause has an OR, it is not a list of parts.
	mut term := BooleanTerm{
		factor: factors[0]
	}
	if query_where := spec.table_expression.where_clause {
		if _ := query_where.expr {
			return none
		}
		term = BooleanTerm{
			term:   conn.plan_ref(query_where.term)
			factor: factors[0]
		}
	}
	for factor in factors[1..] {
		term = BooleanTerm{
			term:   conn.plan_ref(term)
			factor: factor
		}
	}

	return QueryExpression{
		...query
		body: QuerySpecification{
			...spec
			table_expression: conn.plan_ref(TableExpression{
				...spec.table_expression
				where_clause: BooleanValueExpression{
					term: term
				}
			})
		}
	}, factors.len == all_factors.len, texts
}

// pushed_down_factor is factor (a part of the WHERE clause of the query that
// reads a view or a derived table) for the query of the view or derived table
// (see pushed_down_query). The factor must compare a column of table with a
// value, such as "id = 3", "3 < id", "id BETWEEN 1 AND 5", "id IN (1, 2)",
// "name LIKE '%a%'", "name SIMILAR TO 'a%'" or "name IS NULL". It can also be
// "id IN (SELECT ...)" when subquery is true (see is_pushed_down_subquery).
// The select list item of the column (in exprs) must be a column reference.
// The factor then uses that column reference instead.
//
// The value must have the same value for each row. It can have only literals,
// parameters and operations on them (see BoundExpr.constant). Thus, it has the
// same value in the query of a view, which resolves names in the schema of the
// view.
fn pushed_down_factor(factor BooleanTest, exprs []DerivedColumn, table Table, subquery bool, params map[string]Value, mut conn Connection) ?BooleanTest {
	if factor.value != none || factor.inverse {
		return none
	}

	primary := *factor.expr
	predicate := match primary {
		Predicate { primary }
		else { return none }
	}

	match predicate {
		ComparisonPredicate {
			if left := pushed_down_column(predicate.left, exprs, table, params, mut conn) {
				if is_pushed_down_value(predicate.right, params, mut conn) {
					return new_boolean_test(conn.plan_ref(BooleanPrimary(Predicate(ComparisonPredicate{
						...predicate
						left: left
					}))), false, none, false)
				}
			}
			if right := pushed_down_column(predicate.right, exprs, table, params, mut conn) {
				if is_pushed_down_value(predicate.left, params, mut conn) {
					return new_boolean_test(conn.plan_ref(BooleanPrimary(Predicate(ComparisonPredicate{
						...predicate
						right: right
					}))), false, none, false)
				}
			}
		}
		BetweenPredicate {
			if expr := pushed_down_column(predicate.expr, exprs, table, params, mut conn) {
				if is_pushed_down_value(predicate.left, params, mut conn)
					&& is_pushed_down_value(predicate.right, params, mut conn) {
					return new_boolean_test(conn.plan_ref(BooleanPrimary(Predicate(BetweenPredicate{
						...predicate
						expr: expr
					}))), false, none, false)
				}
			}
		}
		CharacterLikePredicate {
			if left := pushed_down_column(predicate.left, exprs, table, params, mut conn) {
				if is_pushed_down_pattern(predicate.right, predicate.escape, params, mut conn) {
					return new_boolean_test(conn.plan_ref(BooleanPrimary(Predicate(CharacterLikePredicate{
						...predicate
						left: left
					}))), false, none, false)
				}
			}
		}
		SimilarPredicate {
			if left := pushed_down_column(predicate.left, exprs, table, params, mut conn) {
				if is_pushed_down_pattern(predicate.right, predicate.escape, params, mut conn) {
					return new_boolean_test(conn.plan_ref(BooleanPrimary(Predicate(SimilarPredicate{
						...predicate
						left: left
					}))), false, none, false)
				}
			}
		}
		RegexLikePredicate {
			if left := pushed_down_column(predicate.left, exprs, table, params, mut conn) {
				if is_pushed_down_pattern(predicate.right, predicate.flag, params, mut conn) {
					return new_boolean_test(conn.plan_ref(BooleanPrimary(Predicate(RegexLikePredicate{
						...predicate
						left: left
					}))), false, none, false)
				}
			}
		}
		InPredicate {
			if expr := pushed_down_column(predicate.expr, exprs, table, params, mut conn) {
				pushed := if in_subquery := predicate.subquery {
					subquery && is_pushed_down_subquery(in_subquery, params, mut conn)
				} else {
					predicate.values.all(is_pushed_down_value(it, params, mut conn))
				}
				if pushed {
					return new_boolean_test(conn.plan_ref(BooleanPrimary(Predicate(InPredicate{
						...predicate
						expr: expr
					}))), false, none, false)
				}
			}
		}
		NullPredicate {
			if expr := pushed_down_column(predicate.expr, exprs, table, params, mut conn) {
				return new_boolean_test(conn.plan_ref(BooleanPrimary(Predicate(NullPredicate{
					...predicate
					expr: expr
				}))), false, none, false)
			}
		}
		else {}
	}

	return none
}

// pushed_down_column is the select list item (in exprs) of the column of table
// that side refers to, when that item is a column reference.
fn pushed_down_column(side RowValueConstructorPredicand, exprs []DerivedColumn, table Table, params map[string]Value, mut conn Connection) ?RowValueConstructorPredicand {
	column := new_column_identifier(side.pstr(params)) or { return none }
	if column.custom_id != '' || !column.is_column_of_table(conn, table) {
		return none
	}

	// Two columns with the same name have a custom_id (see
	// add_correlation_plan).
	mut position := -1
	for i, c in table.columns {
		if c.name.custom_id == '' && c.name.sub_entity_name == column.sub_entity_name {
			position = i
		}
	}
	if position < 0 || position >= exprs.len {
		return none
	}
	reference := exprs[position].column_reference() or { return none }
	if reference.custom_id != '' {
		return none
	}

	// A column of an asterisk has the full name of its table (see
	// column_derived_column). Without the qualifier, it is the same column,
	// because the query reads only one table.
	name := if reference.catalog_name != '' {
		Identifier{
			sub_entity_name: reference.sub_entity_name
		}
	} else {
		reference
	}

	return RowValueConstructorPredicand(BooleanPredicand(NonparenthesizedValueExpressionPrimary(conn.plan_ref(name))))
}

// is_pushed_down_value is true when the value side of a factor (see
// pushed_down_factor) has the same value for each row, and in each schema.
fn is_pushed_down_value(side RowValueConstructorPredicand, params map[string]Value, mut conn Connection) bool {
	// Without the scopes of the queries that contain this query, a column of a
	// different query is an unknown column, not an outer reference. Compiling
	// the value must not change the connection.
	trial := conn.begin_trial()
	defer {
		conn.end_trial(trial)
	}

	mut c := Compiler{
		conn:   conn
		params: params
		tables: {
			'': &Table{}
		}
		clause: .where_clause
	}
	value := side.compile(mut c) or { return false }

	return !value.contains_agg && (value.constant || value.parameter != '')
}

// is_pushed_down_subquery is true when the subquery of an IN has the same rows
// for each row. It also has them in the query of a view or derived table. It
// must have no outer reference (see Subquery.plan), so it compiles without the
// scopes of the queries that contain it. Its names then refer to the same
// columns in the query of the view or derived table. Compiling the subquery
// must not change the connection.
fn is_pushed_down_subquery(subquery Subquery, params map[string]Value, mut conn Connection) bool {
	trial := conn.begin_trial()
	defer {
		conn.end_trial(trial)
	}

	mut c := Compiler{
		conn:   conn
		params: params
		tables: {
			'': &Table{}
		}
		clause: .where_clause
	}
	plan := subquery.plan_column(mut c) or { return false }

	return plan.query != unsafe { nil } && !plan.contains_agg
}

// is_pushed_down_pattern is true when the pattern of a LIKE, SIMILAR TO or
// LIKE_REGEX is the same for each row. It is also true when its escape or flag
// character is (see is_pushed_down_value).
fn is_pushed_down_pattern(pattern CharacterValueExpression, escape ?&CharacterValueExpression, params map[string]Value, mut conn Connection) bool {
	if !is_pushed_down_value(CommonValueExpression(pattern), params, mut conn) {
		return false
	}
	if e := escape {
		return is_pushed_down_value(CommonValueExpression(*e), params, mut conn)
	}

	return true
}

// push_down_order also applies the ORDER BY, OFFSET and FETCH FIRST of stmt
// in the query of the view or derived table that stmt reads. Then that query
// calculates its select list only for the rows that stmt keeps. This is
// faster when the select list has a subquery. pushed_down_query does the same
// for a WHERE clause.
//
// plan is the plan of stmt, before its select list. It must read one view or
// derived table, and then only apply a WHERE clause, the ORDER BY, the OFFSET
// and the FETCH FIRST. The query of the view or derived table must apply the
// whole WHERE clause (see Plan.where_pushed). If not, the WHERE clause could
// remove rows after the query keeps only the first rows.
//
// The plan of the query must read its rows and keep some of them, then
// calculate its select list. It must not group the rows, remove duplicate
// rows or limit the rows. The query then sorts the rows, and keeps the first
// rows for the OFFSET and FETCH FIRST (see LimitOperation.keep_offset),
// before it calculates its select list. stmt still sorts and limits the rows.
//
// Each name in a sort key must be a column of the view (see
// sort_key_columns). The query then uses the select list item of the column.
// The sort key and these items must have the same value each time (see
// Clause.restriction). Thus, the two sorts have the same order.
fn push_down_order(mut plan Plan, stmt QueryExpression, body QuerySpecification, params map[string]Value, mut conn Connection) {
	fetch := stmt.fetch or { return }
	if fetch.percent || body.distinct || body.offset != none || body.fetch != none {
		return
	}

	mut first := plan.operations[0]
	if mut first is TableOperation {
		if !first.table_is_subplan {
			return
		}
		for operation in plan.operations[1..] {
			if operation is WhereOperation {
				if !plan.where_pushed {
					return
				}
			} else if operation !is OrderOperation && operation !is LimitOperation {
				return
			}
		}

		mut subplan := plan.subplans[first.table_name.id()] or { return }
		if subplan.shares_result() {
			return
		}
		mut last := subplan.operations[subplan.operations.len - 1]
		if mut last is ExprOperation {
			for operation in subplan.operations[..subplan.operations.len - 1] {
				if operation !is TableOperation && operation !is KeyOperation
					&& operation !is WhereOperation && operation !is JoinOperation {
					return
				}
			}

			result_columns := sort_key_columns(first.table, last)
			if !can_push_down_sort_keys(stmt.order, params, last.tables, result_columns, true, mut
				conn)
			{
				return
			}

			columns := subplan.operations[subplan.operations.len - 2].columns()
			mut operations := subplan.operations[..subplan.operations.len - 1].clone()
			if stmt.order.len > 0 {
				operations << conn.own_operation(new_order_operation(stmt.order, params, conn,
					columns, last.tables, result_columns))
			}
			mut limit := new_limit_operation(stmt.fetch, stmt.offset, params, mut conn,
				columns)
			limit.order = stmt.order
			limit.tables = last.tables
			limit.result_columns = result_columns
			limit.keep_offset = true
			operations << limit
			operations << last
			subplan.operations = operations
			use_join_drive(mut subplan, mut conn)
		}
	}
}

// sort_key_columns are the columns of table (a view or a derived table) that a
// sort key can use in its query (see push_down_order), with the select list
// item (in expr) of each. can_push_down_sort_keys checks the items that the
// sort keys use.
fn sort_key_columns(table Table, expr ExprOperation) map[string][]ValueExpression {
	mut columns := map[string][]ValueExpression{}
	for i, column in table.columns {
		if column.name.custom_id == '' && i < expr.exprs.len {
			columns[column.name.sub_entity_name] = [expr.exprs[i].expr]
		}
	}

	return columns
}

// can_push_down_sort_keys is true when each name in each sort key is a column
// in result_columns (see sort_key_columns). Each sort key, and each select list
// item that it uses, must also have the same value each time. They cannot
// contain a subquery, a parameter or an outer reference.
fn can_push_down_sort_keys(order []SortSpecification, params map[string]Value, tables map[string]&Table, result_columns map[string][]ValueExpression, only_result_columns bool, mut conn Connection) bool {
	// Compiling the sort keys must not change the connection (see
	// is_pushed_down_value).
	trial := conn.begin_trial()
	defer {
		conn.end_trial(trial)
	}

	mut c := Compiler{
		conn:                conn
		params:              params
		tables:              tables
		result_columns:      result_columns
		only_result_columns: only_result_columns
		clause:              .key_condition
	}
	for spec in order {
		spec.expr.compile(mut c) or { return false }
	}

	return true
}
