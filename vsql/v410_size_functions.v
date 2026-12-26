module vsql

import math.big

// The functions that format a number of bytes as a size (such as 24 MB) and
// parse a size back into bytes (V410-01 and V410-02). They are not in the SQL
// standard. vsql calculates the sizes exactly (not with a DOUBLE PRECISION),
// so it rounds them the same way for each number of bytes.
//
// A unit is bytes (B), a binary unit of 1024 to a power (KiB to YiB, the IEC
// prefixes), or a decimal unit of 1000 to a power (kB to YB, the SI prefixes).
// See parse_size_unit for the text of each unit.

fn register_size_funcs(mut conn Connection) ! {
	numeric := Type{ typ: SQLType.is_numeric }
	bigint := Type{ typ: SQLType.is_bigint }
	varchar := Type{ typ: SQLType.is_varchar }

	// vsql casts each exact number to a NUMERIC (see best_function). Thus,
	// there is only one function for each number of arguments, and NUMERIC is
	// also the type of a dynamic parameter.
	//
	// A NULL significant figures, unit or base is the default. Thus, vsql calls
	// the functions that have them also for a NULL argument. These functions
	// get the names of their parameters (see register_func).
	// The names are locals, because -autofree does not free the copy that an
	// index of a constant map or a slice makes for an argument.
	format_names := size_arg_names['FORMAT_SIZE']
	parse_names := size_arg_names['PARSE_SIZE']
	format_names2 := format_names[..2].clone()
	format_names3 := format_names[..3].clone()
	conn.register_func(Func{'FORMAT_SIZE', [numeric], false, func_format_size, varchar, false, true, [
		vsql_format_size,
	], [], false})!
	conn.register_func(Func{'FORMAT_SIZE', [numeric, bigint], false, func_format_size, varchar, true, true, [
		vsql_format_size,
	], format_names2, false})!
	conn.register_func(Func{'FORMAT_SIZE', [numeric, bigint, varchar], false, func_format_size, varchar, true, true, [
		vsql_format_size,
	], format_names3, false})!
	conn.register_func(Func{'FORMAT_SIZE', [numeric, bigint, varchar, bigint], false, func_format_size, varchar, true, true, [
		vsql_format_size,
	], format_names, false})!
	conn.register_func(Func{'PARSE_SIZE', [varchar], false, func_parse_size, bigint, false, true, [
		vsql_parse_size,
	], [], false})!
	conn.register_func(Func{'PARSE_SIZE', [varchar, bigint], false, func_parse_size, bigint, true, true, [
		vsql_parse_size,
	], parse_names, false})!
}

// SizeUnit is bytes (exponent 0), or 1024 (binary) or 1000 to the power of
// exponent.
struct SizeUnit {
	exponent int
	binary   bool
}

const size_prefixes = 'KMGTPEZY'
const size_decimal_names = ['kilo', 'mega', 'giga', 'tera', 'peta', 'exa', 'zetta', 'yotta']
const size_binary_names = ['kibi', 'mebi', 'gibi', 'tebi', 'pebi', 'exbi', 'zebi', 'yobi']

// parse_size_unit finds the unit, in upper or lower case. It ignores white
// space. The units are:
//
// - No text, B, BYTE or BYTES for bytes.
// - K, KB or KILOBYTE(S) for kilobytes.
// - KI, KIB or KIBIBYTE(S) for kibibytes.
// - The same for M to Y.
fn parse_size_unit(text string) ?SizeUnit {
	mut unit := []u8{}
	for c in text.to_lower() {
		if !c.is_space() {
			unit << c
		}
	}
	u := unit.bytestr()

	if u == '' || u == 'b' || u == 'byte' || u == 'bytes' {
		return SizeUnit{}
	}
	for i, name in size_decimal_names {
		prefix := size_prefixes[i..i + 1]
		p := prefix.to_lower()
		if u == p || size_unit_is(u, p, 'b') || size_unit_is(u, name, 'byte')
			|| size_unit_is(u, name, 'bytes') {
			return SizeUnit{i + 1, false}
		}
		binary_name := size_binary_names[i]
		if size_unit_is(u, p, 'i') || size_unit_is(u, p, 'ib')
			|| size_unit_is(u, binary_name, 'byte') || size_unit_is(u, binary_name, 'bytes') {
			return SizeUnit{i + 1, true}
		}
	}

	return none
}

