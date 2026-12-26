module vsql

import strings

// ISO/IEC 9075-2:2023, 9.2, Store assignment
//
// This file contains store assignment. These are the rules to put a value into
// a target that can be NULL without an indicator. Examples of targets are a
// column and an SQL parameter.
//
// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.7, Sites and operations on sites
// ISO/IEC 9075-1:2023, 4.7.1, Sites
// ISO/IEC 9075-1:2023, 4.7.2, Assignment

const min_smallint = new_numeric_from_i64(-32768)

const max_smallint = new_numeric_from_i64(32767)

const min_integer = new_numeric_from_i64(-2147483648)

const max_integer = new_numeric_from_i64(2147483647)

const min_bigint = new_numeric_from_i64(i64(-9223372036854775808))

const max_bigint = new_numeric_from_i64(9223372036854775807)

type CastFunc = fn (conn &Connection, v Value, to Type) !Value

// store_assignment converts a value to a type, such as a string to a NUMERIC.
// The conversion is the same as when a column of that type stores the value. It
// returns an error if a column of that type cannot store the value.
pub fn (mut conn Connection) store_assignment(v Value, to Type) !Value {
	// This is not part of a statement, so it has its own statement timestamp
	// (for the date of a TIME that vsql converts to a TIMESTAMP).
	conn.set_statement_timestamp()

	return cast(mut conn, v, to)
}

// cast converts v to the type t with the rules of a store assignment. A CAST
// also uses these rules for most types.
//
// The result is always a new value, also when it is equal to v. If cast
// returned v, -autofree would clone each result (as it could be v), and a
// new result would leak.
//
// ISO/IEC 9075-2:2023, 9.2, Store assignment, General Rules, 1-3
fn cast(mut conn Connection, v Value, t Type) !Value {
	// - GR 1. T is t and V is v.

	// - GR 2. There are no user-defined cast functions (S211), so V is never
	// replaced by UDCF(V).

	// - GR 3.a. V is the null value.
	if v.is_null {
		// - GR 3.a.i and 3.a.iv. T is set to the null value.
		if !v.typ.not_null {
			return v.clone()
		}

		// - GR 3.a.ii and 3.a.iii. The module checks the indicator of a host
		// parameter (or a host variable) before the statement runs (see
		// bind_parameters).
	}

	// A large value (see LargeValue) that is already of type T keeps its
	// reference. Thus vsql does not read and write it again, such as when an
	// UPDATE changes a different column of the row.
	if v.is_large && v.typ.typ == t.typ && v.typ.size == t.size {
		return v.clone()
	}

	// A column of SQL_CHARACTER can store only its characters.
	//
	// ISO/IEC 9075-2:2023, 10.5, <character set specification>, General Rules, 3
	if t.character_set == sql_character_set_name && !v.is_null {
		result := cast(mut conn, v, Type{ ...t, character_set: '' })!
		check_character_set_characters(t.character_set, result.str())!
		return Value{
			...result
			typ: t
		}
	}

	// - GR 3.b. Otherwise, by the type of T:
	match t.typ {
		.is_character {
			return cast_character(v, t)
		}
		.is_varchar {
			return cast_varchar(v, t)
		}
		.is_clob {
			return cast_clob(v, t)
		}
		.is_binary, .is_varbinary, .is_blob {
			return cast_binary(v, t)
		}
		.is_numeric, .is_decimal, .is_smallint, .is_integer, .is_bigint, .is_real,
		.is_double_precision {
			// - GR 3.b.xv. A number. Infinity and NaN are not numbers, so they
			// are out of range (see check_finite).
			check_finite(v)!

			// - GR 3.b.xv.1. V is already of the type of T.
			if v.typ == t {
				return v.clone()
			}

			// - GR 3.b.xv.2 and 3.b.xv.3. cast_numeric rounds or truncates V to
			// the type of T (it truncates an exact numeric), or returns a 22003
			// error (numeric value out of range).
			if v.typ.typ.is_string() {
				return cast_character_to_number(mut conn, v, t)
			}

			return cast_numeric(mut conn, v, t)
		}
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone, .is_date,
		.is_time_with_time_zone, .is_time_without_time_zone {
			// - GR 3.b.xvi. A datetime:
			//
			// - GR 3.b.xvi.1. When only one of them has a time zone, V is first cast
			// to the type of T.
			if t.typ == .is_timestamp_with_time_zone && v.typ.typ == .is_timestamp_without_time_zone {
				mut with_zone := cast_timestamp_without_to_timestamp_with(conn, v, t)!
				return cast_converted(mut conn, mut with_zone, t)
			}
			if t.typ == .is_timestamp_without_time_zone && v.typ.typ == .is_timestamp_with_time_zone {
				mut without_zone := cast_timestamp_with_to_timestamp_without(conn, v, t)!
				return cast_converted(mut conn, mut without_zone, t)
			}

			// - GR 3.b.xvi.2.A. V is already of the type of T.
			if v.typ == t {
				return v.clone()
			}

			// - GR 3.b.xvi.2.B. If not, truncate V to the type of T (the
			// fraction of the seconds).
			//
			// A store assignment has the same kind of datetime (see
			// check_assignable). But a CAST also uses this function, and it can
			// convert between kinds, such as DATE to TIMESTAMP. cast_datetime
			// does those conversions.
			return cast_datetime(conn, v, t)

			// - GR 3.b.xvi.2.C. A datetime field overflow is not possible, because
			// all datetimes are in the range of all datetime types.
		}
		.is_decfloat {
			// - GR 3.b.xv. vsql rounds a DECFLOAT to its precision. If the
			// exponent is too large or too small, the error is 22003 (numeric
			// value out of range).
			return cast_to_decfloat(v, t)
		}
		.is_interval_year_month, .is_interval_day_time {
			// - GR 3.b.xvii. Set the interval to V, without the fields after the
			// end field of T. If V does not fit in the leading precision of T,
			// the error is 22015 (interval field overflow).
			return cast_interval(v, t)
		}
		.is_json {
			// - GR 3.b.xix. Set a JSON to V. vsql assigns only a JSON to a JSON
			// (Syntax Rule 3, see check_assignable). A CAST also has only a
			// JSON (see check_cast).
			return v.clone()
		}
		.is_boolean {
			// - GR 3.b.xviii. Set a BOOLEAN to V.
			//
			// vsql assigns only a BOOLEAN to a BOOLEAN (Syntax Rule 3, see
			// check_assignable). A CAST can also cast a character string (see
			// cast_character_to_boolean). Other types are a 42846 error.
			if v.typ.typ == .is_boolean {
				return v.clone()
			}
		}
	}

	// - GR 3.b.xx-3.b.xxiii. There are no row types (as a site), reference
	// types (S041), arrays (S091), multisets (S271) or user-defined types
	// (S023).

	return sqlstate_42846(v.typ, t)
}

