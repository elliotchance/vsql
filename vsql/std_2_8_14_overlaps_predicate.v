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

fn (e OverlapsPredicate) compile(mut c Compiler) !CompileResult {
	// A dynamic parameter has the type of the field in the same position of the
	// other row value predicand. Every field is a datetime (see below), so that
	// is the type of the other start or end of a period.
	//
	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxiv
	typed := c.with_row_types([e.left.compile_fields(mut c)!, e.right.compile_fields(mut c)!])
	compiled_left := typed[0]
	compiled_right := typed[1]
	rows := [compiled_left, compiled_right]

	// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, Syntax Rules, 1
	for compiled in rows {
		if compiled.len != 2 {
			return sqlstate_42601('OVERLAPS needs a row of degree 2, not ${compiled.len}')
		}
	}

	// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, Syntax Rules, 2, 3
	// and 3.a: each field is a datetime, but the second field can be an
	// interval that vsql can add to the first field. All of the fields must be
	// comparable. A dynamic parameter with the value NULL is permitted, as for
	// a comparison (see check_comparison).
	for field in [compiled_left[0], compiled_right[0]] {
		if !field.null_parameter && !field.typ.typ.is_datetime() {
			return sqlstate_42804('in OVERLAPS', 'DATE, TIME or TIMESTAMP', field.typ.str())
		}
	}
	for row in rows {
		if row[1].typ.typ.is_interval() {
			datetime_plus_interval_type(row[0].typ, row[1].typ) or {
				return sqlstate_42804('in OVERLAPS', 'an interval that can be added to ${row[0].typ}',
					row[1].typ.str())
			}
		} else if !row[1].null_parameter && !row[1].typ.typ.is_datetime() {
			return sqlstate_42804('in OVERLAPS', 'DATE, TIME, TIMESTAMP or INTERVAL',
				row[1].typ.str())
		}
	}
	mut pairs := [[compiled_left[0], compiled_right[0]]]
	for row in rows {
		if !row[1].typ.typ.is_interval() {
			pairs << row
		}
	}
	for pair in pairs {
		c.check_comparison(pair[0].typ, pair[1].typ, pair[0].null_parameter
			|| pair[1].null_parameter, false)!
	}

	return CompileResult{
		run:          fn [compiled_left, compiled_right] (mut conn Connection, data Row, params map[string]Value) !Value {
			left := overlaps_end(run_fields(mut conn, compiled_left, data, params)!)!
			right := overlaps_end(run_fields(mut conn, compiled_right, data, params)!)!

			// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, General
			// Rules, 1: a row that is the null value (each field is NULL) makes
			// the result Unknown.
			if (left[0].is_null && left[1].is_null) || (right[0].is_null && right[1].is_null) {
				return new_unknown_value()
			}

			// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, General
			// Rules, 2 to 6: vsql puts each period in order. A NULL start
			// becomes the end.
			s1, t1 := overlaps_period(conn, left[0], left[1])!
			s2, t2 := overlaps_period(conn, right[0], right[1])!

			// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, General
			// Rules, 7:
			//
			//   ( S1 > S2 AND NOT ( S1 >= T2 AND T1 >= T2 ) )
			//   OR ( S2 > S1 AND NOT ( S2 >= T1 AND T2 >= T1 ) )
			//   OR ( S1 = S2 AND ( T1 <> T2 OR T1 = T2 ) )
			//
			// Periods that share only an endpoint do not overlap, but a period
			// that is one point at the start of the other period overlaps it.
			a := truth_and(overlaps_truth(conn, .greater_than, s1, s2)!, truth_not(truth_and(overlaps_truth(conn,
				.greater_than_or_equal, s1, t2)!, overlaps_truth(conn, .greater_than_or_equal,
				t1, t2)!)))
			b := truth_and(overlaps_truth(conn, .greater_than, s2, s1)!, truth_not(truth_and(overlaps_truth(conn,
				.greater_than_or_equal, s2, t1)!, overlaps_truth(conn, .greater_than_or_equal,
				t2, t1)!)))
			d := truth_and(overlaps_truth(conn, .equal, s1, s2)!, truth_or(overlaps_truth(conn,
				.not_equal, t1, t2)!, overlaps_truth(conn, .equal, t1, t2)!))

			return truth_or(truth_or(a, b), d).value()
		}
		typ:          new_type('BOOLEAN', 0, 0)
		contains_agg: compiled_left.any(it.contains_agg) || compiled_right.any(it.contains_agg)
	}
}

// overlaps_end is the row (D, E) of a period, where E is D + I when the second
// field is an interval I (and NULL if either is NULL).
//
// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, General Rules, 3.b and 5.b
fn overlaps_end(row []Value) ![]Value {
	if !row[1].typ.typ.is_interval() {
		return row
	}

	typ := datetime_plus_interval_type(row[0].typ, row[1].typ) or { row[0].typ }
	if row[0].is_null || row[1].is_null {
		return [row[0], Value{
			typ:     typ
			is_null: true
		}]
	}

	return [row[0], datetime_plus_interval(row[0], row[1], false, typ)!]
}

// overlaps_period returns the start and end of a period given as (D, E). If D
// is NULL or E < D, they are swapped.
//
// ISO/IEC 9075-2:2023, 8.14, <overlaps predicate>, General Rules, 4 and 6
fn overlaps_period(conn &Connection, d Value, e Value) !(Value, Value) {
	if d.is_null || overlaps_truth(conn, .less_than, e, d)! == .is_true {
		return e, d
	}

	return d, e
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

	return OverlapsPredicate{
		left:  left
		right: p.row_value_predicand(p.operand()!)!
	}
}
