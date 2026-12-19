module vsql

// ISO/IEC 9075-2:2023, 6.37, <JSON serialize>
//
// This file contains JSON_SERIALIZE, which converts a JSON value to its JSON
// text, such as JSON_SERIALIZE(j RETURNING VARCHAR(100)).
//
// The value is a <JSON value expression>, which must be a JSON. A <JSON typed
// value function> (JSON(text) or JSON_SCALAR) is one of these.
//
// ISO/IEC 9075-2:2023, 6.38, <JSON value expression>
// ISO/IEC 9075-2:2023, 6.39, <JSON typed value function>

// JsonSerialize is "JSON_SERIALIZE ( <JSON value expression> [ <JSON output
// clause> ] )".
struct JsonSerialize {
	e         &ValueExpression
	returning ?JsonOutputClause
}

fn (e JsonSerialize) pstr(params map[string]Value) string {
	// Locals, and append_string to free the old value, because -autofree does not free the old value of "+=", or a call result in an
	// interpolation.
	value := e.e.pstr(params)
	mut s := 'JSON_SERIALIZE(${value}'
	if returning := e.returning {
		text := returning.str()
		s = append_string(s, text, '')
	}
	s = append_string(s, ')', '')

	return s
}

// compile checks that the value is a JSON, and that the result is a character
// string or a binary string. Without a RETURNING, the result is a character
// string, which is implementation-defined. vsql uses VARCHAR(10485760). A
// dynamic parameter is a JSON. Only a binary string can have an ENCODING (see
// check_json_output).
//
// The order of the members of an object in the text is
// implementation-dependent, so JSON_SERIALIZE is possibly not deterministic.
// Thus it cannot be in a CHECK constraint or a generation expression.
//
// ISO/IEC 9075-2:2023, 6.37, <JSON serialize>, Syntax Rules, 1, 2, 3 and 4
// ISO/IEC 9075-2:2023, 6.38, <JSON value expression>, Syntax Rules, 1 and 2
// ISO/IEC 9075-2:2023, 9.43, Serializing an SQL/JSON item, Syntax Rules, 1 and 2.a
// ISO/IEC 9075-2:2023, 10.13, <JSON output clause>, Syntax Rules, 2.a and 2.b
// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.v
fn (e JsonSerialize) compile(mut c Compiler) !BoundExpr {
	mut compiled := e.e.compile(mut c)!
	c.set_type(mut compiled, json_type)
	if !compiled.null_parameter && compiled.typ.typ != .is_json {
		return sqlstate_42804('in JSON_SERIALIZE', 'JSON', compiled.typ.str())
	}
	to := if returning := e.returning { returning.typ } else { json_value_type }
	encoding := json_output_encoding(e.returning)
	if !to.typ.is_string() && !to.typ.is_binary_string() {
		return sqlstate_42804('in RETURNING', 'character string or binary string',
			to.str())
	}
	check_json_output(to, JsonFormat{ encoding: encoding })!
	c.check_deterministic('JSON_SERIALIZE')!

	// JSON_SERIALIZE is possibly not deterministic, so op is empty.
	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [compiled]
	return bound_expr('', to, literal_args, JsonSerializeData{encoding}, eval_json_serialize)
}

// JsonSerializeData is the BoundData of JSON_SERIALIZE: the ENCODING of the
// result.
struct JsonSerializeData {
	encoding JsonEncoding
}

fn eval_json_serialize(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	value := e.args[0].eval(mut conn, data, params)!

	// ISO/IEC 9075-2:2023, 6.37, <JSON serialize>, General Rules, 1 and 2
	if value.is_null {
		return Value{
			typ:     e.typ
			is_null: true
		}
	}

	// ISO/IEC 9075-2:2023, 6.37, <JSON serialize>, General Rules, 3 and 3.a
	// ISO/IEC 9075-2:2023, 9.43, Serializing an SQL/JSON item, General Rules, 2.a.ii.2
	//
	// No JSON text is an SQL/JSON datetime. Thus there is no JSON text for a
	// value that is or has a datetime (such as JSON_SCALAR(CURRENT_DATE)).
	if jsonb_has_datetime(jsonb_root(value.string_value())) {
		return sqlstate_22032('an SQL/JSON datetime cannot be in JSON text')
	}

	return json_text_value(mut conn, serialize_json(value.string_value()), e.typ,
		(e.data as JsonSerializeData).encoding)!
}

// json_serialize is a <JSON serialize>. It is flagged with T801. The result
// is always a character string or a binary string, so it is also flagged with
// T803, as the constructors are without a RETURNING. A FORMAT JSON is flagged
// with T851.
//
// ISO/IEC 9075-2:2023, 6.37, <JSON serialize>, Conformance Rules, 1 and 2
// ISO/IEC 9075-2:2023, 10.13, <JSON output clause>, Conformance Rules, 2
fn (mut p Parser) json_serialize() !JsonSerialize {
	p.expect(token_json_serialize)!
	p.flag('T801')
	p.expect(token_operator_left_paren)!
	e := p.value_expression()!
	mut returning := ?JsonOutputClause(none)
	if p.peek() == token_returning {
		r := p.json_output_clause()!
		p.flag_if(r.format.explicit, 'T851')
		returning = r
	} else {
		p.flag('T803')
	}
	p.expect(token_operator_right_paren)!

	return JsonSerialize{p.box[ValueExpression](e), returning}
}
