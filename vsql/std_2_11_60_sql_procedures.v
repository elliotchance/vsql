module vsql

import time

// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
//
// This file contains CREATE PROCEDURE. An SQL procedure, such as:
//
//     CREATE PROCEDURE raise(x INTEGER) CONTAINS SQL SELECT x + 1
//
// is a part of the schema like a view, and the file has it (see SqlProcedure).
// CALL executes its body with the arguments of the call (see CallStatement),
// and returns the result of the body.
//
// The body of a procedure is an <SQL procedure statement>. vsql supports a
// query (see schema_procedure), for the first dynamic result set (T321-04).
//
// A parameter of the body is a column of the table of the parameters of the
// procedure (see enter_parameters). The table is in a scope around the query,
// so a column of the query hides a parameter with the same name.
//
// vsql does not support overloading (Feature T321-02 is "User-defined stored
// procedures with no overloading"), so a schema cannot have two procedures
// with the same name. A procedure and a function also cannot have the same
// name, because their specific names would be the same.

// sql_procedure_file_format_version is the Write Version of a file that has an
// SQL procedure. An older version of vsql ignores the procedures, so it could
// drop a schema and keep its procedures.
const sql_procedure_file_format_version = u16(14)

// An SqlProcedure is a procedure that CREATE PROCEDURE created. The file has
// it as a CREATE PROCEDURE (see bytes).
struct SqlProcedure {
	// name has the schema and the catalog (the catalog is the file itself, so
	// the key and the definition of the procedure do not have it).
	name       Identifier
	parameters []SqlParameterDeclaration
	// max_dynamic_result_sets is the <returned result sets characteristic>,
	// or 0 without one (which is implicit).
	max_dynamic_result_sets int
	// body is the <SQL procedure statement>, as it was written.
	body string
	tid  u64
}

// bytes is the SQL of the procedure, which the file has. It is always CONTAINS
// SQL, because that is the only SQL-data access that a procedure can have (see
// new_sql_procedure).
fn (f SqlProcedure) bytes() []u8 {
	parameters := f.parameters.map('${delimit_identifier(it.name)} ${it.typ}').join(', ')
	result_sets := if f.max_dynamic_result_sets > 0 {
		' DYNAMIC RESULT SETS ${f.max_dynamic_result_sets}'
	} else {
		''
	}

	return 'CREATE PROCEDURE ${f.name.storage_sql()}(${parameters}) CONTAINS SQL${result_sets} ${escape_definition_strings(f.body)}'.bytes()
}

// new_sql_procedure_from_bytes reads a Procedure Object, which is only ever a
// CREATE PROCEDURE.
fn new_sql_procedure_from_bytes(data []u8, tid u64, catalog_name string) !SqlProcedure {
	stmt := parse_definition(data)! as SchemaProcedure

	return SqlProcedure{
		name:                    Identifier{
			catalog_name: catalog_name
			schema_name:  stmt.name.schema_name
			entity_name:  stmt.name.entity_name
		}
		parameters:              stmt.parameters
		max_dynamic_result_sets: stmt.max_dynamic_result_sets
		body:                    stmt.text
		tid:                     tid
	}
}

// specific_name is the specific name of the procedure. It is the name and the
// number of the overload, like an SQL function (see SqlFunction.specific_name).
fn (f SqlProcedure) specific_name() string {
	return '${f.name.entity_name}_1'
}

// routine_id is the storage_id of the schema and the specific name of the
// procedure, the same as a routine in ViewUsage.
fn (f SqlProcedure) routine_id() string {
	return routine_storage_id(f.name.schema_name, f.specific_name())
}

// sql_procedure_usage returns the objects that the body of a procedure uses
// (see ViewUsage). It returns none if vsql cannot plan the body.
fn (mut conn Connection) sql_procedure_usage(procedure SqlProcedure) ?ViewUsage {
	mut usage := &ViewUsage{}
	null_args := procedure.parameters.map(Value{ typ: it.typ, is_null: true })
	scope := conn.enter_parameters(procedure, null_args)
	defer {
		conn.leave_parameters(scope)
	}
	procedure.plan_body(mut conn, usage) or { return none }

	return *usage
}