// cast_character is the store assignment of v to a CHARACTER(L) t, see cast.
fn cast_character(v Value, t Type) !Value {
	// - GR 3.b.i. Set a CHARACTER(L) to V when V has L characters.
	//
	// A CAST also uses this function, so V can be a different type, such as a
	// number. cast_character_source makes the string of V, and then the same
	// rules apply.
	//
	// vsql only counts the characters. It does not decode them with runes()
	// (which needs 4 bytes for each byte of s), if the string is not too
	// long.
	l := t.size
	s := cast_character_source(v, l)
	if t.octets {
		return store_octets(s, t)!
	}
	m := char_count(s)

	if l == m {
		return new_character_value(s)
	}

	// - GR 3.b.ii. V is longer than L:
	if m > l {
		// - GR 3.b.ii.1. If the extra characters are all
		// <truncating whitespace>, remove them.
		chars := s.runes()
		if chars[l..].all(is_truncating_whitespace(it)) {
			text := runes_string(chars[..l])
			return new_character_value(text)
		}

		// - GR 3.b.ii.2. If not, the error is 22001 (string data, right
		// truncation).
		return sqlstate_22001(t)
	} else {
		// - GR 3.b.iii. V is shorter than L, so add spaces to fill it.
		pad := strings.repeat(` `, l - m)
		return new_character_value(s + pad)
	}
}

// cast_varchar is the store assignment of v to a CHARACTER VARYING(L) t, see
// cast.
fn cast_varchar(v Value, t Type) !Value {
	// - GR 3.b.iv. Set a CHARACTER VARYING(L) to V when V is not longer than
	// L.
	//
	// Like for CHARACTER, V can be a different type (see
	// cast_character_source).
	//
	// A CHARACTER VARYING without a length (such as the declared type of an
	// expression) has no maximum length. Like for CHARACTER, vsql decodes the
	// characters only when the string is too long. A string has no more
	// characters than octets, so vsql counts the characters only when it has
	// more octets than L. A large string (such as the result of a function)
	// takes time to count.
	l := t.size
	s := cast_character_source(v, l)
	if t.octets {
		return store_octets(s, t)!
	}
	if l == 0 || s.len <= l || char_count(s) <= l {
		return new_varchar_value(s)
	}

	// - GR 3.b.v. V is longer than L:
	chars := s.runes()
	if chars[l..].all(is_truncating_whitespace(it)) {
		// - GR 3.b.v.1. If the extra characters are all
		// <truncating whitespace>, remove them.
		text := runes_string(chars[..l])
		return new_varchar_value(text)
	}

	// - GR 3.b.v.2. If not, the error is 22001 (string data, right
	// truncation).
	return sqlstate_22001(t)
}

