// operators.v has the functions of the unary and binary arithmetic operators
// of expressions, for each numeric type (and intervals for the unary minus).
//
// A divisor of zero raises 22012 (division by zero). An exact result that
// does not fit in its type raises 22003 (numeric value out of range), and a
// division of integers is truncated.
//
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, General Rules, 3, 4 and 5

module vsql

import math.big

type UnaryOperatorFunc = fn (conn &Connection, v Value) !Value

type BinaryOperatorFunc = fn (conn &Connection, a Value, b Value) !Value

fn register_operators(mut conn Connection) {
	register_unary_operators(mut conn)
	register_binary_operators(mut conn)
}

fn register_unary_operators(mut conn Connection) {
	conn.unary_operators['- NUMERIC'] = unary_negate_numeric
	conn.unary_operators['- DECIMAL'] = unary_negate_decimal
	conn.unary_operators['- BIGINT'] = unary_negate_bigint
	conn.unary_operators['- DOUBLE PRECISION'] = unary_negate_double_precision
	conn.unary_operators['- REAL'] = unary_negate_real
	conn.unary_operators['- SMALLINT'] = unary_negate_smallint
	conn.unary_operators['- INTEGER'] = unary_negate_integer
	conn.unary_operators['- INTERVAL'] = unary_negate_interval

	conn.unary_operators['+ NUMERIC'] = unary_passthru
	conn.unary_operators['+ DECIMAL'] = unary_passthru
	conn.unary_operators['+ BIGINT'] = unary_passthru
	conn.unary_operators['+ DOUBLE PRECISION'] = unary_passthru
	conn.unary_operators['+ REAL'] = unary_passthru
	conn.unary_operators['+ INTEGER'] = unary_passthru
	conn.unary_operators['+ SMALLINT'] = unary_passthru

	conn.unary_operators['- DECFLOAT'] = unary_negate_decfloat
	conn.unary_operators['+ DECFLOAT'] = unary_passthru
	conn.unary_operators['+ INTERVAL'] = unary_passthru
}

fn register_binary_operators(mut conn Connection) {
	conn.binary_operators['NUMERIC + NUMERIC'] = binary_numeric_plus_numeric
	conn.binary_operators['NUMERIC - NUMERIC'] = binary_numeric_minus_numeric
	conn.binary_operators['NUMERIC * NUMERIC'] = binary_numeric_multiply_numeric
	conn.binary_operators['NUMERIC / NUMERIC'] = binary_numeric_divide_numeric

	conn.binary_operators['DECIMAL + DECIMAL'] = binary_decimal_plus_decimal
	conn.binary_operators['DECIMAL - DECIMAL'] = binary_decimal_minus_decimal
	conn.binary_operators['DECIMAL * DECIMAL'] = binary_decimal_multiply_decimal
	conn.binary_operators['DECIMAL / DECIMAL'] = binary_decimal_divide_decimal

	conn.binary_operators['DOUBLE PRECISION + DOUBLE PRECISION'] = binary_double_precision_plus_double_precision
	conn.binary_operators['DOUBLE PRECISION - DOUBLE PRECISION'] = binary_double_precision_minus_double_precision
	conn.binary_operators['DOUBLE PRECISION * DOUBLE PRECISION'] = binary_double_precision_multiply_double_precision
	conn.binary_operators['DOUBLE PRECISION / DOUBLE PRECISION'] = binary_double_precision_divide_double_precision

	conn.binary_operators['REAL + REAL'] = binary_real_plus_real
	conn.binary_operators['REAL - REAL'] = binary_real_minus_real
	conn.binary_operators['REAL * REAL'] = binary_real_multiply_real
	conn.binary_operators['REAL / REAL'] = binary_real_divide_real

	conn.binary_operators['SMALLINT + SMALLINT'] = binary_smallint_plus_smallint
	conn.binary_operators['SMALLINT - SMALLINT'] = binary_smallint_minus_smallint
	conn.binary_operators['SMALLINT * SMALLINT'] = binary_smallint_multiply_smallint
	conn.binary_operators['SMALLINT / SMALLINT'] = binary_smallint_divide_smallint

	conn.binary_operators['INTEGER + INTEGER'] = binary_integer_plus_integer
	conn.binary_operators['INTEGER - INTEGER'] = binary_integer_minus_integer
	conn.binary_operators['INTEGER * INTEGER'] = binary_integer_multiply_integer
	conn.binary_operators['INTEGER / INTEGER'] = binary_integer_divide_integer

	conn.binary_operators['BIGINT + BIGINT'] = binary_bigint_plus_bigint
	conn.binary_operators['BIGINT - BIGINT'] = binary_bigint_minus_bigint
	conn.binary_operators['BIGINT * BIGINT'] = binary_bigint_multiply_bigint
	conn.binary_operators['BIGINT / BIGINT'] = binary_bigint_divide_bigint

	conn.binary_operators['DECFLOAT + DECFLOAT'] = binary_decfloat_plus_decfloat
	conn.binary_operators['DECFLOAT - DECFLOAT'] = binary_decfloat_minus_decfloat
	conn.binary_operators['DECFLOAT * DECFLOAT'] = binary_decfloat_multiply_decfloat
	conn.binary_operators['DECFLOAT / DECFLOAT'] = binary_decfloat_divide_decfloat
}

