// planner.v contains the query planner which determines the best strategy for
// finding rows. The plan is built from a stack of operations, where each
// operation may take in rows but will always produce rows that can be fed into
// the next operation.

module vsql

import time

interface PlanOperation {
	str() string
	// A PlanOperation may return different columns from the input rows. This
	// will return the columns (including their types) from the result of this
	// operation. It's safe to invoke this before execute() and invokes multiple
	// times if needed.
	columns() Columns
mut:
	execute(row []Row) ![]Row
}

fn create_plan(stmt Stmt, params map[string]Value, mut conn Connection) !Plan {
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

fn create_basic_plan(body SimpleTable, params map[string]Value, mut conn Connection, allow_virtual bool, correlation Correlation) !(Plan, map[string]&Table) {
	match body {
		QuerySpecification {
			return create_select_plan(body, params, mut conn, allow_virtual)
		}
		// VALUES
		[]RowValueConstructor {
			mut plan := Plan{}

			plan.operations << new_values_operation(body, correlation, mut
				conn, params)!

			return plan, map[string]&Table{}
		}
		SetOperation {
			// Only a query specification that's the whole query can contain a
			// NEXT VALUE FOR, not one on either side of a UNION, EXCEPT or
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

			mut plan := Plan{}
			before_left := conn.recursive_reads
			left := create_query_expression_plan(*body.left, params, mut conn, Correlation{})!
			before_right := conn.recursive_reads
			right := create_query_expression_plan(*body.right, params, mut conn, Correlation{})!

			// The rows of a WITH RECURSIVE query (in its own query) can't be
			// removed by another query, or only some of its duplicates.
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
			plan.subplans['\$1'] = &Plan{
				...left
			}
			plan.subplans['\$2'] = &Plan{
				...right
			}

			return plan, map[string]&Table{}
		}
		ParenthesizedQueryExpression {
			return create_query_expression_plan(*body.expr, params, mut conn, correlation)!, map[string]&Table{}
		}
	}
}

fn create_select_plan(body QuerySpecification, params map[string]Value, mut conn Connection, allow_virtual bool) !(Plan, map[string]&Table) {
	from_clause := body.table_expression.from_clause
	recursive_reads := conn.recursive_reads

	mut plan := Plan{}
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
				plan.operations << &SingleRowOperation{}
				tables[table.name.id()] = &Table{
					...table
				}
			} else {
				table_plan, table := create_select_plan_without_join(body, from_clause,
					params, mut conn, allow_virtual, true)!
				plan = table_plan
				tables[table.name.id()] = &Table{
					...table
					columns: table.result_columns()
				}
			}
		}
		QualifiedJoin {
			plan = create_join_plan(body, from_clause, params, mut conn, allow_virtual, mut
				tables, true)!

			// The WHERE clause applies to the joined rows, so it's applied after the
			// join. It's only used to narrow down the rows that are read of the
			// tables that are never NULL-extended (see create_join_plan).
			add_where_plan(mut &plan, body, params, conn, tables, [])!
		}
	}

	// GROUP BY. An asterisk is the same as listing every column, so each one must
	// be a grouping column.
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
								select_exprs << column_derived_column(column)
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
					select_exprs << column_derived_column(column)
				}
			}
		}
	}

	has_aggregate := add_group_by_plan(mut &plan, body.table_expression.group_clause,
		body.table_expression.having_clause, select_exprs, params, mut conn, tables)!

	// A query that reads a WITH RECURSIVE query in its own query can only read it
	// once (it's linearly recursive), and it can't have an aggregate function in
	// its select list or HAVING. There are no window functions.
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
		for column in plan.columns() {
			if is_nondeterministic_type(column.typ) {
				conn.check_deterministic('SELECT DISTINCT of ${column.typ}')!
			}
		}
		plan.operations << new_distinct_operation(mut conn, params, body.exprs, tables,
			plan.columns())!
	}

	return plan, tables
}

