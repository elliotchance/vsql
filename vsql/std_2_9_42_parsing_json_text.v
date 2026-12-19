module vsql

import encoding.utf8
import strings

// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text
//
// This file contains the parser of JSON text (RFC 8259). It makes the encoding
// of the SQL/JSON item (see jsonb.v) directly, without a tree of values.
//
// The concepts are in:
//
// ISO/IEC 9075-2:2023, 4.48.2, Implied JSON data model
// ISO/IEC 9075-2:2023, 4.48.3, SQL/JSON data model

// max_json_depth is the maximum number of arrays and objects that can contain
// each other. The parser uses recursion, so a limit keeps the stack small.
// It is implementation-defined.
const max_json_depth = 1000

// JsonTextParser reads one JSON text. pos is the position of the next octet
// in text, and depth is the number of arrays and objects that contain it.
// unique is true for WITH UNIQUE KEYS.
struct JsonTextParser {
	text   string
	unique bool
mut:
	pos   int
	depth int
}

// parse_json_text is the encoding of the SQL/JSON item of the JSON text s. The
// error is 22032 (invalid JSON text) if s is not a JSON text.
//
// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text, General Rules, 3.a.iii.1
fn parse_json_text(s string) !string {
	return parse_json_text_with(s, false)!
}

// parse_json_text_with is parse_json_text with a uniqueness constraint. If
// unique is true (WITH UNIQUE KEYS), an object with two members that have the
// same key is a 22037 error.
//
// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text, General Rules, 3.a.iii.2
fn parse_json_text_with(s string, unique bool) !string {
	mut p := JsonTextParser{
		text:   s
		unique: unique
	}
	node := p.value()!
	p.skip_white_space()
	if p.pos < p.text.len {
		return p.invalid('unexpected text after the JSON value')
	}

	return json_encoding(node)
}

// json_text_of is the JSON text in the value v, which is a character string or
// a binary string. The octets of a binary string are decoded with the
// encoding (see decode_json_text).
//
// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text, General Rules, 3.a.i
fn json_text_of(v Value, encoding JsonEncoding) !string {
	if cast_kind(v.typ.typ) != .binary {
		return v.string_value()
	}

	return decode_json_text(v.string_value().bytes(), encoding)!
}

// decode_json_text is the JSON text in the octets b, as UTF-8. Without an
// ENCODING, the encoding is implementation-defined. vsql uses the method of
// RFC 4627, section 3. The first two characters of JSON text are ASCII. Thus
// the position of the zero octets in the first four octets gives the encoding.
// A byte order mark also gives it. Octets that are not valid in the encoding
// are a 22032 error.
//
// The byte order of UTF16 and UTF32 is not in the standard. A byte order mark
// gives it, and is not a part of the text. Without a byte order mark, the
// first character is ASCII, so the position of its zero octets gives it. A
// UTF8 byte order mark is also not a part of the text.
//
// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text, General Rules, 3.a.i.2
fn decode_json_text(b []u8, encoding JsonEncoding) !string {
	// - GR 3.a.i.2.B
	enc := if encoding != .unspecified {
		encoding
	} else if b.len >= 4 && ((b[0] == 0 && b[1] == 0) || (b[2] == 0 && b[3] == 0
		&& (b[1] == 0 || (b[0] == 0xff && b[1] == 0xfe)))) {
		JsonEncoding.utf32
	} else if b.len >= 2 && (b[0] == 0 || b[1] == 0 || (b[0] == 0xfe && b[1] == 0xff)
		|| (b[0] == 0xff && b[1] == 0xfe)) {
		JsonEncoding.utf16
	} else {
		JsonEncoding.utf8
	}

	match enc {
		.utf16 {
			return decode_json_utf16(b)!
		}
		.utf32 {
			return decode_json_utf32(b)!
		}
		else {
			s := if b.len >= 3 && b[0] == 0xef && b[1] == 0xbb && b[2] == 0xbf {
				b[3..].bytestr()
			} else {
				b.bytestr()
			}
			if !utf8.validate_str(s) {
				return sqlstate_22032('not valid UTF8')
			}
			return s
		}
	}
}