// cast_binary is the store assignment of v to a BINARY(L), BINARY VARYING(L) or
// BINARY LARGE OBJECT(L) t, see cast.
fn cast_binary(v Value, t Type) !Value {
	// - GR 3.b.viii-3.b.xiv. Set a binary string to V when V is not longer
	// than L (a BINARY LARGE OBJECT without a length has the maximum length).
	// If V is longer, remove the extra octets if all of them are X'00'. If
	// not, the error is 22001 (string data, right truncation). Add X'00' to a
	// BINARY that is shorter than L. A BINARY has a fixed length, and the
	// other types have a maximum length.
	//
	// ISO/IEC 9075-1:2023, 4.6.3.3, Binary string types
	// ISO/IEC 9075-2:2023, 6.1, <data type>, Syntax Rules, 21, 21.a, 21.b and 21.c
	if !v.typ.typ.is_binary_string() {
		return sqlstate_42846(v.typ, t)
	}

	l := t.size
	s := v.string_value()
	mut end := s.len
	if l > 0 && s.len > l {
		for i in l .. s.len {
			if s[i] != 0 {
				return sqlstate_22001(t)
			}
		}
		end = l
	}
	pad := if t.typ == .is_binary && end < l { l - end } else { 0 }
	if end == s.len && pad == 0 {
		return new_binary_string_value(t.typ, s)
	}
	resized := resized_octets(s, end, pad)

	return new_binary_string_value(t.typ, resized)
}

// cast_clob is the store assignment of v to a CHARACTER LARGE OBJECT(L) t, see
// cast.
fn cast_clob(v Value, t Type) !Value {
	// - GR 3.b.vi. Set a CHARACTER LARGE OBJECT(L) to V when V is not longer
	// than L, which is its maximum length.
	//
	// A CHARACTER LARGE OBJECT without a length (a size of 0) has the maximum
	// length, which is longer than all rows.
	//
	// ISO/IEC 9075-2:2023, 6.1, <data type>, Syntax Rules, 16.a.iii
	l := t.size
	s := cast_character_source(v, l)
	if t.octets {
		// A local, because -autofree does not free a call result that is a
		// receiver.
		stored := store_octets(s, t)!
		return new_clob_value(stored.string_value())
	}
	if l == 0 || s.len <= l || char_count(s) <= l {
		return new_clob_value(s)
	}

	// - GR 3.b.vii. V is longer than L:
	chars := s.runes()
	if chars[l..].all(is_truncating_whitespace(it)) {
		// - GR 3.b.vii.1. If the extra characters are all
		// <truncating whitespace>, remove them.
		text := runes_string(chars[..l])
		return new_clob_value(text)
	}

	// - GR 3.b.vii.2. If not, the error is 22001 (string data, right
	// truncation).
	return sqlstate_22001(t)
}

// cast_character_source returns the string representation of v used when the
// target is a character string of length l (0 for no maximum). For datetimes,
// the shortest <literal> (such as "DATE '2022-06-30'") is required rather than
// just the formatted value.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 11.e and 12.e
fn cast_character_source(v Value, l int) string {
	return match v.typ.typ {
		.is_date, .is_time_with_time_zone, .is_time_without_time_zone,
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
			v.time_value().str_literal()
		}
		.is_double_precision {
			approximate_character_string(v.f64_value().str())
		}
		.is_real {
			approximate_character_string(f32(v.f64_value()).str())
		}
		.is_numeric, .is_decimal {
			exact_character_string(v.str(), l)
		}
		// An interval is its literal, with the sign inside the string.
		//
		// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 11.e.i.2 and 12.e.i.2
		.is_interval_year_month, .is_interval_day_time {
			v.literal()
		}
		else {
			v.str()
		}
	}
}

