module vsql

import time

// ISO/IEC 9075-2:2023, 11.62, <drop routine statement>
//
// This file contains DROP FUNCTION, for an SQL function (see SqlFunction). The
// functions that create_function registers are in the VSQL schema, which you
// cannot change (42501).
//
// The function is a <specific routine designator> with FUNCTION and the name
// of the function, and optionally the types of its parameters. vsql does not
// support overloading, so the name is enough. With the types, they must be the
// types of the function.
//
// With RESTRICT, you cannot drop a function that a different function or a view
// calls. You also cannot drop the function of a user-defined cast. CASCADE also
// drops those functions, views and casts, and the objects that use them (see
// dependents).
//
// You cannot drop a function that a CHECK constraint or a generated column of
// a table calls (see check_no_table_calls).
//
// ISO/IEC 9075-2:2023, 11.62, <drop routine statement>, Syntax Rules, 4.c, 4.c.i, 4.c.iii, 4.c.iv and 4.d.ii
struct DropRoutineStatement {
	name Identifier
	// parameters have the types in the <data type list>, which is none without
	// one. They have no names.
	parameters ?[]SqlParameterDeclaration
	behavior   string // CASCADE or RESTRICT
	// kind is FUNCTION or PROCEDURE, which decides the object that it drops.
	kind DropRoutineKind
	// is_specific is true for DROP SPECIFIC PROCEDURE, where name is the
	// specific name of the procedure.
	is_specific bool
}

// DropRoutineKind is the kind of routine of a DROP FUNCTION or DROP PROCEDURE.
enum DropRoutineKind {
	function
	procedure
}

fn (stmt DropRoutineStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	// A function can be temporary, but a procedure cannot.
	name := if stmt.kind == .function {
		conn.resolve_function_identifier(stmt.name)!
	} else {
		conn.resolve_schema_identifier(stmt.name)!
	}
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)

	if stmt.kind == .procedure {
		procedure, found := if stmt.is_specific {
			catalog.storage.find_specific_procedure(name)!
		} else {
			catalog.storage.find_sql_procedure(name)!
		}
		if !found {
			return sqlstate_42883('procedure does not exist: ${name}')
		}
		stmt.check_parameters(mut conn, 'procedure', name, procedure.parameters)!

		// Only a procedure can depend on a procedure, because only the body of a
		// procedure can have a CALL.
		//
		// ISO/IEC 9075-2:2023, 11.62, <drop routine statement>, Syntax Rules, 4.c.i
		callers := conn.dependents(catalog, [], [], [procedure.routine_id()], [])!.procedures
		if callers.len > 0 && stmt.behavior == 'RESTRICT' {
			return sqlstate_2bp01(procedure.name.str())
		}
		for caller in callers {
			catalog.storage.delete_sql_procedure(caller)!
		}

		// ISO/IEC 9075-2:2023, 11.62, <drop routine statement>, General Rules, 6
		catalog.storage.delete_sql_procedure(procedure)!

		return new_result_msg('DROP PROCEDURE 1', elapsed_parse, t.elapsed())
	}

	// ISO/IEC 9075-2:2023, 11.62, <drop routine statement>, Syntax Rules, 1
	function, found := catalog.storage.find_sql_function(name)!
	if !found {
		return sqlstate_42883('function does not exist: ${name}')
	}
	stmt.check_parameters(mut conn, 'function', name, function.parameters)!

	dependents := conn.dependents(catalog, [], [], [function.routine_id()], [])!
	if !dependents.is_empty() && stmt.behavior == 'RESTRICT' {
		return sqlstate_2bp01(name.str())
	}
	mut dropped := [function.routine_id()]
	dropped << dependents.functions.map(it.routine_id())
	conn.check_no_table_calls(catalog, name, dropped, dependents.cast_names(), [], '')!

	// ISO/IEC 9075-2:2023, 11.62, <drop routine statement>, General Rules, 3 and 6
	dependents.drop(mut catalog)!
	catalog.storage.delete_sql_function(function)!

	return new_result_msg('DROP FUNCTION 1', elapsed_parse, t.elapsed())
}

// check_parameters returns an error if the statement has a <data type list> that
// does not have the types of the parameters of the routine. kind is "function" or
// "procedure".
fn (stmt DropRoutineStatement) check_parameters(mut conn Connection, kind string, name Identifier, parameters []SqlParameterDeclaration) ! {
	list := stmt.parameters or { return }
	mut types := []Type{cap: list.len}
	for parameter in list {
		types << conn.routine_type(parameter.typ, parameter.type_name)!
	}
	if !same_function_arg_types(types, parameters.map(it.typ)) {
		return sqlstate_42883('${kind} does not exist: ${name}(${types.map(it.str()).join(', ')})')
	}
}

fn (stmt DropRoutineStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP FUNCTION')
}

