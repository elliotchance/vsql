module vsql

import time

// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
//
// This file contains CREATE PROCEDURE. An SQL procedure, such as:
//
//     CREATE PROCEDURE raise(x INTEGER) MODIFIES SQL DATA
//       INSERT INTO raised (x) VALUES (x)
//
// is a part of the schema like a view, and the file has it (see SqlProcedure).
// CALL executes its body with the arguments of the call (see CallStatement).
//
// The body of a procedure is an <SQL procedure statement>. vsql supports an
// INSERT, a searched UPDATE or DELETE, a MERGE, a SELECT ... INTO and a CALL (see
// SqlProcedureBody). None of them returns a result set. SELECT ... INTO and CALL
// can set the OUT and INOUT parameters, which CALL returns to its caller.
//
// A parameter of the body is a column of the table of the parameters of the
// procedure (see enter_parameters). The table is in a scope around the body,
// so a column of the body hides a parameter with the same name.
//
// vsql does not support overloading (Feature T321-02 is "User-defined stored
// procedures with no overloading"), so a schema cannot have two procedures
// with the same name. A procedure and a function also cannot have the same
// name, because their specific names would be the same.

// sql_procedure_file_format_version is the Write Version of a file that has an
// SQL procedure. An older version of vsql ignores the procedures, so it could
// drop a schema and keep its procedures.
const sql_procedure_file_format_version = u16(16)

// An SqlProcedure is a procedure that CREATE PROCEDURE created. The file has
// it as a CREATE PROCEDURE (see bytes).
struct SqlProcedure {
	// name has the schema and the catalog (the catalog is the file itself, so
	// the key and the definition of the procedure do not have it).
	name       Identifier
	parameters []SqlParameterDeclaration
	// body is the <SQL procedure statement>, as it was written.
	body string
	// rights is INVOKER or DEFINER for an <SQL routine spec> with a <rights
	// clause>, and empty without one (which is DEFINER).
	rights string
	// specific is the explicit <specific name>, and empty without one (see
	// specific_name).
	specific         string
	is_deterministic bool
	// reads_only is true for READS SQL DATA, and false for MODIFIES SQL DATA
	// (see new_sql_procedure).
	reads_only bool
	tid        u64
}

// SqlProcedureBody is a statement that can be the body of a procedure.
//
// ISO/IEC 9075-2:2023, 13.4, <SQL procedure statement>
type SqlProcedureBody = CallStatement
	| DeleteStatementSearched
	| InsertStatement
	| MergeStatement
	| SelectStatementSingleRow
	| UpdateStatementSearched

// check checks the statement of the procedure without running it. usage gets the
// objects that it uses, unless it is nil (see ViewUsage).
fn (body SqlProcedureBody) check(mut conn Connection, procedure SqlProcedure, usage &ViewUsage) ! {
	match body {
		CallStatement { body.check_call(mut conn, procedure, usage)! }
		DeleteStatementSearched { body.check_delete(mut conn, usage)! }
		InsertStatement { body.check_insert(mut conn, usage)! }
		MergeStatement { body.check_merge(mut conn, usage)! }
		SelectStatementSingleRow { body.check_select(mut conn, procedure, usage)! }
		UpdateStatementSearched { body.check_update(mut conn, usage)! }
	}
}

// run runs the statement of the procedure. args are the values of the
// parameters before the statement, and it returns their values after it. The
// caller must have the write connection open, or the read connection if the
// procedure is READS SQL DATA.
fn (body SqlProcedureBody) run(mut conn Connection, procedure SqlProcedure, args []Value) ![]Value {
	params := map[string]Value{}
	match body {
		CallStatement { return body.call_from(mut conn, procedure, args)! }
		DeleteStatementSearched { body.delete(mut conn, params)! }
		InsertStatement { body.insert(mut conn, params)! }
		MergeStatement { body.merge(mut conn, params)! }
		SelectStatementSingleRow { return body.select_into(mut conn, procedure, args)! }
		UpdateStatementSearched { body.update(mut conn, params)! }
	}

	return args
}

// bytes is the SQL of the procedure, which the file has. A parameter has a mode
// only if it is not IN, which is the implicit mode.
fn (f SqlProcedure) bytes() []u8 {
	mut parameters := []string{}
	for param in f.parameters {
		mode := if param.mode == .input { '' } else { '${param.mode} ' }
		parameters << '${mode}${delimit_identifier(param.name)} ${param.typ}'
	}
	rights := if f.rights == '' { '' } else { ' SQL SECURITY ${f.rights}' }

	specific := if f.specific == '' { '' } else { ' SPECIFIC ${delimit_identifier(f.specific)}' }
	deterministic := if f.is_deterministic { ' DETERMINISTIC' } else { '' }

	return 'CREATE PROCEDURE ${f.name.storage_sql()}(${parameters.join(', ')})${specific}${deterministic} ${f.sql_data_access()}${rights} ${escape_definition_strings(f.body)}'.bytes()
}