// exact_character_string is the string of an exact number (such as "-0.5") for
// a character string of length l (0 for no maximum). The shortest literal does
// not have the 0 before the period (such as "-.5"). vsql keeps the 0, if the
// number still fits in l characters.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 11.a.i and 12.a.i
fn exact_character_string(s string, l int) string {
	if l > 0 && s.len > l {
		if s.starts_with('0.') {
			return s[1..]
		}
		if s.starts_with('-0.') {
			// A local, because -autofree does not free a slice that is an operand.
			rest := s[2..]
			return '-' + rest
		}
	}

	return s
}

// approximate_character_string converts the shortest text of an approximate
// number (such as "-123.0" or "1.234567e+06") to the format of a CAST to a
// character string. This is one digit that is not zero, a period, an unsigned
// integer and an exponent (such as "-1.23E2" or "1.234567E6"). There is always
// a period, so one is "1.0E0". Zero is "0E0", which has no sign, also when it
// is negative.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 11.b and 12.b
fn approximate_character_string(shortest string) string {
	parts := shortest.trim_left('-').split('e')
	all_digits := parts[0].replace('.', '')
	significant := all_digits.trim_left('0')
	if significant == '' {
		return '0E0'
	}

	after_first := significant[1..]
	fraction := after_first.trim_right('0')
	dot := parts[0].index_u8(`.`)
	integer_digits := if dot >= 0 { dot } else { parts[0].len }
	mut exponent := integer_digits - 1 - (all_digits.len - significant.len)
	if parts.len == 2 {
		exponent += parts[1].int()
	}

	mut sb := strings.new_builder(24)
	if shortest.starts_with('-') {
		sb.write_u8(`-`)
	}
	sb.write_u8(significant[0])
	sb.write_u8(`.`)
	if fraction == '' {
		sb.write_u8(`0`)
	} else {
		sb.write_string(fraction)
	}
	sb.write_u8(`E`)
	sb.write_decimal(exponent)

	return builder_string(mut sb)
}

fn cast_datetime(conn Connection, v Value, t Type) !Value {
	cast_rules := {
		'DATE AS TIMESTAMP WITHOUT TIME ZONE':                        CastFunc(cast_date_to_timestamp_without)
		'DATE AS TIMESTAMP WITH TIME ZONE':                           cast_date_to_timestamp_with
		'TIME WITH TIME ZONE AS TIME WITH TIME ZONE':                 cast_time_with_to_time_with
		'TIME WITH TIME ZONE AS TIME WITHOUT TIME ZONE':              cast_time_with_to_time_without
		'TIME WITHOUT TIME ZONE AS TIME WITHOUT TIME ZONE':           cast_time_without_to_time_without
		'TIME WITHOUT TIME ZONE AS TIME WITH TIME ZONE':              cast_time_without_to_time_with
		'TIME WITH TIME ZONE AS TIMESTAMP WITH TIME ZONE':            cast_time_with_to_timestamp_with
		'TIME WITH TIME ZONE AS TIMESTAMP WITHOUT TIME ZONE':         cast_time_with_to_timestamp_without
		'TIME WITHOUT TIME ZONE AS TIMESTAMP WITH TIME ZONE':         cast_time_without_to_timestamp_with
		'TIME WITHOUT TIME ZONE AS TIMESTAMP WITHOUT TIME ZONE':      cast_time_without_to_timestamp_without
		'TIMESTAMP WITH TIME ZONE AS DATE':                           cast_timestamp_with_to_date
		'TIMESTAMP WITH TIME ZONE AS TIME WITH TIME ZONE':            cast_timestamp_with_to_time_with
		'TIMESTAMP WITH TIME ZONE AS TIME WITHOUT TIME ZONE':         cast_timestamp_with_to_time_without
		'TIMESTAMP WITH TIME ZONE AS TIMESTAMP WITH TIME ZONE':       cast_timestamp_with_to_timestamp_with
		'TIMESTAMP WITH TIME ZONE AS TIMESTAMP WITHOUT TIME ZONE':    cast_timestamp_with_to_timestamp_without
		'TIMESTAMP WITHOUT TIME ZONE AS DATE':                        cast_timestamp_without_to_date
		'TIMESTAMP WITHOUT TIME ZONE AS TIME WITH TIME ZONE':         cast_timestamp_without_to_time_with
		'TIMESTAMP WITHOUT TIME ZONE AS TIME WITHOUT TIME ZONE':      cast_timestamp_without_to_time_without
		'TIMESTAMP WITHOUT TIME ZONE AS TIMESTAMP WITH TIME ZONE':    cast_timestamp_without_to_timestamp_with
		'TIMESTAMP WITHOUT TIME ZONE AS TIMESTAMP WITHOUT TIME ZONE': cast_timestamp_without_to_timestamp_without
	}

	key := '${v.typ.typ} AS ${t.typ}'
	if fnc := cast_rules[key] {
		cast_fn := fnc as CastFunc
		return cast_fn(conn, v, t)!
	}

	return sqlstate_42846(v.typ, t)
}

