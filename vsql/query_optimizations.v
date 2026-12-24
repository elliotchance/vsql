// query_optimizations.v has the codes of the query optimizations. EXPLAIN and
// VSQL.LAST_EXPLAIN show the codes of each step in the OPTIMIZATIONS column,
// and VSQL.OPTIMIZATIONS (and SHOW OPTIMIZATIONS) has all of them. See
// docs/query-optimizations.rst.
//
// A code is QXXX-YY, like a Feature ID of the SQL flagger (see
// std_1_9_6_sql_flagger.v). QXXX is a group of optimizations, and YY is one of
// them. The first digit of QXXX is the area of the planner:
//
// - Q1XX: Rewrites of expressions and subqueries.
// - Q2XX: Access paths, which are how vsql reads the rows of a table.
// - Q3XX: Joins.
// - Q4XX: Aggregation and sorting.
// - Q5XX: Caching.
//
// A code never changes its meaning, and vsql never uses it again for a
// different optimization. The docs keep the code of an optimization that vsql
// no longer does, and mark it as retired.
module vsql

// A QueryOptimization is a code and its description, for VSQL.OPTIMIZATIONS.
// The description is one sentence.
struct QueryOptimization {
	code        string
	description string
}

// query_optimizations has each code, in order. A code without "-YY" is a
// group. Each code must be in the docs (see query_optimizations_test.v).
const query_optimizations = [
	QueryOptimization{'Q101', 'Constant expressions.'},
	QueryOptimization{optimization_constant_number, 'A constant number is calculated one time.'},
	QueryOptimization{optimization_constant_character_string, 'A constant character string is calculated one time.'},
	QueryOptimization{optimization_constant_binary_string, 'A constant binary string is calculated one time.'},
	QueryOptimization{optimization_constant_datetime, 'A constant datetime or interval is calculated one time.'},
	QueryOptimization{optimization_constant_boolean, 'A constant condition is calculated one time.'},
	QueryOptimization{optimization_constant_cast, 'A CAST of a constant is calculated one time.'},
	QueryOptimization{optimization_constant_json, 'A constant JSON value is calculated one time.'},
	QueryOptimization{optimization_constant_function, 'A call of a DETERMINISTIC function that you created is calculated one time when its arguments are constants.'},
	QueryOptimization{'Q102', 'Unused columns.'},
	QueryOptimization{optimization_unused_columns, 'A view or derived table does not calculate a column that the query does not use.'},
	QueryOptimization{'Q103', 'Subqueries.'},
	QueryOptimization{optimization_subquery_once, 'A subquery without an outer reference is evaluated one time for each statement.'},
	QueryOptimization{optimization_decorrelated_exists, 'A correlated EXISTS reads its rows one time for each statement, into a hash table.'},
	QueryOptimization{optimization_in_hash, 'An IN subquery without an outer reference finds the value in a hash table of its rows.'},
	QueryOptimization{optimization_in_key_range, 'An IN subquery without an outer reference reads a range of a key for each of its values.'},
	QueryOptimization{optimization_subquery_outer_cache, 'A correlated subquery is evaluated one time for each value of its outer references.'},
	QueryOptimization{optimization_with_lookup, 'A subquery that compares a column of a WITH query with an outer reference finds the rows in a hash table of the result.'},
	QueryOptimization{'Q104', 'Functions.'},
	QueryOptimization{optimization_function_results, 'A DETERMINISTIC function that you created is calculated one time for each set of values of its arguments.'},
	QueryOptimization{optimization_implicit_deterministic, 'An SQL function without DETERMINISTIC or NOT DETERMINISTIC is optimized as DETERMINISTIC when its body is deterministic.'},
	QueryOptimization{'Q201', 'Primary key.'},
	QueryOptimization{optimization_primary_key_range, 'Read only the rows in a range of the PRIMARY KEY.'},
	QueryOptimization{'Q202', 'Index.'},
	QueryOptimization{optimization_index_range, 'Read only the rows in a range of an index.'},
	QueryOptimization{optimization_scan_instead_of_index, 'A scan is used instead of an index when reading the index takes more work.'},
	QueryOptimization{optimization_key_union, 'An OR reads the rows of a key for each of its sides, without duplicate rows.'},
	QueryOptimization{'Q203', 'Covered conditions.'},
	QueryOptimization{optimization_covered_conditions, 'A condition that the range of a key covers is not checked again.'},
	QueryOptimization{'Q204', 'Early stop of a scan.'},
	QueryOptimization{optimization_scan_stops_early, 'FETCH FIRST stops the read of a table when it has its rows.'},
	QueryOptimization{'Q205', 'Prefix of a string.'},
	QueryOptimization{optimization_like_prefix, 'LIKE reads only the rows in the range of a key that starts with the prefix of the pattern.'},
	QueryOptimization{optimization_starts_with_prefix, 'STARTS_WITH reads only the rows in the range of a key that starts with the prefix.'},
	QueryOptimization{'Q301', 'Hash join.'},
	QueryOptimization{optimization_hash_join, 'A join compares only the rows with the same hash value.'},
	QueryOptimization{'Q302', 'Index join.'},
	QueryOptimization{optimization_primary_key_join, 'A join finds the inner rows of each outer row by the PRIMARY KEY.'},
	QueryOptimization{optimization_index_join, 'A join finds the inner rows of each outer row by an index.'},
	QueryOptimization{'Q303', 'Filter before a join.'},
	QueryOptimization{optimization_filter_before_join, 'A condition of the WHERE that uses one table removes its rows before the join.'},
	QueryOptimization{optimization_where_join_condition, 'A condition of the WHERE that compares a column of each side is added to the join condition.'},
	QueryOptimization{'Q304', 'Early stop of a join.'},
	QueryOptimization{optimization_join_stops_early, 'FETCH FIRST stops a join when it has its rows.'},
	QueryOptimization{'Q305', 'Join order.'},
	QueryOptimization{optimization_join_order, 'An INNER JOIN reads the right side first when only that side has a key for the WHERE clause.'},
	QueryOptimization{optimization_join_order_rows, 'An INNER JOIN reads the right side first when it has fewer estimated rows.'},
	QueryOptimization{optimization_comma_join_order, 'A comma join reads first the table that has a key for the WHERE clause, then the tables that it finds by a key.'},
	QueryOptimization{'Q306', 'Join in the order of the sort keys.'},
	QueryOptimization{optimization_join_drive, 'A join with ORDER BY and FETCH FIRST reads the rows in the order of the sort keys, and stops when it has the rows.'},
	QueryOptimization{'Q401', 'Key order.'},
	QueryOptimization{optimization_primary_key_order, 'An ORDER BY uses the order of the PRIMARY KEY, without a sort.'},
	QueryOptimization{optimization_index_order, 'An ORDER BY uses the order of an index, without a sort.'},
	QueryOptimization{'Q402', 'Ends of a key.'},
	QueryOptimization{optimization_primary_key_ends, 'MIN and MAX of the first column of the PRIMARY KEY read only its first and last rows.'},
	QueryOptimization{optimization_index_ends, 'MIN and MAX of the first column of an index read only its first and last entries that are not NULL.'},
	QueryOptimization{'Q403', 'Count without rows.'},
	QueryOptimization{optimization_count_rows, 'COUNT(*) of a table counts its rows without reading them.'},
	QueryOptimization{'Q501', 'Kept plans.'},
	QueryOptimization{optimization_kept_plan, 'A query that runs again uses the plan that vsql kept.'},
]

