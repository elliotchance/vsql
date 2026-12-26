module vsql

import compress.gzip
import encoding.base64

// The functions that convert between a binary string and its hexadecimal
// digits (V406-01 and V406-02) or base64 (V406-03 and V406-04). The SQL
// standard has only binary string literals (X'CAFE'), and does not permit a
// CAST between a binary string and a character string. TEXT_TO_BINARY and
// BINARY_TO_TEXT (V406-07 and V406-08) convert between text and its UTF-8
// octets.
//
// COMPRESS and DECOMPRESS (V406-05 and V406-06) compress a binary string with
// gzip (RFC 1952), and decompress it. The result has the same type as the
// argument: a BINARY VARYING or a BINARY LARGE OBJECT.
//
// A BINARY argument is a BINARY VARYING (see find_function). The functions
// convert a BINARY LARGE OBJECT to a CHARACTER LARGE OBJECT, and back. A
// result that is not a large object can be as long as the longest
// CHARACTER VARYING or BINARY VARYING.

fn register_binary_funcs(mut conn Connection) ! {
	varchar := Type{ typ: SQLType.is_varchar }
	varbinary := Type{ typ: SQLType.is_varbinary }
	longest_varbinary := Type{ typ: SQLType.is_varbinary, size: max_binary_length }
	blob := Type{ typ: SQLType.is_blob }
	clob := Type{ typ: SQLType.is_clob }

	conn.register_func(Func{'BINARY_TO_HEX', [varbinary], false, fn (_ FunctionContext, args []Value) !Value {
		digits := hex_digits(args[0].string_value())
		if digits.len > max_character_length {
			return sqlstate_22001(Type{ typ: .is_varchar, size: max_character_length })
		}

		return new_varchar_value(digits)
	}, varchar, false, true, [vsql_binary_to_hex], [], false})!
	conn.register_func(Func{'BINARY_TO_HEX', [blob], false, fn (_ FunctionContext, args []Value) !Value {
		result_text := hex_digits(args[0].string_value())
		return new_clob_value(result_text)
	}, clob, false, true, [vsql_binary_to_hex], [], false})!
	conn.register_func(Func{'HEX_TO_BINARY', [varchar], false, fn (_ FunctionContext, args []Value) !Value {
		return new_binary_string_value(.is_varbinary, unhex_digits(args[0].string_value())!)
	}, longest_varbinary, false, true, [vsql_hex_to_binary], [], false})!
	conn.register_func(Func{'HEX_TO_BINARY', [clob], false, fn (_ FunctionContext, args []Value) !Value {
		return new_binary_string_value(.is_blob, unhex_digits(args[0].string_value())!)
	}, blob, false, true, [vsql_hex_to_binary], [], false})!

	conn.register_func(Func{'TEXT_TO_BINARY', [varchar], false, fn [longest_varbinary] (_ FunctionContext, args []Value) !Value {
		octets := args[0].string_value()
		if octets.len > max_binary_length {
			return sqlstate_22001(longest_varbinary)
		}

		return new_binary_string_value(.is_varbinary, octets)
	}, longest_varbinary, false, true, [vsql_text_to_binary], [], false})!
	conn.register_func(Func{'TEXT_TO_BINARY', [clob], false, fn (_ FunctionContext, args []Value) !Value {
		return new_binary_string_value(.is_blob, args[0].string_value())
	}, blob, false, true, [vsql_text_to_binary], [], false})!
	conn.register_func(Func{'BINARY_TO_TEXT', [varbinary], false, fn (_ FunctionContext, args []Value) !Value {
		return utf8_text(.is_varchar, args[0].string_value())!
	}, varchar, false, true, [vsql_binary_to_text], [], false})!
	conn.register_func(Func{'BINARY_TO_TEXT', [blob], false, fn (_ FunctionContext, args []Value) !Value {
		return utf8_text(.is_clob, args[0].string_value())!
	}, clob, false, true, [vsql_binary_to_text], [], false})!

	conn.register_func(Func{'BINARY_TO_BASE64', [varbinary], false, fn (_ FunctionContext, args []Value) !Value {
		// Locals, because -autofree does not free a call result that is a
		// receiver or an argument.
		value := args[0].string_value()
		octets := value.bytes()
		text := base64_text(octets)
		if text.len > max_character_length {
			return sqlstate_22001(Type{ typ: .is_varchar, size: max_character_length })
		}

		return new_varchar_value(text)
	}, varchar, false, true, [vsql_binary_to_base64], [], false})!
	conn.register_func(Func{'BINARY_TO_BASE64', [blob], false, fn (_ FunctionContext, args []Value) !Value {
		// Locals, because -autofree does not free a call result that is an argument.
		value := args[0].string_value()
		octets := value.bytes()
		result_text := base64_text(octets)
		return new_clob_value(result_text)
	}, clob, false, true, [vsql_binary_to_base64], [], false})!
	conn.register_func(Func{'BASE64_TO_BINARY', [varchar], false, fn (_ FunctionContext, args []Value) !Value {
		return new_binary_string_value(.is_varbinary, base64_octets(args[0].string_value())!)
	}, longest_varbinary, false, true, [vsql_base64_to_binary], [], false})!
	conn.register_func(Func{'BASE64_TO_BINARY', [clob], false, fn (_ FunctionContext, args []Value) !Value {
		return new_binary_string_value(.is_blob, base64_octets(args[0].string_value())!)
	}, blob, false, true, [vsql_base64_to_binary], [], false})!

	conn.register_func(Func{'COMPRESS', [varbinary], false, fn [longest_varbinary] (_ FunctionContext, args []Value) !Value {
		// Locals, because -autofree does not free a call result that is an argument.
		value := args[0].string_value()
		octets := gzip_octets(value, longest_varbinary)!
		return new_binary_string_value(.is_varbinary, octets)
	}, longest_varbinary, false, true, [vsql_compress], [], false})!
	conn.register_func(Func{'COMPRESS', [blob], false, fn (_ FunctionContext, args []Value) !Value {
		// Locals, because -autofree does not free a call result that is an argument.
		value := args[0].string_value()
		octets := gzip_octets(value, Type{
			typ:  .is_blob
			size: max_large_object_length
		})!
		return new_binary_string_value(.is_blob, octets)
	}, blob, false, true, [vsql_compress], [], false})!
	conn.register_func(Func{'DECOMPRESS', [varbinary], false, fn [longest_varbinary] (_ FunctionContext, args []Value) !Value {
		// Locals, because -autofree does not free a call result that is an argument.
		value := args[0].string_value()
		octets := gunzip_octets(value, longest_varbinary)!
		return new_binary_string_value(.is_varbinary, octets)
	}, longest_varbinary, false, true, [vsql_decompress], [], false})!
	conn.register_func(Func{'DECOMPRESS', [blob], false, fn (_ FunctionContext, args []Value) !Value {
		// Locals, because -autofree does not free a call result that is an argument.
		value := args[0].string_value()
		octets := gunzip_octets(value, Type{
			typ:  .is_blob
			size: max_large_object_length
		})!
		return new_binary_string_value(.is_blob, octets)
	}, blob, false, true, [vsql_decompress], [], false})!
}

