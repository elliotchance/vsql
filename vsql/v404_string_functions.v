module vsql

import encoding.utf8
import strings

// The string functions that the SQL standard does not have, but most other
// databases have (V404-02 to V404-07). They follow PostgreSQL. Like the
// standard functions:
//
// - vsql casts a CHARACTER to a CHARACTER VARYING (with its padding), and each
//   integer to a BIGINT (see find_function).
// - The result is NULL when an argument is NULL.
//
// The functions count and compare text in characters, not bytes.

fn register_string_funcs(mut conn Connection) ! {
	register_concat_funcs(mut conn)!
	register_format_func(mut conn)!

	varchar := Type{ typ: SQLType.is_varchar }
	integer := Type{ typ: SQLType.is_integer }
	bigint := Type{ typ: SQLType.is_bigint }
	varbinary := Type{ typ: SQLType.is_varbinary }
	blob := Type{ typ: SQLType.is_blob }
	clob := Type{ typ: SQLType.is_clob }

	// The result of REPLACE can be longer than each of its arguments. Thus, it
	// is a CHARACTER VARYING without a maximum length, not the type of the
	// first argument (as for UPPER and LOWER).
	conn.register_func(Func{'REPLACE', [varchar, varchar, varchar], false, func_replace, varchar, false, true, [
		vsql_replace,
	], [], false})!
	conn.register_func(Func{'REPEAT', [varchar, bigint], false, func_repeat, varchar, false, true, [
		vsql_repeat,
	], [], false})!
	// INITCAP has the declared type of its operand, like UPPER and LOWER (see
	// fold_result).
	conn.register_func(Func{'INITCAP', [varchar], false, func_initcap, varchar, false, true, [
		vsql_initcap,
	], [], false})!
	conn.register_func(Func{'CHR', [bigint], false, func_chr, Type{ typ: SQLType.is_varchar, size: 1 }, false, true, [
		vsql_chr,
	], [], false})!
	conn.register_func(Func{'UNICODE', [varchar], false, func_unicode, integer, false, true, [
		vsql_unicode,
	], [], false})!
	// SPLIT_PART is a CHARACTER VARYING with the length of the string, like
	// SUBSTRING (see RoutineInvocation.compile).
	conn.register_func(Func{'SPLIT_PART', [varchar, varchar, bigint], false, func_split_part, varchar, false, true, [
		vsql_split_part,
	], [], false})!
	// LENGTH (V404-10) is another name for CHAR_LENGTH. Like PostgreSQL and
	// SQLite, the length of a binary string is its number of octets, the same
	// as OCTET_LENGTH.
	conn.register_func(Func{'LENGTH', [varchar], false, func_char_length, integer, false, true, [
		vsql_length,
	], [], false})!
	conn.register_func(Func{'LENGTH', [varbinary], false, func_octet_length, integer, false, true, [
		vsql_length,
	], [], false})!
	conn.register_func(Func{'LENGTH', [blob], false, func_octet_length, integer, false, true, [
		vsql_length,
	], [], false})!
	// REVERSE (V404-11) has the type of its argument (see
	// RoutineInvocation.compile).
	conn.register_func(Func{'REVERSE', [varchar], false, func_reverse, varchar, false, true, [
		vsql_reverse,
	], [], false})!
	conn.register_func(Func{'REVERSE', [varbinary], false, func_reverse_binary, varbinary, false, true, [
		vsql_reverse,
	], [], false})!
	conn.register_func(Func{'REVERSE', [blob], false, func_reverse_binary, blob, false, true, [
		vsql_reverse,
	], [], false})!
	// LEFT and RIGHT (V404-16 and V404-17) are the first or last n characters of
	// a character string, or octets of a binary string. The result is a varying
	// string with the length of the argument, like SUBSTRING, or a large object
	// for a large object (see RoutineInvocation.compile).
	for name, f in {
		'LEFT':  [func_left, func_left_binary]
		'RIGHT': [func_right, func_right_binary]
	} {
		features := [if name == 'LEFT' { vsql_left } else { vsql_right }]
		for t in [varchar, clob] {
			conn.register_func(Func{name, [t, bigint], false, f[0], t, false, true, features, [], false})!
		}
		for t in [varbinary, blob] {
			conn.register_func(Func{name, [t, bigint], false, f[1], t, false, true, features, [], false})!
		}
	}
	// STARTS_WITH and ENDS_WITH (V404-12 and V404-13) compare character strings
	// or binary strings (see func_starts_with), like POSITION.
	boolean := Type{ typ: SQLType.is_boolean }
	for name, f in {
		'STARTS_WITH': func_starts_with
		'ENDS_WITH':   func_ends_with
	} {
		features := [if name == 'STARTS_WITH' { vsql_starts_with } else { vsql_ends_with }]
		conn.register_func(Func{name, [varchar, varchar], false, f, boolean, false, true, features, [], false})!
		for a in [varbinary, blob] {
			for b in [varbinary, blob] {
				conn.register_func(Func{name, [a, b], false, f, boolean, false, true, features, [], false})!
			}
		}
	}

	// QUOTE (V404-14) accepts a value of any type, so there is one QUOTE for
	// each type (a CHARACTER is a CHARACTER VARYING and a BINARY is a
	// BINARY VARYING, see find_function). vsql calls it also for a NULL,
	// because the literal of a NULL is NULL. The literal of a large object is a
	// CHARACTER LARGE OBJECT.
	$for typ in SQLType.values {
		if typ.value !in [.is_character, .is_binary] {
			// The body is a function call, because V does not free the locals of
			// a $for body under -autofree.
			register_quote_func(mut conn, typ.value)!
		}
	}
	conn.register_func(Func{'QUOTE_IDENT', [varchar], false, func_quote_ident, varchar, false, true, [
		vsql_quote_ident,
	], [], false})!
	// UNQUOTE_IDENT (V404-29) is the opposite of QUOTE_IDENT. The position of
	// the part is optional.
	conn.register_func(Func{'UNQUOTE_IDENT', [varchar], false, func_unquote_ident, varchar, false, true, [
		vsql_unquote_ident,
	], [], false})!
	conn.register_func(Func{'UNQUOTE_IDENT', [varchar, bigint], false, func_unquote_ident, varchar, false, true, [
		vsql_unquote_ident,
	], [], false})!
	// LIKE_ESCAPE and SIMILAR_ESCAPE (V404-24 and V404-25) escape the special
	// characters of a LIKE or SIMILAR TO pattern. The escape character is
	// optional. The result can be two times longer than the string. Thus, it
	// is a CHARACTER VARYING without a maximum length, like REPLACE.
	register_escape_funcs(mut conn, varchar)!
	// LEVENSHTEIN and SOUNDEX (V404-26 and V404-27) are for fuzzy matching of
	// text. They also accept a CHARACTER LARGE OBJECT, but not a binary string.
	// A call with a CHARACTER VARYING and a CHARACTER LARGE OBJECT uses the
	// CHARACTER LARGE OBJECT form. SOUNDEX is a CHARACTER VARYING(4) (see
	// RoutineInvocation.compile).
	register_fuzzy_funcs(mut conn, varchar, clob, integer, bigint)!
	// TRANSLATE (V404-18) is a CHARACTER VARYING with the length of the string,
	// because it can only remove characters (see RoutineInvocation.compile).
	// TRANSLATE is a reserved word, so the parser parses it.
	conn.register_func(Func{'TRANSLATE', [varchar, varchar, varchar], false, func_translate, varchar, false, true, [
		vsql_translate,
	], [], false})!
}

