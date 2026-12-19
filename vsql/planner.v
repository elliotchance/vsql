// planner.v has the query planner, which finds the best way to get the rows
// of a query, DELETE or UPDATE. A plan is a list of operations. Each operation
// can take rows from the operation before it, and always gives rows to the
// next operation.

module vsql

// All of the functions in planner.v are manualfree. vsql makes a plan one time
// for each statement. The operations of the plan share values (tables, columns
// and expressions) with the syntax tree and with each other, without copies.
// Thus, -autofree frees these values two times. For now, they leak with
// -autofree.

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

@[manualfree]
fn create_plan(stmt Stmt, params map[string]Value, mut conn Connection) !Plan {
	// When vsql cannot make the plan, no plan owns the tables that vsql made
	// for it (see own_table).
	tables_mark := conn.plan_mark()
	return create_statement_plan(stmt, params, mut conn) or {
		conn.free_plan_tables(tables_mark)
		return err
	}
}

@[manualfree]
fn create_statement_plan(stmt Stmt, params map[string]Value, mut conn Connection) !Plan {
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

@[manualfree]
fn create_basic_plan(body SimpleTable, params map[string]Value, mut conn Connection, allow_virtual bool, correlation Correlation) !(Plan, map[string]&Table) {
	match body {
		QuerySpecification {
			return create_select_plan(body, params, mut conn, allow_virtual)
		}
		// VALUES
		[]RowValueConstructor {
			// The plan is made after the operation, because the function is
			// manualfree, and nothing frees the plan when there is an error.
			operation := new_values_operation(body, correlation, mut conn, params)!
			mut plan := Plan{
				operations: []PlanOperation{cap: plan_operations_cap}
			}
			plan.operations << operation

			return plan, map[string]&Table{}
		}
		SetOperation {
			// Only a query specification that is the whole query can contain a
			// NEXT VALUE FOR, not one on a side of a UNION, EXCEPT or
			// INTERSECT.
			//
			// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 1
			set_next_value := conn.next_value_not_allowed == ''
			if set_next_value {
				// A literal, because -autofree does not free the string that
				// the assignment below replaces.
				conn.next_value_not_allowed = match body.op {
					'UNION' { 'UNION' }
					'EXCEPT' { 'EXCEPT' }
					else { 'INTERSECT' }
				}
			}
			defer {
				if set_next_value {
					conn.next_value_not_allowed = ''
				}
			}

			mut plan := Plan{
				operations: []PlanOperation{cap: plan_operations_cap}
			}
			before_left := conn.recursive_reads
			mut left := create_query_expression_plan(*body.left, params, mut conn, Correlation{}) or {
				plan.free()
				return err
			}
			before_right := conn.recursive_reads
			right := create_query_expression_plan(*body.right, params, mut conn, Correlation{}) or {
				$if autofree {
					left.free()
				}
				plan.free()
				return err
			}
			// The plan owns the two sides, and the operation borrows them.
			// They are in the plan before the next error, so that the plan
			// frees them.
			left_plan := heap_plan(left)
			right_plan := heap_plan(right)
			plan.subplans['\$1'] = left_plan
			plan.subplans['\$2'] = right_plan

			// In its own query, a different query cannot remove the rows of a
			// WITH RECURSIVE query, or only some of its duplicates.
			//
			// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.j.ix.5.D
			// and 3.j.ix.5.E
			reads_left := before_right > before_left
			reads_right := conn.recursive_reads > before_right
			if body.op == 'EXCEPT' && reads_right {
				plan.free()
				return sqlstate_42601('the right side of EXCEPT cannot read a WITH RECURSIVE query in its own query')
			}
			if body.all && body.op != 'UNION' && (reads_left || reads_right) {
				plan.free()
				return owned_sqlstate_42601('${body.op} ALL cannot read a WITH RECURSIVE query in its own query')
			}

			// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.af and 1.ag
			// The function is manualfree, so it frees its copies of the columns.
			mut left_columns := left_plan.columns()
			mut right_columns := right_plan.columns()
			defer {
				$if autofree {
					unsafe {
						left_columns.free()
						right_columns.free()
					}
				}
			}
			// A pointer to each element, because V copies the element of a
			// for-in loop, and does not free the copy in a manualfree function.
			for i in 0 .. left_columns.len {
				if i >= right_columns.len {
					continue
				}
				left_column := unsafe { &left_columns[i] }
				right_column := unsafe { &right_columns[i] }
				if (left_column.typ.typ.is_datetime() && right_column.typ.typ.is_datetime()
					&& left_column.typ.has_time_zone() != right_column.typ.has_time_zone())
					|| ((body.op != 'UNION' || !body.all)
						&& (is_nondeterministic_type(left_column.typ) || is_nondeterministic_type(right_column.typ))) {
					// Locals, because -autofree does not free the parts of a
					// string that is an argument.
					left_type := left_column.typ.str()
					right_type := right_column.typ.str()
					what := '${body.op} of ${left_type} and ${right_type}'
					defer {
						$if autofree {
							unsafe {
								left_type.free()
								right_type.free()
								what.free()
							}
						}
					}
					conn.check_deterministic(what) or {
						plan.free()
						return err
					}
				}
			}

			operation := new_set_operation_operation(body, left_plan, right_plan, mut conn) or {
				plan.free()
				return err
			}
			plan.operations << operation

			return plan, map[string]&Table{}
		}
		ParenthesizedQueryExpression {
			return create_query_expression_plan(*body.expr, params, mut conn, correlation)!, map[string]&Table{}
		}
	}
}

// create_select_plan plans a query specification. It returns the plan and its
// tables by name (the plan owns the tables, see Plan.tables).
//
// The plan is on the heap while vsql makes it, and then it moves out. If the
// plan is a local, -autofree puts it on the heap itself (because it is passed
// as mut), and never frees that copy.
fn create_select_plan(body QuerySpecification, params map[string]Value, mut conn Connection, allow_virtual bool) !(Plan, map[string]&Table) {
	mut plan := &Plan{
		operations: []PlanOperation{cap: plan_operations_cap}
	}
	tables := fill_select_plan(mut plan, body, params, mut conn, allow_virtual) or {
		free_plan(plan)
		return err
	}
	return unsafe { unbox_plan(plan) }, tables
}

// fill_select_plan is create_select_plan for an empty plan.
fn fill_select_plan(mut plan Plan, body QuerySpecification, params map[string]Value, mut conn Connection, allow_virtual bool) !map[string]&Table {
	// The plan owns the tables that vsql makes for it (see own_table).
	tables_mark := conn.plan_mark()
	from_clause := body.table_expression.from_clause
	recursive_reads := conn.recursive_reads

	mut tables := map[string]&Table{}
	// -autofree does not free a local when the function returns an error.
	// The plan owns the tables, and not the map.
	mut done := false
	defer {
		if !done {
			unsafe { free_map(&tables) }
			conn.free_plan_tables(tables_mark)
		}
	}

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
				plan.operations << &SingleRowOperation{
					conn: conn
				}
				table_id := table.name.id()
				tables[table_id] = conn.own_table(&Table{
					...table.clone()
				})
			} else {
				table_plan, table := create_select_plan_without_join(body, from_clause,
					params, mut conn, allow_virtual, true, true)!
				// The empty plan has its own maps.
				unsafe { plan.free_owned() }
				plan = table_plan
				// Locals, because -autofree does not free a call result that is
				// an argument or a map key. table_with_columns makes its own
				// copy of the columns.
				table_id := table.name.id()
				result_columns := table.result_columns()
				tables[table_id] = conn.own_table(table_with_columns(table, result_columns))
			}
		}
		QualifiedJoin {
			// Q305-03 can change the order of the tables of a comma join. The
			// range variables stay in the order after FROM, which is the order
			// of the columns of "SELECT *".
			if join, names := comma_join_order(body, from_clause, params, mut conn, allow_virtual) {
				join_plan := create_join_plan(body, join, params, mut conn, allow_virtual, mut
					tables, true)!
				// The empty plan has its own maps.
				unsafe { plan.free_owned() }
				plan = join_plan
				mut ordered := map[string]&Table{}
				for name in names {
					if table := tables[name] {
						ordered[name] = table
					}
				}
				// The map moves, and its tables stay (the connection owns
				// them, see own_table).
				unsafe { free_map(&tables) }
				tables = ordered.move()
				plan.add_optimization(plan.operations.len - 1, optimization_comma_join_order)
			} else {
				join_plan := create_join_plan(body, from_clause, params, mut conn, allow_virtual, mut
					tables, true)!
				// The empty plan has its own maps.
				unsafe { plan.free_owned() }
				plan = join_plan
			}

			// The WHERE clause applies to the joined rows, so vsql applies it
			// after the join. vsql also uses it to read fewer rows of the
			// tables that are never NULL-extended. It is also part of the
			// condition of a comma join (see create_join_plan).
			add_where_plan(mut &plan, body, params, conn, tables, [])!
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
		//
		// A local, because -autofree does not free a call result that is
		// the array of a for-in loop or an argument here.
		distinct_columns := plan.columns()
		for column in distinct_columns {
			if is_nondeterministic_type(column.typ) {
				conn.check_deterministic('SELECT DISTINCT of ${column.typ}') or {
					return err
				}
			}
		}
		distinct := new_distinct_operation(mut conn, params, body.exprs, tables,
			distinct_columns) or {
			return err
		}
		plan.operations << distinct
	}

	conn.take_plan_tables(mut plan, tables_mark)

	done = true
	return tables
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
@[manualfree]
fn create_join_plan(body QuerySpecification, join QualifiedJoin, params map[string]Value, mut conn Connection, allow_virtual bool, mut tables map[string]&Table, preserved bool) !Plan {
	// The plan is on the heap while vsql makes it (like create_select_plan),
	// so that vsql can free it when there is an error.
	mut plan := &Plan{
		operations: []PlanOperation{cap: plan_operations_cap}
	}
	fill_join_plan(mut plan, body, join, params, mut conn, allow_virtual, mut tables,
		preserved) or {
		free_plan(plan)
		return err
	}
	return unsafe { unbox_plan(plan) }
}

// restore_lateral_hidden sets lateral_hidden back to saved (see
// fill_join_plan). The list owns its names, and an assignment to a field
// through a reference does not free the old list, so it is freed first.
@[manualfree]
fn (mut conn Connection) restore_lateral_hidden(saved []string) {
	$if autofree {
		unsafe { conn.lateral_hidden.free() }
	}
	// The function is manualfree, so the list moves (the caller gives a copy).
	conn.lateral_hidden = saved
}

