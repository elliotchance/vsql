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
fn (e JsonScalar) compile(mut c Compiler) !BoundExpr {
	mut compiled := e.e.compile(mut c)!
	c.set_type(mut compiled, Type{
		typ:  .is_varchar
		size: max_character_length
	})
	if !compiled.null_parameter && cast_kind(compiled.typ.typ) !in [.character, .number, .boolean,
		.date, .time, .timestamp] {
		return sqlstate_42804('in JSON_SCALAR', 'character string, number, BOOLEAN or datetime',
			compiled.typ.str())
	}

	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [compiled]
	// A local and assignments, and not a struct update of the call. -autofree
	// frees the result of the call after a struct update copies its fields.
	mut bound := bound_expr('JSON_SCALAR', json_type, literal_args, NoData{}, eval_json_scalar)
	unsafe {
		bound.constant = compiled.constant
	}
	// The check of fold, then fold_always, because -autofree does not free
	// the receiver of fold (fold can return it).
	if c.folds_expr(bound) {
		return bound.fold_always(mut c)
	}

	return bound
}

fn eval_json_scalar(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	value := e.args[0].eval(mut conn, data, params)!

	// ISO/IEC 9075-2:2023, 6.41, <JSON scalar>, General Rules, 2.a
	if value.is_null {
		return new_null_value(.is_json)
	}

	// ISO/IEC 9075-2:2023, 6.41, <JSON scalar>, General Rules, 2.b
	//
	// A datetime is an SQL/JSON datetime. It is not a string, as it is in a
	// constructor. Other scalars are the same as a value of a constructor (see
	// json_constructor_item).
	if cast_kind(value.typ.typ) in [.date, .time, .timestamp] {
		// Locals, because -autofree does not free a call result that is an
		// argument.
		node := jsonb_datetime_node(value)
		encoded := json_encoding(node)
		return new_json_value(encoded)
	}

	// Locals, because -autofree does not free a call result that is an argument.
	node := json_constructor_item(mut conn, value, false, .unspecified, false)!
	encoded := json_encoding(node)
	return new_json_value(encoded)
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

	return JsonScalar{p.box[ValueExpression](e)}
}