// sql_data_access is the <SQL-data access indication> of the procedure.
fn (f SqlProcedure) sql_data_access() string {
	return if f.reads_only { 'READS SQL DATA' } else { 'MODIFIES SQL DATA' }
}

// target is the index of the parameter that a <target specification> in the
// body refers to. The name can be qualified, such as p.x (see
// enter_parameters). A target must be an output SQL parameter.
//
// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target specification>, General Rules, 3
fn (f SqlProcedure) target(name Identifier) !int {
	in_procedure := (name.entity_name == '' || name.entity_name == f.name.entity_name)
		&& (name.schema_name == '' || name.schema_name == f.name.schema_name)
		&& (name.catalog_name == '' || name.catalog_name == f.name.catalog_name)
	if in_procedure {
		for i, param in f.parameters {
			if param.name == name.sub_entity_name {
				if param.mode == .input {
					return sqlstate_42601('parameter ${name} must be OUT or INOUT to get a value')
				}

				return i
			}
		}
	}

	return sqlstate_42703_reference(name.str(), f.name, name.sub_entity_name)
}

// new_sql_procedure_from_bytes reads a Procedure Object, which is only ever a
// CREATE PROCEDURE.
fn (f &Storage) new_sql_procedure_from_bytes(data []u8, tid u64, catalog_name string) !SqlProcedure {
	stmt := parse_definition(data)! as SchemaProcedure
	mut parameters := []SqlParameterDeclaration{cap: stmt.parameters.len}
	for parameter in stmt.parameters {
		parameters << SqlParameterDeclaration{
			...parameter
			typ: f.routine_type(parameter.typ, parameter.type_name, catalog_name)
		}
	}

	return SqlProcedure{
		name:             Identifier{
			catalog_name: catalog_name
			schema_name:  stmt.name.schema_name
			entity_name:  stmt.name.entity_name
		}
		parameters:       parameters
		body:             stmt.text
		rights:           stmt.rights
		specific:         stmt.specific.entity_name
		is_deterministic: stmt.is_deterministic
		reads_only:       stmt.reads_only
		tid:              tid
	}
}

// specific_name is the specific name of the procedure. Without an explicit
// <specific name>, it is the name and the number of the overload, like an SQL
// function (see SqlFunction.specific_name).
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.s
fn (f SqlProcedure) specific_name() string {
	if f.specific != '' {
		return f.specific
	}

	return '${f.name.entity_name}_1'
}

// routine_id is the storage_id of the schema and the specific name of the
// procedure, the same as a routine in ViewUsage.
fn (f SqlProcedure) routine_id() string {
	return routine_storage_id(f.name.schema_name, f.specific_name())
}