// register_quote_func registers the QUOTE for an argument of type typ (see
// register_string_funcs).
fn register_quote_func(mut conn Connection, typ SQLType) ! {
	// A local, because -autofree does not free a struct literal (with a match
	// in it) that is an argument of a ! call.
	func := Func{
		name:                 'QUOTE'
		arg_types:            [
			match typ {
				// The size of an interval is its qualifier, so 0 is not
				// valid.
				.is_interval_year_month { make_interval_year_month }
				.is_interval_day_time { make_interval_day_time }
				else { Type{ typ: typ } }
			},
		]
		func:                 func_quote
		return_type:          if typ in [.is_clob, .is_blob] {
			Type{ typ: .is_clob }
		} else {
			Type{ typ: .is_varchar }
		}
		called_on_null_input: true
		is_deterministic:     true
		features:             [vsql_quote]
		arg_names:            ['VALUE']
	}
	conn.register_func(func)!
}

// QUOTE(any) CHARACTER VARYING
//
// The value as an SQL literal that results in the same value, such as 'it''s',
// 1.5e0 or DATE '2026-11-17' (see Value.literal). A NULL of any type is the
// text NULL.
fn func_quote(_ FunctionContext, args []Value) !Value {
	s := args[0].literal()
	if args[0].typ.typ in [.is_clob, .is_blob] {
		return new_clob_value(s)
	}

	// The type is a CHARACTER VARYING without a maximum length, like the
	// declared type, also for NULL.
	return new_typed_string_value(Type{ typ: .is_varchar }, s)
}