// size_unit_is is true if u is start followed by end.
fn size_unit_is(u string, start string, end string) bool {
	return u.len == start.len + end.len && u.starts_with(start) && u.ends_with(end)
}

// label is the text that vsql writes for the unit: B, KiB to YiB, or kB to YB
// (the SI prefix for kilo is a lower case k).
fn (u SizeUnit) label() string {
	if u.exponent == 0 {
		return 'B'
	}
	// The prefix is a local, because -autofree does not free a substring that is
	// an operand.
	if u.binary {
		prefix := size_prefixes[u.exponent - 1..u.exponent]
		return prefix + 'iB'
	}
	if u.exponent == 1 {
		return 'kB'
	}

	prefix := size_prefixes[u.exponent - 1..u.exponent]
	return prefix + 'B'
}

// step is the number of the unit before it in one of the unit. It is 1024 for
// a binary unit, and 1000 for a decimal unit. But if the base is 2 or 10 (see
// PARSE_SIZE), it is 1024 or 1000 for all of the units.
fn (u SizeUnit) step(base int) int {
	return match base {
		2 { 1024 }
		10 { 1000 }
		else {
			if u.binary { 1024 } else { 1000 }
		}
	}
}

// bytes is the number of bytes in one of the unit, which is the step to the
// power of the exponent (so it is always 1 for bytes).
fn (u SizeUnit) bytes(base int) big.Integer {
	// A local, because -autofree does not free a call result that is a
	// receiver.
	step := big.integer_from_int(u.step(base))
	return step.pow(u32(u.exponent))
}

// size_base is the base argument of FORMAT_SIZE or PARSE_SIZE: 0 (also for a
// NULL or a missing one), 2 or 10.
fn size_base(name string, args []Value, i int) !int {
	base := if args.len > i && !args[i].is_null { args[i].int_value() } else { 0 }
	if base !in [i64(0), 2, 10] {
		return sqlstate_22023('${name}: base must be 0, 2 or 10')
	}

	return int(base)
}

// round_half_away is numerator / denominator (both positive), rounded to the
// nearest integer. A half rounds up.
fn round_half_away(numerator big.Integer, denominator big.Integer) big.Integer {
	two := big.integer_from_int(2)
	return (numerator * two + denominator) / (denominator * two)
}

// FORMAT_SIZE(NUMERIC [, BIGINT [, CHARACTER VARYING [, BIGINT]]]) CHARACTER VARYING
//
// The number of bytes (rounded to a whole number), a space and the unit, such
// as 24 MB. The unit is:
//
// - Without a unit (or a NULL): the largest decimal unit that is not more than
//   the bytes, or B for less than 1 kB. Thus, the number is at least 1 and
//   less than 1000, because powers of 1000 are easier to think about.
// - Without a unit, with a base of 2: the largest binary unit (KiB to YiB), so
//   the number is at least 1 and less than 1024.
// - With a unit: always that unit, which can be binary. FORMAT_SIZE uses a
//   base of 2 or 10 for it like PARSE_SIZE, so PARSE_SIZE with the same base
//   reads it back.
//
// The significant figures (0 or NULL by default) are the maximum number of
// digits of the number, without the zeros at the end of the fraction. Thus,
// 1.5 kB is 1.5 with 3 significant figures, and 1 MB is 1. vsql never rounds
// the digits of the whole number, so 999 kB is 999 with 2 significant figures.
// 0 rounds to a whole number. Bytes do not have a fraction. When the number
// rounds to 1000 (or 1024), it is 1 of the next unit, if you do not give the
// unit.
//
// These are a 22023 error:
//
// - Significant figures that are not from 0 to 20.
// - A unit that vsql does not know.
// - A base that is not 0, 2 or 10.
fn func_format_size(_ FunctionContext, args []Value) !Value {
	if args[0].is_null {
		return new_null_value(.is_varchar)
	}

	figures := if args.len > 1 && !args[1].is_null { args[1].int_value() } else { 0 }
	if figures < 0 || figures > 20 {
		return sqlstate_22023('FORMAT_SIZE: significant figures must be from 0 to 20')
	}

	base := size_base('FORMAT_SIZE', args, 3)!
	is_auto := args.len < 3 || args[2].is_null
	mut unit := SizeUnit{
		binary: base == 2
	}
	if !is_auto {
		unit = parse_size_unit(args[2].string_value()) or {
			return sqlstate_22023('FORMAT_SIZE: unknown unit: ${args[2].string_value()}')
		}
	}

	n := args[0].as_numeric()!
	bytes := if n.denominator.signum == 0 {
		big.zero_int
	} else {
		round_half_away(n.numerator.abs(), n.denominator)
	}
	if is_auto {
		for unit.exponent < size_prefixes.len
			&& !(bytes < SizeUnit{unit.exponent + 1, unit.binary}.bytes(base)) {
			unit = SizeUnit{unit.exponent + 1, unit.binary}
		}
	}

	mut number, mut carried := format_size_number(bytes, unit, base, int(figures))
	if is_auto && carried && unit.exponent < size_prefixes.len {
		unit = SizeUnit{unit.exponent + 1, unit.binary}
		number, carried = format_size_number(bytes, unit, base, int(figures))
	}

	sign := if n.numerator.signum < 0 && number != '0' { '-' } else { '' }
	return new_varchar_value('${sign}${number} ${unit.label()}')
}

