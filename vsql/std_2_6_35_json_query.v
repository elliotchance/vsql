module vsql

// ISO/IEC 9075-2:2023, 6.35, <JSON query>
//
// This file contains JSON_QUERY. JSON_QUERY is the JSON value (such as an
// array or an object) that an SQL/JSON path finds in a JSON. An example is
// JSON_QUERY(j, 'lax $.items[*]' WITH ARRAY WRAPPER).

// JsonQuery is a <JSON query>. Each option that is none is not specified.
// omit_quotes is true for OMIT QUOTES, and false for KEEP QUOTES.
struct JsonQuery {
	common      JsonApiCommonSyntax
	returning   ?Type
	wrapper     ?JsonWrapper
	omit_quotes ?bool
	on_empty    ?JsonQueryBehavior
	on_error    ?JsonQueryBehavior
}

fn (e JsonQuery) pstr(params map[string]Value) string {
	mut s := 'JSON_QUERY(${e.common.pstr(params)}'
	if returning := e.returning {
		s += ' RETURNING ${returning}'
	}
	if wrapper := e.wrapper {
		s += ' ${wrapper} WRAPPER'
	}
	if omit_quotes := e.omit_quotes {
		s += if omit_quotes { ' OMIT QUOTES' } else { ' KEEP QUOTES' }
	}
	if on_empty := e.on_empty {
		s += ' ${on_empty} ON EMPTY'
	}
	if on_error := e.on_error {
		s += ' ${on_error} ON ERROR'
	}

	return s + ')'
}

// compile checks the type of the result. The context item is always a JSON,
// so the result is a JSON unless RETURNING has another type. vsql does not
// support a character string yet (Feature T803), so it must be a JSON. OMIT
// QUOTES needs a character string, so it cannot be used yet. vsql cannot know
// which member of an object it finds when more than one member has the same
// key, so JSON_QUERY is possibly not deterministic.
//
// ISO/IEC 9075-2:2023, 6.35, <JSON query>, Syntax Rules, 1, 2, 3, 4, 5, 6 and 7
// ISO/IEC 9075-2:2023, 10.13, <JSON output clause>, Syntax Rules, 2
// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.g
fn (e JsonQuery) compile(mut c Compiler) !CompileResult {
	common := e.common.compile(mut c, 'JSON_QUERY')!
	to := e.returning or { json_type }
	if to.typ != .is_json {
		return sqlstate_42804('in RETURNING', 'JSON', to.str())
	}
	if e.omit_quotes or { false } {
		return sqlstate_42601('OMIT QUOTES needs RETURNING a character string')
	}
	wrapper := e.wrapper or { JsonWrapper.without }
	on_empty := e.on_empty or { JsonQueryBehavior.is_null }
	on_error := e.on_error or { JsonQueryBehavior.is_null }
	c.check_deterministic('JSON_QUERY')!

	return CompileResult{
		run:          fn [e, common, wrapper, on_empty, on_error] (mut conn Connection, data Row, params map[string]Value) !Value {
			input := common.run(mut conn, data, params)!

			// - GR 1
			if input.context.is_null {
				return Value{
					typ:     json_type
					is_null: true
				}
			}

			// - GR 2 to 6. An error of the path, or of the sequence, is the
			// result of the ON ERROR behavior.
			seq := eval_json_path(e.common.path, input) or { return on_error.result(err)! }
			return json_sequence_item(seq, wrapper, on_empty) or { return on_error.result(err)! }
		}
		typ:          to
		contains_agg: common.contains_agg
	}
}

// json_query is a <JSON query>. It is flagged with T828. A wrapper is flagged
// with T829, and ON EMPTY and ON ERROR are flagged with T825. A wrapper that
// is WITH cannot have QUOTES. A RETURNING JSON is flagged with T801 by the
// data type.
//
// ISO/IEC 9075-2:2023, 6.35, <JSON query>, Syntax Rules, 8
// ISO/IEC 9075-2:2023, 10.13, <JSON output clause>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 6.35, <JSON query>, Conformance Rules, 1, 2, 3 and 4
fn (mut p Parser) json_query() !JsonQuery {
	p.expect(token_json_query)!
	p.flag('T828')
	p.expect(token_operator_left_paren)!
	common := p.json_api_common_syntax()!
	mut returning := ?Type(none)
	if p.accept(token_returning) {
		returning = p.data_type()!
	}

	mut wrapper := ?JsonWrapper(none)
	if p.accept(token_without) {
		wrapper = .without
	} else if p.accept(token_with) {
		wrapper = if p.accept(token_conditional) {
			JsonWrapper.conditional
		} else {
			p.accept(token_unconditional)
			JsonWrapper.unconditional
		}
	}
	if w := wrapper {
		p.flag('T829')
		p.accept(token_array)
		p.expect(token_wrapper)!
		if w != .without && p.peek() in [token_keep, token_omit] {
			return sqlstate_42601('QUOTES cannot be used with ${w} WRAPPER')
		}
	}

	mut omit_quotes := ?bool(none)
	if p.peek() in [token_keep, token_omit] {
		omit := p.accept(token_omit)
		if !omit {
			p.expect(token_keep)!
		}
		omit_quotes = omit
		p.expect(token_quotes)!
		if p.accept(token_on) {
			p.expect(token_scalar)!
			p.expect(token_string)!
		}
	}

	mut on_empty := ?JsonQueryBehavior(none)
	mut on_error := ?JsonQueryBehavior(none)
	if p.at_json_query_behavior() {
		behavior := p.json_query_behavior()!
		p.flag('T825')
		p.expect(token_on)!
		if p.accept(token_empty) {
			on_empty = behavior
			if p.at_json_query_behavior() {
				on_error = p.json_query_behavior()!
				p.expect(token_on)!
				p.expect(token_error)!
			}
		} else {
			p.expect(token_error)!
			on_error = behavior
		}
	}
	p.expect(token_operator_right_paren)!

	return JsonQuery{common, returning, wrapper, omit_quotes, on_empty, on_error}
}

// at_json_query_behavior is true if the next token starts a behavior of
// JSON_QUERY.
fn (mut p Parser) at_json_query_behavior() bool {
	return p.peek() in [token_null, token_error, token_empty]
}

// json_query_behavior is a <JSON query empty behavior> or a <JSON query error
// behavior>.
fn (mut p Parser) json_query_behavior() !JsonQueryBehavior {
	if p.accept(token_null) {
		return .is_null
	}
	if p.accept(token_error) {
		return .is_error
	}
	p.expect(token_empty)!
	if p.accept(token_object) {
		return .empty_object
	}
	p.expect(token_array)!

	return .empty_array
}