// parameter_table is the table of the parameters of the procedure (see
// SqlFunction.parameter_table).
fn (f SqlProcedure) parameter_table() Table {
	return sql_routine_parameter_table(f.name, f.parameters)
}

// parameter_row is the row of parameter_table that has the arguments of a
// call.
fn (f SqlProcedure) parameter_row(args []Value) Row {
	return sql_routine_parameter_row(f.name, f.parameters, args)
}

// query_expression parses the body of the procedure again.
fn (f SqlProcedure) query_expression() !QueryExpression {
	stmt := parse_definition(f.bytes())!

	return (stmt as SchemaProcedure).body
}

// enter_parameters enters the schema of the procedure and a scope with its
// parameters, which have args. The caller must leave_parameters when the
// statement (or the plan) ends.
//
// The parameters are columns of an outer scope of the body. Thus, a column of
// the body hides a parameter with the same name. A qualified parameter (p.x) is
// a column of the procedure.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 17 and 18
fn (mut conn Connection) enter_parameters(procedure SqlProcedure, args []Value) ViewScope {
	scope := conn.enter_routine(procedure.name, 'a procedure', false)
	table := procedure.parameter_table()
	conn.enter_scope(SubqueryScope{
		tables:     {
			table.name.id(): &Table{
				...table
			}
		}
		context:    table.name
		parameters: true
		row:        procedure.parameter_row(args)
	})

	return scope
}

fn (mut conn Connection) leave_parameters(scope ViewScope) {
	conn.leave_scope()
	conn.leave_view(scope)
}

// enter_parameters and leave_parameters put the parameters of a procedure in
// scope around its body. The scope has the values of the arguments, so a
// reference to a parameter is a constant (see Identifier.compile_outer).

// plan_body plans the body of the procedure, which the caller has entered (see
// enter_parameters). vsql plans the body each time it calls the procedure, so
// the plan of a call is not used by another call.
//
// usage gets the objects that the body uses, unless it is nil (see ViewUsage).
fn (f SqlProcedure) plan_body(mut conn Connection, usage &ViewUsage) !Plan {
	view_usage := conn.view_usage
	conn.view_usage = usage
	defer {
		conn.view_usage = view_usage
	}

	return create_query_expression_plan(f.query_expression()!, map[string]Value{}, mut conn,
		Correlation{})
}

// check_body checks the body of the procedure with null arguments, for CREATE
// PROCEDURE. A parameter has the null value of its type, because only its type
// matters to the plan.
fn (f SqlProcedure) check_body(mut conn Connection) ! {
	null_args := f.parameters.map(Value{ typ: it.typ, is_null: true })
	scope := conn.enter_parameters(f, null_args)
	defer {
		conn.leave_parameters(scope)
	}

	f.plan_body(mut conn, unsafe { nil })!
}

// A SchemaProcedure is a CREATE PROCEDURE. new_sql_procedure checks its
// characteristics.
struct SchemaProcedure {
	name            Identifier
	parameters      []SqlParameterDeclaration
	characteristics []RoutineCharacteristic
	body            QueryExpression
	// text is the body as it was written, which the file has.
	text string
mut:
	// max_dynamic_result_sets is the <returned result sets characteristic>,
	// or 0 without one (which is implicit).
	max_dynamic_result_sets int
}