// decode_json_utf16 is the UTF16 octets b as UTF-8. A high surrogate must
// have a low surrogate after it.
fn decode_json_utf16(b []u8) !string {
	if b.len % 2 != 0 {
		return sqlstate_22032('not valid UTF16')
	}
	mut start := 0
	mut big_endian := true
	if b.len >= 2 && b[0] == 0xfe && b[1] == 0xff {
		start = 2
	} else if b.len >= 2 && b[0] == 0xff && b[1] == 0xfe {
		start = 2
		big_endian = false
	} else if b.len >= 2 && b[0] != 0 && b[1] == 0 {
		big_endian = false
	}

	mut sb := strings.new_builder(b.len / 2)
	mut i := start
	for i < b.len {
		unit := json_utf16_unit(b, i, big_endian)
		i += 2
		mut code := u32(unit)
		if unit >= 0xd800 && unit <= 0xdbff && i < b.len {
			low := json_utf16_unit(b, i, big_endian)
			if low >= 0xdc00 && low <= 0xdfff {
				code = 0x10000 + ((u32(unit) - 0xd800) << 10) + (u32(low) - 0xdc00)
				i += 2
			}
		}
		if code >= 0xd800 && code <= 0xdfff {
			return sqlstate_22032('not valid UTF16')
		}
		sb.write_rune(rune(code))
	}

	return builder_string(mut sb)
}

// json_utf16_unit is the UTF16 code unit at position i of b.
fn json_utf16_unit(b []u8, i int, big_endian bool) u16 {
	return if big_endian {
		(u16(b[i]) << 8) | u16(b[i + 1])
	} else {
		(u16(b[i + 1]) << 8) | u16(b[i])
	}
}

// decode_json_utf32 is the UTF32 octets b as UTF-8. A code point that is a
// surrogate or larger than U+10FFFF is not valid.
fn decode_json_utf32(b []u8) !string {
	if b.len % 4 != 0 {
		return sqlstate_22032('not valid UTF32')
	}
	mut start := 0
	mut big_endian := true
	if b.len >= 4 && b[0] == 0 && b[1] == 0 && b[2] == 0xfe && b[3] == 0xff {
		start = 4
	} else if b.len >= 4 && b[0] == 0xff && b[1] == 0xfe && b[2] == 0 && b[3] == 0 {
		start = 4
		big_endian = false
	} else if b.len >= 4 && b[0] != 0 && b[3] == 0 {
		big_endian = false
	}

	mut sb := strings.new_builder(b.len / 4)
	for i := start; i < b.len; i += 4 {
		code := if big_endian {
			(u32(b[i]) << 24) | (u32(b[i + 1]) << 16) | (u32(b[i + 2]) << 8) | u32(b[i + 3])
		} else {
			(u32(b[i + 3]) << 24) | (u32(b[i + 2]) << 16) | (u32(b[i + 1]) << 8) | u32(b[i])
		}
		if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) {
			return sqlstate_22032('not valid UTF32')
		}
		sb.write_rune(rune(code))
	}

	return builder_string(mut sb)
}

// invalid is a 22032 error (invalid JSON text) at the current position.
fn (p JsonTextParser) invalid(message string) IError {
	return sqlstate_22032('${message} at position ${p.pos + 1}')
}

// skip_white_space moves past the white space of RFC 8259, which is only
// space, tab, line feed and carriage return.
fn (mut p JsonTextParser) skip_white_space() {
	for p.pos < p.text.len && p.text[p.pos] in [` `, `\t`, `\n`, `\r`] {
		p.pos++
	}
}

