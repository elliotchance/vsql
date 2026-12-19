// numeric.v contains the implementation and operations for the DECIMAL and
// NUMERIC types.

module vsql

import math
import math.big
import strings

// ISO/IEC 9075-1:2023, 4.6.3.1, Numeric types

// numeric_is_zero and numeric_is_negative are the flags of a Numeric in the
// file (see Numeric.bytes). 1 << 0 was for a NULL, but vsql never stores a
// NULL as a Numeric (see Value.is_null).
const numeric_is_zero = u8(1 << 1)
const numeric_is_negative = u8(1 << 2)

struct Numeric {
	// typ has the precision and scale, which change the calculations.
	typ Type
	// numerator has the sign (+/-). It is zero for the value zero (see
	// is_zero).
	numerator big.Integer
	// denominator is never negative. Usually it is 10^scale (see
	// normalize_denominator).
	denominator big.Integer
}

fn new_numeric(typ Type, numerator big.Integer, denominator big.Integer) Numeric {
	return Numeric{
		typ:         typ
		numerator:   numerator
		denominator: denominator
	}
}

// own_integer is a copy of x with -autofree, and x without -autofree. vsql uses
// it for a variable that it assigns again, because -autofree frees the original
// (https://github.com/vlang/v/issues/32944).
fn own_integer(x big.Integer) big.Integer {
	$if autofree {
		// An addition of zero returns a clone (clone() is not public).
		return x + big.zero_int
	}
	return x
}

// IntegerBox holds an integer that vsql replaces, so that -autofree frees it
// (see drop_integer).
struct IntegerBox {
	i big.Integer
}

// drop_integer frees the digits of x before an assignment replaces x. It does
// nothing for a constant, such as big.zero_int.
fn drop_integer(x &big.Integer) {
	$if autofree {
		$if !vsql_arena ? {
			owned := IntegerBox{unsafe { *x }}
			_ = owned
		}
	}
}

// add_integer adds x to sum. Use it instead of +=, because -autofree does not
// free the old value of sum.
fn add_integer(mut sum big.Integer, x big.Integer) {
	result := sum + x
	drop_integer(&sum)
	sum = result
}

// add_numeric adds x to sum, see add_integer. Do not use it for an assignment
// with "!", because -autofree frees the old value of that one.
fn add_numeric(mut sum Numeric, x Numeric) {
	result := sum.add(x)
	drop_integer(&sum.numerator)
	drop_integer(&sum.denominator)
	sum = result
}

// add_product adds x * y to sum, see add_integer.
fn add_product(mut sum big.Integer, x big.Integer, y big.Integer) {
	product := x * y
	add_integer(mut sum, product)
}

// cross_difference is a * b - c * d. The products are locals, because
// -autofree does not free the operands of an operator.
fn cross_difference(a big.Integer, b big.Integer, c big.Integer, d big.Integer) big.Integer {
	ab := a * b
	cd := c * d
	result := ab - cd
	return result
}

// new_numeric_from_f64 is the exact value of the shortest decimal that is x,
// such as 0.000015 for 1.5e-5.
fn new_numeric_from_f64(x f64) Numeric {
	// A local, because -autofree does not free a call result that is an
	// argument. It also does not free a local that is only an argument.
	text := x.strlong()
	n := new_numeric_from_string(text)
	$if autofree {
		$if !vsql_arena ? {
			unsafe { text.free() }
		}
	}

	return n
}

// new_numeric_from_i64 is the same as new_numeric_from_string(x.str()): x with
// all of its digits, and no scale. But it does not parse a string. vsql uses it
// for constants, which vsql makes before an arena exists (see arena_begin),
// because with -autofree, parsing a string leaks the temporary values of
// math.big.
fn new_numeric_from_i64(x i64) Numeric {
	// It counts the digits, but does not make a string (a string also leaks).
	mut rest := if x < 0 { u64(-(x + 1)) + 1 } else { u64(x) }
	mut digits := 1
	for rest >= 10 {
		rest /= 10
		digits++
	}

	// The integers are new, so vsql does not copy them (see own_integer).
	return Numeric{
		typ:         Type{.is_numeric, digits, 0, false, false}
		numerator:   big.integer_from_i64(x)
		denominator: big.integer_from_i64(1)
	}
}

