module vsql

import time

// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
//
// This file contains CREATE FUNCTION. vsql supports a <schema function> with
// an SQL routine body (a RETURN expression) or an external routine (its
// <routine body> is an <external body reference>). The external routine is the
// C function that it registers (see Connection.create_function, which
// VSQLCreateFunction of libvsql uses).

// A SchemaFunction is a CREATE FUNCTION. new_schema_function checks its
// characteristics, and sets the fields after them.
struct SchemaFunction {
	name            Identifier
	parameters      []SqlParameterDeclaration
	return_type     Type
	characteristics []RoutineCharacteristic
mut:
	// body is the <external body reference> of an external routine.
	body ExternalBodyReference
	// routine_body is the RETURN expression of a function whose routine body
	// is SQL. vsql supports only one RETURN expression, not a compound
	// statement.
	routine_body ?ValueExpression
	// called_on_null_input is false for RETURNS NULL ON NULL INPUT. Then the
	// result is NULL when an argument is NULL, and vsql does not call the
	// function.
	called_on_null_input bool = true
}

// A SqlParameterDeclaration is an <SQL parameter declaration>. The name is
// empty when the parameter does not have one.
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
// parameter style and the security are empty when the statement does not
// have them.
struct ExternalBodyReference {
mut:
	name            string
	parameter_style string
	security        string
}

// new_schema_function checks the Syntax Rules of a CREATE FUNCTION with a C
// function as its body. A statement that the standard does not permit is a
// syntax error (42601). A valid statement that vsql does not support is
// 0A000.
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

	language := characteristics[.language] or { 'SQL' }
	if f.routine_body != none {
		return check_sql_function(f, characteristics, language)
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.b
	if style := characteristics[.parameter_style] {
		if body.parameter_style != '' {
			return sqlstate_42601('CREATE FUNCTION can only have one <parameter style clause>')
		}
		f.body.parameter_style = style
	}

	// Without a <language clause>, the language is SQL, and an SQL routine
	// must have an <SQL routine spec>, not EXTERNAL. vsql supports only C.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.h, 9.i and 23.a
	if language == 'SQL' {
		return sqlstate_42601('an EXTERNAL function must have a LANGUAGE other than SQL, such as LANGUAGE C')
	}
	if language != 'C' {
		return sqlstate_0a000('LANGUAGE ${language} is not supported, only LANGUAGE C')
	}

	// The C function cannot use the database, so the function must be NO
	// SQL.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.g
	access := characteristics[.sql_data_access] or {
		return sqlstate_42601('CREATE FUNCTION must have an <SQL-data access indication>, such as NO SQL')
	}
	if access != 'NO SQL' {
		return sqlstate_0a000('${access} is not supported for an EXTERNAL function, only NO SQL')
	}

	// PARAMETER STYLE SQL is implicit. It is the only style for a C function
	// that gets its arguments with VSQLGetArgument.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.x.i
	if f.body.parameter_style == 'GENERAL' {
		return sqlstate_0a000('PARAMETER STYLE GENERAL is not supported, only PARAMETER STYLE SQL')
	}

	if _ := characteristics[.specific] {
		return sqlstate_0a000('SPECIFIC is not supported for CREATE FUNCTION')
	}

	// A function cannot be DETERMINISTIC (at this time), so it is NOT
	// DETERMINISTIC.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.e
	if characteristics[.deterministic] or { '' } == 'DETERMINISTIC' {
		return sqlstate_0a000('DETERMINISTIC is not supported for CREATE FUNCTION')
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.f.ii
	f.called_on_null_input = characteristics[.null_call] or { '' } != 'RETURNS NULL ON NULL INPUT'

	// A function is a routine of the VSQL schema (like all other functions
	// that vsql registers).
	if f.name.schema_name !in ['', vsql_schema_name] {
		return sqlstate_0a000('a function can only be in the ${vsql_schema_name} schema')
	}

	// Without an external routine name, the external routine name is the name
	// of the function.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 24.c
	if f.body.name == '' {
		f.body.name = f.name.entity_name
	}

	return f
}

// check_sql_function checks the characteristics of a function whose routine
// body is SQL (a RETURN expression), and returns it.
fn check_sql_function(f SchemaFunction, characteristics map[RoutineCharacteristicKind]string, language string) !SchemaFunction {
	if language != 'SQL' {
		return sqlstate_42601('a function with an SQL body must be LANGUAGE SQL')
	}

	// vsql has only the RETURN expression of an SQL body, so it cannot run an
	// SQL statement.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.g
	access := characteristics[.sql_data_access] or { 'CONTAINS SQL' }
	if access != 'NO SQL' {
		return sqlstate_0a000('${access} is not supported for a function with an SQL body, only NO SQL')
	}

	if _ := characteristics[.parameter_style] {
		return sqlstate_0a000('PARAMETER STYLE is not supported for a function with an SQL body')
	}
	if _ := characteristics[.specific] {
		return sqlstate_0a000('SPECIFIC is not supported for CREATE FUNCTION')
	}

	// A function cannot be DETERMINISTIC (at this time), so it is NOT
	// DETERMINISTIC.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.e
	if characteristics[.deterministic] or { '' } == 'DETERMINISTIC' {
		return sqlstate_0a000('DETERMINISTIC is not supported for CREATE FUNCTION')
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.f.ii
	return SchemaFunction{
		...f
		called_on_null_input: characteristics[.null_call] or { '' } != 'RETURNS NULL ON NULL INPUT'
	}
}

fn (stmt SchemaFunction) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	if stmt.routine_body == none {
		return sqlstate_0a000('CREATE FUNCTION can only register a C function, see VSQLCreateFunction')
	}

	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	stmt.create_sql_function(mut conn)!

	return new_result_msg('CREATE FUNCTION 1', elapsed_parse, t.elapsed())
}

fn (stmt SchemaFunction) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE FUNCTION')
}