// check_store_assignment returns an error if vsql cannot assign a value to a
// column. This is different from CAST: vsql does not assign a character string
// to a number, or a number to a character string.
//
// vsql assigns a datetime only to the same kind of datetime (4.6.2): both DATE,
// both TIME or both TIMESTAMP (with or without a time zone).
//
// ISO/IEC 9075-2:2023, 9.2, Store assignment, Syntax Rules, 3
fn check_store_assignment(v Value, t Type) ! {
	if v.is_null {
		return
	}

	check_assignable(v.typ, t)!
}

// check_assignable returns an error if vsql cannot assign a value of type from
// to t, for all values.
fn check_assignable(from Type, t Type) ! {
	if (from.typ.is_string() && t.typ.is_number()) || (from.typ.is_number() && t.typ.is_string()) {
		return sqlstate_42846(from, t)
	}

	// vsql assigns to a binary string, a DECFLOAT or an interval only from its
	// own kind of type (to a DECFLOAT from all numbers). This stays until
	// vsql has the casts between them and other types.
	if from.typ.is_binary_string() != t.typ.is_binary_string()
		|| (t.typ == .is_decfloat && !from.typ.is_number() && from.typ != .is_decfloat)
		|| (from.typ == .is_decfloat && !t.typ.is_number() && t.typ != .is_decfloat)
		|| ((from.typ.is_interval() || t.typ.is_interval()) && from.typ != t.typ) {
		return sqlstate_42846(from, t)
	}

	if (t.typ == .is_boolean && from.typ != .is_boolean)
		|| (from.typ == .is_boolean && t.typ.is_number()) {
		return sqlstate_42846(from, t)
	}

	// A JSON is assignable only to a JSON. A character string is not JSON
	// text until it is parsed (see JsonParse).
	//
	// ISO/IEC 9075-2:2023, 4.8.2, Comparison and assignment of JSON values
	if (from.typ == .is_json) != (t.typ == .is_json) {
		return sqlstate_42846(from, t)
	}

	if from.typ.is_datetime() || t.typ.is_datetime() {
		time_kinds := [SQLType.is_time_with_time_zone, .is_time_without_time_zone]
		timestamp_kinds := [SQLType.is_timestamp_with_time_zone, .is_timestamp_without_time_zone]
		if !((from.typ == .is_date && t.typ == .is_date)
			|| (from.typ in time_kinds && t.typ in time_kinds)
			|| (from.typ in timestamp_kinds && t.typ in timestamp_kinds)) {
			return sqlstate_42846(from, t)
		}
	}
}

// cast_character_to_number casts a character string to a number (ISO/IEC
// 9075-2:2023, 6.13, General Rules, 8.b and 9.b). It removes the
// <truncating whitespace> at the start and end. The remaining string must be a
// <signed numeric literal>.
//
// Then the cast is the same as a cast of that literal. Thus an approximate
// literal is first a DOUBLE PRECISION, also if the target is exact. If it is
// too large for a DOUBLE PRECISION (such as '1e309'), the error is 22003
// (numeric value out of range) for all targets. It does not become infinity. If
// it is too small, it becomes zero.
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 30 and General Rules, 5
fn cast_character_to_number(mut conn Connection, v Value, t Type) !Value {
	// Locals, because -autofree does not free a call result that is an
	// argument.
	text := v.string_value()
	s := trim_truncating_whitespace(text)

	number := match numeric_literal_kind(s) {
		.exact {
			digits := s.trim_left('+')
			new_numeric_value(digits)
		}
		.approximate {
			approximate_numeric_literal_value(s)!
		}
		.invalid {
			return sqlstate_22018()
		}
	}
	return cast(mut conn, number, t)!
}

enum NumericLiteralKind {
	invalid
	exact       // such as 12, -1.5 or .5
	approximate // such as 1e2 or -1.5E-3
}