const optimization_constant_number = 'Q101-01'
const optimization_constant_character_string = 'Q101-02'
const optimization_constant_binary_string = 'Q101-03'
const optimization_constant_datetime = 'Q101-04'
const optimization_constant_boolean = 'Q101-05'
const optimization_constant_cast = 'Q101-06'
const optimization_constant_json = 'Q101-07'
const optimization_constant_function = 'Q101-08'
const optimization_unused_columns = 'Q102-01'
const optimization_subquery_once = 'Q103-01'
const optimization_decorrelated_exists = 'Q103-02'
const optimization_in_hash = 'Q103-03'
const optimization_in_key_range = 'Q103-04'
const optimization_subquery_outer_cache = 'Q103-05'
const optimization_with_lookup = 'Q103-06'
const optimization_function_results = 'Q104-01'
const optimization_implicit_deterministic = 'Q104-02'
const optimization_primary_key_range = 'Q201-01'
const optimization_index_range = 'Q202-01'
const optimization_scan_instead_of_index = 'Q202-02'
const optimization_key_union = 'Q202-03'
const optimization_covered_conditions = 'Q203-01'
const optimization_scan_stops_early = 'Q204-01'
const optimization_like_prefix = 'Q205-01'
const optimization_starts_with_prefix = 'Q205-02'
const optimization_hash_join = 'Q301-01'
const optimization_primary_key_join = 'Q302-01'
const optimization_index_join = 'Q302-02'
const optimization_filter_before_join = 'Q303-01'
const optimization_where_join_condition = 'Q303-02'
const optimization_join_stops_early = 'Q304-01'
const optimization_join_order = 'Q305-01'
const optimization_join_order_rows = 'Q305-02'
const optimization_comma_join_order = 'Q305-03'
const optimization_join_drive = 'Q306-01'
const optimization_primary_key_order = 'Q401-01'
const optimization_index_order = 'Q401-02'
const optimization_primary_key_ends = 'Q402-01'
const optimization_index_ends = 'Q402-02'
const optimization_count_rows = 'Q403-01'
const optimization_kept_plan = 'Q501-01'