// format_size_number is the bytes (not negative) in the unit, rounded to the
// significant figures (see FORMAT_SIZE). The second result is true if the
// number rounded up to the step of the unit (1024 or 1000).
fn format_size_number(bytes big.Integer, unit SizeUnit, base int, figures int) (string, bool) {
	if unit.exponent == 0 || bytes.signum == 0 {
		return bytes.str(), false
	}

	denominator := unit.bytes(base)
	mut places := 0
	if figures > 0 {
		places = figures - size_whole_digits(bytes, denominator)
		if places < 0 {
			places = 0
		}
	}

	scale := pow10(places)
	// Locals, because -autofree does not free the operands of an operator.
	scaled := bytes * scale
	rounded := round_half_away(scaled, denominator)
	step := big.integer_from_int(unit.step(base))
	limit := step * scale
	carried := !(rounded < limit)

	digits := rounded.str()
	if places == 0 {
		return digits, carried
	}

	// Locals, because -autofree does not free the old value of an
	// assignment or the result of a chain.
	zeros := if digits.len <= places { '0'.repeat(places + 1 - digits.len) } else { '' }
	padded := '${zeros}${digits}'
	whole := padded[..padded.len - places]
	fraction := padded[padded.len - places..]
	trimmed := fraction.trim_right('0')
	if trimmed.len == 0 {
		return whole, carried
	}
	result := '${whole}.${trimmed}'

	return result, carried
}

// size_whole_digits is the number of digits of numerator / denominator (which
// is not zero) before the decimal point. For a number less than 1, it is minus
// the number of zeros after the decimal point, such as -3 for 0.000488.
fn size_whole_digits(numerator big.Integer, denominator big.Integer) int {
	if !(numerator < denominator) {
		return (numerator / denominator).str().len
	}

	mut zeros := 0
	for numerator * pow10(zeros + 1) < denominator {
		zeros++
	}

	return -zeros
}

// PARSE_SIZE(CHARACTER VARYING [, BIGINT]) BIGINT
//
// The number of bytes of a size, such as 24117248 for 23 MiB, rounded to a
// whole number. The number can have a sign, a fraction and an exponent (such as
// -1.5e3). Its digits can have an underscore between two digits, or commas
// between groups of three digits (so 1,5 is an error, not 15). The unit can be
// each of the units in parse_size_unit. There can be white space before,
// between and after the number and the unit.
//
// A binary unit is 1024 to a power, and a decimal unit is 1000 to a power. But
// if the base (0 or NULL by default) is 2 or 10, all of the units use it (for
// example, for a system that writes MB for 1024 KiB). Bytes are always bytes.
//
// The errors are:
//
// - 22018 when vsql cannot read the size.
// - 22003 when the size is more than a BIGINT.
// - 22023 when the base is not 0, 2 or 10.
fn func_parse_size(_ FunctionContext, args []Value) !Value {
	if args[0].is_null {
		return new_null_value(.is_bigint)
	}

	base := size_base('PARSE_SIZE', args, 1)!

	return new_bigint_value(parse_size(args[0].string_value(), base)!)
}