// create_join_plan joins two table references. Either side may itself be a
// join, such as "t1 LEFT JOIN t2 ON ... LEFT JOIN t3 ON ...". Each table used is
// added to tables.
//
// The join condition can only see the tables of this join. Others in FROM aren't
// in scope, such as t1 in "FROM t1, t2 JOIN t3 ON ...".
//
// ISO/IEC 9075-2:2023, 7.5, <from clause>, Syntax Rules, 2
//
// preserved is true when the rows of this join are never NULL-extended by an
// outer join it's in, so a row that's left out of it can't be in the result of
// the FROM clause. Then the WHERE clause can be used to read only some of the
// rows of a table on a side of the join that isn't NULL-extended either (see
// create_table_reference_plan), although it's still applied to every joined row.
fn create_join_plan(body QuerySpecification, join QualifiedJoin, params map[string]Value, mut conn Connection, allow_virtual bool, mut tables map[string]&Table, preserved bool) !Plan {
	outside_join := tables.keys()

	mut plan := Plan{}
	before_left := tables.keys()
	first_table := tables.len
	reads_before_left := conn.recursive_reads
	left := create_table_reference_plan(body, join.left_table,
		params, mut conn, allow_virtual, mut tables, preserved && join.join_type !in [
			.right,
			.full,
		])!
	before_right := tables.keys()
	reads_before_right := conn.recursive_reads
	right := create_table_reference_plan(body, join.right_table,
		params, mut conn, allow_virtual, mut tables, preserved && join.join_type !in [
			.left,
			.full,
		])!

	// A WITH RECURSIVE query (in its own query) can't be on a side of an outer
	// join that's NULL-extended, including a NATURAL join.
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
	plan.subplans['\$1'] = &Plan{
		...left
	}
	plan.subplans['\$2'] = &Plan{
		...right
	}

	range_variable := '\$USING${tables.len}'
	mut common_columns := []CommonColumn{}
	specification := match join.specification {
		BooleanValueExpression {
			join.specification
		}
		NaturalJoin {
			common_columns = new_common_columns(natural_join_columns(left_columns, right_columns),
				join.join_type, left_columns, right_columns, range_variable)!
			join_equalities(common_columns)
		}
		[]Identifier {
			common_columns = new_common_columns(join.specification, join.join_type, left_columns,
				right_columns, range_variable)!
			join_equalities(common_columns)
		}
	}

	mut join_tables := tables.clone()
	for name in outside_join {
		join_tables.delete(name)
	}

	// Like WHERE, the condition is compiled to catch errors without any rows. An
	// aggregate function of an outer query (which is a value here) is allowed.
	//
	// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 6
	// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
	mut c := Compiler{
		conn:                   conn
		params:                 params
		tables:                 join_tables
		next_value_not_allowed: 'a join condition'
	}
	if c.with_boolean_type(specification.compile(mut c)!).contains_agg {
		return sqlstate_42601('an aggregate function cannot be used in a join condition')
	}

	left_names := before_right.filter(it !in before_left)
	right_names := tables.keys().filter(it !in before_right)
	// A FULL join needs every row of the right side to find the ones that
	// didn't match, so it doesn't use a lookup.
	lookup := if join.join_type == .full {
		none
	} else if join.join_type == .right {
		join_lookup(join.left_table, left_names, right_names, specification, tables,
			params, mut conn, allow_virtual)
	} else {
		join_lookup(join.right_table, right_names, left_names, specification, tables,
			params, mut conn, allow_virtual)
	}
	if l := lookup {
		// EXPLAIN shows the lookup instead of reading the whole table.
		inner := if join.join_type == .right { '\$1' } else { '\$2' }
		mut inner_plan := plan.subplans[inner] or { &Plan{} }
		if l.table.name.id() == l.base_table.name.id() {
			inner_plan.operations[0] = l.operation
		} else {
			inner_plan.subplans[l.table.name.id()] = &Plan{
				operations: [l.operation]
			}
		}
		plan.subplans[inner] = inner_plan
	}

	// The tables on the side that isn't preserved can be all NULLs, whatever
	// their columns are declared as.
	null_extended := match join.join_type {
		.inner { []string{} }
		.left { tables.keys().filter(it !in before_right) }
		.right { before_right.filter(it !in before_left) }
		.full { tables.keys().filter(it !in before_left) }
	}
	for name, table in tables.clone() {
		if name in null_extended {
			tables[name] = &Table{
				...table
				columns: possibly_nullable_columns(table.columns)
			}
		}
	}

	plan.operations << new_join_operation(left_columns, join.join_type, right_columns,
		specification, common_columns, params, conn, plan, join_tables, lookup)

	if common_columns.len > 0 {
		tables = add_common_columns_range_variable(tables, first_table, range_variable,
			common_columns)
	}

	return plan
}