fn unary_passthru(_ &Connection, v Value) !Value {
	return v
}

fn unary_negate_numeric(_ &Connection, v Value) !Value {
	return new_numeric_value_from_numeric(v.numeric_value().neg())
}

fn unary_negate_decimal(_ &Connection, v Value) !Value {
	return new_decimal_value_from_numeric(v.numeric_value().neg())
}

fn unary_negate_bigint(_ &Connection, v Value) !Value {
	// The smallest BIGINT has no positive equivalent.
	if v.int_value() == min_i64 {
		return sqlstate_22003()
	}

	return new_bigint_value(-v.int_value())
}

fn unary_negate_smallint(_ &Connection, v Value) !Value {
	x := -v.int_value()
	check_integer_range(x, .is_smallint)!

	return new_smallint_value(i16(x))
}

fn unary_negate_integer(_ &Connection, v Value) !Value {
	x := -v.int_value()
	check_integer_range(x, .is_integer)!

	return new_integer_value(int(x))
}

// unary_negate_interval is the negative of an interval, which has the same
// type.
//
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, General Rules, 4
fn unary_negate_interval(_ &Connection, v Value) !Value {
	return new_interval_value(v.typ, -v.int_value())
}

fn unary_negate_double_precision(_ &Connection, v Value) !Value {
	return new_double_precision_value(-v.f64_value())
}

fn unary_negate_real(_ &Connection, v Value) !Value {
	return new_real_value(f32(-v.f64_value()))
}

fn binary_double_precision_plus_double_precision(_ &Connection, a Value, b Value) !Value {
	return approximate_value(a.f64_value() + b.f64_value(), .is_double_precision)
}

fn binary_integer_plus_integer(_ &Connection, a Value, b Value) !Value {
	x := i64(a.int_value() + b.int_value())
	check_integer_range(x, .is_integer)!

	return new_integer_value(int(x))
}

fn binary_bigint_plus_bigint(_ &Connection, a Value, b Value) !Value {
	// Without an overflow, the sum is a 64-bit integer.
	p, q := a.as_int(), b.as_int()
	if (q >= 0 && p <= max_i64 - q) || (q < 0 && p >= min_i64 - q) {
		return new_bigint_value(p + q)
	}

	x := big.integer_from_i64(a.as_int())
	y := big.integer_from_i64(b.as_int())
	z := x + y
	check_numeric_range(new_numeric_from_string(z.str()), .is_bigint)!
	return new_bigint_value(big_integer_to_i64(z))
}

fn binary_double_precision_minus_double_precision(_ &Connection, a Value, b Value) !Value {
	return approximate_value(a.f64_value() - b.f64_value(), .is_double_precision)
}