// fill_join_plan is create_join_plan for an empty plan.
@[manualfree]
fn fill_join_plan(mut plan Plan, body QuerySpecification, join QualifiedJoin, params map[string]Value, mut conn Connection, allow_virtual bool, mut tables map[string]&Table, preserved bool) ! {
	// The function is manualfree, so the defers free its own values, also
	// when there is an error. The operation has its own copies of them.
	mut outside_join := tables.keys()
	defer {
		$if autofree {
			unsafe { outside_join.free() }
		}
	}

	mut before_left := tables.keys()
	defer {
		$if autofree {
			unsafe { before_left.free() }
		}
	}
	first_table := tables.len
	reads_before_left := conn.recursive_reads
	mut left := create_table_reference_plan(body, join.left_table,
		params, mut conn, allow_virtual, mut tables, preserved && join.join_type !in [
			.right,
			.full,
		])!
	mut before_right := tables.keys()
	defer {
		$if autofree {
			unsafe { before_right.free() }
		}
	}
	reads_before_right := conn.recursive_reads
	lateral_hidden := conn.lateral_hidden.clone()
	if join.join_type in [.right, .full] {
		// The list moves the names of hidden, so only the buffer of hidden is
		// freed.
		hidden := before_right.filter(it !in before_left)
		conn.lateral_hidden << hidden
		unsafe { free_array_buffer(&hidden) }
	}
	right := create_table_reference_plan(body, join.right_table,
		params, mut conn, allow_virtual, mut tables, preserved && join.join_type !in [
			.left,
			.full,
		]) or {
		conn.restore_lateral_hidden(lateral_hidden)
		$if autofree {
			unsafe { left.free() }
		}
		return err
	}
	conn.restore_lateral_hidden(lateral_hidden)
	// The plan owns the two sides, and the JoinOperation borrows them. They
	// are in the plan before the next error, so that the plan frees them.
	mut left_plan := heap_plan(left)
	mut right_plan := heap_plan(right)
	plan.subplans['\$1'] = left_plan
	plan.subplans['\$2'] = right_plan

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
	mut left_columns := left_plan.columns()
	mut right_columns := right_plan.columns()
	defer {
		$if autofree {
			unsafe {
				left_columns.free()
				right_columns.free()
			}
		}
	}

	range_variable := '\$USING${tables.len}'
	defer {
		$if autofree {
			unsafe { range_variable.free() }
		}
	}
	mut common_columns := []CommonColumn{}
	mut specification := match join.specification {
		BooleanValueExpression {
			join.specification
		}
		NaturalJoin {
			// A local, because -autofree does not free a call result that is an
			// argument.
			names := natural_join_columns(left_columns, right_columns)
			common_columns = new_common_columns(names, join.join_type, left_columns, right_columns,
				range_variable) or {
				$if autofree {
					unsafe { names.free() }
				}
				return err
			}
			// The function is manualfree, so it frees the names.
			$if autofree {
				unsafe { names.free() }
			}
			join_equalities(mut conn, common_columns)
		}
		[]Identifier {
			common_columns = new_common_columns(join.specification, join.join_type, left_columns,
				right_columns, range_variable)!
			join_equalities(mut conn, common_columns)
		}
	}

	mut join_tables := tables.clone()
	// An index, because V copies the element of a for-in loop, and does not
	// free the copy in a manualfree function.
	for i in 0 .. outside_join.len {
		join_tables.delete(outside_join[i])
	}

	// A WHERE condition that compares a column of each side can also be a
	// condition of a comma join (or CROSS JOIN), which is an INNER join. Then
	// the join can use a key or a hash table for it, instead of making every
	// pair of rows (see add_where_join_condition).
	mut where_join_condition := false
	if join.cross && preserved && conn.optimization_enabled(optimization_where_join_condition) {
		specification, where_join_condition = add_where_join_condition(specification, body,
			params, left_columns, right_columns)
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
	// The function is manualfree. The compiler has join_tables (not a copy),
	// so it frees them too. The join operation has its own copy. The params
	// belong to the statement, so the compiler gets an empty map first.
	defer {
		$if autofree {
			unsafe {
				c.params = map[string]Value{}
			}
			unsafe { free_compiler(&c) }
		}
	}
	// A local, because -autofree does not free the result of a call with "!"
	// that is an argument (see set_boolean_type).
	mut condition := specification.compile(mut c)!
	c.set_boolean_type(mut condition)
	contains_agg := condition.contains_agg
	unsafe { drop_bound_expr(&condition) }
	check_no_aggregate(contains_agg, 'a join condition')!

	check_join_condition(mut conn, params, join_tables, specification)!

	mut left_names := before_right.filter(it !in before_left)
	mut right_names := tables_after(tables, before_right)
	// A FULL join needs all of the rows of the right side to find the rows
	// that did not match. Thus, it does not use a lookup. A JSON_TABLE on the
	// right side of an INNER or LEFT join can refer to the left side. Thus,
	// vsql reads the right side again for each row of the left side
	// (lateral).
	//
	// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 5
	lateral := join.join_type in [.inner, .left] && contains_json_table(join.right_table)
	// An INNER join can read either side first. Sometimes only the right side
	// has a key that the WHERE clause can use. Then vsql reads the rows of the
	// right side first. For each of them, it finds the rows of the left side
	// with a lookup, and does not read all of the left side. An example is
	// "FROM t1 JOIN t2 ON t1.x = t2.y WHERE t2.z = 1", with a PRIMARY KEY on x
	// and an index on z (see Q305-01). When the left side has no lookup, vsql
	// reads the left side first.
	swap_by_key := join.join_type == .inner && !lateral && reads_by_key(right)
		&& !reads_by_key(left) && conn.optimization_enabled(optimization_join_order)
	// With statistics, an INNER join also reads the right side first when it
	// has fewer estimated rows than the left side (see Q305-02). Thus, the
	// join finds the rows of the larger side with fewer lookups.
	swap_by_rows := !swap_by_key && join.join_type == .inner && !lateral
		&& !conn.keep_join_order && conn.optimization_enabled(optimization_join_order_rows)
		&& has_fewer_rows(right, left)
	swap := swap_by_key || swap_by_rows
	// The lookup is assigned from each call, and not copied from another
	// variable. -autofree copies it (clone), and the function is manualfree, so
	// nothing would free the other variable. A RIGHT JOIN or a swapped join is
	// never FULL or lateral.
	mut lookup := ?JoinLookup(none)
	if join.join_type == .right || swap {
		lookup = join_lookup(join.left_table, left_names, right_names, specification,
			tables, params, mut conn, allow_virtual)
	}
	outer_is_right := join.join_type == .right || (swap && lookup != none)
	if !outer_is_right && join.join_type != .full && !lateral {
		lookup = join_lookup(join.right_table, right_names, left_names, specification,
			tables, params, mut conn, allow_virtual)
	}
	mut scan_plan := ?&Plan(none)
	if l := lookup {
		// EXPLAIN shows the lookup instead of reading the whole table.
		inner := if outer_is_right { '\$1' } else { '\$2' }
		mut inner_plan := plan.subplans[inner] or { &Plan{} }
		// Locals, because the function is manualfree (they are freed at the end
		// of the block). A map has its own copy of a key.
		table_id := l.table.name.id()
		base_table_id := l.base_table.name.id()
		if table_id == base_table_id {
			// A PRIMARY KEY lookup reads the rows in the same order as reading
			// the table. Thus, the join can read the table instead, see
			// JoinOperation.scan_plan. The scan plan then owns the operation
			// that reads the table. If not, the operation is not needed.
			if l.operation.index == none && inner_plan.operations.len == 1
				&& inner_plan.subplans.len == 0 {
				scan_plan = &Plan{
					operations: shallow_operations(inner_plan.operations)
				}
			} else {
				free_operation(&inner_plan.operations[0])
			}
			inner_plan.operations[0] = l.operation
		} else {
			// The TableOperation gets its rows from its own subplans, which
			// are the subplans of inner_plan. The lookup replaces the table
			// there (below). Thus, the TableOperation of scan_plan needs its
			// own subplans, or it would read the table with the lookup
			// (without a row, so it would read all of the rows).
			first := &inner_plan.operations[0]
			if l.operation.index == none && inner_plan.operations.len == 1
				&& inner_plan.subplans.len == 1 && first is TableOperation {
				if table_plan := inner_plan.subplans[table_id] {
					subplans := {
						table_id: table_plan
					}
					// The scan plan has its own copy of the operation, which
					// shares the map of subplans of the scan plan (see
					// TableOperation.free). The scan plan owns the subplan of
					// the table (and the inner plan does not, see below).
					table_operation := first as TableOperation
					scan_plan = &Plan{
						operations: [
							PlanOperation(&TableOperation{
								table_name:       table_operation.table_name.clone()
								table_is_subplan: table_operation.table_is_subplan
								table:            table_operation.table.clone()
								params:           table_operation.params
								conn:             table_operation.conn
								subplans:         subplans
							}),
						]
						subplans:   subplans
					}
				}
			}
			// The operation of the inner plan still reads the subplan of the
			// table, so the inner plan keeps it (see hidden_subplans).
			if table_plan := inner_plan.subplans[table_id] {
				if scan_plan == none {
					inner_plan.hidden_subplans << table_plan
				}
			}
			inner_plan.subplans[table_id] = &Plan{
				operations: [PlanOperation(l.operation)]
			}
		}
		$if autofree {
			unsafe {
				table_id.free()
				base_table_id.free()
			}
		}
	}

	// The tables on the side that is not preserved can be all NULLs, for all
	// declared types of their columns.
	mut null_extended := match join.join_type {
		.inner { []string{} }
		.left { tables_after(tables, before_right) }
		.right { before_right.filter(it !in before_left) }
		.full { tables_after(tables, before_left) }
	}
	// A pointer to each element, because V copies the element of a for-in
	// loop, and does not free the copy in a manualfree function.
	for i_name in 0 .. null_extended.len {
		name := unsafe { &null_extended[i_name] }
		table := tables[*name] or { continue }
		mut columns := possibly_nullable_columns(table.columns)
		tables[*name] = conn.own_table(table_with_columns(table, columns))
		$if autofree {
			unsafe { columns.free() }
		}
	}

	mut join_operation := new_join_operation(left_columns, join.join_type, right_columns,
		specification, common_columns, params, conn, plan, join_tables, lookup, lateral,
		outer_is_right)
	// The plan owns the scan plan, and the JoinOperation borrows it.
	if sp := scan_plan {
		plan.hidden_subplans << sp
	}
	join_operation.scan_plan = scan_plan
	join_operation.fewer_rows_first = swap_by_rows && outer_is_right
	plan.operations << join_operation
	if where_join_condition {
		plan.add_optimization(plan.operations.len - 1, optimization_where_join_condition)
	}

	if common_columns.len > 0 {
		new_tables := add_common_columns_range_variable(tables, first_table, range_variable,
			common_columns, mut conn)
		// The plan owns the tables, and not the map. -autofree does not free
		// the map that an assignment to a mut parameter replaces. A copy of the
		// bytes, because V copies a map only with clone or move. move makes a
		// new map that the function (manualfree) does not free.
		unsafe {
			free_map(&tables)
			C.memcpy(&tables, &new_tables, sizeof(map[string]&Table))
		}
	}

	// The function is manualfree, so it frees its own values. The operation
	// has its own copies of them.
	// The lookup has its own copies of the tables (see join_lookup).
	if l := lookup {
		unsafe {
			free_table_fields(&l.base_table)
			free_table_fields(&l.table)
		}
	}
	$if autofree {
		unsafe {
			left_names.free()
			right_names.free()
			null_extended.free()
		}
	}
	drop_common_columns(&common_columns)
}

// tables_after are the names in tables that are not in before.
fn tables_after(tables map[string]&Table, before []string) []string {
	mut names := []string{}
	for name, _ in tables {
		if name !in before {
			names << name
		}
	}
	return names
}

// check_join_condition compiles the condition of a join. Like WHERE, vsql
// compiles it to find errors when there are no rows. An aggregate function of
// an outer query (which is a value here) is permitted. It is not manualfree
// (unlike create_join_plan), so that -autofree frees the compiler.
//
// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 6
// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
fn check_join_condition(mut conn Connection, params map[string]Value, tables map[string]&Table, specification BooleanValueExpression) ! {
	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
		clause: .join_condition
	}
	checked := c.check_boolean(specification)!
	check_no_aggregate(checked.contains_agg, 'a join condition')!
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
fn add_where_join_condition(specification BooleanValueExpression, body QuerySpecification, params map[string]Value, left_columns Columns, right_columns Columns) (BooleanValueExpression, bool) {
	// The specification of a comma join is always TRUE (see new_cross_join), so
	// the equalities are the whole condition.
	where := body.table_expression.where_clause or { return specification, false }

	mut term := ?BooleanTerm(none)
	for factor in and_factors(where) {
		if !is_join_equality(factor, left_columns, right_columns, params) {
			continue
		}
		term = if t := term {
			new_boolean_and(new_ref(t), factor)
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
	reference &TablePrimary
	plan      Plan
	// names are the range variables of the table.
	names []string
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
//
// The references are pointers to the nodes of the join, and not copies,
// because -autofree would free a copy and the join.
fn comma_join_order(body QuerySpecification, join QualifiedJoin, params map[string]Value, mut conn Connection, allow_virtual bool) ?(QualifiedJoin, []string) {
	if conn.keep_join_order || !conn.optimization_enabled(optimization_comma_join_order) {
		return none
	}

	references := comma_join_references(&join) or { return none }
	if references.len < 3 {
		return none
	}

	// The plans of the tables here are only to choose the order. Thus, they do
	// not count the reads of a WITH RECURSIVE query (see
	// Connection.recursive_reads) or add warnings. save_warnings moves the
	// warnings, and restore_warnings frees the warnings of the plans.
	recursive_reads := conn.recursive_reads
	warning_count := conn.warning_count
	saved_warnings := conn.save_warnings()
	more_conditions := conn.more_conditions
	defer {
		conn.recursive_reads = recursive_reads
		conn.warning_count = warning_count
		conn.restore_warnings(saved_warnings)
		conn.more_conditions = more_conditions
	}

	// The connection owns the tables (see own_table), so the map frees only
	// itself.
	mut tables := map[string]&Table{}
	mut items := []CommaJoinTable{cap: references.len}
	for reference in references {
		if reference.body !is Identifier {
			return none
		}
		name := reference.body as Identifier
		if _, _ := conn.find_view(name) {
			return none
		}
		resolved := conn.resolve_table_identifier(name, allow_virtual) or {
			drop_error(err)
			return none
		}
		catalog := conn.catalogs[resolved.catalog_name] or { return none }
		storage_id := resolved.storage_id()
		if storage_id !in catalog.storage.tables {
			return none
		}
		before := tables.keys()
		plan := create_table_reference_plan(body, *reference, params, mut conn, allow_virtual, mut
			tables, true) or {
			drop_error(err)
			return none
		}
		// Locals, because -autofree does not free a call result that is the
		// receiver of a call.
		after := tables.keys()
		names := after.filter(it !in before)
		items << CommaJoinTable{reference, plan, names}
	}

	// The first table has a key for the WHERE clause. With statistics, it is
	// the table that has the fewest estimated rows of them.
	mut first := -1
	for i in 0 .. items.len {
		if reads_by_key(items[i].plan) && (first < 0 || has_fewer_rows(items[i].plan, items[first].plan)) {
			first = i
		}
	}
	if first < 0 {
		return none
	}

	mut order := [first]
	mut columns := plan_columns(items[first].plan.operations)
	for order.len < items.len {
		mut next := -1
		for i in 0 .. items.len {
			if i in order {
				continue
			}
			// The connection owns the TRUE (see Connection.plan_ref).
			condition := true_condition(conn.plan_ref(true_primary()))
			item_columns := plan_columns(items[i].plan.operations)
			specification, joined := add_where_join_condition(condition, body, params,
				columns, item_columns)
			if !joined {
				continue
			}
			mut outer_names := []string{}
			for j in order {
				outer_names << items[j].names
			}
			inner := TableReference(*items[i].reference)
			if has_join_lookup(inner, items[i].names, outer_names, specification, tables,
				params, mut conn, allow_virtual)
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
		// Each column, because -autofree does not free the array that "<<" adds.
		next_columns := plan_columns(items[next].plan.operations)
		for column in next_columns {
			columns << column
		}
	}

	if is_identity_order(order) {
		return none
	}

	// The connection owns the references (see Connection.plan_ref).
	first_reference := conn.plan_ref(TableReference(*items[order[0]].reference))
	second_reference := conn.plan_ref(TableReference(*items[order[1]].reference))
	mut reordered := conn.new_cross_join(first_reference, second_reference)
	for i in order[2..] {
		left := conn.plan_ref(TableReference(reordered))
		right := conn.plan_ref(TableReference(*items[i].reference))
		reordered = conn.new_cross_join(left, right)
	}
	// Copies, because -autofree frees the names with the items, and "<<" of an
	// array does not copy its strings.
	mut names := []string{}
	for i in 0 .. items.len {
		for name in items[i].names {
			names << name.clone()
		}
	}

	return reordered, names
}

// comma_join_references are the tables of a comma join (or CROSS JOIN), in the
// order after FROM. It is none if a part of the join is not a cross join of
// tables. Each is a pointer to the node in the join.
fn comma_join_references(join &QualifiedJoin) ?[]&TablePrimary {
	mut references := []&TablePrimary{}
	mut node := unsafe { join }
	for {
		if !node.cross {
			return none
		}
		right := node.right_table
		// The address of a variable that match casts is the address of the
		// value in the sum type, and not of a copy.
		match right {
			TablePrimary { references.prepend(unsafe { &right }) }
			else { return none }
		}
		left := node.left_table
		match left {
			QualifiedJoin {
				node = unsafe { &left }
			}
			TablePrimary {
				references.prepend(unsafe { &left })
				break
			}
		}
	}

	return references
}

// is_identity_order is true when order is 0, 1, 2 and so on.
fn is_identity_order(order []int) bool {
	for i in 0 .. order.len {
		if order[i] != i {
			return false
		}
	}
	return true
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
@[manualfree]
fn join_lookup(inner_reference TableReference, inner_names []string, outer_names []string, specification BooleanValueExpression, tables map[string]&Table, params map[string]Value, mut conn Connection, allow_virtual bool) ?JoinLookup {
	// The name is read in place, because the value of a match expression is a
	// copy that this manualfree function would not free.
	if inner_reference !is TablePrimary {
		return none
	}
	inner := unsafe { &(inner_reference as TablePrimary) }
	if inner.body !is Identifier {
		return none
	}
	inner_name := conn.resolve_table_identifier(inner.body as Identifier, allow_virtual) or { return no_value[JoinLookup](err) }
	table_name_id := inner_name.storage_id()
	// The function is manualfree, so it frees the name and the id.
	defer {
		$if autofree {
			unsafe { table_name_id.free() }
			drop_identifier(&inner_name)
		}
	}
	mut catalog := conn.catalogs[inner_name.catalog_name] or { return none }
	if (allow_virtual && table_name_id in catalog.virtual_tables)
		|| table_name_id !in catalog.storage.tables {
		return none
	}

	// The map borrows the tables, and the function is manualfree, so it frees
	// only the map.
	mut value_tables := map[string]&Table{}
	for table_name, outer_table in tables {
		if table_name in outer_names {
			value_tables[table_name] = outer_table
		}
		// The loop has a copy of each key, and the map has its own copy.
		$if autofree {
			unsafe { table_name.free() }
		}
	}
	// The function is manualfree, so it frees the map (but not the tables,
	// which it borrows).
	defer {
		$if autofree {
			unsafe { free_map(&value_tables) }
		}
	}
	table := tables[inner_names[0]] or { return none }
	base_table := catalog.storage.table(table_name_id)
	// The function is manualfree, so it frees its table. The lookup has its
	// own copy of it (see create_join_plan).
	defer {
		$if autofree {
			unsafe { free_table_fields(&base_table) }
		}
	}
	// A local, because -autofree does not free a call result that is an
	// argument.
	factors := and_factors(specification)
	defer {
		$if autofree {
			unsafe { factors.free() }
		}
	}
	// The lookup reads a range of the key, so it also needs the optimization of
	// that range.
	keys := KeyChoice{
		primary_key: conn.optimization_enabled(optimization_primary_key_join)
			&& conn.optimization_enabled(optimization_primary_key_range)
		indexes:     conn.optimization_enabled(optimization_index_join)
			&& conn.optimization_enabled(optimization_index_range)
	}
	choice := best_key_operation(factors, base_table, table, value_tables, none, params,
		keys, mut conn)
	operation := choice.operation or { return none }

	// The function is manualfree, so the lookup gets copies (clone) of the
	// tables: the defer frees base_table, and tables has table.
	return JoinLookup{base_table.clone(), table.clone(), operation}
}

// has_join_lookup is true if join_lookup finds a lookup. It frees the lookup,
// because comma_join_order is manualfree and uses only whether there is one.
// It is manualfree, so that -autofree does not also free the lookup.
@[manualfree]
fn has_join_lookup(inner_reference TableReference, inner_names []string, outer_names []string, specification BooleanValueExpression, tables map[string]&Table, params map[string]Value, mut conn Connection, allow_virtual bool) bool {
	lookup := join_lookup(inner_reference, inner_names, outer_names, specification,
		tables, params, mut conn, allow_virtual) or { return false }
	$if autofree {
		unsafe {
			free_table_fields(&lookup.base_table)
			free_table_fields(&lookup.table)
		}
		operation := PlanOperation(lookup.operation)
		free_operation(&operation)
	}
	return true
}

// add_common_columns_range_variable moves the common columns of a named columns
// join to a new range variable with an implementation-dependent name. It
// removes them from the range variables of the two sides. Thus, only an
// unqualified name can refer to a common column, and "t.*" does not include it.
// The new range variable is in front of the tables of the join (from
// first_table), because its columns are first in "SELECT *".
//
// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 10.a.ii, 10.f.iv and 11.a.i
@[manualfree]
fn add_common_columns_range_variable(tables map[string]&Table, first_table int, range_variable string, common_columns []CommonColumn, mut conn Connection) map[string]&Table {
	// The function is manualfree, so it frees the ids and the map. It uses
	// indexes, because V copies the element of a for-in loop.
	mut hidden := map[string]bool{}
	for j in 0 .. common_columns.len {
		left_id := common_columns[j].left.name.id()
		right_id := common_columns[j].right.name.id()
		hidden[left_id] = true
		hidden[right_id] = true
		$if autofree {
			unsafe {
				left_id.free()
				right_id.free()
			}
		}
	}

	mut new_tables := map[string]&Table{}
	mut i := 0
	for name, table in tables {
		if i == first_table {
			new_tables[range_variable] = conn.own_table(&Table{
				// A copy, because the caller frees range_variable.
				name:    Identifier{
					custom_id: range_variable.clone()
				}
				columns: common_columns.map(it.column)
			})
		}
		mut columns := []Column{cap: table.columns.len}
		for j in 0 .. table.columns.len {
			column_id := table.columns[j].name.id()
			if column_id !in hidden {
				columns << table.columns[j]
			}
			$if autofree {
				unsafe { column_id.free() }
			}
		}
		new_tables[name] = conn.own_table(table_with_columns(table, columns))
		// table_with_columns makes its own copy of the columns.
		unsafe { free_columns(&columns) }
		// The loop has a copy of each key, and the map has its own copy.
		$if autofree {
			unsafe { name.free() }
		}
		i++
	}
	unsafe { free_map(&hidden) }

	return new_tables
}

// correlated_stored_table is the stored table of a table with a correlation
// name, such as t in "t AS x", when plan only reads the table (see
// create_select_plan_without_join). It is none for a view, which has no key.
//
// It is manualfree because the operation that it reads is a copy of the
// operation of the plan. -autofree would free the data that they share (such as
// the subplans).
@[manualfree]
fn correlated_stored_table(table_reference TablePrimary, plan Plan, table Table, mut conn Connection) ?Table {
	// There is no local for the body, because -autofree copies the sum type
	// for a local and does not free the copy.
	if table_reference.body !is Identifier
		|| table_reference.correlation.name.sub_entity_name == '' {
		return none
	}
	if conn.is_view(table_reference.body as Identifier) {
		return none
	}
	// add_correlation_plan always reads the table from a subplan.
	subplan := plan.subplans[table.name.id()] or { return none }
	if subplan.operations.len != 1 || !reads_stored_table(subplan.operations[0]) {
		return none
	}

	return (subplan.operations[0] as TableOperation).table.clone()
}

// reads_by_key is true when plan reads only some of the rows of its table with
// a key that the WHERE clause chose (see create_table_reference_plan). The key
// can also be in the subplan of a table with a correlation name.
//
// It is manualfree, because first and subplan are copies of parts of plan,
// which the caller owns.
@[manualfree]
fn reads_by_key(plan Plan) bool {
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
fn has_fewer_rows(a Plan, b Plan) bool {
	a_rows := estimated_rows(a) or { return false }
	b_rows := estimated_rows(b) or { return false }

	return a_rows < b_rows
}

// estimated_rows is the estimate of the rows of the last step of plan.
fn estimated_rows(plan Plan) ?f64 {
	steps := plan.plan_steps()
	// Not a copy of the step, because -autofree then frees it with steps.
	return if steps.len == 0 { none } else { steps[steps.len - 1].estimate.rows }
}

// first_operation is a reference to the first operation of the plan. A copy of
// the operation ("first := plan.operations[0]") moves it out of the array, and
// leaves an empty operation in its place.
fn (p &Plan) first_operation() &PlanOperation {
	return unsafe { &p.operations[0] }
}

fn reads_stored_table(op PlanOperation) bool {
	if op is TableOperation {
		return !op.table_is_subplan
	}

	return false
}

@[manualfree]
fn create_table_reference_plan(body QuerySpecification, table_reference TableReference, params map[string]Value, mut conn Connection, allow_virtual bool, mut tables map[string]&Table, preserved bool) !Plan {
	match table_reference {
		TablePrimary {
			// A JSON_TABLE can refer to the tables before it, except the
			// tables on the left of a RIGHT or FULL join that contains it.
			//
			// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 20.a
			if table_reference.body is JsonTable {
				// The old map is freed, because -autofree does not free the
				// map that an assignment to a field replaces.
				unsafe { free_map(&conn.lateral_tables) }
				conn.lateral_tables = tables.clone()
				// An index, because V copies the element of a for-in loop,
				// and does not free the copy in a manualfree function.
				for i in 0 .. conn.lateral_hidden.len {
					conn.lateral_tables.delete(conn.lateral_hidden[i])
				}
			}
			mut plan, table := create_select_plan_without_join(body, table_reference,
				params, mut conn, allow_virtual, false, preserved
					&& conn.optimization_enabled(optimization_filter_before_join))!

			// vsql applies the WHERE clause after the join. But when the rows
			// of the table cannot be NULL-extended (see create_join_plan), vsql
			// can use a key. It then reads only the rows that the WHERE clause
			// can be true for. vsql reads a view from a subplan, so a view has
			// no key.
			if preserved && plan.operations.len == 1 {
				first := plan.first_operation()
				if reads_stored_table(first) && table_reference.correlation.name.sub_entity_name == '' {
					choice := key_operation(body, table, table, params, mut conn)
					if operation := choice.read_operation() {
						// The operation has its own copy of the table.
						free_operation(&plan.operations[0])
						plan.operations[0] = operation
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
						// The function is manualfree, and base_table is a copy.
						plan.free()
						plan = Plan{}
						// A subplan on the heap, because the plan keeps it. A
						// Plan value would be a reference to the stack.
						key_table := add_correlation_plan(mut &plan, table_reference.correlation.name,
							&Plan{
								operations: [operation]
							}, table_reference.correlation, params, mut conn)!
						$if autofree {
							unsafe { free_table_fields(&key_table) }
						}
					}
					plan.add_scan_choice(choice, table_reference.correlation.name)
					// -autofree does not free base_table, because it counts
					// key_operation as borrowing it. The operations keep their
					// own copies of the table.
					$if autofree {
						unsafe { free_table_fields(&base_table) }
					}
				}
			}

			// A row keeps each value by its table and column name, so a query
			// cannot use the same table two times. A correlation name also
			// cannot be the unqualified name of a different table.
			//
			// ISO/IEC 9075-2:2023, 7.5, <from clause>, Syntax Rules, 6.c
			check_range_variable(table.name, tables) or {
				// The function is manualfree, so it frees what it got.
				unsafe { free_table_fields(&table) }
				plan.free()
				return err
			}
			mut result_columns := table.result_columns()
			tables[table.name.id()] = conn.own_table(table_with_columns(table, result_columns))
			$if autofree {
				unsafe { result_columns.free() }
			}
			if preserved {
				add_table_where_plan(mut plan, body, params, mut conn, tables[table.name.id()] or {
					&Table{}
				})
			}
			// The function is manualfree, so it frees the table that it got.
			unsafe { free_table_fields(&table) }

			return plan
		}
		QualifiedJoin {
			return create_join_plan(body, table_reference, params, mut conn,
				allow_virtual, mut tables, preserved)
		}
	}
}

// check_range_variable checks that a query does not use the same table two
// times, because a row keeps each value by its table and column name. A
// correlation name also cannot be the unqualified name of a different table.
//
// ISO/IEC 9075-2:2023, 7.5, <from clause>, Syntax Rules, 6.c
fn check_range_variable(name Identifier, tables map[string]&Table) ! {
	if name.id() in tables {
		// Subqueries without a correlation name all use the same name.
		if name.custom_id != '' {
			return sqlstate_42601('each subquery in FROM needs its own correlation name')
		}

		return sqlstate_42601('table name ${name} specified more than once')
	}
	for _, other in tables {
		if is_same_range_variable(name, other.name) {
			// A local, because -autofree does not free a call result in an
			// interpolation.
			range_variable := unqualified_range_variable(name)
			return sqlstate_42601('table name ${range_variable} specified more than once')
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
	// when vsql compiles the whole WHERE clause. A clone that replaces the
	// warnings would leak the conditions that vsql adds here.
	mut saved := SavedWarnings{}
	mut warnings := []IError{}
	$if autofree {
		saved = conn.save_warnings()
	} $else {
		warnings = conn.warnings.clone()
	}
	mut scopes := conn.take_subquery_scopes()
	defer {
		$if autofree {
			conn.restore_warnings(saved)
		} $else {
			conn.warnings = warnings
		}
		conn.put_subquery_scopes(mut scopes)
	}

	// A key of the table (see create_table_reference_plan) already reads only
	// the rows that the factors it covers are true for.
	mut covered := []bool{}
	if plan.operations.len == 1 {
		first := &plan.operations[0]
		if first is KeyOperation {
			covered = first.covered.clone()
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
		mut compiled := condition.compile(mut c) or {
			drop_error(err)
			continue
		}
		c.set_boolean_type(mut compiled)
		if compiled.contains_agg || c.check_columns.len == 0 {
			continue
		}
		// The plan owns each term (see plan_ref). A term on the heap would
		// leak, because -autofree does not free a reference field.
		node := BooleanTerm{
			term:   term
			factor: factor
		}
		term = conn.plan_ref(node)
	}

	filter := term or { return }
	// A copy, because the plan owns the term, and -autofree frees the
	// condition.
	condition := BooleanValueExpression{
		term: own_value(*filter)
	}
	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
	}
	mut compiled := condition.compile(mut c) or { return }
	c.set_boolean_type(mut compiled)
	last_columns := plan_columns(plan.operations)
	mut operation := new_where_operation(condition, params, conn, last_columns, tables,
		[compiled], c.folds)
	operation.pushed = plan.pushed_factors.clone()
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
//
// The plan is on the heap while vsql makes it (like create_select_plan), so
// that vsql can free it when there is an error.
fn create_select_plan_without_join(body QuerySpecification, from_clause TablePrimary, params map[string]Value, mut conn Connection, allow_virtual bool, filter bool, push bool) !(Plan, Table) {
	mut plan := &Plan{
		operations: []PlanOperation{cap: plan_operations_cap}
	}
	table := fill_select_plan_without_join(mut plan, body, from_clause, params, mut
		conn, allow_virtual, filter, push) or {
		free_plan(plan)
		return err
	}
	return unsafe { unbox_plan(plan) }, table
}

// fill_select_plan_without_join is create_select_plan_without_join for an
// empty plan.
fn fill_select_plan_without_join(mut plan Plan, body QuerySpecification, from_clause TablePrimary, params map[string]Value, mut conn Connection, allow_virtual bool, filter bool, push bool) !Table {
	mut table := Table{}

	match from_clause.body {
		Identifier {
			if view, catalog_name := conn.find_view(from_clause.body) {
				if !isnil(conn.view_usage) {
					conn.view_usage.add_table(view.name)
				}
				view_plan, view_table := create_view_plan(body, from_clause, view, params, mut
					conn, catalog_name, filter, push) or {
					$if autofree {
						unsafe { catalog_name.free() }
					}
					return err
				}
				// The function is manualfree, so it frees the name.
				$if autofree {
					unsafe { catalog_name.free() }
				}
				// The empty plan has its own maps.
				unsafe { plan.free_owned() }
				plan = view_plan
				return view_table
			}

			// vsql reads a table with a correlation name, such as
			// "t AS x (c1, c2)", like a derived table, so that its rows use the
			// new names.
			if from_clause.correlation.name.sub_entity_name != '' {
				// A local, because -autofree does not free a struct literal
				// that is an argument.
				uncorrelated := TablePrimary{
					body: from_clause.body
				}
				mut subplan, base_table := create_select_plan_without_join(body, uncorrelated,
					params, mut conn, allow_virtual, false, false)!
				owned_subplan := heap_plan(subplan)
				unsafe { forget_plan(&subplan) }
				table = add_correlation_plan(mut plan, from_clause.correlation.name,
					owned_subplan, from_clause.correlation, params, mut conn)!
				if !isnil(conn.view_usage) {
					// A local, because -autofree does not free a call result
					// that is an argument.
					column_names := base_table.column_names()
					conn.view_usage.add_correlation(table, base_table.name, column_names)
				}

				// vsql can find the primary key only after the columns have
				// their new names. It then reads the table again with the
				// lookup.
				if filter {
					mut covered := []bool{}
					choice := key_operation(body, base_table, table, params, mut conn)
					if operation := choice.read_operation() {
						plan = Plan{}
						table = add_correlation_plan(mut plan, from_clause.correlation.name,
							&Plan{
								operations: [operation]
							}, from_clause.correlation, params, mut conn)!
						covered = choice.covered()
					}
					plan.add_scan_choice(choice, from_clause.correlation.name)

					add_single_table_where_plan(mut plan, body, params, mut conn, table, covered)!
				}

				return table
			}

			mut table_name := conn.resolve_table_identifier(from_clause.body, allow_virtual)!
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
				// A pointer, because the catalog owns the table.
				virtual_table := unsafe { &catalog.virtual_tables[table_name_id] }
				plan.operations << new_virtual_table_operation(table_name_id, *virtual_table,
					conn)
				table = virtual_table.table()
				conn.flag_information_schema_view(table_name)
				if conn.flagging {
					conn.flag_all(virtual_table.features)
				}
				if filter {
					add_single_table_where_plan(mut plan, body, params, mut conn, table, [])!
				}
			} else if table_name_id in catalog.storage.tables {
				table = catalog.storage.table(table_name_id)
				conn.flag_subquery_table(table_name)

				// The table operation is only made when there is no key operation.
				// A local PlanOperation made from it, and replaced by the key,
				// was freed again by -autofree. It has its own copy of the
				// table, which the function also returns.
				mut covered := []bool{}
				mut scan_instead_of_index := false
				mut key := ?PlanOperation(none)
				if filter {
					choice := key_operation(body, table, table, params, mut conn)
					if k := choice.read_operation() {
						key = k
						covered = choice.covered()
					} else {
						scan_instead_of_index = choice.scan_instead_of_index
					}
				}
				if k := key {
					plan.operations << k
				} else {
					plan.operations << &TableOperation{table_name.clone(), false, table.clone(), unsafe { params }, conn, unsafe { plan.subplans }, [], StepStats{}, false, false}
				}
				if scan_instead_of_index {
					plan.add_optimization(plan.operations.len - 1, optimization_scan_instead_of_index)
				}

				if filter {
					add_single_table_where_plan(mut plan, body, params, mut conn, table, covered)!
				}
			} else {
				return sqlstate_42p01_table(table_name)
			}
		}
		JsonTable {
			table = json_table_plan(mut plan, from_clause.body, from_clause.correlation,
				params, mut conn)!

			if filter {
				add_single_table_where_plan(mut plan, body, params, mut conn, table, [])!
			}
		}
		TableFunction {
			table = table_function_plan(mut plan, from_clause.body, from_clause.correlation,
				params, mut conn)!

			if filter {
				add_single_table_where_plan(mut plan, body, params, mut conn, table, [])!
			}
		}
		QueryExpression {
			// A function, because -autofree freed its locals only at the end
			// of the last if block (when filter was true).
			table = derived_table_plan(mut plan, from_clause, from_clause.body, body, params, mut
				conn, filter, push)!

			if filter {
				add_single_table_where_plan(mut plan, body, params, mut conn, table, [])!
			}
		}
		RecursiveQueryReference {
			// A function, because -autofree freed its locals only at the end
			// of the last if block (when filter was true).
			table = recursive_reference_plan(mut plan, from_clause, from_clause.body, params, mut
				conn)!

			if filter {
				add_single_table_where_plan(mut plan, body, params, mut conn, table, [])!
			}
		}
	}

	return table
}

// derived_table_plan is the part of fill_select_plan_without_join for a
// derived table (query is the body of from_clause).
fn derived_table_plan(mut plan Plan, from_clause TablePrimary, query QueryExpression, body QuerySpecification, params map[string]Value, mut conn Connection, filter bool, push bool) !Table {
	mut table_name := Identifier{
		custom_id: '\$1'
	}

	if from_clause.correlation.name.sub_entity_name != '' {
		// A copy, because -autofree frees table_name and from_clause.
		table_name = from_clause.correlation.name.clone()
	}

	// A derived table also cannot contain a NEXT VALUE FOR.
	//
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 1 A
	// flag, not a copy of the old value. -autofree does not free the old value
	// of a field that is assigned through a reference.
	set_next_value := conn.next_value_not_allowed == ''
	if set_next_value {
		conn.next_value_not_allowed = 'a derived table'
	}
	defer {
		if set_next_value {
			conn.next_value_not_allowed = ''
		}
	}

	in_derived_table := conn.in_derived_table
	conn.in_derived_table = true
	defer {
		conn.in_derived_table = in_derived_table
	}

	mut subplan := create_query_expression_plan(query, params, mut
		conn, from_clause.correlation)!
	// An if-guard, because with "or { unsafe { nil } }" -autofree freed
	// subplan (see recursive_reference_plan).
	if with_result := conn.with_results[from_clause.with_query] {
		subplan.with_result = with_result
	}
	owned_subplan := heap_plan(subplan)
	unsafe { forget_plan(&subplan) }
	table := add_correlation_plan(mut plan, table_name, owned_subplan, from_clause.correlation,
		params, mut conn)!

	// The query can use a key of its table for the WHERE clause, see
	// pushed_down_query. The WHERE clause cannot change the result of a WITH
	// query that other <query name>s also read (see WithResult.single_read).
	// pushed_derived_table_plan frees owned_subplan, so its with_result is a
	// local.
	with_result := owned_subplan.with_result
	mut result_table := table
	if push && !owned_subplan.shares_result() {
		if pushed, all_pushed, pushed_factors := pushed_down_query(query, *owned_subplan,
			body, table, true, params, mut conn)
		{
			result_table = pushed_derived_table_plan(mut plan, pushed, all_pushed,
				pushed_factors, with_result, table_name, from_clause, params, mut conn)!
		}
	}

	// A subquery that reads a WITH query by an outer reference reads only the
	// rows of the result that match it (Q103-06). Locals, because -autofree
	// does not free a call result that is an argument or a map key.
	if filter && with_result != unsafe { nil }
		&& conn.optimization_enabled(optimization_with_lookup) {
		table_id := table_name.id()
		if read := plan.subplans[table_id] {
			mut owned_read := unsafe { read }
			read_columns := plan_columns(owned_read.operations)
			owned_read.with_lookup = with_lookup(body, result_table, read_columns, params, mut
				conn)
		}
	}

	return result_table
}

// pushed_derived_table_plan replaces the plan of a derived table with the plan
// of its query with the pushed down WHERE parts (see pushed_down_query), and
// returns its table. vsql already planned the query one time, so it keeps the
// warnings and recursive_reads from that time.
fn pushed_derived_table_plan(mut plan Plan, pushed QueryExpression, all_pushed bool, pushed_factors []string, with_result &WithResult, table_name Identifier, from_clause TablePrimary, params map[string]Value, mut conn Connection) !Table {
	// save_warnings moves the warnings (see eval_keeping_warnings).
	warnings := conn.save_warnings()
	warning_count := conn.warning_count
	recursive_reads := conn.recursive_reads
	mut pushed_subplan := create_query_expression_plan(pushed, params, mut conn, from_clause.correlation)!
	conn.restore_warnings(warnings)
	conn.warning_count = warning_count
	conn.recursive_reads = recursive_reads
	pushed_subplan.with_result = unsafe { with_result }

	// The new plan replaces the plan (and the subplan) of the derived table.
	unsafe { plan.free() }
	plan = Plan{
		where_pushed:   all_pushed
		pushed_factors: pushed_factors.clone()
	}
	owned_subplan := heap_plan(pushed_subplan)
	unsafe { forget_plan(&pushed_subplan) }
	return add_correlation_plan(mut plan, table_name, owned_subplan, from_clause.correlation,
		params, mut conn)
}

// recursive_reference_plan is the part of fill_select_plan_without_join for a
// RecursiveQueryReference (reference is the body of from_clause).
fn recursive_reference_plan(mut plan Plan, from_clause TablePrimary, reference RecursiveQueryReference, params map[string]Value, mut conn Connection) !Table {
	// A query of the same stratum reads the previous iteration. All
	// other queries read the result of the query, like a derived table
	// when it is not recursive.
	working := reference.working()
	// correlation is a copy, because the plan frees it and the
	// statement keeps from_clause.
	// The clone of an array does not copy the strings of each identifier, so
	// each identifier is cloned. A loop, because -autofree does not free the
	// result of map in an if expression.
	mut columns := []Identifier{}
	if from_clause.correlation.columns.len == 0 {
		for i in 0 .. reference.query.columns.len {
			columns << reference.query.columns[i].clone()
		}
	} else {
		for i in 0 .. from_clause.correlation.columns.len {
			columns << from_clause.correlation.columns[i].clone()
		}
	}
	correlation := Correlation{
		name:    from_clause.correlation.name.clone()
		columns: columns
		degree:  from_clause.correlation.degree
	}
	mut subplan := if working {
		working_table_plan(reference.query, mut conn)!
	} else {
		// A flag, not a copy of the old value. -autofree does not free the old
		// value of a field that is assigned through a reference.
		set_next_value := conn.next_value_not_allowed == ''
		if set_next_value {
			conn.next_value_not_allowed = 'a WITH query'
		}
		in_derived_table := conn.in_derived_table
		conn.in_derived_table = true
		defer {
			if set_next_value {
				conn.next_value_not_allowed = ''
			}
			conn.in_derived_table = in_derived_table
		}

		if reference.query.recursive {
			recursive_query_plan(reference.query, params, mut conn)!
		} else {
			create_query_expression_plan(reference.query.query, params, mut
				conn, correlation)!
		}
	}
	// An if-guard, because with "or { unsafe { nil } }" -autofree
	// freed correlation and subplan at the next unsafe block.
	if !working {
		if with_result := conn.with_results[from_clause.with_query] {
			subplan.with_result = with_result
		}
	}
	owned_subplan := heap_plan(subplan)
	unsafe { forget_plan(&subplan) }
	return add_correlation_plan(mut plan, correlation.name, owned_subplan, correlation,
		params, mut conn)
}

// is_same_range_variable returns true if one name is a table, and the other
// name is a correlation name that is the same as its unqualified name. It is
// false for two tables, or two correlation names. The caller compares their
// full names.
//
// ISO/IEC 9075-2:2023, 7.5, <from clause>, Syntax Rules, 5.b and 5.c
@[manualfree]
fn is_same_range_variable(a Identifier, b Identifier) bool {
	if (a.entity_name != '') == (b.entity_name != '') {
		return false
	}
	// Locals, because the function is manualfree, so it frees them.
	a_name := unqualified_range_variable(a)
	b_name := unqualified_range_variable(b)
	same := a_name == b_name
	$if autofree {
		unsafe {
			a_name.free()
			b_name.free()
		}
	}
	return same
}

// unqualified_range_variable is the name of a table without its catalog and
// schema, or a correlation name. The function is manualfree, so it returns a
// copy (clone) of the name.
@[manualfree]
fn unqualified_range_variable(name Identifier) string {
	return if name.entity_name != '' {
		name.entity_name.clone()
	} else {
		name.sub_entity_name.clone()
	}
}

// duplicate_column_id is the custom_id of a column whose name is not unique in
// table_name. n is the position of the column.
fn duplicate_column_id(table_name Identifier, name string, n int) string {
	table_id := table_name.id()
	return '${table_id}.${name}\x00${n}'
}

// add_correlation_plan reads the rows of subplan as the table table_name. A
// derived column list in the correlation renames the columns.
@[manualfree]
fn add_correlation_plan(mut plan Plan, table_name Identifier, subplan &Plan, correlation Correlation, params map[string]Value, mut conn Connection) !Table {
	// The plan owns the subplan, and the TableOperation borrows it.
	owned_subplan := unsafe { subplan }
	// The map copies the key, and the function is manualfree.
	table_id := table_name.id()
	plan.subplans[table_id] = owned_subplan
	$if autofree {
		unsafe { table_id.free() }
	}

	// A derived column list must have a name for each column, and each name
	// only one time.
	//
	// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 12.b.ii.1
	correlation_columns := correlation.columns
	// The function is manualfree, so it frees its copy of the columns, and
	// their names.
	all_subplan_columns := subplan.columns()
	defer {
		$if autofree {
			drop_columns(&all_subplan_columns)
		}
	}
	// The table has the first subplan_count columns of the subplan. It is a
	// count, not a slice, because -autofree copies the array that a mut local
	// gets from another local.
	subplan_count := if correlation.degree > 0 {
		correlation.degree
	} else {
		all_subplan_columns.len
	}
	if correlation_columns.len > 0 && correlation_columns.len != subplan_count {
		return sqlstate_42601('ROW provides the wrong number of columns for the correlation')
	}

	mut seen := map[string]bool{}
	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i_column in 0 .. correlation_columns.len {
		column := unsafe { &correlation_columns[i_column] }
		if column.sub_entity_name in seen {
			unsafe { free_map(&seen) }
			return owned_sqlstate_42601('column ${column.sub_entity_name} is specified more than once')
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
	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i_col in 0 .. subplan_count {
		col := unsafe { &all_subplan_columns[i_col] }
		names[col.name.sub_entity_name]++
	}

	mut columns := []Column{cap: subplan_count}
	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i in 0 .. subplan_count {
		col := unsafe { &all_subplan_columns[i] }
		// A pointer, because -autofree copies the string of an if expression,
		// and does not free the copy in a manualfree function.
		name := if correlation_columns.len > 0 {
			unsafe { &correlation_columns[i].sub_entity_name }
		} else {
			&col.name.sub_entity_name
		}
		// The columns of a view get names like the columns of a table, because
		// a view gets a name like a table (see create_view_plan).
		columns << Column{
			// The table owns its names, so they are copies.
			name:           Identifier{
				schema_name:     table_name.schema_name.clone()
				entity_name:     if table_name.entity_name != '' {
					table_name.entity_name.clone()
				} else {
					table_name.id()
				}
				sub_entity_name: (*name).clone()
				custom_id:       if correlation_columns.len == 0 && names[*name] > 1 {
					duplicate_column_id(table_name, *name, i + 1)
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
			key := columns[i].name.id()
			source := col.name.id()
			if key !in conn.correlated_columns {
				conn.correlated_columns[key] = []string{}
			}
			mut sources := unsafe { &conn.correlated_columns[key] }
			$if autofree {
				// The list frees its old memory when it grows.
				unsafe {
					sources.flags |= .noslices
				}
			}
			sources << source.clone()
			$if autofree {
				unsafe {
					key.free()
					source.free()
				}
			}
		}
	}
	// The function is manualfree, so it frees its maps.
	unsafe {
		free_map(&seen)
		free_map(&names)
	}

	// The value must be in a variable. If it is not, V loses the value
	// (probably a bug in V).
	table := Table{
		name:    table_name.clone()
		columns: columns
	}
	// The function is manualfree, so the columns move to the table.

	// The operation has its own copy of the table, which the function also
	// returns.
	plan.operations << &TableOperation{table_name.clone(), true, table.clone(), unsafe { params }, conn, unsafe { plan.subplans }, [], StepStats{}, false, false}

	return table
}

// add_single_table_where_plan is add_where_plan for the rows of one table. The
// plan owns the copy of the table (see own_table). WhereOperation keeps its own
// copy of the map. -autofree did not free the map when it was a literal
// argument, so it is a local, and the defer frees it (map.free() makes the map
// empty, so a second free does nothing).
fn add_single_table_where_plan(mut plan Plan, body QuerySpecification, params map[string]Value, mut conn Connection, table Table, covered []bool) ! {
	// A local key, because -autofree does not free a call result that is a
	// map key.
	key := table.name.id()
	mut where_tables := {
		key: conn.own_table(&Table{
			...table.clone()
		})
	}
	defer {
		$if autofree {
			unsafe { free_map(&where_tables) }
		}
	}
	add_where_plan(mut plan, body, params, conn, where_tables, covered)!
}

// add_where_plan filters the rows of the last operation with the WHERE clause,
// if there is one. vsql calculates the condition only for each row. Thus, it
// compiles the condition here to find errors also when there are no rows.
//
// covered is true for each part of the AND (see and_factors) that is already
// true for all of the rows of the last operation (a KeyOperation). The filter
// does not include these parts. If all of the parts are covered, there is no
// filter.
@[manualfree]
fn add_where_plan(mut plan Plan, body QuerySpecification, params map[string]Value, conn &Connection, tables map[string]&Table, covered []bool) ! {
	if where := body.table_expression.where_clause {
		// The function is manualfree, so it frees its copy of the columns.
		mut last_columns := plan.operations[plan.operations.len - 1].columns()
		defer {
			$if autofree {
				unsafe { last_columns.free() }
			}
		}
		mut operation := unsafe {
			new_where_plan_operation(where, params, conn, last_columns, tables, covered)!
		}
		if !isnil(operation) {
			operation.pushed = plan.pushed_factors.clone()
			plan.operations << operation
		}
	}
}

// new_where_plan_operation is the filter of add_where_plan, or nil when the
// key covers all of the parts of where. It is not manualfree, so that
// -autofree frees the condition that it compiles. It is @[unsafe], because it
// can return nil.
@[unsafe]
fn new_where_plan_operation(where BooleanValueExpression, params map[string]Value, conn &Connection, columns Columns, tables map[string]&Table, covered []bool) !&WhereOperation {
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
	mut compiled := where.compile(mut c)!
	c.set_boolean_type(mut compiled)
	check_no_aggregate(compiled.contains_agg, 'WHERE')!

	// The filter uses the condition that vsql compiled above, and does not
	// compile it again, unless parts of it are covered. The list is a local.
	// -autofree does not free an array literal that is an argument of a
	// function that copies it into a struct.
	if !covered.any(it) {
		compiled_condition := [compiled]
		return new_where_operation(where, params, conn, columns, tables, compiled_condition,
			c.folds)
	}
	condition := uncovered_condition(mut c.conn, where, covered) or { return unsafe { nil } }
	compiled_condition := [condition.compile(mut c)!]
	return new_where_operation(condition, params, conn, columns, tables, compiled_condition,
		c.folds)
}

// uncovered_condition is the AND of the parts of where that are not covered,
// or none when all of them are covered (see add_where_plan).
fn uncovered_condition(mut conn Connection, where BooleanValueExpression, covered []bool) ?BooleanValueExpression {
	factors := and_factors(where)
	// -autofree does not free the buffer of factors, because each term has a
	// copy of a factor. The elements are shared with the terms.
	defer {
		$if autofree {
			unsafe { free_array_buffer(&factors) }
		}
	}
	mut term := ?&BooleanTerm(none)
	for i in 0 .. factors.len {
		if !covered[i] {
			// The plan owns each term (see plan_ref). A term on the heap
			// would leak, because -autofree does not free a reference field.
			node := BooleanTerm{
				term:   term
				factor: factors[i]
			}
			term = conn.plan_ref(node)
		}
	}
	uncovered := term or { return none }
	// A copy, because the plan owns the term, and -autofree frees the
	// condition.
	return BooleanValueExpression{
		term: own_value(*uncovered)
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
		if c.check(e.expr)!.contains_agg {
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
		c.check(e.expr)!
	}

	// The HAVING has the same rule, and must be a boolean.
	//
	// ISO/IEC 9075-2:2023, 7.14, <having clause>, Syntax Rules, 3
	if having := having_clause {
		c.clause = .having
		// In place, because -autofree does not free the result of a call with
		// "!" that is an argument (see set_boolean_type).
		mut compiled_having := having.compile(mut c)!
		c.set_boolean_type(mut compiled_having)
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
		// A local, because -autofree does not free a call result that is
		// an argument here.
		group_columns := plan.columns()
		// A local, because -autofree does not free a map that is an argument.
		no_result_columns := map[string][]ValueExpression{}
		order_operation := new_order_operation(order, params, conn, group_columns,
			tables, no_result_columns)
		group.order = order_operation
		// The plan owns the operation in a hidden subplan, and the group
		// borrows it.
		plan.hidden_subplans << &Plan{
			operations: [PlanOperation(order_operation)]
		}
	}
	plan.operations << group

	// The HAVING filters the groups, each of which is now a row.
	//
	// ISO/IEC 9075-2:2023, 7.14, <having clause>, General Rules, 1
	if having := having_clause {
		// Locals, because -autofree does not free a map literal or a call
		// result that is an argument.
		no_folds := map[string]Value{}
		grouped_columns := plan_columns(plan.operations)
		plan.operations << new_where_operation(having, params, conn, grouped_columns,
			tables, [], no_folds)
	}

	return has_set_function
}

@[manualfree]
fn create_delete_plan(stmt DeleteStatementSearched, params map[string]Value, mut conn Connection) !Plan {
	select_stmt := QuerySpecification{
		exprs:            AsteriskExpr(true)
		table_expression: &TableExpression{
			from_clause:  TablePrimary{
				body:        stmt.table_name
				correlation: Correlation{
					name: stmt.correlation_name
				}
			}
			where_clause: stmt.where
		}
	}

	// The function is manualfree, so the table expression has the parts of
	// stmt (they are not copies). Thus, only the table expression is freed, and
	// not its values.
	plan, tables := create_select_plan(select_stmt, params, mut conn, false) or {
		$if autofree {
			unsafe { free(select_stmt.table_expression) }
		}
		return err
	}
	// The plan owns the tables, and not the map.
	$if autofree {
		unsafe { free(select_stmt.table_expression) }
	}
	unsafe { free_map(&tables) }

	return plan
}

@[manualfree]
fn create_update_plan(stmt UpdateStatementSearched, params map[string]Value, mut conn Connection) !Plan {
	select_stmt := QuerySpecification{
		exprs:            AsteriskExpr(true)
		table_expression: &TableExpression{
			from_clause:  TablePrimary{
				body:        stmt.table_name
				correlation: Correlation{
					name: stmt.correlation_name
				}
			}
			where_clause: stmt.where
		}
	}

	// The function is manualfree, so the table expression has the parts of
	// stmt (they are not copies). Thus, only the table expression is freed, and
	// not its values.
	plan, tables := create_select_plan(select_stmt, params, mut conn, false) or {
		$if autofree {
			unsafe { free(select_stmt.table_expression) }
		}
		return err
	}
	// The plan owns the tables, and not the map.
	$if autofree {
		unsafe { free(select_stmt.table_expression) }
	}
	unsafe { free_map(&tables) }

	return plan
}

// create_query_body_plan is the plan of the body of a query expression, and its
// tables. It is a function, because for an if expression -autofree makes an
// empty map that it frees and replaces. map.free() then makes a new empty map
// that leaks.
@[manualfree]
fn create_query_body_plan(recursive_query &RecursiveQuery, body SimpleTable, params map[string]Value, mut conn Connection, correlation Correlation) !(Plan, map[string]&Table) {
	if recursive_query != unsafe { nil } {
		return create_recursive_union_plan(recursive_query, params, mut conn)!, map[string]&Table{}
	}
	return create_basic_plan(body, params, mut conn, true, correlation)!
}

@[manualfree]
fn create_query_expression_plan(stmt QueryExpression, params map[string]Value, mut conn Connection, correlation Correlation) !Plan {
	// The plan owns the tables that vsql makes for it (see own_table). When
	// vsql cannot make the plan, they are freed here, because not every caller
	// is create_plan (such as CREATE VIEW and a subquery).
	tables_mark := conn.plan_mark()
	mut done := false
	defer {
		if !done {
			conn.free_plan_tables(tables_mark)
		}
	}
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

	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i_element in 0 .. stmt.with_list.len {
		element := unsafe { &stmt.with_list[i_element] }
		element.check(params, mut conn)!
	}

	// Each read of a <query name> shares the result of its query.
	mut with_results := []&WithResult{}
	mut with_keys := []voidptr{}
	mut hidden := map[voidptr]&WithResult{}
	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i_element in 0 .. stmt.with_list.len {
		element := unsafe { &stmt.with_list[i_element] }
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
		// A pointer to each element, because V copies the element of a
		// for-in loop, and does not free the copy in a manualfree function.
		for i_element in 0 .. stmt.with_list.len {
			element := unsafe { &stmt.with_list[i_element] }
			key := element.key()
			if previous := hidden[key] {
				conn.with_results[key] = previous
			} else {
				conn.with_results.delete(key)
			}
		}
		unsafe { free_map(&hidden) }
	}

	// See Connection.keep_join_order.
	keep_join_order := conn.keep_join_order
	conn.keep_join_order = keep_join_order || stmt.order.len > 0 || stmt.fetch != none
		|| stmt.offset != none
	defer {
		conn.keep_join_order = keep_join_order
	}

	recursive_reads := conn.recursive_reads
	mut plan, mut tables := create_query_body_plan(recursive_query, stmt.body, params, mut
		conn, correlation) or {
		free_with_results(mut with_results)
		return err
	}
	// The plan owns the tables (see take_plan_tables), and not the map. If
	// there is an error, the defer frees the tables.
	finish_query_expression_plan(mut plan, mut tables, stmt, params, mut conn, recursive_query,
		recursive_reads) or {
		plan.free()
		unsafe { free_map(&tables) }
		free_with_results(mut with_results)
		return err
	}
	plan.with_results = with_results
	// The plan owns with_keys (see Plan.free). The function is manualfree.
	if with_results.len > 0 {
		plan.with_keys = with_keys
		plan.with_conn = conn
	} else {
		$if autofree {
			unsafe { with_keys.free() }
		}
	}

	conn.take_plan_tables(mut plan, tables_mark)
	unsafe { free_map(&tables) }

	done = true
	return plan
}

// finish_query_expression_plan adds the operations of the query expression
// (such as ORDER BY and FETCH FIRST) to the plan of its body.
@[manualfree]
fn finish_query_expression_plan(mut plan Plan, mut tables map[string]&Table, stmt QueryExpression, params map[string]Value, mut conn Connection, recursive_query &RecursiveQuery, recursive_reads int) ! {
	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.j.ix.3 and
	// 3.j.ix.4
	if stmt.fetch != none && (recursive_query != unsafe { nil }
		|| conn.recursive_reads > recursive_reads) {
		return sqlstate_42601('a query that reads a WITH RECURSIVE query in its own query cannot have FETCH FIRST')
	}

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
		// The plan owns the tables, and not the map.
		unsafe { free_map(&tables) }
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
	// The function is manualfree, and the operation has its own copy.
	defer {
		$if autofree {
			drop_value_expressions(&next_value_exprs)
		}
	}
	if next_value_exprs.len > 0 {
		sequence_columns := plan_columns(plan.operations)
		plan.operations << new_sequence_values_operation(params, next_value_exprs,
			sequence_columns, tables, conn)
		free_columns(&sequence_columns)
	}

	mut sort_key_names := if stmt.order.len > 0 {
		add_order_plan(mut plan, stmt, tables, next_value_exprs, params, mut conn)!
	} else {
		map[string][]ValueExpression{}
	}
	// A defer, because the function is manualfree, and it also frees the
	// names when there is an error.
	defer {
		unsafe { free_sort_keys(mut sort_key_names) }
	}
	if stmt.fetch != none || stmt.offset != none {
		limit_columns := plan.columns()
		mut limit := new_limit_operation(stmt.fetch, stmt.offset, params, mut conn,
			limit_columns)
		limit.set_order(stmt.order, tables, sort_key_names)
		plan.operations << limit
		free_columns(&limit_columns)
	}

	if stmt.body is QuerySpecification {
		push_down_order(mut plan, stmt, stmt.body, params, mut conn)
		mut operation := new_expr_operation(mut conn, params, stmt.body.exprs, tables)!
		if !plan.operations.any(it is GroupOperation) {
			set_result_key(mut operation.columns, stmt.body, tables, mut conn)
		}
		plan.operations << operation
	}

	plan.leave_out_unused_columns()!
	plan.read_only_needed_columns()!
	plan.count_rows_in_scan()!
	use_join_drive(mut plan, mut conn)
}

// plan_operations_cap is the room for the operations of a new plan. A plan
// usually has fewer operations, so the list does not grow. -autofree does not
// free the buffer that a field outgrows.
const plan_operations_cap = 16

// C.vsql__PlanOperation is the C struct of a PlanOperation. free_operation
// uses it to read and set if V made a box for the operation.
struct C.vsql__PlanOperation {
mut:
	_object_is_boxed bool
}

// PlanOperationBox holds an operation, so that free_operation can free it.
struct PlanOperationBox {
	operation PlanOperation
}

// free_table_fields frees the values of a table that has no other owner, but
// not the table itself. A manualfree function uses it for a local table.
@[unsafe]
fn free_table_fields(table &Table) {
	owned := TableBox{unsafe { *table }}
	_ = owned
}

// drop_identifier frees the strings of an identifier, but not the value at i.
// owned is a copy that the function owns, so -autofree frees it at the end.
fn drop_identifier(i &Identifier) {
	owned := unsafe { *i }
	_ = owned
}

// ValueExpressionBox holds an expression, so that drop_value_expression can
// free it.
struct ValueExpressionBox {
	expr ValueExpression
}

// IndexesBox has an array of indexes, so that -autofree frees them (see
// drop_columns).
struct IndexesBox {
	indexes []Index
}

// ValueExpressionsBox holds expressions, so that drop_value_expressions can free
// them.
struct ValueExpressionsBox {
	exprs []ValueExpression
}

// ColumnsBox holds columns, so that drop_columns can free them.
struct ColumnsBox {
	columns []Column
}

// TableBox holds a table, so that free_table can free it.
struct TableBox {
	table Table
}

// CompilerBox holds a compiler, so that free_compiler can free it.
struct CompilerBox {
	c Compiler
}

// free_sort_keys frees the sort keys of a manualfree function (see
// Compiler.result_columns). map.free() would also make a new empty map.
@[unsafe]
fn free_sort_keys(mut keys map[string][]ValueExpression) {
	// With a garbage collector, other maps share the lists (see
	// LimitOperation.result_columns).
	$if autofree {
		for _, mut exprs in keys {
			unsafe { exprs.free() }
		}
		unsafe { free_map(&keys) }
	}
}

// select_list_columns are the columns of the select list (see
// new_expr_operation). It is not manualfree, so that -autofree frees the
// operation.
fn select_list_columns(mut conn Connection, params map[string]Value, select_list SelectList, tables map[string]&Table) !Columns {
	operation := new_expr_operation(mut conn, params, select_list, tables)!
	return operation.columns()
}

// replace_plan frees old (if it is not nil), and returns plan on the heap (see
// heap_plan).
@[manualfree]
fn replace_plan(old &Plan, plan Plan) &Plan {
	free_plan(old)
	return heap_plan(plan)
}

// shallow_operations copies the list of operations, but not the operations.
// The two lists then share the operations, so only one plan can free them.
fn shallow_operations(operations []PlanOperation) []PlanOperation {
	mut copy := []PlanOperation{cap: operations.len}
	unsafe { copy.push_many(operations.data, operations.len) }
	return copy
}

// heap_plan moves plan to the heap. The copy owns what plan owned. Only a
// manualfree function can call it with a local, because -autofree must not
// free the local.
@[manualfree]
fn heap_plan(plan Plan) &Plan {
	return &Plan{
		...plan
	}
}

// table_with_columns is a copy of table on the heap, with other columns. In
// "Table{...table.clone(), columns: ...}", nothing frees the columns of the
// clone. -autofree also does not free the old value of a field that is
// assigned through a reference, so this function frees it.
fn table_with_columns(table Table, columns []Column) &Table {
	mut copy := &Table{
		...table.clone()
	}
	$if autofree {
		unsafe { copy.columns.free() }
	}
	copy.columns = columns
	return copy
}

// limited_next_value_exprs returns the expressions of the select list that have a
// NEXT VALUE FOR, if stmt has an OFFSET or a FETCH.
//
// create_query_expression_plan calls it after it plans the body. It is a
// separate function so that its variables are not on the stack while vsql plans
// the body (see add_order_plan).
@[manualfree]
fn limited_next_value_exprs(stmt QueryExpression, tables map[string]&Table, params map[string]Value, mut conn Connection) ![]ValueExpression {
	mut next_value_exprs := []ValueExpression{}
	if stmt.body is QuerySpecification && (stmt.fetch != none || stmt.offset != none) {
		// The function is manualfree, so it frees the operation and the
		// compilers. It reads the expressions in place, because V copies the
		// element of a for-in loop. The push makes a copy of the expression.
		operation := new_expr_operation(mut conn, params, stmt.body.exprs, tables)!
		for i_expr in 0 .. operation.exprs.len {
			expr := unsafe { &operation.exprs[i_expr] }
			// The function is manualfree, so the compiler gets copies (clone)
			// of the maps, which free_compiler frees.
			mut c := Compiler{
				conn:   conn
				params: params.clone()
				tables: tables.clone()
			}
			c.check(expr.expr)!
			if c.uses_next_value {
				next_value_exprs << expr.expr
			}
			$if autofree {
				unsafe { free_compiler(&c) }
			}
		}
		$if autofree {
			drop_expr_operation(&operation)
		}
	}

	return next_value_exprs
}

// add_order_plan adds the operations for the ORDER BY of stmt to plan. It returns
// the expression for each column name of the result that a sort key can use.
//
// This is a separate function to keep the stack frame of
// create_query_expression_plan small. A build without optimization reserves
// stack for every variable of a function. A thread on macOS has only 512 KB of
// stack, and a query with a join needed almost all of it (#2519).
@[manualfree]
fn add_order_plan(mut plan Plan, stmt QueryExpression, tables map[string]&Table, next_value_exprs []ValueExpression, params map[string]Value, mut conn Connection) !map[string][]ValueExpression {
	// vsql calculates the expressions only when it compares rows. Thus, it
	// compiles them here to find errors (such as an ambiguous column) also
	// when there are no rows.
	// The function is manualfree, so the compiler gets copies (clone) of
	// the maps, which free_compiler frees.
	mut c := Compiler{
		conn:   conn
		params: params.clone()
		tables: tables.clone()
		clause: .order_by
	}
	// The function is manualfree, so the defers free its values, also
	// when there is an error. The operations have their own copies.
	defer {
		$if autofree {
			unsafe { free_compiler(&c) }
		}
	}
	mut result_columns := if stmt.body is QuerySpecification {
		select_list_columns(mut conn, params, stmt.body.exprs, tables)!
	} else {
		plan_columns(plan.operations)
	}
	c.set_grouping_columns(stmt.body)!
	mut order := []SortSpecification{}
	defer {
		$if autofree {
			unsafe {
				result_columns.free()
				order.free()
			}
		}
	}
	c.set_result_columns(stmt.body, result_columns)!
	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i_spec in 0 .. stmt.order.len {
		spec := unsafe { &stmt.order[i_spec] }
		c.set_distinct_columns(stmt.body, spec.expr)!

		// vsql can calculate an aggregate function only for the groups of
		// its query.
		//
		// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
		compiled := spec.expr.compile(mut c)!
		// Locals, because -autofree does not free a call result in an
		// interpolation, or an interpolation that is an argument.
		spec_text := spec.expr.pstr(params)
		operand_context := '${spec_text} in ORDER BY'
		// The function is manualfree, so it frees the locals.
		contains_agg := compiled.contains_agg
		check_ordering_operand(mut conn, compiled.typ, operand_context) or {
			free_order_locals(&compiled, spec_text, operand_context)
			return err
		}
		free_order_locals(&compiled, spec_text, operand_context)
		check_no_aggregate(contains_agg && !(stmt.body is QuerySpecification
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
			operation.set_sort_keys(order, c.result_columns)
		}
	}

	// If next_value_exprs is not empty, vsql got the values of the sort
	// keys above, with the other items of the select list.
	if c.next_value_sort_keys.len > 0 && next_value_exprs.len == 0 {
		sequence_columns := plan.columns()
		plan.operations << new_sequence_values_operation(params, c.next_value_sort_keys,
			sequence_columns, tables, conn)
		free_columns(&sequence_columns)
	}

	// The rows can already be in order, when vsql reads them with a key.
	if c.next_value_sort_keys.len > 0 || stmt.body !is QuerySpecification
		|| !use_key_order(mut plan, order, c.result_columns, params, mut conn) {
		order_columns := plan.columns()
		plan.operations << new_order_operation(order, params, conn, order_columns,
			tables, c.result_columns)
		free_columns(&order_columns)
	} else {
		// A local, because -autofree does not free a call result that is
		// an argument.
		code := key_order_optimization(plan.first_operation())
		plan.add_optimization(0, code)
		// The function is manualfree. The plan has its own copy of the
		// code (see add_optimization).
		$if autofree {
			unsafe { code.free() }
		}
	}

	return sort_key_names
}

// A Plan is the list of operations of a query, DELETE or UPDATE. It has the
// same execute and columns methods as a PlanOperation. An operation can read
// a subplan (see subplans).
struct Plan {
mut:
	// Only execute slices operations, after the planner adds them. So each
	// push can free the buffer that operations outgrows.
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
	// subplans are the plans of the derived tables, views and joined tables,
	// by name. An operation (such as a TableOperation) reads a subplan by its
	// name.
	subplans map[string]&Plan
	// hidden_subplans are plans that the plan also owns, but that EXPLAIN does
	// not show. An operation can read one, after vsql replaced it in subplans
	// (see create_join_plan).
	hidden_subplans []&Plan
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
	// borrowed is true when the plan is a copy of a plan that the plan cache
	// owns (see cached_plan). Then free frees nothing.
	borrowed bool
	// tables are the tables that the plan owns, see take_plan_tables. Its
	// operations borrow them in their maps of tables.
	tables []&Table
	// subquery_boxes are the copies of the plan of a subquery (this plan) that
	// compiled expressions borrow, see box_subquery_plan.
	subquery_boxes []&SubqueryPlan
	// ast_boxes are the nodes of statements that the planner made for the
	// plan (see plan_ref). It is nil if there are none.
	ast_boxes &AstBoxes = unsafe { nil }
	// decorrelated_exists is the hash table of a decorrelated EXISTS that reads
	// this plan, or nil. The plan owns it, and the expression borrows it (see
	// ExistsPredicate.decorrelate).
	decorrelated_exists &DecorrelatedExists = unsafe { nil }
}

// PlanView is the view that a plan is the query of. vsql compiles some
// expressions only when the plan executes (such as a subquery in the select
// list). It then also resolves their names in the schema of the view.
struct PlanView {
	name Identifier
mut:
	conn &Connection
}

// unbox_plan returns the plan at p, and frees p (but not what the plan owns).
@[manualfree; unsafe]
fn unbox_plan(p &Plan) Plan {
	// V cannot copy a Plan, so the bytes are copied over an empty plan. The
	// empty plan has its own maps, which are freed first.
	mut plan := Plan{}
	plan.free_owned()
	vmemcpy(&plan, p, int(sizeof(Plan)))
	$if autofree {
		free(p)
	}
	return plan
}

// forget_plan empties the plan at p without freeing it, after heap_plan moved
// it. -autofree then frees only an empty plan at the end of the scope of the
// local. The argument is a voidptr, because V must not free the local.
@[manualfree; unsafe]
fn forget_plan(p voidptr) {
	mut local := unsafe { &Plan(p) }
	unsafe {
		*local = Plan{}
	}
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
		result.free_rows()
		if result.hash_tables.len > 0 {
			result.hash_tables = map[string]WithHashTable{}
		}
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
	// The result keeps its rows, and the caller gets a copy. -autofree copied
	// a returned field anyway, and the original rows were never freed.
	if o.with_result != unsafe { nil } {
		mut result := o.with_result
		if !result.done {
			result.rows = o.execute_view(rows)!
			result.done = true
		}
		if mut lookup := o.with_lookup {
			return result.lookup(mut lookup)
		}

		return clone_rows(result.rows)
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

// execute_rows is manualfree because an operation can return rows of its input
// without -autofree (for example, WHERE). With -autofree, each operation returns
// new rows, so execute_rows frees the rows that it replaces.
@[manualfree]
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
				// The join borrows the operations after it.
				mut after := unsafe { o.operations[1..end] }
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
					limit_rows := following.max_rows() or {
						drop_error(err)
						max_int
					}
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
		new_rows := o.operations[i].execute(rows) or {
			conn.leave_step(previous)
			o.operations[i].step_stats().add(0, start)
			// The function is manualfree, so it frees the rows of the step
			// before the one that failed.
			$if autofree {
				unsafe { rows.free() }
			}
			return err
		}
		conn.leave_step(previous)
		$if autofree {
			// The free of a typed array also frees each row.
			if new_rows.data != rows.data {
				unsafe { rows.free() }
			}
		}
		rows = unsafe { new_rows }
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
		first := &o.operations[0]
		if first is TableOperation && first.table_is_subplan {
			// A local, because -autofree does not free a call result that is a key.
			subplan_id := first.table_name.id()
			mut subplan := first.subplans[subplan_id] or { return }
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
	first := &o.operations[0]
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
	limit := &o.operations[end]
	if limit is LimitOperation {
		// A deep copy, because -autofree frees fetch, and a plain copy shares the
		// fields of the plan.
		fetch := own_value(limit.fetch or { return false })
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
@[manualfree]
fn (mut o Plan) needed_columns(mut table TableOperation, end int) !([]bool, []bool) {
	// The slices are arguments, because -autofree cannot copy the operations into
	// a local.
	mut used_end := end
	mut needed := used_columns(table.conn, table.table, o.operations[1..used_end])!
	if needed.len == 0 && end < o.operations.len {
		used_end = o.operations.len
		needed = used_columns(table.conn, table.table, o.operations[1..used_end])!
	}

	// The function is manualfree, so it frees needed on an error.
	unloaded := unloaded_columns(table.conn, table.table, o.operations[1..used_end], needed) or {
		$if autofree {
			unsafe { needed.free() }
		}
		return err
	}

	return needed, unloaded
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
	// A push loop, because -autofree does not free a local from map()
	// (https://github.com/vlang/v/issues/34325).
	mut ids := []string{cap: table.columns.len}
	for column in table.columns {
		ids << column.name.id()
	}
	collected, ok := collect_used_columns(connection, ids, operations, [])!
	// -autofree does not free a map of a multi-return.
	defer {
		unsafe { free_map(&collected) }
	}
	if !ok {
		return []
	}

	return ids.map(it in collected)
}

// collect_used_columns are the ids of the columns that operations and the
// conditions of joins use. ids are the columns of the tables that the
// operations read. ok is false if all of the columns can be necessary (see
// used_columns).
fn collect_used_columns(connection &Connection, ids []string, operations []PlanOperation, joins []&JoinOperation) !(map[string]bool, bool) {
	if !operations.any(it is ExprOperation) || operations.any(it !is WhereOperation
		&& it !is ExprOperation && it !is OrderOperation && it !is LimitOperation
		&& it !is GroupOperation) {
		return map[string]bool{}, false
	}

	mut conn := unsafe { connection }
	collect_columns := conn.collect_columns
	collected_columns := conn.collected_columns.clone()
	// The saved maps are locals, which -autofree frees. The defer puts back
	// copies.
	outer_columns := conn.outer_columns.clone()
	subquery_columns := conn.subquery_columns.clone()
	// The expressions of a subquery that runs can be compiled here. That must
	// not change its scope, or the subquery does not keep its results (see
	// run_subquery). So the connection has copies of the scopes until the end.
	// The values that this function puts back on the connection live longer
	// than the statement.
	warnings := conn.save_warnings()
	mut subquery_scopes := conn.take_subquery_scopes()
	for i in 0 .. subquery_scopes.len {
		conn.subquery_scopes << subquery_scopes[i].clone()
	}
	conn.collect_columns = true
	conn.collected_columns.clear()
	conn.outer_columns = map[string]bool{}
	conn.subquery_columns = map[string]bool{}
	defer {
		// -autofree does not free a field that vsql replaces, so vsql frees the
		// map first. A copy of each key of a for loop would leak.
		conn.collect_columns = collect_columns
		$if autofree {
			unsafe { free_map(&conn.collected_columns) }
		}
		// The saved map moves back, and not a clone, because -autofree
		// never frees a local map
		// (https://github.com/vlang/v/issues/33839).
		conn.collected_columns = collected_columns
		conn.outer_columns = outer_columns.clone()
		conn.subquery_columns = subquery_columns.clone()
		conn.put_subquery_scopes(mut subquery_scopes)
		conn.restore_warnings(warnings)
	}

	for operation in operations {
		if operation is WhereOperation {
			mut c := Compiler{
				conn:   conn
				params: operation.params
				tables: operation.tables
			}
			// A local, because -autofree does not free the result of a ! call
			// that is a statement.
			compiled := operation.condition.compile(mut c)!
			_ = compiled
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
				// A local, because -autofree does not free the result of a !
				// call that is a statement.
				compiled := expr.expr.compile(mut c)!
				_ = compiled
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
				// A local, because -autofree does not free the result of a ! call
				// that is a statement.
				compiled := column.compile(mut c)!
				_ = compiled
			}
			for expr in operation.select_exprs {
				// A local, because -autofree does not free the result of a ! call
				// that is a statement.
				compiled := expr.expr.compile(mut c)!
				_ = compiled
			}
			if having := operation.having {
				// A local, because -autofree does not free the result of a ! call
				// that is a statement.
				compiled := having.compile(mut c)!
				_ = compiled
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
		// A local, because -autofree does not free an unused call result.
		compiled := join.specification.compile(mut c)!
		_ = compiled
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
	// A local, because -autofree does not free a call result that is the
	// receiver.
	collected_ids := conn.collected_columns.keys()
	if collected_ids.any(it !in known && it !in conn.outer_columns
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
		// A local, because -autofree does not free the result of a ! call
		// that is a statement.
		compiled := spec.expr.compile(mut c)!
		_ = compiled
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
// It is manualfree because the plans share their operations (see
// shallow_operations).
@[manualfree]
fn (mut o Plan) leave_out_unused_columns() ! {
	if o.operations.len < 2 {
		return
	}
	if o.operations[0] is JoinOperation {
		o.leave_out_unused_join_columns()!
		return
	}
	if _ := o.column_subplan() {
		table := unsafe { &(o.operations[0] as TableOperation) }
		needed := used_columns(table.conn, table.table, o.operations[1..])!
		// The function is manualfree.
		o.leave_out_columns(needed) or {
			$if autofree {
				unsafe { needed.free() }
			}
			return err
		}
		$if autofree {
			unsafe { needed.free() }
		}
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
	// -autofree does not free a map of a multi-return.
	defer {
		unsafe { free_map(&collected) }
	}
	if !ok {
		return
	}

	for join in joins {
		for name in ['\$1', '\$2'] {
			mut side := join.subplans[name] or { continue }
			if _ := side.column_subplan() {
				table := unsafe { &(side.operations[0] as TableOperation) }
				// Locals, because -autofree does not free a call result that
				// is an argument.
				mut needed := []bool{cap: table.table.columns.len}
				for i in 0 .. table.table.columns.len {
					id := table.table.columns[i].name.id()
					needed << id in collected
				}
				side.leave_out_columns(needed)!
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
	if o.operations.len == 0 || o.operations[0] !is TableOperation {
		return none
	}
	table := unsafe { &(o.operations[0] as TableOperation) }
	if !table.table_is_subplan || table.table.columns.any(it.name.custom_id != '')
		|| !table.conn.optimization_enabled(optimization_unused_columns) {
		return none
	}
	table_id := table.table_name.id()
	subplan := o.subplans[table_id] or { return none }
	if subplan.shares_result() || subplan.operations.len == 0
		|| subplan.operations.any(it is DistinctOperation || it is GroupOperation
			|| it is SequenceValuesOperation)
		|| subplan.operations[subplan.operations.len - 1] !is ExprOperation {
		return none
	}

	return subplan
}

// leave_out_columns stops the select list of column_subplan from calculating
// the columns that are not needed. needed is empty if all of the columns can be
// necessary.
//
// It is manualfree because the plans share their operations (see
// shallow_operations).
@[manualfree]
fn (mut o Plan) leave_out_columns(needed []bool) ! {
	mut subplan := o.column_subplan() or { return }
	if needed.len == 0 {
		return
	}

	last := unsafe { &(subplan.operations[subplan.operations.len - 1] as ExprOperation) }
	mut unused := []bool{len: last.exprs.len, init: index >= needed.len || !needed[index]}
	defer {
		$if autofree {
			unsafe { unused.free() }
		}
	}
	if !unused.any(it) {
		return
	}
	// The new operation is a deep copy, and the plan owns it. A struct update
	// of *last would share its fields with last, which is freed below.
	mut operation := own_copy(last)
	unsafe {
		// A copy, because the defer above frees unused.
		operation.unused = unused.clone()
	}

	// The new list shares the other operations. The subplan owns the old list
	// and its last operation (the new operation is a deep copy of it), so
	// they are freed. -autofree does not free the old value of a field that
	// is assigned through a reference.
	mut operations := shallow_operations(subplan.operations)
	operations[operations.len - 1] = operation
	$if autofree {
		free_operation(&subplan.operations[subplan.operations.len - 1])
		unsafe { free_array_buffer(&subplan.operations) }
	}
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
	// A pointer, because -autofree cannot copy an operation.
	group := &o.operations[1]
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
		// A local, because -autofree does not free a call result that is a key.
		subplan_id := first.table_name.id()
		mut subplan := o.subplans[subplan_id] or { return }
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
	// -autofree does not free a map of a multi-return.
	unsafe { free_map(&collected) }
}

// plan_joins are the join at the start of plan, and the joins of its sides.
fn plan_joins(plan &Plan) []&JoinOperation {
	// References, because a copy of a join is a deep copy (with -autofree),
	// and the caller only reads them.
	mut joins := []&JoinOperation{}
	add_plan_joins(plan, mut joins)
	return joins
}

// add_plan_joins adds the joins of plan to joins (see plan_joins). It does not
// return an array, because -autofree does not free an array that is a call
// result and is appended.
fn add_plan_joins(plan &Plan, mut joins []&JoinOperation) {
	if plan.operations.len == 0 || plan.operations[0] !is JoinOperation {
		return
	}
	first := unsafe { &(plan.operations[0] as JoinOperation) }
	joins << first
	if side := first.subplans['\$1'] {
		add_plan_joins(side, mut joins)
	}
	if side := first.subplans['\$2'] {
		add_plan_joins(side, mut joins)
	}
}

// read_only_join_columns sets the needed columns of the inner table of each
// join in the plan (see read_only_needed_join_columns). collected are the used
// columns.
fn (mut o Plan) read_only_join_columns(collected map[string]bool) {
	mut first := &o.operations[0]
	if mut first is JoinOperation {
		// A loop, because -autofree does not free a call result that is an
		// operand of "in".
		mut needed := []bool{cap: first.inner_table.columns.len}
		for i in 0 .. first.inner_table.columns.len {
			column_id := first.inner_table.columns[i].name.id()
			needed << column_id in collected
		}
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
@[manualfree]
fn (mut o Plan) execute_scan(mut table TableOperation, end int, max_rows int) ![]Row {
	// Each step runs one time, but its stats have the rows and time of all of
	// the batches. A step after the table has a loop when it gets its first
	// batch, or at the end if there were no batches. Thus, it has no loop when
	// a step before it failed.
	o.operations[0].step_stats().loops++
	mut batches := 0

	mut start := time.sys_mono_now()
	mut catalog := table.conn.catalog_for(table.table_name)
	// A copy of table.needed, because the defer frees needed. It also frees
	// unloaded.
	mut needed := table.needed.clone()
	mut unloaded := []bool{}
	if needed.len == 0 {
		needed, unloaded = o.needed_columns(mut table, end)!
	}
	mut scanner := catalog.storage.scan_rows(table.table_name, needed, table.reverse) or {
		$if autofree {
			unsafe {
				needed.free()
				unloaded.free()
			}
		}
		return err
	}
	scanner.unloaded = unloaded.clone()
	defer {
		scanner.finish()
		// The function is manualfree, so -autofree does not free the scanner,
		// or needed (the scanner has a copy).
		$if autofree {
			drop_row_scanner(&scanner)
			unsafe {
				needed.free()
				unloaded.free()
			}
		}
	}

	mut rows := []Row{}
	// The function is manualfree, so it frees the rows on an error.
	mut done := false
	defer {
		if !done {
			free_scan_rows(mut rows)
		}
	}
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
			new_batch := o.operations[i].execute(batch) or {
				table.conn.leave_step(previous_step)
				o.operations[i].step_stats().add_batch(0, start)
				free_scan_rows(mut batch)
				return err
			}
			table.conn.leave_step(previous_step)
			$if autofree {
				// Each operation returns new rows (see execute_rows).
				if new_batch.data != batch.data {
					unsafe { batch.free() }
				}
			}
			batch = unsafe { new_batch }
			start = o.operations[i].step_stats().add_batch(batch.len, start)
		}
		rows << batch
		$if autofree {
			// The rows are in rows now.
			unsafe { free_array_buffer(&batch) }
		}
	}
	if batches == 0 {
		for i in 1 .. end {
			o.operations[i].step_stats().loops++
		}
	}

	done = true
	return rows
}

@[manualfree]
fn (p Plan) columns() Columns {
	// The columns of the plan are always the columns that the last operation
	// returns.
	return p.operations[p.operations.len - 1].columns()
}

// plan_columns is Plan.columns for a plan that is a local value. For "x :=
// plan.columns()" with such a plan, -autofree copies the columns, and then does
// not free the columns that the method returned. It does not do this for the
// result of a function. It takes the operations, and not a reference to the
// plan. "&plan" moves a local plan to the heap, and nothing frees it when the
// function returns the plan.
fn plan_columns(operations []PlanOperation) []Column {
	// -autofree treats the result of a method of an element of a parameter as
	// a part of the parameter when a function returns it. Then the caller
	// never frees it. Thus, the result is a copy that a loop makes.
	columns := operations[operations.len - 1].columns()
	mut copied := []Column{cap: columns.len}
	for i in 0 .. columns.len {
		copied << columns[i].clone()
	}
	return copied
}

// explain is the result of the EXPLAIN statement, which is the same as
// "SELECT step, description FROM EXPLAIN('...') ORDER BY step" (see
// ExplainOperation). explain_rows are already in the order of their steps.
fn (p Plan) explain(elapsed_parse time.Duration, weights CostWeights) Result {
	// A loop, because -autofree does not free the result of filter() in a
	// variable (https://github.com/vlang/v/issues/33831).
	mut columns := []Column{cap: 2}
	for i in 0 .. explain_columns.len {
		if explain_columns[i].name.sub_entity_name in ['STEP', 'DESCRIPTION'] {
			columns << explain_columns[i]
		}
	}
	// Locals, because -autofree frees neither a call result that is a loop
	// container nor a map literal that is an argument.
	// A local, because -autofree does not free a struct literal (with the maps
	// of its plan) that is an argument.
	last := LastExplain{
		weights: weights
	}
	explain_rows := p.explain_rows(last)
	mut rows := []Row{cap: explain_rows.len}
	for row in explain_rows {
		data := {
			'STEP':        row.data.value('STEP')
			'DESCRIPTION': row.data.value('DESCRIPTION')
		}
		rows << new_row(data)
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
				add_star_columns(mut columns, table)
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
							add_star_columns(mut columns, table)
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

						// A copy, because -autofree moves the field into the
						// result, but still frees item at the end.
						expr := own_copy(&item.expr)
						// -autofree does not free expr when check returns an
						// error.
						compiled := c.check(expr)!
						col := Identifier{
							sub_entity_name: column_name
						}
						columns << Column{
							// The expression also has the name.
							name:           col.clone()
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
						// -autofree pushes a copy of expr, and does not free
						// expr.
						$if autofree {
							drop_value_expression(&expr)
						}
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
	for i in 0 .. exprs.len {
		name := exprs[i].as_clause.id()
		seen[name]++
		if seen[name] > 1 {
			// Only the key changes, so the name stays where it is. -autofree
			// does not free the old value of an element that gets a new one.
			unsafe {
				exprs[i].as_clause.custom_id = '${name}\x00${seen[name]}'
				columns[i].name.custom_id = '${name}\x00${seen[name]}'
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
@[manualfree]
fn column_not_null(reference Identifier, conn &Connection, tables map[string]&Table) bool {
	// The columns are looked at in place, because -autofree does not free the
	// copy that Table.column returns when this function returns from an if.
	for _, table in tables {
		for i in 0 .. table.columns.len {
			if table.columns[i].name.sub_entity_name == reference.sub_entity_name {
				if reference.is_column_of_table(conn, table) {
					return table.columns[i].not_null
				}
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

	// A local, because -autofree leaks the array when the call fails (vlang/v#34160).
	element := qualified_asterisk_table(e, mut conn, tables)!
	return [element]
}

// qualified_asterisk_table returns the table that "t.*" refers to.
@[manualfree]
fn qualified_asterisk_table(e QualifiedAsteriskExpr, mut conn Connection, tables map[string]&Table) !Table {
	// A derived table, such as "(SELECT ...) AS t", has only its correlation
	// name.
	// The function is manualfree, so each return is a copy (clone) of the table
	// that tables has.
	if e.table_name.schema_name == '' {
		if table := tables[e.table_name.entity_name] {
			return table.clone()
		}
	}

	table_name := qualified_asterisk_name(e, mut conn)!
	// The function is manualfree, so it frees the name.
	defer {
		$if autofree {
			drop_identifier(&table_name)
		}
	}

	// A table that vsql reads from the file does not have the catalog in its
	// name (see new_table_from_bytes).
	for _, table in tables {
		if table.name.schema_name == table_name.schema_name
			&& table.name.entity_name == table_name.entity_name
			&& table.name.catalog_name in ['', table_name.catalog_name] {
			return table.clone()
		}
	}

	return sqlstate_42p01_table(table_name)
}

// qualified_asterisk_name is the name of the view or table of "t.*". It is not
// manualfree, so that -autofree frees the view.
fn qualified_asterisk_name(e QualifiedAsteriskExpr, mut conn Connection) !Identifier {
	if view, catalog_name := conn.find_view(e.table_name) {
		name := view.name.with_catalog_name(catalog_name)
		// -autofree frees the view, but not the second value of the if guard.
		$if autofree {
			unsafe { catalog_name.free() }
		}
		return name
	}

	return conn.resolve_table_identifier(e.table_name, true)!
}

// star_columns are the columns of a table in the result of "*" or "t.*". A
// column of a derived table with a name that is not unique has a key for its
// position (see add_correlation_plan). That key is not the key in the result.
//
// It is an indexed loop, and not a map. -autofree treats the result of a map
// over a field of a parameter as a part of the parameter. The caller then does
// not free it (https://github.com/vlang/v/issues/35808).
@[manualfree]
fn star_columns(table Table) []Column {
	mut out := []Column{cap: table.columns.len}
	for i in 0 .. table.columns.len {
		out << Column{
			...table.columns[i]
			name: Identifier{
				...table.columns[i].name
				custom_id: ''
			}
		}
	}
	return out
}

// add_star_columns adds the star_columns of table to columns. "columns <<
// star_columns(table)" moves the columns, but -autofree does not free the
// array that star_columns returns, so this function frees it.
@[manualfree]
fn add_star_columns(mut columns []Column, table Table) {
	mut star := star_columns(table)
	columns << star
	unsafe { free_array_buffer(&star) }
}

// column_derived_column is the select list item for one column of "t.*". The
// plan that vsql makes now owns its nodes (see plan_ref).
@[manualfree]
fn column_derived_column(mut conn Connection, column Column) DerivedColumn {
	primary := conn.plan_ref(BooleanPrimary(BooleanPredicand(NonparenthesizedValueExpressionPrimary(conn.plan_ref(column.name)))))
	return DerivedColumn{ValueExpression(BooleanValueExpression{
		term: BooleanTerm{
			factor: new_boolean_test(primary, false, none, false)
		}
	}), Identifier{
		// The function is manualfree, so the name is a copy (clone).
		sub_entity_name: column.name.sub_entity_name.clone()
	}}
}

@[manualfree]
fn (o ExprOperation) str() string {
	return 'EXPR (${o.columns()})'
}

fn (o ExprOperation) columns() Columns {
	return o.columns
}

// execute is not manualfree, so that -autofree frees the compiled expressions
// and the other local values.
fn (mut o ExprOperation) execute(rows []Row) ![]Row {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}
	mut new_rows := []Row{cap: rows.len}
	// vsql compiles each expression for the first row, and then keeps it for
	// the rows after it. A kept plan can also keep it for the next time that
	// it runs (see kept). The operation has its own copy, because -autofree
	// frees compiled.
	mut compiled := []BoundExpr{}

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
	shared_keys := row_keys(keys)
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
		if compiled.len == 0 && o.kept.len == 0 {
			warnings := o.conn.warning_count
			compiled = []BoundExpr{cap: used.len}
			for i in used {
				compiled << o.exprs[i].expr.compile(mut c)!
			}
			if c.compiled_can_be_kept(warnings) {
				o.kept = compiled.clone()
			}
		}
		exprs := if compiled.len > 0 { unsafe { &compiled } } else { unsafe { &o.kept } }
		mut values := nulls.clone()
		o.conn.add_evaluations(exprs.len)
		for i, result in *exprs {
			// A local, because -autofree frees the old element only when the
			// new value is a local.
			value := result.eval(mut o.conn, row, o.params)!
			values[slots[used[i]]] = value
		}

		// The new row keeps the id of the row, so that a positioned DELETE or
		// UPDATE can change the current row of a cursor.
		new_rows << Row{row.id, row.tid, RowData{shared_keys, values}}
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
//
// It is manualfree, because its locals (such as spec and where) and its result
// share the nodes of query and body. It frees only what it makes: the copy of
// exprs and the buffers of the lists of factors.
@[manualfree]
fn pushed_down_query(query QueryExpression, subplan Plan, body QuerySpecification, table Table, same_names bool, params map[string]Value, mut conn Connection) ?(QueryExpression, bool, []string) {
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
	defer {
		$if autofree {
			// free() of a typed array also frees each element.
			unsafe { exprs.free() }
		}
	}
	for operation in subplan.operations {
		if operation is GroupOperation || operation is SequenceValuesOperation {
			return none
		}
		if operation is ExprOperation {
			$if autofree {
				unsafe { exprs.free() }
			}
			exprs = operation.exprs.clone()
		}
	}

	// The factors are moved into the new WHERE clause, and all_factors shares
	// the factors of where, so only their buffers are freed.
	mut factors := []BooleanTest{}
	mut texts := []string{}
	all_factors := and_factors(where)
	defer {
		$if autofree {
			unsafe {
				free_array_buffer(&factors)
				free_array_buffer(&all_factors)
			}
		}
	}
	for factor in all_factors {
		if pushed := pushed_down_factor(factor, exprs, table, same_names
			&& query.with_list.len == 0, params, mut conn)
		{
			factors << pushed
			texts << factor.pstr(params)
		}
	}
	if factors.len == 0 {
		$if autofree {
			unsafe { texts.free() }
		}
		return none
	}

	// The new parts are after the parts of the WHERE clause of query. If that
	// WHERE clause has an OR, it is not a list of parts.
	mut term := BooleanTerm{
		factor: factors[0]
	}
	if query_where := spec.table_expression.where_clause {
		if _ := query_where.expr {
			$if autofree {
				// The factors are not moved, so they are freed here.
				// free() also frees each element, and leaves the array
				// empty for the defer.
				unsafe {
					factors.free()
					texts.free()
				}
			}
			return none
		}
		// The plan owns each term (see plan_ref).
		previous := conn.plan_ref(query_where.term)
		term = BooleanTerm{
			term:   previous
			factor: factors[0]
		}
	}
	for factor in factors[1..] {
		previous := conn.plan_ref(term)
		term = BooleanTerm{
			term:   previous
			factor: factor
		}
	}

	// The result is a deep copy, because the struct updates share the fields
	// of query, and the caller frees both.
	table_expression := TableExpression{
		...spec.table_expression
		where_clause: BooleanValueExpression{
			term: term
		}
	}
	pushed := QueryExpression{
		...query
		body: QuerySpecification{
			...spec
			table_expression: conn.plan_ref(table_expression)
		}
	}
	return own_value(pushed), factors.len == all_factors.len, texts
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

	return pushed_down_predicate(factor.expr, exprs, table, subquery, params, mut conn)
}

// pushed_down_predicate is pushed_down_factor for the primary of a factor. It
// is a function, because a parameter is not a copy. The connection has its own
// copy of each new node (see plan_ref), so the node can share the fields of
// primary.
@[manualfree]
fn pushed_down_predicate(primary &BooleanPrimary, exprs []DerivedColumn, table Table, subquery bool, params map[string]Value, mut conn Connection) ?BooleanTest {
	if primary !is Predicate {
		return none
	}
	predicate := unsafe { &(primary as Predicate) }

	match predicate {
		ComparisonPredicate {
			if left := pushed_down_column(predicate.left, exprs, table, params, mut conn) {
				if is_pushed_down_value(predicate.right, params, mut conn) {
					moved := BooleanPrimary(Predicate(ComparisonPredicate{
						...predicate
						left: left
					}))
					return pushed_down_test(moved, mut conn)
				}
			}
			if right := pushed_down_column(predicate.right, exprs, table, params, mut conn) {
				if is_pushed_down_value(predicate.left, params, mut conn) {
					moved := BooleanPrimary(Predicate(ComparisonPredicate{
						...predicate
						right: right
					}))
					return pushed_down_test(moved, mut conn)
				}
			}
		}
		BetweenPredicate {
			if expr := pushed_down_column(predicate.expr, exprs, table, params, mut conn) {
				if is_pushed_down_value(predicate.left, params, mut conn)
					&& is_pushed_down_value(predicate.right, params, mut conn) {
					moved := BooleanPrimary(Predicate(BetweenPredicate{
						...predicate
						expr: expr
					}))
					return pushed_down_test(moved, mut conn)
				}
			}
		}
		CharacterLikePredicate {
			if left := pushed_down_column(predicate.left, exprs, table, params, mut conn) {
				if is_pushed_down_pattern(predicate.right, predicate.escape, params, mut conn) {
					moved := BooleanPrimary(Predicate(CharacterLikePredicate{
						...predicate
						left: left
					}))
					return pushed_down_test(moved, mut conn)
				}
			}
		}
		SimilarPredicate {
			if left := pushed_down_column(predicate.left, exprs, table, params, mut conn) {
				if is_pushed_down_pattern(predicate.right, predicate.escape, params, mut conn) {
					moved := BooleanPrimary(Predicate(SimilarPredicate{
						...predicate
						left: left
					}))
					return pushed_down_test(moved, mut conn)
				}
			}
		}
		RegexLikePredicate {
			if left := pushed_down_column(predicate.left, exprs, table, params, mut conn) {
				if is_pushed_down_pattern(predicate.right, predicate.flag, params, mut conn) {
					moved := BooleanPrimary(Predicate(RegexLikePredicate{
						...predicate
						left: left
					}))
					return pushed_down_test(moved, mut conn)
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
					moved := BooleanPrimary(Predicate(InPredicate{
						...predicate
						expr: expr
					}))
					return pushed_down_test(moved, mut conn)
				}
			}
		}
		NullPredicate {
			if expr := pushed_down_column(predicate.expr, exprs, table, params, mut conn) {
				moved := BooleanPrimary(Predicate(NullPredicate{
					...predicate
					expr: expr
				}))
				return pushed_down_test(moved, mut conn)
			}
		}
		else {}
	}

	return none
}

// pushed_down_test is a factor that has only the predicate in primary. The
// connection owns the node, see plan_ref.
fn pushed_down_test(primary BooleanPrimary, mut conn Connection) BooleanTest {
	return new_boolean_test(conn.plan_ref(primary), false, none, false)
}

// pushed_down_column is the select list item (in exprs) of the column of table
// that side refers to, when that item is a column reference.
fn pushed_down_column(side RowValueConstructorPredicand, exprs []DerivedColumn, table Table, params map[string]Value, mut conn Connection) ?RowValueConstructorPredicand {
	column := new_column_identifier(side.pstr(params)) or { return no_value[RowValueConstructorPredicand](err) }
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
	// A move, because -autofree frees the scopes that an assignment
	// replaces (see take_subquery_scopes).
	mut subquery_scopes := conn.take_subquery_scopes()
	subquery_tables := conn.subquery_tables.clone()
	// save_warnings moves the warnings (see eval_keeping_warnings).
	warnings := conn.save_warnings()
	warning_count := conn.warning_count
	defer {
		conn.put_subquery_scopes(mut subquery_scopes)
		conn.subquery_tables = subquery_tables
		conn.restore_warnings(warnings)
		conn.warning_count = warning_count
	}

	mut c := Compiler{
		conn:   conn
		params: params
		tables: {
			'': no_columns_table
		}
		clause: .where_clause
	}
	value := side.compile(mut c) or { return ignored(err, false) }

	return !value.contains_agg && (value.constant || value.parameter != '')
}

// is_pushed_down_subquery is true when the subquery of an IN has the same rows
// for each row. It also has them in the query of a view or derived table. It
// must have no outer reference (see Subquery.plan), so it compiles without the
// scopes of the queries that contain it. Its names then refer to the same
// columns in the query of the view or derived table. Compiling the subquery
// must not change the connection.
fn is_pushed_down_subquery(subquery Subquery, params map[string]Value, mut conn Connection) bool {
	// A move, because -autofree frees the scopes that an assignment
	// replaces (see take_subquery_scopes).
	mut subquery_scopes := conn.take_subquery_scopes()
	subquery_tables := conn.subquery_tables.clone()
	// save_warnings moves the warnings (see eval_keeping_warnings).
	warnings := conn.save_warnings()
	warning_count := conn.warning_count
	defer {
		conn.put_subquery_scopes(mut subquery_scopes)
		conn.subquery_tables = subquery_tables
		conn.restore_warnings(warnings)
		conn.warning_count = warning_count
	}

	mut c := Compiler{
		conn:   conn
		params: params
		tables: {
			'': no_columns_table
		}
		clause: .where_clause
	}
	plan := subquery.plan_column(mut c) or { return ignored(err, false) }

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
	// A deep copy, because -autofree frees fetch, and a plain copy shares the
	// fields of stmt.
	fetch := own_value(stmt.fetch or { return })
	if fetch.percent || body.distinct || body.offset != none || body.fetch != none {
		return
	}

	mut first := &plan.operations[0]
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
		mut last := unsafe { subplan.operations[subplan.operations.len - 1] }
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

			columns := plan_columns(subplan.operations[..subplan.operations.len - 1])
			mut operations := shallow_operations(subplan.operations[..subplan.operations.len - 1])
			if stmt.order.len > 0 {
				operations << new_order_operation(stmt.order, params, conn, columns,
					last.tables, result_columns)
			}
			mut limit := new_limit_operation(stmt.fetch, stmt.offset, params, mut conn,
				columns)
			limit.set_order(stmt.order, last.tables, result_columns)
			limit.keep_offset = true
			operations << limit
			operations << last
			// The new list shares the operations of the old one, so only the
			// list is freed. -autofree does not free the old value of a field
			// that is assigned through a reference.
			unsafe { free_array_buffer(&subplan.operations) }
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
	// A move, because -autofree frees the scopes that an assignment
	// replaces (see take_subquery_scopes).
	mut subquery_scopes := conn.take_subquery_scopes()
	subquery_tables := conn.subquery_tables.clone()
	// save_warnings moves the warnings (see eval_keeping_warnings).
	warnings := conn.save_warnings()
	warning_count := conn.warning_count
	defer {
		conn.put_subquery_scopes(mut subquery_scopes)
		conn.subquery_tables = subquery_tables
		conn.restore_warnings(warnings)
		conn.warning_count = warning_count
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
		// A local, because -autofree does not free the result of a ! call that is a
		// statement.
		compiled := spec.expr.compile(mut c) or { return ignored(err, false) }
		_ = compiled
	}

	return true
}

// PlanMark is the number of tables and nodes that the planner made, before
// it starts a plan (see take_plan_tables).
struct PlanMark {
	tables int
	boxes  int
}

fn (conn &Connection) plan_mark() PlanMark {
	return PlanMark{conn.plan_tables.len, conn.plan_boxes.len}
}

fn (mut conn Connection) own_table(table &Table) &Table {
	$if autofree {
		conn.plan_tables << table
	}
	return table
}
