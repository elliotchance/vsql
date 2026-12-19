module vsql

// ISO/IEC 9075-2:2023, 10.14, <JSON API common syntax>
//
// This file contains the arguments that JSON_VALUE, JSON_QUERY and JSON_EXISTS
// share: the context item, the SQL/JSON path and the PASSING clause, such as
// "j, 'lax $.a[$i]' PASSING 2 AS i". The context item is a JSON, or a character
// string or a binary string that is JSON text (Feature T803).
//
// The SQL/JSON path is a character string literal. vsql parses it with the
// statement, so a path that is not valid is a syntax error.

// JsonArgument is a <JSON argument> of the PASSING clause. name is the name as
// vsql stores it (in upper case, if it is not delimited). format is its
// <JSON input clause>.
struct JsonArgument {
	value  &ValueExpression
	format JsonFormat
	name   string
}

// JsonApiCommonSyntax is a <JSON API common syntax>. format is the <JSON input
// clause> of the context item. path_name is the <JSON table path name> of
// JSON_TABLE, or empty if it is not specified.
struct JsonApiCommonSyntax {
	context   &ValueExpression
	format    JsonFormat
	path      JsonPath
	passing   []JsonArgument
	path_name string
}

// pstr is the path as a character string literal.
fn (path JsonPath) pstr() string {
	return "'${path.text.replace("'", "''")}'"
}

fn (e JsonApiCommonSyntax) pstr(params map[string]Value) string {
	mut s := '${e.context.pstr(params)}${e.format}, ${e.path.pstr()}'
	if e.path_name != '' {
		s += ' AS ${requote_identifier(e.path_name)}'
	}
	if e.passing.len > 0 {
		s += ' PASSING ' +
			e.passing.map('${it.value.pstr(params)}${it.format} AS ${requote_identifier(it.name)}').join(', ')
	}

	return s
}

// json_api_common_syntax is a <JSON API common syntax>. The function that
// contains it is flagged with T821, and a PASSING clause is flagged with T823.
// The path must be valid, and each variable in it must have a <JSON argument>
// with the same name. Two <JSON argument>s cannot have the same name. Only
// JSON_TABLE (in_table) can have a <JSON table path name>.
//
// ISO/IEC 9075-2:2023, 10.14, <JSON API common syntax>, Syntax Rules, 2.a, 4 and 5
// ISO/IEC 9075-2:2023, 10.14, <JSON API common syntax>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 9.46, Syntax Rules, 2
fn (mut p Parser) json_api_common_syntax(in_table bool) !JsonApiCommonSyntax {
	context := p.value_expression()!
	format := p.json_input_clause()!
	p.expect(token_operator_comma)!
	text := p.character_string_text()!
	p.flag('T821')
	mut path_name := ''
	if in_table && p.accept(token_as) {
		path_name = p.column_name_part()!
	}

	mut passing := []JsonArgument{}
	if p.accept(token_passing) {
		p.flag('T823')
		for {
			value := p.value_expression()!
			arg_format := p.json_input_clause()!
			p.expect(token_as)!
			name := new_column_identifier(p.identifier()!.identifier)!.sub_entity_name
			if passing.any(it.name == name) {
				return sqlstate_42601('${requote_identifier(name)} is in PASSING more than once')
			}
			passing << JsonArgument{p.box[ValueExpression](value), arg_format, name}
			if !p.accept(token_operator_comma) {
				break
			}
		}
	}

	// A loop, because -autofree does not free the result of a map().
	mut names := []string{cap: passing.len}
	for arg in passing {
		names << arg.name
	}
	path := parse_json_path(text, names)!
	for feature in path.features {
		p.flag(feature)
	}

	return JsonApiCommonSyntax{p.box[ValueExpression](context), format, path, passing, path_name}
}