fn binary_integer_minus_integer(_ &Connection, a Value, b Value) !Value {
	x := a.int_value() - b.int_value()
	check_integer_range(x, .is_integer)!

	return new_integer_value(int(x))
}

fn binary_bigint_minus_bigint(_ &Connection, a Value, b Value) !Value {
	// Without an overflow, the difference is a 64-bit integer.
	p, q := a.as_int(), b.as_int()
	if (q <= 0 && p <= max_i64 + q) || (q > 0 && p >= min_i64 + q) {
		return new_bigint_value(p - q)
	}

	x := big.integer_from_i64(a.as_int())
	y := big.integer_from_i64(b.as_int())
	z := x - y
	check_numeric_range(new_numeric_from_string(z.str()), .is_bigint)!
	return new_bigint_value(big_integer_to_i64(z))
}

fn binary_double_precision_multiply_double_precision(_ &Connection, a Value, b Value) !Value {
	if a.f64_value() != 0 && b.f64_value() != 0 {
		return approximate_nonzero_value(a.f64_value() * b.f64_value(), .is_double_precision)
	}

	return approximate_value(a.f64_value() * b.f64_value(), .is_double_precision)
}

fn binary_integer_multiply_integer(_ &Connection, a Value, b Value) !Value {
	x := a.int_value() * b.int_value()
	check_integer_range(x, .is_integer)!

	return new_integer_value(int(x))
}

fn binary_bigint_multiply_bigint(_ &Connection, a Value, b Value) !Value {
	// Two numbers with at most 31 bits have a product that fits in 64 bits.
	p, q := a.as_int(), b.as_int()
	if p >= -2147483648 && p <= 2147483647 && q >= -2147483648 && q <= 2147483647 {
		return new_bigint_value(p * q)
	}

	x := big.integer_from_i64(a.as_int())
	y := big.integer_from_i64(b.as_int())
	z := x * y
	check_numeric_range(new_numeric_from_string(z.str()), .is_bigint)!
	return new_bigint_value(big_integer_to_i64(z))
}

fn binary_double_precision_divide_double_precision(_ &Connection, a Value, b Value) !Value {
	if b.f64_value() == 0 {
		return sqlstate_22012() // division by zero
	}

	if a.f64_value() != 0 {
		return approximate_nonzero_value(a.f64_value() / b.f64_value(), .is_double_precision)
	}

	return approximate_value(a.f64_value() / b.f64_value(), .is_double_precision)
}

fn binary_integer_divide_integer(_ &Connection, a Value, b Value) !Value {
	if b.int_value() == 0 {
		return sqlstate_22012() // division by zero
	}

	// The smallest INTEGER divided by -1 is out of range.
	x := a.int_value() / b.int_value()
	check_integer_range(x, .is_integer)!

	return new_integer_value(int(x))
}

fn binary_bigint_divide_bigint(_ &Connection, a Value, b Value) !Value {
	if b.int_value() == 0 {
		return sqlstate_22012() // division by zero
	}

	// The smallest BIGINT divided by -1 is out of range.
	if a.int_value() == min_i64 && b.int_value() == -1 {
		return sqlstate_22003()
	}

	return new_bigint_value(a.int_value() / b.int_value())
}

fn binary_numeric_plus_numeric(_ &Connection, a Value, b Value) !Value {
	return new_numeric_value_from_numeric(check_numeric_precision(a.numeric_value().add(b.numeric_value()))!)
}

fn binary_numeric_minus_numeric(_ &Connection, a Value, b Value) !Value {
	return new_numeric_value_from_numeric(check_numeric_precision(a.numeric_value().subtract(b.numeric_value()))!)
}

fn binary_numeric_multiply_numeric(_ &Connection, a Value, b Value) !Value {
	return new_numeric_value_from_numeric(check_numeric_precision(a.numeric_value().multiply(b.numeric_value()))!)
}

fn binary_numeric_divide_numeric(_ &Connection, a Value, b Value) !Value {
	if b.as_f64()! == 0 {
		return sqlstate_22012() // division by zero
	}

	return new_numeric_value_from_numeric(check_numeric_precision(a.numeric_value().divide(b.numeric_value())!)!)
}

