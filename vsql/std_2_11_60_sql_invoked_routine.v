module vsql

import time

// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
//
// Define an SQL-invoked routine.
//
// Only a <schema function> that's an external routine (a <routine body> that's
// an <external body reference>) is supported, and only to register the C
// function that's its body (see Connection.create_function, which
// VSQLCreateFunction of libvsql uses). It can't be run as a statement, since
// there's no external routine for it to find (0A000).

// A SchemaFunction is a CREATE FUNCTION. Its characteristics are checked by
// new_schema_function, which sets the fields after them.
struct SchemaFunction {
	name            Identifier
	parameters      []SqlParameterDeclaration
	return_type     Type
	characteristics []RoutineCharacteristic
mut:
	body ExternalBodyReference
	// called_on_null_input is false for RETURNS NULL ON NULL INPUT, so the
	// result is NULL when any argument is NULL, without calling the function.
	called_on_null_input bool = true
}

// A SqlParameterDeclaration is an <SQL parameter declaration>. The name is
// empty when it doesn't have one.
struct SqlParameterDeclaration {
	name string
	typ  Type
}

enum RoutineCharacteristicKind {
	language
	parameter_style
	specific
	deterministic
	sql_data_access
	null_call
}

fn (kind RoutineCharacteristicKind) str() string {
	return match kind {
		.language { '<language clause>' }
		.parameter_style { '<parameter style clause>' }
		.specific { '<specific name>' }
		.deterministic { '<deterministic characteristic>' }
		.sql_data_access { '<SQL-data access indication>' }
		.null_call { '<null-call clause>' }
	}
}

// A RoutineCharacteristic is a <routine characteristic>, such as LANGUAGE C
// (the language is the value) or NO SQL (the value is the whole
// characteristic).
struct RoutineCharacteristic {
	kind  RoutineCharacteristicKind
	value string
}

// An ExternalBodyReference is an <external body reference>. The name, the
// parameter style and the security are empty when they aren't given.
struct ExternalBodyReference {
mut:
	name            string
	parameter_style string
	security        string
}

