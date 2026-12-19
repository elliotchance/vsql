module vsql

import math.big

// ISO/IEC 9075-2:2023, 6.44, <interval value expression>
//
// This file contains the arithmetic of datetimes and intervals, such as a
// datetime minus a datetime.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.7.4, Operations involving datetimes and intervals
//
// The parser cannot tell an interval from a number, a datetime or a character
// string. Thus, it reads the <plus sign>, <minus sign>, <asterisk> and
// <solidus> of an <interval value expression> and a <datetime value expression>
// as a numeric_value_expression. The declared types of the operands decide
// what they are (see compile_datetime_arithmetic). The <sign> of an
// <interval factor> is a SignedValueExpressionPrimary. Only an
// <interval primary> with an <interval qualifier> is its own production (see
// IntervalQualifiedPrimary).
//
// An operand that is a datetime or an interval is flagged with F052 when vsql
// compiles it, because only then does vsql know its type.
//
// ISO/IEC 9075-2:2023, 6.42, <datetime value expression>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, Conformance Rules, 1

// is_datetime_operand is true for a datetime or an interval, which are the
// operands of datetime arithmetic.
fn is_datetime_operand(t Type) bool {
	return t.typ.is_datetime() || t.typ.is_interval()
}

// is_datetime_arithmetic is true when the declared type of x or y is a
// datetime or an interval (see compile_datetime_arithmetic). Otherwise, "x op
// y" is a <numeric value expression>.
fn (mut c Compiler) is_datetime_arithmetic(x BoundExpr, y BoundExpr) bool {
	return (!c.is_untyped(x) && is_datetime_operand(x.typ))
		|| (!c.is_untyped(y) && is_datetime_operand(y.typ))
}

// compile_datetime_arithmetic compiles "x op y" when is_datetime_arithmetic is
// true. It does not return a second value, because -autofree copies a value of
// a multi-return and does not free the original.
//
// A dynamic parameter gets the type from 20.7, General Rules, 5.a.x and
// 5.a.xi, with two differences (see #1703):
//
// - In "? * i" for an interval i, the parameter is a NUMERIC, like in "i * ?",
//   not an interval (you cannot multiply an interval by an interval).
// - A parameter added to a TIME is an INTERVAL HOUR TO SECOND, not an
//   INTERVAL DAY TO SECOND (you cannot add that to a TIME, 6.42, Syntax
//   Rules, 5.a).
//
// ISO/IEC 9075-2:2023, 6.42, <datetime value expression>, Syntax Rules, 5.a and 5.b
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, Syntax Rules, 1, 2.b, 2.c, 3.a and 3.b
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.x.1, 5.a.x.2.A, 5.a.xi.1, 5.a.xi.2.A and 5.a.xi.2.B
fn (mut c Compiler) compile_datetime_arithmetic(x BoundExpr, op string, y BoundExpr) !BoundExpr {
	x_untyped := c.is_untyped(x)
	y_untyped := c.is_untyped(y)

	mut left := x
	mut right := y
	if x_untyped {
		left = c.with_type(x, datetime_parameter_type(op, y.typ, true))
	}
	if y_untyped {
		right = c.with_type(y, datetime_parameter_type(op, x.typ, false))
	}
	if c.conn.flagging {
		c.conn.flag('F052')
	}

	l := left.typ
	r := right.typ
	typ := match op {
		'+', '-' {
			if l.typ.is_datetime() && r.typ.is_interval() {
				datetime_plus_interval_type(l, r) or { return operator_not_exist(l, op, r) }
			} else if op == '+' && l.typ.is_interval() && r.typ.is_datetime() {
				datetime_plus_interval_type(r, l) or { return operator_not_exist(l, op, r) }
			} else if l.typ.is_interval() && l.typ == r.typ {
				combine_interval_types(l, r, max_interval_leading_precision)
			} else if op == '-' && l.typ.is_datetime() && r.typ.is_datetime()
				&& datetime_fields(l.typ) == datetime_fields(r.typ) {
				// A vsql extension (V305-01 to V305-03): the standard needs an
				// interval qualifier, such as (a - b) DAY TO SECOND.
				typ, code := implied_difference_type(l, r)
				if c.conn.flagging {
					c.conn.flag(code)
				}
				// -autofree copies the code for the result, and does not free it.
				$if autofree {
					$if !vsql_arena ? {
						unsafe { code.free() }
					}
				}
				return c.compile_datetime_difference(left, right, typ)!
			} else {
				return operator_not_exist(l, op, r)
			}
		}
		else {
			// * or /
			if l.typ.is_interval() && r.typ.is_number() {
				with_leading_precision(l, max_interval_leading_precision)
			} else if op == '*' && l.typ.is_number() && r.typ.is_interval() {
				with_leading_precision(r, max_interval_leading_precision)
			} else {
				return operator_not_exist(l, op, r)
			}
		}
	}

	// A datetime without a time zone is never added to a datetime with a time
	// zone (the other operand is always an interval). Thus, the result depends
	// only on the operands.
	// A local, because -autofree does not free a string that is an
	// argument (bound_expr copies it).
	bound_op := 'DATETIME ${op}'
	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [left, right]
	mut unfolded := BoundExpr{
		...bound_expr(bound_op, typ, literal_args, DatetimeArithmeticData{op, typ},
			eval_datetime_operator)
		constant: left.constant && right.constant
	}
	unfolded.fold()
	return unfolded
}

