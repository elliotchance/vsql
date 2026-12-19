module vsql

import strings

// ISO/IEC 9075-2:2023, 6.28, <JSON value function>
//
// This file contains JSON_VALUE. JSON_VALUE is the SQL value of the scalar that
// an SQL/JSON path finds in a JSON. An example is JSON_VALUE(j, 'lax $.price'
// RETURNING NUMERIC(10, 2)).

// JsonValueFunction is a <JSON value function>. A behavior that is none is not
// specified (NULL).
struct JsonValueFunction {
	common    JsonApiCommonSyntax
	returning ?Type
	on_empty  ?JsonBehavior
	on_error  ?JsonBehavior
}

// A builder and locals, because -autofree frees neither the old value of
// "s +=" nor a call result in an interpolation.
fn (e JsonValueFunction) pstr(params map[string]Value) string {
	mut sb := strings.new_builder(64)
	common := e.common.pstr(params)
	sb.write_string('JSON_VALUE(')
	sb.write_string(common)
	if returning := e.returning {
		typ := returning.str()
		sb.write_string(' RETURNING ')
		sb.write_string(typ)
	}
	if on_empty := e.on_empty {
		text := on_empty.pstr(params)
		sb.write_string(' ')
		sb.write_string(text)
		sb.write_string(' ON EMPTY')
	}
	if on_error := e.on_error {
		text := on_error.pstr(params)
		sb.write_string(' ')
		sb.write_string(text)
		sb.write_string(' ON ERROR')
	}

	sb.write_string(')')
	return sb.str()
}

// json_value_type is the type of a JSON_VALUE without a RETURNING. It is
// implementation-defined.
const json_value_type = Type{
	typ:  .is_varchar
	size: max_character_length
}

// compile checks the type of the result, which must be a character string, a
// number, a BOOLEAN or a datetime. vsql cannot know which member of an object
// it finds when more than one member has the same key, so JSON_VALUE is
// possibly not deterministic.
//
// ISO/IEC 9075-2:2023, 6.28, <JSON value function>, Syntax Rules, 1, 2 and 3
// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.g
fn (e JsonValueFunction) compile(mut c Compiler) !BoundExpr {
	common := e.common.compile(mut c, 'JSON_VALUE')!
	to := e.returning or { json_value_type }
	if cast_kind(to.typ) !in [.number, .character, .date, .time, .timestamp, .boolean] {
		return sqlstate_42804('in RETURNING', 'character string, number, BOOLEAN or datetime',
			to.str())
	}
	mut args := common.bound_args()
	on_empty, on_empty_arg := compile_json_behavior_arg(mut c, e.on_empty, to, mut args)!
	on_error, on_error_arg := compile_json_behavior_arg(mut c, e.on_error, to, mut args)!
	c.check_deterministic('JSON_VALUE')!

	d := JsonValueData{
		api:          common.api_data(e.common.path)
		on_empty:     on_empty
		on_empty_arg: on_empty_arg
		on_error:     on_error
		on_error_arg: on_error_arg
	}

	// JSON_VALUE is possibly not deterministic, so op is empty.
	return BoundExpr{
		...bound_expr('', to, args, d, eval_json_value)
		contains_agg: common.contains_agg
	}
}

// JsonValueData is the BoundData of JSON_VALUE. The operands are the context
// item, the variables, and then the DEFAULT of each behavior that has one.
// on_empty_arg and on_error_arg are the index of that DEFAULT, or -1.
struct JsonValueData {
	api          []JsonApiData
	on_empty     JsonBehaviorKind
	on_empty_arg int
	on_error     JsonBehaviorKind
	on_error_arg int
}

fn eval_json_value(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as JsonValueData)
	api := &d.api[0]
	input := eval_json_api_input(mut conn, &e.args[0], e.args[1..], api.vars, data, params)!
	to := e.typ

	// - GR 2
	if input.context.is_null {
		return Value{
			typ:     to
			is_null: true
		}
	}

	// - GR 3 to 6. An error of the path or of the cast is the result of the ON
	// ERROR behavior.
	on_error := json_behavior_of(e, d.on_error, d.on_error_arg)
	seq := eval_json_path(mut conn, api.path, input) or {
		return on_error.result(mut conn, data, params, to, err)!
	}
	if seq.len == 0 {
		return json_behavior_of(e, d.on_empty, d.on_empty_arg).result(mut conn, data,
			params, to, sqlstate_22035()) or { return on_error.result(mut conn, data, params, to, err)! }
	}
	return cast_json_sequence(mut conn, seq, to) or {
		return on_error.result(mut conn, data, params, to, err)!
	}
}

// json_behavior_of is the behavior of the kind kind with the DEFAULT that is
// the operand arg of e (see compile_json_behavior_arg). It borrows the DEFAULT.
fn json_behavior_of(e &BoundExpr, kind JsonBehaviorKind, arg int) JsonBehaviorRef {
	if arg < 0 {
		return JsonBehaviorRef{
			kind: kind
		}
	}

	return JsonBehaviorRef{kind, &e.args[arg]}
}

// json_value_function is a <JSON value function>. ON EMPTY and ON ERROR are
// flagged with T825.
//
// ISO/IEC 9075-2:2023, 6.28, <JSON value function>, Conformance Rules, 1, 2 and 3
fn (mut p Parser) json_value_function() !JsonValueFunction {
	p.expect(token_json_value)!
	p.expect(token_operator_left_paren)!
	common := p.json_api_common_syntax(false)!
	mut returning := ?Type(none)
	if p.accept(token_returning) {
		returning = p.data_type()!
	}

	mut on_empty := ?JsonBehavior(none)
	mut on_error := ?JsonBehavior(none)
	if p.at_json_behavior() {
		behavior := p.json_behavior()!
		p.flag('T825')
		p.expect(token_on)!
		if p.accept(token_empty) {
			on_empty = behavior
			if p.at_json_behavior() {
				on_error = p.json_behavior()!
				p.expect(token_on)!
				p.expect(token_error)!
			}
		} else {
			p.expect(token_error)!
			on_error = behavior
		}
	}
	p.expect(token_operator_right_paren)!

	return JsonValueFunction{common, returning, on_empty, on_error}
}
