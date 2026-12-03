module vsql

import math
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
struct JsonTextParser {
	text string
mut:
	pos   int
	depth int
}

// parse_json_text is the encoding of the SQL/JSON item of the JSON text s. The
// error is 22032 (invalid JSON text) if s is not a JSON text.
//
// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text, General Rules, 3.a.iii.1
fn parse_json_text(s string) !string {
	mut p := JsonTextParser{
		text: s
	}
	node := p.value()!
	p.skip_white_space()
	if p.pos < p.text.len {
		return p.invalid('unexpected text after the JSON value')
	}

	return json_encoding(node)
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
// the same key are all kept, in the order of the text.
//
// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text, General Rules, 3.a.iii.3.A.VII and 3.a.iii.3.A.VIII
fn (mut p JsonTextParser) object() ![]u8 {
	p.enter()!
	mut members := []JsonbMember{}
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
		p.skip_white_space()
		if p.pos >= p.text.len || p.text[p.pos] != `:` {
			return p.invalid('expected :')
		}
		p.pos++
		members << JsonbMember{key, p.value()!}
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
			return sb.str()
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
	for c in p.text[p.pos..p.pos + 4] {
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

	s := p.text[start..p.pos]
	if is_approximate {
		// A number that is too large for a DOUBLE PRECISION is a 22003 error
		// (numeric value out of range), as for a literal.
		value := approximate_numeric_literal_value(s)!
		mut node := []u8{cap: 9}
		node << jsonb_approximate
		jsonb_put_u64(mut node, math.f64_bits(value.f64_value()))
		return node
	}

	// i64() does not return an error for a number that is out of range, so the
	// number must be the same as its digits. "-0" is not, so it keeps its sign
	// as an exact number.
	if is_integer {
		n := s.i64()
		if n >= 0 && n <= 9 && s.len == 1 {
			return [jsonb_small_integer + u8(n)]
		}
		if n.str() == s {
			mut node := []u8{cap: 9}
			node << jsonb_integer
			jsonb_put_u64(mut node, u64(n))
			return node
		}
	}

	// A number is the value of a literal, so it must fit in an exact numeric
	// type, as for a literal (see numeric_literal). JSON text is a value, not
	// SQL, so the error is 22003 (numeric value out of range), not a syntax
	// error.
	if exact_literal_digits(s) > max_numeric_precision {
		return sqlstate_22003()
	}

	return jsonb_string_node(jsonb_exact, s)
}

// digits moves past one or more digits. It is false if there are none.
fn (mut p JsonTextParser) digits() bool {
	start := p.pos
	for p.pos < p.text.len && p.text[p.pos].is_digit() {
		p.pos++
	}

	return p.pos > start
}