// utf8_text is the CHARACTER VARYING or CHARACTER LARGE OBJECT (typ) of octets
// that are UTF-8. Other octets are a 22021 error. The text has no more
// characters than octets, so it is never too long for a CHARACTER VARYING.
fn utf8_text(typ SQLType, octets string) !Value {
	chars := utf8_length(octets) or {
		return sqlstate_22021('BINARY_TO_TEXT of octets that are not UTF-8')
	}

	return Value{
		typ: Type{ typ: typ, size: chars }
		v:   InternalValue{
			string_value: octets
		}
	}
}

// utf8_length is the number of characters of s, or none if s is not UTF-8. It
// is the same as utf8.validate_str and then len_utf8, but it reads the octets
// only one time, and 8 ASCII octets at a time. A large value (such as a web
// page) can have millions of octets.
//
// Each character has a first octet, and then 1, 2 or 3 more octets. Each of
// these octets is from 80 to BF (hexadecimal). Some first octets permit only
// some of these values as the second octet. The encoding must be the
// shortest. It cannot be a surrogate (D800 to DFFF) or more than 10FFFF.
//
// The Unicode Standard, Version 15.0, 3.9, Unicode Encoding Forms, Table 3-7
@[direct_array_access]
fn utf8_length(s string) ?int {
	mut chars := 0
	mut i := 0
	for i < s.len {
		if i + 8 <= s.len {
			mut word := u64(0)
			unsafe { vmemcpy(&word, s.str + i, 8) }
			if word & 0x8080808080808080 == 0 {
				chars += 8
				i += 8
				continue
			}
		}

		first := s[i]
		if first < 0x80 {
			chars++
			i++
			continue
		}

		mut more := 3
		mut low := u8(0x80)
		mut high := u8(0xbf)
		if first >= 0xc2 && first <= 0xdf {
			more = 1
		} else if first == 0xe0 {
			more = 2
			low = 0xa0
		} else if first == 0xed {
			more = 2
			high = 0x9f
		} else if first >= 0xe1 && first <= 0xef {
			more = 2
		} else if first == 0xf0 {
			low = 0x90
		} else if first == 0xf4 {
			high = 0x8f
		} else if first < 0xf1 || first > 0xf3 {
			return none
		}

		if i + more >= s.len || s[i + 1] < low || s[i + 1] > high {
			return none
		}
		for j := 2; j <= more; j++ {
			if s[i + j] < 0x80 || s[i + j] > 0xbf {
				return none
			}
		}

		chars++
		i += more + 1
	}

	return chars
}

// hex_digits is two upper case hexadecimal digits for each octet, in the same
// way that vsql shows a binary string.
fn hex_digits(octets string) string {
	// Locals, because -autofree does not free a call result that is a receiver,
	// an argument or an operand.
	bytes := octets.bytes()
	digits := bytes.hex()
	upper := digits.to_upper()
	return upper
}

