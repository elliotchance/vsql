module vsql

import math
import strings

// ISO/IEC 9075-2:2023, 6.31, <numeric value function>
//
// This file contains the numeric functions, such as ABS and MOD.

// POSITION(CHARACTER VARYING IN CHARACTER VARYING) INTEGER
fn func_position(_ FunctionContext, args []Value) !Value {
	// An empty string is found at the start of any string, even an empty one.
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 2.a
	if args[0].string_value() == '' {
		return new_integer_value(1)
	}

	s := args[1].string_value()
	index := s.index(args[0].string_value()) or { return new_integer_value(0) }

	// The position is counted in characters, not bytes.
	return new_integer_value(s[..index].len_utf8() + 1)
}

// new_position_expression is a <character position expression>, with the
// <char length units> of USING, or ''.
// The arguments are copies, because the caller frees a and b.
fn new_position_expression(a CharacterValueExpression, b CharacterValueExpression, using string) RoutineInvocation {
	return RoutineInvocation{
		function_name: 'POSITION'
		args:          [ValueExpression(CommonValueExpression(own_value(a))),
			ValueExpression(CommonValueExpression(own_value(b)))]
		using:         using
	}
}

// new_char_length_expression is a <char length expression>, with the <char
// length units> of USING, or ''.
// The argument is a copy, because the caller frees e.
fn new_char_length_expression(e CharacterValueExpression, using string) RoutineInvocation {
	return RoutineInvocation{
		function_name: 'CHAR_LENGTH'
		args:          [ValueExpression(CommonValueExpression(own_value(e)))]
		using:         using
	}
}

// POSITION(CHARACTER VARYING IN CHARACTER VARYING USING OCTETS) INTEGER, and
// with a CHARACTER LARGE OBJECT for either one. The position is counted in
// octets of the UTF-8 (see using_function).
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 2.b
fn func_octet_position(_ FunctionContext, args []Value) !Value {
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 2.a
	needle := args[0].string_value()
	if needle == '' {
		return new_integer_value(1)
	}

	index := args[1].string_value().index(needle) or { return new_integer_value(0) }

	return new_integer_value(index + 1)
}

// POSITION(BINARY VARYING IN BINARY VARYING) INTEGER, and with a BINARY LARGE
// OBJECT for either one. The position is counted in octets.
//
// ISO/IEC 9075-2:2023, 4.4.3.2, Other operators involving binary strings
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 3
fn func_binary_position(_ FunctionContext, args []Value) !Value {
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 3.a
	needle := args[0].string_value()
	if needle == '' {
		return new_integer_value(1)
	}

	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 3.b and 3.c
	index := args[1].string_value().index(needle) or { return new_integer_value(0) }

	return new_integer_value(index + 1)
}

// CHAR_LENGTH(CHARACTER VARYING) INTEGER
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 5.b
fn func_char_length(_ FunctionContext, args []Value) !Value {
	return new_integer_value(args[0].char_length())
}

// OCTET_LENGTH(CHARACTER VARYING) INTEGER, and for a binary string. The length
// of a large value is known without reading it.
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 6
fn func_octet_length(_ FunctionContext, args []Value) !Value {
	return new_integer_value(args[0].octet_length())
}

// UPPER(CHARACTER VARYING) CHARACTER VARYING
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 7.d.i and 7.e
fn func_upper(_ FunctionContext, args []Value) !Value {
	s := args[0].string_value()
	if s.is_pure_ascii() {
		text := s.to_upper_ascii()
		return new_varchar_value(text)
	}

	text := fold_normalize(s, replace_case_mappings(s, upper_case_mappings))
	return new_varchar_value(text)
}

// LOWER(CHARACTER VARYING) CHARACTER VARYING
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 7.d.ii and 7.e
fn func_lower(_ FunctionContext, args []Value) !Value {
	s := args[0].string_value()
	if s.is_pure_ascii() {
		text := s.to_lower_ascii()
		return new_varchar_value(text)
	}

	text := fold_normalize(s, replace_case_mappings(s, lower_case_mappings))
	return new_varchar_value(text)
}

// fold_normalize returns the result of a fold of s. If s is in NFC, the
// result is also in NFC. If not, vsql does not change the result.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 7.e
fn fold_normalize(s string, result string) string {
	if is_normalized_nfc(s) {
		return normalize_nfc(result)
	}

	return result
}

// CaseMapping replaces a character with one to three characters. The unused
// characters are zero.
struct CaseMapping {
	from rune
	to1  rune
	to2  rune
	to3  rune
}

// replace_case_mappings replaces each character that has a mapping, which may
// make the string longer.
fn replace_case_mappings(s string, mappings []CaseMapping) string {
	mut result := []rune{cap: s.len}
	for c in s.runes() {
		i := find_case_mapping(c, mappings)
		if i < 0 {
			result << c
			continue
		}

		m := mappings[i]
		result << m.to1
		if m.to2 != 0 {
			result << m.to2
		}
		if m.to3 != 0 {
			result << m.to3
		}
	}

	return result.string()
}

// write_case_mapping writes the mapping of c, or c if it does not have one.
fn write_case_mapping(mut sb strings.Builder, c rune, mappings []CaseMapping) {
	i := find_case_mapping(c, mappings)
	if i < 0 {
		sb.write_rune(c)
		return
	}

	m := unsafe { &mappings[i] }
	sb.write_rune(m.to1)
	if m.to2 != 0 {
		sb.write_rune(m.to2)
	}
	if m.to3 != 0 {
		sb.write_rune(m.to3)
	}
}

// find_case_mapping returns the index of the mapping for c, or -1 if c does not
// have one. The mappings are in the order of from.
fn find_case_mapping(c rune, mappings []CaseMapping) int {
	mut low := 0
	mut high := mappings.len - 1
	for low <= high {
		middle := (low + high) / 2
		from := mappings[middle].from
		if from == c {
			return middle
		}
		if from < c {
			low = middle + 1
		} else {
			high = middle - 1
		}
	}

	return -1
}

// ABS(DOUBLE PRECISION) DOUBLE PRECISION
fn func_abs(_ FunctionContext, args []Value) !Value {
	return new_double_precision_value(math.abs(args[0].f64_value()))
}

// ABS(NUMERIC) NUMERIC
fn func_abs_numeric(_ FunctionContext, args []Value) !Value {
	n := args[0].numeric_value()
	if n.is_negative() {
		return new_numeric_value_from_numeric(n.neg())
	}

	// A copy, because the caller frees args.
	return args[0].clone()
}

// ABS(DECIMAL) DECIMAL
fn func_abs_decimal(_ FunctionContext, args []Value) !Value {
	n := args[0].numeric_value()
	if n.is_negative() {
		return new_decimal_value_from_numeric(n.neg())
	}

	// A copy, because the caller frees args.
	return args[0].clone()
}

// ABS(SMALLINT) SMALLINT
// ABS(INTEGER) INTEGER
// ABS(BIGINT) BIGINT
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 8.c
fn func_abs_integer(_ FunctionContext, args []Value) !Value {
	x := args[0].int_value()
	if x >= 0 {
		return args[0]
	}

	// The smallest value of each type has no positive equivalent.
	if x == min_i64 {
		return sqlstate_22003()
	}
	check_integer_range(-x, args[0].typ.typ)!

	return match args[0].typ.typ {
		.is_smallint { new_smallint_value(i16(-x)) }
		.is_integer { new_integer_value(int(-x)) }
		else { new_bigint_value(-x) }
	}
}

// ABS(REAL) REAL
fn func_abs_real(_ FunctionContext, args []Value) !Value {
	return new_real_value(f32(math.abs(args[0].f64_value())))
}

// SIN(DOUBLE PRECISION) DOUBLE PRECISION
fn func_sin(_ FunctionContext, args []Value) !Value {
	return new_double_precision_value(math.sin(args[0].f64_value()))
}

// COS(DOUBLE PRECISION) DOUBLE PRECISION
fn func_cos(_ FunctionContext, args []Value) !Value {
	return new_double_precision_value(math.cos(args[0].f64_value()))
}

// TAN(DOUBLE PRECISION) DOUBLE PRECISION
fn func_tan(_ FunctionContext, args []Value) !Value {
	return new_double_precision_value(math.tan(args[0].f64_value()))
}

// SINH(DOUBLE PRECISION) DOUBLE PRECISION
fn func_sinh(_ FunctionContext, args []Value) !Value {
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 10.b.v
	return approximate_value(math.sinh(args[0].f64_value()), .is_double_precision)
}

// COSH(DOUBLE PRECISION) DOUBLE PRECISION
fn func_cosh(_ FunctionContext, args []Value) !Value {
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 10.b.vii
	return approximate_value(math.cosh(args[0].f64_value()), .is_double_precision)
}

