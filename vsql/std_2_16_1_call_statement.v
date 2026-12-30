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
// The argument of an OUT or INOUT parameter is a <target specification>, which
// gets the value of the parameter when the body ends:
//
// - A dynamic parameter ("?"). The Result has the values, because a "?" of vsql
//   is not a variable (see output_result).
// - A parameter of the procedure that has the CALL (see call_from).
//
// vsql does not support named arguments (T521).

// A CallStatement is CALL <routine invocation>.
struct CallStatement {
	name Identifier
	args []ValueExpression
	// dynamic_parameters has the index of the argument that contains each
	// dynamic parameter.
	dynamic_parameters []int
}

// A CallParameter is the SQL parameter for a dynamic parameter ("?") of a CALL
// (see PreparedStmt.call_parameters).
//
// ISO/IEC 9075-2:2023, 20.10, <describe statement>, General Rules, 7.e
pub struct CallParameter {
pub:
	mode ParameterMode
	typ  Type
	// position is the ordinal position of the SQL parameter. The first is 1.
	position int
	// The specific name of the procedure.
	specific_catalog string
	specific_schema  string
	specific_name    string
}

// call_parameters returns the SQL parameter for each dynamic parameter of a
// CALL, in order. For all other statements, it is empty.
//
// If the mode of a CallParameter is not input, the Result of the CALL has a
// column with its value. The columns are in the same order.
pub fn (p PreparedStmt) call_parameters() ![]CallParameter {
	if p.dynamic_parameters == 0 || p.stmt !is CallStatement {
		return []CallParameter{}
	}

	stmt := p.stmt as CallStatement
	mut conn := unsafe { p.c }
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}
	procedure := stmt.procedure(mut conn)!
	stmt.check_argument_count(procedure)!

	return stmt.dynamic_parameters.map(CallParameter{
		mode:             procedure.parameters[it].mode
		typ:              procedure.parameters[it].typ
		position:         it + 1
		specific_catalog: procedure.name.catalog_name
		specific_schema:  procedure.name.schema_name
		specific_name:    procedure.specific_name()
	})
}

// ISO/IEC 9075-2:2023, 16.1, <call statement>, Syntax Rules, 1
fn (stmt CallStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// The body of a procedure that is MODIFIES SQL DATA writes.
	conn.open_read_connection()!
	writes := stmt.modifies_sql_data(mut conn)
	if writes {
		conn.release_read_connection()
		conn.open_write_connection()!
	}
	defer {
		if writes {
			conn.release_write_connection()
		} else {
			conn.release_read_connection()
		}
	}

	outer_running := conn.kept_plan_scope()
	defer {
		conn.end_kept_plan_scope(outer_running)
	}

	procedure := stmt.procedure(mut conn)!
	stmt.check_argument_count(procedure)!
	for i, param in procedure.parameters {
		if param.mode != .input && !is_dynamic_parameter(stmt.args[i]) {
			return sqlstate_42601('argument ${i + 1} of ${stmt.name} must be a ?, because parameter ${param.name} is ${param.mode}')
		}
	}
	values := stmt.call(mut conn, procedure, params)!

	return output_result(procedure, values, elapsed_parse, t.elapsed())
}

// output_result is the Result of a CALL. If the procedure has OUT or INOUT
// parameters, the Result has one row with their values after the call. The
// columns have the names of the parameters.
fn output_result(procedure SqlProcedure, values []Value, elapsed_parse time.Duration, elapsed_exec time.Duration) Result {
	columns := procedure.output_columns()
	mut rows := []Row{}
	if columns.len > 0 {
		mut data := map[string]Value{}
		for i, param in procedure.parameters {
			if param.mode != .input {
				data[param.name] = values[i]
			}
		}
		rows << new_row(data)
	}

	return Result{
		columns:       columns
		rows:          rows
		msg:           'CALL'
		elapsed_parse: elapsed_parse
		elapsed_exec:  elapsed_exec
	}
}

// output_columns are the columns of the Result of a CALL: the OUT and INOUT
// parameters.
fn (f SqlProcedure) output_columns() []Column {
	return f.parameters.filter(it.mode != .input).map(Column{
		name: Identifier{
			sub_entity_name: it.name
		}
		typ:  it.typ
	})
}

// output_columns are the columns of the Result of the CALL (see
// SqlProcedure.output_columns). The caller must have the read connection open.
fn (stmt CallStatement) output_columns(mut conn Connection) ![]Column {
	return stmt.procedure(mut conn)!.output_columns()
}

// modifies_sql_data is true if the procedure is MODIFIES SQL DATA. It is false
// for a procedure that does not exist, because the CALL then does nothing. The
// caller must have the read connection open.
fn (stmt CallStatement) modifies_sql_data(mut conn Connection) bool {
	procedure := stmt.procedure(mut conn) or { return false }

	return !procedure.reads_only
}

// describe_arguments gives each argument that is a dynamic parameter the type
// of its parameter. For an OUT parameter, it does not have a value to cast to
// that type.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxx
fn (stmt CallStatement) describe_arguments(mut conn Connection, params map[string]Value) ! {
	procedure := stmt.procedure(mut conn)!
	stmt.check_argument_count(procedure)!
	for i, arg in stmt.args {
		if procedure.parameters[i].mode == .output {
			continue
		}
		mut c := Compiler{
			conn:   conn
			params: params
		}
		c.with_type(arg.compile(mut c)!, procedure.parameters[i].typ)
	}
}