// value is the node of the JSON value at the current position, after white
// space.
//
// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text, General Rules, 3.a.ii and 3.a.iii.3.A
fn (mut p JsonTextParser) value() ![]u8 {
	p.skip_white_space()
	if p.pos >= p.text.len {
		return p.invalid('expected a JSON value')
	}

	c := p.text[p.pos]
	match c {
		`{` {
			return p.object()!
		}
		`[` {
			return p.array()!
		}
		`"` {
			// - GR 3.a.iii.3.A.V. A string has its characters without the
			// escapes.
			s := p.string()!
			if s.len == 0 {
				return [jsonb_empty_string]
			}
			return jsonb_string_node(jsonb_string, s)
		}
		`t` {
			// - GR 3.a.iii.3.A.II
			p.literal('true')!
			return [jsonb_true]
		}
		`f` {
			// - GR 3.a.iii.3.A.I
			p.literal('false')!
			return [jsonb_false]
		}
		`n` {
			// - GR 3.a.iii.3.A.III. The SQL/JSON null, not the null value.
			p.literal('null')!
			return [jsonb_null]
		}
		else {
			if c == `-` || c.is_digit() {
				return p.number()!
			}
			return p.invalid('expected a JSON value')
		}
	}
}

// literal moves past the word, which must be next.
fn (mut p JsonTextParser) literal(word string) ! {
	if !p.text[p.pos..].starts_with(word) {
		return p.invalid('expected ${word}')
	}
	p.pos += word.len
}

// enter is the start of an array or object, which must not be deeper than
// max_json_depth. The error is 54000 (program limit exceeded).
fn (mut p JsonTextParser) enter() ! {
	p.depth++
	if p.depth > max_json_depth {
		return sqlstate_54000('JSON text is nested deeper than ${max_json_depth} arrays and objects')
	}
	p.pos++
}

// array is the node of the array at the current position.
//
// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text, General Rules, 3.a.iii.3.A.VI
fn (mut p JsonTextParser) array() ![]u8 {
	p.enter()!
	mut elements := [][]u8{}
	p.skip_white_space()
	if p.pos < p.text.len && p.text[p.pos] == `]` {
		p.pos++
		p.depth--
		return jsonb_array_node(elements)
	}

	for {
		elements << p.value()!
		p.skip_white_space()
		if p.pos < p.text.len && p.text[p.pos] == `,` {
			p.pos++
			continue
		}
		if p.pos < p.text.len && p.text[p.pos] == `]` {
			p.pos++
			p.depth--
			return jsonb_array_node(elements)
		}
		break
	}

	return p.invalid('expected , or ]')
}

// object is the node of the object at the current position. Members with
// the same key are all kept, in the order of the text. With WITH UNIQUE KEYS,
// they are a 22037 error.
//
// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text, General Rules, 3.a.iii.2, 3.a.iii.3.A.VII and 3.a.iii.3.A.VIII
fn (mut p JsonTextParser) object() ![]u8 {
	p.enter()!
	mut members := []JsonbMember{}
	mut keys := map[string]bool{}
	p.skip_white_space()
	if p.pos < p.text.len && p.text[p.pos] == `}` {
		p.pos++
		p.depth--
		return jsonb_object_node(members)
	}

	for {
		p.skip_white_space()
		if p.pos >= p.text.len || p.text[p.pos] != `"` {
			return p.invalid('expected a string for the key')
		}
		key := p.string()!
		if p.unique {
			if key in keys {
				return sqlstate_22037(key)
			}
			keys[key] = true
		}
		p.skip_white_space()
		if p.pos >= p.text.len || p.text[p.pos] != `:` {
			return p.invalid('expected :')
		}
		p.pos++
		// A local, because -autofree copies the key before it calls value, and
		// does not free the copy when value returns an error.
		value := p.value()!
		members << JsonbMember{key, value}
		p.skip_white_space()
		if p.pos < p.text.len && p.text[p.pos] == `,` {
			p.pos++
			continue
		}
		if p.pos < p.text.len && p.text[p.pos] == `}` {
			p.pos++
			p.depth--
			return jsonb_object_node(members)
		}
		break
	}

	return p.invalid('expected , or }')
}