struct DatetimeArithmeticData {
	op  string
	typ Type
}

fn eval_datetime_operator(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as DatetimeArithmeticData)
	a := e.args[0].eval(mut conn, data, params)!
	b := e.args[1].eval(mut conn, data, params)!

	// ISO/IEC 9075-2:2023, 6.42, <datetime value expression>, General Rules, 1
	// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, General Rules, 2
	if a.is_null || b.is_null {
		return Value{
			typ:     d.typ
			is_null: true
		}
	}

	return eval_datetime_arithmetic(a, d.op, b, d.typ)!
}

// implied_difference_type returns the declared type of "a - b" for two
// datetimes without an interval qualifier, and its flagger code. It is the same
// as "(a - b) IQ" with the implied IQ:
//
// - DAY for two DATEs.
// - HOUR TO SECOND for two TIMEs.
// - DAY TO SECOND for two TIMESTAMPs.
//
// The leading field precision is sufficient for all differences: the maximum
// for a DAY (which is more than the 3652058 days from 0001-01-01 to
// 9999-12-31), and 2 for HOUR (two TIMEs are less than 24 hours apart). The
// fractional seconds precision is the larger of the two. A year-month interval
// is never implied, because it counts calendar months.
fn implied_difference_type(a Type, b Type) (Type, string) {
	precision := int_max(a.size, b.size)
	return match a.typ {
		.is_date {
			new_interval_type(IntervalQualifier{.day, .day, max_interval_leading_precision, 0}), vsql_date_subtraction
		}
		.is_time_with_time_zone, .is_time_without_time_zone {
			new_interval_type(IntervalQualifier{.hour, .second, 2, precision}), vsql_time_subtraction
		}
		else {
			new_interval_type(IntervalQualifier{.day, .second, max_interval_leading_precision, precision}), vsql_timestamp_subtraction
		}
	}
}

// datetime_parameter_type returns the type of a dynamic parameter that is an
// operand of op. other is the declared type of the other operand, and is_x is
// true when the dynamic parameter is the left operand.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.x and 5.a.xi
fn datetime_parameter_type(op string, other Type, is_x bool) Type {
	if op in ['*', '/'] {
		return Type{.is_numeric, max_numeric_precision, 0, false, false}
	}

	if op == '-' && is_x {
		return other
	}

	return match other.typ {
		.is_date {
			new_interval_type(IntervalQualifier{.year, .month, max_interval_leading_precision, 0})
		}
		.is_time_with_time_zone, .is_time_without_time_zone {
			new_interval_type(IntervalQualifier{.hour, .second, max_interval_leading_precision, 6})
		}
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
			new_interval_type(IntervalQualifier{.day, .second, max_interval_leading_precision, 6})
		}
		else {
			other
		}
	}
}

// datetime_plus_interval_type is the declared type of a datetime plus or minus
// an interval: the type of the datetime, with the greater fractional seconds
// precision. The interval can only have the fields of the datetime (a DATE has
// YEAR, MONTH and DAY, and a TIME has HOUR, MINUTE and SECOND).
//
// ISO/IEC 9075-2:2023, 6.42, <datetime value expression>, Syntax Rules, 5.a and 5.b
fn datetime_plus_interval_type(datetime Type, interval Type) ?Type {
	q := interval.interval_qualifier()
	ok := match datetime.typ {
		.is_date {
			int(q.end) <= int(IntervalField.day)
		}
		.is_time_with_time_zone, .is_time_without_time_zone {
			int(q.start) >= int(IntervalField.hour)
		}
		else {
			true
		}
	}
	if !ok {
		return none
	}

	if datetime.typ == .is_date {
		return Type{.is_date, 0, 0, false, false}
	}

	precision := if q.end == .second && q.fractional_precision > datetime.size {
		q.fractional_precision
	} else {
		datetime.size
	}

	return Type{datetime.typ, precision, 0, false, false}
}