// QUOTE_IDENT(CHARACTER VARYING) CHARACTER VARYING
//
// The name as a <delimited identifier>, in double quotes, with two double
// quotes for each double quote. It is always in quotes, so it keeps its case.
// An empty name is a 22023 error, because a <delimited identifier> cannot be
// empty.
fn func_quote_ident(_ FunctionContext, args []Value) !Value {
	return new_varchar_value(quote_identifier_text('QUOTE_IDENT', args[0].string_value())!)
}

// quote_identifier_text is QUOTE_IDENT for a name. It is also %I of FORMAT.
// function_name is the function for the error.
fn quote_identifier_text(function_name string, name string) !string {
	if name == '' {
		return sqlstate_22023("${function_name}: an identifier can't be empty")
	}

	return '"${name.replace('"', '""')}"'
}

// UNQUOTE_IDENT(CHARACTER VARYING [, BIGINT]) CHARACTER VARYING
//
// The name of the nth part (from 1, which is the default) of an identifier
// chain, such as "PUBLIC"."T"."X". When n is negative, vsql counts from the
// end. A part that does not exist is NULL, and n = 0 is a 22023 error. Text
// that is not an identifier chain is also a 22023 error.
fn func_unquote_ident(_ FunctionContext, args []Value) !Value {
	n := if args.len > 1 { args[1].int_value() } else { i64(1) }
	if n == 0 {
		return sqlstate_22023('UNQUOTE_IDENT: position must not be zero')
	}

	parts := unquote_identifier_parts(args[0].string_value())!
	index := if n > 0 { n - 1 } else { parts.len + n }
	if index < 0 || index >= parts.len {
		return new_null_value(.is_varchar)
	}

	return new_varchar_value(parts[index])
}

// unquote_identifier_parts is the names of the parts of an identifier chain
// (identifiers with a period between them), for UNQUOTE_IDENT. The name of a
// part in double quotes is the text between the quotes, with one double quote
// for each two double quotes. Thus, a period in the quotes does not split the
// name. The name of a part without quotes is its upper case form, as for a
// <regular identifier> in SQL.
//
// Unlike split_identifier_parts, each part must have a name, and nothing can
// be before or after a part in double quotes other than a period.
fn unquote_identifier_parts(s string) ![]string {
	mut parts := []string{}
	mut i := 0
	for {
		mut name := ''
		if i < s.len && s[i] == `"` {
			mut body := []u8{}
			mut is_closed := false
			i++
			for i < s.len && !is_closed {
				if s[i] != `"` {
					body << s[i]
					i++
				} else if i + 1 < s.len && s[i + 1] == `"` {
					body << `"`
					i += 2
				} else {
					is_closed = true
					i++
				}
			}
			if !is_closed {
				return sqlstate_22023('UNQUOTE_IDENT: a double quote is not closed: ${s}')
			}
			name = body.bytestr()
		} else {
			start := i
			for i < s.len && s[i] != `.` {
				i++
			}
			written := s[start..i]
			if written.contains_any(' \t\r\n"') {
				return sqlstate_22023('UNQUOTE_IDENT: a name with a space or a double quote must be in double quotes: ${s}')
			}
			name = upper_case_identifier(written)
		}
		if name == '' {
			return sqlstate_22023("UNQUOTE_IDENT: an identifier can't be empty")
		}
		parts << name
		if i == s.len {
			break
		}
		if s[i] != `.` {
			return sqlstate_22023('UNQUOTE_IDENT: there must be a period between two identifiers: ${s}')
		}
		i++
	}

	return parts
}