// new_schema_function checks the Syntax Rules of a CREATE FUNCTION whose body
// is a C function. A statement that the standard doesn't allow is a syntax error
// (42601), and one that's valid but isn't supported is 0A000.
fn new_schema_function(spec SchemaFunction, body ExternalBodyReference) !SchemaFunction {
	mut f := SchemaFunction{
		...spec
		body: body
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.a
	mut characteristics := map[RoutineCharacteristicKind]string{}
	for c in spec.characteristics {
		if c.kind in characteristics {
			return sqlstate_42601('CREATE FUNCTION can only have one ${c.kind}')
		}
		characteristics[c.kind] = c.value
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.b
	if style := characteristics[.parameter_style] {
		if body.parameter_style != '' {
			return sqlstate_42601('CREATE FUNCTION can only have one <parameter style clause>')
		}
		f.body.parameter_style = style
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 15
	mut names := map[string]bool{}
	for param in spec.parameters {
		if param.name != '' {
			if param.name in names {
				return sqlstate_42601('CREATE FUNCTION has more than one parameter named ${param.name}')
			}
			names[param.name] = true
		}
	}

	// Without a <language clause> it's LANGUAGE SQL, and an SQL routine must
	// have an <SQL routine spec> rather than EXTERNAL. Only C is supported.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.h, 9.i and 23.a
	language := characteristics[.language] or { 'SQL' }
	if language == 'SQL' {
		return sqlstate_42601('an EXTERNAL function must have a LANGUAGE other than SQL, such as LANGUAGE C')
	}
	if language != 'C' {
		return sqlstate_0a000('LANGUAGE ${language} is not supported, only LANGUAGE C')
	}

	// The C function can't use the database, so it's NO SQL.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.g
	access := characteristics[.sql_data_access] or {
		return sqlstate_42601('CREATE FUNCTION must have an <SQL-data access indication>, such as NO SQL')
	}
	if access != 'NO SQL' {
		return sqlstate_0a000('${access} is not supported for an EXTERNAL function, only NO SQL')
	}

	// PARAMETER STYLE SQL is implicit, and it's the only style there is for a
	// C function that gets its arguments with VSQLGetArgument.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.x.i
	if f.body.parameter_style == 'GENERAL' {
		return sqlstate_0a000('PARAMETER STYLE GENERAL is not supported, only PARAMETER STYLE SQL')
	}

	if _ := characteristics[.specific] {
		return sqlstate_0a000('SPECIFIC is not supported for CREATE FUNCTION')
	}

	// A function can't be declared DETERMINISTIC (yet), so it's NOT
	// DETERMINISTIC.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.e
	if characteristics[.deterministic] or { '' } == 'DETERMINISTIC' {
		return sqlstate_0a000('DETERMINISTIC is not supported for CREATE FUNCTION')
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.f.ii
	f.called_on_null_input = characteristics[.null_call] or { '' } != 'RETURNS NULL ON NULL INPUT'

	// A function is a routine of the VSQL schema (like every function that's
	// registered).
	if f.name.schema_name !in ['', vsql_schema_name] {
		return sqlstate_0a000('a function can only be in the ${vsql_schema_name} schema')
	}

	// The external routine name is the name of the function when it isn't
	// given.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 24.c
	if f.body.name == '' {
		f.body.name = f.name.entity_name
	}

	return f
}

fn (stmt SchemaFunction) execute(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_0a000('CREATE FUNCTION can only register a C function, see VSQLCreateFunction')
}

fn (stmt SchemaFunction) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE FUNCTION')
}

// An ExternalFunction is a function that's registered by a CREATE FUNCTION
// (see Connection.create_function).
pub struct ExternalFunction {
pub:
	// name is the name of the function, such as NO_PENNIES.
	name string
	// parameter_names are the names of the parameters, in the same order as
	// parameter_types. A parameter without a name has an empty name.
	parameter_names []string
	// parameter_types are the types of the parameters.
	parameter_types []Type
	// return_type is the type of the result.
	return_type Type
	// called_on_null_input is false for RETURNS NULL ON NULL INPUT, when the
	// function isn't called if any argument is NULL (the result is NULL).
	called_on_null_input bool
	// external_name is the name of the external routine, which is the name of
	// the function unless it has EXTERNAL NAME.
	external_name string
}

// create_function registers func as the body of a function that's defined by a
// CREATE FUNCTION, such as:
//
//   CREATE FUNCTION no_pennies(amount DOUBLE PRECISION)
//     RETURNS DOUBLE PRECISION LANGUAGE C NO SQL RETURNS NULL ON NULL INPUT
//     EXTERNAL
//
// The body is EXTERNAL (func), and the statement must have LANGUAGE C (without
// a LANGUAGE it would be LANGUAGE SQL, and the standard doesn't have a language
// for V) and NO SQL. It returns the function's definition, which libvsql uses
// for VSQLCreateFunction.
//
// A statement that isn't valid is an error 42601, a function with the same name
// and parameter types as one that already exists is 42723, and a valid
// statement that isn't supported is 0A000.
pub fn (mut conn Connection) create_function(statement string, func fn (FunctionContext, []Value) !Value) !ExternalFunction {
	tokens := tokenize(statement)!
	stmt, _ := parse_statement(tokens, statement, statement)!
	if stmt !is SchemaFunction {
		return sqlstate_42601('must provide a CREATE FUNCTION statement')
	}
	f := stmt as SchemaFunction

	external := ExternalFunction{
		name:                 f.name.entity_name
		parameter_names:      f.parameters.map(it.name)
		parameter_types:      f.parameters.map(it.typ)
		return_type:          f.return_type
		called_on_null_input: f.called_on_null_input
		external_name:        f.body.name
	}

	// The function is always called, like any function that's registered (so
	// it's a routine of the VSQL schema), and returns NULL itself for RETURNS
	// NULL ON NULL INPUT.
	mut body := func
	if !f.called_on_null_input {
		null_result := new_null_value(f.return_type.typ)
		body = fn [func, null_result] (ctx FunctionContext, args []Value) !Value {
			if args.any(it.is_null) {
				return null_result
			}
			return func(ctx, args)
		}
	}

	conn.register_func(Func{
		name:                 external.name
		arg_types:            external.parameter_types
		func:                 body
		return_type:          external.return_type
		called_on_null_input: true
		arg_names:            if external.parameter_names.any(it != '') {
			external.parameter_names
		} else {
			[]string{}
		}
	})!
	conn.external_functions << external

	return external
}

// external_function is the definition of a function that was registered by
// create_function, if it was.
fn (conn &Connection) external_function(f Func) ?ExternalFunction {
	for e in conn.external_functions {
		if e.name == f.name && same_function_arg_types(e.parameter_types, f.arg_types) {
			return e
		}
	}

	return none
}

// schema_function is a CREATE FUNCTION: a <schema function> whose routine body
// is an <external body reference>.
fn (mut p Parser) schema_function() !Stmt {
	p.expect(token_create)!
	p.expect(token_function)!
	name := new_function_identifier(p.local_or_schema_qualified_name()!.identifier)!
	p.expect(token_operator_left_paren)!
	mut parameters := []SqlParameterDeclaration{}
	if !p.accept(token_operator_right_paren) {
		parameters << p.sql_parameter_declaration()!
		for p.accept(token_operator_comma) {
			parameters << p.sql_parameter_declaration()!
		}
		p.expect(token_operator_right_paren)!
	}
	p.expect(token_returns)!
	return_type := p.data_type()!
	mut characteristics := []RoutineCharacteristic{}
	for p.peek() != token_external {
		characteristics << p.routine_characteristic()!
	}
	function := SchemaFunction{
		name:            name
		parameters:      parameters
		return_type:     return_type
		characteristics: characteristics
	}

	return Stmt(new_schema_function(function, p.external_body_reference()!)!)
}

// sql_parameter_declaration is an <SQL parameter declaration>, with a name or
// not. A name is followed by the type, which can't be a name.
fn (mut p Parser) sql_parameter_declaration() !SqlParameterDeclaration {
	if p.at_identifier() && p.peek_at(1) !in [token_operator_comma, token_operator_right_paren] {
		name := new_function_identifier(p.identifier()!.identifier)!.entity_name
		return SqlParameterDeclaration{
			name: name
			typ:  p.data_type()!
		}
	}

	return SqlParameterDeclaration{
		typ: p.data_type()!
	}
}

// routine_characteristic is a <routine characteristic>. LANGUAGE C is flagged
// with B122.
fn (mut p Parser) routine_characteristic() !RoutineCharacteristic {
	token := p.peek()
	p.pos++
	match token {
		token_language {
			language := match p.peek() {
				token_ada { 'ADA' }
				token_c { 'C' }
				token_cobol { 'COBOL' }
				token_fortran { 'FORTRAN' }
				token_m { 'M' }
				token_mumps { 'MUMPS' }
				token_pascal { 'PASCAL' }
				token_pli { 'PLI' }
				token_sql { 'SQL' }
				else { return unhandled() }
			}
			p.pos++
			if language == 'C' {
				p.flag('B122')
			}
			return RoutineCharacteristic{
				kind:  .language
				value: language
			}
		}
		token_parameter {
			p.expect(token_style)!
			return RoutineCharacteristic{
				kind:  .parameter_style
				value: p.parameter_style()!
			}
		}
		token_specific {
			return RoutineCharacteristic{
				kind:  .specific
				value: p.local_or_schema_qualified_name()!.identifier
			}
		}
		token_deterministic {
			return RoutineCharacteristic{
				kind:  .deterministic
				value: 'DETERMINISTIC'
			}
		}
		token_not {
			p.expect(token_deterministic)!
			return RoutineCharacteristic{
				kind:  .deterministic
				value: 'NOT DETERMINISTIC'
			}
		}
		token_no, token_contains {
			p.expect(token_sql)!
			return RoutineCharacteristic{
				kind:  .sql_data_access
				value: if token == token_no { 'NO SQL' } else { 'CONTAINS SQL' }
			}
		}
		token_reads, token_modifies {
			p.expect(token_sql)!
			p.expect(token_data)!
			return RoutineCharacteristic{
				kind:  .sql_data_access
				value: if token == token_reads { 'READS SQL DATA' } else { 'MODIFIES SQL DATA' }
			}
		}
		token_returns {
			p.expect(token_null)!
			p.expect(token_on)!
			p.expect(token_null)!
			p.expect(token_input)!
			return RoutineCharacteristic{
				kind:  .null_call
				value: 'RETURNS NULL ON NULL INPUT'
			}
		}
		token_called {
			p.expect(token_on)!
			p.expect(token_null)!
			p.expect(token_input)!
			return RoutineCharacteristic{
				kind:  .null_call
				value: 'CALLED ON NULL INPUT'
			}
		}
		else {
			return unhandled()
		}
	}
}

// parameter_style is a <parameter style>: SQL or GENERAL.
fn (mut p Parser) parameter_style() !string {
	if p.accept(token_sql) {
		return 'SQL'
	}
	p.expect(token_general)!

	return 'GENERAL'
}

// external_body_reference is an <external body reference>. An <external
// security clause> is flagged with T323.
fn (mut p Parser) external_body_reference() !ExternalBodyReference {
	p.expect(token_external)!
	mut name := ''
	if p.accept(token_name) {
		name = if p.peek() == token_literal_string {
			p.character_string_literal()!.string_value()
		} else {
			new_function_identifier(p.identifier()!.identifier)!.entity_name
		}
	}
	mut parameter_style := ''
	if p.accept(token_parameter) {
		p.expect(token_style)!
		parameter_style = p.parameter_style()!
	}
	mut security := ''
	if p.accept(token_external) {
		p.expect(token_security)!
		if p.accept(token_definer) {
			security = 'DEFINER'
		} else if p.accept(token_invoker) {
			security = 'INVOKER'
		} else {
			p.expect(token_implementation)!
			p.expect(token_defined)!
			security = 'IMPLEMENTATION DEFINED'
		}
		p.flag('T323')
	}

	return ExternalBodyReference{
		name:            name
		parameter_style: parameter_style
		security:        security
	}
}