// combine_interval_types is the interval type with every field of a and b, the
// greater fractional seconds precision, and the leading field precision.
//
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, Syntax Rules, 2.c
// ISO/IEC 9075-2:2023, 9.5, Result of data type combinations, Syntax Rules, 3.e
fn combine_interval_types(a Type, b Type, leading_precision int) Type {
	qa := a.interval_qualifier()
	qb := b.interval_qualifier()
	start := if int(qa.start) < int(qb.start) { qa.start } else { qb.start }
	end := if int(qa.end) > int(qb.end) { qa.end } else { qb.end }
	fractional := if qa.end == .second && qb.end == .second {
		if qa.fractional_precision > qb.fractional_precision {
			qa.fractional_precision
		} else {
			qb.fractional_precision
		}
	} else if qa.end == .second {
		qa.fractional_precision
	} else {
		qb.fractional_precision
	}

	return new_interval_type(IntervalQualifier{start, end, leading_precision, if end == .second {
		fractional
	} else {
		0
	}})
}

// with_leading_precision returns the interval type t, and changes its leading
// field precision. The standard lets each implementation decide the leading
// field precision of the result of an interval operation (IV157). In vsql, it
// is the maximum, so that the result does not overflow.
//
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, Syntax Rules, 2.b
fn with_leading_precision(t Type, leading_precision int) Type {
	q := t.interval_qualifier()
	return new_interval_type(IntervalQualifier{q.start, q.end, leading_precision, q.fractional_precision})
}

// eval_datetime_arithmetic is "a op b", for operands that are not NULL. typ is
// the declared type of the result (see compile_datetime_arithmetic).
fn eval_datetime_arithmetic(a Value, op string, b Value, typ Type) !Value {
	if a.typ.typ.is_datetime() {
		return datetime_plus_interval(a, b, op == '-', typ)!
	}
	if b.typ.typ.is_datetime() {
		return datetime_plus_interval(b, a, false, typ)!
	}

	q := typ.interval_qualifier()
	x := match op {
		'+' { add_intervals(a.int_value(), b.int_value())! }
		'-' { add_intervals(a.int_value(), -b.int_value())! }
		'*' {
			multiply_interval(if a.typ.typ.is_interval() { a } else { b }, if a.typ.typ.is_interval() {
				b
			} else {
				a
			}, q)!
		}
		else { divide_interval(a, b, q)! }
	}
	q.check_leading(x)!

	return new_interval_value(typ, x)
}

// add_intervals returns x + y, the values of two intervals of the same class.
// It returns 22015 (interval field overflow) if the result does not fit.
//
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, General Rules, 6
fn add_intervals(x i64, y i64) !i64 {
	z := x + y
	if (x > 0 && y > 0 && z < 0) || (x < 0 && y < 0 && z >= 0) {
		return sqlstate_22015()
	}

	return z
}

// multiply_interval is the interval i times the number n, in the units of the
// least significant field of q (an exact multiple of them), truncated towards
// zero.
//
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, General Rules, 1, 5.a-5.f
fn multiply_interval(i Value, n Value, q IntervalQualifier) !i64 {
	factor := n.as_numeric()!
	// Locals, because -autofree does not free the operands of an operator.
	x := big.integer_from_i64(i.int_value())
	scaled := x * factor.numerator
	product := scaled / factor.denominator

	return interval_from_big(product, q)!
}

// divide_interval is the interval i divided by the number n, see
// multiply_interval. A divisor of zero is 22012 (division by zero).
//
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, General Rules, 5.a-5.f
fn divide_interval(i Value, n Value, q IntervalQualifier) !i64 {
	divisor := n.as_numeric()!
	if divisor.is_zero() {
		return sqlstate_22012()
	}
	// Locals, because -autofree does not free the operands of an operator.
	x := big.integer_from_i64(i.int_value())
	scaled := x * divisor.denominator
	quotient := scaled / divisor.numerator

	return interval_from_big(quotient, q)!
}

// interval_from_big truncates x to the least significant field of q. It returns
// 22015 (interval field overflow) if x does not fit in an interval.
fn interval_from_big(x big.Integer, q IntervalQualifier) !i64 {
	// Locals, because -autofree does not free a call result that is an
	// operand.
	magnitude := x.abs()
	max := big.integer_from_i64(max_i64)
	if magnitude > max {
		return sqlstate_22015()
	}

	return q.truncate(big_integer_to_i64(x))
}

// IntervalQualifiedPrimary is an <interval primary> with an <interval
// qualifier>, which can be a dynamic parameter (such as "? DAY") or the
// difference of two datetimes (such as "(a - b) DAY TO SECOND"). expr is a
// reference because a NumericPrimary can contain one, and V stores a sum type's
// value inline.
//
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, Format
struct IntervalQualifiedPrimary {
	expr      &ValueExpressionPrimary
	qualifier IntervalQualifier
}

fn new_interval_qualified_primary(expr &ValueExpressionPrimary, qualifier IntervalQualifier) IntervalQualifiedPrimary {
	return IntervalQualifiedPrimary{expr, qualifier}
}