// TANH(DOUBLE PRECISION) DOUBLE PRECISION
fn func_tanh(_ FunctionContext, args []Value) !Value {
	return new_double_precision_value(math.tanh(args[0].f64_value()))
}

// ASIN(DOUBLE PRECISION) DOUBLE PRECISION
fn func_asin(_ FunctionContext, args []Value) !Value {
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 10.b.ii.1
	if args[0].f64_value() < -1 || args[0].f64_value() > 1 {
		return sqlstate_22003()
	}

	return new_double_precision_value(math.asin(args[0].f64_value()))
}

// ACOS(DOUBLE PRECISION) DOUBLE PRECISION
fn func_acos(_ FunctionContext, args []Value) !Value {
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 10.b.i.1
	if args[0].f64_value() < -1 || args[0].f64_value() > 1 {
		return sqlstate_22003()
	}

	return new_double_precision_value(math.acos(args[0].f64_value()))
}

// ATAN(DOUBLE PRECISION) DOUBLE PRECISION
fn func_atan(_ FunctionContext, args []Value) !Value {
	return new_double_precision_value(math.atan(args[0].f64_value()))
}

// MOD(DOUBLE PRECISION, DOUBLE PRECISION) DOUBLE PRECISION
fn func_mod(_ FunctionContext, args []Value) !Value {
	if args[1].f64_value() == 0 {
		return sqlstate_22012() // division by zero
	}

	return new_double_precision_value(math.fmod(args[0].f64_value(), args[1].f64_value()))
}

// MOD(NUMERIC, NUMERIC) NUMERIC
fn func_mod_numeric(_ FunctionContext, args []Value) !Value {
	value := args[0].numeric_value()
	modulus := args[1].numeric_value()

	// Locals, because -autofree does not free a call result that is an argument.
	quotient := value.divide(modulus)!
	whole := quotient.trunc()
	multiple := whole.multiply(modulus)
	remainder := value.subtract(multiple)
	return new_numeric_value_from_numeric(remainder)
}

// MOD(SMALLINT, SMALLINT) SMALLINT
// MOD(INTEGER, INTEGER) INTEGER
// MOD(BIGINT, BIGINT) BIGINT
// (and the other combinations of integer types)
//
// The result has the sign of the dividend and the type of the divisor. The type
// can always hold the result, because the result is smaller than the divisor.
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 9
fn func_mod_integer(_ FunctionContext, args []Value) !Value {
	value := args[0].int_value()
	modulus := args[1].int_value()
	if modulus == 0 {
		return sqlstate_22012() // division by zero
	}

	// The remainder of a division by -1 is always 0, but min_i64 % -1
	// overflows.
	result := if modulus == -1 { i64(0) } else { value % modulus }

	return match args[1].typ.typ {
		.is_smallint { new_smallint_value(i16(result)) }
		.is_integer { new_integer_value(int(result)) }
		else { new_bigint_value(result) }
	}
}

// LOG(DOUBLE PRECISION, DOUBLE PRECISION) DOUBLE PRECISION
fn func_log(_ FunctionContext, args []Value) !Value {
	base := args[0].f64_value()
	x := args[1].f64_value()

	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 11.b and 11.c
	if x <= 0 || base <= 0 || base == 1 {
		return sqlstate_22003()
	}

	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 11.d
	//
	// vsql calculates bases 2 and 10 directly, so that LOG(10, 1000) is
	// exactly 3 (the same as LOG10(1000)), not 2.9999999999999996.
	result := if base == 2 {
		math.log2(x)
	} else if base == 10 {
		math.log10(x)
	} else {
		math.log(x) / math.log(base)
	}

	return new_double_precision_value(result)
}

// LOG10(DOUBLE PRECISION) DOUBLE PRECISION
fn func_log10(_ FunctionContext, args []Value) !Value {
	// LOG10(x) is LOG(10, x).
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 15
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 11.b
	if args[0].f64_value() <= 0 {
		return sqlstate_22003()
	}

	return new_double_precision_value(math.log10(args[0].f64_value()))
}

// LN(DOUBLE PRECISION) DOUBLE PRECISION
fn func_ln(_ FunctionContext, args []Value) !Value {
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 12.b
	if args[0].f64_value() <= 0 {
		return sqlstate_2201e()
	}

	return new_double_precision_value(math.log(args[0].f64_value()))
}

// EXP(DOUBLE PRECISION) DOUBLE PRECISION
fn func_exp(_ FunctionContext, args []Value) !Value {
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 13.b
	return approximate_nonzero_value(math.exp(args[0].f64_value()), .is_double_precision)
}

// SQRT(DOUBLE PRECISION) DOUBLE PRECISION
fn func_sqrt(_ FunctionContext, args []Value) !Value {
	// SQRT(x) is POWER(x, 0.5), so x cannot be negative.
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 19
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 14.e
	if args[0].f64_value() < 0 {
		return sqlstate_2201f()
	}

	return new_double_precision_value(math.sqrt(args[0].f64_value()))
}

// POWER(DOUBLE PRECISION, DOUBLE PRECISION) DOUBLE PRECISION
fn func_power(_ FunctionContext, args []Value) !Value {
	base := args[0].f64_value()
	exponent := args[1].f64_value()

	// A zero base cannot have a negative exponent, and a negative base needs a
	// whole number exponent.
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 14.b and 14.e
	if (base == 0 && exponent < 0) || (base < 0 && exponent != math.trunc(exponent)) {
		return sqlstate_2201f()
	}

	if base != 0 {
		return approximate_nonzero_value(math.pow(base, exponent), .is_double_precision)
	}

	return approximate_value(math.pow(base, exponent), .is_double_precision)
}

// FLOOR(DOUBLE PRECISION) DOUBLE PRECISION
fn func_floor(_ FunctionContext, args []Value) !Value {
	return new_double_precision_value(math.floor(args[0].f64_value()))
}

// FLOOR(NUMERIC) NUMERIC
fn func_floor_numeric(_ FunctionContext, args []Value) !Value {
	n := args[0].numeric_value()
	t := n.trunc()
	if n.is_negative() && !n.equals(t) {
		// Locals, because -autofree does not free a call result that is an
		// argument.
		one := new_numeric_from_string('1')
		lower := t.subtract(one)
		floor := lower.trunc()
		return new_numeric_value_from_numeric(floor)
	}

	return new_numeric_value_from_numeric(t)
}

// FLOOR(SMALLINT) SMALLINT
// FLOOR(INTEGER) INTEGER
// FLOOR(BIGINT) BIGINT
// CEIL(SMALLINT) SMALLINT
// CEIL(INTEGER) INTEGER
// CEIL(BIGINT) BIGINT
//
// An integer is already rounded. The result must have the radix of the
// argument, which is binary for SMALLINT, INTEGER and BIGINT (6.1, Syntax
// Rules, 30). Thus, it keeps the type of the argument, and is not a NUMERIC.
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 20.a
fn func_floor_integer(_ FunctionContext, args []Value) !Value {
	return args[0]
}

// WIDTH_BUCKET(NUMERIC, NUMERIC, NUMERIC, COUNT) COUNT
// WIDTH_BUCKET(DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, COUNT) COUNT
//
// The function divides the range between the bounds into count buckets of the
// same width, with numbers from 1. The result is the bucket of the operand:
//
// - The range includes the first bound but not the second.
// - An operand before the range is in bucket 0, and an operand after it is in
//   bucket count + 1.
// - The bounds can be in the two orders, so the buckets can also go down.
//
// vsql calculates the result exactly, also for approximate numbers. Thus, an
// operand never goes in the wrong bucket because vsql rounded a value. Then it
// casts the result to the type of the count. count + 1 can be out of range for
// that type (see RoutineInvocation.compile).
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 17
fn func_width_bucket(_ FunctionContext, args []Value) !Value {
	operand := args[0].as_numeric()!
	bound1 := args[1].as_numeric()!
	bound2 := args[2].as_numeric()!
	count := args[3].as_numeric()!
	if count.is_negative() || count.is_zero() || bound1.equals(bound2) {
		return sqlstate_2201g()
	}

	// The distance from the start of the range, and the width of the range, are
	// both positive when the operand is in the range.
	mut distance := operand.subtract(bound1)
	mut width := bound2.subtract(bound1)
	if bound1.greater_than(bound2) {
		distance = distance.neg()
		width = width.neg()
	}

	if distance.is_negative() {
		return new_numeric_value('0')
	}
	if !distance.less_than(width) {
		// Locals, because -autofree does not free a call result that is an
		// argument.
		one := new_numeric_from_string('1')
		next := count.add(one)
		return new_numeric_value_from_numeric(next)
	}

	// The quotient is not negative, so its truncation is the same as its
	// floor.
	bucket := count.multiply(distance).divide(width)!.trunc()

	return new_numeric_value_from_numeric(bucket.add(new_numeric_from_string('1')))
}