// shift_exponent is the same number as x, without its exponent. It moves the
// decimal point, so no digits are lost. x must be a valid number. A value
// cannot have more digits than max_numeric_precision. Thus an exponent larger
// than that is not valid, and the result is 0, the same as for all other
// strings that are not numbers.
fn shift_exponent(x string) string {
	at := x.index_any('eE')
	exponent := x[at + 1..].int()
	if exponent > max_numeric_precision || exponent < -max_numeric_precision {
		return '0'
	}

	sign := if x[0] == `-` { '-' } else { '' }
	mantissa := x[sign.len..at].split('.')
	mut digits := mantissa[0]
	if mantissa.len == 2 {
		digits += mantissa[1]
	}
	mut point := mantissa[0].len + exponent
	for digits.len > 1 && digits[0] == `0` && point > 1 {
		digits = digits[1..]
		point--
	}

	if point <= 0 {
		return '${sign}0.${'0'.repeat(-point)}${digits}'
	}
	if point >= digits.len {
		return '${sign}${digits}${'0'.repeat(point - digits.len)}'
	}

	return '${sign}${digits[..point]}.${digits[point..]}'
}

fn new_numeric_from_string(x string) Numeric {
	// The scale of an exact numeric literal is the number of digits after the
	// period, and its type must hold the value exactly (ISO/IEC 9075-2:2023,
	// 5.3, <literal>, Syntax Rules, 29).

	mut n := if x.contains('e') || x.contains('E') { shift_exponent(x) } else { x }

	is_negative := n[0] == `-`
	if is_negative {
		n = n[1..]
	}

	mut size := 1
	mut scale := i16(0)

	parts := n.split('.')
	if parts.len == 1 {
		size = parts[0].len
	} else {
		size = parts[0].len + parts[1].len
		scale = i16(parts[1].len)
	}

	mut numerator := big.integer_from_string(parts[0]) or { big.zero_int }
	mut denominator := big.one_int

	if parts.len == 2 {
		denominator = pow10(parts[1].len)
		numerator *= denominator
		numerator += big.integer_from_string(parts[1]) or { big.zero_int }
	}

	if is_negative {
		numerator = numerator.neg()
	}

	typ := Type{.is_numeric, size, scale, false, false}
	return new_numeric(typ, numerator, denominator)
}

fn (n Numeric) bytes() []u8 {
	mut buf := new_empty_bytes()
	mut flags := u8(0)
	if n.is_zero() {
		flags |= numeric_is_zero
	}
	if n.is_negative() {
		flags |= numeric_is_negative
	}
	buf.write_u8(flags)

	// If the value is 0, there is no more data to write.
	if flags & numeric_is_zero != 0 {
		return buf.bytes()
	}

	numerator, _ := n.numerator.bytes()
	buf.write_i16(i16(numerator.len))
	buf.write_u8s(numerator)

	denominator, _ := n.denominator.bytes()
	buf.write_i16(i16(denominator.len))
	buf.write_u8s(denominator)

	return buf.bytes()
}

fn new_numeric_from_bytes(typ Type, data []u8) Numeric {
	mut buf := new_bytes(data)
	flags := buf.read_u8()

	if flags & numeric_is_zero != 0 {
		return new_numeric(typ, big.zero_int, pow10(int(typ.scale)))
	}

	numerator_len := buf.read_i16()
	// A local, because -autofree does not free a call result that is an
	// argument.
	numerator_bytes := buf.read_u8s(numerator_len)
	mut numerator := big.integer_from_bytes(numerator_bytes, big.IntegerConfig{})

	denominator_len := buf.read_i16()
	// A local, because -autofree does not free a call result that is an
	// argument.
	denominator_bytes := buf.read_u8s(denominator_len)
	denominator := big.integer_from_bytes(denominator_bytes, big.IntegerConfig{})

	if flags & numeric_is_negative != 0 {
		numerator = numerator.neg()
	}

	return new_numeric(typ, numerator, denominator)
}