// new_sql_procedure checks the Syntax Rules of a CREATE PROCEDURE, and returns
// it. A valid statement that vsql does not support is 0A000.
fn new_sql_procedure(spec SchemaProcedure) !SchemaProcedure {
	characteristics := check_routine_characteristics('CREATE PROCEDURE', spec.characteristics,
		spec.parameters)!

	// An SQL routine is LANGUAGE SQL. Without a <language clause>, the language
	// is SQL.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.h, 9.i and 24.a
	language := characteristics[.language] or { 'SQL' }
	if language != 'SQL' {
		return sqlstate_0a000('LANGUAGE ${language} is not supported for CREATE PROCEDURE, only LANGUAGE SQL')
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.m.iii
	if _ := characteristics[.parameter_style] {
		return sqlstate_42601('CREATE PROCEDURE cannot have a <parameter style clause>')
	}

	// The body is an SQL statement, so it cannot be NO SQL. vsql does not
	// support a procedure that can change SQL-data yet.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.g, 9.m.ii and 23.d
	access := characteristics[.sql_data_access] or {
		return sqlstate_42601('CREATE PROCEDURE must have an <SQL-data access indication>, such as CONTAINS SQL')
	}
	if access == 'NO SQL' {
		return sqlstate_42601('a procedure with a query cannot be NO SQL')
	}
	if access != 'CONTAINS SQL' {
		return sqlstate_0a000('${access} is not supported for CREATE PROCEDURE, only CONTAINS SQL')
	}

	if _ := characteristics[.specific] {
		return sqlstate_0a000('SPECIFIC is not supported for CREATE PROCEDURE')
	}

	// vsql does not support DETERMINISTIC, so a procedure is NOT
	// DETERMINISTIC, which is implicit.
	if characteristics[.deterministic] or { '' } == 'DETERMINISTIC' {
		return sqlstate_0a000('DETERMINISTIC is not supported for CREATE PROCEDURE')
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.f.i.1
	if _ := characteristics[.null_call] {
		return sqlstate_42601('CREATE PROCEDURE cannot have a <null-call clause>')
	}

	// vsql returns the result of the query body, so it supports one result
	// set, and not a cursor in a procedure yet.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.d
	max_result_sets := (characteristics[.dynamic_result_sets] or { '0' }).int()
	if max_result_sets > 1 {
		return sqlstate_0a000('only DYNAMIC RESULT SETS 1 is supported')
	}

	// The body uses a parameter by its name.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 14
	for i, param in spec.parameters {
		if param.name == '' {
			return sqlstate_42601('parameter ${i + 1} of a procedure needs a name')
		}
	}

	mut procedure := spec
	procedure.max_dynamic_result_sets = max_result_sets

	return procedure
}

fn (stmt SchemaProcedure) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	stmt.create(mut conn)!

	return new_result_msg('CREATE PROCEDURE 1', elapsed_parse, t.elapsed())
}

// create creates the procedure. The caller must have the write connection
// open.
fn (stmt SchemaProcedure) create(mut conn Connection) ! {
	name := conn.resolve_schema_identifier(stmt.name)!
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)

	// vsql does not support overloading, so the name of a procedure is unique
	// in its schema. A procedure and a function cannot have the same name.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 20.b.iv
	_, procedure_exists := catalog.storage.find_sql_procedure(name)!
	_, function_exists := catalog.storage.find_sql_function(name)!
	if procedure_exists || function_exists {
		return sqlstate_42723_routine(name.str())
	}

	// The body cannot have a dynamic parameter: its parameters have names.
	for token in tokenize(stmt.text)! {
		if token.token == token_operator_question_mark {
			return sqlstate_42601("a procedure can't contain a parameter")
		}
	}

	procedure := SqlProcedure{
		name:                    name
		parameters:              stmt.parameters
		max_dynamic_result_sets: stmt.max_dynamic_result_sets
		body:                    stmt.text
	}

	// The body is checked now, in the schema of the procedure.
	procedure.check_body(mut conn)!

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, General Rules, 3
	catalog.storage.create_sql_procedure(procedure)!
}

fn (stmt SchemaProcedure) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE PROCEDURE')
}

fn sql_procedure_object_key(name Identifier) []u8 {
	return 'J${name.storage_id()}'.bytes()
}

