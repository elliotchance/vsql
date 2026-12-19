module vsql

// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>
//
// This file contains OVERLAPS, which is true if two periods of time overlap.

// OverlapsPredicate is "(D1, E1) OVERLAPS (D2, E2)". Each period is a start and
// an end, in either order, or a start and an interval, which ends at the start
// plus the interval.
struct OverlapsPredicate {
	left  RowValueConstructorPredicand
	right RowValueConstructorPredicand
}

fn (e OverlapsPredicate) pstr(params map[string]Value) string {
	return '${e.left.pstr(params)} OVERLAPS ${e.right.pstr(params)}'
}

fn (e OverlapsPredicate) compile(mut c Compiler) !BoundExpr {
	// A dynamic parameter has the type of the field in the same position of the
	// other row value predicand. Every field is a datetime (see below), so that
	// is the type of the other start or end of a period.
	//
	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxiv
	// A local, because -autofree leaks the array when the call fails (vlang/v#34160).
	left_fields := e.left.compile_fields(mut c)!
	right_fields := e.right.compile_fields(mut c)!
	mut rows := [left_fields, right_fields]
	c.set_row_types(mut rows)

	// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, Syntax Rules, 1
	for i in 0 .. rows.len {
		if rows[i].len != 2 {
			return sqlstate_42601('OVERLAPS needs a row of degree 2, not ${rows[i].len}')
		}
	}

	// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, Syntax Rules, 2, 3
	// and 3.a: each field is a datetime, but the second field can be an
	// interval that vsql can add to the first field. All of the fields must be
	// comparable. A dynamic parameter with the value NULL is permitted, as for
	// a comparison (see check_comparison).
	left, right := unsafe { &rows[0][0] }, unsafe { &rows[1][0] }
	for field in [left, right] {
		if !field.null_parameter && !field.typ.typ.is_datetime() {
			return sqlstate_42804('in OVERLAPS', 'DATE, TIME or TIMESTAMP', field.typ.str())
		}
	}
	mut pairs := [[left, right]]
	for i in 0 .. rows.len {
		start, end := unsafe { &rows[i][0] }, unsafe { &rows[i][1] }
		if end.typ.typ.is_interval() {
			datetime_plus_interval_type(start.typ, end.typ) or {
				return sqlstate_42804('in OVERLAPS', 'an interval that can be added to ${start.typ}',
					end.typ.str())
			}
		} else if !end.null_parameter && !end.typ.typ.is_datetime() {
			return sqlstate_42804('in OVERLAPS', 'DATE, TIME, TIMESTAMP or INTERVAL',
				end.typ.str())
		} else {
			pairs << [start, end]
		}
	}
	for pair in pairs {
		c.check_comparison(pair[0].typ, pair[1].typ, pair[0].null_parameter
			|| pair[1].null_parameter, false)!
	}

	// The args are the two fields of the left row, then the right row.
	args := flatten(mut rows)
	return bound_expr('OVERLAPS', new_type('BOOLEAN', 0, 0), args, NoData{}, eval_overlaps)
}

fn eval_overlaps(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	mut left := run_fields(mut conn, e.args[..2], data, params)!
	mut right := run_fields(mut conn, e.args[2..], data, params)!
	overlaps_end(mut left)!
	overlaps_end(mut right)!

	// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, General
	// Rules, 1: a row that is the null value (each field is NULL) makes
	// the result Unknown.
	if (left[0].is_null && left[1].is_null) || (right[0].is_null && right[1].is_null) {
		return new_unknown_value()
	}

	// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, General
	// Rules, 2 to 6: vsql puts each period in order. A NULL start
	// becomes the end.
	order_period(conn, mut left)!
	order_period(conn, mut right)!

	// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, General
	// Rules, 7:
	//
	//   ( S1 > S2 AND NOT ( S1 >= T2 AND T1 >= T2 ) )
	//   OR ( S2 > S1 AND NOT ( S2 >= T1 AND T2 >= T1 ) )
	//   OR ( S1 = S2 AND ( T1 <> T2 OR T1 = T2 ) )
	//
	// Periods that share only an endpoint do not overlap, but a period
	// that is one point at the start of the other period overlaps it.
	a := truth_and(overlaps_truth(conn, .greater_than, left[0], right[0])!, truth_not(truth_and(overlaps_truth(conn,
		.greater_than_or_equal, left[0], right[1])!, overlaps_truth(conn, .greater_than_or_equal,
		left[1], right[1])!)))
	b := truth_and(overlaps_truth(conn, .greater_than, right[0], left[0])!, truth_not(truth_and(overlaps_truth(conn,
		.greater_than_or_equal, right[0], left[1])!, overlaps_truth(conn, .greater_than_or_equal,
		right[1], left[1])!)))
	d := truth_and(overlaps_truth(conn, .equal, left[0], right[0])!, truth_or(overlaps_truth(conn,
		.not_equal, left[1], right[1])!, overlaps_truth(conn, .equal, left[1], right[1])!))

	return truth_or(truth_or(a, b), d).value()
}

// overlaps_end makes row the row (D, E) of a period, where E is D + I when the
// second field is an interval I (and NULL if either is NULL).
//
// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, General Rules, 3.b and 5.b
fn overlaps_end(mut row []Value) ! {
	if !row[1].typ.typ.is_interval() {
		return
	}

	typ := datetime_plus_interval_type(row[0].typ, row[1].typ) or { row[0].typ }
	end := if row[0].is_null || row[1].is_null {
		Value{
			typ:     typ
			is_null: true
		}
	} else {
		datetime_plus_interval(row[0], row[1], false, typ)!
	}
	// -autofree does not free the old element of an array that is assigned.
	$if autofree {
		unsafe { row[1].free() }
	}
	row[1] = end
}

// order_period puts the start and end of a period given as (D, E) in order. If
// D is NULL or E < D, they are swapped.
//
// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, General Rules, 4 and 6
fn order_period(conn &Connection, mut period []Value) ! {
	if period[0].is_null || overlaps_truth(conn, .less_than, period[1], period[0])! == .is_true {
		// It moves the values, because -autofree does not free the old element
		// that an assignment replaces.
		period.reverse_in_place()
	}
}

// overlaps_truth is the result of "X <op> Y".
fn overlaps_truth(conn &Connection, op ComparisonOperator, x Value, y Value) !Truth {
	return op.truth(compare(conn, x, y)!)
}

// overlaps_predicate_part_2 is the rest of an <overlaps predicate>, which is
// flagged with F053.
//
// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, Conformance Rules, 1
fn (mut p Parser) overlaps_predicate_part_2(left RowValueConstructorPredicand) !OverlapsPredicate {
	p.expect(token_overlaps)!
	p.flag('F053')

	right_operand := p.operand()!
	right := p.row_value_predicand(right_operand)!
	return OverlapsPredicate{
		left:  left
		right: right
	}
}