fn (n Numeric) str() string {
	denominator := pow10(int(n.typ.scale))
	denominator_str := denominator.str()
	// The scaled value is a local, because -autofree does not free a value that is
	// only used to read one of its fields.
	scaled := n.scale_numerator(denominator)
	numerator := scaled.numerator.str()

	// A builder that copies parts of the numerator, and not slices and "+",
	// because -autofree does not free the temporary strings of an expression.
	negative := n.is_negative()
	start := if negative { 1 } else { 0 }
	digits := numerator.len - start
	scale := denominator_str.len - 1
	mut sb := strings.new_builder(numerator.len + scale + 3)
	if negative {
		sb.write_u8(`-`)
	}
	if digits > scale {
		unsafe { sb.write_ptr(numerator.str + start, digits - scale) }
	} else {
		sb.write_u8(`0`)
	}
	if scale > 0 {
		sb.write_u8(`.`)
		for _ in digits .. scale {
			sb.write_u8(`0`)
		}
		tail := if digits > scale { scale } else { digits }
		unsafe { sb.write_ptr(numerator.str + numerator.len - tail, tail) }
	}

	return builder_string(mut sb)
}

fn (n Numeric) neg() Numeric {
	return new_numeric(n.typ, big.zero_int - n.numerator, n.denominator)
}

fn (n Numeric) f64() f64 {
	x := n.numerator.str().f64() / n.denominator.str().f64()

	// For a large scale, the numerator and the denominator can both be
	// infinity, but the number is not. Their division gives NaN.
	if math.is_nan(x) {
		return n.str().f64()
	}

	return x
}

fn (n Numeric) add(n2 Numeric) Numeric {
	typ := exact_arithmetic_type(n.typ, n2.typ, '+')
	pair := common_denominator(n, n2)
	x := new_numeric(typ, pair.a.numerator + pair.b.numerator, pair.a.denominator)
	return x.normalize_denominator(typ)
}

fn (n Numeric) subtract(n2 Numeric) Numeric {
	typ := exact_arithmetic_type(n.typ, n2.typ, '-')
	pair := common_denominator(n, n2)
	x := new_numeric(typ, pair.a.numerator - pair.b.numerator, pair.a.denominator)
	return x.normalize_denominator(typ)
}

fn (n Numeric) multiply(n2 Numeric) Numeric {
	typ := exact_arithmetic_type(n.typ, n2.typ, '*')
	x := new_numeric(typ, n.numerator * n2.numerator, n.denominator * n2.denominator)
	return x.normalize_denominator(typ)
}

fn (n Numeric) divide(n2 Numeric) !Numeric {
	if n2.is_zero() {
		return sqlstate_22012() // division by zero
	}

	// The denominator cannot be negative, so the sign moves to the numerator.
	typ := exact_arithmetic_type(n.typ, n2.typ, '/')
	mut numerator := n.numerator * n2.denominator
	mut denominator := n.denominator * n2.numerator
	if denominator.signum == -1 {
		numerator = numerator.neg()
		denominator = denominator.neg()
	}

	return new_numeric(typ, numerator, denominator).normalize_denominator(typ)
}

// check_numeric_precision returns n, or an error if its integer part has more
// digits than its type can hold. The type of an arithmetic result is limited to
// the maximum precision, see exact_arithmetic_type.
//
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, General Rules, 5
fn check_numeric_precision(n Numeric) !Numeric {
	integer := n.integer().str().trim_left('-')
	digits := if integer == '0' { 0 } else { integer.len }
	if digits > n.typ.numeric_precision() - n.typ.scale {
		return sqlstate_22003() // numeric value out of range
	}

	return n
}

fn (n Numeric) is_zero() bool {
	return n.numerator == big.zero_int
}

fn (n Numeric) is_negative() bool {
	return n.numerator.signum == -1
}

