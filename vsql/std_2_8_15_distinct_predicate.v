module vsql

// ISO/IEC 9075-2:2023, 8.15, <distinct predicate>
//
// This file contains IS DISTINCT FROM, which compares two rows, with NULL equal
// to NULL.

// DistinctPredicate for "IS DISTINCT FROM" and "IS NOT DISTINCT FROM". Either
// side can be a row.
struct DistinctPredicate {
	left  RowValueConstructorPredicand
	right RowValueConstructorPredicand
	not   bool
}

// DistinctPredicatePart2 is the "IS [ NOT ] DISTINCT FROM <row value
// predicand>" of a <distinct predicate>.
struct DistinctPredicatePart2 {
	right RowValueConstructorPredicand
	not   bool
}

fn (e DistinctPredicate) pstr(params map[string]Value) string {
	if e.not {
		return '${e.left.pstr(params)} IS NOT DISTINCT FROM ${e.right.pstr(params)}'
	}

	return '${e.left.pstr(params)} IS DISTINCT FROM ${e.right.pstr(params)}'
}

fn (e DistinctPredicate) compile(mut c Compiler) !BoundExpr {
	// ISO/IEC 9075-2:2023, 8.15, <distinct predicate>, Syntax Rules, 1-3:
	// both sides have the same degree and their respective fields are
	// comparable. Each field is an operand of an equality operation (Syntax
	// Rules, 5), which is the same check as for a comparison.
	//
	// So a dynamic parameter has the type of the field in the same position of
	// the other side, as it does in a comparison.
	//
	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxi
	// A local, because -autofree leaks the array when the call fails (vlang/v#34160).
	left_fields := e.left.compile_fields(mut c)!
	right_fields := e.right.compile_fields(mut c)!
	mut rows := [left_fields, right_fields]
	c.set_row_types(mut rows)
	c.check_expr_comparison(rows[0], rows[1], true)!

	// The args are the fields of the left side, then the right side.
	args := flatten(mut rows)
	not := if e.not { 'NOT ' } else { '' }
	// A local, because -autofree does not free a string that is an
	// argument (bound_expr copies it).
	bound_op := 'IS ${not}DISTINCT FROM'
	return bound_expr(bound_op, new_type('BOOLEAN', 0, 0), args, DistinctData{e.not},
		eval_distinct)
}

// DistinctData is the BoundData of IS [ NOT ] DISTINCT FROM.
struct DistinctData {
	not bool
}

fn eval_distinct(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	n := e.args.len / 2
	x := run_fields(mut conn, e.args[..n], data, params)!
	y := run_fields(mut conn, e.args[n..], data, params)!

	// ISO/IEC 9075-2:2023, 8.15, <distinct predicate>, General Rules,
	// 1.c.iv: rows are distinct if one pair of their fields is
	// distinct. A value that is not a row is the same as a row with one
	// field. vsql compares all of the pairs, so fields that vsql cannot
	// compare are always an error.
	mut distinct := false
	for i, value in x {
		if values_are_distinct(conn, value, y[i])! {
			distinct = true
		}
	}

	// ISO/IEC 9075-2:2023, 8.15, <distinct predicate>, Syntax Rules,
	// 6: IS NOT DISTINCT FROM is NOT (X IS DISTINCT FROM Y). So the
	// result is never Unknown.
	return new_boolean_value(distinct != (e.data as DistinctData).not)
}

// values_are_distinct is true if two values (that are not rows) are distinct.
fn values_are_distinct(conn &Connection, x Value, y Value) !bool {
	// ISO/IEC 9075-2:2023, 8.15, <distinct predicate>, General Rules, 1.a
	// and 1.b: two NULLs are not distinct, and a NULL is distinct from all
	// values that are not NULL.
	if x.is_null || y.is_null {
		return x.is_null != y.is_null
	}

	// ISO/IEC 9075-2:2023, 8.15, <distinct predicate>, General Rules, 1.c.i:
	// otherwise they are distinct when they are not equal (see compare).
	// User-defined, reference, array and multiset types (1.c.ii, 1.c.iii, 1.c.v
	// and 1.c.vi) are not supported.
	return compare(conn, x, y)! != .is_equal
}

// distinct_predicate_part_2 is the rest of a <distinct predicate>, which is
// flagged with T151 (and T152 for IS NOT DISTINCT FROM).
//
// ISO/IEC 9075-2:2023, 8.15, <distinct predicate>, Conformance Rules, 1 and 2
fn (mut p Parser) distinct_predicate_part_2(left RowValueConstructorPredicand) !DistinctPredicate {
	p.flag('T151')
	p.expect(token_is)!
	not := p.accept(token_not)
	if not {
		p.flag('T152')
	}
	p.expect(token_distinct)!
	p.expect(token_from)!

	right_operand := p.operand()!
	right := p.row_value_predicand(right_operand)!
	return DistinctPredicate{left, right, not}
}
