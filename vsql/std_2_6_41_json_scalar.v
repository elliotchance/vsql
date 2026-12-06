module vsql

// ISO/IEC 9075-2:2023, 6.41, <JSON scalar>
//
// This file contains JSON_SCALAR, which makes a JSON value that is one
// SQL/JSON scalar, such as JSON_SCALAR(1.50) or JSON_SCALAR('text').

// JsonScalar is "JSON_SCALAR ( <value expression> )".
struct JsonScalar {
	e &ValueExpression
}

fn (e JsonScalar) pstr(params map[string]Value) string {
	return 'JSON_SCALAR(${e.e.pstr(params)})'
}

// compile checks that the value is a character string, a number, a BOOLEAN
// or a datetime. A dynamic parameter is a character string.
//
// ISO/IEC 9075-2:2023, 6.41, <JSON scalar>, Syntax Rules, 1 and 2
fn (e JsonScalar) compile(mut c Compiler) !CompileResult {
	compiled := c.with_type(e.e.compile(mut c)!, Type{
		typ:  .is_varchar
		size: max_character_length
	})
	if !compiled.null_parameter && cast_kind(compiled.typ.typ) !in [.character, .number, .boolean,
		.date, .time, .timestamp] {
		return sqlstate_42804('in JSON_SCALAR', 'character string, number, BOOLEAN or datetime',
			compiled.typ.str())
	}

	return CompileResult{
		run:          fn [compiled] (mut conn Connection, data Row, params map[string]Value) !Value {
			value := compiled.run(mut conn, data, params)!

			// ISO/IEC 9075-2:2023, 6.41, <JSON scalar>, General Rules, 2.a
			if value.is_null {
				return new_null_value(.is_json)
			}

			// ISO/IEC 9075-2:2023, 6.41, <JSON scalar>, General Rules, 2.b
			//
			// A datetime is an SQL/JSON datetime. It is not a string, as it is
			// in a constructor. Other scalars are the same as a value of a
			// constructor (see json_constructor_item).
			if cast_kind(value.typ.typ) in [.date, .time, .timestamp] {
				return new_json_value(json_encoding(jsonb_datetime_node(value)))
			}

			return new_json_value(json_encoding(json_constructor_item(mut conn, value,
				false, .unspecified, false)!))
		}
		typ:          json_type
		contains_agg: compiled.contains_agg
		constant:     compiled.constant
	}.fold()
}

// json_scalar is a <JSON scalar>. It is flagged with T801.
//
// ISO/IEC 9075-2:2023, 6.41, <JSON scalar>, Conformance Rules, 1
fn (mut p Parser) json_scalar() !JsonScalar {
	p.expect(token_json_scalar)!
	p.flag('T801')
	p.expect(token_operator_left_paren)!
	e := p.value_expression()!
	p.expect(token_operator_right_paren)!

	return JsonScalar{new_ref[ValueExpression](e)}
}