// STARTS_WITH(CHARACTER VARYING, CHARACTER VARYING) BOOLEAN, and for binary
// strings
//
// TRUE if the string starts with the prefix. No character is special (unlike
// LIKE), and vsql does not add padding (unlike =). Thus, vsql compares the
// padding of a CHARACTER like each other character. An empty prefix is always
// TRUE.
//
// A comparison of the UTF-8 bytes gives the same result as a comparison
// of the code points. This is because a character cannot start in the middle
// of another character. vsql compares a binary string by octet.
fn func_starts_with(_ FunctionContext, args []Value) !Value {
	return new_boolean_value(args[0].string_value().starts_with(args[1].string_value()))
}

// ENDS_WITH(CHARACTER VARYING, CHARACTER VARYING) BOOLEAN, and for binary
// strings
//
// TRUE if the string ends with the suffix, see func_starts_with.
fn func_ends_with(_ FunctionContext, args []Value) !Value {
	return new_boolean_value(args[0].string_value().ends_with(args[1].string_value()))
}

// REVERSE(CHARACTER VARYING) CHARACTER VARYING
//
// The characters in the opposite order, by code point. A character that has
// many code points (such as a letter and then a combining accent) does not
// stay together.
fn func_reverse(_ FunctionContext, args []Value) !Value {
	// Locals, because -autofree does not free the call results of a chain.
	s := args[0].string_value()
	mut runes := s.runes()
	runes.reverse_in_place()
	reversed := runes_string(runes)
	value := new_varchar_value(reversed)

	return value
}

// REVERSE(BINARY VARYING) BINARY VARYING, and for a BINARY LARGE OBJECT
//
// The octets in the opposite order.
fn func_reverse_binary(_ FunctionContext, args []Value) !Value {
	// Locals, because -autofree does not free a call result that is a receiver,
	// an argument or an operand.
	text := args[0].string_value()
	octets := text.bytes()
	// In place, because -autofree does not free the copy that reverse makes.
	mut reversed := octets.clone()
	reversed.reverse_in_place()
	return new_binary_string_value(args[0].typ.typ, reversed.bytestr())
}

// TRANSLATE(CHARACTER VARYING, CHARACTER VARYING, CHARACTER VARYING) CHARACTER VARYING
//
// vsql replaces each character of the string that is in the second argument.
// The new character is the character at the same position in the third
// argument. If the third argument is shorter, vsql removes the character. A
// character that is in the second argument more than one time uses its first
// position. Like PostgreSQL and Oracle, the second and third arguments can
// have different lengths.
fn func_translate(_ FunctionContext, args []Value) !Value {
	from := args[1].string_value().runes()
	to := args[2].string_value().runes()
	mut mapping := map[rune]int{}
	for i, r in from {
		if r !in mapping {
			mapping[r] = i
		}
	}

	mut result := []rune{}
	for r in args[0].string_value().runes() {
		if i := mapping[r] {
			if i < to.len {
				result << to[i]
			}
		} else {
			result << r
		}
	}

	return new_varchar_value(result.string())
}

// like_special_characters are the characters that LIKE_ESCAPE escapes. It
// also escapes the escape character.
//
// ISO/IEC 9075-2:2023, 8.5, <like predicate>, General Rules, 3.b.i.2
const like_special_characters = [`%`, `_`]

