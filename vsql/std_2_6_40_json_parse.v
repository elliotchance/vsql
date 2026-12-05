module vsql

// ISO/IEC 9075-2:2023, 6.40, <JSON parse>
//
// This file contains JSON(text), which parses JSON text into a JSON value. A
// character string cannot be cast or assigned to a JSON. Thus JSON(text) is the
// only way to make a JSON value from a character string. The text can also be
// a binary string, such as "JSON(b FORMAT JSON ENCODING UTF16)".
//
// The concepts are in:
//
// ISO/IEC 9075-2:2023, 4.8, JSON types
// ISO/IEC 9075-2:2023, 4.8.3, Operations involving JSON values

// JsonParse is "JSON ( <string value expression> [ <JSON input clause> ] )".
// format is the <JSON input clause>. vsql does not support a <JSON key
// uniqueness constraint> (Feature T802) yet.
struct JsonParse {
	e      &ValueExpression
	format JsonFormat
}

fn (e JsonParse) pstr(params map[string]Value) string {
	return 'JSON(${e.e.pstr(params)}${e.format})'
}

// compile checks that the operand is a character string or a binary string.
// Only a binary string can have an ENCODING (42601).
//
// ISO/IEC 9075-2:2023, 6.40, <JSON parse>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Syntax Rules, 8
fn (e JsonParse) compile(mut c Compiler) !CompileResult {
	compiled := c.with_type(e.e.compile(mut c)!, Type{
		typ:  .is_varchar
		size: max_character_length
	})
	if !compiled.null_parameter {
		if !compiled.typ.typ.is_string() && !compiled.typ.typ.is_binary_string() {
			return sqlstate_42804('in JSON', 'character string or binary string', compiled.typ.str())
		}
		check_json_input_type(compiled.typ, e.format, 'in JSON')!
	}
	encoding := e.format.encoding

	// The order of the members of an object is implementation-dependent, so
	// JSON is possibly not deterministic. Thus it cannot be in a CHECK
	// constraint or a generation expression.
	//
	// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.w
	c.check_deterministic('JSON')!

	return CompileResult{
		run:          fn [compiled, encoding] (mut conn Connection, data Row, params map[string]Value) !Value {
			value := compiled.run(mut conn, data, params)!

			// ISO/IEC 9075-2:2023, 6.40, <JSON parse>, General Rules, 2
			if value.is_null {
				return new_null_value(.is_json)
			}

			// ISO/IEC 9075-2:2023, 6.40, <JSON parse>, General Rules, 3
			return new_json_value(parse_json_text(json_text_of(value, encoding)!)!)
		}
		typ:          Type{.is_json, 0, 0, false, false}
		contains_agg: compiled.contains_agg
		constant:     compiled.constant
	}.fold()
}

// json_parse is a <JSON parse>. FORMAT JSON is implicit, and an explicit
// FORMAT JSON is flagged with T851.
//
// ISO/IEC 9075-2:2023, 6.40, <JSON parse>, Syntax Rules, 2
// ISO/IEC 9075-2:2023, 6.40, <JSON parse>, Conformance Rules, 3
fn (mut p Parser) json_parse() !JsonParse {
	p.expect(token_json)!
	p.expect(token_operator_left_paren)!
	e := p.value_expression()!
	format := p.json_input_clause()!
	p.flag_if(format.explicit, 'T851')
	p.expect(token_operator_right_paren)!
	p.flag('T801')

	return JsonParse{new_ref[ValueExpression](e), format}
}