// string is the characters of the string at the current position, without
// its quotes and escapes, in UTF-8.
fn (mut p JsonTextParser) string() !string {
	p.pos++
	mut sb := strings.new_builder(16)
	for p.pos < p.text.len {
		c := p.text[p.pos]
		if c == `"` {
			p.pos++
			return builder_string(mut sb)
		}
		// A control character must be escaped.
		if c < 0x20 {
			return p.invalid('control characters must be escaped in a string')
		}
		if c != `\\` {
			sb.write_u8(c)
			p.pos++
			continue
		}

		p.pos++
		if p.pos >= p.text.len {
			break
		}
		e := p.text[p.pos]
		p.pos++
		match e {
			`"`, `\\`, `/` { sb.write_u8(e) }
			`b` { sb.write_u8(0x08) }
			`f` { sb.write_u8(0x0c) }
			`n` { sb.write_u8(`\n`) }
			`r` { sb.write_u8(`\r`) }
			`t` { sb.write_u8(`\t`) }
			`u` { sb.write_rune(p.unicode_escape()!) }
			else { return p.invalid('unknown escape \\${e.ascii_str()}') }
		}
	}

	return p.invalid('expected " at the end of the string')
}

// unicode_escape is the character of a \u escape, after the \u. A character
// outside of the Basic Multilingual Plane is two escapes (a surrogate pair). A
// surrogate that is not in a pair is not a character, so it is not valid.
fn (mut p JsonTextParser) unicode_escape() !rune {
	high := p.hex4()!
	if high < 0xd800 || high > 0xdfff {
		return json_character(rune(high))!
	}
	if high > 0xdbff || !p.text[p.pos..].starts_with('\\u') {
		return p.invalid('expected a surrogate pair')
	}
	p.pos += 2
	low := p.hex4()!
	if low < 0xdc00 || low > 0xdfff {
		return p.invalid('expected a surrogate pair')
	}

	return json_character(rune(0x10000 + ((high - 0xd800) << 10) + (low - 0xdc00)))!
}

// json_character is r, if it is not a Unicode noncharacter. A JSON string is a
// character string, which cannot have a noncharacter. The error is 22029
// (non-character in character string).
fn json_character(r rune) !rune {
	check_noncharacters(r.str())!

	return r
}

// hex4 is the value of the four hexadecimal digits at the current position.
fn (mut p JsonTextParser) hex4() !int {
	if p.pos + 4 > p.text.len {
		return p.invalid('expected four hexadecimal digits')
	}
	mut n := 0
	// An index loop, because -autofree does not free the copy of a substring
	// that is the list of a for-in loop.
	for i in p.pos .. p.pos + 4 {
		c := p.text[i]
		digit := if c.is_digit() {
			int(c - `0`)
		} else if c >= `a` && c <= `f` {
			int(c - `a`) + 10
		} else if c >= `A` && c <= `F` {
			int(c - `A`) + 10
		} else {
			return p.invalid('expected four hexadecimal digits')
		}
		n = n * 16 + digit
	}
	p.pos += 4

	return n
}

// number is the node of the number at the current position. Its value is the
// value of the <signed numeric literal> with the same characters. Thus a
// number with an exponent is approximate, and other numbers are exact.
//
// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text, General Rules, 3.a.iii.3.A.IV
fn (mut p JsonTextParser) number() ![]u8 {
	start := p.pos
	if p.text[p.pos] == `-` {
		p.pos++
	}

	// RFC 8259 permits a 0 only alone before the fraction.
	if p.pos < p.text.len && p.text[p.pos] == `0` {
		p.pos++
	} else if !p.digits() {
		return p.invalid('expected a digit')
	}

	mut is_integer := true
	if p.pos < p.text.len && p.text[p.pos] == `.` {
		p.pos++
		is_integer = false
		if !p.digits() {
			return p.invalid('expected a digit')
		}
	}

	mut is_approximate := false
	if p.pos < p.text.len && p.text[p.pos] in [`e`, `E`] {
		p.pos++
		is_approximate = true
		if p.pos < p.text.len && p.text[p.pos] in [`+`, `-`] {
			p.pos++
		}
		if !p.digits() {
			return p.invalid('expected a digit')
		}
	}

	return jsonb_number_node(p.text[start..p.pos], is_integer, is_approximate)!
}

// digits moves past one or more digits. It is false if there are none.
fn (mut p JsonTextParser) digits() bool {
	start := p.pos
	for p.pos < p.text.len && p.text[p.pos].is_digit() {
		p.pos++
	}

	return p.pos > start
}
