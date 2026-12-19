module vsql

import time

// ISO/IEC 9075-2:2023, 11.62, <drop routine statement>
//
// This file contains DROP FUNCTION. DROP PROCEDURE comes with CREATE
// PROCEDURE.

// DropRoutineStatement is a DROP FUNCTION. parameters are the data types of the
// parameters, which are empty when the statement does not have them.
struct DropRoutineStatement {
	routine_type string // FUNCTION
	name         Identifier
	parameters   []Type
	behavior     string // RESTRICT or CASCADE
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
	routine := catalog.storage.sql_routine(name)!

	// The parameter types identify the routine if the statement has them.
	if stmt.parameters.len > 0 {
		if stmt.parameters.len != routine.parameters.len
			|| stmt.parameters.map(it.str()) != routine.parameters.map(it.typ.str()) {
			return sqlstate_42704(stmt.routine_type.to_lower(), name.str())
		}
	}

	// A view that uses the routine depends on it (see dependent_views).
	dependents := conn.dependent_views(catalog, [], [], [routine.name.storage_id()])!
	if dependents.len > 0 {
		if stmt.behavior != 'CASCADE' {
			return sqlstate_2bp01('${stmt.routine_type} ${name} is used by ${dependents[0].name}')
		}
		for view in dependents {
			catalog.storage.delete_view(view)!
		}
	}

	catalog.storage.delete_sql_routine(routine)!

	return new_result_msg('DROP ${stmt.routine_type} 1', elapsed_parse, t.elapsed())
}

fn (stmt DropRoutineStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP ${stmt.routine_type}')
}

// drop_routine_statement is a <drop routine statement>. CASCADE is flagged
// with F032.
fn (mut p Parser) drop_routine_statement() !Stmt {
	p.expect(token_drop)!
	routine_type := if p.accept(token_function) {
		'FUNCTION'
	} else {
		p.expect(token_procedure)!
		'PROCEDURE'
	}
	name := new_function_identifier(p.local_or_schema_qualified_name()!.identifier)!
	mut parameters := []Type{}
	if p.accept(token_operator_left_paren) {
		parameters << p.data_type()!
		for p.accept(token_operator_comma) {
			parameters << p.data_type()!
		}
		p.expect(token_operator_right_paren)!
	}
	behavior := p.optional_drop_behavior() or { 'RESTRICT' }
	if behavior == 'CASCADE' {
		p.flag('F032')
	}

	return Stmt(DropRoutineStatement{
		routine_type: routine_type
		name:         name
		parameters:   parameters
		behavior:     behavior
	})
}
