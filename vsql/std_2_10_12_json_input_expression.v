module vsql

// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>
//
// This file contains FORMAT JSON, which says that a value is JSON text, such as
// the context item in "JSON_VALUE('{"a": 1}' FORMAT JSON, 'lax $.a')". The
// text is parsed into an SQL/JSON item. A character string can be JSON text
// (Feature T803). vsql does not parse a binary string, because it does not
// support an ENCODING yet.

// json_input_clause is true if the next tokens are a <JSON input clause>
// (FORMAT JSON).
fn (mut p Parser) json_input_clause() !bool {
	if !p.accept(token_format) {
		return false
	}
	p.expect(token_json)!

	return true
}

// check_json_input checks the type of a <JSON input expression> that has a
// FORMAT JSON (format is true if it is explicit). The value must be a JSON or a
// character string. A character string is flagged with T803. An explicit FORMAT
// JSON of a JSON is flagged with T851. place is where the value is, for the
// error.
//
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Syntax Rules, 1, 5 and 6
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Conformance Rules, 1, 2 and 3
fn (mut c Compiler) check_json_input(compiled CompileResult, format bool, place string) ! {
	if compiled.null_parameter {
		return
	}
	if compiled.typ.typ != .is_json && !compiled.typ.typ.is_string() {
		return sqlstate_42804(place, 'JSON or character string', compiled.typ.str())
	}
	if c.conn.flagging {
		if compiled.typ.typ.is_string() {
			c.conn.flag('T803')
		} else if format {
			c.conn.flag('T851')
		}
	}
}

// json_input_root is the root node of the value v of a <JSON input
// expression> that has a FORMAT JSON. v is not NULL. A JSON is its own root. A
// character string is JSON text, which is parsed. Text that is not valid is a
// 22032 error.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 4.a and 11.b.i.1.C
fn json_input_root(v Value) ![]u8 {
	if v.typ.typ == .is_json {
		return jsonb_root(v.string_value())
	}

	return jsonb_root(parse_json_text(v.string_value())!)
}

// JsonInputExpression is a <JSON input expression> of a constructor, such as
// "x" or "x FORMAT JSON". format is true if it has a FORMAT JSON.
struct JsonInputExpression {
	value  &ValueExpression
	format bool
}

fn (e JsonInputExpression) pstr(params map[string]Value) string {
	return '${e.value.pstr(params)}${format_json(e.format)}'
}

// json_input_expression is a <JSON input expression>.
fn (mut p Parser) json_input_expression() !JsonInputExpression {
	value := p.value_expression()!

	return JsonInputExpression{new_ref[ValueExpression](value), p.json_input_clause()!}
}

// CompiledJsonInput is a compiled <JSON input expression>. format is true if
// it has an explicit or implicit FORMAT JSON.
struct CompiledJsonInput {
	value  CompileResult
	format bool
}

// compile compiles the value of the <JSON input expression>. place is where the
// value is, for the error. A dynamic parameter is a character string.
//
// A JSON-returning function (such as JSON_OBJECT) has an implicit FORMAT JSON,
// because its output clause always has a FORMAT JSON. Thus its JSON text is
// parsed. A value with a FORMAT JSON must be a JSON or a character string.
//
// A binary string needs a FORMAT JSON, and vsql does not parse a binary string
// yet. Thus it cannot be a binary string. All other types can be cast to a
// character string.
//
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Syntax Rules, 3, 4.a, 6 and 7
fn (e JsonInputExpression) compile(mut c Compiler, place string) !CompiledJsonInput {
	format := e.format || is_json_returning_function(*e.value)
	compiled := c.with_type(e.value.compile(mut c)!, json_value_type)
	if format {
		c.check_json_input(compiled, e.format, place)!
	} else if cast_kind(compiled.typ.typ) == .binary {
		return sqlstate_42804(place, 'a type that is not a binary string', compiled.typ.str())
	}

	return CompiledJsonInput{compiled, format}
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
			aggregate is JsonArrayAggregate
		}
		else {
			false
		}
	}
}

// json_constructor_item is the SQL/JSON item of the value v of a <JSON input
// expression> of a constructor. format is true if it has an explicit or
// implicit FORMAT JSON:
//
// - A NULL is the SQL/JSON null.
// - A JSON is its SQL/JSON item.
// - With FORMAT JSON, a character string is JSON text, which is parsed. Text
//   that is not valid is a 22032 error.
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
fn json_constructor_item(mut conn Connection, v Value, format bool) ![]u8 {
	if v.is_null {
		return [jsonb_null]
	}
	if format || v.typ.typ == .is_json {
		return json_input_root(v)!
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
			json_path_string(v.str())
		}
		else {
			json_path_string(cast_specification(mut conn, v, json_value_type)!.string_value())
		}
	}
}