// numeric_literal_kind returns whether s is a <signed numeric literal> (ISO/IEC
// 9075-2:2023, 5.3).
fn numeric_literal_kind(s string) NumericLiteralKind {
	mut i := 0
	if i < s.len && (s[i] == `+` || s[i] == `-`) {
		i++
	}

	mut digits := 0
	for i < s.len && s[i].is_digit() {
		i++
		digits++
	}
	if i < s.len && s[i] == `.` {
		i++
		for i < s.len && s[i].is_digit() {
			i++
			digits++
		}
	}
	if digits == 0 {
		return .invalid
	}
	if i == s.len {
		return .exact
	}

	if s[i] != `e` && s[i] != `E` {
		return .invalid
	}
	i++
	if i < s.len && (s[i] == `+` || s[i] == `-`) {
		i++
	}
	exponent_start := i
	for i < s.len && s[i].is_digit() {
		i++
	}
	if i == exponent_start || i != s.len {
		return .invalid
	}

	return .approximate
}

fn cast_numeric(mut _ Connection, v Value, t Type) !Value {
	// A table of all of the combinations is faster. But it is simpler to
	// convert to a number that keeps all of the digits first, and then to the
	// target type.

	// A CAST of a boolean or datetime to a number is not possible.
	//
	// ISO/IEC 9075-2:2023, 6.13, <cast specification>, Syntax Rules, 7
	if v.typ.typ == .is_boolean || v.typ.typ.is_datetime() {
		return sqlstate_42846(v.typ, t)
	}

	// An integer to an integer does not need a Numeric, which is much slower.
	if v.typ.typ in [.is_smallint, .is_integer, .is_bigint] {
		x := v.int_value()
		match t.typ {
			.is_smallint {
				if x < min_i16 || x > max_i16 {
					return sqlstate_22003()
				}

				return new_smallint_value(i16(x))
			}
			.is_integer {
				if x < min_i32 || x > max_i32 {
					return sqlstate_22003()
				}

				return new_integer_value(int(x))
			}
			.is_bigint {
				return new_bigint_value(x)
			}
			else {}
		}
	}

	match t.typ {
		.is_smallint {
			// The fraction is truncated before the range is checked, so 32767.9 fits
			// in a SMALLINT.
			untruncated := v.as_numeric()!
			mut numeric_value := untruncated.trunc()
			check_numeric_range(numeric_value, .is_smallint)!

			return new_smallint_value(i16(numeric_value.i64()))
		}
		.is_integer {
			// The fraction is truncated before the range is checked, so 32767.9 fits
			// in a SMALLINT.
			untruncated := v.as_numeric()!
			mut numeric_value := untruncated.trunc()
			check_numeric_range(numeric_value, .is_integer)!

			return new_integer_value(int(numeric_value.i64()))
		}
		.is_bigint {
			// The fraction is truncated before the range is checked, so 32767.9 fits
			// in a SMALLINT.
			untruncated := v.as_numeric()!
			mut numeric_value := untruncated.trunc()
			check_numeric_range(numeric_value, .is_bigint)!

			numeric_text := numeric_value.str()
			return new_bigint_value(numeric_text.i64())
		}
		.is_real {
			return approximate_value(v.as_f64()!, .is_real)
		}
		.is_double_precision {
			return approximate_value(v.as_f64()!, .is_double_precision)
		}
		.is_numeric, .is_decimal {
			mut numeric_value := v.as_numeric()!

			// The value must not lose significant digits. A NUMERIC or DECIMAL
			// without a precision has the maximum precision. vsql counts the
			// digits of the value, not its size, because the value possibly
			// does not use all of the digits of its size. A zero integer part
			// (such as 0.5) uses no integer digits, so it fits in a
			// NUMERIC(p,p).
			numeric_text := numeric_value.str()
			parts := numeric_text.split('.')
			// Locals, because -autofree does not free a temporary value of a
			// chain.
			unsigned := parts[0].trim_left('-')
			integer_digits := unsigned.trim_left('0')
			if integer_digits.len > t.numeric_precision() - t.scale {
				// numeric value out of range
				return sqlstate_22003()
			}

			// A local, because -autofree does not free a call result that is a
			// receiver.
			unnormalized := new_numeric(t, numeric_value.numerator, numeric_value.denominator)
			n := unnormalized.normalize_denominator(t)

			if t.typ == .is_numeric {
				return new_numeric_value_from_numeric(n)
			}

			return new_decimal_value_from_numeric(n)
		}
		else {}
	}

	return sqlstate_42846(v.typ, t)
}