// CompiledJsonApiCommonSyntax is the compiled context item and <JSON
// argument>s. context_encoding is the ENCODING of the context item, and
// encodings is the ENCODING of each <JSON argument>.
struct CompiledJsonApiCommonSyntax {
	context          BoundExpr
	context_encoding JsonEncoding
	args             []BoundExpr
	formats          []bool
	encodings        []JsonEncoding
	names            []string
	contains_agg     bool
}

// JsonApiInput is the values of the context item and the variables for a row.
// context is NULL if the context item is NULL, and then vars is empty.
// Otherwise, it is a JSON, or the error of JSON text that is not valid.
// errors has the error of each variable that does not have an SQL/JSON
// sequence. The error is the result of the variable, so it is handled by ON
// ERROR only when the path uses it.
struct JsonApiInput {
	context       Value
	context_error ?IError
	vars          map[string][][]u8
	errors        &JsonVariableErrors = unsafe { nil }
}

// JsonVariableErrors is the errors of the variables of the PASSING clause. It
// is a reference, because -autofree copies the errors of a map each time the
// map is copied or read. V never frees an error
// (https://github.com/vlang/v/issues/33843). It is nil when there are no
// errors.
@[heap]
struct JsonVariableErrors {
mut:
	names []string
	list  []IError
}

// add keeps the error of a variable. The list owns err.
fn (mut e JsonVariableErrors) add(name string, err IError) {
	e.names << name
	unsafe { e.list.push_many(&err, 1) }
}

// find returns a copy of the error of a variable, or none if it has no error.
fn (e &JsonVariableErrors) find(name string) ?IError {
	if isnil(e) {
		return none
	}
	i := e.names.index(name)
	return if i < 0 { none } else { copy_error(e.list[i]) }
}

// compile compiles the context item and the value of each <JSON argument>.
// name is the function, for the error. The context item always has an
// explicit or implicit FORMAT JSON, so it must be a JSON, a character string
// or a binary string. A dynamic parameter is a JSON in the context item. The
// value of a <JSON argument> that is a binary string needs a FORMAT JSON.
//
// A <JSON argument> that is a JSON-returning function (such as a JSON_QUERY
// that returns a character string) has an implicit FORMAT JSON, because its
// output clause always has a FORMAT JSON. Thus its JSON text is parsed.
//
// A variable after starts with in the path must be a character string without
// an explicit or implicit FORMAT JSON. A JSON has an implicit FORMAT JSON, so
// it cannot be one.
//
// ISO/IEC 9075-2:2023, 10.14, <JSON API common syntax>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Syntax Rules, 3, 4.a, 7 and 8
// ISO/IEC 9075-2:2023, 9.46, Syntax Rules, 8
fn (e JsonApiCommonSyntax) compile(mut c Compiler, name string) !CompiledJsonApiCommonSyntax {
	mut context := e.context.compile(mut c)!
	c.set_type(mut context, json_type)
	c.check_json_input(context, e.format, 'in ${name}')!

	mut args := []BoundExpr{}
	mut formats := []bool{}
	mut contains_agg := context.contains_agg
	for arg in e.passing {
		compiled := arg.value.compile(mut c)!
		format := arg.format.explicit || is_json_returning_function(*arg.value)
		if arg.name in e.path.initials {
			if format {
				return sqlstate_42601('\$${arg.name} after starts with cannot have FORMAT JSON')
			}
			if cast_kind(compiled.typ.typ) != .character {
				return sqlstate_42804('for \$${arg.name} after starts with', 'a character string',
					compiled.typ.str())
			}
		}
		if format {
			c.check_json_input(compiled, arg.format, 'in PASSING')!
		} else if cast_kind(compiled.typ.typ) == .binary {
			return sqlstate_42804('in PASSING', 'a type that is not a binary string',
				compiled.typ.str())
		}
		args << compiled
		formats << format
		contains_agg = contains_agg || compiled.contains_agg
	}

	return CompiledJsonApiCommonSyntax{context, e.format.encoding, args, formats, e.passing.map(it.format.encoding), e.passing.map(it.name), contains_agg}
}