// unhex_digits is the octets of pairs of hexadecimal digits (in upper or lower
// case). All other text is a 22018 error, also an odd number of digits.
fn unhex_digits(digits string) !string {
	if digits.len % 2 != 0 {
		return sqlstate_22018()
	}

	mut octets := []u8{len: digits.len / 2}
	for i in 0 .. octets.len {
		octets[i] = hex_digit(digits[i * 2])! << 4 | hex_digit(digits[i * 2 + 1])!
	}

	return octets.bytestr()
}

fn hex_digit(c u8) !u8 {
	return match c {
		`0`...`9` { c - `0` }
		`A`...`F` { c - `A` + 10 }
		`a`...`f` { c - `a` + 10 }
		else { sqlstate_22018() }
	}
}

// base64_text is octets in Base64. It has its own buffer, because -autofree does
// not free the result of base64.encode.
fn base64_text(octets []u8) string {
	if octets.len == 0 {
		return ''
	}
	mut buf := []u8{len: (octets.len + 2) / 3 * 4}
	base64.encode_in_buffer(octets, buf.data)
	return buf.bytestr()
}

// base64_octets decodes base64 (RFC 4648, with + and /). It ignores white
// space, so it can decode text on many lines (as other databases make it). The
// = padding at the end is optional. All other text is a 22018 error.
fn base64_octets(text string) !string {
	mut sextets := []u8{cap: text.len}
	mut padding := 0
	for c in text {
		if c in [` `, `\t`, `\n`, `\r`] {
			continue
		}
		if c == `=` {
			padding++
			continue
		}
		if padding > 0 {
			return sqlstate_22018()
		}
		sextets << base64_sextet(c)!
	}

	// The last group of 4 characters has 2 to 4 sextets, and the padding (if
	// there is any) fills the rest of it.
	if sextets.len % 4 == 1 || (padding > 0 && (sextets.len + padding) % 4 != 0) {
		return sqlstate_22018()
	}

	mut octets := []u8{cap: sextets.len * 3 / 4}
	mut bits := u32(0)
	mut bit_count := 0
	for sextet in sextets {
		bits = bits << 6 | sextet
		bit_count += 6
		if bit_count >= 8 {
			bit_count -= 8
			octets << u8(bits >> bit_count)
			bits &= (u32(1) << bit_count) - 1
		}
	}

	return octets.bytestr()
}

fn base64_sextet(c u8) !u8 {
	return match c {
		`A`...`Z` { c - `A` }
		`a`...`z` { c - `a` + 26 }
		`0`...`9` { c - `0` + 52 }
		`+` { 62 }
		`/` { 63 }
		else { sqlstate_22018() }
	}
}

// gzip_octets compresses octets with gzip. The result is only a little longer
// than the octets when they do not compress.
fn gzip_octets(octets string, to Type) !string {
	// Locals, because -autofree does not free a call result that is an argument.
	uncompressed := octets.bytes()
	compressed := gzip.compress(uncompressed)!
	return fit_octets(compressed, to)
}

// gunzip_octets decompresses gzip, with one or more members. Octets that are
// not gzip are a 22023 error. gunzip_octets stops as soon as the result is too
// long for to. Thus a short argument with a very long result cannot use all of
// the memory first.
fn gunzip_octets(octets string, to Type) !string {
	mut out := GunzipOutput{
		limit: to.size
	}
	compressed := octets.bytes()
	gzip.decompress_with_callback(compressed, gunzip_chunk, &out) or {
		return sqlstate_22023('DECOMPRESS of octets that are not gzip')
	}

	return fit_octets(out.octets, to)
}

// GunzipOutput is the result of gunzip_octets, which gunzip_chunk adds to.
struct GunzipOutput {
	limit int
mut:
	octets []u8
}

// gunzip_chunk adds a chunk of decompressed octets to a GunzipOutput. When the
// result is longer than the limit, it returns 0 to stop the decompression.
// Otherwise it returns the length of the chunk.
fn gunzip_chunk(chunk []u8, userdata voidptr) int {
	mut out := unsafe { &GunzipOutput(userdata) }
	out.octets << chunk
	if out.octets.len > out.limit {
		return 0
	}

	return chunk.len
}

// fit_octets is the octets as a string, if there are no more of them than the
// size of to. Otherwise it is a 22001 error.
fn fit_octets(octets []u8, to Type) !string {
	if octets.len > to.size {
		return sqlstate_22001(to)
	}

	return octets.bytestr()
}

// binary_arg_names are the names of the parameters of the functions in this
// file (see builtin_arg_names).
const binary_arg_names = {
	'BASE64_TO_BINARY': ['STRING']
	'BINARY_TO_BASE64': ['OCTETS']
	'BINARY_TO_HEX':    ['OCTETS']
	'BINARY_TO_TEXT':   ['OCTETS']
	'COMPRESS':         ['OCTETS']
	'DECOMPRESS':       ['OCTETS']
	'HEX_TO_BINARY':    ['STRING']
	'TEXT_TO_BINARY':   ['STRING']
}