// CEIL(DOUBLE PRECISION) DOUBLE PRECISION
fn func_ceil(_ FunctionContext, args []Value) !Value {
	return new_double_precision_value(math.ceil(args[0].f64_value()))
}

// CEIL(NUMERIC) NUMERIC
fn func_ceil_numeric(_ FunctionContext, args []Value) !Value {
	n := args[0].numeric_value()
	t := n.trunc()
	if !n.is_negative() && !n.equals(t) {
		return new_numeric_value_from_numeric(t.add(new_numeric_from_string('1')))
	}

	return new_numeric_value_from_numeric(t)
}

// numeric_function_type returns the declared type of ABS, MOD, FLOOR, CEIL,
// ROUND, TRUNC and SIGN when they return an exact numeric (NUMERIC or
// DECIMAL). The type depends on the declared types of the arguments.
fn numeric_function_type(name string, return_type Type, arg_types []Type) Type {
	// A DECFLOAT has the largest precision of the DECFLOAT arguments (see
	// register_decfloat_funcs).
	if return_type.typ == .is_decfloat {
		return Type{ typ: .is_decfloat, size: decfloat_precision(arg_types) }
	}

	// A custom function can have no arguments. Then there is no first
	// argument to get the type from.
	if (return_type.typ != .is_numeric && return_type.typ != .is_decimal)
		|| arg_types.len == 0 {
		return return_type
	}

	p1, s1 := arg_types[0].exact_precision(), arg_types[0].scale

	match name {
		'ABS' {
			// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 11
			return Type{ typ: return_type.typ, size: p1, scale: s1 }
		}
		'MOD' {
			// The declared type is the type of the divisor, which must have a
			// scale of 0. vsql also permits a scale (V403-01, see
			// flag_mod_argument). Then the result has the larger scale of the
			// two, and it is less than the divisor. The precision is not more
			// than the maximum precision.
			//
			// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 12
			p2, s2 := arg_types[1].exact_precision(), arg_types[1].scale
			scale := if s1 > s2 { s1 } else { s2 }
			size := if p2 == 0 { 0 } else { p2 - s2 + scale }
			return Type{ typ: return_type.typ, size: math.min(size, max_numeric_precision), scale: scale }
		}
		'FLOOR', 'CEIL', 'CEILING' {
			// The precision is implementation-defined and the scale is 0. A fractional
			// part may need one more digit, such as CEIL(9.5) = 10.
			//
			// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 20.a
			size := if p1 == 0 || s1 == 0 { p1 } else { p1 - s1 + 1 }
			return Type{ typ: return_type.typ, size: size }
		}
		'SIGN' {
			// A vsql extension (V403-04), see func_sign_numeric.
			return Type{ typ: return_type.typ, size: 1 }
		}
		'ROUND', 'TRUNC' {
			// A vsql extension (V403-02 and V403-03), see rounding_function_type.
			return rounding_function_type(name, arg_types[0], if arg_types.len == 1 {
				?i64(0)
			} else {
				none
			})
		}
		'WIDTH_BUCKET' {
			// The declared type is that of the count, which must have a scale of 0.
			//
			// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 21
			count := arg_types[3]
			return Type{ typ: count.typ, size: count.exact_precision() }
		}
		else {
			return return_type
		}
	}
}

// exact_numeric_value is the exact numeric value of text, with the type typ.
fn exact_numeric_value(text string, typ Type) Value {
	// A local, because -autofree does not free a call result that is an
	// argument.
	value := new_numeric_value(text)
	return with_numeric_type(value, typ)
}

// with_numeric_type gives an exact numeric result of a function its declared
// type.
fn with_numeric_type(v Value, typ Type) Value {
	if v.is_null || (v.typ.typ != .is_numeric && v.typ.typ != .is_decimal) {
		return v.clone()
	}

	n := v.numeric_value()
	t := Type{ typ: v.typ.typ, size: typ.size, scale: typ.scale }
	if t.typ == .is_numeric {
		return new_numeric_value_from_numeric(new_numeric(t, n.numerator, n.denominator))
	}

	return new_decimal_value_from_numeric(new_numeric(t, n.numerator, n.denominator))
}

// extract_date_fields are the fields of EXTRACT that a DATE or TIMESTAMP has.
// Only YEAR, MONTH and DAY are in the standard, the rest are vsql extensions:
//
//   DOW     - the day of the week, from 0 (Sunday) to 6 (Saturday).
//   ISODOW  - the ISO 8601 day of the week, from 1 (Monday) to 7 (Sunday).
//   DOY     - the day of the year, from 1 to 366.
//   WEEK    - the ISO 8601 week, from 1 to 53.
//   ISOYEAR - the ISO 8601 year that WEEK is in, which can be the year before
//             or after for a date at the start or end of a year.
//   QUARTER - the quarter of the year, from 1 to 4.
//   EPOCH   - the seconds since 1970-01-01 00:00:00 UTC. A DATE or TIMESTAMP
//             without a time zone is taken to be UTC.
//   JULIAN  - the Julian Day Number, plus the fraction of the day since local
//             midnight for a TIMESTAMP (like PostgreSQL, not the astronomical
//             Julian date, which starts at noon).
//   CENTURY, DECADE and MILLENNIUM - the year 1 is in the first century and
//             millennium, so 2001 starts the 21st century and 3rd millennium.
//             DECADE is the year divided by 10.
const extract_date_fields = ['YEAR', 'MONTH', 'DAY', 'DOW', 'ISODOW', 'DOY', 'WEEK', 'ISOYEAR',
	'QUARTER', 'EPOCH', 'JULIAN', 'CENTURY', 'DECADE', 'MILLENNIUM']

// extract_time_fields are the fields of EXTRACT that a TIME or TIMESTAMP has.
// MILLISECONDS and MICROSECONDS are vsql extensions, the whole SECOND field
// (not only its fraction) times 1000 and 1000000.
const extract_time_fields = ['HOUR', 'MINUTE', 'SECOND', 'MILLISECONDS', 'MICROSECONDS']

// extract_time_zone_fields are the fields of EXTRACT that only a value WITH
// TIME ZONE has. TIMEZONE is a vsql extension, the time zone in seconds.
const extract_time_zone_fields = ['TIMEZONE_HOUR', 'TIMEZONE_MINUTE', 'TIMEZONE']

// julian_day_1970 is the Julian Day Number of 1970-01-01.
const julian_day_1970 = 2440588

// days_from_civil is the number of days from 1970-01-01 to a date of the
// proleptic Gregorian calendar, which is negative for an earlier date.
fn days_from_civil(year int, month int, day int) int {
	y := if month <= 2 { year - 1 } else { year }
	era := (if y >= 0 { y } else { y - 399 }) / 400
	yoe := y - era * 400
	mp := if month > 2 { month - 3 } else { month + 9 }
	doy := (153 * mp + 2) / 5 + day - 1
	doe := yoe * 365 + yoe / 4 - yoe / 100 + doy
	return era * 146097 + doe - 719468
}

// iso_day_of_week is the ISO 8601 day of the week of a day from
// days_from_civil, from 1 (Monday) to 7 (Sunday). 1970-01-01 is a Thursday.
fn iso_day_of_week(days int) int {
	return ((days + 3) % 7 + 7) % 7 + 1
}

// iso_week returns the ISO 8601 week of a date and the year that the week is
// in. A week is in the year that has its Thursday.
fn iso_week(year int, month int, day int) (int, int) {
	days := days_from_civil(year, month, day)
	thursday := days + 4 - iso_day_of_week(days)
	mut week_year := year
	if thursday < days_from_civil(year, 1, 1) {
		week_year--
	} else if thursday >= days_from_civil(year + 1, 1, 1) {
		week_year++
	}
	return (thursday - days_from_civil(week_year, 1, 1)) / 7 + 1, week_year
}

// epoch_string is whole seconds and a fraction from str_fractional_seconds
// (such as ".25", or "" for none) as a number. A negative number with a
// fraction is one second closer to zero, so -100 and .25 is -99.75.
fn epoch_string(seconds i64, fraction string) string {
	digits := fraction.trim_left('.')
	if seconds >= 0 || digits.trim_right('0') == '' {
		return '${seconds}${fraction}'
	}
	scale := u64(1) * u64(math.powi(10, digits.len))
	rest := (scale - digits.u64()).str()
	return '-${-(seconds + 1)}.${'0'.repeat(digits.len - rest.len)}${rest}'
}

