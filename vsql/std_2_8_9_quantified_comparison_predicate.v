module vsql

// ISO/IEC 9075-2:2023, 8.9, <quantified comparison predicate>
//
// This file contains the quantified comparisons, which compare a value with
// ANY, SOME or ALL of the rows of a subquery.

// QuantifiedComparisonPredicate is "x <op> ALL (SELECT ...)", or SOME (or ANY)
// when all is false.
struct QuantifiedComparisonPredicate {
	expr     RowValueConstructorPredicand
	op       ComparisonOperator
	all      bool
	subquery Subquery
}

fn (e QuantifiedComparisonPredicate) pstr(params map[string]Value) string {
	quantifier := if e.all { 'ALL' } else { 'SOME' }

	return '${e.expr.pstr(params)} ${e.op} ${quantifier} ${e.subquery.pstr(params)}'
}

// plan_compared_subquery plans a subquery whose rows are compared with expr,
// which is a row or a single value (see compile_fields).
fn plan_compared_subquery(mut c Compiler, subquery Subquery, mut expr []BoundExpr, equality bool) !SubqueryPlan {
	plan := subquery.plan_row(mut c, expr.len)!

	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxii and 5.a.xxiii
	// Locals, because -autofree does not free a call result that is an
	// argument.
	// -autofree thinks that the columns are a part of the plan, so the
	// defer frees them.
	mut columns := plan.plan.columns()
	defer {
		unsafe { columns.free() }
	}
	column_types := columns.types()
	c.set_field_types(mut expr, column_types)
	mut expr_types := []Type{cap: expr.len}
	for i in 0 .. expr.len {
		expr_types << expr[i].typ
	}
	nulls := null_parameters(expr, [])
	c.check_row_comparison(expr_types, column_types, nulls, equality)!

	return plan
}

fn (e QuantifiedComparisonPredicate) compile(mut c Compiler) !BoundExpr {
	mut compiled_expr := e.expr.compile_fields(mut c)!
	plan := plan_compared_subquery(mut c, e.subquery, mut compiled_expr, e.op in [
		.equal,
		.not_equal,
	])!
	mut types := compiled_expr.map(it.typ)
	// -autofree thinks that the columns are a part of the plan, so the
	// defer frees them.
	mut columns := plan.plan.columns()
	defer {
		unsafe { columns.free() }
	}
	// -autofree does not free a local that is only an argument.
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { types.free() }
			}
		}
	}
	for i in 0 .. columns.len {
		types << columns[i].typ
	}
	e.op.check_ordering_operands(mut c.conn, types)!

	// The args are the fields of the expression. The op is empty, because it
	// has a subquery.
	return BoundExpr{
		...bound_expr('', new_type('BOOLEAN', 0, 0), compiled_expr, QuantifiedComparisonData{e.op, e.all, box_subquery_plan(plan)},
			eval_quantified_comparison)
		contains_agg: compiled_expr.any(it.contains_agg) || plan.contains_agg
	}
}

// QuantifiedComparisonData is the BoundData of a quantified comparison.
struct QuantifiedComparisonData {
	op   ComparisonOperator
	all  bool
	plan &SubqueryPlan
}

fn eval_quantified_comparison(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as QuantifiedComparisonData)
	expr := run_fields(mut conn, e.args, data, params)!
	rows := subquery_rows(mut conn, d.plan, data)!

	return quantified_comparison(conn, expr, d.op, d.all, rows)!.value()
}

// quantified_comparison compares expr with each of the rows (which are single
// values if expr is not a row), until one row decides the result. The values
// are comparable (see check_row_comparison), so the result does not depend on
// their order.
//
// ISO/IEC 9075-2:2023, 8.9, <quantified comparison predicate>, General
// Rules, 2
fn quantified_comparison(conn &Connection, expr []Value, op ComparisonOperator, all bool, rows [][]Value) !Truth {
	// a) and d): An empty table is TRUE for ALL and FALSE for SOME.
	mut result := if all { Truth.is_true } else { Truth.is_false }
	for row in rows {
		truth := op.row_truth(compare_rows(conn, expr, row)!)

		// b) ALL is FALSE if one comparison is FALSE, and c) SOME is TRUE if
		// one comparison is TRUE. e) Otherwise, it is UNKNOWN.
		result = if all { truth_and(result, truth) } else { truth_or(result, truth) }
		if result == if all { Truth.is_false } else { Truth.is_true } {
			break
		}
	}

	return result
}
