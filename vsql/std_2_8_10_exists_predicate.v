module vsql

// ISO/IEC 9075-2:2023, 8.10, <exists predicate>
//
// This file contains EXISTS, which is true if a subquery has a row.

// ExistsPredicate is "EXISTS (SELECT ...)". It is never UNKNOWN.
struct ExistsPredicate {
	subquery Subquery
}

fn (e ExistsPredicate) pstr(params map[string]Value) string {
	return 'EXISTS ${e.subquery.pstr(params)}'
}

fn (e ExistsPredicate) compile(mut c Compiler) !BoundExpr {
	// The subquery can have any number of columns, which is Feature T501,
	// "Enhanced EXISTS predicate" (ISO/IEC 9075-2:2023, 8.10,
	// <exists predicate>, Conformance Rules, 1).
	plan := e.subquery.plan(mut c)!
	if decorrelated := e.decorrelate(mut c, plan) {
		return decorrelated
	} else {
		drop_error(err)
	}

	// The op is empty, because it has a subquery.
	return BoundExpr{
		eval_fn:      eval_exists
		data:         ExistsData{box_subquery_plan(plan)}
		typ:          new_type('BOOLEAN', 0, 0)
		contains_agg: plan.contains_agg
	}
}

// ExistsData is the BoundData of EXISTS.
struct ExistsData {
	plan &SubqueryPlan
}

fn eval_exists(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	// ISO/IEC 9075-2:2023, 8.10, <exists predicate>, General Rules, 2
	d := &(e.data as ExistsData)
	return new_boolean_value(subquery_has_rows(mut conn, d.plan, data)!)
}

// exists_predicate is an <exists predicate> (see flag_exists).
fn (mut p Parser) exists_predicate() !ExistsPredicate {
	p.expect(token_exists)!
	subquery := p.table_subquery()!
	query := subquery.body as QueryExpression
	p.flag_exists(query)

	return ExistsPredicate{p.new_subquery(query)}
}
