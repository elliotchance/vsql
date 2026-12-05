module vsql

// ISO/IEC 9075-2:2023, 9.48, Casting an SQL/JSON sequence to an SQL type
//
// This file contains the conversion of the result of the SQL/JSON path of
// JSON_VALUE to its type. It also contains the ON EMPTY and ON ERROR behaviors
// that JSON_VALUE uses.

// JsonBehaviorKind is the kind of a <JSON value empty behavior> or a <JSON
// value error behavior>.
enum JsonBehaviorKind {
	is_null    // NULL
	is_error   // ERROR
	is_default // DEFAULT <value expression>
}

// JsonBehavior is a <JSON value empty behavior> or a <JSON value error
// behavior>. value is the <value expression> of a DEFAULT.
struct JsonBehavior {
	kind  JsonBehaviorKind
	value ?&ValueExpression
}

fn (b JsonBehavior) pstr(params map[string]Value) string {
	if value := b.value {
		return 'DEFAULT ${value.pstr(params)}'
	}

	return if b.kind == .is_null { 'NULL' } else { 'ERROR' }
}

// at_json_behavior is true if the next token starts a behavior.
fn (mut p Parser) at_json_behavior() bool {
	return p.peek() in [token_null, token_error, token_default]
}

// json_behavior is a behavior (see at_json_behavior). A DEFAULT that is not a
// literal is flagged with T826.
//
// ISO/IEC 9075-2:2023, 6.28, <JSON value function>, Conformance Rules, 4
fn (mut p Parser) json_behavior() !JsonBehavior {
	if p.accept(token_null) {
		return JsonBehavior{
			kind: .is_null
		}
	}
	if p.accept(token_error) {
		return JsonBehavior{
			kind: .is_error
		}
	}
	p.expect(token_default)!

	start := p.pos
	value := p.value_expression()!
	if !p.is_literal(start) {
		p.flag('T826')
	}

	return JsonBehavior{
		kind:  .is_default
		value: new_ref[ValueExpression](value)
	}
}

// is_literal is true if the tokens from start to the current token are a
// <literal>. A <literal> is a string, a number (with or without a sign), TRUE
// or FALSE.
fn (p Parser) is_literal(start int) bool {
	tokens := p.tokens[start..p.pos].map(it.token)
	return (tokens.len == 1 && tokens[0] in [token_literal_string, token_literal_number, token_true,
		token_false])
		|| (tokens.len == 2 && tokens[0] in [token_operator_plus, token_operator_minus]
			&& tokens[1] == token_literal_number)
}

// CompiledJsonBehavior is a JsonBehavior after it is compiled. value is the
// DEFAULT.
struct CompiledJsonBehavior {
	kind  JsonBehaviorKind
	value ?BoundExpr
}

// compile_json_behavior compiles the behavior b. It is NULL if it is not
// specified. A DEFAULT
// must be a value that can be cast to the type of the result.
//
// ISO/IEC 9075-2:2023, 6.28, <JSON value function>, Syntax Rules, 4 and 5
fn compile_json_behavior(mut c Compiler, b ?JsonBehavior, to Type) !CompiledJsonBehavior {
	behavior := b or { return CompiledJsonBehavior{} }
	value := behavior.value or { return CompiledJsonBehavior{behavior.kind, none} }
	compiled := c.with_type(value.compile(mut c)!, to)
	if !compiled.null_parameter {
		check_cast(compiled.typ, to)!
	}

	return CompiledJsonBehavior{behavior.kind, compiled}
}

// result is the result of the behavior: the error, NULL or the DEFAULT cast to
// the type to.
//
// ISO/IEC 9075-2:2023, 9.48, Casting an SQL/JSON sequence to an SQL type, General Rules, 4.b and 5
fn (b CompiledJsonBehavior) result(mut conn Connection, data Row, params map[string]Value, to Type, error IError) !Value {
	if value := b.value {
		return cast_specification(mut conn, value.eval(mut conn, data, params)!, to)!
	}
	if b.kind == .is_error {
		return error
	}

	return Value{
		typ:     to
		is_null: true
	}
}

// JsonBehaviorRef is a CompiledJsonBehavior whose DEFAULT is an operand of an
// expression (see json_behavior_of). value is nil if there is no DEFAULT.
struct JsonBehaviorRef {
	kind  JsonBehaviorKind
	value &BoundExpr = unsafe { nil }
}

// result is CompiledJsonBehavior.result.
fn (b JsonBehaviorRef) result(mut conn Connection, data Row, params map[string]Value, to Type, error IError) !Value {
	if !isnil(b.value) {
		return cast_specification(mut conn, b.value.eval(mut conn, data, params)!, to)!
	}
	if b.kind == .is_error {
		return error
	}

	return Value{
		typ:     to
		is_null: true
	}
}

// cast_json_sequence is the SQL value of the SQL/JSON sequence. The sequence
// must have one item, which must be a scalar or the SQL/JSON null. The errors
// are:
//
// - 22034 (more than one SQL/JSON item), if there is more than one item.
// - 2203F (SQL/JSON scalar required), if the item is an array or an object.
// - 2203G (SQL/JSON item cannot be cast to target type), if the type of the
//   item can never be cast to the type to (such as a number to a DATE).
//
// The caller gets the result of an empty sequence from the ON EMPTY behavior.
// Its error is 22035 (no SQL/JSON item).
//
// ISO/IEC 9075-2:2023, 9.48, Casting an SQL/JSON sequence to an SQL type, General Rules, 4
fn cast_json_sequence(mut conn Connection, seq [][]u8, to Type) !Value {
	if seq.len > 1 {
		return sqlstate_22034()
	}

	item := seq[0]
	if item[0] in [jsonb_empty_array, jsonb_empty_object, jsonb_array, jsonb_object] {
		return sqlstate_2203f()
	}
	if item[0] == jsonb_null {
		return Value{
			typ:     to
			is_null: true
		}
	}

	value := jsonb_scalar_value(item)
	check_cast(value.typ, to) or { return sqlstate_2203g() }

	return cast_specification(mut conn, value, to)!
}