// An ExternalFunction is a function that Connection.create_function registers
// from a CREATE FUNCTION.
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
	// called_on_null_input is false for RETURNS NULL ON NULL INPUT, when vsql
	// does not call the function if any argument is NULL (the result is NULL).
	called_on_null_input bool
	// external_name is the name of the external routine, which is the name of
	// the function unless it has EXTERNAL NAME.
	external_name string
}

// create_function registers func as the body of a function that a CREATE
// FUNCTION defines, such as:
//
//   CREATE FUNCTION no_pennies(amount DOUBLE PRECISION)
//     RETURNS DOUBLE PRECISION LANGUAGE C NO SQL RETURNS NULL ON NULL INPUT
//     EXTERNAL
//
// The body is EXTERNAL (func), and the statement must have LANGUAGE C (without
// a LANGUAGE it would be LANGUAGE SQL, and the standard does not have a
// language for V) and NO SQL. It returns the function's definition, which
// libvsql uses for VSQLCreateFunction.
//
// A statement that is not valid is an error 42601. A function with the same
// name and parameter types as one that already exists is 42723. A valid
// statement that is not supported is 0A000.
pub fn (mut conn Connection) create_function(statement string, func fn (FunctionContext, []Value) !Value) !ExternalFunction {
	conn.plan_cache.epoch++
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

	// vsql always calls the function, like all other functions that it
	// registers (each of them is a routine of the VSQL schema). For RETURNS
	// NULL ON NULL INPUT, this wrapper returns NULL, and does not call func.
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

// external_function returns the definition of a function, if create_function
// registered it.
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
	for p.peek() !in [token_external, token_return] {
		characteristics << p.routine_characteristic()!
	}
	mut function := SchemaFunction{
		name:            name
		parameters:      parameters
		return_type:     return_type
		characteristics: characteristics
	}
	// The routine body is either a RETURN expression or EXTERNAL.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 23
	if p.accept(token_return) {
		function.routine_body = p.value_expression()!

		return Stmt(new_schema_function(function, ExternalBodyReference{})!)
	}

	return Stmt(new_schema_function(function, p.external_body_reference()!)!)
}

// sql_parameter_declaration is an <SQL parameter declaration>, with or without
// a name. An identifier is a name if a token other than "," or ")" comes after
// it. The type comes after the name, and it cannot be an identifier.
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

// create_sql_function creates the SQL routine that the CREATE FUNCTION
// defines. The caller must have the write connection open.
fn (stmt SchemaFunction) create_sql_function(mut conn Connection) ! {
	name := conn.resolve_schema_identifier(stmt.name)!
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 24.b
	if _ := catalog.storage.sql_routine(name) {
		return sqlstate_42723(name.str())
	}

	body := stmt.routine_body or { return sqlstate_42601('the function has no body') }
	stmt.check_body(body, mut conn)!

	catalog.storage.create_sql_routine(SqlRoutine{
		name:        name
		parameters:  stmt.parameters
		return_type: stmt.return_type
		body:        body
	})!
}