// prefix_optimizations are the codes that KeyCondition.prefix can have.
const prefix_optimizations = [optimization_like_prefix, optimization_starts_with_prefix]

// add_optimization adds the code of an optimization to operation i of the
// plan. EXPLAIN shows it on each step of that operation (see Plan.add_steps).
// The planner adds a code with this function only when the operation itself
// does not show the optimization. Most codes come from the operation (see
// operation_optimizations).
fn (mut p Plan) add_optimization(i int, code string) {
	mut codes := p.optimizations[i] or { []string{} }
	if code !in codes {
		codes << code
	}
	p.optimizations[i] = codes
}

// operation_optimizations are the codes of the optimizations that the fields of
// operation show. A hash join has its own codes (see operation_steps).
fn operation_optimizations(operation PlanOperation) []string {
	mut codes := []string{}
	match operation {
		KeyUnionOperation {
			codes << optimization_key_union
			// Each key has the code of its range, one time.
			for key in operation.keys {
				code := if key.index != none {
					optimization_index_range
				} else {
					optimization_primary_key_range
				}
				if code !in codes {
					codes << code
				}
			}
			for code in prefix_optimizations {
				if operation.keys.any(it.conditions.any(it.prefix == code)) {
					codes << code
				}
			}
		}
		KeyOperation {
			if operation.conditions.len > 0 {
				codes << if operation.index != none {
					optimization_index_range
				} else {
					optimization_primary_key_range
				}
			}
			if true in operation.covered {
				codes << optimization_covered_conditions
			}
			if operation.ends {
				codes << if operation.index != none {
					optimization_index_ends
				} else {
					optimization_primary_key_ends
				}
			}
			if operation.conditions.any(it.subquery) {
				codes << optimization_in_key_range
			}
			for code in prefix_optimizations {
				if operation.conditions.any(it.prefix == code) {
					codes << code
				}
			}
		}
		WhereOperation {
			for compiled in operation.compiled {
				compiled.add_optimizations(mut codes)
			}
		}
		TableOperation {
			if operation.count_only {
				codes << optimization_count_rows
			}
		}
		ExprOperation {
			if true in operation.unused {
				codes << optimization_unused_columns
			}
		}
		JoinOperation {
			if operation.outer_is_right && operation.join_type == .inner {
				codes << if operation.fewer_rows_first {
					optimization_join_order_rows
				} else {
					optimization_join_order
				}
			}
			if operation.drive != none {
				codes << optimization_join_drive
			}
			if lookup := operation.lookup {
				codes << if lookup.index != none {
					optimization_index_join
				} else {
					optimization_primary_key_join
				}
			}
		}
		else {}
	}

	return codes
}