fn parse_size(text string, base int) !i64 {
	s := text.trim_space()
	mut i := 0
	mut negative := false
	if i < s.len && s[i] in [`+`, `-`] {
		negative = s[i] == `-`
		i++
		for i < s.len && s[i].is_space() {
			i++
		}
	}

	// The whole number. The commas must be between groups of three digits,
	// after the first group of one to three digits.
	// The capacity, because -autofree does not free the buffer that an array
	// outgrows.
	mut digits := []u8{cap: s.len}
	mut groups := []int{cap: s.len}
	mut group := 0
	for i < s.len {
		c := s[i]
		if c.is_digit() {
			digits << c
			group++
		} else if c == `_` && i > 0 && s[i - 1].is_digit() && i + 1 < s.len && s[i + 1].is_digit() {
			// An underscore between digits is ignored.
		} else if c == `,` && group > 0 && i + 1 < s.len && s[i + 1].is_digit() {
			groups << group
			group = 0
		} else {
			break
		}
		i++
	}
	if groups.len > 0 && (groups[0] > 3 || groups[1..].any(it != 3) || group != 3) {
		return sqlstate_22018()
	}

	mut places := 0
	if i < s.len && s[i] == `.` {
		i++
		for i < s.len {
			c := s[i]
			if c.is_digit() {
				digits << c
				places++
			} else if !(c == `_` && s[i - 1].is_digit() && i + 1 < s.len && s[i + 1].is_digit()) {
				break
			}
			i++
		}
	}
	if digits.len == 0 {
		return sqlstate_22018()
	}

	// An E is an exponent when a digit comes after it (if not, it is the unit,
	// such as EiB). An exponent of more than four digits is out of range.
	mut exponent := 0
	if i < s.len && s[i] in [`e`, `E`] {
		mut j := i + 1
		mut exponent_negative := false
		if j < s.len && s[j] in [`+`, `-`] {
			exponent_negative = s[j] == `-`
			j++
		}
		// The exponent is from each digit, and not from a string, because
		// -autofree does not free the old value of "+=".
		mut exponent_digits := 0
		for j < s.len && s[j].is_digit() {
			if exponent_digits < 5 {
				exponent = exponent * 10 + int(s[j] - `0`)
			}
			exponent_digits++
			j++
		}
		if exponent_digits > 0 {
			if exponent_digits > 4 {
				return sqlstate_22003()
			}
			if exponent_negative {
				exponent = -exponent
			}
			i = j
		}
	}

	unit := parse_size_unit(s[i..]) or { return sqlstate_22018() }

	// Locals, because -autofree does not free the operands of an operator or
	// the old value of an assignment.
	digit_text := digits.bytestr()
	value := big.integer_from_string(digit_text)!
	unit_bytes := unit.bytes(base)
	places_scale := pow10(places)
	exponent_scale := pow10(if exponent > 0 { exponent } else { -exponent })
	product := value * unit_bytes
	// A product with one is a copy, so that each branch gives a new integer.
	numerator := if exponent > 0 { product * exponent_scale } else { product * big.one_int }
	denominator := if exponent > 0 {
		places_scale * big.one_int
	} else {
		places_scale * exponent_scale
	}

	bytes := round_half_away(numerator, denominator)
	max_bytes := big.integer_from_i64(max_i64)
	if max_bytes < bytes {
		return sqlstate_22003()
	}

	n := big_integer_to_i64(bytes)
	return if negative { -n } else { n }
}

// size_arg_names are the names of the parameters of the functions in this
// file (see builtin_arg_names).
const size_arg_names = {
	'FORMAT_SIZE': ['BYTES', 'SIGNIFICANT_FIGURES', 'UNIT', 'BASE']
	'PARSE_SIZE':  ['SIZE', 'BASE']
}