// scale_numerator returns a new Numeric with denominator, and a numerator that
// gives the same value (larger or smaller). denominator must be 10^x.
fn (n Numeric) scale_numerator(denominator big.Integer) Numeric {
	// The multiplication is before the division, so only the digits that do
	// not fit are lost. For example, 187/90 (~2.0777) -> (187*100)/90 = 207 ->
	// 207/100.
	numerator := (n.numerator * denominator) / n.denominator

	return new_numeric(n.typ, numerator, denominator)
}

// normalize_denominator changes the denominator of a NUMERIC or DECIMAL to
// 10^scale of typ. vsql does this after each operation. The value loses the
// digits after the scale.
//
// A NUMERIC or DECIMAL always has exactly the scale of its type: its value is a
// multiple of 10^-scale (ISO/IEC 9075-2:2023, 4.5.2 and 6.1 Syntax Rules 26
// and 27). The only difference between DECIMAL and NUMERIC is that the
// precision of DECIMAL can be larger. vsql does not use this, so only the names
// are different.
fn (n Numeric) normalize_denominator(typ Type) Numeric {
	denominator := pow10(int(typ.scale))
	if typ.typ in [.is_numeric, .is_decimal] && n.denominator != denominator {
		return n.scale_numerator(denominator)
	}

	// No scaling needed. Avoid any unnecessary math. With -autofree, the result is a
	// copy, so that the caller can free n and the result separately.
	$if autofree {
		return new_numeric(n.typ, n.numerator + big.zero_int, n.denominator + big.zero_int)
	}
	return n
}

// NumericPair is two numbers with the same denominator (see
// common_denominator). It is a struct, because -autofree does not free a local
// of a multi-return assignment (https://github.com/vlang/v/issues/34316).
struct NumericPair {
	a Numeric
	b Numeric
}

fn common_denominator(n1 Numeric, n2 Numeric) NumericPair {
	if n1.denominator == n2.denominator {
		return NumericPair{
			a: new_numeric(n1.typ, n1.numerator + big.zero_int, n1.denominator + big.zero_int)
			b: new_numeric(n2.typ, n2.numerator + big.zero_int, n2.denominator + big.zero_int)
		}
	}

	// Pick the highest scale for the result.
	typ := if n1.typ.scale > n2.typ.scale { n1.typ } else { n2.typ }

	return NumericPair{
		a: new_numeric(typ, n1.numerator * n2.denominator, n1.denominator * n2.denominator)
		b: new_numeric(typ, n2.numerator * n1.denominator, n2.denominator * n1.denominator)
	}
}

fn (n Numeric) compare(n2 Numeric) CompareResult {
	pair := common_denominator(n, n2)

	if pair.a.numerator < pair.b.numerator {
		return .is_less
	}

	if pair.a.numerator > pair.b.numerator {
		return .is_greater
	}

	return .is_equal
}

fn (n Numeric) equals(n2 Numeric) bool {
	pair := common_denominator(n, n2)

	return pair.a.numerator == pair.b.numerator
}

fn (n Numeric) less_than(n2 Numeric) bool {
	pair := common_denominator(n, n2)

	return pair.a.numerator < pair.b.numerator
}

fn (n Numeric) greater_than(n2 Numeric) bool {
	pair := common_denominator(n, n2)

	return pair.a.numerator > pair.b.numerator
}

fn (n Numeric) i64() i64 {
	return big_integer_to_i64(n.integer())
}

// big_integer_to_i64 converts an integer that is known to fit into an i64.
// vsql cannot use big.Integer.int(), because it returns only 32 bits.
fn big_integer_to_i64(n big.Integer) i64 {
	// Locals, because -autofree does not free a call result that is a
	// receiver, or a local string when the function returns a method result
	// of it (https://github.com/vlang/v/issues/33890).
	s := n.str()
	i := s.i64()
	return i
}

fn (n Numeric) integer() big.Integer {
	return n.numerator / n.denominator
}

fn (n Numeric) trunc() Numeric {
	// Locals, because -autofree does not free a call result that is a
	// receiver.
	s := n.str()
	integer := s.all_before('.')
	return new_numeric_from_string(integer)
}
