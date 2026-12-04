module vsql

// ISO/IEC 9075-2:2023, 10.14, <JSON API common syntax>
//
// This file contains the arguments that JSON_VALUE and JSON_EXISTS share: the
// context item, the SQL/JSON path and the PASSING clause, such as "j, 'lax
// $.a[$i]' PASSING 2 AS i". The context item must be a JSON. vsql does not
// support a character string (Feature T803) or FORMAT JSON (Feature T851)
// yet.
//
// The SQL/JSON path is a character string literal. vsql parses it with the
// statement, so a path that is not valid is a syntax error.

// JsonArgument is a <JSON argument> of the PASSING clause. name is the name as
// vsql stores it (in upper case, if it is not delimited).
struct JsonArgument {
	value &ValueExpression
	name  string
}

// JsonApiCommonSyntax is a <JSON API common syntax>.
struct JsonApiCommonSyntax {
	context &ValueExpression
	path    JsonPath
	passing []JsonArgument
}

fn (e JsonApiCommonSyntax) pstr(params map[string]Value) string {
	mut s := "${e.context.pstr(params)}, '${e.path.text.replace("'", "''")}'"
	if e.passing.len > 0 {
		s += ' PASSING ' +
			e.passing.map('${it.value.pstr(params)} AS ${requote_identifier(it.name)}').join(', ')
	}

	return s
}

// json_api_common_syntax is a <JSON API common syntax>. The function that
// contains it is flagged with T821, and a PASSING clause is flagged with T823.
// The path must be valid, and each variable in it must have a <JSON argument>
// with the same name. Two <JSON argument>s cannot have the same name.
//
// ISO/IEC 9075-2:2023, 10.14, <JSON API common syntax>, Syntax Rules, 4 and 5
// ISO/IEC 9075-2:2023, 10.14, <JSON API common syntax>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 9.46, Syntax Rules, 2
fn (mut p Parser) json_api_common_syntax() !JsonApiCommonSyntax {
	context := p.value_expression()!
	p.expect(token_operator_comma)!
	text := p.character_string_literal()!.string_value()
	p.flag('T821')

	mut passing := []JsonArgument{}
	if p.accept(token_passing) {
		p.flag('T823')
		for {
			value := p.value_expression()!
			p.expect(token_as)!
			name := new_column_identifier(p.identifier()!.identifier)!.sub_entity_name
			if passing.any(it.name == name) {
				return sqlstate_42601('${requote_identifier(name)} is in PASSING more than once')
			}
			passing << JsonArgument{new_ref[ValueExpression](value), name}
			if !p.accept(token_operator_comma) {
				break
			}
		}
	}

	path := parse_json_path(text, passing.map(it.name))!

	return JsonApiCommonSyntax{new_ref[ValueExpression](context), path, passing}
}

// CompiledJsonApiCommonSyntax is the compiled context item and <JSON
// argument>s.
struct CompiledJsonApiCommonSyntax {
	context      CompileResult
	args         []CompileResult
	names        []string
	contains_agg bool
}

// JsonApiInput is the values of the context item and the variables for a row.
// context is NULL if the context item is NULL, and then vars is empty. errors
// has the error of each variable that does not have an SQL/JSON sequence. The
// error is the result of the variable, so it is handled by ON ERROR only when
// the path uses it.
struct JsonApiInput {
	context Value
	vars    map[string][][]u8
	errors  map[string]IError
}

// compile compiles the context item, which must be a JSON, and the value of
// each <JSON argument>. name is the function, for the error. A dynamic
// parameter is a JSON in the context item. The value of a <JSON argument>
// cannot be a binary string, because it needs a <JSON input clause>, which
// vsql does not support (Feature T851).
//
// ISO/IEC 9075-2:2023, 10.14, <JSON API common syntax>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Syntax Rules, 3, 5 and 7
fn (e JsonApiCommonSyntax) compile(mut c Compiler, name string) !CompiledJsonApiCommonSyntax {
	context := c.with_type(e.context.compile(mut c)!, Type{.is_json, 0, 0, false, false})
	if !context.null_parameter && context.typ.typ != .is_json {
		return sqlstate_42804('in ${name}', 'JSON', context.typ.str())
	}

	mut args := []CompileResult{}
	mut contains_agg := context.contains_agg
	for arg in e.passing {
		compiled := arg.value.compile(mut c)!
		if cast_kind(compiled.typ.typ) == .binary {
			return sqlstate_42804('in PASSING', 'a type that is not a binary string',
				compiled.typ.str())
		}
		args << compiled
		contains_agg = contains_agg || compiled.contains_agg
	}

	return CompiledJsonApiCommonSyntax{context, args, e.passing.map(it.name), contains_agg}
}

// run is the values of the context item and the variables for the row. The
// variables are not evaluated if the context item is NULL.
fn (e CompiledJsonApiCommonSyntax) run(mut conn Connection, data Row, params map[string]Value) !JsonApiInput {
	context := e.context.run(mut conn, data, params)!
	mut vars := map[string][][]u8{}
	mut errors := map[string]IError{}
	if !context.is_null {
		for i, arg in e.args {
			value := arg.run(mut conn, data, params)!
			vars[e.names[i]] = json_path_variable(mut conn, value) or {
				errors[e.names[i]] = err
				continue
			}
		}
	}

	return JsonApiInput{context, vars, errors}
}
