module vsql

// ISO/IEC 9075-2:2023, 9.49, Serializing an SQL/JSON sequence to an SQL string type
//
// This file contains the conversion of the result of the SQL/JSON path of
// JSON_QUERY to JSON text. JSON_QUERY uses it when its result is a character
// string or a binary string.

// serialize_json_sequence is the JSON text of the SQL/JSON sequence, cast to
// the type to, in the encoding of a binary string. It is the same as
// json_sequence_item, but WITH CONDITIONAL ARRAY puts one scalar in an array,
// so the text is always an array or an object. With OMIT QUOTES, one string is
// the characters of the string, not the JSON text of the string.
//
// The errors are 22035 (no SQL/JSON item), 22034 (more than one SQL/JSON
// item) and 22001 (string data, right truncation). With OMIT QUOTES, the
// string is cast, so a character string that is too long is truncated, with a
// 01004 warning.
//
// ISO/IEC 9075-2:2023, 9.49, Serializing an SQL/JSON sequence to an SQL string type, General Rules, 3, 4 and 5
fn serialize_json_sequence(mut conn Connection, seq [][]u8, wrapper JsonWrapper, omit_quotes bool, on_empty JsonQueryBehavior, to Type, encoding JsonEncoding) !Value {
	// - 9.43, GR 2.a.ii.2. No JSON text is an SQL/JSON datetime when it is
	// parsed. Thus an item that is or has a datetime cannot be serialized. The
	// error is 22032 (invalid JSON text).
	if seq.any(jsonb_has_datetime(it)) {
		return sqlstate_22032('an SQL/JSON datetime cannot be in JSON text')
	}

	// - GR 4.a
	wrap := seq.len > 0 && match wrapper {
		.without {
			false
		}
		.conditional {
			seq.len != 1 || seq[0][0] !in [jsonb_empty_array, jsonb_array, jsonb_empty_object,
				jsonb_object]
		}
		.unconditional {
			true
		}
	}

	// - GR 4.b
	seq2 := if wrap { [jsonb_array_node(seq)] } else { seq }

	// - GR 4.c and 5.a
	if seq2.len == 0 && on_empty in [.is_null, .is_error] {
		return on_empty.text_result(mut conn, to, encoding, sqlstate_22035())!
	}
	if seq2.len > 1 {
		return sqlstate_22034()
	}
	item := if seq2.len == 0 {
		[if on_empty == .empty_array { jsonb_empty_array } else { jsonb_empty_object }]
	} else {
		seq2[0]
	}

	// - GR 5.b.i and 5.b.ii
	if omit_quotes && item[0] in [jsonb_empty_string, jsonb_string] {
		s := jsonb_scalar_value(item)
		if to.typ.is_binary_string() {
			// A local, because -autofree does not free a call result that is
			// an argument.
			octets := new_binary_value(encode_json_text(s.string_value(), encoding))
			return cast_specification(mut conn, octets, to)!
		}
		return cast_specification(mut conn, s, to)!
	}

	// - GR 5.c
	return json_text_value(mut conn, jsonb_node_text(item, 0), to, encoding)!
}

// json_text_value is the JSON text as a value of the string type to. In a
// binary string, the text is in the encoding (see encode_json_text). Text that
// is longer than the length of to is a 22001 error (string data, right
// truncation). It is not truncated, as a CAST would do. The length of a binary
// string is in octets.
//
// ISO/IEC 9075-2:2023, 9.43, Serializing an SQL/JSON item, General Rules, 2.a.i and 2.a.iii
fn json_text_value(mut conn Connection, text string, to Type, encoding JsonEncoding) !Value {
	if to.typ.is_binary_string() {
		b := encode_json_text(text, encoding)
		if to.size > 0 && b.len > to.size {
			return sqlstate_22001(to)
		}
		// A local, because -autofree does not free a call result that is an
		// argument.
		octets := new_binary_value(b)
		return cast_specification(mut conn, octets, to)!
	}
	if to.size > 0 && text.runes().len > to.size {
		return sqlstate_22001(to)
	}

	characters := new_varchar_value(text)
	return cast_specification(mut conn, characters, to)!
}

// text_result is the result of the behavior for the string type to, with the
// encoding of a binary string. It is the error, NULL, or the JSON text "[]" or
// "{}". Its error (such as when "[]" is too long for to) is raised.
//
// ISO/IEC 9075-2:2023, 9.49, Serializing an SQL/JSON sequence to an SQL string type, General Rules, 4.c.i, 5.a and 6
//
// It owns error: it returns it or frees it (see JsonQueryBehavior.result).
fn (b JsonQueryBehavior) text_result(mut conn Connection, to Type, encoding JsonEncoding, error IError) !Value {
	if b == .is_error {
		return move_error(error)
	}
	unsafe { free_error(error) }
	if b == .is_null {
		return Value{
			typ:     to
			is_null: true
		}
	}

	return json_text_value(mut conn, if b == .empty_array { '[]' } else { '{}' }, to,
		encoding)!
}
