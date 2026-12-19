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
// With RESTRICT, you cannot drop a function that the body of a different
// function, or the query of a view, calls. CASCADE also drops those functions
// and views (see dependents).
//
// ISO/IEC 9075-2:2023, 11.62, <drop routine statement>, Syntax Rules, 4.c, 4.c.i and 4.c.iii
struct DropRoutineStatement {
	name Identifier
	// parameter_types are the types in the <data type list>, which is none
	// without one.
	parameter_types ?[]Type
	behavior        string // CASCADE or RESTRICT
}

fn (stmt DropRoutineStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	name := conn.resolve_schema_identifier(stmt.name)!
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)

	// ISO/IEC 9075-2:2023, 11.62, <drop routine statement>, Syntax Rules, 1
	function, found := catalog.storage.find_sql_function(name)!
	if !found {
		return sqlstate_42883('function does not exist: ${name}')
	}
	if types := stmt.parameter_types {
		if !same_function_arg_types(types, function.parameters.map(it.typ)) {
			return sqlstate_42883('function does not exist: ${name}(${types.map(it.str()).join(', ')})')
		}
	}

	views, functions := conn.dependents(catalog, [], [], [function.routine_id()])!
	if (views.len > 0 || functions.len > 0) && stmt.behavior == 'RESTRICT' {
		return sqlstate_2bp01(name.str())
	}
	for view in views {
		catalog.storage.delete_view(view)!
	}
	for dependent in functions {
		catalog.storage.delete_sql_function(dependent)!
	}

	// ISO/IEC 9075-2:2023, 11.62, <drop routine statement>, General Rules, 6
	catalog.storage.delete_sql_function(function)!

	return new_result_msg('DROP FUNCTION 1', elapsed_parse, t.elapsed())
}

fn (stmt DropRoutineStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP FUNCTION')
}

// routine_id is the storage_id of the schema and the specific name of the
// function, the same as a routine in ViewUsage.
fn (f SqlFunction) routine_id() string {
	return Identifier{
		schema_name: f.name.schema_name
		entity_name: f.specific_name()
	}.storage_id()
}

// dependents returns the views and the SQL functions of a catalog that use one
// of these objects (each by its storage_id, see ViewUsage):
//
// - A table or view in tables.
// - A column in columns.
// - A routine in routines.
//
// It also returns the views and functions that use those views and functions,
// and so on. A view or a function that vsql cannot compile does not use anything.
// vsql finds them before it drops anything, because it cannot compile them
// after the objects that they use are gone.
//
// The body of a function cannot read a table, so only a function can depend
// on a function. vsql reads the functions only when it drops a routine.
fn (mut conn Connection) dependents(catalog &CatalogConnection, tables []string, columns []string, routines []string) !([]View, []SqlFunction) {
	views := catalog.sorted_views()!
	mut view_usages := map[string]ViewUsage{}
	for view in views {
		if usage := conn.view_usage_of(catalog.catalog_name, view) {
			view_usages[view.name.storage_id()] = usage
		}
	}

	functions := if routines.len > 0 {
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

	mut used := tables.clone()
	mut used_routines := routines.clone()
	mut dependent_views := []View{}
	mut dependent_functions := []SqlFunction{}
	mut found := true
	for found {
		found = false
		for function in functions {
			id := function.routine_id()
			usage := function_usages[id] or { continue }
			if id !in used_routines && usage.routines.any(it.storage_id() in used_routines) {
				used_routines << id
				dependent_functions << function
				found = true
			}
		}
		for view in views {
			id := view.name.storage_id()
			usage := view_usages[id] or { continue }
			if id !in used && (usage.tables.any(it.storage_id() in used)
				|| usage.columns.any(it.storage_id() in columns)
				|| usage.routines.any(it.storage_id() in used_routines)) {
				used << id
				dependent_views << view
				found = true
			}
		}
	}

	return dependent_views, dependent_functions
}

// sql_function_usage returns the routines that the body of a function calls
// (see ViewUsage). It returns none if vsql cannot compile the body.
fn (mut conn Connection) sql_function_usage(catalog_name string, function SqlFunction) ?ViewUsage {
	mut usage := &ViewUsage{}
	function.compile(mut conn, catalog_name, usage, false) or { return none }

	return *usage
}

// drop_routine_statement is a <drop routine statement> for a function: DROP
// FUNCTION, the name, an optional <data type list>, and a <drop behavior>.
// CASCADE is flagged with F032.
//
// ISO/IEC 9075-2:2023, 11.62, <drop routine statement>, Conformance Rules, 1
fn (mut p Parser) drop_routine_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_function)!
	name := new_function_identifier(p.local_or_schema_qualified_name()!.identifier)!
	mut parameter_types := ?[]Type(none)
	if p.accept(token_operator_left_paren) {
		mut types := []Type{}
		if !p.accept(token_operator_right_paren) {
			types << p.data_type()!
			for p.accept(token_operator_comma) {
				types << p.data_type()!
			}
			p.expect(token_operator_right_paren)!
		}
		parameter_types = types
	}
	behavior := p.drop_behavior()!
	if behavior == 'CASCADE' {
		p.flag('F032')
	}

	return Stmt(DropRoutineStatement{
		name:            name
		parameter_types: parameter_types
		behavior:        behavior
	})
}