// ExtractExpression is EXTRACT(field FROM source). source is a reference
// because a ValueExpression can contain an ExtractExpression, and V stores a
// sum type's value inline.
struct ExtractExpression {
	field  string
	source &ValueExpression
}

fn (e ExtractExpression) pstr(params map[string]Value) string {
	return 'EXTRACT(${e.field} FROM ${e.source.pstr(params)})'
}

// compile checks that the field is one of the fields of the source:
//
// - A DATE has YEAR, MONTH and DAY.
// - A TIME has HOUR, MINUTE and SECOND.
// - A TIMESTAMP has these six fields.
// - Only a TIME or TIMESTAMP WITH TIME ZONE has TIMEZONE_HOUR and
//   TIMEZONE_MINUTE.
//
// The result is an INTEGER, but SECOND is a NUMERIC with the fractional
// seconds precision of the source as its scale. A time zone field has the sign
// of the time zone, so -05:30 is -5 hours and -30 minutes.
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 6.a, 6.b, 7.a and 7.b
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 4.a, 4.b.i and 4.b.ii
fn (e ExtractExpression) compile(mut c Compiler) !BoundExpr {
	compiled := e.source.compile(mut c)!
	typ := compiled.typ
	mut expected := 'TIME WITH TIME ZONE or TIMESTAMP WITH TIME ZONE'
	mut allowed := [SQLType.is_time_with_time_zone, .is_timestamp_with_time_zone]
	if e.field !in extract_time_zone_fields && e.field !in extract_time_fields
		&& e.field !in extract_date_fields {
		return sqlstate_42601('EXTRACT has no field ${e.field}')
	}
	if e.field in extract_date_fields {
		expected = 'DATE or TIMESTAMP'
		allowed = [.is_date, .is_timestamp_without_time_zone, .is_timestamp_with_time_zone]
	} else if e.field in extract_time_fields {
		expected = 'TIME or TIMESTAMP'
		allowed = [.is_time_without_time_zone, .is_time_with_time_zone,
			.is_timestamp_without_time_zone, .is_timestamp_with_time_zone]
	}
	// A primary datetime field of an interval (see extract_interval).
	if typ.typ.is_interval() && e.field in ['YEAR', 'MONTH', 'DAY', 'HOUR', 'MINUTE', 'SECOND'] {
		return e.compile_interval(mut c, compiled)!
	}
	if e.field in ['YEAR', 'MONTH', 'DAY', 'HOUR', 'MINUTE', 'SECOND'] {
		expected = expected.replace(' or ', ', ') + ' or INTERVAL'
	}
	if typ.typ !in allowed {
		return sqlstate_42804('in EXTRACT(${e.field} FROM ...)', expected, typ.str())
	}

	return_type := if e.field == 'SECOND' {
		new_type('NUMERIC', typ.size + 2, i16(typ.size))
	} else if e.field == 'EPOCH' {
		new_type('NUMERIC', typ.size + 12, i16(typ.size))
	} else if e.field == 'JULIAN' {
		// A DATE is a whole day. The fraction of a day of a TIMESTAMP is cut
		// to 12 places, which is enough to tell microseconds apart.
		if typ.typ == .is_date { new_type('NUMERIC', 7, 0) } else { new_type('NUMERIC', 19, 12) }
	} else if e.field == 'MILLISECONDS' {
		scale := if typ.size > 3 { typ.size - 3 } else { 0 }
		new_type('NUMERIC', 5 + scale, i16(scale))
	} else {
		new_type('INTEGER', 0, 0)
	}

	// A local, because -autofree does not free a string that is an
	// argument (bound_expr copies it).
	bound_op := 'EXTRACT ${e.field}'
	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [compiled]
	// A local and assignments, and not a struct update of the call. -autofree
	// frees the result of the call after a struct update copies its fields.
	mut bound := bound_expr(bound_op, return_type, literal_args, ExtractData{e.field, return_type},
		eval_extract)
	unsafe {
		bound.constant = compiled.constant
	}
	// The check of fold, then fold_always, because -autofree does not free
	// the receiver of fold (fold can return it).
	if c.folds_expr(bound) {
		return bound.fold_always(mut c)
	}

	return bound
}

struct ExtractData {
	field       string
	return_type Type
}

fn eval_extract(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as ExtractData)
	value := e.args[0].eval(mut conn, data, params)!
	if value.is_null {
		return Value{
			typ:     d.return_type
			is_null: true
		}
	}

	t := value.time_value()
	return match d.field {
		'YEAR' {
			new_integer_value(t.t.year)
		}
		'MONTH' {
			new_integer_value(t.t.month)
		}
		'DAY' {
			new_integer_value(t.t.day)
		}
		'HOUR' {
			new_integer_value(t.t.hour)
		}
		'MINUTE' {
			new_integer_value(t.t.minute)
		}
		'SECOND' {
			seconds := '${t.t.second}${t.str_fractional_seconds(d.return_type.scale)}'
			exact_numeric_value(seconds, d.return_type)
		}
		'DOW' {
			new_integer_value(iso_day_of_week(days_from_civil(t.t.year, t.t.month,
				t.t.day)) % 7)
		}
		'ISODOW' {
			new_integer_value(iso_day_of_week(days_from_civil(t.t.year, t.t.month,
				t.t.day)))
		}
		'DOY' {
			new_integer_value(days_from_civil(t.t.year, t.t.month, t.t.day) - days_from_civil(t.t.year,
				1, 1) + 1)
		}
		'WEEK' {
			week, _ := iso_week(t.t.year, t.t.month, t.t.day)
			new_integer_value(week)
		}
		'ISOYEAR' {
			_, year := iso_week(t.t.year, t.t.month, t.t.day)
			new_integer_value(year)
		}
		'QUARTER' {
			new_integer_value((t.t.month - 1) / 3 + 1)
		}
		'EPOCH' {
			seconds := i64(days_from_civil(t.t.year, t.t.month, t.t.day)) * 86400 +
				t.t.hour * 3600 + t.t.minute * 60 + t.t.second - i64(t.time_zone) * 60
			fraction := t.str_fractional_seconds(d.return_type.scale)
			epoch := epoch_string(seconds, fraction)
			exact_numeric_value(epoch, d.return_type)
		}
		'JULIAN' {
			day := i64(days_from_civil(t.t.year, t.t.month, t.t.day)) + julian_day_1970
			if d.return_type.scale == 0 {
				whole_day := day.str()
				exact_numeric_value(whole_day, d.return_type)
			} else {
				micros := (i64(t.t.hour) * 3600 + t.t.minute * 60 + t.t.second) * 1000000 +
					t.t.nanosecond / 1000
				// The fraction of the day to 12 places, which is
				// micros * 10^12 / (86400 * 10^6).
				fraction := micros * 1000000 / 86400
				date := '${day}.${fraction:012}'
				exact_numeric_value(date, d.return_type)
			}
		}
		'CENTURY' {
			new_integer_value((t.t.year + 99) / 100)
		}
		'DECADE' {
			new_integer_value(t.t.year / 10)
		}
		'MILLENNIUM' {
			new_integer_value((t.t.year + 999) / 1000)
		}
		'MILLISECONDS' {
			// Locals, and append_string to free the old value, because
			// -autofree does not free a slice of a temporary, or the old value
			// of "+=".
			micros := t.str_fractional_seconds(6)
			millis := micros.substr(1, 4)
			whole := t.t.second * 1000 + millis.int()
			mut ms := '${whole}'
			if d.return_type.scale > 0 {
				fraction := micros.substr(4, 4 + d.return_type.scale)
				ms = append_string(ms, '.', fraction)
			}
			exact_numeric_value(ms, d.return_type)
		}
		'MICROSECONDS' {
			new_integer_value(t.t.second * 1000000 + t.t.nanosecond / 1000)
		}
		'TIMEZONE' {
			new_integer_value(int(t.time_zone) * 60)
		}
		'TIMEZONE_HOUR' {
			new_integer_value(t.time_zone / 60)
		}
		else {
			new_integer_value(t.time_zone % 60)
		}
	}
}