// similar_special_characters are the characters that SIMILAR_ESCAPE escapes.
// It also escapes the escape character. An escape character before a different
// character is an invalid regular expression (2201B).
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, Syntax Rules, 6
const similar_special_characters = [`%`, `_`, `|`, `*`, `+`, `?`, `{`, `(`, `)`, `[`, `]`, `^`,
	`-`]

// LIKE_ESCAPE(CHARACTER VARYING [, CHARACTER VARYING]) CHARACTER VARYING
//
// The string with an escape character before each "%", "_" and escape
// character. Thus, a LIKE pattern with the same ESCAPE matches only the string
// itself. The default escape character is a backslash.
fn func_like_escape(_ FunctionContext, args []Value) !Value {
	return escape_pattern(args, like_special_characters)
}

// SIMILAR_ESCAPE(CHARACTER VARYING [, CHARACTER VARYING]) CHARACTER VARYING
//
// The string with an escape character before each special character of a
// SIMILAR TO pattern, and before each escape character. See func_like_escape.
fn func_similar_escape(_ FunctionContext, args []Value) !Value {
	return escape_pattern(args, similar_special_characters)
}

// escape_pattern puts the escape character before each special character and
// each escape character of the string. One pass does all of the characters.
// Thus, the result is the same as when vsql escapes the escape character
// first. The escape character must be exactly one character, as for the ESCAPE
// of LIKE (22019).
fn escape_pattern(args []Value, special []rune) !Value {
	escape := if args.len == 2 { escape_character(args[1])! } else { `\\` }
	mut result := []rune{}
	for r in args[0].string_value().runes() {
		if r == escape || r in special {
			result << escape
		}
		result << r
	}

	return new_varchar_value(result.string())
}

// LEVENSHTEIN(CHARACTER VARYING, CHARACTER VARYING [, BIGINT]) INTEGER, and for
// a CHARACTER LARGE OBJECT
//
// The edit distance between two strings. It is the smallest number of inserts,
// deletes and substitutions of one character that change string a into
// string b. vsql counts characters, not bytes, and compares
// them by code point. Thus, the comparison is case-sensitive.
//
// The third argument is the maximum distance. If the distance is more than the
// maximum, the result is the maximum + 1. A negative maximum is a 22023 error.
fn func_levenshtein(_ FunctionContext, args []Value) !Value {
	a := args[0].string_value().runes()
	b := args[1].string_value().runes()
	longest := if a.len > b.len { a.len } else { b.len }
	if args.len == 3 {
		max_distance := args[2].int_value()
		if max_distance < 0 {
			return sqlstate_22023('LEVENSHTEIN: max_distance must not be negative')
		}
		if max_distance < longest {
			return new_integer_value(levenshtein_distance(a, b, int(max_distance)))
		}
	}

	// The distance is never more than the length of the longer string. Thus,
	// a band of that width is the full table.
	return new_integer_value(levenshtein_distance(a, b, longest))
}

// levenshtein_distance is the edit distance between a and b, or max + 1 if the
// distance is more than max. It uses dynamic programming with two rows of the
// table, and the rows are as long as the shorter string. Each row has a value
// only for a diagonal band of width 2 * max + 1. A cell out of the band always
// has a distance that is more than max, so vsql uses max + 1 for it.
fn levenshtein_distance(a []rune, b []rune, max int) int {
	// The longer string is the rows, and the shorter string is the columns.
	rows, columns := if a.len >= b.len { a, b } else { b, a }
	n, m := rows.len, columns.len
	out_of_band := max + 1
	if n - m > max {
		return out_of_band
	}
	if m == 0 {
		return n
	}

	mut previous := []int{len: m + 1, init: if index <= max { index } else { out_of_band }}
	mut current := []int{len: m + 1}
	for i in 1 .. n + 1 {
		low := if i - max > 1 { i - max } else { 1 }
		high := if i + max < m { i + max } else { m }
		current[0] = if i <= max { i } else { out_of_band }
		mut row_minimum := current[0]
		if low > 1 {
			current[low - 1] = out_of_band
			row_minimum = out_of_band
		}
		for j in low .. high + 1 {
			mut d := previous[j - 1]
			if rows[i - 1] != columns[j - 1] {
				d++
			}
			if previous[j] + 1 < d {
				d = previous[j] + 1
			}
			if current[j - 1] + 1 < d {
				d = current[j - 1] + 1
			}
			if d > out_of_band {
				d = out_of_band
			}
			current[j] = d
			if d < row_minimum {
				row_minimum = d
			}
		}
		if high < m {
			current[high + 1] = out_of_band
		}

		// The smallest value of a row never gets smaller in the next rows.
		// Thus, when it is more than max, the distance is also more than max.
		if row_minimum > max {
			return out_of_band
		}
		// The swap changes only which array is which, so it does not copy the
		// rows.
		unsafe {
			previous, current = current, previous
		}
	}

	return previous[m]
}

