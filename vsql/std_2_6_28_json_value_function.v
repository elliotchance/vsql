module vsql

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

fn (e JsonValueFunction) pstr(params map[string]Value) string {
	mut s := 'JSON_VALUE(${e.common.pstr(params)}'
	if returning := e.returning {
		s += ' RETURNING ${returning}'
	}
	if on_empty := e.on_empty {
		s += ' ${on_empty.pstr(params)} ON EMPTY'
	}
	if on_error := e.on_error {
		s += ' ${on_error.pstr(params)} ON ERROR'
	}

	return s + ')'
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
	on_empty := compile_json_behavior(mut c, e.on_empty, to)!
	on_error := compile_json_behavior(mut c, e.on_error, to)!
	c.check_deterministic('JSON_VALUE')!

	mut args := common.bound_args()
	on_empty_arg := json_behavior_arg(mut args, on_empty)
	on_error_arg := json_behavior_arg(mut args, on_error)
	d := JsonValueData{
		path:         e.common.path
		vars:         common.vars()
		on_empty:     on_empty.kind
		on_empty_arg: on_empty_arg
		on_error:     on_error.kind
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
	path         JsonPath
	vars         JsonApiVars
	on_empty     JsonBehaviorKind
	on_empty_arg int
	on_error     JsonBehaviorKind
	on_error_arg int
}

fn eval_json_value(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as JsonValueData)
	input := eval_json_api_input(mut conn, &e.args[0], e.args[1..], d.vars, data, params)!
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
	return eval_json_value_item(mut conn, e, input, data, params) or {
		on_error := json_behavior_of(e, d.on_error, d.on_error_arg)
		if on_error.kind == .is_error {
			return err
		}
		return on_error.result(mut conn, data, params, to)!
	}
}

// eval_json_value_item is the value of the JSON_VALUE before the ON ERROR
// behavior, for an input that is not NULL.
fn eval_json_value_item(mut conn Connection, e &BoundExpr, input JsonApiInput, data Row, params map[string]Value) !Value {
	d := &(e.data as JsonValueData)
	seq := eval_json_path(mut conn, d.path, input)!
	if seq.len == 0 {
		on_empty := json_behavior_of(e, d.on_empty, d.on_empty_arg)
		if on_empty.kind == .is_error {
			return sqlstate_22035()
		}
		return on_empty.result(mut conn, data, params, e.typ)!
	}

	return cast_json_sequence(mut conn, seq, e.typ)!
}

// json_behavior_arg adds the DEFAULT of the behavior b to args. It is the index
// of the DEFAULT, or -1 if b has none.
fn json_behavior_arg(mut args []BoundExpr, b CompiledJsonBehavior) int {
	if value := b.value {
		args << value
		return args.len - 1
	}

	return -1
}

// json_behavior_of is the behavior of the kind kind with the DEFAULT that is
// the operand arg of e (see json_behavior_arg). It borrows the DEFAULT.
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