// compile_interval is EXTRACT of a primary datetime field from an interval,
// which must be one of its fields. The start field is the whole number of that
// field (such as 25 for HOUR of INTERVAL '25' HOUR). Each other field is less
// than the field before it. The result has the sign of the interval. It is an
// INTEGER, but SECOND is a NUMERIC with the fractional seconds precision of the
// interval as its scale.
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 6.a, 7.a and 7.b
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 4.a
fn (e ExtractExpression) compile_interval(mut c Compiler, compiled BoundExpr) !BoundExpr {
	q := compiled.typ.interval_qualifier()
	field := interval_field_from_string(e.field)
	if int(field) < int(q.start) || int(field) > int(q.end) {
		return sqlstate_42804('in EXTRACT(${e.field} FROM ...)', 'an interval with ${e.field}',
			compiled.typ.str())
	}

	return_type := if field == .second {
		digits := if q.start == .second { q.leading_precision } else { 2 }
		new_type('NUMERIC', digits + q.fractional_precision, i16(q.fractional_precision))
	} else {
		new_type('INTEGER', 0, 0)
	}

	// A local, because -autofree does not free a string that is an
	// argument (bound_expr copies it).
	bound_op := 'EXTRACT INTERVAL ${e.field}'
	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [compiled]
	// A local and assignments, and not a struct update of the call. -autofree
	// frees the result of the call after a struct update copies its fields.
	mut bound := bound_expr(bound_op, return_type, literal_args, ExtractIntervalData{q, field, return_type},
		eval_extract_interval)
	unsafe {
		bound.constant = compiled.constant
	}
	// The check of fold, then fold_always, because -autofree does not free
	// the receiver of fold (fold can return it).
	if c.folds_expr(bound) {
		return bound.fold_always(mut c)
	}

	return bound
}

struct ExtractIntervalData {
	q           IntervalQualifier
	field       IntervalField
	return_type Type
}

fn eval_extract_interval(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as ExtractIntervalData)
	value := e.args[0].eval(mut conn, data, params)!
	if value.is_null {
		return Value{
			typ:     d.return_type
			is_null: true
		}
	}

	return extract_interval(value.int_value(), d.q, d.field, d.return_type)
}

// extract_interval is the field of the interval x (a number of months or
// microseconds), see ExtractExpression.compile_interval.
fn extract_interval(x i64, q IntervalQualifier, field IntervalField, return_type Type) Value {
	if field == .year {
		return new_integer_value(int(x / 12))
	}
	if field == .month {
		return new_integer_value(int(if q.start == .month { x } else { x % 12 }))
	}

	// The microseconds of the field and every field after it.
	rest := if field == q.start {
		x
	} else {
		x % (match field {
			.hour { day_period }
			.minute { hour_period }
			else { minute_period }
		})
	}
	if field != .second {
		return new_integer_value(int(rest / field.micros()))
	}

	sign := if rest < 0 { '-' } else { '' }
	abs := if rest < 0 { -rest } else { rest }
	mut seconds := '${sign}${abs / second_period}'
	if return_type.scale > 0 {
		// Locals, and append_string to free the old value, because -autofree
		// does not free a slice of a temporary, or the old value of "+=".
		digits := '${abs % second_period:06}'
		fraction := digits.substr(0, return_type.scale)
		seconds = append_string(seconds, '.', fraction)
	}

	return exact_numeric_value(seconds, return_type)
}

// register_numeric_value_funcs registers the <numeric value function>s that
// are called like functions.
fn register_numeric_value_funcs(mut conn Connection) ! {
	double_precision := Type{ typ: SQLType.is_double_precision }
	integer := Type{ typ: SQLType.is_integer }
	varchar := Type{ typ: SQLType.is_varchar }
	numeric := Type{ typ: SQLType.is_numeric }
	smallint := Type{ typ: SQLType.is_smallint }
	bigint := Type{ typ: SQLType.is_bigint }
	real := Type{ typ: SQLType.is_real }
	decimal := Type{ typ: SQLType.is_decimal }
	varbinary := Type{ typ: SQLType.is_varbinary }
	blob := Type{ typ: SQLType.is_blob }
	clob := Type{ typ: SQLType.is_clob }

	// Scalar functions. The trigonometric functions, LOG, LN, EXP, POWER and SQRT
	// return a DOUBLE PRECISION (the approximate numeric type is
	// implementation-defined), and so do FLOOR and CEIL of an approximate number.
	// None of them are called with a NULL argument, the result is NULL.
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 13.b, 14.b and 16-18
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 20.b
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 1.b
	conn.register_func(Func{'ABS', [double_precision], false, func_abs, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'ABS', [numeric], false, func_abs_numeric, numeric, false, true, [], [], false})!
	conn.register_func(Func{'ABS', [decimal], false, func_abs_decimal, decimal, false, true, [], [], false})!
	conn.register_func(Func{'ABS', [smallint], false, func_abs_integer, smallint, false, true, [], [], false})!
	conn.register_func(Func{'ABS', [integer], false, func_abs_integer, integer, false, true, [], [], false})!
	conn.register_func(Func{'ABS', [bigint], false, func_abs_integer, bigint, false, true, [], [], false})!
	conn.register_func(Func{'ABS', [real], false, func_abs_real, real, false, true, [], [], false})!
	conn.register_func(Func{'ACOS', [double_precision], false, func_acos, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'ASIN', [double_precision], false, func_asin, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'ATAN', [double_precision], false, func_atan, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'CEIL', [double_precision], false, func_ceil, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'CEIL', [numeric], false, func_ceil_numeric, numeric, false, true, [], [], false})!
	conn.register_func(Func{'CEIL', [smallint], false, func_floor_integer, smallint, false, true, [], [], false})!
	conn.register_func(Func{'CEIL', [integer], false, func_floor_integer, integer, false, true, [], [], false})!
	conn.register_func(Func{'CEIL', [bigint], false, func_floor_integer, bigint, false, true, [], [], false})!
	conn.register_func(Func{'CEILING', [double_precision], false, func_ceil, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'CEILING', [numeric], false, func_ceil_numeric, numeric, false, true, [], [], false})!
	conn.register_func(Func{'CEILING', [smallint], false, func_floor_integer, smallint, false, true, [], [], false})!
	conn.register_func(Func{'CEILING', [integer], false, func_floor_integer, integer, false, true, [], [], false})!
	conn.register_func(Func{'CEILING', [bigint], false, func_floor_integer, bigint, false, true, [], [], false})!
	conn.register_func(Func{'CHARACTER_LENGTH', [varchar], false, func_char_length, integer, false, true, [], [], false})!
	conn.register_func(Func{'CHAR_LENGTH', [varchar], false, func_char_length, integer, false, true, [], [], false})!
	// POSITION, CHAR_LENGTH, OCTET_LENGTH, LOWER and UPPER of a CHARACTER LARGE
	// OBJECT are Feature T050, and OCTET_LENGTH is also T047. The length of a
	// large value is known without reading it.
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Conformance Rules, 7 and 8
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 17
	conn.register_func(Func{'CHARACTER_LENGTH', [clob], false, func_char_length, integer, false, true, ['T050'], [], false})!
	conn.register_func(Func{'CHAR_LENGTH', [clob], false, func_char_length, integer, false, true, ['T050'], [], false})!
	clob_octet_length := ['T047', 'T050']
	conn.register_func(Func{'OCTET_LENGTH', [clob], false, func_octet_length, integer, false, true, clob_octet_length, [], false})!
	conn.register_func(Func{'POSITION', [varchar, clob], false, func_position, integer, false, true, ['T050'], [], false})!
	conn.register_func(Func{'POSITION', [clob, varchar], false, func_position, integer, false, true, ['T050'], [], false})!
	conn.register_func(Func{'POSITION', [clob, clob], false, func_position, integer, false, true, ['T050'], [], false})!
	conn.register_func(Func{'COS', [double_precision], false, func_cos, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'COSH', [double_precision], false, func_cosh, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'EXP', [double_precision], false, func_exp, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'FLOOR', [double_precision], false, func_floor, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'FLOOR', [numeric], false, func_floor_numeric, numeric, false, true, [], [], false})!
	conn.register_func(Func{'FLOOR', [smallint], false, func_floor_integer, smallint, false, true, [], [], false})!
	conn.register_func(Func{'FLOOR', [integer], false, func_floor_integer, integer, false, true, [], [], false})!
	conn.register_func(Func{'FLOOR', [bigint], false, func_floor_integer, bigint, false, true, [], [], false})!
	conn.register_func(Func{'LN', [double_precision], false, func_ln, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'LOG', [double_precision, double_precision], false, func_log, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'LOG10', [double_precision], false, func_log10, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'MOD', [double_precision, double_precision], false, func_mod, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'MOD', [numeric, numeric], false, func_mod_numeric, numeric, false, true, [], [], false})!
	// The result of MOD has the type of the divisor, so there is one for each
	// combination of integer types.
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 12.b
	for dividend in [smallint, integer, bigint] {
		for divisor in [smallint, integer, bigint] {
			conn.register_func(Func{'MOD', [dividend, divisor], false, func_mod_integer, divisor, false, true, [], [], false})!
		}
	}
	conn.register_func(Func{'OCTET_LENGTH', [varchar], false, func_octet_length, integer, false, true, [], [], false})!
	// A binary string (and a BINARY is a BINARY VARYING, see find_function) has
	// a length in octets, and a <binary position expression> finds one binary
	// string in another. A BINARY LARGE OBJECT needs Feature T047 for both, and
	// otherwise the <binary position expression> is T021 (either one is
	// enough).
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Conformance Rules, 6 and 8
	conn.register_func(Func{'OCTET_LENGTH', [varbinary], false, func_octet_length, integer, false, true, [], [], false})!
	conn.register_func(Func{'OCTET_LENGTH', [blob], false, func_octet_length, integer, false, true, ['T047'], [], false})!
	conn.register_func(Func{'POSITION', [varchar, varchar], false, func_position, integer, false, true, [], [], false})!
	conn.register_func(Func{'POSITION', [varbinary, varbinary], false, func_binary_position, integer, false, true, ['T021'], [], false})!
	conn.register_func(Func{'POSITION', [varbinary, blob], false, func_binary_position, integer, false, true, ['T047'], [], false})!
	conn.register_func(Func{'POSITION', [blob, varbinary], false, func_binary_position, integer, false, true, ['T047'], [], false})!
	conn.register_func(Func{'POSITION', [blob, blob], false, func_binary_position, integer, false, true, ['T047'], [], false})!
	conn.register_func(Func{'POWER', [double_precision, double_precision], false, func_power, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'SIN', [double_precision], false, func_sin, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'SINH', [double_precision], false, func_sinh, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'SQRT', [double_precision], false, func_sqrt, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'TAN', [double_precision], false, func_tan, double_precision, false, true, [], [], false})!
	conn.register_func(Func{'TANH', [double_precision], false, func_tanh, double_precision, false, true, [], [], false})!
	// The operand and bounds of WIDTH_BUCKET are exact (NUMERIC) or approximate
	// (DOUBLE PRECISION). The result has the type of the count, which must be an
	// exact numeric (see numeric_function_type). Thus, there is a function for
	// each pair.
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 21
	for operand in [numeric, double_precision] {
		for count in [smallint, integer, bigint, numeric] {
			conn.register_func(Func{'WIDTH_BUCKET', [operand, operand, operand, count], false, func_width_bucket, count, false, true, [], [], false})!
		}
	}
}

