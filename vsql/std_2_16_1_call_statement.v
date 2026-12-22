module vsql

import time

// ISO/IEC 9075-2:2023, 16.1, <call statement>
//
// This file contains CALL, which invokes an SQL procedure (see SqlProcedure):
//
//     CALL raise(10)
//
// The arguments are assigned to the parameters of the procedure, and the body
// of the procedure runs in the schema of the procedure. The result of CALL is
// the result of the body, which is the first dynamic result set of the
// procedure.
//
// vsql does not support named arguments (T521) or OUT and INOUT parameters
// (T321 with SQLGetParamData, see #2413).

// A CallStatement is CALL <routine invocation>.
struct CallStatement {
	name Identifier
	args []ValueExpression
}

// ISO/IEC 9075-2:2023, 16.1, <call statement>, Syntax Rules, 1
fn (stmt CallStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// The body of a procedure is a query, so CALL reads.
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	outer_running := conn.kept_plan_scope()
	defer {
		conn.end_kept_plan_scope(outer_running)
	}

	procedure, args := stmt.prepare(mut conn, params)!

	// The parameters are in scope while vsql plans and runs the body.
	scope := conn.enter_parameters(procedure, args)
	defer {
		conn.leave_parameters(scope)
	}

	mut plan := procedure.plan_body(mut conn, unsafe { nil })!
	conn.set_last_explain(plan)

	// ISO/IEC 9075-2:2023, 16.1, <call statement>, General Rules, 1
	rows := plan.execute([]Row{})!

	return new_result(plan.columns(), rows, elapsed_parse, t.elapsed())
}

fn (stmt CallStatement) explain(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	procedure, args := stmt.prepare(mut conn, params)!
	scope := conn.enter_parameters(procedure, args)
	defer {
		conn.leave_parameters(scope)
	}

	mut plan := procedure.plan_body(mut conn, unsafe { nil })!
	conn.set_last_explain(plan)

	return plan.explain(elapsed_parse, conn.cost_weights()!)
}

// prepare finds the procedure and evaluates the arguments of the call.
//
// ISO/IEC 9075-2:2023, 16.1, <call statement>, Syntax Rules, 2 and 3
fn (stmt CallStatement) prepare(mut conn Connection, params map[string]Value) !(SqlProcedure, []Value) {
	name := conn.resolve_schema_identifier(stmt.name)!
	catalog := conn.catalog_for(name)
	procedure, found := catalog.storage.find_sql_procedure(name)!
	if !found {
		return sqlstate_42883('procedure does not exist: ${name}')
	}

	return procedure, stmt.arguments(mut conn, procedure, params)!
}

// create_call_plan plans the body of the procedure that a CALL invokes, for
// PreparedStmt.columns, which describes the result without running it.
fn create_call_plan(stmt CallStatement, params map[string]Value, mut conn Connection) !Plan {
	procedure, args := stmt.prepare(mut conn, params)!
	scope := conn.enter_parameters(procedure, args)
	defer {
		conn.leave_parameters(scope)
	}

	return procedure.plan_body(mut conn, unsafe { nil })
}

// arguments compiles and evaluates the arguments of the call, and assigns each
// of them to the type of its parameter.
fn (stmt CallStatement) arguments(mut conn Connection, procedure SqlProcedure, params map[string]Value) ![]Value {
	parameters := procedure.parameters
	if stmt.args.len != parameters.len {
		return sqlstate_42883('${procedure.name} has ${stmt.args.len} ${pluralize(stmt.args.len, 'argument')} but needs ${parameters.len} ${pluralize(parameters.len, 'parameter')}')
	}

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
		// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, Syntax Rules, 13
		if value.is_null {
			args << Value{
				typ:     parameters[i].typ
				is_null: true
			}
		} else {
			// A dynamic parameter has no declared type to compare (see
			// describe_parameters), so the value is assigned to the parameter.
			if compiled.parameter == '' {
				check_assignable(value.typ, parameters[i].typ)!
			}
			args << conn.store_assignment(value, parameters[i].typ)!
		}
	}

	return args
}

// call_statement is a <call statement>, which is flagged with T321 (T321-04).
fn (mut p Parser) call_statement() !Stmt {
	p.expect(token_call)!
	p.flag('T321')
	// CALL returns the result of a query body (see V123-01).
	p.flag(vsql_procedure_query_body)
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
