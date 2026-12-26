module vsql

// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>
//
// This file contains FORMAT JSON, which says that a value is JSON text, such as
// the context item in "JSON_VALUE('{"a": 1}' FORMAT JSON, 'lax $.a')". The
// text is parsed into an SQL/JSON item. A character string or a binary string
// can be JSON text (Feature T803). A binary string can have an ENCODING, such
// as "FORMAT JSON ENCODING UTF16".

// JsonEncoding is the ENCODING of a <JSON representation>. It is unspecified
// if there is no ENCODING.
enum JsonEncoding {
	unspecified
	utf8
	utf16
	utf32
}

// JsonFormat is a <JSON input clause>, or the FORMAT of a <JSON output
// clause>. explicit is true if FORMAT JSON is written.
struct JsonFormat {
	explicit bool
	encoding JsonEncoding
}

// str is the text of the format, such as " FORMAT JSON ENCODING UTF8". It is
// empty if the format is not explicit.
fn (f JsonFormat) str() string {
	if !f.explicit {
		return ''
	}

	return match f.encoding {
		.unspecified { ' FORMAT JSON' }
		.utf8 { ' FORMAT JSON ENCODING UTF8' }
		.utf16 { ' FORMAT JSON ENCODING UTF16' }
		.utf32 { ' FORMAT JSON ENCODING UTF32' }
	}
}

// json_input_clause is the <JSON input clause> (FORMAT JSON), if the next
// tokens are one. The format is not explicit if they are not.
//
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Format
fn (mut p Parser) json_input_clause() !JsonFormat {
	if !p.accept(token_format) {
		return JsonFormat{}
	}
	p.expect(token_json)!
	if !p.accept(token_encoding) {
		return JsonFormat{
			explicit: true
		}
	}
	encoding := if p.accept(token_utf8) {
		JsonEncoding.utf8
	} else if p.accept(token_utf16) {
		JsonEncoding.utf16
	} else {
		p.expect(token_utf32)!
		JsonEncoding.utf32
	}

	return JsonFormat{true, encoding}
}

// check_json_input checks the type of a <JSON input expression> that has an
// explicit or implicit FORMAT JSON (see check_json_input_type). A character
// string or a binary string is flagged with T803. An explicit FORMAT JSON of a
// JSON is flagged with T851. place is where the value is, for the error.
//
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Syntax Rules, 1 and 5
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Conformance Rules, 1, 2 and 3
fn (mut c Compiler) check_json_input(compiled BoundExpr, format JsonFormat, place string) ! {
	if compiled.null_parameter {
		return
	}
	check_json_input_type(compiled.typ, format, place)!
	if c.conn.flagging {
		if compiled.typ.typ != .is_json {
			c.conn.flag('T803')
		} else if format.explicit {
			c.conn.flag('T851')
		}
	}
}

// check_json_input_type checks that the type typ of JSON text is a JSON, a
// character string or a binary string (42804). Only a binary string can have
// an ENCODING (42601). place is where the value is, for the error.
//
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Syntax Rules, 6 and 8
fn check_json_input_type(typ Type, format JsonFormat, place string) ! {
	if typ.typ != .is_json && !typ.typ.is_string() && !typ.typ.is_binary_string() {
		return sqlstate_42804(place, 'JSON, character string or binary string', typ.str())
	}
	if format.encoding != .unspecified && !typ.typ.is_binary_string() {
		return sqlstate_42601('ENCODING cannot be used with ${typ}')
	}
}

// json_input_root is the root node of the value v of a <JSON input
// expression> that has a FORMAT JSON. v is not NULL. A JSON is its own root. A
// character string or a binary string is JSON text, which is parsed. The
// octets of a binary string are decoded with the encoding. Text that is not
// valid is a 22032 error.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 4.a and 11.b.i.1.C
fn json_input_root(v Value, encoding JsonEncoding) ![]u8 {
	return json_input_root_with(v, encoding, false)!
}

// json_input_root_with is json_input_root with a uniqueness constraint. If
// unique is true (WITH UNIQUE KEYS), the text cannot have an object with two
// members that have the same key (22037). A JSON is not parsed, so it is not
// checked.
fn json_input_root_with(v Value, encoding JsonEncoding, unique bool) ![]u8 {
	if v.typ.typ == .is_json {
		// A local, because -autofree does not free a call result that is an
		// argument.
		stored := v.string_value()
		return jsonb_root(stored)
	}

	// Locals (see above).
	text := json_text_of(v, encoding)!
	parsed := parse_json_text_with(text, unique)!
	return jsonb_root(parsed)
}

