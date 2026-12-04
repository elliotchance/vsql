module vsql

// ISO/IEC 9075-2:2023, 10.14, <JSON API common syntax>
//
// This file contains the arguments that JSON_VALUE and JSON_EXISTS share: the
// context item and the SQL/JSON path, such as "j, 'lax $.a'". The context item
// must be a JSON. vsql does not support a character string (Feature T803),
// FORMAT JSON (Feature T851) or the PASSING clause (Feature T823) yet.
//
// The SQL/JSON path is a character string literal. vsql parses it with the
// statement, so a path that is not valid is a syntax error.

// JsonApiCommonSyntax is a <JSON API common syntax>.
struct JsonApiCommonSyntax {
	context &ValueExpression
	path    JsonPath
}

fn (e JsonApiCommonSyntax) pstr(params map[string]Value) string {
	return "${e.context.pstr(params)}, '${e.path.text.replace("'", "''")}'"
}

// json_api_common_syntax is a <JSON API common syntax>. The function that
// contains it is flagged with T821. The path must be valid.
//
// ISO/IEC 9075-2:2023, 10.14, <JSON API common syntax>, Syntax Rules, 5
fn (mut p Parser) json_api_common_syntax() !JsonApiCommonSyntax {
	context := p.value_expression()!
	p.expect(token_operator_comma)!
	path := parse_json_path(p.character_string_literal()!.string_value())!
	p.flag('T821')

	return JsonApiCommonSyntax{new_ref[ValueExpression](context), path}
}

// compile compiles the context item, which must be a JSON. name is the
// function, for the error. A dynamic parameter is a JSON.
//
// ISO/IEC 9075-2:2023, 10.14, <JSON API common syntax>, Syntax Rules, 1
fn (e JsonApiCommonSyntax) compile(mut c Compiler, name string) !CompileResult {
	compiled := c.with_type(e.context.compile(mut c)!, Type{.is_json, 0, 0, false, false})
	if !compiled.null_parameter && compiled.typ.typ != .is_json {
		return sqlstate_42804('in ${name}', 'JSON', compiled.typ.str())
	}

	return compiled
}