// eval is the values of the context item and the variables for the row (see
// eval_json_api_input).
//
// The receiver is a reference. -autofree copies a value receiver and does not
// free the copy. eval_folded keeps the value of a constant context item in the
// expression, so in a copy it leaked. The other methods keep value receivers,
// because their results need copies of the arrays.
fn (e &CompiledJsonApiCommonSyntax) eval(mut conn Connection, data Row, params map[string]Value) !JsonApiInput {
	return eval_json_api_input(mut conn, e.context, e.args, e.vars(), data, params)!
}

// JsonApiVars is the part of a CompiledJsonApiCommonSyntax that is not an
// operand. It has the ENCODING of the context item, and the FORMAT JSON,
// ENCODING and name of each variable. A JSON function keeps it in its
// BoundData. The
// context item and the values of the variables are its first operands (see
// bound_args).
struct JsonApiVars {
	context_encoding JsonEncoding
	formats          []bool
	encodings        []JsonEncoding
	names            []string
}

fn (e CompiledJsonApiCommonSyntax) vars() JsonApiVars {
	return JsonApiVars{e.context_encoding, e.formats, e.encodings, e.names}
}

// JsonApiData is the path and the variables of a JSON function, which it keeps
// in its BoundData. The BoundData has it in an array of one element, and not as
// a reference. Thus, the expression owns it: a copy of the expression copies
// it, and -autofree frees it with the expression. A reference is never freed,
// because the copies share it. The BoundData stays small (see BoundData).
struct JsonApiData {
	path JsonPath
	vars JsonApiVars
}

// api_data is the JsonApiData of a JSON function, with path.
fn (e CompiledJsonApiCommonSyntax) api_data(path JsonPath) []JsonApiData {
	return [JsonApiData{path, e.vars()}]
}

// bound_args is the context item and then the value of each variable. They are
// the first operands of a JSON function.
fn (e CompiledJsonApiCommonSyntax) bound_args() []BoundExpr {
	// The list also has room for the DEFAULT of ON EMPTY and ON ERROR, which
	// JSON_VALUE and JSON_QUERY add (see compile_json_behavior_arg). -autofree
	// does not free the buffer that a list outgrows. Copies, because the caller
	// frees e and the list.
	mut args := []BoundExpr{cap: e.args.len + 3}
	args << own_value(e.context)
	for i in 0 .. e.args.len {
		args << own_value(e.args[i])
	}
	return args
}

// eval_json_api_input is the values of the context item and the variables for
// the row. args has the value of each variable in vars. The variables are not
// evaluated if the context item is NULL. A character string is parsed before
// the path is evaluated, even if the path does not use it, which is
// implementation-defined.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 4
fn eval_json_api_input(mut conn Connection, context_expr &BoundExpr, args []BoundExpr, vars JsonApiVars, data Row, params map[string]Value) !JsonApiInput {
	mut context := context_expr.eval(mut conn, data, params)!
	mut context_error := ?IError(none)
	mut values := map[string][][]u8{}
	mut errors := unsafe { &JsonVariableErrors(nil) }
	if !context.is_null {
		if context.typ.typ != .is_json {
			// Not an "if" guard, because -autofree does not free its value.
			root := json_input_root(context, vars.context_encoding) or {
				// The option has a copy of the error (-autofree copies an error
				// that is assigned to a ?IError), so this one is freed.
				context_error = err
				drop_error(err)
				[]u8{}
			}
			if context_error == none {
				encoded := json_encoding(root)
				context = new_json_value(encoded)
			}
		}
		for i in 0 .. vars.names.len {
			value := args[i].eval(mut conn, data, params)!
			values[vars.names[i]] = json_path_variable(mut conn, value, vars.formats[i], vars.encodings[i]) or {
				if isnil(errors) {
					errors = &JsonVariableErrors{}
				}
				errors.add(vars.names[i], err)
				continue
			}
		}
	}

	return JsonApiInput{context, context_error, values, errors}
}