// routine_id is the storage_id of the schema and the specific name of the
// function, the same as a routine in ViewUsage.
fn (f SqlFunction) routine_id() string {
	return routine_storage_id(f.name.schema_name, f.specific_name())
}

// routine_storage_id is the id of a routine in ViewUsage: its schema and its
// specific name.
fn routine_storage_id(schema_name string, specific_name string) string {
	return Identifier{
		schema_name: schema_name
		entity_name: specific_name
	}.storage_id()
}

// Dependents are the objects that Connection.dependents finds.
struct Dependents {
	views      []View
	functions  []SqlFunction
	procedures []SqlProcedure
	casts      []UserDefinedCast
}

fn (d Dependents) is_empty() bool {
	return d.views.len == 0 && d.functions.len == 0 && d.procedures.len == 0 && d.casts.len == 0
}

fn (d Dependents) cast_names() []string {
	return d.casts.map(cast_name(it))
}

// drop deletes the objects from the catalog.
fn (d Dependents) drop(mut catalog CatalogConnection) ! {
	for view in d.views {
		catalog.storage.delete_view(view)!
	}
	for function in d.functions {
		catalog.storage.delete_sql_function(function)!
	}
	for procedure in d.procedures {
		catalog.storage.delete_sql_procedure(procedure)!
	}
	for cast in d.casts {
		catalog.storage.delete_user_defined_cast(cast)!
	}
}

// dependents returns the views, SQL functions, SQL procedures and user-defined
// casts of a catalog that use one of these objects (each by its storage_id, see
// ViewUsage):
//
// - A table or view in tables.
// - A column in columns.
// - A routine in routines.
// - A user-defined cast in casts (see cast_name).
//
// A cast uses its function. dependents also returns the objects that use those
// objects, and so on. A view or a routine that vsql cannot
// compile does not use anything. vsql finds them before it drops anything,
// because it cannot compile them after the objects that they use are gone.
//
// The body of a function cannot read a table, so only a procedure or a function
// can depend on a routine. vsql reads the functions only when it drops a
// routine or a cast. It reads the procedures when it drops anything, because their
// bodies can use all of them.
fn (mut conn Connection) dependents(catalog &CatalogConnection, tables []string, columns []string, routines []string, casts []string) !Dependents {
	views := catalog.sorted_views()!
	mut view_usages := map[string]ViewUsage{}
	for view in views {
		if usage := conn.view_usage_of(catalog.catalog_name, view) {
			view_usages[view.name.storage_id()] = usage
		}
	}

	functions := if routines.len > 0 || casts.len > 0 {
		catalog.storage.all_sql_functions(catalog.catalog_name)!
	} else {
		[]SqlFunction{}
	}
	mut function_usages := map[string]ViewUsage{}
	for function in functions {
		if usage := conn.sql_function_usage(catalog.catalog_name, function) {
			function_usages[function.routine_id()] = usage
		}
	}

	mut catalog_casts := catalog.storage.casts.values()
	catalog_casts.sort_with_compare(fn (a &UserDefinedCast, b &UserDefinedCast) int {
		return cast_name(a).compare(cast_name(b))
	})

	procedures := if tables.len > 0 || columns.len > 0 || routines.len > 0 || casts.len > 0 {
		catalog.storage.all_sql_procedures(catalog.catalog_name)!
	} else {
		[]SqlProcedure{}
	}
	mut procedure_usages := map[string]ViewUsage{}
	for procedure in procedures {
		if usage := conn.sql_procedure_usage(procedure) {
			procedure_usages[procedure.routine_id()] = usage
		}
	}

	mut used := tables.clone()
	mut used_routines := routines.clone()
	mut used_casts := casts.clone()
	mut dependent_views := []View{}
	mut dependent_functions := []SqlFunction{}
	mut dependent_procedures := []SqlProcedure{}
	mut dependent_casts := []UserDefinedCast{}
	mut found := true
	for found {
		found = false
		for cast in catalog_casts {
			name := cast_name(cast)
			if name !in used_casts && cast.routine_id() in used_routines {
				used_casts << name
				dependent_casts << cast
				found = true
			}
		}
		for function in functions {
			id := function.routine_id()
			usage := function_usages[id] or { continue }
			if id !in used_routines && (usage.routines.any(it.storage_id() in used_routines)
				|| usage.casts.any(it in used_casts)) {
				used_routines << id
				dependent_functions << function
				found = true
			}
		}
		for procedure in procedures {
			id := procedure.routine_id()
			usage := procedure_usages[id] or { continue }
			if id !in used_routines && (usage.tables.any(it.catalog_name == catalog.catalog_name && it.storage_id() in used)
				|| usage.columns.any(it.catalog_name == catalog.catalog_name && it.storage_id() in columns)
				|| usage.routines.any(it.storage_id() in used_routines)
				|| usage.casts.any(it in used_casts)) {
				used_routines << id
				dependent_procedures << procedure
				found = true
			}
		}
		for view in views {
			id := view.name.storage_id()
			usage := view_usages[id] or { continue }
			if id !in used && (usage.tables.any(it.catalog_name == catalog.catalog_name && it.storage_id() in used)
				|| usage.columns.any(it.catalog_name == catalog.catalog_name && it.storage_id() in columns)
				|| usage.routines.any(it.storage_id() in used_routines)
				|| usage.casts.any(it in used_casts)) {
				used << id
				dependent_views << view
				found = true
			}
		}
	}

	return Dependents{
		views:      dependent_views
		functions:  dependent_functions
		procedures: dependent_procedures
		casts:      dependent_casts
	}
}