// cast_to_decfloat converts a number to a DECFLOAT, and rounds it to the
// precision of t. If the number is out of range, it returns an error.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 10.a
fn cast_to_decfloat(v Value, t Type) !Value {
	s := match v.typ.typ {
		.is_decfloat {
			d := v.decfloat_value()
			d.str()
		}
		// An approximate number is its shortest decimal representation, which
		// converts back to the same number. A whole number has no ".0".
		.is_real {
			shortest_decimal(f32(v.f64_value()).str())
		}
		.is_double_precision {
			shortest_decimal(v.f64_value().str())
		}
		.is_smallint, .is_integer, .is_bigint, .is_numeric, .is_decimal {
			v.str()
		}
		else {
			return sqlstate_42846(v.typ, t)
		}
	}

	d := new_decfloat_from_string(s, t.size)!
	return new_decfloat_value(t, d)
}

// shortest_decimal is text without a ".0" at the end. It is a function,
// because -autofree does not free a local in a match branch that is a value
// (but it frees the argument).
fn shortest_decimal(text string) string {
	return text.trim_string_right('.0')
}

fn check_integer_range(x i64, typ SQLType) ! {
	match typ {
		.is_smallint {
			if x < -32768 || x > 32767 {
				return sqlstate_22003()
			}
		}
		.is_integer {
			if x < -2147483648 || x > 2147483647 {
				return sqlstate_22003()
			}
		}
		else {}
	}
}

// '2022-06-30' => '2022-06-30 00:00:00.000000'
fn cast_date_to_timestamp_without(_ &Connection, v Value, to Type) !Value {
	return new_timestamp_value(v.time_value().str_full_timestamp(to.size, false, true))
}

// '2022-06-30' => '2022-06-30 00:00:00.000000+05:00'
fn cast_date_to_timestamp_with(conn &Connection, v Value, to Type) !Value {
	return new_timestamp_value(v.time_value().str_full_timestamp(to.size, false, true) +
		time_zone_value(conn))
}

// '12:34:56.000000+0500' => '12:34:56.000000'
fn cast_time_with_to_time_without(_ &Connection, v Value, to Type) !Value {
	return new_time_value(v.time_value().str_full_time(to.size, false, true))
}

// '12:34:56.999999' => '12:34:56.999999+0500'
fn cast_time_without_to_time_with(conn &Connection, v Value, to Type) !Value {
	return new_time_value(v.time_value().str_full_time(to.size, false, true) + time_zone_value(conn))
}

// When a TIME is cast to a TIMESTAMP the date is the same as CURRENT_DATE.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 18 and 19
fn current_date_str(conn &Connection) string {
	now := local_now(conn)

	return now.strftime('%Y-%m-%d')
}

// '12:34:56.999999+0500' => '2022-06-30 12:34:56.999999+0500'
fn cast_time_with_to_timestamp_with(conn &Connection, v Value, to Type) !Value {
	return new_timestamp_value(current_date_str(conn) + ' ' +
		v.time_value().str_full_time(to.size, true, true))
}

// '12:34:56.999999+0500' => '2022-06-30 12:34:56.999999'
fn cast_time_with_to_timestamp_without(conn &Connection, v Value, to Type) !Value {
	return new_timestamp_value(current_date_str(conn) + ' ' +
		v.time_value().str_full_time(to.size, false, true))
}

// '12:34:56.999999' => '2022-06-30 12:34:56.999999+0500'
fn cast_time_without_to_timestamp_with(conn &Connection, v Value, to Type) !Value {
	return new_timestamp_value(current_date_str(conn) + ' ' +
		v.time_value().str_full_time(to.size, false, true) + time_zone_value(conn))
}

// '12:34:56.999999' => '2022-06-30 12:34:56.999999'
fn cast_time_without_to_timestamp_without(conn &Connection, v Value, to Type) !Value {
	return new_timestamp_value(current_date_str(conn) + ' ' +
		v.time_value().str_full_time(to.size, false, true))
}

// '2022-06-30 12:34:56.999999+0500' => '2022-06-30'
fn cast_timestamp_with_to_date(_ &Connection, v Value, _ Type) !Value {
	return new_date_value(v.time_value().str_date())
}

// '2022-06-30 12:34:56.999999+0500' => '12:34:56.999999+0500'
fn cast_timestamp_with_to_time_with(_ &Connection, v Value, to Type) !Value {
	return new_time_value(v.time_value().str_full_time(to.size, true, true))
}

// cast_converted is cast of a value v that the caller converted first. It
// frees v, because -autofree does not free the union of a Value (see
// Value.free).
fn cast_converted(mut conn Connection, mut v Value, t Type) !Value {
	result := cast(mut conn, v, t)!
	v.free_unless_shared(result)
	return result
}