// is_numeric_value_function reports whether a token is the start of a
// <numeric value function>.
fn is_numeric_value_function(token int) bool {
	return token in [token_position, token_char_length, token_character_length, token_octet_length,
		token_abs, token_mod, token_sin, token_cos, token_tan, token_sinh, token_cosh, token_tanh,
		token_asin, token_acos, token_atan, token_log, token_log10, token_ln, token_exp, token_power,
		token_sqrt, token_floor, token_ceil, token_ceiling, token_width_bucket, token_extract,
		token_occurrences_regex, token_position_regex]
}

// numeric_value_function is a <numeric value function>. The functions that are
// in a feature are flagged with it, and EXTRACT is flagged with F052 (and the
// feature of its field).
fn (mut p Parser) numeric_value_function() !NumericPrimary {
	token := p.peek()
	name := p.keyword()
	p.pos++
	p.expect(token_operator_left_paren)!
	mut args := []ValueExpression{}
	match token {
		token_position {
			a := p.character_value_expression()!
			p.expect(token_in)!
			b := p.character_value_expression()!
			units := if p.accept(token_using) { p.numeric_char_length_units()! } else { '' }
			p.expect(token_operator_right_paren)!
			return NumericPrimary(new_position_expression(a, b, units))
		}
		token_occurrences_regex {
			// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Conformance Rules, 21
			p.flag('F842')
			return NumericPrimary(p.regex_function(name)!)
		}
		token_position_regex {
			// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Conformance Rules, 23
			p.flag('F843')
			return NumericPrimary(p.regex_function(name)!)
		}
		token_char_length, token_character_length {
			e := p.character_value_expression()!
			units := if p.accept(token_using) { p.numeric_char_length_units()! } else { '' }
			p.expect(token_operator_right_paren)!
			return NumericPrimary(new_char_length_expression(e, units))
		}
		token_octet_length {
			// Each operand is a local, because -autofree does not free a call
			// result that is cast.
			operand := p.character_value_expression()!
			args << ValueExpression(CommonValueExpression(operand))
		}
		token_extract {
			return NumericPrimary(p.extract_expression()!)
		}
		token_mod, token_log, token_power {
			first := p.numeric_value_expression()!
			args << ValueExpression(CommonValueExpression(first))
			p.expect(token_operator_comma)!
			second := p.numeric_value_expression()!
			args << ValueExpression(CommonValueExpression(second))
		}
		token_width_bucket {
			first := p.numeric_value_expression()!
			args << ValueExpression(CommonValueExpression(first))
			for _ in 0 .. 3 {
				p.expect(token_operator_comma)!
				operand := p.numeric_value_expression()!
				args << ValueExpression(CommonValueExpression(operand))
			}
		}
		else {
			operand := p.numeric_value_expression()!
			args << ValueExpression(CommonValueExpression(operand))
		}
	}
	p.expect(token_operator_right_paren)!

	if token == token_mod {
		for arg in args {
			p.flag_mod_argument((arg as CommonValueExpression) as NumericValueExpression)
		}
	}
	feature := match token {
		token_abs, token_mod { 'T441' }
		token_sin, token_cos, token_tan, token_sinh, token_cosh, token_tanh, token_asin,
		token_acos,
		token_atan {
			'T622'
		}
		token_log { 'T623' }
		token_log10 { 'T624' }
		token_ln, token_exp, token_power, token_sqrt, token_floor, token_ceil, token_ceiling {
			'T621'
		}
		token_width_bucket { 'T612' }
		else { '' }
	}
	if feature != '' {
		p.flag(feature)
	}

	return NumericPrimary(RoutineInvocation{
		function_name: if token == token_ceil { 'CEILING' } else { name }
		args:          args
	})
}

// numeric_char_length_units is CHARACTERS or OCTETS, after USING.
fn (mut p Parser) numeric_char_length_units() !string {
	if p.peek() !in [token_characters, token_octets] {
		return unhandled()
	}
	p.pos++

	return token_labels[p.tokens[p.pos - 1].token]
}

// extract_field is the <extract field> of EXTRACT. Other fields are
// identifiers, which are upper case if they are not delimited.
fn (mut p Parser) extract_field() !string {
	match p.peek() {
		token_year, token_month, token_day, token_hour, token_minute, token_second,
		token_timezone_hour, token_timezone_minute {
			name := p.keyword()
			p.pos++
			return name
		}
		token_literal_identifier {
			name := p.tokens[p.pos].identifier(p.text)
			p.pos++
			return if name.starts_with('"') { name } else { upper_case_identifier(name) }
		}
		else {
			return unhandled()
		}
	}
}

// RegexFunction is a regex function that has the same syntax as
// OCCURRENCES_REGEX, POSITION_REGEX, SUBSTRING_REGEX or TRANSLATE_REGEX:
//
//   OCCURRENCES_REGEX(pattern [ FLAG flag ] IN subject [ FROM start ]
//     [ USING { CHARACTERS | OCTETS } ])
//   POSITION_REGEX([ START | AFTER ] pattern [ FLAG flag ] IN subject
//     [ FROM start ] [ USING { CHARACTERS | OCTETS } ]
//     [ OCCURRENCE occurrence ] [ GROUP group ])
//   SUBSTRING_REGEX(pattern [ FLAG flag ] IN subject [ FROM start ]
//     [ USING { CHARACTERS | OCTETS } ] [ OCCURRENCE occurrence ]
//     [ GROUP group ])
//   TRANSLATE_REGEX(pattern [ FLAG flag ] IN subject [ WITH replacement ]
//     [ FROM start ] [ USING { CHARACTERS | OCTETS } ]
//     [ OCCURRENCE { occurrence | ALL } ])
//
// The pattern is an XQuery regular expression (see parse_xquery_regex). The
// expressions are references, because a CharacterValueExpression can contain
// a RegexFunction, and V keeps the value of a sum type inline.
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Format
struct RegexFunction {
	name    string
	pattern &CharacterValueExpression
	flag    ?&CharacterValueExpression
	subject &CharacterValueExpression
	from    ?&NumericValueExpression
	// CHARACTERS or OCTETS, or '' without USING, which is CHARACTERS.
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 3.d.ii
	using string
	// START or AFTER for POSITION_REGEX, or '' without them, which is START.
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 4.b
	position   string
	occurrence ?&NumericValueExpression
	group      ?&NumericValueExpression
	// The replacement of TRANSLATE_REGEX.
	replacement ?&CharacterValueExpression
	// all is true for TRANSLATE_REGEX with OCCURRENCE ALL.
	all bool
}