// SOUNDEX(CHARACTER VARYING) CHARACTER VARYING(4), and for a CHARACTER LARGE
// OBJECT
//
// The American Soundex code of a name, such as R163 for Robert and Rupert:
//
// - vsql ignores each character that is not an ASCII letter. Thus, the result
//   is an empty string when there is no ASCII letter.
// - The first letter is in upper case.
// - Each of the subsequent letters has a digit (see soundex_digit).
// - Letters with the same digit that are next to each other have one digit.
//   This also applies to the first letter. A vowel between them keeps the two
//   digits, but H and W do not.
// - vsql removes the vowels, H and W. It adds zeros or removes digits until
//   the code has 4 characters.
fn func_soundex(_ FunctionContext, args []Value) !Value {
	mut code := []u8{cap: 4}
	mut last := u8(0)
	for c in args[0].string_value().to_upper_ascii() {
		if c < `A` || c > `Z` {
			continue
		}
		digit := soundex_digit(c)
		if code.len == 0 {
			code << c
		} else if digit == `0` {
			// A vowel separates two letters with the same digit.
			last = 0
			continue
		} else if digit == 0 || digit == last {
			// H and W do not separate two letters with the same digit.
			continue
		} else {
			code << digit
			if code.len == 4 {
				break
			}
		}
		last = digit
	}
	if code.len == 0 {
		return new_varchar_value('')
	}
	for code.len < 4 {
		code << `0`
	}

	return new_varchar_value(code.bytestr())
}

// soundex_digit is the Soundex digit of an upper case ASCII letter. It is "0"
// for a vowel (A, E, I, O, U or Y), and 0 for H or W.
fn soundex_digit(c u8) u8 {
	return match c {
		`B`, `F`, `P`, `V` { `1` }
		`C`, `G`, `J`, `K`, `Q`, `S`, `X`, `Z` { `2` }
		`D`, `T` { `3` }
		`L` { `4` }
		`M`, `N` { `5` }
		`R` { `6` }
		`H`, `W` { 0 }
		else { `0` }
	}
}

// LEFT(CHARACTER VARYING, BIGINT) CHARACTER VARYING
//
// The first n characters. Like PostgreSQL, a negative n is all of the
// characters but the last -n characters. The result is all of the string when
// n is more than its length, and an empty string when -n is.
fn func_left(_ FunctionContext, args []Value) !Value {
	runes := args[0].string_value().runes()
	return new_varchar_value(runes[..left_right_keep(runes.len, args[1].int_value())].string())
}

// RIGHT(CHARACTER VARYING, BIGINT) CHARACTER VARYING
//
// The last n characters, or all but the first -n, see func_left.
fn func_right(_ FunctionContext, args []Value) !Value {
	runes := args[0].string_value().runes()
	return new_varchar_value(runes[runes.len - left_right_keep(runes.len, args[1].int_value())..].string())
}

// LEFT(BINARY VARYING, BIGINT) BINARY VARYING, and for a BINARY LARGE OBJECT
//
// The same as func_left, in octets.
fn func_left_binary(_ FunctionContext, args []Value) !Value {
	s := args[0].string_value()
	return new_binary_string_value(args[0].typ.typ, s[..left_right_keep(s.len, args[1].int_value())])
}