fn binary_smallint_plus_smallint(_ &Connection, a Value, b Value) !Value {
	x := i64(a.int_value() + b.int_value())
	check_integer_range(x, .is_smallint)!

	return new_smallint_value(i16(x))
}

fn binary_smallint_minus_smallint(_ &Connection, a Value, b Value) !Value {
	x := i64(a.int_value() - b.int_value())
	check_integer_range(x, .is_smallint)!

	return new_smallint_value(i16(x))
}

fn binary_smallint_multiply_smallint(_ &Connection, a Value, b Value) !Value {
	x := i64(a.int_value() * b.int_value())
	check_integer_range(x, .is_smallint)!

	return new_smallint_value(i16(x))
}

fn binary_smallint_divide_smallint(_ &Connection, a Value, b Value) !Value {
	if b.int_value() == 0 {
		return sqlstate_22012() // division by zero
	}

	// The smallest SMALLINT divided by -1 is out of range.
	x := a.int_value() / b.int_value()
	check_integer_range(x, .is_smallint)!

	return new_smallint_value(i16(x))
}

fn binary_real_plus_real(_ &Connection, a Value, b Value) !Value {
	return approximate_value(a.f64_value() + b.f64_value(), .is_real)
}

fn binary_real_minus_real(_ &Connection, a Value, b Value) !Value {
	return approximate_value(a.f64_value() - b.f64_value(), .is_real)
}

fn binary_real_multiply_real(_ &Connection, a Value, b Value) !Value {
	return approximate_value(a.f64_value() * b.f64_value(), .is_real)
}

fn binary_real_divide_real(_ &Connection, a Value, b Value) !Value {
	if b.f64_value() == 0 {
		return sqlstate_22012() // division by zero
	}

	return approximate_value(a.f64_value() / b.f64_value(), .is_real)
}

fn binary_decimal_plus_decimal(_ &Connection, a Value, b Value) !Value {
	return new_decimal_value_from_numeric(check_numeric_precision(a.numeric_value().add(b.numeric_value()))!)
}

fn binary_decimal_minus_decimal(_ &Connection, a Value, b Value) !Value {
	return new_decimal_value_from_numeric(check_numeric_precision(a.numeric_value().subtract(b.numeric_value()))!)
}

fn binary_decimal_multiply_decimal(_ &Connection, a Value, b Value) !Value {
	return new_decimal_value_from_numeric(check_numeric_precision(a.numeric_value().multiply(b.numeric_value()))!)
}

fn binary_decimal_divide_decimal(_ &Connection, a Value, b Value) !Value {
	if b.as_f64()! == 0 {
		return sqlstate_22012() // division by zero
	}

	return new_decimal_value_from_numeric(check_numeric_precision(a.numeric_value().divide(b.numeric_value())!)!)
}

// Before a DECFLOAT operator, vsql casts the operands to the same DECFLOAT
// type (see arithmetic_supertype). The result is rounded to the precision of
// that type.
//
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, General Rules, 7

fn unary_negate_decfloat(_ &Connection, v Value) !Value {
	return new_decfloat_value(v.typ, v.decfloat_value().neg())
}

fn binary_decfloat_plus_decfloat(_ &Connection, a Value, b Value) !Value {
	return new_decfloat_value(a.typ, a.decfloat_value().add(b.decfloat_value(), a.typ.size)!)
}

fn binary_decfloat_minus_decfloat(_ &Connection, a Value, b Value) !Value {
	return new_decfloat_value(a.typ, a.decfloat_value().subtract(b.decfloat_value(),
		a.typ.size)!)
}

fn binary_decfloat_multiply_decfloat(_ &Connection, a Value, b Value) !Value {
	return new_decfloat_value(a.typ, a.decfloat_value().multiply(b.decfloat_value(),
		a.typ.size)!)
}

fn binary_decfloat_divide_decfloat(_ &Connection, a Value, b Value) !Value {
	return new_decfloat_value(a.typ, a.decfloat_value().divide(b.decfloat_value(), a.typ.size)!)
}
