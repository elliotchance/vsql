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
	// return_type_name is the name of a distinct type, or empty. return_type is
	// not used if there is a name (see Connection.with_routine_types).
	return_type_name Identifier
	// returns_locator is true for RETURNS <data type> AS LOCATOR.
	returns_locator bool
	characteristics []RoutineCharacteristic
	// or_replace is true for CREATE OR REPLACE FUNCTION.
	or_replace bool
	// is_temporary is a CREATE TEMPORARY FUNCTION (V122-02), see
	// v103_temporary_objects.v.
	is_temporary bool
	// rights is INVOKER or DEFINER for an <SQL routine spec> with a <rights
	// clause>, and empty without one (which is DEFINER).
	rights string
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
	// is_not_deterministic is true only for an explicit NOT DETERMINISTIC. If a
	// function has no <deterministic characteristic>, vsql can find that its
	// body is deterministic (see SqlFunction.compile_implicit).
	is_not_deterministic bool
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
// <locator indication> (AS LOCATOR). mode is always input for a function.
struct SqlParameterDeclaration {
	name string
	typ  Type
	// type_name is the name of a distinct type, or empty, like
	// SchemaFunction.return_type_name.
	type_name Identifier
	locator   bool
	mode      ParameterMode
}

// ParameterMode is the <parameter mode> of an SQL parameter: IN, OUT or INOUT.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 16.e
pub enum ParameterMode {
	input
	output
	inout
}