// '2022-06-30 12:34:56.999999+0500' => '12:34:56.999999'
fn cast_timestamp_with_to_time_without(_ &Connection, v Value, to Type) !Value {
	return new_time_value(v.time_value().str_full_time(to.size, false, true))
}

// '2022-06-30 12:34:56.999999+0500' => '2022-06-30 12:34:56.999999'
fn cast_timestamp_with_to_timestamp_without(_ &Connection, v Value, to Type) !Value {
	return timestamp_value(v.time_value().t, to.size, none)
}

// '12:34:56.999999+0500' => '12:34:56.999999+0500'
fn cast_time_with_to_time_with(_ &Connection, v Value, to Type) !Value {
	return new_time_value(v.time_value().str_full_time(to.size, true, true))
}

// '12:34:56.999999' => '12:34:56.999999'
fn cast_time_without_to_time_without(_ &Connection, v Value, to Type) !Value {
	return new_time_value(v.time_value().str_full_time(to.size, false, true))
}

// '2022-06-30 12:34:56.999999+0500' => '2022-06-30 12:34:56.999999+0500'
fn cast_timestamp_with_to_timestamp_with(_ &Connection, v Value, to Type) !Value {
	return new_timestamp_value(v.time_value().str_full_timestamp(to.size, true, true))
}

// '2022-06-30 12:34:56.999999' => '2022-06-30'
fn cast_timestamp_without_to_date(_ &Connection, v Value, _ Type) !Value {
	return new_date_value(v.time_value().str_date())
}

// '2022-06-30 12:34:56.999999' => '12:34:56.999999+0500'
fn cast_timestamp_without_to_time_with(conn &Connection, v Value, to Type) !Value {
	return new_time_value(v.time_value().str_full_time(to.size, false, true) + time_zone_value(conn))
}

// '2022-06-30 12:34:56.999999' => '12:34:56.999999'
fn cast_timestamp_without_to_time_without(_ &Connection, v Value, to Type) !Value {
	return new_time_value(v.time_value().str_full_time(to.size, false, true))
}

// '2022-06-30 12:34:56.999999' => '2022-06-30 12:34:56.999999+0500'
fn cast_timestamp_without_to_timestamp_with(conn &Connection, v Value, to Type) !Value {
	return new_timestamp_value(v.time_value().str_full_timestamp(to.size, false, true) +
		time_zone_value(conn))
}

// '2022-06-30 12:34:56.999999' => '2022-06-30 12:34:56.999999'
fn cast_timestamp_without_to_timestamp_without(_ &Connection, v Value, to Type) !Value {
	return new_timestamp_value(v.time_value().str_full_timestamp(to.size, false, true))
}

fn check_numeric_range(x Numeric, typ SQLType) ! {
	match typ {
		.is_smallint {
			if x.less_than(min_smallint) || x.greater_than(max_smallint) {
				return sqlstate_22003()
			}
		}
		.is_integer {
			if x.less_than(min_integer) || x.greater_than(max_integer) {
				return sqlstate_22003()
			}
		}
		.is_bigint {
			if x.less_than(min_bigint) || x.greater_than(max_bigint) {
				return sqlstate_22003()
			}
		}
		else {}
	}
}

// store_octets assigns the string s to a CHARACTER(L OCTETS), CHARACTER
// VARYING(L OCTETS) or CHARACTER LARGE OBJECT(L OCTETS). This is the same as
// for a length in characters, but the length of s is in octets (UTF-8 bytes).
// A string that is too long can lose only spaces, which are one octet each.
// Thus vsql never removes part of a character. vsql adds spaces to a
// CHARACTER to fill L octets.
//
// ISO/IEC 9075-2:2023, 6.1, <data type>, Syntax Rules, 16.b.i, 16.b.ii and 16.b.iii
// ISO/IEC 9075-2:2023, 9.2, Store assignment, General Rules, 3.b.i to 3.b.vii
fn store_octets(s string, t Type) !Value {
	l := t.size
	mut result := s
	if s.len > l {
		if !s[l..].bytes().all(it == ` `) {
			return sqlstate_22001(t)
		}
		result = s[..l]
	} else if t.typ == .is_character && s.len < l {
		result += strings.repeat(` `, l - s.len)
	}

	return if t.typ == .is_character {
		new_character_value(result)
	} else {
		new_varchar_value(result)
	}
}
