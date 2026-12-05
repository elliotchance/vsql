module vsql

// ISO/IEC 9075-2:2023, 8.23, <JSON exists predicate>
//
// This file contains JSON_EXISTS, which is true if an SQL/JSON path finds at
// least one item in a JSON, such as JSON_EXISTS(j, 'lax $.tags[0]').

// JsonExistsBehavior is a <JSON exists error behavior>.
enum JsonExistsBehavior {
	is_false   // FALSE
	is_true    // TRUE
	is_unknown // UNKNOWN
	is_error   // ERROR
}

// JsonExistsPredicate is a <JSON exists predicate>. on_error is FALSE if it is
// not specified.
//
// ISO/IEC 9075-2:2023, 8.23, <JSON exists predicate>, Syntax Rules, 1
struct JsonExistsPredicate {
	common       JsonApiCommonSyntax
	on_error     JsonExistsBehavior
	has_on_error bool
}

fn (e JsonExistsPredicate) pstr(params map[string]Value) string {
	if !e.has_on_error {
		return 'JSON_EXISTS(${e.common.pstr(params)})'
	}

	behavior := match e.on_error {
		.is_false { 'FALSE' }
		.is_true { 'TRUE' }
		.is_unknown { 'UNKNOWN' }
		.is_error { 'ERROR' }
	}

	return 'JSON_EXISTS(${e.common.pstr(params)} ${behavior} ON ERROR)'
}

// compile compiles the predicate. vsql cannot know which member of an object
// it finds when more than one member has the same key, so JSON_EXISTS is
// possibly not deterministic.
//
// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.al
fn (e JsonExistsPredicate) compile(mut c Compiler) !CompileResult {
	common := e.common.compile(mut c, 'JSON_EXISTS')!
	c.check_deterministic('JSON_EXISTS')!

	return CompileResult{
		run:          fn [e, common] (mut conn Connection, data Row, params map[string]Value) !Value {
			input := common.run(mut conn, data, params)!

			// - GR 1
			if input.context.is_null {
				return new_unknown_value()
			}

			// - GR 2 to 4
			seq := eval_json_path(mut conn, e.common.path, input) or {
				return match e.on_error {
					.is_false { new_boolean_value(false) }
					.is_true { new_boolean_value(true) }
					.is_unknown { new_unknown_value() }
					.is_error { err }
				}
			}
			return new_boolean_value(seq.len > 0)
		}
		typ:          new_type('BOOLEAN', 0, 0)
		contains_agg: common.contains_agg
	}
}

// json_exists_predicate is a <JSON exists predicate>. ON ERROR is flagged with
// T825.
//
// ISO/IEC 9075-2:2023, 8.23, <JSON exists predicate>, Conformance Rules, 1 and 2
fn (mut p Parser) json_exists_predicate() !JsonExistsPredicate {
	p.expect(token_json_exists)!
	p.expect(token_operator_left_paren)!
	common := p.json_api_common_syntax(false)!
	mut on_error := JsonExistsBehavior.is_false
	mut has_on_error := true
	if p.accept(token_true) {
		on_error = .is_true
	} else if p.accept(token_false) {
		on_error = .is_false
	} else if p.accept(token_unknown) {
		on_error = .is_unknown
	} else if p.accept(token_error) {
		on_error = .is_error
	} else {
		has_on_error = false
	}
	if has_on_error {
		p.flag('T825')
		p.expect(token_on)!
		p.expect(token_error)!
	}
	p.expect(token_operator_right_paren)!

	return JsonExistsPredicate{common, on_error, has_on_error}
}
