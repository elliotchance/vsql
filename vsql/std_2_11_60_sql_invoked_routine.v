module vsql

import time

// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
//
// This file contains CREATE FUNCTION.
//
// vsql supports two kinds of <schema function>:
//
// - An external routine (its <routine body> is an <external body reference>).
//   Its only use is to register the C function that is its body (see
//   Connection.create_function, which VSQLCreateFunction of libvsql uses). You
//   cannot execute it as a statement, because there is no external routine for
//   it to find (0A000).
//
// - An SQL routine with a <return statement> as its body, such as:
//
//     CREATE FUNCTION add_tax(amount NUMERIC(10, 2)) RETURNS NUMERIC(10, 2)
//       CONTAINS SQL RETURN amount * 1.1
//
//   The file has the function (see SqlFunction), so it is a part of the schema
//   like a view. A function can only be CONTAINS SQL, so its body cannot have
//   a subquery. A schema cannot have two functions with the same name, because
//   vsql does not support overloading (Feature T321-01 is "User-defined
//   functions with no overloading").
//
// CREATE OR REPLACE FUNCTION (a vsql extension, like PostgreSQL) replaces an
// SQL function that has the same name, or creates it if there is none (see
// SchemaFunction.replace).

// A SchemaFunction is a CREATE FUNCTION. new_schema_function (or
// new_sql_function) checks its characteristics, and sets the fields after them.
struct SchemaFunction {
	name        Identifier
	parameters  []SqlParameterDeclaration
	return_type Type
	// returns_locator is true for RETURNS <data type> AS LOCATOR.
	returns_locator bool
	characteristics []RoutineCharacteristic
	// or_replace is true for CREATE OR REPLACE FUNCTION.
	or_replace bool
mut:
	body ExternalBodyReference
	// return_statement is the body of an SQL routine. It is none for an
	// external routine.
	return_statement ?ReturnStatement
	// called_on_null_input is false for RETURNS NULL ON NULL INPUT. Then the
	// result is NULL when an argument is NULL, and vsql does not call the
	// function.
	called_on_null_input bool = true
	// is_deterministic is true for DETERMINISTIC: the function always returns
	// the same result for the same arguments. vsql checks the body of an SQL
	// function (see SqlFunction.compile), but it cannot check an external
	// routine. NOT DETERMINISTIC is implicit.
	is_deterministic bool
}

// A ReturnStatement is the <return statement> that is the <SQL routine body>
// of an SQL function. The value is none for a <null specification> (RETURN
// NULL). text is the <return value> as the SQL has it. The file has this text
// (see SqlFunction.bytes).
struct ReturnStatement {
	value ?ValueExpression
	text  string
}

// A SqlParameterDeclaration is an <SQL parameter declaration>. The name is
// empty when the parameter does not have one. locator is true for a
// <locator indication> (AS LOCATOR).
struct SqlParameterDeclaration {
	name    string
	typ     Type
	locator bool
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

// An ExternalBodyReference is an <external body reference>. The name and the
// parameter style are empty when the statement does not have them. The
// security is DEFINER, INVOKER or IMPLEMENTATION DEFINED (see
// new_schema_function).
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
	// Deep copies, because -autofree frees the arguments after the call.
	mut f := own_value(spec)
	unsafe {
		f.body = own_value(body)
	}
	characteristics := spec.routine_characteristics()!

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
	// -autofree frees language, so it is a copy of the string in the map.
	language := own_string(characteristics[.language] or { 'SQL' })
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
	access := own_string(characteristics[.sql_data_access] or {
		return sqlstate_42601('CREATE FUNCTION must have an <SQL-data access indication>, such as NO SQL')
	})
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

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.e
	f.is_deterministic = characteristics[.deterministic] or { '' } == 'DETERMINISTIC'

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

	// Without an <external security clause>, the security is IMPLEMENTATION
	// DEFINED.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 24.b
	if f.body.security == '' {
		f.body.security = 'IMPLEMENTATION DEFINED'
	}

	return f
}

