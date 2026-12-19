module vsql

import strings

// ISO/IEC 9075-2:2023, 6.35, <JSON query>
//
// This file contains JSON_QUERY. JSON_QUERY is the JSON value (such as an
// array or an object) that an SQL/JSON path finds in a JSON. An example is
// JSON_QUERY(j, 'lax $.items[*]' WITH ARRAY WRAPPER). The result is a JSON, or
// the JSON text of the value as a character string or a binary string.

// JsonQuery is a <JSON query>. Each option that is none is not specified.
// format is the FORMAT of the RETURNING. omit_quotes is true for OMIT QUOTES,
// and false for KEEP QUOTES.
struct JsonQuery {
	common      JsonApiCommonSyntax
	returning   ?Type
	format      JsonFormat
	wrapper     ?JsonWrapper
	omit_quotes ?bool
	on_empty    ?JsonQueryBehavior
	on_error    ?JsonQueryBehavior
}

// A builder and locals, because -autofree frees neither the old value of
// "s +=" nor a call result in an interpolation.
fn (e JsonQuery) pstr(params map[string]Value) string {
	mut sb := strings.new_builder(64)
	common := e.common.pstr(params)
	sb.write_string('JSON_QUERY(')
	sb.write_string(common)
	if returning := e.returning {
		typ := returning.str()
		format := e.format.str()
		sb.write_string(' RETURNING ')
		sb.write_string(typ)
		sb.write_string(format)
	}
	if wrapper := e.wrapper {
		text := wrapper.str()
		sb.write_string(' ')
		sb.write_string(text)
		sb.write_string(' WRAPPER')
	}
	if omit_quotes := e.omit_quotes {
		sb.write_string(if omit_quotes { ' OMIT QUOTES' } else { ' KEEP QUOTES' })
	}
	if on_empty := e.on_empty {
		text := on_empty.str()
		sb.write_string(' ')
		sb.write_string(text)
		sb.write_string(' ON EMPTY')
	}
	if on_error := e.on_error {
		text := on_error.str()
		sb.write_string(' ')
		sb.write_string(text)
		sb.write_string(' ON ERROR')
	}

	sb.write_string(')')
	return sb.str()
}

// compile checks the type of the result, which must be a JSON or a string (see
// check_json_output). Without a RETURNING, it is a JSON if the context item is
// a JSON. Otherwise, it is a character string, which is
// implementation-defined. vsql uses VARCHAR(10485760). OMIT QUOTES needs a
// string. vsql cannot
// know which member of an object it finds when more than one member has the
// same key, so JSON_QUERY is possibly not deterministic.
//
// ISO/IEC 9075-2:2023, 6.35, <JSON query>, Syntax Rules, 1, 2, 3, 4, 5, 6 and 7
// ISO/IEC 9075-2:2023, 10.13, <JSON output clause>, Syntax Rules, 1, 2 and 3
// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.h
fn (e JsonQuery) compile(mut c Compiler) !BoundExpr {
	common := e.common.compile(mut c, 'JSON_QUERY')!
	to := e.returning or {
		if common.context.typ.typ == .is_json { json_type } else { json_value_type }
	}
	check_json_output(to, e.format)!
	encoding := e.format.encoding
	omit_quotes := e.omit_quotes or { false }
	if omit_quotes && to.typ == .is_json {
		return sqlstate_42601('OMIT QUOTES cannot be used with RETURNING JSON')
	}
	wrapper := e.wrapper or { JsonWrapper.without }
	on_empty := e.on_empty or { JsonQueryBehavior.is_null }
	on_error := e.on_error or { JsonQueryBehavior.is_null }
	c.check_deterministic('JSON_QUERY')!

	d := JsonQueryData{common.api_data(e.common.path), encoding, wrapper, omit_quotes, on_empty, on_error}

	// JSON_QUERY is possibly not deterministic, so op is empty.
	return BoundExpr{
		...bound_expr('', to, common.bound_args(), d, eval_json_query)
		contains_agg: common.contains_agg
	}
}

// JsonQueryData is the BoundData of JSON_QUERY. The operands are the context
// item and the variables.
struct JsonQueryData {
	api         []JsonApiData
	encoding    JsonEncoding
	wrapper     JsonWrapper
	omit_quotes bool
	on_empty    JsonQueryBehavior
	on_error    JsonQueryBehavior
}