fn (e RegexFunction) pstr(params map[string]Value) string {
	mut s := '${e.name}('
	if e.position != '' {
		s += '${e.position} '
	}
	s += e.pattern.pstr(params)
	if flag := e.flag {
		s += ' FLAG ${flag.pstr(params)}'
	}
	s += ' IN ${e.subject.pstr(params)}'
	if replacement := e.replacement {
		s += ' WITH ${replacement.pstr(params)}'
	}
	if from := e.from {
		s += ' FROM ${from.pstr(params)}'
	}
	if e.using != '' {
		s += ' USING ${e.using}'
	}
	if occurrence := e.occurrence {
		s += ' OCCURRENCE ${occurrence.pstr(params)}'
	}
	if e.all {
		s += ' OCCURRENCE ALL'
	}
	if group := e.group {
		s += ' GROUP ${group.pstr(params)}'
	}

	return s + ')'
}

// regex_function is the operands of a regex function, and its right
// parenthesis. The parser has read the "(".
//
// - USING is Feature F846.
// - A pattern, a flag or a replacement that is not a literal or a dynamic
//   parameter is Feature F847.
//
// START and AFTER are only for POSITION_REGEX. A pattern can start with a
// column named AFTER, so AFTER before IN or FLAG is the pattern.
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Conformance Rules, 22, 24 and 25
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 15 and 16
fn (mut p Parser) regex_function(name string) !RegexFunction {
	mut position := ''
	if name == 'POSITION_REGEX' && p.peek() in [token_start, token_after]
		&& p.peek_at(1) !in [token_in, token_flag, token_operator_double_pipe] {
		position = p.keyword()
		p.pos++
	}
	pattern := p.box_result[CharacterValueExpression](p.character_value_expression()!)
	mut flag := ?&CharacterValueExpression(none)
	if p.accept(token_flag) {
		flag = p.box_result[CharacterValueExpression](p.character_value_expression()!)
	}
	p.expect(token_in)!
	subject := p.box_result[CharacterValueExpression](p.character_value_expression()!)
	mut replacement := ?&CharacterValueExpression(none)
	if name == 'TRANSLATE_REGEX' && p.accept(token_with) {
		replacement = p.box_result[CharacterValueExpression](p.character_value_expression()!)
	}
	mut from := ?&NumericValueExpression(none)
	if p.accept(token_from) {
		from = p.box_result(p.numeric_value_expression()!)
	}
	units := if p.accept(token_using) { p.numeric_char_length_units()! } else { '' }
	mut occurrence := ?&NumericValueExpression(none)
	mut group := ?&NumericValueExpression(none)
	mut all := false
	if name == 'TRANSLATE_REGEX' && p.accept(token_occurrence) {
		all = p.accept(token_all)
		if !all {
			occurrence = p.box_result(p.numeric_value_expression()!)
		}
	}
	if name in ['POSITION_REGEX', 'SUBSTRING_REGEX'] {
		if p.accept(token_occurrence) {
			occurrence = p.box_result(p.numeric_value_expression()!)
		}
		if p.accept(token_group) {
			group = p.box_result(p.numeric_value_expression()!)
		}
	}
	p.expect(token_operator_right_paren)!

	if units != '' {
		p.flag('F846')
	}
	mut operands := [pattern]
	if f := flag {
		operands << f
	}
	if r := replacement {
		operands << r
	}
	if operands.any(!is_character_value_specification(it)) {
		p.flag('F847')
	}

	return RegexFunction{
		name:        name
		pattern:     pattern
		flag:        flag
		subject:     subject
		from:        from
		using:       units
		position:    position
		occurrence:  occurrence
		group:       group
		replacement: replacement
		all:         all
	}
}

// compile checks the operands of a regex function:
//
// - The pattern, the flag, the subject and the replacement must be character
//   strings. A dynamic parameter is a CHARACTER VARYING.
// - The start position must be an exact numeric with scale 0. A dynamic
//   parameter is a NUMERIC. So must the occurrence and the group.
//
// The result is an INTEGER, or a string for SUBSTRING_REGEX and
// TRANSLATE_REGEX.
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 1, 3.a and 3.b
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 4.a, 4.c, 4.d, 4.f and 4.g
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 7, 8.a, 8.c, 8.d and 8.e
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 12.a to 12.e
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxxvi and 5.a.xxxvii
fn (e RegexFunction) compile(mut c Compiler) !BoundExpr {
	varchar := Type{ typ: .is_varchar }
	pattern := c.compile_typed(e.pattern, varchar)!
	mut flag := ValueSpecification(new_varchar_value('')).compile(mut c)!
	mut signature := '${e.name}(${pattern.typ}'
	if f := e.flag {
		flag = c.compile_typed(f, varchar)!
		signature += ' FLAG ${flag.typ}'
	}
	subject := c.compile_typed(e.subject, varchar)!
	signature += ' IN ${subject.typ}'
	mut replacement := ValueSpecification(new_varchar_value('')).compile(mut c)!
	if r := e.replacement {
		replacement = c.compile_typed(r, varchar)!
		signature += ' WITH ${replacement.typ}'
	}
	signature += ')'
	mut regex_args := [pattern, flag, subject]
	if [pattern, flag, subject, replacement].any(!it.typ.typ.is_string()) {
		return sqlstate_42883('function does not exist: ${signature}')
	}

	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 3.c
	mut from := ValueSpecification(new_integer_value(1)).compile(mut c)!
	if f := e.from {
		typed := c.compile_typed(f, position_parameter_type)!
		check_substring_argument(e.name, 'start position', f, typed.typ)!
		from = f.compile(mut c)!
	}
	regex_args << from
	if e.name == 'OCCURRENCES_REGEX' {
		return bound_expr(e.op(), Type{ typ: .is_integer }, regex_args, RegexData{
			name:   e.name
			octets: e.using == 'OCTETS'
		}, eval_occurrences_regex)
	}

	regex_args << c.regex_number(e.name, 'regex occurrence', e.occurrence, 1)!
	if e.name == 'TRANSLATE_REGEX' {
		regex_args << replacement
		typ := e.translate_regex_type(subject.typ)!
		// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 12.c
		all := if _ := e.occurrence { false } else { true }
		return bound_expr(e.op(), typ, regex_args, RegexData{
			name:   e.name
			octets: e.using == 'OCTETS'
			all:    all
			typ:    typ
		}, eval_translate_regex)
	}
	regex_args << c.regex_number(e.name, 'regex capture group', e.group, 0)!
	if e.name == 'SUBSTRING_REGEX' {
		// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 8.f
		typ := varying_string_type(e.name, subject.typ)!
		return bound_expr(e.op(), typ, regex_args, RegexData{
			name:   e.name
			octets: e.using == 'OCTETS'
			typ:    typ
		}, eval_substring_regex)
	}

	return bound_expr(e.op(), Type{ typ: .is_integer }, regex_args, RegexData{
		name:   e.name
		octets: e.using == 'OCTETS'
		after:  e.position == 'AFTER'
	}, eval_position_regex)
}

// op is the op of a regex function (see BoundExpr.op).
fn (e RegexFunction) op() string {
	mut op := e.name
	if e.position != '' {
		op += ' ${e.position}'
	}
	if e.using != '' {
		op += ' USING ${e.using}'
	}
	if e.all {
		op += ' OCCURRENCE ALL'
	}

	return op
}

// translate_regex_type is the type of the result of TRANSLATE_REGEX. Without a
// replacement (or with the literal ''), it is the same as SUBSTRING_REGEX.
// Otherwise, the result can be longer than the subject. Thus, it is a
// CHARACTER VARYING or a CHARACTER LARGE OBJECT with no maximum length (IL047).
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 12.f
fn (e RegexFunction) translate_regex_type(subject Type) !Type {
	typ := varying_string_type(e.name, subject)!
	if r := e.replacement {
		if !is_zero_length_literal(r) {
			return Type{ typ: typ.typ }
		}
	}

	return typ
}

// is_zero_length_literal is true if an expression is the literal ''.
fn is_zero_length_literal(e CharacterValueExpression) bool {
	primary := primary_of(RowValueConstructorPredicand(CommonValueExpression(e))) or {
		return false
	}
	if primary is ValueSpecification {
		if primary is Value {
			return !primary.is_null && primary.typ.typ.is_string() && primary.string_value() == ''
		}
	}

	return false
}