// routine_characteristics are the characteristics of the CREATE FUNCTION, by
// their kind. It checks that it has each kind only one time, and that the
// names of the parameters are different.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.a and 15
fn (spec SchemaFunction) routine_characteristics() !map[RoutineCharacteristicKind]string {
	mut characteristics := map[RoutineCharacteristicKind]string{}
	for c in spec.characteristics {
		if c.kind in characteristics {
			return sqlstate_42601('CREATE FUNCTION can only have one ${c.kind}')
		}
		// The map has its own strings, because -autofree frees the map.
		characteristics[c.kind] = own_string(c.value)
	}

	mut names := map[string]bool{}
	for param in spec.parameters {
		if param.name != '' {
			if param.name in names {
				return sqlstate_42601('CREATE FUNCTION has more than one parameter named ${param.name}')
			}
			names[param.name] = true
		}
	}

	return characteristics
}

// new_sql_function checks the Syntax Rules of a CREATE FUNCTION with a RETURN
// as its body, like new_schema_function. vsql checks the body itself when it
// creates the function (see SqlFunction.compile).
fn new_sql_function(spec SchemaFunction, body ReturnStatement) !SchemaFunction {
	// Deep copies, because -autofree frees the arguments after the call.
	mut f := own_value(spec)
	unsafe {
		f.return_statement = own_value(body)
	}
	characteristics := spec.routine_characteristics()!

	// An SQL routine is LANGUAGE SQL. Without a <language clause>, the language
	// is SQL.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.h, 9.i and 24.a
	language := characteristics[.language] or { 'SQL' }
	if language != 'SQL' {
		return sqlstate_42601('a function with RETURN must be LANGUAGE SQL, not LANGUAGE ${language}')
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.m.iii
	if _ := characteristics[.parameter_style] {
		return sqlstate_42601('a function with RETURN cannot have a <parameter style clause>')
	}

	// Only an external routine can have a locator.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.v.i and 16.b.i
	if spec.returns_locator || spec.parameters.any(it.locator) {
		return sqlstate_42601('a function with RETURN cannot have AS LOCATOR')
	}

	// The body of an SQL function is an SQL statement, so it cannot be NO SQL.
	// It is implementation-defined if a CONTAINS SQL body can read SQL-data.
	// vsql does not permit it: a body cannot have a subquery (see
	// Clause.routine_body). Thus, a function cannot read or change SQL-data
	// yet.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.g, 9.m.ii and 23.d
	access := characteristics[.sql_data_access] or {
		return sqlstate_42601('CREATE FUNCTION must have an <SQL-data access indication>, such as CONTAINS SQL')
	}
	if access == 'NO SQL' {
		return sqlstate_42601('a function with RETURN cannot be NO SQL')
	}
	if access != 'CONTAINS SQL' {
		return sqlstate_0a000('${access} is not supported for a function with RETURN, only CONTAINS SQL')
	}

	if _ := characteristics[.specific] {
		return sqlstate_0a000('SPECIFIC is not supported for CREATE FUNCTION')
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.e
	f.is_deterministic = characteristics[.deterministic] or { '' } == 'DETERMINISTIC'

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.f.ii
	f.called_on_null_input = characteristics[.null_call] or { '' } != 'RETURNS NULL ON NULL INPUT'

	// The body uses a parameter by its name.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 14
	for i, param in spec.parameters {
		if param.name == '' {
			return sqlstate_42601('parameter ${i + 1} of a function with RETURN needs a name')
		}
	}

	return f
}

// It is manualfree, because body (the "or" copy of the RETURN) shares the
// nodes of stmt, and -autofree would free them too.
@[manualfree]
fn (stmt SchemaFunction) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	body := stmt.return_statement or {
		if stmt.or_replace {
			return sqlstate_0a000('CREATE OR REPLACE FUNCTION is only supported for a function with RETURN')
		}
		return sqlstate_0a000('CREATE FUNCTION can only register a C function, see VSQLCreateFunction')
	}
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	stmt.create(mut conn, body)!

	return new_result_msg('CREATE FUNCTION 1', elapsed_parse, t.elapsed())
}

// sql_function is the SQL function that the definition makes, with the
// resolved name, the body and the properties.
fn (stmt SchemaFunction) sql_function(name Identifier, body ReturnStatement, properties map[string]Value) SqlFunction {
	return SqlFunction{
		name:                 Identifier{
			schema_name: name.schema_name
			entity_name: name.entity_name
		}
		parameters:           stmt.parameters
		return_type:          stmt.return_type
		called_on_null_input: stmt.called_on_null_input
		is_deterministic:     stmt.is_deterministic
		body:                 body.text
		properties:           properties
	}
}

// create creates an SQL function. The caller must have the write connection
// open.
fn (stmt SchemaFunction) create(mut conn Connection, body ReturnStatement) ! {
	name := conn.resolve_schema_identifier(stmt.name)!
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)

	// vsql does not support overloading, so the name of a function is unique
	// in its schema.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 20.b.iv
	old, exists := catalog.storage.find_sql_function(name)!
	if exists && !stmt.or_replace {
		return sqlstate_42723(name.str())
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 19
	for token in tokenize(body.text)! {
		if token.token == token_operator_question_mark {
			return sqlstate_42601("a function can't contain a parameter")
		}
	}

	// A local, because -autofree does not free a call result that is an argument.
	properties := conn.created_properties(old.properties)
	f := stmt.sql_function(name, body, properties)
	mut usage := &ViewUsage{}
	defer {
		free_view_usage(usage)
	}
	tables_mark := conn.plan_mark()
	defer {
		conn.free_plan_tables(tables_mark)
	}
	// A local, because -autofree does not free an unused call result.
	compiled := f.compile(mut conn, name.catalog_name, usage, true)!
	_ = compiled

	if exists {
		stmt.replace(mut conn, mut catalog, old, f, usage)!
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, General Rules, 3
	catalog.storage.create_sql_function(f)!
}

// replace drops the function old, which CREATE OR REPLACE FUNCTION replaces
// with new. new has the same name. usage has the routines that the body of new
// calls. The views and functions that call old (see Connection.dependents)
// call new after this:
//
// - They are not dropped. Thus, new must have the same parameter types and
//   result type as old, if a view or function calls it (2BP01).
// - Something that calls old can depend on it to be DETERMINISTIC, such as a
//   DETERMINISTIC function. Thus, new must be DETERMINISTIC too (2BP01).
// - A table that calls old in a CHECK constraint or a generated column has
//   rows that agree with old. Thus, you cannot replace old (2BP01).
// - The body of new cannot call old (the function itself), or a function that
//   calls old, because the function would call itself (0A000). A body can
//   only call a function that already exists, so a CREATE FUNCTION cannot do
//   this.
fn (stmt SchemaFunction) replace(mut conn Connection, mut catalog CatalogConnection, old SqlFunction, new SqlFunction, usage &ViewUsage) ! {
	// A local, because -autofree does not free an array literal that is an
	// argument.
	mut calls := [old.routine_id()]
	views, functions := conn.dependents(catalog, [], [], calls)!

	for function in functions {
		calls << function.routine_id()
	}
	for routine in usage.routines {
		if routine.storage_id() in calls {
			return sqlstate_0a000('function ${new.name} cannot call itself')
		}
	}

	conn.check_no_table_calls(catalog, old.name, calls, [])!

	// Locals, because -autofree does not free a call result that is an argument.
	old_types := old.parameters.map(it.typ)
	new_types := new.parameters.map(it.typ)
	if (views.len > 0 || functions.len > 0)
		&& ((old.is_deterministic && !new.is_deterministic)
			|| !same_function_arg_types(old_types, new_types)
			|| old.return_type.str() != new.return_type.str()) {
		return sqlstate_2bp01(new.name.str())
	}

	catalog.storage.delete_sql_function(old)!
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
	// parameter_locators are true for each parameter that is AS LOCATOR, in
	// the same order as parameter_types. The function gets an INTEGER locator
	// for such a parameter, not the value (see Connection.create_function).
	parameter_locators []bool
	// return_type is the type of the result.
	return_type Type
	// returns_locator is true for RETURNS ... AS LOCATOR. The function then
	// returns an INTEGER locator, not the value.
	returns_locator bool
	// called_on_null_input is false for RETURNS NULL ON NULL INPUT, when vsql
	// does not call the function if any argument is NULL (the result is NULL).
	called_on_null_input bool
	// external_name is the name of the external routine, which is the name of
	// the function unless it has EXTERNAL NAME.
	external_name string
	// security is the external security characteristic: DEFINER, INVOKER or
	// IMPLEMENTATION DEFINED (the default). vsql does not have users yet, so
	// the function runs the same for each security.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, General Rules, 6.b
	security string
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
// A BINARY LARGE OBJECT or CHARACTER LARGE OBJECT parameter can be AS LOCATOR.
// Then func gets an INTEGER locator that identifies the value, not the value.
// If the result is AS LOCATOR (RETURNS CLOB AS LOCATOR), func returns an
// INTEGER locator, and the result is the value that it identifies. A locator is
// valid until the transaction ends. A locator that is not valid is an error
// 0F001.
//
// A statement that is not valid is an error 42601. A function with the same
// name and parameter types as one that already exists is 42723. A valid
// statement that is not supported is 0A000.
pub fn (mut conn Connection) create_function(statement string, func fn (FunctionContext, []Value) !Value) !ExternalFunction {
	conn.plan_cache.epoch++
	tokens := tokenize(statement)!
	parsed := parse_statement(tokens, statement, statement)!
	stmt := parsed.stmt
	if stmt !is SchemaFunction {
		return sqlstate_42601('must provide a CREATE FUNCTION statement')
	}
	f := stmt as SchemaFunction
	if f.or_replace {
		return sqlstate_0a000('CREATE OR REPLACE FUNCTION is only supported for a function with RETURN')
	}

	external := new_external_function(f)

	// For RETURNS NULL ON NULL INPUT, vsql returns NULL, and does not call
	// func (see Func.called_on_null_input). Not a wrapper of func, because V
	// never frees a closure that is not in a frame (see Connection.keep).
	// A local, because -autofree does not free a struct literal that is an
	// argument.
	has_names := external.parameter_names.any(it != '')
	definition := Func{
		name:                 external.name.clone()
		arg_types:            external.parameter_types.clone()
		func:                 func
		return_type:          external.return_type
		called_on_null_input: f.called_on_null_input
		is_deterministic:     f.is_deterministic
		arg_names:            if has_names { external.parameter_names.clone() } else { []string{} }
	}
	conn.register_func(definition)!
	// A call result, and not external, because << copies a local and
	// -autofree then does not free the local.
	conn.external_functions << new_external_function(f)

	return external
}

// new_external_function is the definition of the function of f.
fn new_external_function(f SchemaFunction) ExternalFunction {
	// Loops, and not map(), because -autofree copies the array of a map()
	// into the field, and does not free it
	// (https://github.com/vlang/v/issues/34325).
	mut parameter_names := []string{cap: f.parameters.len}
	mut parameter_types := []Type{cap: f.parameters.len}
	mut parameter_locators := []bool{cap: f.parameters.len}
	for i in 0 .. f.parameters.len {
		parameter_names << f.parameters[i].name.clone()
		parameter_types << f.parameters[i].typ
		parameter_locators << f.parameters[i].locator
	}
	return ExternalFunction{
		name:                 f.name.entity_name.clone()
		parameter_names:      parameter_names
		parameter_types:      parameter_types
		parameter_locators:   parameter_locators
		return_type:          f.return_type
		returns_locator:      f.returns_locator
		called_on_null_input: f.called_on_null_input
		external_name:        f.body.name.clone()
		security:             f.body.security.clone()
	}
}

// ExternalFunctionsBox holds functions, so that drop_external_functions can
// free them.
struct ExternalFunctionsBox {
	functions []ExternalFunction
}

// has_external_function is true if create_function registered the function.
// It is not "external_function(f) != none", which would copy the definition.
fn (conn &Connection) has_external_function(f &Func) bool {
	for i in 0 .. conn.external_functions.len {
		e := unsafe { &conn.external_functions[i] }
		if e.name == f.name && same_function_arg_types(e.parameter_types, f.arg_types) {
			return true
		}
	}

	return false
}

// function_locators returns the parameter_locators (empty if they are all
// false) and the returns_locator of a function that create_function registered
// (see ExternalFunction).
fn (conn &Connection) function_locators(f &Func) ([]bool, bool) {
	for i in 0 .. conn.external_functions.len {
		e := unsafe { &conn.external_functions[i] }
		if e.name == f.name && same_function_arg_types(e.parameter_types, f.arg_types) {
			if true in e.parameter_locators {
				return e.parameter_locators.clone(), e.returns_locator
			}
			return []bool{}, e.returns_locator
		}
	}

	return []bool{}, false
}

// call_with_locators calls a function that has a locator parameter or result.
// vsql generates a locator for the value of each locator parameter, and the
// function gets it (an INTEGER) as the argument. If the result is a locator,
// the function returns an INTEGER, and the result is the value that the locator
// identifies. A locator that is not valid is a 0F001 error. A NULL stays NULL.
//
// It is not a closure that calls the function, because V never frees a closure
// that is not in a frame (see Connection.keep).
//
// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, General Rules, 5.b.i.1 and 9.i.i.4.B.I
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, General Rules, 3.t
fn (mut conn Connection) call_with_locators(d &RoutineData, args []Value) !Value {
	mut locators := []Value{cap: args.len}
	for i in 0 .. args.len {
		if i < d.locators.len && d.locators[i] {
			locators << conn.new_locator(args[i])
		} else {
			locators << args[i]
		}
	}
	result := d.call(FunctionContext{ conn: conn }, locators)!
	if !d.returns_locator {
		return result
	}

	return conn.locator_value(result, d.func.return_type)
}

// new_locator generates a locator that identifies the value, and returns it
// as an INTEGER. A locator is a four-octet integer, and a different locator
// identifies each value. The locator is valid until the SQL-transaction ends
// (it is not holdable), or until a rollback to a savepoint before it. A NULL
// value has no locator, so the result is NULL.
//
// ISO/IEC 9075-2:2023, 4.37, Host parameters
fn (mut conn Connection) new_locator(value Value) Value {
	if value.is_null {
		return new_null_value(.is_integer)
	}
	conn.last_locator = if conn.last_locator >= max_i32 { 1 } else { conn.last_locator + 1 }
	// A copy, because the caller frees value.
	conn.locators[conn.last_locator] = own_value(value)

	return new_integer_value(int(conn.last_locator))
}

// locator_value is the value that the INTEGER locator identifies, assigned to
// the type typ. A NULL locator is a NULL value. A locator that is not valid is
// a 0F001 error.
//
// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, General Rules, 9.i.i.4.B.I
fn (mut conn Connection) locator_value(locator Value, typ Type) !Value {
	if locator.is_null {
		return new_null_value(typ.typ)
	}
	value := conn.locators[locator.int_value()] or {
		return sqlstate_0f001_locator(locator.int_value())
	}

	return conn.store_assignment(value, typ)
}

// external_function returns the definition of a function, if create_function
// registered it.
fn (conn &Connection) external_function(f &Func) ?ExternalFunction {
	for e in conn.external_functions {
		if e.name == f.name && same_function_arg_types(e.parameter_types, f.arg_types) {
			// A copy, because the caller frees the result, and the connection
			// owns the function.
			return own_value(e)
		}
	}

	return none
}

// schema_function is a CREATE FUNCTION: a <schema function> whose routine body
// is an <external body reference> or a <return statement>. CREATE OR REPLACE
// FUNCTION is flagged with V122-01. It can only have a <return statement>
// (see SchemaFunction.execute).
fn (mut p Parser) schema_function() !Stmt {
	p.expect(token_create)!
	or_replace := p.accept(token_or)
	if or_replace {
		// REPLACE is not a key word (see create_statement).
		p.pos++
		p.flag(vsql_create_or_replace_function)
	}
	p.expect(token_function)!
	// A local, because -autofree does not free the argument of new_*_identifier.
	qualified := p.local_or_schema_qualified_name()!
	name := new_function_identifier(qualified.identifier)!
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
	returns_locator := p.locator_indication(return_type)!
	mut characteristics := []RoutineCharacteristic{}
	for p.peek() !in [token_external, token_return] {
		characteristics << p.routine_characteristic()!
	}
	function := SchemaFunction{
		name:            name
		parameters:      parameters
		return_type:     return_type
		returns_locator: returns_locator
		characteristics: characteristics
		or_replace:      or_replace
	}

	if p.peek() == token_return {
		// A local, because -autofree does not free a call result that is an
		// argument.
		body := p.return_statement()!
		return Stmt(new_sql_function(function, body)!)
	}

	// A local, because -autofree does not free a call result that is an argument.
	body := p.external_body_reference()!
	return Stmt(new_schema_function(function, body)!)
}

// return_statement is a <return statement>. Its <return value> can also be a
// <null specification>, which is a CAST of NULL to the type of the result (see
// SqlFunction.compile).
//
// ISO/IEC 9075-2:2023, 16.2, <return statement>, Syntax Rules, 2
fn (mut p Parser) return_statement() !ReturnStatement {
	p.expect(token_return)!
	first := p.pos
	if p.peek() == token_null && p.peek_at(1) == 0 {
		p.pos++
		return ReturnStatement{
			text: p.written_text(first, first)
		}
	}
	value := p.value_expression()!

	return ReturnStatement{
		value: value
		text:  p.written_text(first, p.pos - 1)
	}
}

// sql_parameter_declaration is an <SQL parameter declaration>, with or without
// a name. An identifier is a name if a token other than "," or ")" comes after
// it. The type comes after the name, and it cannot be an identifier.
fn (mut p Parser) sql_parameter_declaration() !SqlParameterDeclaration {
	mut name := ''
	if p.at_identifier() && p.peek_at(1) !in [token_operator_comma, token_operator_right_paren] {
		name = new_function_identifier(p.identifier()!.identifier)!.entity_name
	}
	typ := p.data_type()!

	return SqlParameterDeclaration{
		name:    name
		typ:     typ
		locator: p.locator_indication(typ)!
	}
}

// locator_indication is true for a <locator indication> (AS LOCATOR) after
// the type of a parameter or of the result. Only a large object can have a
// locator, because vsql has no arrays, multisets or user-defined types. A
// BINARY LARGE OBJECT locator is Feature T049, and a CHARACTER LARGE OBJECT
// locator is Feature T039.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.v.ii and 16.b.ii
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Conformance Rules, 19-22
fn (mut p Parser) locator_indication(typ Type) !bool {
	if p.next_token() != token_as || p.peek_at(1) != token_locator {
		return false
	}
	p.pos += 2
	if !typ.typ.is_lob() {
		return sqlstate_42601('only a BINARY LARGE OBJECT or CHARACTER LARGE OBJECT can be AS LOCATOR, not ${typ}')
	}
	p.flag(if typ.typ == .is_blob { 'T049' } else { 'T039' })

	return true
}

// routine_characteristic is a <routine characteristic>. LANGUAGE C is flagged
// with B122, and LANGUAGE SQL with B128.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Conformance Rules, 42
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
			if language == 'SQL' {
				p.flag('B128')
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
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Conformance Rules, 12
fn (mut p Parser) external_body_reference() !ExternalBodyReference {
	p.expect(token_external)!
	mut name := ''
	if p.accept(token_name) {
		name = if p.peek() == token_literal_string {
			p.character_string_text()!
		} else {
			// A local, because -autofree does not free a propagated call
			// result that is an argument (https://github.com/vlang/v/issues/34875).
			identifier_name := p.identifier_name()!
			// A local, because -autofree does not free a call result when the
			// expression uses only one field of it.
			identifier := new_function_identifier(identifier_name)!
			identifier.entity_name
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