// call runs the procedure and returns the values of its parameters after the
// body.
fn (stmt CallStatement) call(mut conn Connection, procedure SqlProcedure, params map[string]Value) ![]Value {
	args := stmt.arguments(mut conn, procedure, params)!

	// The body of the procedure cannot see the parameters of the procedure that
	// has this CALL.
	scopes := conn.keep_scopes(0)
	defer {
		conn.subquery_scopes = scopes
	}

	return procedure.run_body(mut conn, args)!
}

// call_from runs a CALL that is the body of the procedure caller. args are the
// values of the parameters of caller, and it returns their values after the
// CALL.
//
// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, General Rules, 10.b.ii.2.B
fn (stmt CallStatement) call_from(mut conn Connection, caller SqlProcedure, args []Value) ![]Value {
	procedure := stmt.procedure(mut conn)!
	values := stmt.call(mut conn, procedure, map[string]Value{})!

	mut assigned := args.clone()
	for i, param in procedure.parameters {
		if param.mode != .input {
			target := stmt.target(i, caller, param)!
			typ := caller.parameters[target].typ
			assigned[target] = conn.assign_parameter(assignable_value(mut conn, values[i],
				typ)!, typ)!
		}
	}

	return assigned
}

// target is the index of the parameter of caller that gets the value of an OUT
// or INOUT parameter. i is the index of the argument.
//
// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, Syntax Rules, 9.h.iii
fn (stmt CallStatement) target(i int, caller SqlProcedure, param SqlParameterDeclaration) !int {
	name := DerivedColumn{
		expr: stmt.args[i]
	}.column_reference() or {
		return sqlstate_42601('argument ${i + 1} of ${stmt.name} must be a parameter, because parameter ${param.name} is ${param.mode}')
	}

	return caller.target(name)!
}

// assign_parameter returns the value that a parameter of the type gets. A null
// value is of every type.
//
// ISO/IEC 9075-2:2023, 9.2, Store assignment, General Rules, 3
fn (mut conn Connection) assign_parameter(value Value, typ Type) !Value {
	if value.is_null {
		return Value{
			typ:     typ
			is_null: true
		}
	}

	return conn.store_assignment(value, typ)!
}

// check_call checks a CALL that is the body of the procedure caller, without
// running it. The called procedure must exist, and vsql must be able to assign
// the arguments to its parameters, and its output to the targets. usage gets the
// objects that the CALL uses, unless it is nil (see ViewUsage). A procedure
// cannot call itself, because the called procedure must exist first.
fn (stmt CallStatement) check_call(mut conn Connection, caller SqlProcedure, usage &ViewUsage) ! {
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

	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 23.d
	if caller.reads_only && !procedure.reads_only {
		return sqlstate_42601('a READS SQL DATA procedure cannot call ${stmt.name}, which is MODIFIES SQL DATA')
	}

	stmt.check_argument_count(procedure)!
	for i, arg in stmt.args {
		param := procedure.parameters[i]
		if param.mode != .input {
			target := stmt.target(i, caller, param)!
			conn.check_body_assignment(param.typ, caller.parameters[target].typ)!
		}
		if param.mode != .output {
			mut c := Compiler{
				conn:   conn
				params: map[string]Value{}
			}
			compiled := arg.compile(mut c)!
			conn.check_body_assignment(compiled.typ, param.typ)!
		}
	}
}

fn (stmt CallStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CALL')
}

// procedure finds the procedure of the call.
//
// ISO/IEC 9075-2:2023, 16.1, <call statement>, Syntax Rules, 2 and 3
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
// of them to the type of its parameter. An OUT parameter is a null value until
// the body gives it a value.
fn (stmt CallStatement) arguments(mut conn Connection, procedure SqlProcedure, params map[string]Value) ![]Value {
	parameters := procedure.parameters
	stmt.check_argument_count(procedure)!

	mut args := []Value{}
	for i, arg in stmt.args {
		// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, General Rules, 4.c.ii.1
		if parameters[i].mode == .output {
			args << Value{
				typ:     parameters[i].typ
				is_null: true
			}
			continue
		}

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
		//
		// A dynamic parameter that vsql did not describe has no declared type to
		// compare (see describe_arguments), so the value is assigned to the
		// parameter.
		assignable := if compiled.parameter == '' {
			assignable_value(mut conn, value, parameters[i].typ)!
		} else {
			value
		}
		args << conn.assign_parameter(assignable, parameters[i].typ)!
	}

	return args
}

// call_statement is a <call statement>, which is flagged with T321 (T321-04).
fn (mut p Parser) call_statement() !Stmt {
	p.expect(token_call)!
	p.flag('T321')
	name := new_function_identifier(p.routine_name()!)!
	p.expect(token_operator_left_paren)!
	mut args := []ValueExpression{}
	mut dynamic_parameters := []int{}
	if !p.accept(token_operator_right_paren) {
		for {
			first := p.pos
			args << p.value_expression()!
			for i in first .. p.pos {
				if p.tokens[i].token == token_operator_question_mark {
					dynamic_parameters << args.len - 1
				}
			}
			if !p.accept(token_operator_comma) {
				break
			}
		}
		p.expect(token_operator_right_paren)!
	}
	if any_dynamic_parameter(args) {
		p.flag('B033')
	}

	return Stmt(CallStatement{
		name:               name
		args:               args
		dynamic_parameters: dynamic_parameters
	})
}