// join_lookup finds the rows of the inner side of a join (inner_reference) for
// each row of the outer side, when it's a table that has an index (or PRIMARY
// KEY) that the join condition can use, such as an index on y for
// "t1 JOIN t2 ON t2.y = t1.x" (see best_key_operation). The values that the
// columns of the index are compared with can only use the columns of the outer
// side (the tables named in outer_names), the inner side is named in
// inner_names. It's none when there isn't one, such as when the inner side is a
// derived table or another join.
fn join_lookup(inner_reference TableReference, inner_names []string, outer_names []string, specification BooleanValueExpression, tables map[string]&Table, params map[string]Value, mut conn Connection, allow_virtual bool) ?JoinLookup {
	inner := match inner_reference {
		TablePrimary { inner_reference }
		QualifiedJoin { return none }
	}
	name := match inner.body {
		Identifier { inner.body }
		QueryExpression, TableFunction, RecursiveQueryReference { return none }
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
	operation := best_key_operation(and_factors(specification), base_table, table,
		value_tables, params, mut conn)?

	return JoinLookup{base_table, table, operation}
}

// add_common_columns_range_variable moves the common columns out of the range
// variables of both sides of a named columns join and into a new range variable
// with an implementation-dependent name. So only an unqualified name can
// reference a common column, and "t.*" doesn't include it. The new range variable
// goes before the tables of the join (from first_table) because its columns are
// first in "SELECT *".
//
// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 10.a.ii, 10.f.iv and 11.a.i
fn add_common_columns_range_variable(tables map[string]&Table, first_table int, range_variable string, common_columns []CommonColumn) map[string]&Table {
	mut hidden := map[string]bool{}
	for common in common_columns {
		hidden[common.left.name.id()] = true
		hidden[common.right.name.id()] = true
	}

	mut new_tables := map[string]&Table{}
	mut i := 0
	for name, table in tables {
		if i == first_table {
			new_tables[range_variable] = &Table{
				name:    Identifier{
					custom_id: range_variable
				}
				columns: common_columns.map(it.column)
			}
		}
		new_tables[name] = &Table{
			...table
			columns: table.columns.filter(it.name.id() !in hidden)
		}
		i++
	}

	return new_tables
}

// reads_stored_table is true when op reads the rows of a table (rather than a
// view, which is read from a subplan).
fn reads_stored_table(op PlanOperation) bool {
	if op is TableOperation {
		return !op.table_is_subplan
	}

	return false
}

fn create_table_reference_plan(body QuerySpecification, table_reference TableReference, params map[string]Value, mut conn Connection, allow_virtual bool, mut tables map[string]&Table, preserved bool) !Plan {
	match table_reference {
		TablePrimary {
			mut plan, table := create_select_plan_without_join(body, table_reference,
				params, mut conn, allow_virtual, false)!

			// The WHERE clause is applied after the join, but a key can be used to
			// read only the rows of the table that it can be true for, when they
			// can't be NULL-extended (see create_join_plan). A view is read from
			// a subplan, so it has no key.
			reads_table := plan.operations.len == 1 && reads_stored_table(plan.operations[0])
			if preserved && reads_table && table_reference.correlation.name.sub_entity_name == '' {
				if key := key_operation(body, table, table, params, mut conn) {
					plan.operations = [PlanOperation(key)]
				}
			}

			// Rows store each value by its table and column name, so the same
			// table can't be used twice. A correlation name also can't be the
			// unqualified name of another table.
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
			tables[table.name.id()] = &Table{
				...table
				columns: table.result_columns()
			}

			return plan
		}
		QualifiedJoin {
			return create_join_plan(body, table_reference, params, mut conn,
				allow_virtual, mut tables, preserved)
		}
	}
}

// create_select_plan_without_join reads the rows of one table. The WHERE clause
// is only applied (and used to choose a primary key lookup) with filter, when
// the table is the whole FROM clause.
fn create_select_plan_without_join(body QuerySpecification, from_clause TablePrimary, params map[string]Value, mut conn Connection, allow_virtual bool, filter bool) !(Plan, Table) {
	mut plan := Plan{}
	mut table := Table{}

	match from_clause.body {
		Identifier {
			if view, catalog_name := conn.find_view(from_clause.body) {
				if !isnil(conn.view_usage) {
					conn.view_usage.add_table(view.name)
				}
				return create_view_plan(body, from_clause, view, params, mut conn, catalog_name,
					filter)
			}

			// A table with a correlation name, such as "t AS x (c1, c2)", is
			// read like a derived table so that its rows use the new names.
			if from_clause.correlation.name.sub_entity_name != '' {
				subplan, base_table := create_select_plan_without_join(body, TablePrimary{
					body: from_clause.body
				}, params, mut conn, allow_virtual, false)!
				table = add_correlation_plan(mut &plan, from_clause.correlation.name,
					subplan, from_clause.correlation, params, mut conn)!
				if !isnil(conn.view_usage) {
					conn.view_usage.add_correlation(table, base_table.name, base_table.column_names())
				}

				// The primary key can only be found once the columns have their
				// new names, then the table is read again with the lookup.
				if filter {
					mut covered := []bool{}
					if operation := key_operation(body, base_table, table, params, mut conn) {
						plan = Plan{}
						table = add_correlation_plan(mut &plan, from_clause.correlation.name,
							Plan{
								operations: [operation]
							}, from_clause.correlation, params, mut conn)!
						covered = operation.covered
					}

					add_where_plan(mut &plan, body, params, conn, {
						table.name.id(): &Table{
							...table
						}
					}, covered)!
				}

				return plan, table
			}

			mut table_name := conn.resolve_table_identifier(from_clause.body, allow_virtual)!
			table_name_id := table_name.storage_id()
			mut catalog := conn.catalogs[table_name.catalog_name] or {
				return sqlstate_3d000(table_name.catalog_name)
			}

			if conn.collect_subquery_tables && conn.subquery_scopes.len > 0 {
				conn.subquery_tables << table_name.id()
			}
			// A table registered on the connection isn't part of the catalog.
			if !isnil(conn.view_usage) && (table_name_id in catalog.storage.tables
				|| table_name.schema_name in system_schema_names) {
				conn.view_usage.add_table(table_name)
			}

			if allow_virtual && table_name_id in catalog.virtual_tables {
				// The table is known to be there.
				virtual_table := unsafe { catalog.virtual_tables[table_name_id] }
				plan.operations << VirtualTableOperation{table_name_id, virtual_table, conn}
				table = virtual_table.table()
				conn.flag_information_schema_view(table_name)
				if conn.flagging {
					conn.flag(...virtual_table.features)
				}
				if filter {
					add_where_plan(mut &plan, body, params, conn, {
						table.name.id(): &Table{
							...table
						}
					}, [])!
				}
			} else if table_name_id in catalog.storage.tables {
				table = catalog.storage.table(table_name_id)
				conn.flag_subquery_table(table_name)

				mut operation := PlanOperation(TableOperation{table_name, false, table, params, conn, plan.subplans})
				mut covered := []bool{}
				if filter {
					if key := key_operation(body, table, table, params, mut conn) {
						operation = key
						covered = key.covered
					}
				}
				plan.operations << operation

				if filter {
					add_where_plan(mut &plan, body, params, conn, {
						table.name.id(): &Table{
							...table
						}
					}, covered)!
				}
			} else {
				return sqlstate_42p01_table(table_name)
			}
		}
		TableFunction {
			table = table_function_plan(mut &plan, from_clause.body, from_clause.correlation,
				params, mut conn)!

			if filter {
				add_where_plan(mut &plan, body, params, conn, {
					table.name.id(): &Table{
						...table
					}
				}, [])!
			}
		}
		QueryExpression {
			mut table_name := Identifier{
				custom_id: '\$1'
			}

			if from_clause.correlation.name.sub_entity_name != '' {
				table_name = from_clause.correlation.name
			}

			// A derived table can't contain a NEXT VALUE FOR either.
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

			mut subplan := create_query_expression_plan(from_clause.body, params, mut
				conn, from_clause.correlation)!
			subplan.with_result = conn.with_results[from_clause.with_query] or { unsafe { nil } }
			table = add_correlation_plan(mut &plan, table_name, subplan, from_clause.correlation,
				params, mut conn)!

			if filter {
				add_where_plan(mut &plan, body, params, conn, {
					table.name.id(): &Table{
						...table
					}
				}, [])!
			}
		}
		RecursiveQueryReference {
			// A query of the same stratum reads the previous iteration. Otherwise,
			// it's the result of the query, which is read like a derived table
			// when it isn't recursive.
			working := from_clause.body.working()
			mut correlation := from_clause.correlation
			if correlation.columns.len == 0 {
				correlation = Correlation{
					...correlation
					columns: from_clause.body.query.columns
				}
			}
			mut subplan := if working {
				working_table_plan(from_clause.body.query, mut conn)!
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

				if from_clause.body.query.recursive {
					recursive_query_plan(from_clause.body.query, params, mut conn)!
				} else {
					create_query_expression_plan(from_clause.body.query.query, params, mut
						conn, correlation)!
				}
			}
			if !working {
				subplan.with_result = conn.with_results[from_clause.with_query] or {
					unsafe { nil }
				}
			}
			table = add_correlation_plan(mut &plan, correlation.name, subplan, correlation,
				params, mut conn)!

			if filter {
				add_where_plan(mut &plan, body, params, conn, {
					table.name.id(): &Table{
						...table
					}
				}, [])!
			}
		}
	}

	return plan, table
}

// is_same_range_variable returns true if one name is a table and the other is a
// correlation name that's the same as the unqualified name of the table. Two
// tables, or two correlation names, have their full names compared instead.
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
fn add_correlation_plan(mut plan Plan, table_name Identifier, subplan Plan, correlation Correlation, params map[string]Value, mut conn Connection) !Table {
	plan.subplans[table_name.id()] = &Plan{
		...subplan
	}

	// A derived column list must have a name for each column, and each name only
	// once.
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

	// Without a derived column list, two columns can have the same name (such as
	// "SELECT a.id, b.id"). Each of them is kept in the row under a key for its
	// position, and a reference to the name is ambiguous (see is_ambiguous_in).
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
		// The columns of a view (which is named like a table, see
		// create_view_plan) are named like the columns of a table.
		columns << Column{
			name:           Identifier{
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

	// NOTE: This has to be assigned to a variable otherwise the value is lost.
	// This must be a bug in V.
	table := Table{
		name:    table_name
		columns: columns
	}

	plan.operations << TableOperation{table_name, true, table, params, conn, plan.subplans}

	return table
}

// add_where_plan filters the rows of the last operation with the WHERE clause,
// if there is one. The condition is only evaluated for each row, so it's
// compiled here to catch errors even when there are no rows.
//
// covered is true for each part of the AND (see and_factors) that the rows of
// the last operation (a KeyOperation) are already known to be true for, which
// are left out of the filter. There's no filter when they all are.
fn add_where_plan(mut plan Plan, body QuerySpecification, params map[string]Value, conn &Connection, tables map[string]&Table, covered []bool) ! {
	if where := body.table_expression.where_clause {
		mut c := Compiler{
			conn:                   conn
			params:                 params
			tables:                 tables
			next_value_not_allowed: 'WHERE'
		}

		// An aggregate function of an outer query (which is a value here) is allowed.
		//
		// ISO/IEC 9075-2:2023, 7.12, <where clause>, Syntax Rules, 1
		// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
		compiled := c.with_boolean_type(where.compile(mut c)!)
		if compiled.contains_agg {
			return sqlstate_42601('an aggregate function cannot be used in WHERE')
		}

		// The condition that was just compiled is used for the rows, rather than
		// compiling it again, unless parts of it are covered.
		mut condition := where
		mut compiled_condition := [compiled]
		if covered.any(it) {
			factors := and_factors(where)
			mut term := ?&BooleanTerm(none)
			for i, factor in factors {
				if !covered[i] {
					term = &BooleanTerm{
						term:   term
						factor: factor
					}
				}
			}
			uncovered := term or { return }
			condition = BooleanValueExpression{
				term: *uncovered
			}
			compiled_condition = [condition.compile(mut c)!]
		}

		last_columns := plan.operations[plan.operations.len - 1].columns()
		plan.operations << new_where_operation(condition, params, conn, last_columns,
			tables, compiled_condition)
	}
}

// add_group_by_plan groups the rows for a GROUP BY, or an aggregate function or
// HAVING without one. It returns true when the select list or HAVING contains an
// aggregate function.
fn add_group_by_plan(mut plan Plan, group_clause []Identifier, having_clause ?BooleanValueExpression, select_exprs []DerivedColumn, params map[string]Value, mut conn Connection, tables map[string]&Table) !bool {
	// There can be an explicit GROUP BY clause. However, if any of the
	// expressions contain an aggregate function (or there is a HAVING) we need to
	// have an implicit GROUP BY for the whole set.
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

	// Every column in the select list must be grouped, or only used in an
	// aggregate function. There are no functional dependencies (T301), so it must
	// be a grouping column.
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

	// The HAVING has the same rule and must be a boolean.
	//
	// ISO/IEC 9075-2:2023, 7.14, <having clause>, Syntax Rules, 3
	if having := having_clause {
		c.next_value_not_allowed = 'HAVING'
		compiled_having := c.with_boolean_type(having.compile(mut c)!)
		has_set_function = has_set_function || compiled_having.contains_agg
		if compiled_having.typ.typ != .is_boolean {
			return sqlstate_42804('in HAVING', 'BOOLEAN', compiled_having.typ.str())
		}
	}

	mut order := []SortSpecification{}
	for col in group_clause {
		primary := new_ref(BooleanPrimary(BooleanPredicand(NonparenthesizedValueExpressionPrimary(new_ref(col)))))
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

	// We do not need to sort the set if the all rows belong to the same set.
	if group_clause.len > 0 {
		plan.operations << new_order_operation(order, params, conn, plan.columns(), tables,
			{})
	}

	plan.operations << new_group_operation(select_exprs, group_clause, having_clause,
		params, mut conn, tables)!

	// The HAVING filters the groups, each of which is now a row.
	//
	// ISO/IEC 9075-2:2023, 7.14, <having clause>, General Rules, 1
	if having := having_clause {
		plan.operations << new_where_operation(having, params, conn, plan.columns(),
			tables, [])
	}

	return has_set_function
}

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

	plan, _ := create_select_plan(select_stmt, params, mut conn, false)!

	return plan
}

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

	plan, _ := create_select_plan(select_stmt, params, mut conn, false)!

	return plan
}

fn create_query_expression_plan(stmt QueryExpression, params map[string]Value, mut conn Connection, correlation Correlation) !Plan {
	// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.ad and 1.ae
	if stmt.offset != none {
		conn.check_deterministic('OFFSET')!
	}
	if stmt.fetch != none {
		conn.check_deterministic('FETCH FIRST')!
	}

	// The peers of WITH TIES are decided by the ORDER BY, so there must be one.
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
	mut hidden := map[voidptr]&WithResult{}
	for element in stmt.with_list {
		key := element.key()
		if previous := conn.with_results[key] {
			hidden[key] = previous
		}
		result := &WithResult{}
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

	recursive_reads := conn.recursive_reads
	mut plan, mut tables := if recursive_query != unsafe { nil } {
		create_recursive_union_plan(recursive_query, params, mut conn)!, map[string]&Table{}
	} else {
		create_basic_plan(stmt.body, params, mut conn, true, correlation)!
	}

	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.j.ix.3 and
	// 3.j.ix.4
	if stmt.fetch != none && (recursive_query != unsafe { nil }
		|| conn.recursive_reads > recursive_reads) {
		return sqlstate_42601('a query that reads a WITH RECURSIVE query in its own query cannot have FETCH FIRST')
	}

	// Only a query specification has its own tables. Otherwise, the ORDER BY can
	// only use the columns of the result. A sort key doesn't have to contain a
	// column reference, and it can contain a subquery or an aggregate function
	// (V202-01, V202-02 and V202-03). A column that isn't in the select list would be an extended sort key
	// column, which a grouped query can't have, so it must be a grouping column.
	//
	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 26
	if stmt.body !is QuerySpecification {
		tables = {
			'': &Table{
				columns: plan.columns()
			}
		}
	}

	// The query specification takes a value of each NEXT VALUE FOR in its select
	// list for every one of its rows, before OFFSET and FETCH (which belong to
	// the query expression) remove some of them.
	//
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, General Rules, 1.a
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
	if next_value_exprs.len > 0 {
		plan.operations << &SequenceValuesOperation{
			params:  params
			exprs:   next_value_exprs
			columns: plan.columns()
			tables:  tables
			conn:    conn
		}
	}

	mut sort_key_names := map[string][]ValueExpression{}
	if stmt.order.len > 0 {
		// The expressions are only evaluated when rows are compared, so they're
		// compiled here to catch errors (such as an ambiguous column) even when
		// there are no rows.
		mut c := Compiler{
			conn:                   conn
			params:                 params
			tables:                 tables
			next_value_not_allowed: 'ORDER BY'
			in_sort_key:            true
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

			// An aggregate function can only be calculated for the groups of its query.
			//
			// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
			compiled := spec.expr.compile(mut c)!
			check_ordering_operand(compiled.typ, '${spec.expr.pstr(params)} in ORDER BY')!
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

		sort_key_names = c.result_columns.clone()
		for mut operation in plan.operations {
			if mut operation is GroupOperation {
				operation.sort_keys = order
				operation.result_columns = c.result_columns.clone()
			}
		}

		// The values of the sort keys were already taken with the rest of the
		// select list above.
		if c.next_value_sort_keys.len > 0 && next_value_exprs.len == 0 {
			plan.operations << &SequenceValuesOperation{
				params:  params
				exprs:   c.next_value_sort_keys
				columns: plan.columns()
				tables:  tables
				conn:    conn
			}
		}

		// The rows may already be in order, when they're read by a key.
		if c.next_value_sort_keys.len > 0 || stmt.body !is QuerySpecification
			|| !use_key_order(mut plan, order, c.result_columns, params, mut conn) {
			plan.operations << new_order_operation(order, params, conn, plan.columns(),
				tables, c.result_columns)
		}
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
		mut operation := new_expr_operation(mut conn, params, stmt.body.exprs, tables)!
		if !plan.operations.any(it is GroupOperation) {
			set_result_key(mut operation.columns, stmt.body, tables, mut conn)
		}
		plan.operations << operation
	}

	plan.with_results = with_results

	return plan
}

// The Plan itself is a PlanOperation. This allows more complex operations to be
// nested later.
struct Plan {
mut:
	operations []PlanOperation
	params     map[string]Value
	// subplans represent the subqueries. These are indexed by name and may be
	// referenced by expressions.
	subplans map[string]&Plan
	// view is set for the query of a view, see view_query_plan.
	view ?PlanView
	// with_results are the results of the <with list> of the query, which are
	// cleared each time it's run. with_result is set when the plan reads a
	// <query name>, and it's only run the first time. See WithResult.
	with_results []&WithResult
	with_result  &WithResult = unsafe { nil }
}

// PlanView is the view that a plan is the query of. Some expressions are only
// compiled when the plan is executed (such as a subquery in the select list),
// so the names in them are resolved in the schema of the view then too.
struct PlanView {
	name Identifier
mut:
	conn &Connection
}

// scan_batch_size is how many rows of a table are read at a time when the
// operations after it work on each row by itself, see Plan.execute.
const scan_batch_size = 1024

fn (mut o Plan) execute(rows []Row) ![]Row {
	for mut result in o.with_results {
		result.done = false
		result.rows = []Row{}
	}

	if o.with_result != unsafe { nil } {
		mut result := o.with_result
		if !result.done {
			result.rows = o.execute_view(rows)!
			result.done = true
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

	// When the rows of a table are filtered (WHERE) and the select list is
	// calculated, which only look at one row at a time, the rows are read and
	// processed some at a time. Otherwise, every row of the table, and of each
	// of those operations, would be in memory at once. Nothing they do can
	// change the table while it's being read (NEXT VALUE FOR, which does
	// write, is a separate SequenceValuesOperation).
	if o.operations.len > 1 {
		mut first := &o.operations[0]
		if mut first is TableOperation {
			mut end := 1
			for end < o.operations.len
				&& (o.operations[end] is WhereOperation || o.operations[end] is ExprOperation) {
				end++
			}
			if end > 1 && !first.table_is_subplan {
				rows = o.execute_scan(mut first, end)!
				next = end
			}
		}
	}

	for i in next .. o.operations.len {
		rows = o.operations[i].execute(rows)!
	}

	return rows
}

// needed_columns is whether each column of table is used by the operations
// before end. The others don't need to be read, because the select list (which
// must be one of them) makes new rows from the columns it uses. It's empty if
// they may all be needed: when there isn't a select list, a subquery is used
// (its columns aren't all known until it runs) or a column isn't one of the
// table's. The expressions have already been compiled when the plan was made,
// so they compile again without an error.
fn (mut o Plan) needed_columns(mut table TableOperation, end int) ![]bool {
	if !o.operations[1..end].any(it is ExprOperation) {
		return []
	}

	mut conn := table.conn
	warnings := conn.warnings.clone()
	conn.collect_columns = true
	conn.collected_columns = map[string]bool{}
	conn.collected_subquery = false
	defer {
		conn.collect_columns = false
		conn.collected_columns = map[string]bool{}
		conn.collected_subquery = false
		conn.warnings = warnings
	}

	for i in 1 .. end {
		operation := &o.operations[i]
		if operation is WhereOperation {
			mut c := Compiler{
				conn:   conn
				params: operation.params
				tables: operation.tables
			}
			operation.condition.compile(mut c)!
		} else if operation is ExprOperation {
			for expr in operation.exprs {
				mut c := Compiler{
					conn:   conn
					params: operation.params
					tables: operation.tables
				}
				expr.expr.compile(mut c)!
			}
		}
	}

	ids := table.table.columns.map(it.name.id())
	if conn.collected_subquery || conn.collected_columns.keys().any(it !in ids) {
		return []
	}

	return ids.map(it in conn.collected_columns)
}

// execute_scan reads the rows of table some at a time, passing each batch
// through the operations before end.
fn (mut o Plan) execute_scan(mut table TableOperation, end int) ![]Row {
	mut catalog := table.conn.catalog_for(table.table_name)
	needed := o.needed_columns(mut table, end)!
	mut scanner := catalog.storage.scan_rows(table.table_name, needed)!
	defer {
		scanner.finish()
	}

	mut rows := []Row{}
	for {
		table.conn.check_canceled()!
		mut batch := scanner.next_rows(scan_batch_size)!
		if batch.len == 0 {
			break
		}
		for i in 1 .. end {
			batch = o.operations[i].execute(batch)!
		}
		rows << batch
	}

	return rows
}

fn (p Plan) columns() Columns {
	// The columns at the end of the plan will always be whatever the last
	// operation returns.
	return p.operations[p.operations.len - 1].columns()
}

fn (p Plan) explain(elapsed_parse time.Duration) Result {
	mut rows := []Row{}
	for line in p.explain_lines() {
		rows << new_row({
			'EXPLAIN': new_varchar_value(line)
		})
	}

	return new_result([
		Column{
			name: Identifier{
				sub_entity_name: 'EXPLAIN'
			}
			typ:  new_type('VARCHAR', 0, 0)
		},
	], rows, elapsed_parse, 0)
}

// explain_lines lists the subplans (indented under their names) followed by the
// operations. Subplans of a join can also be joins, so this is recursive.
fn (p Plan) explain_lines() []string {
	mut lines := []string{}

	for name, subplan in p.subplans {
		lines << name + ':'
		for line in subplan.explain_lines() {
			lines << '  ' + line
		}
	}

	for operation in p.operations {
		lines << operation.str()
	}

	return lines
}

// A ExprOperation executes expressions for each row.
struct ExprOperation {
mut:
	conn    &Connection
	params  map[string]Value
	exprs   []DerivedColumn
	columns []Column
	tables  map[string]&Table
}

fn new_expr_operation(mut conn Connection, params map[string]Value, select_list SelectList, tables map[string]&Table) !ExprOperation {
	mut exprs := []DerivedColumn{}
	mut columns := []Column{}

	match select_list {
		AsteriskExpr {
			for _, table in tables {
				columns << star_columns(table)
				for column in table.columns {
					exprs << DerivedColumn{ValueExpression(CommonValueExpression(DatetimePrimary(ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(new_ref(column.name)))))), Identifier{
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
							columns << star_columns(table)
							for column in table.columns {
								exprs << column_derived_column(column)
							}
						}
					}
					DerivedColumn {
						// Unnamed columns are named by their position in the result.
						// Only a column reference or an AS clause names the column,
						// otherwise its name is implementation-dependent.
						//
						// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 17
						// ISO/IEC 9075-2:2023, 7.16, <query specification>, Conformance Rules, 6
						mut column_name := 'COL${columns.len + 1}'
						mut unnamed := true
						if item.as_clause.sub_entity_name != '' {
							column_name = item.as_clause.sub_entity_name
							unnamed = false
						} else if column := item.column_reference() {
							column_name = column.sub_entity_name
							unnamed = false
						}

						expr := item.expr
						col := Identifier{
							sub_entity_name: column_name
						}
						mut c := Compiler{
							conn:   conn
							params: params
							tables: tables
						}

						compiled := expr.compile(mut c)!
						columns << Column{
							name:           col
							recursive:      c.recursive_refs > 0
							typ:            compiled.typ
							not_null:       if column := item.column_reference() {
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

	// "t.*" has no columns if t only has common columns of a <joined table>, but a
	// table has to have at least one column.
	//
	// ISO/IEC 9075-2:2023, 4.17, Tables
	// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 10.g.i
	if columns.len == 0 {
		return sqlstate_42601('the select list has no columns')
	}

	// A result can have more than one column with the same name, such as a.id
	// and b.id. Each one after the first is kept in the row under a different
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

	return ExprOperation{conn, params, exprs, columns, tables}
}

// column_not_null is true if a column reference in the select list is to a
// column of tables that can't be NULL. Any other expression can be NULL because
// T101 isn't supported, as can a column of an outer query.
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

// qualified_asterisk_tables returns the tables of a "t.*", which is only t, or
// of a bare "*" with other items in the select list (V204-01), which is every
// table, the same as AsteriskExpr.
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
	// A derived table, such as "(SELECT ...) AS t", is only known by its
	// correlation name.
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

	// A table loaded from the file doesn't have the catalog in its name (see
	// new_table_from_bytes).
	for _, table in tables {
		if table.name.schema_name == table_name.schema_name
			&& table.name.entity_name == table_name.entity_name
			&& table.name.catalog_name in ['', table_name.catalog_name] {
			return table
		}
	}

	return sqlstate_42p01_table(table_name)
}

// column_derived_column is the select list item for one column of "t.*".
// star_columns are the columns of a table in the result of "*" or "t.*". A
// column of a derived table with a name that's not unique has a key for its
// position (see add_correlation_plan), which isn't the key in the result.
fn star_columns(table Table) []Column {
	return table.columns.map(Column{
		...it
		name: Identifier{
			...it.name
			custom_id: ''
		}
	})
}

fn column_derived_column(column Column) DerivedColumn {
	primary := new_ref(BooleanPrimary(BooleanPredicand(NonparenthesizedValueExpressionPrimary(new_ref(column.name)))))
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
	// Each expression is compiled on the first row, then kept for the rows
	// after it.
	mut compiled := []CompileResult{cap: o.exprs.len}

	// Every row has the same keys. An expression with the same id as one before
	// it replaces its value (slots is the position of each expression).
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

	for row in rows {
		o.conn.check_canceled()!
		o.conn.begin_row()
		if compiled.len == 0 {
			for expr in o.exprs {
				compiled << expr.expr.compile(mut c)!
			}
		}
		mut values := []Value{len: keys.len}
		for i, result in compiled {
			values[slots[i]] = result.run(mut o.conn, row, o.params)!
		}

		// The id of the row is kept so that the current row of a cursor can
		// be changed by a positioned DELETE or UPDATE.
		new_rows << Row{row.id, row.tid, RowData{keys, values}}
	}

	return new_rows
}