// check_body compiles the body with the parameters in scope, and checks that
// its type is assignable to the return type.
fn (stmt SchemaFunction) check_body(body ValueExpression, mut conn Connection) ! {
	mut check := Compiler{
		conn:   &conn
		params: map[string]Value{}
	}
	mut routine_parameters := map[string]BoundExpr{}
	for param in stmt.parameters {
		if param.name != '' {
			routine_parameters[param.name] = Value{
				typ:     param.typ
				is_null: true
			}.compile(mut check)!
		}
	}
	check.routine_parameters = routine_parameters
	compiled := body.compile(mut check)!
	check_assignable(compiled.typ, stmt.return_type)!
}

// routine_file_format_version is the Write Version of a file with an SQL
// routine. Older versions of vsql ignore routines, so a DROP SCHEMA would
// leave them without their schema.
const routine_file_format_version = u16(11)

// An SqlRoutine is a routine whose routine body is SQL: a RETURN expression
// (see SchemaFunction). It is a schema object in the file.
struct SqlRoutine {
	tid         u64
	name        Identifier
	parameters  []SqlParameterDeclaration
	return_type Type
	body        ValueExpression
}

// definition_sql returns the CREATE FUNCTION definition, which is how the
// routine is stored in the file.
fn (r SqlRoutine) definition_sql() string {
	mut parameter_sqls := []string{}
	for p in r.parameters {
		if p.name == '' {
			parameter_sqls << p.typ.str()
		} else {
			parameter_sqls << '${delimit_identifier(p.name)} ${p.typ}'
		}
	}
	return 'CREATE FUNCTION ${r.name.storage_sql()}(${parameter_sqls.join(', ')}) RETURNS ${r.return_type} LANGUAGE SQL NO SQL RETURN ${r.body.pstr(map[string]Value{})}'
}

fn (r SqlRoutine) bytes() []u8 {
	return r.definition_sql().bytes()
}

// specific_name is the specific name of the routine in its schema. It is the
// name of the routine, because there is no SPECIFIC name and no overloading.
fn (r SqlRoutine) specific_name() string {
	return r.name.entity_name
}

fn new_sql_routine_from_bytes(data []u8, tid u64) !SqlRoutine {
	stmt := parse_definition(data)!
	if stmt is SchemaFunction {
		body := stmt.routine_body or {
			return sqlstate_xx001('not a function definition: ${data.bytestr()}')
		}

		return SqlRoutine{
			tid:         tid
			name:        stmt.name
			parameters:  stmt.parameters
			return_type: stmt.return_type
			body:        body
		}
	}

	return sqlstate_xx001('not a function definition: ${data.bytestr()}')
}

fn sql_routine_key(name Identifier) []u8 {
	return 'U${name.storage_id()}'.bytes()
}

fn (mut f Storage) create_sql_routine(r SqlRoutine) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := sql_routine_key(r.name)
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on function ${r.name}')
	}

	if f.header.write_version < routine_file_format_version {
		f.header.write_version = routine_file_format_version
	}

	f.btree.add(new_page_object(key, f.transaction_id, 0, r.bytes()))!
	f.schema_changed()!
}

// sql_routine returns the routine, or an error if there is none (42704).
// name must have its schema.
fn (mut f Storage) sql_routine(name Identifier) !SqlRoutine {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := sql_routine_key(name)
	objects := f.read_objects(key, key)!
	object := objects[0] or {
		return sqlstate_42704('function', name.str())
	}

	return new_sql_routine_from_bytes(object.value, object.tid)!
}

// sql_routines are all of the SQL routines in the file.
fn (mut f Storage) sql_routines() ![]SqlRoutine {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	mut routines := []SqlRoutine{}
	for object in f.read_objects('U'.bytes(), 'V'.bytes())! {
		routines << new_sql_routine_from_bytes(object.value, object.tid)!
	}

	return routines
}

fn (mut f Storage) delete_sql_routine(r SqlRoutine) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.btree.expire(sql_routine_key(r.name), r.tid, f.transaction_id)!
	f.schema_changed()!
}