// check_no_table_calls returns an error (2BP01) if one of these calls one of the
// routines (each is the routine_id of a function), or uses one of the casts (each
// is a cast_name):
//
// - A CHECK constraint or a generated column of a table.
// - A CHECK of a domain.
//
// name is the function that the statement drops or replaces.
// dropped are the tables (each by its storage_id) that the statement also
// drops. dropped_schema is the schema that the statement drops, or empty.
//
// With CASCADE, the standard drops the constraint. vsql does not do this, so
// CASCADE is the same error.
fn (mut conn Connection) check_no_table_calls(catalog &CatalogConnection, name Identifier, routines []string, casts []string, dropped []string, dropped_schema string) ! {
	for table_name, _ in catalog.storage.tables {
		if table_name in dropped {
			continue
		}
		table := catalog.storage.table(table_name)
		if conn.table_usage(table).uses(routines, casts) {
			return sqlstate_2bp01('function ${name}: table ${table.name}')
		}
	}
	for _, domain in catalog.storage.domains {
		if domain.name.schema_name != dropped_schema && conn.table_usage(domain.value_table()).uses(routines, casts) {
			return sqlstate_2bp01('function ${name}: domain ${domain.name}')
		}
	}
}

// table_routines returns the routines (each by its storage_id) that the CHECK
// constraints and the generated columns of a table call (see table_usage).
fn (mut conn Connection) table_routines(table Table) []string {
	return conn.table_usage(table).routines.map(it.storage_id())
}

// table_usage returns the routines and user-defined casts that the CHECK
// constraints and the generated columns of a table use. One that vsql cannot
// compile (such as when it calls a function that is not registered) does not
// use anything.
fn (mut conn Connection) table_usage(table Table) &ViewUsage {
	view_usage := conn.view_usage
	mut usage := &ViewUsage{}
	conn.view_usage = usage
	defer {
		conn.view_usage = view_usage
	}
	for constraint in table.check_constraints {
		constraint.compile(mut conn, table, true) or { continue }
	}
	for column in table.columns {
		generated := column.generated or { continue }
		generated.compile(mut conn, table, column, true) or { continue }
	}

	return usage
}

// sql_function_usage returns the routines that the body of a function calls
// (see ViewUsage). It returns none if vsql cannot compile the body.
fn (mut conn Connection) sql_function_usage(catalog_name string, function SqlFunction) ?ViewUsage {
	mut usage := &ViewUsage{}
	function.compile(mut conn, catalog_name, usage, false) or { return none }

	return *usage
}

// drop_routine_statement is a <drop routine statement>: DROP FUNCTION or DROP
// PROCEDURE, the name, an optional <data type list>, and a <drop behavior>.
// DROP SPECIFIC PROCEDURE has the specific name, and no <data type list>. CASCADE
// is flagged with F032.
//
// ISO/IEC 9075-2:2023, 10.6, <specific routine designator>
// ISO/IEC 9075-2:2023, 11.62, <drop routine statement>, Conformance Rules, 1
fn (mut p Parser) drop_routine_statement(kind DropRoutineKind) !Stmt {
	p.expect(token_drop)!
	is_specific := p.accept(token_specific)
	// FUNCTION or PROCEDURE decided the kind.
	p.pos++
	name := new_function_identifier(p.local_or_schema_qualified_name()!.identifier)!
	mut parameters := ?[]SqlParameterDeclaration(none)
	if !is_specific && p.accept(token_operator_left_paren) {
		mut types := []SqlParameterDeclaration{}
		if !p.accept(token_operator_right_paren) {
			types << p.sql_parameter_type()!
			for p.accept(token_operator_comma) {
				types << p.sql_parameter_type()!
			}
			p.expect(token_operator_right_paren)!
		}
		parameters = types
	}
	behavior := p.drop_behavior()!
	if behavior == 'CASCADE' {
		p.flag('F032')
	}

	return Stmt(DropRoutineStatement{
		name:        name
		parameters:  parameters
		behavior:    behavior
		kind:        kind
		is_specific: is_specific
	})
}

// sql_parameter_type is a <data type> in a <data type list>.
fn (mut p Parser) sql_parameter_type() !SqlParameterDeclaration {
	typ, type_name := p.routine_data_type()!

	return SqlParameterDeclaration{
		typ:       typ
		type_name: type_name
	}
}
