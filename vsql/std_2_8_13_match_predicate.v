module vsql

// ISO/IEC 9075-2:2023, 8.13, <match predicate>
//
// This file contains MATCH, which is true if a row matches a row of a subquery.

// MatchPredicate is "x MATCH [UNIQUE] [SIMPLE | PARTIAL | FULL] (SELECT ...)".
// The match_type is always set (SIMPLE when the SQL does not have one). It is
// never UNKNOWN.
struct MatchPredicate {
	expr       RowValueConstructorPredicand
	unique     bool
	match_type string // SIMPLE, PARTIAL or FULL
	subquery   Subquery
}

fn (mut p Parser) new_match_predicate(unique bool, match_type string, subquery TablePrimary) MatchPredicate {
	return MatchPredicate{
		unique:     unique
		match_type: match_type
		subquery:   p.new_subquery(subquery.body as QueryExpression)
	}
}

fn (e MatchPredicate) pstr(params map[string]Value) string {
	unique := if e.unique { ' UNIQUE' } else { '' }

	return '${e.expr.pstr(params)} MATCH${unique} ${e.match_type} ${e.subquery.pstr(params)}'
}

// The row and the rows of the subquery must be comparable, and are compared
// like the operands of an equality operation (see plan_compared_subquery).
//
// ISO/IEC 9075-2:2023, 8.13, <match predicate>, Syntax Rules, 1 and 2
fn (e MatchPredicate) compile(mut c Compiler) !BoundExpr {
	mut compiled_expr := e.expr.compile_fields(mut c)!
	plan := plan_compared_subquery(mut c, e.subquery, mut compiled_expr, true)!

	// The args are the fields of the expression. The op is empty, because it
	// has a subquery. A local and assignments, and not a struct update of the
	// call. -autofree frees the result of the call after a struct update copies
	// its fields.
	mut bound := bound_expr('', new_type('BOOLEAN', 0, 0), compiled_expr, MatchData{e.unique, e.match_type, box_subquery_plan(plan)},
		eval_match)
	unsafe {
		bound.contains_agg = compiled_expr.any(it.contains_agg) || plan.contains_agg
	}
	return bound
}

// MatchData is the BoundData of MATCH.
struct MatchData {
	unique     bool
	match_type string
	plan       &SubqueryPlan
}

fn eval_match(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as MatchData)
	expr := run_fields(mut conn, e.args, data, params)!
	rows := subquery_rows(mut conn, d.plan, data)!

	return new_boolean_value(is_match(conn, expr, d.unique, d.match_type, rows)!)
}

// is_match is the result of the match predicate for the row expr (a value that
// is not a row is a row with one field):
//
// - With SIMPLE, a row with a NULL always matches.
// - A row that is all NULL always matches.
// - Otherwise, it matches if one of the rows (or exactly one, for UNIQUE) has
//   the same values. PARTIAL does not compare the NULLs, and FULL never
//   matches a row with some (but not all) NULLs.
//
// ISO/IEC 9075-2:2023, 8.13, <match predicate>, General Rules, 1, 2, 3 and 4
fn is_match(conn &Connection, expr []Value, unique bool, match_type string, rows [][]Value) !bool {
	nulls := expr.filter(it.is_null).len
	if nulls == expr.len || (nulls > 0 && match_type == 'SIMPLE') {
		return true
	}
	if nulls > 0 && match_type == 'FULL' {
		return false
	}

	mut matches := 0
	for row in rows {
		if is_partial_match(conn, expr, row)! {
			matches++
		}
	}

	return if unique { matches == 1 } else { matches > 0 }
}

// is_partial_match is true if each value of expr that is not NULL is equal to
// the value in the same position of row.
fn is_partial_match(conn &Connection, expr []Value, row []Value) !bool {
	for i, value in expr {
		if !value.is_null && compare(conn, value, row[i])! != .is_equal {
			return false
		}
	}

	return true
}

// match_predicate_part_2 is the remaining part of a <match predicate>, which is
// flagged with F741. Without a match type, it is SIMPLE.
//
// ISO/IEC 9075-2:2023, 8.13, <match predicate>, Conformance Rules, 1
fn (mut p Parser) match_predicate_part_2(left RowValueConstructorPredicand) !MatchPredicate {
	p.flag('F741')
	p.expect(token_match)!
	unique := p.accept(token_unique)
	match_type := p.match_type() or { 'SIMPLE' }

	subquery := p.table_subquery()!
	// Set in place, because -autofree does not free the call result of a struct
	// update.
	mut predicate := p.new_match_predicate(unique, match_type, subquery)
	unsafe {
		predicate.expr = left
	}

	return predicate
}

// match_type is a <match type>, or none if the SQL does not have one.
fn (mut p Parser) match_type() ?string {
	name := match p.peek() {
		token_full { 'FULL' }
		token_partial { 'PARTIAL' }
		token_simple { 'SIMPLE' }
		else { return none }
	}
	p.pos++

	return name
}
