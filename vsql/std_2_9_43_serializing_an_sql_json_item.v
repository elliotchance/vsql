module vsql

import encoding.binary
import math
import strings

// ISO/IEC 9075-2:2023, 9.43, Serializing an SQL/JSON item
//
// This file contains the serializer of an SQL/JSON item (see jsonb.v) to JSON
// text. A JSON value is shown as this text, such as in "vsql cli".

// serialize_json is the JSON text of the encoding s of a JSON value. It has
// no white space. The members of an object are in the order of the text that
// made it. If the text is parsed again, the SQL/JSON item is the same.
fn serialize_json(s string) string {
	data := s.bytes()
	if data[0] != json_format_jsonb_v1 {
		return jsonb_node_text(data, 0)
	}

	return jsonb_node_text(data, 1)
}

// encode_json_text is the octets of the JSON text s (which is UTF-8) in the
// encoding of a binary string. Without an ENCODING, it is
// implementation-defined, and vsql uses UTF8. UTF16 and UTF32 are big-endian,
// without a byte order mark.
//
// ISO/IEC 9075-2:2023, 10.13, <JSON output clause>, Syntax Rules, 2.b
// ISO/IEC 9075-2:2023, 9.43, Serializing an SQL/JSON item, General Rules, 2.a.i.2
fn encode_json_text(s string, encoding JsonEncoding) []u8 {
	if encoding in [.unspecified, .utf8] {
		return s.bytes()
	}

	mut b := []u8{cap: s.len * if encoding == .utf16 { 2 } else { 4 }}
	for r in s.runes() {
		code := u32(r)
		if encoding == .utf32 {
			b << [u8(code >> 24), u8(code >> 16), u8(code >> 8), u8(code)]
		} else if code < 0x10000 {
			b << [u8(code >> 8), u8(code)]
		} else {
			high := 0xd800 + ((code - 0x10000) >> 10)
			low := 0xdc00 + ((code - 0x10000) & 0x3ff)
			b << [u8(high >> 8), u8(high), u8(low >> 8), u8(low)]
		}
	}

	return b
}

// jsonb_node_text is the JSON text of the node at position at of data.
fn jsonb_node_text(data []u8, at int) string {
	mut sb := strings.new_builder(32)
	jsonb_write_node(mut sb, data, at)

	return builder_string(mut sb)
}

// jsonb_write_node writes the JSON text of the node at position at of data,
// and returns the position after the node.
fn jsonb_write_node(mut sb strings.Builder, data []u8, at int) int {
	if data[at] >= jsonb_small_integer && data[at] <= jsonb_small_integer + 9 {
		sb.write_string((data[at] - jsonb_small_integer).str())
		return at + 1
	}

	match data[at] {
		jsonb_null {
			sb.write_string('null')
		}
		jsonb_false {
			sb.write_string('false')
		}
		jsonb_true {
			sb.write_string('true')
		}
		jsonb_empty_string {
			sb.write_string('""')
		}
		jsonb_empty_array {
			sb.write_string('[]')
		}
		jsonb_empty_object {
			sb.write_string('{}')
		}
		jsonb_integer {
			sb.write_string(i64(binary.big_endian_u64_at(data, at + 1)).str())
			return at + 9
		}
		jsonb_approximate {
			// The number has an exponent, so that it is approximate when it is
			// parsed again.
			x := math.f64_from_bits(binary.big_endian_u64_at(data, at + 1))
			sb.write_string(approximate_numeric_literal(x.str()))
			return at + 9
		}
		jsonb_exact, jsonb_string {
			length := jsonb_u32(data, at + 1)
			s := data[at + 5..at + 5 + length].bytestr()
			if data[at] == jsonb_exact {
				sb.write_string(s)
			} else {
				write_json_string(mut sb, s)
			}
			return at + 5 + length
		}
		jsonb_array {
			return jsonb_write_array(mut sb, data, at)
		}
		jsonb_datetime {
			// There is no datetime in JSON text, so serialize_json_sequence does
			// not serialize a datetime. A JSON value that has a datetime is
			// shown with the datetime as a string, such as "2024-01-31".
			// A local, because -autofree does not free a call result that is an
			// argument.
			s := jsonb_scalar_str(data[at..])
			write_json_string(mut sb, s)
			return at + jsonb_node_size(data, at)
		}
		else {
			return jsonb_write_object(mut sb, data, at)
		}
	}

	return at + 1
}

// jsonb_write_array writes the JSON text of the array node at position at of
// data, and returns the position after the node.
fn jsonb_write_array(mut sb strings.Builder, data []u8, at int) int {
	end := at + 5 + jsonb_u32(data, at + 1)
	count := jsonb_u32(data, at + 5)
	mut pos := at + 9 + 4 * count
	sb.write_u8(`[`)
	for i in 0 .. count {
		if i > 0 {
			sb.write_u8(`,`)
		}
		pos = jsonb_write_node(mut sb, data, pos)
	}
	sb.write_u8(`]`)

	return end
}

// jsonb_write_object writes the JSON text of the object node at position at
// of data, and returns the position after the node. The members are read in
// the order of the text, not the order of the offsets.
fn jsonb_write_object(mut sb strings.Builder, data []u8, at int) int {
	end := at + 5 + jsonb_u32(data, at + 1)
	count := jsonb_u32(data, at + 5)
	mut pos := at + 9 + 4 * count
	sb.write_u8(`{`)
	for i in 0 .. count {
		if i > 0 {
			sb.write_u8(`,`)
		}
		length := jsonb_u32(data, pos)
		write_json_string(mut sb, data[pos + 4..pos + 4 + length].bytestr())
		sb.write_u8(`:`)
		pos = jsonb_write_node(mut sb, data, pos + 4 + length)
	}
	sb.write_u8(`}`)

	return end
}

// write_json_string writes s as a JSON string. A quote, a backslash and the
// control characters are escaped. Other characters are not.
fn write_json_string(mut sb strings.Builder, s string) {
	sb.write_u8(`"`)
	for c in s {
		match c {
			`"` {
				sb.write_string('\\"')
			}
			`\\` {
				sb.write_string('\\\\')
			}
			`\n` {
				sb.write_string('\\n')
			}
			`\r` {
				sb.write_string('\\r')
			}
			`\t` {
				sb.write_string('\\t')
			}
			0x08 {
				sb.write_string('\\b')
			}
			0x0c {
				sb.write_string('\\f')
			}
			else {
				if c < 0x20 {
					// Digit by digit, because -autofree does not free the result
					// of hex() (see write_hex4).
					sb.write_string('\\u00')
					sb.write_u8('0123456789abcdef'[c >> 4])
					sb.write_u8('0123456789abcdef'[c & 0xf])
				} else {
					sb.write_u8(c)
				}
			}
		}
	}
	sb.write_u8(`"`)
}