// RIGHT(BINARY VARYING, BIGINT) BINARY VARYING, and for a BINARY LARGE OBJECT
//
// The same as func_right, in octets.
fn func_right_binary(_ FunctionContext, args []Value) !Value {
	s := args[0].string_value()
	return new_binary_string_value(args[0].typ.typ, s[s.len - left_right_keep(s.len, args[1].int_value())..])
}

// left_right_keep is the number of characters (or octets) that LEFT or RIGHT
// keep from a string of length len. It is n, or len + n for a negative n, and
// is between 0 and len.
fn left_right_keep(len int, n i64) int {
	keep := if n >= 0 { n } else { len + n }
	if keep < 0 {
		return 0
	}
	if keep > len {
		return len
	}
	return int(keep)
}

// REPLACE(CHARACTER VARYING, CHARACTER VARYING, CHARACTER VARYING) CHARACTER VARYING
//
// vsql replaces each occurrence of the second argument with the third, from
// left to right, so the occurrences do not overlap. An empty second argument
// does not change the string. A comparison of the UTF-8 bytes gives the same
// result as a comparison of the characters. This is because a character cannot
// start in the middle of another character.
fn func_replace(_ FunctionContext, args []Value) !Value {
	return new_varchar_value(args[0].string_value().replace(args[1].string_value(),
		args[2].string_value()))
}

// REPEAT(CHARACTER VARYING, BIGINT) CHARACTER VARYING
//
// The string n times, or an empty string if n is not positive. A result that
// is longer than the maximum length of a CHARACTER VARYING is a 22001 error.
// vsql finds this error before it makes the string.
fn func_repeat(_ FunctionContext, args []Value) !Value {
	s := args[0].string_value()
	n := args[1].int_value()
	if n <= 0 || s == '' {
		return new_varchar_value('')
	}

	if n > max_character_length / s.len_utf8() {
		return sqlstate_22001(new_type('CHARACTER VARYING', max_character_length, 0))
	}

	return new_varchar_value(s.repeat(int(n)))
}

// INITCAP(CHARACTER VARYING) CHARACTER VARYING
//
// The first letter of each word in upper case and the rest in lower case, with
// the same case mappings as UPPER and LOWER. A word is a sequence of letters
// and digits. Each other character separates words.
fn func_initcap(_ FunctionContext, args []Value) !Value {
	s := args[0].string_value()
	mut result := strings.new_builder(s.len)
	mut in_word := false
	mut i := 0
	for i < s.len {
		r, n := decode_rune_at(s, i)
		i += n
		if !utf8.is_letter(r) && !utf8.is_number(r) {
			result.write_rune(r)
			in_word = false
			continue
		}

		if in_word {
			write_case_mapping(mut result, r, lower_case_mappings)
		} else {
			write_case_mapping(mut result, r, upper_case_mappings)
		}
		in_word = true
	}

	text := result.str()
	return new_varchar_value(text)
}

// CHR(BIGINT) CHARACTER VARYING(1)
//
// The character with a Unicode code point. These are a 22023 error: 0, a
// surrogate (which cannot be in UTF-8) or a number out of the Unicode range. A
// noncharacter is a 22029 error, as in a U& literal.
fn func_chr(_ FunctionContext, args []Value) !Value {
	n := args[0].int_value()
	if n <= 0 || n > 0x10FFFF || (n >= 0xD800 && n <= 0xDFFF) {
		return sqlstate_22023('CHR: ${n} is not a valid Unicode code point')
	}

	s := rune(n).str()
	check_noncharacters(s)!

	return new_varchar_value(s)
}

// UNICODE(CHARACTER VARYING) INTEGER
//
// The Unicode code point of the first character, or 0 for an empty string.
fn func_unicode(_ FunctionContext, args []Value) !Value {
	s := args[0].string_value()
	if s.len > 0 {
		r, _ := decode_rune_at(s, 0)
		return new_integer_value(int(r))
	}

	return new_integer_value(0)
}