// str is the <parameter mode>, as SQL and the PARAMETERS view have it.
fn (m ParameterMode) str() string {
	return match m {
		.input { 'IN' }
		.output { 'OUT' }
		.inout { 'INOUT' }
	}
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
	mut f := SchemaFunction{
		...spec
		body: body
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
	language := characteristics[.language] or { 'SQL' }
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
	return check_routine_characteristics('CREATE FUNCTION', spec.characteristics,
		spec.parameters)
}

// check_routine_characteristics are the characteristics of a CREATE FUNCTION or
// CREATE PROCEDURE, by their kind. It checks that it has each kind only one
// time, and that the names of the parameters are different. kind is the name of
// the statement in an error.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.a and 15
fn check_routine_characteristics(kind string, list []RoutineCharacteristic, parameters []SqlParameterDeclaration) !map[RoutineCharacteristicKind]string {
	mut characteristics := map[RoutineCharacteristicKind]string{}
	for c in list {
		if c.kind in characteristics {
			return sqlstate_42601('${kind} can only have one ${c.kind}')
		}
		characteristics[c.kind] = c.value
	}

	mut names := map[string]bool{}
	for param in parameters {
		if param.name != '' {
			if param.name in names {
				return sqlstate_42601('${kind} has more than one parameter named ${param.name}')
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
	mut f := SchemaFunction{
		...spec
		return_statement: body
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
	f.is_not_deterministic = characteristics[.deterministic] or { '' } == 'NOT DETERMINISTIC'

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

fn (stmt SchemaFunction) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	body := stmt.return_statement or {
		if stmt.is_temporary {
			return sqlstate_0a000('CREATE TEMPORARY FUNCTION is only supported for a function with RETURN')
		}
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
// resolved name and the body.
fn (stmt SchemaFunction) sql_function(name Identifier, body ReturnStatement) SqlFunction {
	return SqlFunction{
		name:                 Identifier{
			schema_name: name.schema_name
			entity_name: name.entity_name
		}
		parameters:           stmt.parameters
		return_type:          stmt.return_type
		called_on_null_input: stmt.called_on_null_input
		is_deterministic:     stmt.is_deterministic
		is_not_deterministic: stmt.is_not_deterministic
		rights:               stmt.rights
		body:                 body.text
	}
}

// with_routine_types is the statement with the distinct types of its parameters
// and its result. A temporary function cannot use a distinct type. A type is
// always permanent, so it is in a different catalog.
fn (mut conn Connection) with_routine_types(stmt SchemaFunction) !SchemaFunction {
	mut types := stmt.parameters.clone()
	types << SqlParameterDeclaration{
		typ:       stmt.return_type
		type_name: stmt.return_type_name
	}
	if stmt.is_temporary {
		for t in types {
			typ := conn.routine_type(t.typ, t.type_name)!
			if typ.is_distinct() {
				return sqlstate_42601('a temporary function cannot use a distinct type: ${typ}')
			}
		}
	}
	types = conn.with_parameter_types('function', stmt.name, types)!

	return SchemaFunction{
		...stmt
		parameters:  types[..types.len - 1]
		return_type: types.last().typ
	}
}

// with_parameter_types is the parameters with their distinct types. A type must
// be in the same catalog as the routine. kind is "function" or "procedure".
fn (mut conn Connection) with_parameter_types(kind string, name Identifier, parameters []SqlParameterDeclaration) ![]SqlParameterDeclaration {
	catalog_name := conn.resolve_identifier(name).catalog_name
	mut typed := []SqlParameterDeclaration{cap: parameters.len}
	for parameter in parameters {
		typ := conn.routine_type(parameter.typ, parameter.type_name)!
		if typ.is_distinct() && typ.distinct_name().catalog_name != catalog_name {
			return sqlstate_42601('${kind} ${name} cannot use a type of a different catalog: ${typ.distinct_name()}')
		}
		typed << SqlParameterDeclaration{
			...parameter
			typ: typ
		}
	}

	return typed
}

// create creates an SQL function. The caller must have the write connection
// open.
fn (stmt SchemaFunction) create(mut conn Connection, body ReturnStatement) ! {
	name := conn.new_object_name(stmt.name, stmt.is_temporary)!
	mut catalog := conn.catalog_for(name)

	// vsql does not support overloading, so the name of a function is unique
	// in its schema.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 20.b.iv
	old, exists := catalog.storage.find_sql_function(name)!
	if !exists || !stmt.or_replace {
		if conn.has_object(`K`, name)! {
			return duplicate_object(`K`, name.str())
		}
		conn.check_name_of_other_connections([`K`, `J`], name)!
	}
	if conn.has_object(`J`, name)! {
		return sqlstate_42723_routine(name.str())
	}
	routine := stmt.sql_function(name, body)
	catalog.storage.check_specific_name(name.catalog_name, routine.routine_id(), routine.specific_name())!

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 19
	for token in tokenize(body.text)! {
		if token.token == token_operator_question_mark {
			return sqlstate_42601("a function can't contain a parameter")
		}
	}

	typed := conn.with_routine_types(stmt)!
	f := SqlFunction{
		...typed.sql_function(name, body)
		properties: conn.created_properties(old.properties)
	}
	mut usage := &ViewUsage{}
	f.compile(mut conn, name.catalog_name, usage, true)!

	if exists {
		stmt.replace(mut conn, mut catalog, old, f, usage)!
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, General Rules, 3
	catalog.storage.create_sql_function(f)!
}

// replace drops the function old, which CREATE OR REPLACE FUNCTION replaces
// with new. new has the same name. usage has the routines and the user-defined
// casts that the body of new uses. The views, functions and casts that call old
// (see Connection.dependents) call new after this:
//
// - They are not dropped. Thus, new must have the same parameter types and
//   result type as old, if a view, function or cast calls it (2BP01).
// - Something that calls old can depend on it to be DETERMINISTIC, such as a
//   DETERMINISTIC function or a cast. Thus, new must be DETERMINISTIC too (2BP01).
// - A table that calls old in a CHECK constraint or a generated column has
//   rows that agree with old. Thus, you cannot replace old (2BP01).
// - The body of new cannot call old (the function itself), or a function that
//   calls old, because the function would call itself (0A000). A body can
//   only call a function that already exists, so a CREATE FUNCTION cannot do
//   this.
fn (stmt SchemaFunction) replace(mut conn Connection, mut catalog CatalogConnection, old SqlFunction, new SqlFunction, usage &ViewUsage) ! {
	dependents := conn.dependents(catalog, [], [], [old.routine_id()], [])!

	mut calls := [old.routine_id()]
	calls << dependents.functions.map(it.routine_id())
	calls << dependents.procedures.map(it.routine_id())
	if usage.uses(calls, dependents.cast_names()) {
		return sqlstate_0a000('function ${new.name} cannot call itself')
	}

	conn.check_no_table_calls(catalog, old.name, calls, dependents.cast_names(), [], '')!

	if !dependents.is_empty()
		&& ((old.is_deterministic && !new.is_deterministic)
			|| !same_function_arg_types(old.parameters.map(it.typ), new.parameters.map(it.typ))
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
	stmt, _ := parse_statement(tokens, statement, statement)!
	if stmt !is SchemaFunction {
		return sqlstate_42601('must provide a CREATE FUNCTION statement')
	}
	f := stmt as SchemaFunction
	if f.is_temporary {
		return sqlstate_0a000('CREATE TEMPORARY FUNCTION is only supported for a function with RETURN')
	}
	if f.or_replace {
		return sqlstate_0a000('CREATE OR REPLACE FUNCTION is only supported for a function with RETURN')
	}

	mut type_names := f.parameters.map(it.type_name)
	type_names << f.return_type_name
	for name in type_names {
		if conn.routine_type(Type{}, name)!.is_distinct() {
			return sqlstate_0a000('a distinct type is only supported for a function with RETURN: ${name}')
		}
	}

	external := ExternalFunction{
		name:                 f.name.entity_name
		parameter_names:      f.parameters.map(it.name)
		parameter_types:      f.parameters.map(it.typ)
		parameter_locators:   f.parameters.map(it.locator)
		return_type:          f.return_type
		returns_locator:      f.returns_locator
		called_on_null_input: f.called_on_null_input
		external_name:        f.body.name
		security:             f.body.security
	}

	// vsql always calls the function, like all other functions that it
	// registers (each of them is a routine of the VSQL schema). For RETURNS
	// NULL ON NULL INPUT, this wrapper returns NULL, and does not call func.
	mut body := func
	if f.returns_locator || f.parameters.any(it.locator) {
		body = locator_function(func, external)
	}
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
		is_deterministic:     f.is_deterministic
		arg_names:            if external.parameter_names.any(it != '') {
			external.parameter_names
		} else {
			[]string{}
		}
	})!
	conn.external_functions << external

	return external
}

// locator_function is the body of an external function that has a locator
// parameter or result. vsql generates a locator for the value of each locator
// parameter, and func gets it (an INTEGER) as the argument. If the result is a
// locator, func returns an INTEGER, and the result is the value that the
// locator identifies. A locator that is not valid is a 0F001 error. A NULL
// stays NULL.
//
// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, General Rules, 5.b.i.1 and 9.i.i.4.B.I
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, General Rules, 3.t
fn locator_function(func fn (FunctionContext, []Value) !Value, external ExternalFunction) fn (FunctionContext, []Value) !Value {
	return fn [func, external] (ctx FunctionContext, args []Value) !Value {
		mut conn := unsafe { ctx.conn }
		mut locators := args.clone()
		for i, is_locator in external.parameter_locators {
			if is_locator {
				locators[i] = conn.new_locator(args[i])
			}
		}
		result := func(ctx, locators)!
		if !external.returns_locator {
			return result
		}

		return conn.locator_value(result, external.return_type)
	}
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
	conn.locators[conn.last_locator] = value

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
fn (conn &Connection) external_function(f Func) ?ExternalFunction {
	for e in conn.external_functions {
		if e.name == f.name && same_function_arg_types(e.parameter_types, f.arg_types) {
			return e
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
	is_temporary := p.accept(token_temporary)
	if is_temporary {
		p.flag(vsql_create_temporary_function)
	}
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
	return_type, return_type_name := p.routine_data_type()!
	returns_locator := p.locator_indication(return_type)!
	mut characteristics := []RoutineCharacteristic{}
	for p.peek() !in [token_external, token_return, token_sql] {
		characteristics << p.routine_characteristic()!
	}
	rights := if p.peek() == token_sql { p.rights_clause()! } else { '' }
	function := SchemaFunction{
		name:             name
		parameters:       parameters
		return_type:      return_type
		return_type_name: return_type_name
		returns_locator:  returns_locator
		characteristics:  characteristics
		or_replace:       or_replace
		is_temporary:     is_temporary
		rights:           rights
	}

	if rights != '' && p.peek() == token_external {
		return sqlstate_42601('a rights clause needs an SQL routine body, not an external body reference')
	}
	// Only the RETURN can be after a <rights clause>.
	if rights != '' || p.peek() == token_return {
		return Stmt(new_sql_function(function, p.return_statement()!)!)
	}

	return Stmt(new_schema_function(function, p.external_body_reference()!)!)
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
// it, or a "." for the schema of a distinct type. The type comes after the name.
fn (mut p Parser) sql_parameter_declaration() !SqlParameterDeclaration {
	mut name := ''
	if p.at_identifier() && p.peek_at(1) !in [token_operator_comma, token_operator_right_paren,
		token_operator_period] {
		name = new_function_identifier(p.identifier()!.identifier)!.entity_name
	}
	typ, type_name := p.routine_data_type()!

	return SqlParameterDeclaration{
		name:      name
		typ:       typ
		type_name: type_name
		locator:   p.locator_indication(typ)!
	}
}

// locator_indication is true for a <locator indication> (AS LOCATOR) after
// the type of a parameter or of the result. Only a large object can have a
// locator, because vsql has no arrays or multisets. Only an SQL routine can use a
// distinct type, and it cannot have a locator. A BINARY LARGE OBJECT
// locator is Feature T049, and a CHARACTER LARGE OBJECT locator is Feature T039.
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

// rights_clause is a <rights clause> of an <SQL routine spec>, which is Feature
// T324. Without one, SQL SECURITY DEFINER is implicit.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 23.b
fn (mut p Parser) rights_clause() !string {
	p.expect(token_sql)!
	p.expect(token_security)!
	p.flag('T324')
	if p.accept(token_invoker) {
		return 'INVOKER'
	}
	p.expect(token_definer)!

	return 'DEFINER'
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
