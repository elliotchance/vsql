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
			return sqlstate_xx000('cannot create plan for ${stmt}')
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
			mut plan := Plan{}
			plan.operations << operation

			return plan, map[string]&Table{}
		}
		SetOperation {
			// Only a query specification that is the whole query can contain a
			// NEXT VALUE FOR, not one on a side of a UNION, EXCEPT or
			// INTERSECT.
			//
			// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 1
			// A flag, not a copy of the old value, because -autofree does not free the
			// old value of a field that is assigned through a reference.
			set_next_value := conn.next_value_not_allowed == ''
			if set_next_value {
				conn.next_value_not_allowed = body.op
			}
			defer {
				if set_next_value {
					// The function is manualfree, so it frees the copy of the
					// operator.
					$if autofree {
						$if !vsql_arena ? {
							unsafe { conn.next_value_not_allowed.free() }
						}
					}
					conn.next_value_not_allowed = ''
				}
			}

			mut plan := Plan{}
			before_left := conn.recursive_reads
			mut left := create_query_expression_plan(*body.left, params, mut conn, Correlation{}) or {
				plan.free()
				return err
			}
			before_right := conn.recursive_reads
			right := create_query_expression_plan(*body.right, params, mut conn, Correlation{}) or {
				left.free()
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
				return sqlstate_42601('${body.op} ALL cannot read a WITH RECURSIVE query in its own query')
			}

			// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.af and 1.ag
			// The function is manualfree, so it frees its copies of the columns.
			mut left_columns := left_plan.columns()
			mut right_columns := right_plan.columns()
			defer {
				unsafe {
					left_columns.free()
					right_columns.free()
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
					conn.check_deterministic('${body.op} of ${left_column.typ} and ${right_column.typ}') or {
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
	mut plan := &Plan{}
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
				plan.operations << &SingleRowOperation{}
				tables[table.name.id()] = conn.own_table(&Table{
					...table.clone()
				})
			} else {
				table_plan, table := create_select_plan_without_join(body, from_clause,
					params, mut conn, allow_virtual, true)!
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
			join_plan := create_join_plan(body, from_clause, params, mut conn, allow_virtual, mut
				tables, true)!
			// The empty plan has its own maps.
			unsafe { plan.free_owned() }
			plan = join_plan

			// The WHERE clause applies to the joined rows, so vsql applies it
			// after the join. Before the join, vsql uses it only to read fewer
			// rows of the tables that are never NULL-extended (see
			// create_join_plan).
			add_where_plan(mut plan, body, params, conn, tables, [])!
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

	if body.distinct {
		// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.ab
		//
		// A local, because -autofree does not free a call result that is
		// the array of a for-in loop or an argument here.
		distinct_columns := plan.columns()
		// -autofree does not free a local that is an argument, so the
		// function frees it on each path.
		for column in distinct_columns {
			if is_nondeterministic_type(column.typ) {
				conn.check_deterministic('SELECT DISTINCT of ${column.typ}') or {
					free_columns(&distinct_columns)
					return err
				}
			}
		}
		distinct := new_distinct_operation(mut conn, params, body.exprs, tables,
			distinct_columns) or {
			free_columns(&distinct_columns)
			return err
		}
		free_columns(&distinct_columns)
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
	mut plan := &Plan{}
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
		$if !vsql_arena ? {
			unsafe { conn.lateral_hidden.free() }
		}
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
		unsafe { outside_join.free() }
	}

	mut before_left := tables.keys()
	defer {
		unsafe { before_left.free() }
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
		unsafe { before_right.free() }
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
		unsafe { left.free() }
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
		unsafe {
			left_columns.free()
			right_columns.free()
		}
	}

	range_variable := '\$USING${tables.len}'
	defer {
		unsafe { range_variable.free() }
	}
	mut common_columns := []CommonColumn{}
	defer {
		unsafe { common_columns.free() }
	}
	specification := match join.specification {
		BooleanValueExpression {
			join.specification
		}
		NaturalJoin {
			common_columns = new_common_columns(natural_join_columns(left_columns, right_columns),
				join.join_type, left_columns, right_columns, range_variable)!
			join_equalities(mut conn, common_columns)
		}
		[]Identifier {
			common_columns = new_common_columns(join.specification, join.join_type, left_columns,
				right_columns, range_variable)!
			join_equalities(mut conn, common_columns)
		}
	}

	mut join_tables := tables.clone()
	defer {
		unsafe { free_map(&join_tables) }
	}
	// An index, because -autofree leaked the copy of each for-in element here.
	for i in 0 .. outside_join.len {
		join_tables.delete(outside_join[i])
	}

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
	lookup := if join.join_type == .full || lateral {
		none
	} else if join.join_type == .right {
		join_lookup(join.left_table, left_names, right_names, specification, tables,
			params, mut conn, allow_virtual)
	} else {
		join_lookup(join.right_table, right_names, left_names, specification, tables,
			params, mut conn, allow_virtual)
	}
	mut scan_plan := ?&Plan(none)
	if l := lookup {
		// EXPLAIN shows the lookup instead of reading the whole table.
		// The inner plan owns the lookup, and the JoinOperation borrows it.
		mut inner_plan := if join.join_type == .right { left_plan } else { right_plan }
		// Locals, because the function is manualfree.
		table_id := l.table.name.id()
		base_table_id := l.base_table.name.id()
		is_base_table := table_id == base_table_id
		unsafe {
			table_id.free()
			base_table_id.free()
		}
		if is_base_table {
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
			if l.operation.index == none && inner_plan.operations.len == 1
				&& inner_plan.subplans.len == 1 {
				if inner_plan.operations[0] is TableOperation {
					// The scan plan has its own copy of the operation, which
					// borrows the subplan of the table from the inner plan.
					scan_plan = &Plan{
						operations: [
							PlanOperation(copy_table_operation(inner_plan.operations[0] as TableOperation)),
						]
					}
				}
			}
			// The operation of the inner plan still reads the subplan of the
			// table, so the inner plan keeps it (see hidden_subplans).
			// A local, because the function is manualfree. The map has its
			// own copy of the key.
			subplan_id := l.table.name.id()
			if table_plan := inner_plan.subplans[subplan_id] {
				inner_plan.hidden_subplans << table_plan
			}
			inner_plan.subplans[subplan_id] = &Plan{
				operations: [PlanOperation(l.operation)]
			}
			$if autofree {
				$if !vsql_arena ? {
					unsafe { subplan_id.free() }
				}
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
		unsafe { columns.free() }
	}

	mut join_operation := new_join_operation(left_columns, join.join_type, right_columns,
		specification, common_columns, params, conn, left_plan, right_plan, join_tables, lookup,
		lateral)
	// The plan owns the scan plan, and the JoinOperation borrows it.
	if sp := scan_plan {
		plan.hidden_subplans << sp
	}
	join_operation.scan_plan = scan_plan
	plan.operations << join_operation

	if common_columns.len > 0 {
		new_tables := add_common_columns_range_variable(tables, first_table, range_variable,
			common_columns, mut conn)
		// The plan owns the tables, and not the map. -autofree does not free
		// the map that an assignment to a mut parameter replaces. A copy of
		// the bytes, because V copies a map only with clone or move, and
		// move makes a new map that the function (manualfree) does not free.
		unsafe {
			free_map(&tables)
			C.memcpy(&tables, &new_tables, sizeof(map[string]&Table))
		}
	}

	// The function is manualfree, so it frees its own values. The operation
	// has its own copies of them.
	// The lookup has its own base table, but it shares table with tables.
	if l := lookup {
		unsafe { free_table_fields(&l.base_table) }
	}
	unsafe {
		left_names.free()
		right_names.free()
		null_extended.free()
	}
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
		conn:                   conn
		params:                 params
		tables:                 tables
		next_value_not_allowed: 'a join condition'
	}
	checked := c.check_boolean(specification)!
	if checked.contains_agg {
		return sqlstate_42601('an aggregate function cannot be used in a join condition')
	}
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
	inner_name := conn.resolve_table_identifier(inner.body as Identifier, allow_virtual) or {
		unsafe { free_error(err) }
		return none
	}
	table_name_id := inner_name.storage_id()
	// The function is manualfree, so it frees the name and the id.
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { table_name_id.free() }
				drop_identifier(&inner_name)
			}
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
			$if !vsql_arena ? {
				unsafe { table_name.free() }
			}
		}
	}
	// The function is manualfree, so it frees the map (but not the tables,
	// which it borrows).
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { free_map(&value_tables) }
			}
		}
	}
	table := tables[inner_names[0]] or { return none }
	base_table := catalog.storage.table(table_name_id)
	// The function is manualfree, so it frees its table. The lookup has its
	// own copy of it (see create_join_plan).
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { free_table_fields(&base_table) }
			}
		}
	}
	// A local, because -autofree does not free a call result that is an
	// argument.
	factors := and_factors(specification)
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { factors.free() }
			}
		}
	}
	operation := best_key_operation(factors, base_table, table, value_tables, none, params, mut
		conn) or { return none }

	// The function is manualfree, so the lookup gets copies (clone) of the
	// tables: the defer frees base_table, and tables has table.
	return JoinLookup{base_table.clone(), table.clone(), operation}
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
		unsafe {
			left_id.free()
			right_id.free()
		}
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
		mut columns := []Column{cap: table.columns.len}
		for j in 0 .. table.columns.len {
			column_id := table.columns[j].name.id()
			if column_id !in hidden {
				columns << table.columns[j]
			}
			unsafe { column_id.free() }
		}
		new_tables[name] = conn.own_table(table_with_columns(table, columns))
		// table_with_columns makes its own copy of the columns.
		unsafe { free_columns(&columns) }
		// The loop has a copy of each key, and the map has its own copy.
		$if autofree {
			$if !vsql_arena ? {
				unsafe { name.free() }
			}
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
// operation of the plan, and -autofree would free the data that they share
// (such as the subplans).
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

// reads_stored_table is true when op reads the rows of a table (not a view,
// which vsql reads from a subplan). It is a function, and not a local copy of
// the operation. The reason is that -autofree frees a local copy of an array
// element that is an interface, but the plan still has that element (there is
// no small repro yet).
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
				for name in conn.lateral_hidden {
					conn.lateral_tables.delete(name)
				}
			}
			mut plan, table := create_select_plan_without_join(body, table_reference,
				params, mut conn, allow_virtual, false)!

			// vsql applies the WHERE clause after the join. But when the rows
			// of the table cannot be NULL-extended (see create_join_plan), vsql
			// can use a key. It then reads only the rows that the WHERE clause
			// can be true for. vsql reads a view from a subplan, so a view has
			// no key.
			if preserved && plan.operations.len == 1 {
				// vsql reads the operation in place (see reads_stored_table).
				if reads_stored_table(plan.operations[0])
					&& table_reference.correlation.name.sub_entity_name == '' {
					if key := key_operation(body, table, table, params, mut conn) {
						plan.free_operations()
						plan.operations << key
					}
				} else if base_table := correlated_stored_table(table_reference, plan, table, mut
					conn)
				{
					// A table with a correlation name, such as "t AS x", reads
					// the table in a subplan, so that its rows use the new
					// names (see create_select_plan_without_join).
					if key := key_operation(body, base_table, table, params, mut conn) {
						plan.free()
						plan = Plan{}
						key_table := add_correlation_plan(mut plan, table_reference.correlation.name,
							&Plan{
								operations: [PlanOperation(key)]
							}, table_reference.correlation, params, mut conn) or {
							unsafe {
								free_table_fields(&base_table)
								free_table_fields(&table)
							}
							plan.free()
							return err
						}
						// The function is manualfree, and the table is the
						// same as table.
						unsafe { free_table_fields(&key_table) }
					}
					unsafe { free_table_fields(&base_table) }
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
			unsafe { result_columns.free() }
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
//   (see Compiler.restricted). Thus, the factor has the same value for a row
//   before and after the join.
// - That uses no column. It has the same value for each row.
// - That a key of the table covers.
fn add_table_where_plan(mut plan Plan, body QuerySpecification, params map[string]Value, mut conn Connection, table &Table) {
	where := body.table_expression.where_clause or { return }
	tables := {
		table.name.id(): table
	}

	// Compiling a factor must not change the connection. A warning comes again
	// when vsql compiles the whole WHERE clause.
	// Without the arena, the warnings own their conditions, so vsql moves
	// them out and back (see save_warnings). A clone that replaces the
	// warnings would leak the conditions that vsql adds here.
	mut saved := SavedWarnings{}
	mut warnings := []IError{}
	$if autofree {
		$if !vsql_arena ? {
			saved = conn.save_warnings()
		} $else {
			warnings = conn.warnings.clone()
		}
	} $else {
		warnings = conn.warnings.clone()
	}
	mut scopes := conn.take_subquery_scopes()
	defer {
		$if autofree {
			$if !vsql_arena ? {
				conn.restore_warnings(saved)
			} $else {
				conn.warnings = warnings
			}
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
	// A local, because -autofree does not free the call result of a for-in
	// loop.
	factors := and_factors(where)
	for i, factor in factors {
		if i < covered.len && covered[i] {
			continue
		}

		mut c := Compiler{
			conn:                   conn
			params:                 params
			tables:                 tables
			restricted:             'a filter of a joined table'
			next_value_not_allowed: 'WHERE'
		}
		condition := BooleanValueExpression{
			term: BooleanTerm{
				factor: factor
			}
		}
		mut compiled := condition.compile(mut c) or { continue }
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
	last_columns := plan.operations[plan.operations.len - 1].columns()
	plan.operations << new_where_operation(condition, params, conn, last_columns, tables,
		[compiled])
	// The operation has its own copy, and -autofree does not free a local that
	// is an argument.
	free_columns(&last_columns)
}

// create_select_plan_without_join reads the rows of one table. When filter is
// true (the table is the whole FROM clause), it also applies the WHERE clause,
// and uses it to choose a primary key lookup.
//
// The plan is on the heap while vsql makes it (like create_select_plan), so
// that vsql can free it when there is an error.
fn create_select_plan_without_join(body QuerySpecification, from_clause TablePrimary, params map[string]Value, mut conn Connection, allow_virtual bool, filter bool) !(Plan, Table) {
	mut plan := &Plan{}
	table := fill_select_plan_without_join(mut plan, body, from_clause, params, mut
		conn, allow_virtual, filter) or {
		free_plan(plan)
		return err
	}
	return unsafe { unbox_plan(plan) }, table
}

// fill_select_plan_without_join is create_select_plan_without_join for an
// empty plan.
fn fill_select_plan_without_join(mut plan Plan, body QuerySpecification, from_clause TablePrimary, params map[string]Value, mut conn Connection, allow_virtual bool, filter bool) !Table {
	mut table := Table{}

	match from_clause.body {
		Identifier {
			if view, catalog_name := conn.find_view(from_clause.body) {
				if !isnil(conn.view_usage) {
					conn.view_usage.add_table(view.name)
				}
				view_plan, view_table := create_view_plan(body, from_clause, view, params, mut
					conn, catalog_name, filter) or {
					unsafe { catalog_name.free() }
					return err
				}
				// The function is manualfree, so it frees the name.
				unsafe { catalog_name.free() }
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
					params, mut conn, allow_virtual, false)!
				owned_subplan := heap_plan(subplan)
				unsafe { forget_plan(&subplan) }
				table = add_correlation_plan(mut plan, from_clause.correlation.name,
					owned_subplan, from_clause.correlation, params, mut conn)!
				if !isnil(conn.view_usage) {
					conn.view_usage.add_correlation(table, base_table.name, base_table.column_names())
				}

				// vsql can find the primary key only after the columns have
				// their new names. It then reads the table again with the
				// lookup.
				if filter {
					mut covered := []bool{}
					if operation := key_operation(body, base_table, table, params, mut conn) {
						// The key replaces the plan that read the whole table.
						unsafe { plan.free_owned() }
						plan = Plan{}
						table = add_correlation_plan(mut plan, from_clause.correlation.name,
							&Plan{
								operations: [operation]
							}, from_clause.correlation, params, mut conn)!
						covered = operation.covered.clone()
					}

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
				// A local PlanOperation made from it, and freed when the key
				// replaces it, was freed again by -autofree.
				mut covered := []bool{}
				mut key := ?&KeyOperation(none)
				if filter {
					key = key_operation(body, table, table, params, mut conn)
				}
				if k := key {
					covered = k.covered.clone()
					plan.operations << PlanOperation(k)
				} else {
					plan.operations << new_table_operation(table_name, table, params, conn,
						unsafe { nil })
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
			table = derived_table_plan(mut plan, from_clause, from_clause.body, params, mut
				conn)!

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
fn derived_table_plan(mut plan Plan, from_clause TablePrimary, query QueryExpression, params map[string]Value, mut conn Connection) !Table {
	mut table_name := Identifier{
		custom_id: '\$1'
	}

	if from_clause.correlation.name.sub_entity_name != '' {
		table_name = from_clause.correlation.name
	}

	// A derived table also cannot contain a NEXT VALUE FOR.
	//
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 1
	// A flag, not a copy of the old value, because -autofree does not free the
	// old value of a field that is assigned through a reference.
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
	subplan.with_result = conn.with_results[from_clause.with_query] or { unsafe { nil } }
	owned_subplan := heap_plan(subplan)
	unsafe { forget_plan(&subplan) }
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
	correlation := Correlation{
		name:    from_clause.correlation.name.clone()
		// The clone of an array does not copy the strings of each
		// identifier, so each identifier is cloned.
		columns: if from_clause.correlation.columns.len == 0 {
			reference.query.columns.map(it.clone())
		} else {
			from_clause.correlation.columns.map(it.clone())
		}
		degree:  from_clause.correlation.degree
	}
	mut subplan := if working {
		working_table_plan(reference.query, mut conn)!
	} else {
		// A flag, not a copy of the old value, because -autofree does not free the
		// old value of a field that is assigned through a reference.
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
		$if !vsql_arena ? {
			unsafe {
				a_name.free()
				b_name.free()
			}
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

// add_correlation_plan reads the rows of subplan as the table table_name. A
// derived column list in the correlation renames the columns.
@[manualfree]
fn add_correlation_plan(mut plan Plan, table_name Identifier, subplan &Plan, correlation Correlation, params map[string]Value, mut conn Connection) !Table {
	// The plan owns the subplan, and the TableOperation borrows it.
	owned_subplan := unsafe { subplan }
	plan.subplans[table_name.id()] = owned_subplan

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
			$if !vsql_arena ? {
				drop_columns(&all_subplan_columns)
			}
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
					'${table_name.id()}.${*name}\x00${i + 1}'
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
			// The map lives longer than the statement (see arena_pause). vsql
			// makes the key in the arena of the statement, and the map keeps a
			// copy.
			key := columns[i].name.id()
			source := col.name.id()
			ch := arena_pause()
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
			arena_resume(ch)
			unsafe {
				key.free()
				source.free()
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

	plan.operations << new_table_operation(table_name, table, params, conn, owned_subplan)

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
			$if !vsql_arena ? {
				unsafe { free_map(&where_tables) }
			}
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
			unsafe { last_columns.free() }
		}
		operation := unsafe {
			new_where_plan_operation(where, params, conn, last_columns, tables, covered)!
		}
		if !isnil(operation) {
			plan.operations << operation
		}
	}
}

// new_where_plan_operation is the filter of add_where_plan, or nil when the
// key covers all of the parts of where. It is not manualfree, so that
// -autofree frees the condition that it compiles. It is @[unsafe], because it can return nil.
@[unsafe]
fn new_where_plan_operation(where BooleanValueExpression, params map[string]Value, conn &Connection, columns Columns, tables map[string]&Table, covered []bool) !&WhereOperation {
	mut c := Compiler{
		conn:                   conn
		params:                 params
		tables:                 tables
		next_value_not_allowed: 'WHERE'
	}

	// An aggregate function of an outer query (which is a value here) is
	// permitted.
	//
	// ISO/IEC 9075-2:2023, 7.12, <where clause>, Syntax Rules, 1
	// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
	mut compiled := where.compile(mut c)!
	c.set_boolean_type(mut compiled)
	if compiled.contains_agg {
		return sqlstate_42601('an aggregate function cannot be used in WHERE')
	}

	// The filter uses the condition that vsql compiled above, and does not
	// compile it again, unless parts of it are covered.
	// The operation is made here, and not with new_where_operation, because
	// -autofree does not free an array literal that is an argument of a
	// function that copies it into a struct.
	if !covered.any(it) {
		return &WhereOperation{where, params, columns, tables, conn, [compiled], StepStats{}}
	}
	condition := uncovered_condition(mut c.conn, where, covered) or { return unsafe { nil } }
	recompiled := condition.compile(mut c)!
	return &WhereOperation{condition, params, columns, tables, conn, [recompiled], StepStats{}}
}

// uncovered_condition is the AND of the parts of where that are not covered,
// or none when all of them are covered (see add_where_plan).
fn uncovered_condition(mut conn Connection, where BooleanValueExpression, covered []bool) ?BooleanValueExpression {
	factors := and_factors(where)
	// -autofree does not free the buffer of factors, because each term has a
	// copy of a factor. The elements are shared with the terms.
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { free_array_buffer(&factors) }
			}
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
		c.next_value_not_allowed = 'HAVING'
		compiled_having := c.check_boolean(having)!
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
		order_operation := new_order_operation(order, params, conn, group_columns,
			tables, {})
		// The operation has its own copy, and -autofree does not free a local
		// that is an argument.
		free_columns(&group_columns)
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
		// A local, because -autofree does not free a call result that is
		// an argument here.
		having_columns := plan.columns()
		plan.operations << new_where_operation(having, params, conn, having_columns,
			tables, [])
		// The operation has its own copy, and -autofree does not free a local
		// that is an argument.
		free_columns(&having_columns)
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
		unsafe { free(select_stmt.table_expression) }
		return err
	}
	// The plan owns the tables, and not the map.
	unsafe { free(select_stmt.table_expression) }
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
		unsafe { free(select_stmt.table_expression) }
		return err
	}
	// The plan owns the tables, and not the map.
	unsafe { free(select_stmt.table_expression) }
	unsafe { free_map(&tables) }

	return plan
}

// create_query_body_plan is the plan of the body of a query expression, and
// its tables. It is a function, because for an if expression -autofree makes an
// empty map that it frees and replaces, and map.free() makes a new empty map
// that then leaks.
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

	// Each read of a <query name> shares the result of its query. The map
	// stays after the statement ends (see arena_pause), but the results are in
	// the arena of the statement. vsql removes them before the statement ends.
	mut with_results := []&WithResult{}
	mut hidden := map[voidptr]&WithResult{}
	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i_element in 0 .. stmt.with_list.len {
		element := unsafe { &stmt.with_list[i_element] }
		key := element.key()
		if previous := conn.with_results[key] {
			hidden[key] = previous
		}
		result := &WithResult{}
		h := arena_pause()
		conn.with_results[key] = result
		arena_resume(h)
		with_results << result
	}
	defer {
		// A pointer to each element, because V copies the element of a
		// for-in loop, and does not free the copy in a manualfree function.
		for i_element in 0 .. stmt.with_list.len {
			element := unsafe { &stmt.with_list[i_element] }
			key := element.key()
			if previous := hidden[key] {
				h := arena_pause()
				conn.with_results[key] = previous
				arena_resume(h)
			} else {
				conn.with_results.delete(key)
			}
		}
		unsafe { free_map(&hidden) }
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

	conn.take_plan_tables(mut plan, tables_mark)
	unsafe { free_map(&tables) }

	done = true
	return plan
}

// free_with_results frees the WithResults of a plan that vsql could not make
// (see Plan.with_results).
@[manualfree]
fn free_with_results(mut results []&WithResult) {
	$if autofree {
		$if !vsql_arena ? {
			for result in results {
				unsafe { free(result) }
			}
			unsafe { free_array_buffer(&results) }
		}
	}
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
				$if !vsql_arena ? {
					unsafe { free_compiler(&c) }
				}
			}
		}
		$if autofree {
			$if !vsql_arena ? {
				drop_expr_operation(&operation)
			}
		}
	}
	if next_value_exprs.len > 0 {
		sequence_columns := plan_columns(plan.operations)
		plan.operations << new_sequence_values_operation(params, next_value_exprs,
			sequence_columns, tables, conn)
		free_columns(&sequence_columns)
	}

	mut sort_key_names := map[string][]ValueExpression{}
	// A defer, because the function is manualfree, and it also frees the
	// names when there is an error.
	defer {
		unsafe { free_sort_keys(mut sort_key_names) }
	}
	if stmt.order.len > 0 {
		// vsql calculates the expressions only when it compares rows. Thus, it
		// compiles them here to find errors (such as an ambiguous column) also
		// when there are no rows.
		// The function is manualfree, so the compiler gets copies (clone) of
		// the maps, which free_compiler frees.
		mut c := Compiler{
			conn:                   conn
			params:                 params.clone()
			tables:                 tables.clone()
			next_value_not_allowed: 'ORDER BY'
			in_sort_key:            true
		}
		// The function is manualfree, so the defers free its values, also
		// when there is an error. The operations have their own copies.
		defer {
			$if autofree {
				$if !vsql_arena ? {
					unsafe { free_compiler(&c) }
				}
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
				$if !vsql_arena ? {
					unsafe {
						result_columns.free()
						order.free()
					}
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
			compiled := c.check(spec.expr)!
			// Locals, because -autofree does not free a call result in an
			// interpolation that is an argument.
			expr_text := spec.expr.pstr(params)
			operand := '${expr_text} in ORDER BY'
			check_ordering_operand(mut conn, compiled.typ, operand)!
			// The function is manualfree, so it frees them.
			$if autofree {
				$if !vsql_arena ? {
					unsafe {
						expr_text.free()
						operand.free()
					}
				}
			}
			if compiled.contains_agg
				&& !(stmt.body is QuerySpecification && plan.operations.any(it is GroupOperation)) {
				return sqlstate_42601('an aggregate function cannot be used in ORDER BY unless the query is grouped')
			}

			order << SortSpecification{
				expr:        spec.expr
				is_asc:      spec.is_asc
				nulls_first: spec.nulls_first
			}
		}

		unsafe { free_map(&sort_key_names) }
		sort_key_names = c.result_columns.clone()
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
		}
	}

	if stmt.fetch != none || stmt.offset != none {
		limit_columns := plan.columns()
		plan.operations << new_limit_operation(stmt.fetch, stmt.offset, params, mut conn,
			limit_columns, stmt.order, tables, sort_key_names)
		free_columns(&limit_columns)
	}

	if stmt.body is QuerySpecification {
		mut operation := new_expr_operation(mut conn, params, stmt.body.exprs, tables)!
		if !plan.operations.any(it is GroupOperation) {
			set_result_key(mut operation.columns, stmt.body, tables, mut conn)
		}
		plan.operations << operation
	}

	plan.leave_out_unused_columns()!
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
	with_result  &WithResult = unsafe { nil }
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

// PlanMark is the number of tables and nodes that the planner made, before
// it starts a plan (see take_plan_tables).
struct PlanMark {
	tables int
	boxes  int
}

fn (conn &Connection) plan_mark() PlanMark {
	return PlanMark{conn.plan_tables.len, conn.plan_boxes.len}
}

// own_table adds table to the tables of the plan that vsql makes now (see
// take_plan_tables), and returns it.
@[manualfree]
fn (mut conn Connection) own_table(table &Table) &Table {
	$if autofree {
		$if !vsql_arena ? {
			conn.plan_tables << table
		}
	}
	return table
}

// take_plan_tables gives plan the tables and nodes that vsql made after mark
// (see own_table and plan_ref). Thus, the plan frees them. A table is in the
// maps of tables of the operations, and a plan can replace a table in a map,
// so the tables are in this list.
@[manualfree]
fn (mut conn Connection) take_plan_tables(mut plan Plan, mark PlanMark) {
	$if autofree {
		$if !vsql_arena ? {
			for i in mark.tables .. conn.plan_tables.len {
				plan.tables << conn.plan_tables[i]
			}
			conn.plan_tables.trim(mark.tables)
			if conn.plan_boxes.len > mark.boxes {
				if isnil(plan.ast_boxes) {
					plan.ast_boxes = unsafe { new_ast_boxes() }
				}
				conn.move_plan_boxes(mut plan.ast_boxes, mark.boxes)
			}
		}
	}
}

// move_plan_boxes moves the nodes after mark from plan_boxes to boxes. It
// copies the bytes, because V cannot copy an AstBox, and only boxes owns the
// nodes after this.
@[manualfree]
fn (mut conn Connection) move_plan_boxes(mut boxes AstBoxes, mark int) {
	n := conn.plan_boxes.len - mark
	if n <= 0 {
		return
	}
	// trim frees the boxes that it removes, so they are zeroed first.
	unsafe {
		boxes.boxes.push_many(&conn.plan_boxes[mark], n)
		vmemset(&conn.plan_boxes[mark], 0, n * int(sizeof(AstBox)))
	}
	conn.plan_boxes.trim(mark)
}

// free_plan_tables frees the tables that vsql made after it had mark tables
// (see own_table), when no plan owns them.
// free_plan_boxes frees the nodes that vsql made after mark (see plan_ref),
// when no plan owns them.
@[manualfree]
fn (mut conn Connection) free_plan_boxes(mark int) {
	$if autofree {
		$if !vsql_arena ? {
			if conn.plan_boxes.len > mark {
				mut boxes := unsafe { new_ast_boxes() }
				conn.move_plan_boxes(mut boxes, mark)
				free_ast_boxes(boxes)
			}
		}
	}
}

@[manualfree]
fn (mut conn Connection) free_plan_tables(mark PlanMark) {
	$if autofree {
		$if !vsql_arena ? {
			for i in mark.tables .. conn.plan_tables.len {
				free_table(conn.plan_tables[i])
			}
			conn.plan_tables.trim(mark.tables)
			conn.free_plan_boxes(mark.boxes)
		}
	}
}

// PlanView is the view that a plan is the query of. vsql compiles some
// expressions only when the plan executes (such as a subquery in the select
// list). It then also resolves their names in the schema of the view.
struct PlanView {
	name Identifier
mut:
	conn &Connection
}

// free frees what the plan owns: its operations, its subplans and its
// WithResults. A plan has one owner, and the other places that use it borrow a
// &Plan (see TableOperation, JoinOperation, SetOperationOperation,
// RecursiveUnionOperation and SubqueryPlan). Each operation owns its fields
// (see free_operation).
fn (mut p Plan) free() {
	$if autofree {
		$if !vsql_arena ? {
			unsafe { p.free_owned() }
		}
	}
}

@[manualfree; unsafe]
fn (mut p Plan) free_owned() {
	p.free_operations()
	for _, subplan in p.subplans {
		free_plan(subplan)
	}
	for subplan in p.hidden_subplans {
		free_plan(subplan)
	}
	for table in p.tables {
		free_table(table)
	}
	for box in p.subquery_boxes {
		free_subquery_box(box)
	}
	unsafe {
		free_array_buffer(&p.tables)
		free_array_buffer(&p.subquery_boxes)
		free_array_buffer(&p.hidden_subplans)
		free_map(&p.subplans)
	}
	// A plan can be freed twice (see DeclareCursor.execute), so the pointer is
	// cleared, like the arrays above.
	free_ast_boxes(p.ast_boxes)
	p.ast_boxes = unsafe { nil }
	if !isnil(p.decorrelated_exists) {
		free_decorrelated_exists(p.decorrelated_exists)
		p.decorrelated_exists = unsafe { nil }
	}
	// The view of the plan has the only copy of its name (see
	// view_query_plan).
	if view := p.view {
		drop_identifier(&view.name)
		p.view = none
	}
	// Each WithResult owns its rows (see Plan.execute).
	for result in p.with_results {
		mut owned := unsafe { result }
		owned.free_rows()
		unsafe { free(result) }
	}
	unsafe { free_array_buffer(&p.with_results) }
}

// free_array_buffer frees the memory of an array, but not its elements. Under
// -autofree, the free() of a typed array also frees each element, but an
// operation shares its fields (see Plan.free). The array is then empty.
@[unsafe]
fn free_array_buffer(a voidptr) {
	unsafe { (&array(a)).free() }
}

// free_operations frees each operation (see Plan.free). The array is then
// empty, so the caller can put other operations in it.
@[manualfree]
fn (mut p Plan) free_operations() {
	$if autofree {
		$if !vsql_arena ? {
			for i in 0 .. p.operations.len {
				free_operation(&p.operations[i])
			}
			unsafe { free_array_buffer(&p.operations) }
		}
	}
}

// free_operation frees an operation that vsql replaced or that its plan frees
// (see Plan.free). The plan is the only owner of the operation. An operation
// owns its fields, except the plans and the operations that it borrows. These
// operations have their own free method, see for example JoinOperation.free.
//
// The argument is a pointer, because the address of an interface argument
// makes V copy the argument to the heap.
fn free_operation(operation &PlanOperation) {
	$if autofree {
		$if !vsql_arena ? {
			// V frees the operation of an interface only when it made a box
			// for it. An interface that V made from a pointer (such as
			// "PlanOperation(&WhereOperation{...})") has no box. The plan
			// owns each operation, so it marks it as a box.
			mut raw := unsafe { &C.vsql__PlanOperation(operation) }
			raw._object_is_boxed = true
			// -autofree frees the struct at the end, and with it the
			// operation and its box. V does not free a local copy of an
			// interface, so the copy is in a struct.
			owned := PlanOperationBox{unsafe { *operation }}
			_ = owned
		}
	}
}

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

// free_table frees a table on the heap that has no other owner (see
// Plan.tables).
fn free_table(table &Table) {
	owned := TableBox{unsafe { *table }}
	_ = owned
	unsafe { free(table) }
}

// free_table_fields frees the values of a table that has no other owner, but
// not the table itself. A manualfree function uses it for a local table.
@[unsafe]
fn free_table_fields(table &Table) {
	owned := TableBox{unsafe { *table }}
	_ = owned
}

// free_compiler_table frees a copy of a table that only a compiler borrowed
// (see CheckConstraintDefinition.compile).
fn free_compiler_table(table &Table) {
	$if autofree {
		$if !vsql_arena ? {
			free_table(table)
		}
	}
}

// drop_identifier frees the strings of an identifier, but not the value at i.
// owned is a copy that the function owns, so -autofree frees it at the end.
fn drop_identifier(i &Identifier) {
	owned := unsafe { *i }
	_ = owned
}

// drop_query_expression frees the values of a query, but not the value at q
// or the nodes in its AstBoxes. owned is a copy that the function owns, so
// -autofree frees it at the end.
fn drop_query_expression(q &QueryExpression) {
	owned := unsafe { *q }
	_ = owned
}

// drop_value_expression frees the expression at e, but not e. owned is a copy
// that the function owns, so -autofree frees it at the end.
fn drop_value_expression(e &ValueExpression) {
	owned := ValueExpressionBox{unsafe { *e }}
	_ = owned
}

// ValueExpressionBox holds an expression, so that drop_value_expression can
// free it.
struct ValueExpressionBox {
	expr ValueExpression
}

// drop_columns frees the columns and the array, but not the value at c. owned
// is a copy that the function owns, so -autofree frees it at the end. The copy
// is in a struct, because -autofree does not free a copy of an array.
fn drop_columns(c &[]Column) {
	owned := ColumnsBox{unsafe { *c }}
	_ = owned
}

// free_columns frees the result of a columns() method in a manualfree
// function. Each columns() returns a new copy, and an operation that gets the
// columns as an argument makes its own copy.
fn free_columns(c &[]Column) {
	$if autofree {
		$if !vsql_arena ? {
			drop_columns(c)
		}
	}
}

// drop_column frees the values of a column, but not the value at c. owned is
// a copy that the function owns, so -autofree frees it at the end.
fn drop_column(c &Column) {
	owned := unsafe { *c }
	_ = owned
}

// drop_unique_constraint frees the values of a constraint, but not the value
// at c. owned is a copy that the function owns, so -autofree frees it at the
// end.
fn drop_unique_constraint(c &UniqueConstraint) {
	owned := unsafe { *c }
	_ = owned
}

// drop_check_constraint_definition frees the values of a CHECK constraint, but
// not the value at c (and not the nodes of its search condition, which the
// statement owns). owned is a copy that the function owns, so -autofree frees
// it at the end.
fn drop_check_constraint_definition(c &CheckConstraintDefinition) {
	owned := unsafe { *c }
	_ = owned
}

// drop_foreign_key frees the values of a key, but not the value at k. owned is
// a copy that the function owns, so -autofree frees it at the end.
fn drop_foreign_key(k &ForeignKey) {
	owned := unsafe { *k }
	_ = owned
}

// drop_expr_operation frees the values of an operation that no plan owns, but
// not the value at o. owned is a copy that the function owns, so -autofree
// frees it at the end.
fn drop_expr_operation(o &ExprOperation) {
	owned := unsafe { *o }
	_ = owned
}

// ColumnsBox holds columns, so that drop_columns can free them.
struct ColumnsBox {
	columns []Column
}

// TableBox holds a table, so that free_table can free it.
struct TableBox {
	table Table
}

// free_compiler frees the values of a compiler that a manualfree function
// made. It does not free the connection.
@[unsafe]
fn free_compiler(c &Compiler) {
	owned := CompilerBox{unsafe { *c }}
	_ = owned
}

// CompilerBox holds a compiler, so that free_compiler can free it.
struct CompilerBox {
	c Compiler
}

// free_sort_keys frees the sort keys of a manualfree function (see
// Compiler.result_columns). map.free() would also make a new empty map.
@[unsafe]
fn free_sort_keys(mut keys map[string][]ValueExpression) {
	for _, mut exprs in keys {
		unsafe { exprs.free() }
	}
	unsafe { free_map(&keys) }
}

// select_list_columns are the columns of the select list (see
// new_expr_operation). It is not manualfree, so that -autofree frees the
// operation.
fn select_list_columns(mut conn Connection, params map[string]Value, select_list SelectList, tables map[string]&Table) !Columns {
	operation := new_expr_operation(mut conn, params, select_list, tables)!
	return operation.columns()
}

// free_plan frees a plan on the heap that has no other owner (see Plan.free).
@[manualfree]
fn free_plan(plan &Plan) {
	$if autofree {
		$if !vsql_arena ? {
			if !isnil(plan) {
				mut p := unsafe { plan }
				p.free()
				unsafe { free(plan) }
			}
		}
	}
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
	unsafe { copy.columns.free() }
	copy.columns = columns
	return copy
}

// unbox_plan returns the plan at p, and frees p (but not what the plan owns).
@[manualfree; unsafe]
fn unbox_plan(p &Plan) Plan {
	// V cannot copy a Plan, so the bytes are copied over an empty plan. The
	// empty plan has its own maps, which are freed first.
	mut plan := Plan{}
	plan.free_owned()
	vmemcpy(&plan, p, int(sizeof(Plan)))
	free(p)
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

fn (mut o Plan) execute(rows []Row) ![]Row {
	for mut result in o.with_results {
		result.done = false
		result.free_rows()
	}

	// The result keeps its rows, and the caller gets a copy. -autofree copied
	// a returned field anyway, and the original rows were never freed.
	if o.with_result != unsafe { nil } {
		mut result := o.with_result
		if !result.done {
			result.rows = o.execute_view(rows)!
			result.done = true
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
		mut end := 1
		for end < o.operations.len
			&& (o.operations[end] is WhereOperation || o.operations[end] is ExprOperation) {
			end++
		}

		// A LIMIT right after these operations needs only its first rows.
		// Thus, vsql stops reading the table, or joining the rows, when it has
		// them.
		mut max_rows := if o.row_limit > 0 { o.row_limit } else { max_int }
		if end < o.operations.len {
			mut limit := &o.operations[end]
			if mut limit is LimitOperation {
				max_rows = limit.max_rows()!
			}
		}

		mut first := &o.operations[0]
		if mut first is TableOperation {
			if (end > 1 || max_rows < max_int) && !first.table_is_subplan {
				rows = o.execute_scan(mut first, end, max_rows)!
				next = end
			}
		} else if mut first is JoinOperation {
			if max_rows < max_int {
				// The join borrows the operations after it.
				mut after := unsafe { o.operations[1..end] }
				start := time.sys_mono_now()
				rows = first.execute_limited(mut after, max_rows) or {
					first.step_stats().add(0, start)
					return err
				}
				first.step_stats().add(rows.len, start)
				next = end
			}
		}
	}

	// The end of a step is the start of the next one, so each step reads the
	// clock only one time (see StepStats).
	mut start := time.sys_mono_now()
	for i in next .. o.operations.len {
		new_rows := o.operations[i].execute(rows) or {
			o.operations[i].step_stats().add(0, start)
			// The function is manualfree, so it frees the rows of the step
			// before the one that failed.
			$if autofree {
				$if !vsql_arena ? {
					unsafe { rows.free() }
				}
			}
			return err
		}
		$if autofree {
			$if !vsql_arena ? {
				// The free of a typed array also frees each row.
				if new_rows.data != rows.data {
					unsafe { rows.free() }
				}
			}
		}
		rows = unsafe { new_rows }
		start = o.operations[i].step_stats().add(rows.len, start)
	}

	return rows
}

// needed_columns is true for each column of table that the operations before
// end use. vsql does not read the other columns, because the select list
// (which must be one of the operations) makes new rows from the columns that
// it uses.
//
// It is empty if all of the columns can be necessary:
//
// - There is no select list.
// - An operation uses a subquery (vsql knows its columns only when it runs).
// - An operation uses a column that is not a column of the table.
//
// vsql compiled the expressions when it made the plan, so they compile again
// without an error.
@[manualfree]
fn (mut o Plan) needed_columns(mut table TableOperation, end int) ![]bool {
	return used_columns(table, o.operations[1..end])
}

// used_columns is true for each column of table that operations use. It is
// empty if all of the columns can be necessary, see needed_columns. It is also
// empty if one of the operations is not a filter, a select list, an ORDER BY
// or a FETCH FIRST.
fn used_columns(table TableOperation, operations []PlanOperation) ![]bool {
	if !operations.any(it is ExprOperation) || operations.any(it !is WhereOperation
		&& it !is ExprOperation && it !is OrderOperation && it !is LimitOperation) {
		return []
	}

	mut conn := table.conn
	collect_columns := conn.collect_columns
	collected_columns := conn.collected_columns.clone()
	collected_subquery := conn.collected_subquery
	// The values that this function puts back on the connection live longer
	// than the statement (see arena_pause).
	warnings := conn.save_warnings()
	h := arena_pause()
	conn.collect_columns = true
	conn.collected_columns.clear()
	arena_resume(h)
	conn.collected_subquery = false
	defer {
		// -autofree does not free a field that vsql replaces, so vsql frees the
		// map first. A copy of each key of a for loop would leak.
		dh := arena_pause()
		conn.collect_columns = collect_columns
		$if autofree {
			$if !vsql_arena ? {
				unsafe { free_map(&conn.collected_columns) }
			}
		}
		$if vsql_arena ? {
			// The saved map is in the arena of the statement.
			conn.collected_columns = collected_columns.clone()
		} $else {
			// The saved map moves back, and not a clone, because -autofree
			// never frees a local map
			// (https://github.com/vlang/v/issues/33839).
			conn.collected_columns = collected_columns
		}
		conn.collected_subquery = collected_subquery
		arena_resume(dh)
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
		}
	}

	// A loop, because -autofree does not free the results of map and keys
	// (https://github.com/vlang/v/issues/33831). Each column has a different
	// id, so a collected column is not a column of the table when fewer
	// columns are found than were collected.
	mut used := []bool{cap: table.table.columns.len}
	mut found := 0
	for i in 0 .. table.table.columns.len {
		id := table.table.columns[i].name.id()
		is_used := id in conn.collected_columns
		if is_used {
			found++
		}
		used << is_used
	}
	if conn.collected_subquery || found < conn.collected_columns.len {
		return []
	}

	return used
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
// - The view or derived table is the only table in FROM (not a join).
//   A view or derived table in it can then also leave out columns.
// - The operations after it are only a WHERE, the select list, an ORDER BY
//   and a FETCH FIRST, and they use no subquery (see used_columns).
// - The subplan ends with a select list, and it has no DISTINCT, GROUP BY or
//   aggregate function. Without a column, these can give different rows. A
//   set operation (such as UNION) does not end with a select list.
// - The subplan is not the result of a WITH query, which other parts of the
//   query can also read (see WithResult).
//
// A column that is left out does not raise its errors, such as a division by
// zero. This is permitted, because the order of evaluation of the parts of a
// query is implementation-dependent.
// It is manualfree because the plans share their operations (see
// shallow_operations).
@[manualfree]
fn (mut o Plan) leave_out_unused_columns() ! {
	if o.operations.len < 2 || o.operations[0] !is TableOperation {
		return
	}
	// Pointers, because "x as T" makes a copy, which this manualfree function
	// would not free.
	table := unsafe { &(o.operations[0] as TableOperation) }
	if !table.table_is_subplan || table.table.columns.any(it.name.custom_id != '') {
		return
	}
	table_id := table.table_name.id()
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { table_id.free() }
			}
		}
	}
	mut subplan := o.subplans[table_id] or { return }
	if subplan.with_result != unsafe { nil } || subplan.operations.len == 0
		|| subplan.operations.any(it is DistinctOperation || it is GroupOperation
			|| it is SequenceValuesOperation) {
		return
	}
	if subplan.operations[subplan.operations.len - 1] !is ExprOperation {
		return
	}

	mut needed := used_columns(*table, o.operations[1..])!
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { needed.free() }
			}
		}
	}
	if needed.len == 0 {
		return
	}

	last := unsafe { &(subplan.operations[subplan.operations.len - 1] as ExprOperation) }
	mut unused := []bool{len: last.exprs.len, init: index >= needed.len || !needed[index]}
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { unused.free() }
			}
		}
	}
	if !unused.any(it) {
		return
	}
	// The new operation is a copy, and the plan owns it.
	operation := ExprOperation{
		...*last
		unused: unused
	}

	// The new list shares the other operations. The subplan owns the old list
	// and its last operation (the new operation is a deep copy of it), so
	// they are freed. -autofree does not free the old value of a field that
	// is assigned through a reference.
	mut operations := shallow_operations(subplan.operations)
	operations[operations.len - 1] = operation
	$if autofree {
		$if !vsql_arena ? {
			free_operation(&subplan.operations[subplan.operations.len - 1])
			unsafe { free_array_buffer(&subplan.operations) }
		}
	}
	subplan.operations = operations

	// The subplan can now need fewer columns of its own view or derived table,
	// such as when a view reads a view.
	subplan.leave_out_unused_columns()!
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
	needed := o.needed_columns(mut table, end)!
	mut scanner := catalog.storage.scan_rows(table.table_name, needed) or {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { needed.free() }
			}
		}
		return err
	}
	defer {
		scanner.finish()
		// The function is manualfree, so -autofree does not free the scanner,
		// or needed (the scanner has a copy).
		$if autofree {
			$if !vsql_arena ? {
				drop_row_scanner(&scanner)
				unsafe { needed.free() }
			}
		}
	}

	mut rows := []Row{}
	for rows.len < max_rows {
		// The function is manualfree, so it frees the rows on an error.
		table.conn.check_canceled() or {
			free_scan_rows(mut rows)
			return err
		}
		mut batch := scanner.next_rows(scan_batch_size) or {
			free_scan_rows(mut rows)
			return err
		}
		start = table.step_stats().add_batch(batch.len, start)
		if batch.len == 0 {
			break
		}
		batches++
		for i in 1 .. end {
			if batches == 1 {
				o.operations[i].step_stats().loops++
			}
			new_batch := o.operations[i].execute(batch) or {
				o.operations[i].step_stats().add_batch(0, start)
				free_scan_rows(mut batch)
				free_scan_rows(mut rows)
				return err
			}
			$if autofree {
				$if !vsql_arena ? {
					// Each operation returns new rows (see execute_rows).
					if new_batch.data != batch.data {
						unsafe { batch.free() }
					}
				}
			}
			batch = unsafe { new_batch }
			start = o.operations[i].step_stats().add_batch(batch.len, start)
		}
		rows << batch
		$if autofree {
			$if !vsql_arena ? {
				// The rows are in rows now.
				unsafe { free_array_buffer(&batch) }
			}
		}
	}
	if batches == 0 {
		for i in 1 .. end {
			o.operations[i].step_stats().loops++
		}
	}

	return rows
}

