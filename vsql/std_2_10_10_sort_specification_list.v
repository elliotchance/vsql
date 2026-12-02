module vsql

// ISO/IEC 9075-2:2023, 10.10, <sort specification list>
//
// This file contains the sort keys of ORDER BY, which give the order of the
// rows.

struct SortSpecification {
	expr   ValueExpression
	is_asc bool
	// nulls_first is true when null values are before every other value (NULLS
	// FIRST), whichever direction the sort is in.
	nulls_first bool
}

// new_sort_specification is a sort specification with an optional <null
// ordering> (true for NULLS FIRST). Without one, null values are less than every
// other value, so they're first for ASC and last for DESC.
//
// ISO/IEC 9075-2:2023, 10.10, <sort specification list>, Syntax Rules, 3
fn new_sort_specification(expr ValueExpression, is_asc bool, nulls_first ?bool) SortSpecification {
	return SortSpecification{expr, is_asc, nulls_first or { is_asc }}
}

// pstr only has the <null ordering> when it isn't the default, so the text of
// an aggregate function is the same with or without NULLS FIRST for ASC (or
// NULLS LAST for DESC), and it's different for a different order.
fn (e SortSpecification) pstr(params map[string]Value) string {
	direction := if e.is_asc { 'ASC' } else { 'DESC' }
	if e.nulls_first == e.is_asc {
		return '${e.expr.pstr(params)} ${direction}'
	}

	nulls := if e.nulls_first { 'FIRST' } else { 'LAST' }

	return '${e.expr.pstr(params)} ${direction} NULLS ${nulls}'
}

// sort_specification_list is a <sort specification list>. What each <sort key>
// contains is flagged (see flag_sort_key).
fn (mut p Parser) sort_specification_list() ![]SortSpecification {
	mut list := []SortSpecification{}
	list << p.sort_specification(true)!
	for p.accept(token_operator_comma) {
		list << p.sort_specification(true)!
	}

	return list
}

// sort_specification is a <sort specification>. A <null ordering> is flagged
// with T611. Unless is_sort_key, it's a <within group specification>, whose
// value isn't a sort key that's flagged.
//
// ISO/IEC 9075-2:2023, 10.10, <sort specification list>, Conformance Rules, 1
fn (mut p Parser) sort_specification(is_sort_key bool) !SortSpecification {
	if is_sort_key {
		p.start_sort_key()
	}
	key := p.value_expression()!
	if is_sort_key {
		p.flag_sort_key()
	}
	mut is_asc := true
	if p.accept(token_desc) {
		is_asc = false
	} else {
		p.accept(token_asc)
	}
	if !p.accept(token_nulls) {
		return new_sort_specification(key, is_asc, none)
	}
	p.flag('T611')
	if p.accept(token_first) {
		return new_sort_specification(key, is_asc, true)
	}
	p.expect(token_last)!

	return new_sort_specification(key, is_asc, false)
}
