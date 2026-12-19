module vsql

import math.big

// ISO/IEC 9075-2:2023, 5.3, <literal>
//
// This file contains the literals, which are values that are not NULL.

#include <stdlib.h>

fn C.strtod(&char, &&char) f64

// approximate_numeric_literal_value parses an approximate numeric literal
// (such as "1.5e-3") as a whole, and does not multiply the mantissa by a power
// of 10. Thus, the value is the closest DOUBLE PRECISION to the exact value.
// vsql uses strtod, because strconv.atof64 does not always give the closest
// value in all versions of V.
fn approximate_numeric_literal_value(x string) !Value {
	return approximate_value(C.strtod(&char(x.str), unsafe { nil }), .is_double_precision)
}

// signed_numeric_literal applies a sign to an unsigned numeric literal, such as
// -1.5 or -1.5e2.
fn signed_numeric_literal(sign string, v Value) !Value {
	if v.typ.typ == .is_double_precision {
		return new_double_precision_value(if sign == '-' { -v.f64_value() } else { v.f64_value() })
	}

	return numeric_literal(sign + v.str())!
}

// exact_literal_digits is the number of digits of the exact numeric literal x,
// without the leading zeros. An exact numeric type must hold all of them.
fn exact_literal_digits(x string) int {
	mut digits := 0
	mut leading := true
	for c in x {
		if c == `.` {
			leading = false
		} else if c >= `0` && c <= `9` && !(leading && c == `0`) {
			digits++
			leading = false
		}
	}

	return digits
}

fn numeric_literal(x string) !Value {
	// There must be an exact numeric type that can hold the literal, so it
	// cannot have more digits than the maximum precision. Leading zeros do not
	// count.
	//
	// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 21 and 29
	digits := exact_literal_digits(x)
	has_point := x.contains('.')
	if digits > max_numeric_precision {
		return sqlstate_42601('numeric literal has more than ${max_numeric_precision} digits')
	}

	// A number that contains a decimal point (also a whole number) is a
	// NUMERIC.
	if has_point {
		// The trim changes "123." to "123".
		return new_numeric_value(x.trim_right('.'))
	}

	// If not, it is an integer. The standard lets each implementation decide
	// its precision (Syntax Rules, 29 only says that it must hold the value).
	// Thus, it is an INTEGER, or a BIGINT or NUMERIC if it does not fit. It is
	// never a SMALLINT, because arithmetic keeps the type of its operands, so
	// 9000 * 8 would be out of range.
	//
	// Note: In some cases, the negative sign is a part of a <factor>, not of a
	// <signed numeric literal>. See parse_factor_2() for those cases.
	//
	// Each integer with 18 or fewer digits fits in an i64. Thus, only a longer
	// integer needs a big.Integer to find if it is a BIGINT.
	if digits <= 18 {
		v := x.i64()
		if v >= min_i32 && v <= max_i32 {
			return new_integer_value(int(v))
		}

		return new_bigint_value(v)
	}

	n := big.integer_from_string(x)!
	// Locals, because -autofree does not free a call result that is an
	// operand.
	min := big.integer_from_i64(min_i64)
	max := big.integer_from_i64(max_i64)
	if n >= min && n <= max {
		return new_bigint_value(x.i64())
	}

	return new_numeric_value(x)
}

// unsigned_numeric_literal is an <unsigned numeric literal>: an <exact numeric
// literal>, or an <approximate numeric literal> (one followed by E and a signed
// integer). The lexer makes each part a token (see tokenize_with_features).
fn (mut p Parser) unsigned_numeric_literal() !Value {
	mantissa := p.exact_numeric_literal()!
	if !p.accept(token_e) {
		return mantissa
	}

	// The exponent is a <signed integer>.
	negative := p.accept(token_operator_minus)
	if !negative {
		p.accept(token_operator_plus)
	}
	digits := p.unsigned_integer()!
	exponent := if negative { new_numeric_value('-' + digits) } else { new_numeric_value(digits) }

	// Each part is a local, because -autofree does not free the operands of a
	// concatenation that is the argument of a call that can fail.
	mantissa_str := mantissa.str()
	exponent_str := exponent.str()
	literal := mantissa_str + 'e' + exponent_str

	return approximate_numeric_literal_value(literal)!
}

// exact_numeric_literal is an <exact numeric literal>: "1", "1.", "1.5" or ".5".
fn (mut p Parser) exact_numeric_literal() !Value {
	if p.accept(token_operator_period) {
		return numeric_literal('0.' + p.unsigned_integer()!)!
	}

	integer := p.unsigned_integer()!
	if !p.accept(token_operator_period) {
		return numeric_literal(integer)!
	}
	if p.peek() != token_literal_number {
		return numeric_literal(integer + '.')!
	}

	// The fraction is a local, because -autofree does not free the left operand
	// of the concatenation when the right operand is a call that can fail.
	fraction := p.unsigned_integer()!

	return numeric_literal(integer + '.' + fraction)!
}

// unsigned_integer is the digits of an <unsigned integer>.
fn (mut p Parser) unsigned_integer() !string {
	if p.peek() != token_literal_number {
		return unhandled()
	}
	p.pos++

	return p.tokens[p.pos - 1].str.clone()
}

// literal is a <literal>: a <signed numeric literal>, or a <general literal>.
fn (mut p Parser) literal() !Value {
	if p.peek() in [token_operator_plus, token_operator_minus] {
		sign := if p.peek() == token_operator_plus { '+' } else { '-' }
		p.pos++
		return signed_numeric_literal(sign, p.unsigned_numeric_literal()!)!
	}

	return p.unsigned_literal()!
}

// character_string_text is the text of a <character string literal>. The
// literal is a local, because -autofree does not free the result of "call()!"
// when it calls a method of it.
fn (mut p Parser) character_string_text() !string {
	literal := p.character_string_literal()!
	text := literal.string_value()
	return text
}

// character_string_literal is a <character string literal>.
fn (mut p Parser) character_string_literal() !Value {
	if p.peek() != token_literal_string {
		return unhandled()
	}
	p.pos++

	return new_character_value(p.tokens[p.pos - 1].str)
}

// datetime_literal is a <datetime literal>. The time of a <time literal> or a
// <timestamp literal> is flagged (see flag_datetime_literal).
fn (mut p Parser) datetime_literal() !Value {
	token := p.peek()
	p.pos++
	value := p.character_string_text()!
	match token {
		token_date {
			return new_date_value(value)!
		}
		token_time {
			p.flag_datetime_literal(value, false)
			return new_time_value(value)!
		}
		else {
			p.flag_datetime_literal(value, true)
			return new_timestamp_value(value)!
		}
	}
}

// interval_literal is an <interval literal>, which is flagged with F052.
fn (mut p Parser) interval_literal() !Value {
	p.expect(token_interval)!
	mut sign := ''
	if p.peek() in [token_operator_plus, token_operator_minus] {
		sign = if p.peek() == token_operator_plus { '+' } else { '-' }
		p.pos++
	}
	value := p.character_string_text()!
	qualifier := p.interval_qualifier()!
	p.flag('F052')

	return new_interval_value_from_string(sign, value, qualifier)!
}
