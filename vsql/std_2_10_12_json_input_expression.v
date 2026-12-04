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