fn eval_json_query(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as JsonQueryData)
	api := &d.api[0]
	input := eval_json_api_input(mut conn, &e.args[0], e.args[1..], api.vars, data, params)!
	to := e.typ

	// - GR 1
	if input.context.is_null {
		return Value{
			typ:     to
			is_null: true
		}
	}

	// - GR 2 to 6. An error of the path, or of the sequence, is the result of
	// the ON ERROR behavior.
	if to.typ == .is_json {
		seq := eval_json_path(mut conn, api.path, input) or { return d.on_error.result(err)! }
		return json_sequence_item(seq, d.wrapper, d.on_empty) or {
			return d.on_error.result(err)!
		}
	}
	seq := eval_json_path(mut conn, api.path, input) or {
		return d.on_error.text_result(mut conn, to, d.encoding, err)!
	}
	return serialize_json_sequence(mut conn, seq, d.wrapper, d.omit_quotes, d.on_empty,
		to, d.encoding) or { return d.on_error.text_result(mut conn, to, d.encoding, err)! }
}

// json_query is a <JSON query>. It is flagged with T828. A wrapper is flagged
// with T829, and ON EMPTY and ON ERROR are flagged with T825. A wrapper that
// is WITH cannot have QUOTES. A RETURNING JSON is flagged with T801 by the
// data type. A RETURNING with a string type is flagged with T803, and a
// RETURNING JSON FORMAT JSON is flagged with T851 (see json_returning).
//
// ISO/IEC 9075-2:2023, 6.35, <JSON query>, Syntax Rules, 8
// ISO/IEC 9075-2:2023, 10.13, <JSON output clause>, Conformance Rules, 1, 2 and 3
// ISO/IEC 9075-2:2023, 6.35, <JSON query>, Conformance Rules, 1, 2, 3 and 4
fn (mut p Parser) json_query() !JsonQuery {
	p.expect(token_json_query)!
	p.flag('T828')
	p.expect(token_operator_left_paren)!
	common := p.json_api_common_syntax(false)!
	mut returning := ?Type(none)
	mut format := JsonFormat{}
	if p.accept(token_returning) {
		typ, f := p.json_returning()!
		returning = typ
		format = f
	}

	w, has_wrapper := p.json_wrapper_behavior()!
	p.flag_if(has_wrapper, 'T829')
	wrapper := if has_wrapper { ?JsonWrapper(w) } else { ?JsonWrapper(none) }
	omit, has_quotes := p.json_quotes_behavior()!
	omit_quotes := if has_quotes { ?bool(omit) } else { ?bool(none) }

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

	return JsonQuery{common, returning, format, wrapper, omit_quotes, on_empty, on_error}
}

// json_wrapper_behavior is a <JSON query wrapper behavior>, or a <JSON table
// formatted column wrapper behavior>, which is the same. The second value is
// false if there is no WRAPPER. WITH is UNCONDITIONAL if it is not
// CONDITIONAL. A wrapper that is WITH cannot have QUOTES after it.
//
// ISO/IEC 9075-2:2023, 6.35, <JSON query>, Syntax Rules, 8
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.f.vi and 1.f.vii
fn (mut p Parser) json_wrapper_behavior() !(JsonWrapper, bool) {
	mut wrapper := JsonWrapper.without
	if p.accept(token_with) {
		wrapper = if p.accept(token_conditional) {
			JsonWrapper.conditional
		} else {
			p.accept(token_unconditional)
			JsonWrapper.unconditional
		}
	} else if !p.accept(token_without) {
		return wrapper, false
	}
	p.accept(token_array)
	p.expect(token_wrapper)!
	if wrapper != .without && p.peek() in [token_keep, token_omit] {
		return sqlstate_42601('QUOTES cannot be used with ${wrapper} WRAPPER')
	}

	return wrapper, true
}

// json_quotes_behavior is true for OMIT QUOTES and false for KEEP QUOTES. The
// second value is false if there is no QUOTES.
fn (mut p Parser) json_quotes_behavior() !(bool, bool) {
	if p.peek() !in [token_keep, token_omit] {
		return false, false
	}
	omit := p.accept(token_omit)
	if !omit {
		p.expect(token_keep)!
	}
	p.expect(token_quotes)!
	if p.accept(token_on) {
		p.expect(token_scalar)!
		p.expect(token_string)!
	}

	return omit, true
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