// sql_procedure_usage returns the objects that the body of a procedure uses
// (see ViewUsage). It returns none if vsql cannot check the body.
fn (mut conn Connection) sql_procedure_usage(procedure SqlProcedure) ?ViewUsage {
	mut usage := &ViewUsage{}
	procedure.check_body(mut conn, usage) or { return none }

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

// statement parses the body of the procedure again.
fn (f SqlProcedure) statement() !SqlProcedureBody {
	stmt := parse_definition(f.bytes())!

	return (stmt as SchemaProcedure).body
}

// enter_parameters enters the schema of the procedure and a scope with its
// parameters, which have args. The caller must leave_parameters when the
// statement ends. A reference to a parameter is a constant (see
// Identifier.compile_outer).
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

// check_body checks the body of the procedure without running it (see
// SqlProcedureBody.check). Each parameter is a null value of its type.
// usage gets the objects that the body uses, unless it is nil (see ViewUsage).
// The body of a DETERMINISTIC procedure cannot have a potential source of
// non-determinism.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 23.e
fn (f SqlProcedure) check_body(mut conn Connection, usage &ViewUsage) ! {
	scope := conn.enter_parameters(f, f.parameters.map(Value{ typ: it.typ, is_null: true }))
	defer {
		conn.leave_parameters(scope)
	}
	nondeterministic_not_allowed := conn.nondeterministic_not_allowed
	conn.nondeterministic_not_allowed = if f.is_deterministic {
		'a DETERMINISTIC procedure'
	} else {
		''
	}
	defer {
		conn.nondeterministic_not_allowed = nondeterministic_not_allowed
	}

	f.statement()!.check(mut conn, f, usage)!
}

// run_body runs the body of the procedure with args, which are in scope
// (see enter_parameters). It returns the values of the parameters after the
// body (see SqlProcedureBody.run).
//
// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, General Rules, 8.b.x
fn (f SqlProcedure) run_body(mut conn Connection, args []Value) ![]Value {
	// The parameters are constants in the plan of the body, so the body is
	// planned and run with the values of this call.
	scope := conn.enter_parameters(f, args)
	defer {
		conn.leave_parameters(scope)
	}

	return f.statement()!.run(mut conn, f, args)!
}

// A SchemaProcedure is a CREATE PROCEDURE. new_sql_procedure checks its
// characteristics.
struct SchemaProcedure {
	name            Identifier
	parameters      []SqlParameterDeclaration
	characteristics []RoutineCharacteristic
	// rights is INVOKER or DEFINER for an <SQL routine spec> with a <rights
	// clause>, and empty without one.
	rights string
	body   SqlProcedureBody
	// text is the body as it was written, which the file has.
	text string
	// specific is the <specific name>, which can have the schema. It is empty
	// without one.
	specific         Identifier
	is_deterministic bool
	reads_only       bool
}

// new_sql_procedure checks the Syntax Rules of a CREATE PROCEDURE, and returns
// it. A valid statement that vsql does not support is 0A000.
fn new_sql_procedure(spec SchemaProcedure) !SchemaProcedure {
	characteristics := check_routine_characteristics('CREATE PROCEDURE', spec.characteristics,
		spec.parameters)!

	// An SQL routine is LANGUAGE SQL. Without a <language clause>, the language
	// is SQL.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.h and 9.i
	language := characteristics[.language] or { 'SQL' }
	if language != 'SQL' {
		return sqlstate_0a000('LANGUAGE ${language} is not supported for CREATE PROCEDURE, only LANGUAGE SQL')
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.m.iii
	if _ := characteristics[.parameter_style] {
		return sqlstate_42601('CREATE PROCEDURE cannot have a <parameter style clause>')
	}

	// The body of a READS SQL DATA procedure cannot change SQL-data. vsql
	// examines a CALL when it knows the procedure (see check_call). All of the
	// bodies read or change SQL-data, so a procedure cannot be CONTAINS SQL.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.g, 9.m.ii, 23.c and 23.d
	access := characteristics[.sql_data_access] or {
		return sqlstate_42601('CREATE PROCEDURE must have an <SQL-data access indication>, such as MODIFIES SQL DATA')
	}
	can_read_only := spec.body is CallStatement || spec.body is SelectStatementSingleRow
	reads_only := access == 'READS SQL DATA'
	if access != 'MODIFIES SQL DATA' && !(reads_only && can_read_only) {
		needed := if can_read_only {
			'READS SQL DATA or MODIFIES SQL DATA'
		} else {
			'MODIFIES SQL DATA'
		}
		return sqlstate_42601('a procedure with ${body_with_article(spec.body)} must be ${needed}, not ${access}')
	}

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.f.i.1
	if _ := characteristics[.null_call] {
		return sqlstate_42601('CREATE PROCEDURE cannot have a <null-call clause>')
	}

	// The body uses a parameter by its name.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 14
	for i, param in spec.parameters {
		if param.name == '' {
			return sqlstate_42601('parameter ${i + 1} of a procedure needs a name')
		}
	}

	return SchemaProcedure{
		...spec
		specific:         if specific := characteristics[.specific] {
			new_function_identifier(specific)!
		} else {
			Identifier{}
		}
		// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.e
		is_deterministic: characteristics[.deterministic] or { '' } == 'DETERMINISTIC'
		reads_only:       reads_only
	}
}

// body_with_article is the kind of the body, for an error.
fn body_with_article(body SqlProcedureBody) string {
	return match body {
		CallStatement { 'a CALL' }
		DeleteStatementSearched { 'a DELETE' }
		InsertStatement { 'an INSERT' }
		MergeStatement { 'a MERGE' }
		SelectStatementSingleRow { 'a SELECT' }
		UpdateStatementSearched { 'an UPDATE' }
	}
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
	// in its schema. A procedure and a function cannot have the same name. The
	// function can be temporary.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 20.b.iv
	if conn.has_object(`J`, name)! || conn.has_object(`K`, name)! {
		return sqlstate_42723_routine(name.str())
	}
	conn.check_name_of_other_connections([`K`], name)!

	// The body cannot have a dynamic parameter: its parameters have names.
	for token in tokenize(stmt.text)! {
		if token.token == token_operator_question_mark {
			return sqlstate_42601("a procedure can't contain a parameter")
		}
	}

	procedure := SqlProcedure{
		name:             name
		parameters:       conn.with_parameter_types('procedure', stmt.name, stmt.parameters)!
		body:             stmt.text
		rights:           stmt.rights
		specific:         stmt.specific.entity_name
		is_deterministic: stmt.is_deterministic
		reads_only:       stmt.reads_only
	}

	// The specific name is in the schema of the procedure.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.t and 9.u
	if stmt.specific.schema_name != '' {
		specific := conn.resolve_schema_identifier(stmt.specific)!
		if specific.schema_name != name.schema_name || specific.catalog_name != name.catalog_name {
			return sqlstate_42601('the specific name ${specific} must be in schema ${name.schema_name}')
		}
	}
	for function in catalog.storage.all_sql_functions(name.catalog_name)! {
		if function.routine_id() == procedure.routine_id() {
			return sqlstate_42723_routine('specific name ${procedure.specific_name()}')
		}
	}
	catalog.storage.check_specific_name(name.catalog_name, procedure.routine_id(), procedure.specific_name())!

	// The body is checked now, in the schema of the procedure, without
	// changing anything.
	procedure.check_body(mut conn, unsafe { nil })!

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
		procedure := f.new_sql_procedure_from_bytes(object.value, object.tid, name.catalog_name)!
		return procedure, true
	}

	return SqlProcedure{}, false
}

// check_specific_name returns an error if a procedure of the catalog has the
// specific name. id is the routine_id of the new routine.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 9.u
fn (f &Storage) check_specific_name(catalog_name string, id string, specific_name string) ! {
	for procedure in f.all_sql_procedures(catalog_name)! {
		if procedure.routine_id() == id {
			return sqlstate_42723_routine('specific name ${specific_name}')
		}
	}
}

// find_specific_procedure returns the procedure with the specific name (and
// true), or false if the schema of the name does not have one.
//
// ISO/IEC 9075-2:2023, 10.6, <specific routine designator>, Syntax Rules, 1
fn (f &Storage) find_specific_procedure(name Identifier) !(SqlProcedure, bool) {
	for procedure in f.all_sql_procedures(name.catalog_name)! {
		if procedure.routine_id() == name.storage_id() {
			return procedure, true
		}
	}

	return SqlProcedure{}, false
}

// all_sql_procedures returns the procedures of the catalog, ordered by schema
// and name.
fn (f &Storage) all_sql_procedures(catalog_name string) ![]SqlProcedure {
	mut procedures := []SqlProcedure{}
	for object in f.read_visible_objects('J'.bytes(), 'K'.bytes())! {
		procedures << f.new_sql_procedure_from_bytes(object.value, object.tid, catalog_name)!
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
//   CREATE PROCEDURE raise(x INTEGER) MODIFIES SQL DATA
//     INSERT INTO raised (x) VALUES (x)
//
// The body is an <SQL procedure statement> (13.4), see sql_procedure_body.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
fn (mut p Parser) schema_procedure() !Stmt {
	p.expect(token_create)!
	p.expect(token_procedure)!
	p.flag('T321')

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
	for p.peek() !in [token_insert, token_update, token_delete, token_merge, token_call, token_select,
		token_sql] {
		characteristics << p.routine_characteristic()!
	}
	rights := if p.peek() == token_sql { p.rights_clause()! } else { '' }
	first := p.pos
	body := p.sql_procedure_body()!

	return Stmt(new_sql_procedure(SchemaProcedure{
		name:            name
		parameters:      parameters
		characteristics: characteristics
		rights:          rights
		body:            body
		text:            p.written_text(first, p.pos - 1)
	})!)
}

// sql_procedure_body is the body of a procedure. A positioned UPDATE or DELETE
// is not possible, because a procedure cannot have a cursor.
fn (mut p Parser) sql_procedure_body() !SqlProcedureBody {
	stmt := match p.peek() {
		token_call { p.call_statement()! }
		token_delete { p.delete_statement_searched()! }
		token_merge { p.merge_statement()! }
		token_select { return p.select_statement_single_row()! }
		token_update { p.update_statement_searched()! }
		else { p.insert_statement()! }
	}
	match stmt {
		CallStatement { return stmt }
		DeleteStatementSearched { return stmt }
		InsertStatement { return stmt }
		MergeStatement { return stmt }
		UpdateStatementSearched { return stmt }
		else { return sqlstate_0a000('WHERE CURRENT OF is not supported in a procedure') }
	}
}

// procedure_parameter_declaration is an <SQL parameter declaration> of a
// procedure. Without a <parameter mode>, it is IN.
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 16.d and 16.e
fn (mut p Parser) procedure_parameter_declaration() !SqlParameterDeclaration {
	mode := match p.peek() {
		token_out { ParameterMode.output }
		token_inout { ParameterMode.inout }
		else { ParameterMode.input }
	}
	if p.peek() in [token_in, token_out, token_inout] {
		p.pos++
	}

	return SqlParameterDeclaration{
		...p.sql_parameter_declaration()!
		mode: mode
	}
}