// free_scan_rows frees the rows of Plan.execute_scan (which is manualfree)
// when it returns an error.
@[manualfree]
fn free_scan_rows(mut rows []Row) {
	$if autofree {
		$if !vsql_arena ? {
			unsafe { rows.free() }
		}
	}
}

@[manualfree]
fn (p Plan) columns() Columns {
	// The columns of the plan are always the columns that the last operation
	// returns.
	return p.operations[p.operations.len - 1].columns()
}

// plan_columns is Plan.columns for a plan that is a local value. For
// "x := plan.columns()" with such a plan, -autofree copies the columns, and
// then does not free the columns that the method returned. It does not do
// this for the result of a function. It takes the operations, and not a
// reference to the plan, because "&plan" moves a local plan to the heap,
// and nothing frees it when the function returns the plan.
fn plan_columns(operations []PlanOperation) Columns {
	// A local, because -autofree treats the result of a method of an element
	// of a parameter as part of the parameter, so the caller never frees it.
	columns := operations[operations.len - 1].columns()
	return columns
}

// explain is the result of the EXPLAIN statement, which is the same as
// "SELECT step, description FROM EXPLAIN('...') ORDER BY step" (see
// ExplainOperation). explain_rows are already in the order of their steps.
fn (p Plan) explain(elapsed_parse time.Duration) Result {
	// A loop, because -autofree does not free the result of filter() in a
	// variable (https://github.com/vlang/v/issues/33831).
	mut columns := []Column{cap: 2}
	for i in 0 .. explain_columns.len {
		if explain_columns[i].name.sub_entity_name in ['STEP', 'DESCRIPTION'] {
			columns << explain_columns[i]
		}
	}
	mut rows := []Row{}
	for row in p.explain_rows('', '') {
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
}

fn (o &ExprOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

// new_expr_operation calculates the select list. The operation has its own
// copy of each expression of the statement, so that Plan.free can free it.
fn new_expr_operation(mut conn Connection, params map[string]Value, select_list SelectList, tables map[string]&Table) !ExprOperation {
	mut exprs := []DerivedColumn{}
	mut columns := []Column{}

	match select_list {
		AsteriskExpr {
			for _, table in tables {
				add_star_columns(mut columns, table)
				for column in table.columns {
					exprs << DerivedColumn{ValueExpression(CommonValueExpression(DatetimePrimary(ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(conn.plan_ref(column.name)))))), Identifier{
						sub_entity_name: column.name.sub_entity_name
					}}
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
						compiled := c.check(expr) or {
							drop_value_expression(&expr)
							return err
						}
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
							$if !vsql_arena ? {
								drop_value_expression(&expr)
							}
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
	for i, expr in exprs {
		name := expr.as_clause.id()
		seen[name]++
		if seen[name] > 1 {
			key := '${name}\x00${seen[name]}'
			exprs[i] = DerivedColumn{expr.expr, Identifier{
				custom_id:       key
				sub_entity_name: expr.as_clause.sub_entity_name
			}}
			// The fields of the name are not a spread, because -autofree does
			// not free the copy of custom_id that the spread makes. The new
			// column is a local, because -autofree frees the old value of the
			// array element only when the new value is a local.
			new_column := Column{
				name:      Identifier{
					catalog_name:    columns[i].name.catalog_name
					schema_name:     columns[i].name.schema_name
					entity_name:     columns[i].name.entity_name
					sub_entity_name: columns[i].name.sub_entity_name
					custom_id:       key
					custom_typ:      columns[i].name.custom_typ
				}
				typ:       columns[i].typ
				not_null:  columns[i].not_null
				unnamed:   columns[i].unnamed
				recursive: columns[i].recursive
			}
			columns[i] = new_column
		}
	}

	return ExprOperation{conn, params, exprs, columns, tables, StepStats{}, []}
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
			$if !vsql_arena ? {
				drop_identifier(&table_name)
			}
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
		name := Identifier{
			...view.name
			catalog_name: catalog_name
		}
		// -autofree frees the view, but not the second value of the if guard.
		$if autofree {
			$if !vsql_arena ? {
				unsafe { catalog_name.free() }
			}
		}
		return name
	}

	return conn.resolve_table_identifier(e.table_name, true)!
}

// star_columns are the columns of a table in the result of "*" or "t.*". A
// column of a derived table with a name that is not unique has a key for its
// position (see add_correlation_plan). That key is not the key in the result.
@[manualfree]
fn star_columns(table Table) []Column {
	return table.columns.map(Column{
		...it
		name: Identifier{
			...it.name
			custom_id: ''
		}
	})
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
	// the rows after it.
	mut compiled := []BoundExpr{cap: o.exprs.len}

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
		if compiled.len == 0 {
			for i in used {
				compiled << o.exprs[i].expr.compile(mut c)!
			}
		}
		mut values := nulls.clone()
		for i, result in compiled {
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