// find_sql_procedure returns the procedure with the name (and true), or false
// if the schema of the name does not have one.
fn (f &Storage) find_sql_procedure(name Identifier) !(SqlProcedure, bool) {
	key := sql_procedure_object_key(name)
	for object in f.read_visible_objects(key, key)! {
		procedure := new_sql_procedure_from_bytes(object.value, object.tid, name.catalog_name)!
		return procedure, true
	}

	return SqlProcedure{}, false
}

// all_sql_procedures returns the procedures of the catalog, ordered by schema
// and name.
fn (f &Storage) all_sql_procedures(catalog_name string) ![]SqlProcedure {
	mut procedures := []SqlProcedure{}
	for object in f.read_visible_objects('J'.bytes(), 'K'.bytes())! {
		procedures << new_sql_procedure_from_bytes(object.value, object.tid, catalog_name)!
	}
	procedures.sort_with_compare(fn (a &SqlProcedure, b &SqlProcedure) int {
		if a.name.schema_name != b.name.schema_name {
			return a.name.schema_name.compare(b.name.schema_name)
		}
		return a.name.entity_name.compare(b.name.entity_name)
	})

	return procedures
}

// create_sql_procedure adds the procedure to the file.
fn (mut f Storage) create_sql_procedure(procedure SqlProcedure) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// A procedure that a different active transaction created or dropped is
	// not visible (see check_concurrent_name).
	key := sql_procedure_object_key(procedure.name)
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on procedure ${procedure.name}')
	}

	if f.header.write_version < sql_procedure_file_format_version {
		f.header.write_version = sql_procedure_file_format_version
	}

	f.btree.add(new_page_object(sql_procedure_object_key(procedure.name), f.transaction_id,
		0, procedure.bytes()))!
	f.schema_changed()!
}

fn (mut f Storage) delete_sql_procedure(procedure SqlProcedure) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.btree.expire(sql_procedure_object_key(procedure.name), procedure.tid, f.transaction_id)!
	f.schema_changed()!
}

// schema_procedure is CREATE PROCEDURE, such as:
//
//   CREATE PROCEDURE raise(x INTEGER) CONTAINS SQL SELECT x + 1
//
// The parameters are IN parameters (the mode can be omitted). The body is a
// query, which is the first dynamic result set of the procedure.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
fn (mut p Parser) schema_procedure() !Stmt {
	p.expect(token_create)!
	p.expect(token_procedure)!
	p.flag('T321')
	// The standard does not have a query body (see V123-01).
	p.flag(vsql_procedure_query_body)

	name := new_function_identifier(p.local_or_schema_qualified_name()!.identifier)!
	p.expect(token_operator_left_paren)!
	mut parameters := []SqlParameterDeclaration{}
	if !p.accept(token_operator_right_paren) {
		parameters << p.procedure_parameter_declaration()!
		for p.accept(token_operator_comma) {
			parameters << p.procedure_parameter_declaration()!
		}
		p.expect(token_operator_right_paren)!
	}
	mut characteristics := []RoutineCharacteristic{}
	for !is_procedure_body_start(p.peek()) {
		characteristics << p.routine_characteristic()!
	}
	first := p.pos
	body := p.query_expression()!

	return Stmt(new_sql_procedure(SchemaProcedure{
		name:            name
		parameters:      parameters
		characteristics: characteristics
		body:            body
		text:            p.written_text(first, p.pos - 1)
	})!)
}

// is_procedure_body_start is true for the first token of a query, which is the
// body of a procedure that vsql supports.
fn is_procedure_body_start(token int) bool {
	return token in [token_select, token_values, token_table, token_with, token_operator_left_paren]
}

// procedure_parameter_declaration is an <SQL parameter declaration> of a
// procedure. vsql supports only IN parameters (also without a mode, which is
// IN).
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 12
fn (mut p Parser) procedure_parameter_declaration() !SqlParameterDeclaration {
	match p.peek() {
		token_in {
			p.pos++
		}
		token_out, token_inout {
			return sqlstate_0a000('OUT and INOUT parameters are not supported')
		}
		else {}
	}

	return p.sql_parameter_declaration()!
}