// JsonInputExpression is a <JSON input expression> of a constructor, such as
// "x" or "x FORMAT JSON".
struct JsonInputExpression {
	value  &ValueExpression
	format JsonFormat
}

fn (e JsonInputExpression) pstr(params map[string]Value) string {
	return '${e.value.pstr(params)}${e.format}'
}

// json_input_expression is a <JSON input expression>.
fn (mut p Parser) json_input_expression() !JsonInputExpression {
	value := p.value_expression()!

	return JsonInputExpression{p.box[ValueExpression](value), p.json_input_clause()!}
}

// CompiledJsonInput is a compiled <JSON input expression>. format is true if
// it has an explicit or implicit FORMAT JSON, and encoding is its ENCODING.
struct CompiledJsonInput {
	value    BoundExpr
	format   bool
	encoding JsonEncoding
}

// compile compiles the value of the <JSON input expression>. place is where the
// value is, for the error. A dynamic parameter is a character string.
//
// A JSON-returning function (such as JSON_OBJECT) has an implicit FORMAT JSON,
// because its output clause always has a FORMAT JSON. Thus its JSON text is
// parsed. A value with a FORMAT JSON must be a JSON or a string.
//
// A binary string needs a FORMAT JSON. All other types can be cast to a
// character string.
//
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Syntax Rules, 3, 4.a, 6 and 7
fn (e JsonInputExpression) compile(mut c Compiler, place string) !CompiledJsonInput {
	format := e.format.explicit || is_json_returning_function(*e.value)
	mut compiled := e.value.compile(mut c)!
	c.set_type(mut compiled, json_value_type)
	if format {
		c.check_json_input(compiled, e.format, place)!
	} else if cast_kind(compiled.typ.typ) == .binary {
		return sqlstate_42804(place, 'a type that is not a binary string', compiled.typ.str())
	}

	return CompiledJsonInput{compiled, format, e.format.encoding}
}

// is_json_returning_function is true if the value is only a JSON-returning
// function: JSON_QUERY, or a constructor, such as JSON_OBJECT.
//
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Syntax Rules, 4
fn is_json_returning_function(e ValueExpression) bool {
	primary := value_primary_of(e) or { return false }

	return match primary {
		&JsonQuery, &JsonObjectConstructor, &JsonArrayConstructor {
			true
		}
		&AggregateFunction {
			aggregate := *primary
			aggregate is JsonArrayAggregate || aggregate is JsonObjectAggregate
		}
		else {
			false
		}
	}
}

// json_constructor_item is the SQL/JSON item of the value v of a <JSON input
// expression> of a constructor. format is true if it has an explicit or
// implicit FORMAT JSON, encoding is its ENCODING, and unique is true for WITH
// UNIQUE KEYS (see json_input_root_with):
//
// - A NULL is the SQL/JSON null.
// - A JSON is its SQL/JSON item.
// - With FORMAT JSON, a character string or a binary string is JSON text,
//   which is parsed (see json_input_root). Text that is not valid is a 22032
//   error.
// - A character string, a number or a BOOLEAN is the SQL/JSON scalar with the
//   same value. A number is exact or approximate, as for PASSING (see
//   json_path_number).
// - A datetime is a SQL/JSON string with its value in ISO 8601 form, such as
//   "2024-01-02T03:04:05" (see Time.str). This is not the cast that the
//   standard says, which gives the literal "TIMESTAMP '2024-01-02 03:04:05'".
//   Other systems can read the ISO 8601 form, but not a SQL literal.
// - All other values (such as an interval) are cast to a character string,
//   which is implementation-defined. vsql uses VARCHAR(10485760).
//
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, General Rules, 2.d.ii.1.F and 3.c.ii.1.B
fn json_constructor_item(mut conn Connection, v Value, format bool, encoding JsonEncoding, unique bool) ![]u8 {
	if v.is_null {
		return [jsonb_null]
	}
	if format || v.typ.typ == .is_json {
		return json_input_root_with(v, encoding, unique)!
	}

	return match cast_kind(v.typ.typ) {
		.character {
			json_path_string(v.string_value())
		}
		.boolean {
			[if v.bool_value() == .is_true { jsonb_true } else { jsonb_false }]
		}
		.number {
			json_path_number(mut conn, v)!
		}
		.date, .time, .timestamp {
			// A local (see above).
			text := v.str()
			json_path_string(text)
		}
		else {
			// Locals (see above).
			converted := cast_specification(mut conn, v, json_value_type)!
			text := converted.string_value()
			json_path_string(text)
		}
	}
}