// regex_number compiles the occurrence or the group of a regex function. It
// must be an exact numeric with scale 0. Without it, it is value.
fn (mut c Compiler) regex_number(function_name string, name string, e ?&NumericValueExpression, value int) !BoundExpr {
	if n := e {
		typed := c.compile_typed(n, position_parameter_type)!
		check_substring_argument(function_name, name, n, typed.typ)!
		return n.compile(mut c)!
	}

	return ValueSpecification(new_integer_value(value)).compile(mut c)!
}

// RegexData is the BoundData of a regex function:
//
// - The args are the pattern, the flag, the subject and the start position.
// - Then, POSITION_REGEX and SUBSTRING_REGEX have the occurrence and the
//   group. TRANSLATE_REGEX has the occurrence and the replacement.
// - octets is true for USING OCTETS.
// - after is true for POSITION_REGEX(AFTER ...).
// - all is true for TRANSLATE_REGEX without an occurrence (or with ALL).
// - typ is the type of the result of SUBSTRING_REGEX and TRANSLATE_REGEX.
struct RegexData {
	name   string
	octets bool
	after  bool
	all    bool
	typ    Type
}

// RegexOperands is the values of the operands of a regex function, after the
// checks that are the same for each function:
//
// - is_null is true if the result is NULL.
// - out_of_range is true if the start position is not in the subject.
// - chars is the characters of the subject.
// - start is the index of the first character that a match can start at.
// - offsets is the octet of the start of each character (and the end of the
//   last one), with USING OCTETS. If not, it is empty.
// - regex is the parsed pattern.
struct RegexOperands {
	is_null      bool
	out_of_range bool
	chars        []rune
	start        int
	offsets      []int
	regex        XqueryRegex
}

// operands returns the values of the operands of a regex function:
//
// - With USING OCTETS, the start position is counted in octets of the UTF-8.
//   If it is not the first octet of a character, vsql starts at the next
//   character.
// - A NULL start position is a NULL result, like a NULL pattern.
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 18.b.i, 18.b.ii and 18.b.iii
fn (d &RegexData) operands(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !RegexOperands {
	pattern := e.args[0].eval(mut conn, data, params)!
	flag := e.args[1].eval(mut conn, data, params)!
	subject := e.args[2].eval(mut conn, data, params)!
	from := e.args[3].eval(mut conn, data, params)!
	if pattern.is_null || flag.is_null || subject.is_null || from.is_null {
		return RegexOperands{
			is_null: true
		}
	}

	s := subject.string_value()
	chars := s.runes()
	sp := substring_position(d.name, 'start position', from)!
	length := if d.octets { s.len } else { chars.len }
	if sp < 1 || sp > length {
		return RegexOperands{
			out_of_range: true
		}
	}

	mut start := int(sp - 1)
	mut offsets := []int{}
	if d.octets {
		offsets = []int{cap: chars.len + 1}
		mut octet := 0
		for c in chars {
			offsets << octet
			octet += c.length_in_bytes()
		}
		offsets << octet
		start = 0
		for offsets[start] < sp - 1 {
			start++
		}
	}

	// Locals, because -autofree does not free a call result that is an argument.
	pattern_text := pattern.string_value()
	flag_text := flag.string_value()
	// Before the struct, because -autofree does not free the fields of a struct
	// when a later field fails.
	regex := parse_regex_operands(pattern_text, flag_text)!
	return RegexOperands{
		chars:   chars
		start:   start
		offsets: offsets
		regex:   regex
	}
}

// match_range returns the indexes of the first character of the group (0 is
// the whole match) of the match number occurrence (from 1), and of the
// character after it. They are -1 if the group is not in the match. It is
// none if there are fewer matches.
//
// ISO/IEC 9075-2:2023, 9.28, General Rules, 8, 10 and 11.d.ii
fn (o RegexOperands) match_range(occurrence i64, group int) ?(int, int) {
	matches := o.regex.match_vectors(o.chars, o.start)
	if occurrence > matches.len {
		return none
	}

	m := matches[occurrence - 1]
	if group > 0 {
		return m.groups[2 * group - 2], m.groups[2 * group - 1]
	}

	return m.start, m.end
}

// match_group returns the position and the length of the group, like
// match_range. They are counted in characters, or in octets with USING
// OCTETS. The position is 0 if the group is not in the match.
fn (o RegexOperands) match_group(occurrence i64, group int) ?(int, int) {
	start, end := o.match_range(occurrence, group)?
	if start < 0 {
		return 0, 0
	}
	if o.offsets.len > 0 {
		return o.offsets[start] + 1, o.offsets[end] - o.offsets[start]
	}

	return start + 1, end - start
}

// parse_regex_operands returns the parsed pattern. The pattern must be an
// XQuery regular expression (2201S), and the flag must be an XQuery option
// flag (2201T). If both are not, the error is for the pattern.
//
// ISO/IEC 9075-2:2023, 9.28, General Rules, 4 and 5
fn parse_regex_operands(pattern string, flag string) !XqueryRegex {
	flags := parse_xquery_flags(flag) or { return regex_operands_error(pattern, err) }

	return parse_xquery_regex(pattern, flags) or { regex_error(err, false) }
}

// regex_operands_error is the error for a flag that is not valid (flag_error),
// or for the pattern if that is also not valid.
fn regex_operands_error(pattern string, flag_error IError) IError {
	parse_xquery_regex(pattern, XqueryFlags{}) or {
		unsafe { free_error(flag_error) }
		return regex_error(err, false)
	}
	return regex_error(flag_error, true)
}

// regex_error is the error for an XQuery flag (2201T) or pattern (2201S) that is
// not valid, with the message of err. It frees err, because V never frees an
// error (https://github.com/vlang/v/issues/33843).
fn regex_error(err IError, is_flag bool) IError {
	message := err.msg()
	result := if is_flag { sqlstate_2201t(message) } else { sqlstate_2201s(message) }
	drop_error(err)
	return result
}

// OCCURRENCES_REGEX(pattern IN subject) INTEGER is the number of matches of the
// pattern that do not overlap, from the start position. It is -1 if the start
// position is not in the subject.
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 18
fn eval_occurrences_regex(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as RegexData)
	o := d.operands(mut conn, e, data, params)!
	if o.is_null {
		return new_null_value(.is_integer)
	}
	if o.out_of_range {
		return new_integer_value(-1)
	}

	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 18.b.iv
	return new_integer_value(o.regex.match_vectors(o.chars, o.start).len)
}

// POSITION_REGEX(pattern IN subject) INTEGER is the position of a match, from
// the start position. It is the position of the match number OCCURRENCE (from
// 1), or of its capture group number GROUP (0 is the whole match). With AFTER,
// it is the position after the match or the group. It is 0 if there is no
// such match or group, or if the start position is not in the subject.
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 19
fn eval_position_regex(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as RegexData)
	occurrence := e.args[4].eval(mut conn, data, params)!
	group := e.args[5].eval(mut conn, data, params)!
	o := d.operands(mut conn, e, data, params)!

	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 19.b.i
	if o.is_null || occurrence.is_null || group.is_null {
		return new_null_value(.is_integer)
	}

	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 19.b.ii to 19.b.v
	occ := substring_position(d.name, 'regex occurrence', occurrence)!
	cap := substring_position(d.name, 'regex capture group', group)!
	if occ < 1 || cap < 0 || o.out_of_range || cap > o.regex.groups {
		return new_integer_value(0)
	}

	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 19.b.vi
	position, length := o.match_group(occ, int(cap)) or { return new_integer_value(0) }
	if position == 0 {
		return new_integer_value(0)
	}

	return new_integer_value(if d.after { position + length } else { position })
}

// extract_field_names are the names of the fields that only vsql has (see
// extract_field). The function returns an element itself, which lives as long
// as the program.
const extract_field_names = vsql_extract_fields.keys()

// extract_expression is the rest of an EXTRACT, after "EXTRACT(". It is a
// function, because -autofree does not free the locals of a match branch when
// the branch returns an error (vlang/v#34168). The source is in a box of the
// parser, so that vsql frees it with the statement.
fn (mut p Parser) extract_expression() !ExtractExpression {
	field := p.extract_field()!
	p.expect(token_from)!
	source := p.value_expression()!
	p.expect(token_operator_right_paren)!
	p.flag('F052')
	if field == 'TIMEZONE_HOUR' || field == 'TIMEZONE_MINUTE' || field == 'TIMEZONE' {
		p.flag('F411')
	}
	if feature := vsql_extract_fields[field] {
		p.flag(feature)
	}
	return ExtractExpression{field, p.box(source)}
}