// add_optimizations adds the codes of the optimizations of the compiled
// expression e, and of the expressions in it, to codes. An expression has
// these optimizations:
//
// - It is a constant expression that vsql calculated one time (see fold and
//   constant_optimization).
// - It has a subquery that vsql evaluates one time for each statement (see
//   SubqueryPlan.query).
// - It is an EXISTS that vsql decorrelated (see DecorrelatedExists).
// - It is an IN subquery that has a hash table (see InHash).
// - It has a correlated subquery that vsql evaluates one time for each value of
//   its outer references (see OuterCache).
// - It has a subquery that finds the rows of a WITH result in a hash table (see
//   WithLookup).
// - It is a call of a function that keeps its results (see FunctionResults).
// - It is a call of a function that vsql treats as DETERMINISTIC (see
//   SqlFunction.compile_implicit).
fn (e &BoundExpr) add_optimizations(mut codes []string) {
	mut code := ''
	mut with_lookup := false
	if e.op == fold_op {
		code = constant_optimization(e.args[0])
	} else if e.data is DecorrelatedExistsData {
		code = optimization_decorrelated_exists
	} else if plan := bound_subquery_plan(e.data) {
		if plan.query != unsafe { nil } {
			code = optimization_subquery_once
		} else if !isnil(plan.outer) {
			code = optimization_subquery_outer_cache
		}
		with_lookup = plan.plan.has_with_lookup()
	}
	if code != '' && code !in codes {
		codes << code
	}
	if with_lookup && optimization_with_lookup !in codes {
		codes << optimization_with_lookup
	}
	if e.data is InData && e.data.hash != unsafe { nil } && optimization_in_hash !in codes {
		codes << optimization_in_hash
	}
	if e.data is RoutineData && e.data.keeps_results && e.op != fold_op
		&& optimization_function_results !in codes {
		codes << optimization_function_results
	}
	if e.data is RoutineData && e.data.is_implicit && e.op != fold_op
		&& optimization_implicit_deterministic !in codes {
		codes << optimization_implicit_deterministic
	}

	// The expression that a fold has as its argument is calculated one time.
	// Thus, it does not show its own optimizations.
	if e.op == fold_op {
		return
	}
	for arg in e.args {
		arg.add_optimizations(mut codes)
	}
}

// constant_optimization is the code of the constant expression e, which vsql
// calculated one time (see fold). A CAST has its own code, and so does a call
// of a function that is not built-in (see RoutineData.is_external). Each other
// expression has the code of the type of its value.
fn constant_optimization(e BoundExpr) string {
	if e.eval_fn == eval_cast {
		return optimization_constant_cast
	}
	if e.data is RoutineData && e.data.is_external {
		return optimization_constant_function
	}

	return match e.typ.typ {
		.is_smallint, .is_integer, .is_bigint, .is_real, .is_double_precision, .is_decimal,
		.is_numeric, .is_decfloat {
			optimization_constant_number
		}
		.is_character, .is_varchar, .is_clob {
			optimization_constant_character_string
		}
		.is_binary, .is_varbinary, .is_blob {
			optimization_constant_binary_string
		}
		.is_date, .is_time_without_time_zone, .is_time_with_time_zone,
		.is_timestamp_without_time_zone, .is_timestamp_with_time_zone, .is_interval_year_month,
		.is_interval_day_time {
			optimization_constant_datetime
		}
		.is_boolean {
			optimization_constant_boolean
		}
		.is_json {
			optimization_constant_json
		}
	}
}

// bound_subquery_plan is the plan of the subquery of a predicate or scalar
// subquery, or none for a different expression.
fn bound_subquery_plan(data BoundData) ?&SubqueryPlan {
	return match data {
		ScalarSubqueryData { data.plan }
		ExistsData { data.plan }
		UniqueData { data.plan }
		MatchData { data.plan }
		QuantifiedComparisonData { data.plan }
		InData { data.plan }
		else { none }
	}
}

// optimizations_rows are the rows of VSQL.OPTIMIZATIONS for conn. IS_ENABLED
// is YES or NO for an optimization (see SET OPTIMIZATIONS), and NULL for a
// group.
fn (conn &Connection) optimizations_rows() [][]Value {
	mut rows := [][]Value{}
	for optimization in query_optimizations {
		enabled := if optimization.code.contains('-') {
			yes_or_no(conn.optimization_enabled(optimization.code))
		} else {
			new_null_value(.is_varchar)
		}
		rows << [new_varchar_value(optimization.code), new_varchar_value(optimization.description),
			enabled]
	}

	return rows
}