// SPLIT_PART(CHARACTER VARYING, CHARACTER VARYING, BIGINT) CHARACTER VARYING
//
// The nth field (from 1) of the string, where the delimiter separates the
// fields. When n is negative, vsql counts from the end. A field that does not
// exist is an empty string, and n = 0 is a 22023 error. An empty delimiter
// does not split the string.
fn func_split_part(_ FunctionContext, args []Value) !Value {
	s := args[0].string_value()
	delimiter := args[1].string_value()
	n := args[2].int_value()
	if n == 0 {
		return sqlstate_22023('SPLIT_PART: field position must not be zero')
	}

	// The delimiter is valid UTF-8, so a split of the bytes cannot split a
	// character.
	fields := if delimiter == '' { [s.clone()] } else { s.split(delimiter) }
	index := if n > 0 { n - 1 } else { fields.len + n }
	if index < 0 || index >= fields.len {
		return new_varchar_value('')
	}

	return new_varchar_value(fields[index])
}

// string_arg_names are the names of the parameters of the functions in this
// file (see builtin_arg_names).
const string_arg_names = {
	'CHR':            ['CODE_POINT']
	'ENDS_WITH':      ['STRING', 'SUFFIX']
	'INITCAP':        ['STRING']
	'LEFT':           ['STRING', 'N']
	'LENGTH':         ['STRING']
	'LEVENSHTEIN':    ['A', 'B', 'MAX_DISTANCE']
	'LIKE_ESCAPE':    ['STRING', 'ESCAPE_CHARACTER']
	'QUOTE_IDENT':    ['NAME']
	'REPEAT':         ['STRING', 'N']
	'REPLACE':        ['STRING', 'TARGET', 'REPLACEMENT']
	'REVERSE':        ['STRING']
	'RIGHT':          ['STRING', 'N']
	'SIMILAR_ESCAPE': ['STRING', 'ESCAPE_CHARACTER']
	'SOUNDEX':        ['STRING']
	'SPLIT_PART':     ['STRING', 'DELIMITER', 'N']
	'STARTS_WITH':    ['STRING', 'PREFIX']
	'TRANSLATE':      ['STRING', 'FROM', 'TO']
	'UNICODE':        ['STRING']
	'UNQUOTE_IDENT':  ['NAME', 'N']
}

// register_escape_funcs registers LIKE_ESCAPE and SIMILAR_ESCAPE (see
// register_string_funcs). It is a function, because -autofree frees the
// locals of the loop in a different block, before they are declared.
fn register_escape_funcs(mut conn Connection, varchar Type) ! {
	for name, f in {
		'LIKE_ESCAPE':    func_like_escape
		'SIMILAR_ESCAPE': func_similar_escape
	} {
		features := [if name == 'LIKE_ESCAPE' { vsql_like_escape } else { vsql_similar_escape }]
		conn.register_func(Func{name, [varchar], false, f, varchar, false, true, features, [], false})!
		conn.register_func(Func{name, [varchar, varchar], false, f, varchar, false, true, features, [], false})!
	}
}

// register_fuzzy_funcs registers LEVENSHTEIN and SOUNDEX, see
// register_escape_funcs.
fn register_fuzzy_funcs(mut conn Connection, varchar Type, clob Type, integer Type, bigint Type) ! {
	for t in [varchar, clob] {
		conn.register_func(Func{'LEVENSHTEIN', [t, t], false, func_levenshtein, integer, false, true, [
			vsql_levenshtein,
		], [], false})!
		conn.register_func(Func{'LEVENSHTEIN', [t, t, bigint], false, func_levenshtein, integer, false, true, [
			vsql_levenshtein,
		], [], false})!
		conn.register_func(Func{'SOUNDEX', [t], false, func_soundex, Type{ typ: SQLType.is_varchar, size: 4 }, false, true, [
			vsql_soundex,
		], [], false})!
	}
}
