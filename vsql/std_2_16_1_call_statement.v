module vsql

import time

// ISO/IEC 9075-2:2023, 16.1, <call statement>
//
// This file contains CALL, which invokes an SQL procedure (see SqlProcedure):
//
//     CALL raise(10)
//
// The arguments are assigned to the parameters of the procedure, and the body
// of the procedure runs in the schema of the procedure. CALL returns no result
// set. A CALL can also be the body of a different procedure (see check_call).
//
// vsql does not support named arguments (T521), or OUT and INOUT parameters
// (T321-02).

// A CallStatement is CALL <routine invocation>.
struct CallStatement {
	name Identifier
	args []ValueExpression
}

// ISO/IEC 9075-2:2023, 16.1, <call statement>, Syntax Rules, 1
fn (stmt CallStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// The body of a procedure changes SQL-data, so CALL writes.
	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	outer_running := conn.kept_plan_scope()
	defer {
		conn.end_kept_plan_scope(outer_running)
	}

	stmt.call(mut conn, params)!

	return new_result_msg('CALL', elapsed_parse, t.elapsed())
}

// call runs the procedure. The caller must have the write connection open.
fn (stmt CallStatement) call(mut conn Connection, params map[string]Value) ! {
	procedure, args := stmt.prepare(mut conn, params)!

	// The body of the procedure cannot see the parameters of the procedure that
	// has this CALL.
	scopes := conn.keep_scopes(0)
	defer {
		conn.subquery_scopes = scopes
	}
	procedure.run_body(mut conn, args)!
}

// check_call checks a CALL that is the body of a procedure, without running it.
// The called procedure must exist, and vsql must be able to assign the arguments
// to its parameters. usage gets the objects that the CALL uses, unless it is nil
// (see ViewUsage). A procedure cannot call itself, because the called procedure
// must exist first.
fn (stmt CallStatement) check_call(mut conn Connection, usage &ViewUsage) ! {
	view_usage := conn.view_usage
	conn.view_usage = usage
	defer {
		conn.view_usage = view_usage
	}

	procedure := stmt.procedure(mut conn)!
	if !procedure.is_deterministic {
		conn.check_deterministic('non-deterministic procedure ${stmt.name}')!
	}
	if !isnil(usage) {
		usage.add_routine(procedure.name.schema_name, procedure.specific_name())
	}
	stmt.check_argument_count(procedure)!
	for i, arg in stmt.args {
		mut c := Compiler{
			conn:   conn
			params: map[string]Value{}
		}
		compiled := arg.compile(mut c)!
		conn.check_body_assignment(compiled.typ, procedure.parameters[i].typ)!
	}
}

fn (stmt CallStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CALL')
}

// prepare finds the procedure and evaluates the arguments of the call.
//
// ISO/IEC 9075-2:2023, 16.1, <call statement>, Syntax Rules, 2 and 3
fn (stmt CallStatement) prepare(mut conn Connection, params map[string]Value) !(SqlProcedure, []Value) {
	procedure := stmt.procedure(mut conn)!

	return procedure, stmt.arguments(mut conn, procedure, params)!
}

// procedure finds the procedure of the call.
fn (stmt CallStatement) procedure(mut conn Connection) !SqlProcedure {
	name := conn.resolve_schema_identifier(stmt.name)!
	catalog := conn.catalog_for(name)
	procedure, found := catalog.storage.find_sql_procedure(name)!
	if !found {
		return sqlstate_42883('procedure does not exist: ${name}')
	}

	return procedure
}

fn (stmt CallStatement) check_argument_count(procedure SqlProcedure) ! {
	needed := procedure.parameters.len
	if stmt.args.len != needed {
		return sqlstate_42883('${procedure.name} has ${stmt.args.len} ${pluralize(stmt.args.len, 'argument')} but needs ${needed} ${pluralize(needed, 'parameter')}')
	}
}

// arguments compiles and evaluates the arguments of the call, and assigns each
// of them to the type of its parameter.
fn (stmt CallStatement) arguments(mut conn Connection, procedure SqlProcedure, params map[string]Value) ![]Value {
	parameters := procedure.parameters
	stmt.check_argument_count(procedure)!

	mut args := []Value{}
	for i, arg in stmt.args {
		mut c := Compiler{
			conn:   conn
			params: params
		}
		compiled := arg.compile(mut c)!
		value := compiled.eval(mut conn, Row{}, params)!

		// The argument is assigned to the parameter, the same as a column. A
		// null value is of every type.
		//
		// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, Syntax Rules, 9.h.v
		// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, General Rules, 4.c.i
		if value.is_null {
			args << Value{
				typ:     parameters[i].typ
				is_null: true
			}
		} else {
			// A dynamic parameter has no declared type to compare (see
			// describe_parameters), so the value is assigned to the parameter.
			assignable := if compiled.parameter == '' {
				assignable_value(mut conn, value, parameters[i].typ)!
			} else {
				value
			}
			args << conn.store_assignment(assignable, parameters[i].typ)!
		}
	}

	return args
}

// call_statement is a <call statement>, which is flagged with T321 (T321-04).
fn (mut p Parser) call_statement() !Stmt {
	p.expect(token_call)!
	p.flag('T321')
	name := new_function_identifier(p.routine_name()!)!
	args := p.sql_argument_list()!
	if any_dynamic_parameter(args) {
		p.flag('B033')
	}

	return Stmt(CallStatement{
		name: name
		args: args
	})
}