fn (e IntervalQualifiedPrimary) pstr(params map[string]Value) string {
	return '${e.expr.pstr(params)} ${e.qualifier}'
}

// compile is CAST(? AS INTERVAL IQ) for a dynamic parameter. Otherwise, it
// must be the difference of two datetimes, in parentheses.
//
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, Syntax Rules, 2.a, 4 and 5
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, General Rules, 3.a
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.i
fn (e IntervalQualifiedPrimary) compile(mut c Compiler) !BoundExpr {
	typ := new_interval_type(e.qualifier)
	expr := *e.expr
	if expr is NonparenthesizedValueExpressionPrimary {
		if expr is ValueSpecification {
			if expr is GeneralValueSpecification {
				if expr is DynamicParameterSpecification {
					operand := ValueExpression(CommonValueExpression(DatetimePrimary(expr)))
					cast_operand := new_ref[CastOperand](CastOperand(operand))
					return new_cast_specification(cast_operand, typ).compile(mut c)!
				}
			}
		}
	}

	if expr is ParenthesizedValueExpression {
		inner := *expr.e
		if inner is CommonValueExpression {
			if inner is NumericValueExpression {
				if n := inner.n {
					if inner.op == '-' {
						x := n.compile(mut c)!
						y := inner.term.compile(mut c)!
						return c.compile_datetime_difference(x, y, typ)!
					}
				}
			}
		}
	}

	return sqlstate_42601('an interval qualifier can only follow a dynamic parameter or the difference of two datetimes in parentheses: ${e.pstr(c.params)}')
}

// compile_datetime_difference compiles "(x - y) IQ", where typ is INTERVAL IQ.
// The datetimes must be comparable. The difference of a datetime with a time
// zone and a datetime without one is possibly non-deterministic. The reason is
// that the datetime without a time zone is in the time zone of the session.
//
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, Syntax Rules, 4
// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.k
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xi.1
fn (mut c Compiler) compile_datetime_difference(x BoundExpr, y BoundExpr, typ Type) !BoundExpr {
	mut left := x
	mut right := y
	if c.is_untyped(left) && !c.is_untyped(right) {
		// This is in place, because V does not free left when it gets a new value
		// from a call that reads it.
		c.set_type(mut left, right.typ)
	}
	if c.is_untyped(right) && !c.is_untyped(left) {
		c.set_type(mut right, left.typ)
	}
	if !left.typ.typ.is_datetime() || !right.typ.typ.is_datetime()
		|| datetime_fields(left.typ.typ) != datetime_fields(right.typ.typ) {
		return sqlstate_42883('operator does not exist: (${left.typ} - ${right.typ}) ${typ.interval_qualifier()}')
	}
	if left.typ.has_time_zone() != right.typ.has_time_zone() {
		c.check_deterministic('the difference of ${left.typ} and ${right.typ}')!
	}

	// The difference of a datetime with a time zone and a datetime without one
	// is possibly non-deterministic (see above), so it has no op.
	op := if left.typ.has_time_zone() != right.typ.has_time_zone() {
		''
	} else {
		'DATETIME DIFFERENCE'
	}

	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [left, right]
	mut unfolded := BoundExpr{
		...bound_expr(op, typ, literal_args, DatetimeDifferenceData{typ},
			eval_datetime_difference)
		// A datetime with a time zone is in the time zone of the session first,
		// which can change.
		constant: left.constant && right.constant && !left.typ.has_time_zone()
			&& !right.typ.has_time_zone()
	}
	unfolded.fold()
	return unfolded
}

struct DatetimeDifferenceData {
	typ Type
}

fn eval_datetime_difference(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as DatetimeDifferenceData)
	a := e.args[0].eval(mut conn, data, params)!
	b := e.args[1].eval(mut conn, data, params)!
	if a.is_null || b.is_null {
		return Value{
			typ:     d.typ
			is_null: true
		}
	}

	return datetime_difference(conn, a, b, d.typ)!
}

// interval_qualified_primary is an <interval primary> with an
// <interval qualifier>, which is flagged with F052. It is a numeric_primary,
// like a numeric_value_function, because the parser reads the operators of an
// interval value expression as a numeric_value_expression (see
// compile_datetime_arithmetic).
fn (mut p Parser) interval_qualified_primary(e ValueExpressionPrimary) !NumericPrimary {
	qualifier := p.interval_qualifier()!
	p.flag('F052')

	return NumericPrimary(new_interval_qualified_primary(p.box[ValueExpressionPrimary](e), qualifier))
}

// operator_not_exist is the error 42883 of an operator that does not exist for
// the types. It is a function, so that vsql makes the error only when it
// returns it, because -autofree does not free an error
// (https://github.com/vlang/v/issues/33843).
fn operator_not_exist(left Type, op string, right Type) IError {
	return sqlstate_42883('operator does not exist: ${left} ${op} ${right}')
}
