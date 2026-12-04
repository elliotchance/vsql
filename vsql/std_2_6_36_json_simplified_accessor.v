module vsql

// ISO/IEC 9075-2:2023, 6.36, <JSON simplified accessor>
//
// This file contains the simplified accessor, such as JSON('[1, 2]')[0]. It
// finds a value in a JSON with the accessors of an SQL/JSON path, after the
// value.

// JsonSimplifiedAccessor is a <JSON simplified accessor>. chain is the text of
// the <JSON simplified accessor op chain>, as it was written. query is the
// JSON_QUERY that it is the same as.
struct JsonSimplifiedAccessor {
	primary ValueExpressionPrimary
	chain   string
	query   JsonQuery
}

fn (e JsonSimplifiedAccessor) pstr(params map[string]Value) string {
	return '${e.primary.pstr(params)}${e.chain}'
}

// compile checks that the value is a JSON, and compiles the JSON_QUERY that the
// simplified accessor is the same as.
//
// ISO/IEC 9075-2:2023, 6.36, <JSON simplified accessor>, Syntax Rules, 2
fn (e JsonSimplifiedAccessor) compile(mut c Compiler) !CompileResult {
	primary := c.with_type(e.primary.compile(mut c)!, json_type)
	if primary.typ.typ != .is_json {
		return sqlstate_42804('in JSON simplified accessor', 'JSON', primary.typ.str())
	}

	return e.query.compile(mut c)!
}

// at_json_simplified_accessor_op reports whether a
// <JSON simplified accessor op> comes next. vsql supports these:
//
// - A member accessor with a key that is a delimited identifier, such as
//   ."key".
// - An array accessor, such as [0], [last] or [1 to 2].
// - The wildcard array accessor ([*]).
fn (mut p Parser) at_json_simplified_accessor_op() bool {
	return match p.peek() {
		token_operator_left_bracket {
			true
		}
		token_operator_period {
			p.peek_at(1) == token_literal_identifier
				&& p.tokens[p.pos + 1].identifier(p.text).starts_with('"')
		}
		else {
			false
		}
	}
}

// json_simplified_accessor is the <JSON simplified accessor> of primary. The
// accessors after the value are the accessors of an SQL/JSON path. Thus, vsql
// reads them with the parser of SQL/JSON paths, as the text of the path
// 'lax $' and the accessors.
//
// A simplified accessor is the same as a JSON_QUERY with WITH CONDITIONAL ARRAY
// WRAPPER, NULL ON EMPTY and NULL ON ERROR. The key of a member accessor keeps
// its case.
//
// A simplified accessor needs Feature T860, and also T864 when the value is not
// a column reference. vsql flags T864 when the value is not a name.
//
// ISO/IEC 9075-2:2023, 6.36, <JSON simplified accessor>, Syntax Rules, 1 and 3.b
// ISO/IEC 9075-2:2023, 6.36, <JSON simplified accessor>, Conformance Rules, 2 and 3
fn (mut p Parser) json_simplified_accessor(primary ValueExpressionPrimary) !ValueExpressionPrimary {
	start := p.tokens[p.pos].start
	mut end := start
	for p.at_json_simplified_accessor_op() {
		if p.peek() == token_operator_period {
			end = p.tokens[p.pos + 1].end
			p.pos += 2
			continue
		}

		// The subscripts end at the first "]".
		p.pos++
		for p.peek() != token_operator_right_bracket {
			if p.peek() == 0 {
				p.expect(token_operator_right_bracket)!
			}
			p.pos++
		}
		end = p.tokens[p.pos].end
		p.pos++
	}

	chain := p.text[start..end]
	p.flag('T860')
	if !(primary is NonparenthesizedValueExpressionPrimary && primary is &Identifier) {
		p.flag('T864')
	}

	context := new_ref[ValueExpression](ValueExpression(CommonValueExpression(DatetimePrimary(primary))))
	query := JsonQuery{
		common:   JsonApiCommonSyntax{
			context: context
			path:    parse_json_path('lax \$${chain}', []string{})!
		}
		wrapper:  .conditional
		on_empty: .is_null
		on_error: .is_null
	}

	return ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(new_ref(JsonSimplifiedAccessor{primary, chain, query})))
}
