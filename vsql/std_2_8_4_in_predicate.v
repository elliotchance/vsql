module vsql

// ISO/IEC 9075-2:2023, 8.4, <in predicate>
//
// This file contains IN.

// InPredicate is "x IN (a, b, ...)" or, with a subquery, "x IN (SELECT ...)".
struct InPredicate {
	not      bool
	expr     RowValueConstructorPredicand
	values   []RowValueConstructorPredicand
	subquery ?Subquery
}

fn (e InPredicate) pstr(params map[string]Value) string {
	mut values := ''
	if subquery := e.subquery {
		values = subquery.pstr(params)
	} else {
		mut list := []string{}
		for value in e.values {
			list << value.pstr(params)
		}
		values = '(${list.join(', ')})'
	}

	return '${e.expr.pstr(params)} ' + if e.not {
		'NOT '
	} else {
		''
	} + 'IN ${values}'
}

fn (e InPredicate) compile(mut c Compiler) !BoundExpr {
	mut rows := [e.expr.compile_fields(mut c)!]
	for value in e.values {
		rows << value.compile_fields(mut c)!
	}

	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxiii
	rows = c.with_row_types(rows)
	mut compiled_expr := rows[0]
	mut contains_agg := compiled_expr.any(it.contains_agg)
	compiled_values := rows[1..]
	for compiled in compiled_values {
		c.check_row_comparison(compiled_expr.map(it.typ), compiled.map(it.typ), null_parameters(compiled_expr,
			compiled), true)!
		contains_agg = contains_agg || compiled.any(it.contains_agg)
	}

	mut plan := ?SubqueryPlan(none)
	if subquery := e.subquery {
		subquery_plan := plan_compared_subquery(mut c, subquery, mut compiled_expr, true)!
		contains_agg = contains_agg || subquery_plan.contains_agg
		plan = subquery_plan
	}

	// The args are the fields of the expression, then the fields of each
	// value. The op is empty for a subquery.
	mut args := compiled_expr.clone()
	for compiled in compiled_values {
		args << compiled
	}
	not := if e.not { 'NOT ' } else { '' }
	op := if plan == none { '${not}IN ${compiled_values.len}' } else { '' }
	return BoundExpr{
		...bound_expr(op, new_type('BOOLEAN', 0, 0), args, InData{e.not, plan, compiled_expr.len},
			eval_in)
		contains_agg: contains_agg
	}
}

// InData is the BoundData of IN. fields is the degree of the expression
// (and of each value).
struct InData {
	not    bool
	plan   ?SubqueryPlan
	fields int
}

fn eval_in(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := e.data as InData
	expr := run_fields(mut conn, e.args[..d.fields], data, params)!

	// ISO/IEC 9075-2:2023, 8.4, <in predicate>, Syntax Rules, 2, 4 and
	// 5:
	//
	//   RVC IN (A, B, C) is RVC = ANY (VALUES A, B, C)
	//   RVC NOT IN IPV is NOT (RVC IN IPV)
	//   RVC IN IPV is RVC = ANY IPV
	//
	// So the result is TRUE if any value (or row) is equal, FALSE if
	// every one is not equal (or there are none) and otherwise UNKNOWN.
	//
	// The values are comparable (see check_row_comparison). Thus, it
	// stops at the first value that is equal, and does not evaluate the
	// remaining values of the list.
	mut result := Truth.is_false
	if subquery_plan := d.plan {
		result = quantified_comparison(conn, expr, .equal, false, subquery_rows(mut conn,
			subquery_plan, data)!)!
	}
	for i := d.fields; i < e.args.len; i += d.fields {
		if result == .is_true {
			break
		}

		row := run_fields(mut conn, e.args[i..i + d.fields], data, params)!
		result = truth_or(result, ComparisonOperator.equal.row_truth(compare_rows(conn,
			expr, row)!))
	}
	if d.not {
		result = truth_not(result)
	}

	return result.value()
}

// in_predicate_part_2 is the remaining part of an <in predicate>: a subquery,
// or a list of values in parentheses. A value that is not a
// <value specification> needs F561.
//
// ISO/IEC 9075-2:2023, 8.4, <in predicate>, Conformance Rules, 1
fn (mut p Parser) in_predicate_part_2(left RowValueConstructorPredicand) !InPredicate {
	not := p.accept(token_not)
	p.expect(token_in)!
	if p.at_subquery(0) {
		mark := p.mark()
		if subquery := p.table_subquery() {
			return InPredicate{
				expr:     left
				not:      not
				subquery: new_subquery(subquery.body as QueryExpression)
			}
		} else {
			if err !is ParseUnhandled {
				return err
			}
		}
		p.reset(mark)
	}

	p.expect(token_operator_left_paren)!
	mut values := []RowValueConstructorPredicand{}
	values << p.row_value_predicand(p.operand()!)!
	for p.accept(token_operator_comma) {
		values << p.row_value_predicand(p.operand()!)!
	}
	p.expect(token_operator_right_paren)!
	if !all_value_specifications(values) {
		p.flag('F561')
	}

	return InPredicate{
		expr:   left
		not:    not
		values: values
	}
}
