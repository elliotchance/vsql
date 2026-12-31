module libvsql

import vsql

// ISO/IEC 9075-3:2003, 6.19, ExecDirect
//
// This file contains ExecDirect, which prepares and executes a statement in one
// call.
//
// If no SQL-transaction is active, ExecDirect starts one. EndTran must end it
// (see 4.1, "Introduction to SQL/CLI").
//
// When a cursor opens, vsql copies its rows. Thus, a positioned DELETE or
// UPDATE does not change the fetched row of the cursor (General Rules
// 12.b.iii.1.C and 12.b.iii.2.C, which are implementation-defined).
//
// vsql finds the data type of each dynamic parameter when it prepares the
// statement. If it cannot find the data type, it is a syntax error (General
// Rules 7.c and 8, see vsql.PreparedStmt.dynamic_parameter_type). A distinct
// type has the type code of its source type, so there is no transform group
// (General Rules 9). There is no <call statement> (General Rules 12.b.iv), which
// is #733.

@[export: 'SQLExecDirect']
fn sql_exec_direct(statement_handle SQLInteger, statement_text &char, text_length SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.i
	stmt.invoke(false) or { return stmt.diag.error(err) }
	stmt.diag.is_execute = true

	return exec_direct(mut stmt, statement_text, text_length) or { stmt.diag.error(err) }
}

fn exec_direct(mut stmt Stmt, statement_text &char, text_length SQLInteger) !i16 {
	p := preparable_statement(mut stmt, statement_text, text_length)!

	// - 6, 7, 11. Prepare P. This can give a syntax error or an invalid cursor
	// name.
	mut prepared := prepare_statement(mut stmt, p)!

	// - 10. Remove the prepared statement, the cursor and the select source of
	// S, if there are any.
	stmt.prepared = none
	stmt.destroy_cursor()

	// - 12. Execute P.
	return execute_statement(mut stmt, mut prepared)
}

// exec_direct_text calls ExecDirect for a catalog routine (an implicit
// ExecDirect).
fn exec_direct_text(mut stmt Stmt, text string) !i16 {
	return exec_direct(mut stmt, &char(text.str), SQLInteger(text.len))
}

// implicit_first_row runs a query with an implicit ExecDirect, for a CLI
// routine of the connection dh. It returns the values of the columns of the
// first row, or no values if there are no rows.
//
// It frees the statement handle and its cursor. If AUTOCOMMIT is on, it
// commits the SQL-transaction that the query started, as FreeHandle does. If
// not, the cursor stays open after the routine returns. A holdable cursor that
// is open prevents a different isolation level for the next SQL-transaction
// (#1851).
fn implicit_first_row(mut diag Diagnostics, dh i64, text string) ![]vsql.Value {
	sh := new_stmt(dh)
	mut stmt := cli_stmts[sh] or { return cli_error('HY000', 'statement handle not allocated') }
	values := implicit_values(mut stmt, text) or {
		stmt.destroy_cursor()
		free_stmt(sh)
		return err
	}
	stmt.destroy_cursor()
	free_stmt(sh)
	autocommit(mut diag, dh, true)!

	return values
}

fn implicit_values(mut stmt Stmt, text string) ![]vsql.Value {
	exec_direct_text(mut stmt, text)!
	cursor := stmt.cursor or { return cli_error('HY000', 'no value') }
	if stmt.rows.len == 0 {
		return []
	}

	return cursor.columns.map(stmt.rows[0].get_column(it)!)
}

// preparable_statement is the text of a statement for ExecDirect or Prepare
// (see 6.19, "ExecDirect", General Rules 2 to 5 and 7).
fn preparable_statement(mut stmt Stmt, statement_text &char, text_length SQLInteger) !string {
	// - 2. S must not have an open cursor (24000, invalid cursor state).
	if stmt.cursor != none {
		return cli_error('24000', 'invalid cursor state')
	}

	if statement_text == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	// - 4, 5. The length of the text must not be zero (HY090, CLI-specific
	// condition — invalid string length or buffer length).
	p := input_string(statement_text, i64(text_length))!
	if p.len == 0 {
		return cli_error('HY090', 'invalid string length or buffer length')
	}

	// - 7. P must not have a <simple comment> (42000, syntax error or access
	// rule violation). prepare_statement checks for the other statements that
	// are not permitted.
	if contains_simple_comment(p) {
		return cli_error('42000', 'syntax error or access rule violation: -- comments are not allowed')
	}

	return p
}

// prepare_statement prepares the text of a statement for ExecDirect or Prepare,
// and sets the DYNAMIC_FUNCTION and DYNAMIC_FUNCTION_CODE that identify it.
// This function only parses the text. Prepare (or the execution) finds the
// objects that the names in the statement refer to.
fn prepare_statement(mut stmt Stmt, p string) !&vsql.PreparedStmt {
	mut conn := stmt_connection(stmt)!
	prepared := &vsql.PreparedStmt{
		...conn.parse(p)!
	}
	stmt.diag.dynamic_function, stmt.diag.dynamic_function_code = prepared.command_function()

	// A positioned DELETE is a
	// <preparable dynamic delete statement: positioned>, and a positioned
	// UPDATE is a <preparable dynamic update statement: positioned>. This is
	// because the cursor is a dynamic cursor of a different statement. That
	// cursor must exist.
	match stmt.diag.dynamic_function_code {
		18 {
			stmt.diag.dynamic_function, stmt.diag.dynamic_function_code = 'PREPARABLE DYNAMIC DELETE CURSOR', 54
			stmt.check_positioned_cursor(prepared.positioned_cursor())!
		}
		81 {
			stmt.diag.dynamic_function, stmt.diag.dynamic_function_code = 'PREPARABLE DYNAMIC UPDATE CURSOR', 55
			stmt.check_positioned_cursor(prepared.positioned_cursor())!
		}
		else {}
	}

	// - 7. P must not be a <start transaction statement>, a
	// <commit statement> or a <rollback statement> (42000, syntax error or
	// access rule violation). A ROLLBACK TO SAVEPOINT is also a
	// <rollback statement>. To do it, use EndTran with SAVEPOINT NAME
	// ROLLBACK, and put the savepoint in the SAVEPOINT NAME attribute of the
	// connection.
	if prepared.rollback_savepoint() != '' {
		return cli_error('42000', 'syntax error or access rule violation: rollback to savepoint can only be done with SQLEndTran (SQL_SAVEPOINT_NAME_ROLLBACK) and SQL_ATTR_SAVEPOINT_NAME')
	}
	if stmt.diag.dynamic_function in ['START TRANSACTION', 'COMMIT WORK', 'ROLLBACK WORK'] {
		return cli_error('42000', 'syntax error or access rule violation: ${stmt.diag.dynamic_function.to_lower()} can only be done with SQLStartTran or SQLEndTran')
	}

	// - 7.a. P must be a <preparable statement> (42000, syntax error or access
	// rule violation). See ISO/IEC 9075-2:2023, 20.7, <prepare statement>,
	// Format. To open a cursor, execute a query. To make a connection, use
	// SQLConnect.
	if stmt.diag.dynamic_function in ['DECLARE CURSOR', 'OPEN', 'FETCH', 'CLOSE CURSOR', 'CONNECT',
		'SET CONNECTION', 'DISCONNECT'] {
		return cli_error('42000', 'syntax error or access rule violation: ${stmt.diag.dynamic_function.to_lower()} is not a preparable statement')
	}

	return prepared
}

// execute_statement executes a prepared statement (for ExecDirect or
// Execute) with the values of its dynamic parameters (see 5.6, "Implicit
// EXECUTE USING and OPEN USING clauses"). If some parameters are deferred, the
// first deferred parameter becomes the deferred parameter number. The
// statement does not run until ParamData and PutData give their values
// (ISO/IEC 9075-3:2003, 5.6, Implicit EXECUTE USING and OPEN USING clauses,
// General Rules, 4.q).
fn execute_statement(mut stmt Stmt, mut prepared &vsql.PreparedStmt) !i16 {
	params, deferred := parameter_values(mut stmt, prepared)!
	if deferred.len > 0 {
		stmt.deferred_parameters = deferred
		stmt.deferred_params = params.clone()
		stmt.deferred_stmt = prepared
		stmt.deferred_value = none
		stmt.deferred_data_pointer = false
		return sql_need_data
	}

	return run_statement(mut stmt, mut prepared, params)
}

// run_statement executes a statement with all of its parameter values.
fn run_statement(mut stmt Stmt, mut prepared &vsql.PreparedStmt, params map[string]vsql.Value) !i16 {
	mut conn := stmt_connection(stmt)!
	conn.clear_warnings()

	// ISO/IEC 9075-3:2003, 5.4, Implicit cursor, General Rules, 10: a
	// cursor is always a copy of the result (General Rules, 8.e.i). Thus, it
	// cannot be SENSITIVE (36001, cursor sensitivity exception — request
	// rejected). It is always INSENSITIVE, which vsql can guarantee (General
	// Rules, 9).
	if stmt.diag.dynamic_function == 'SELECT CURSOR' && stmt.cursor_sensitivity == sql_sensitive {
		return cli_error('36001', 'cursor sensitivity exception — request rejected')
	}

	// StartTran starts an SQL-transaction for the SQL-environment. That
	// SQL-transaction starts on the first connection that executes a
	// statement. It is active, so a <set transaction statement> cannot change
	// it.
	//
	// ISO/IEC 9075-3:2003, 6.61, StartTran, General Rules, 10
	// ISO/IEC 9075-2:2023, 17.2, <set transaction statement>, General Rules, 1.a.i
	set_branch(mut conn, stmt.dbc)
	if stmt.diag.dynamic_function == 'SET TRANSACTION' && !conn.in_transaction()
		&& start_tran_pending(handle_env(sql_handle_stmt, stmt.handle)) {
		return cli_error('25001', 'active SQL-transaction')
	}
	join_start_tran(mut conn, stmt.dbc)!

	// Only a transaction-initiating statement starts an SQL-transaction. For
	// example, a <set schema statement> does not. A <set transaction statement>
	// sets the characteristics of the next SQL-transaction, which starts here. A
	// branch of an SQL-transaction that is active on a different connection
	// has the characteristics of that SQL-transaction (see set_branch).
	// AUTOCOMMIT does not commit a branch, because it is a part of a longer
	// SQL-transaction.
	//
	// ISO/IEC 9075-2:2023, 4.41.4, SQL-statements and transaction states
	// ISO/IEC 9075-2:2023, 17.2, <set transaction statement>, General Rules, 1.a.i and 7
	if !conn.in_transaction() && prepared.is_transaction_initiating() {
		is_branch := active_branches(stmt.dbc).len > 0
		characteristics := conn.next_transaction_characteristics()
		conn.set_branch_of(conn)
		db_query(mut conn, 'START TRANSACTION ${characteristics}')!
		mut dbc := cli_dbcs[stmt.dbc] or { return cli_error('08003', 'connection does not exist') }
		dbc.autocommit_transaction = dbc.autocommit && !is_branch
		dbc.rolled_back = none
	}
	// ISO/IEC 9075-3:2003, 5.4, Implicit cursor, General Rules, 2 and 7:
	// the cursor of a query is also a cursor of the connection. It has the
	// cursor name of S (vsql makes a name if S does not have one). Thus, a
	// positioned DELETE or UPDATE can use the cursor. The cursor is WITH HOLD
	// if CURSOR HOLDABLE is HOLDABLE (General Rules, 6). The cursor can
	// always scroll, but FetchScroll checks CURSOR SCROLLABLE (General Rules,
	// 4).
	//
	// The values of the dynamic parameters replace them (General Rules, 3 and
	// 8.a.i). But the datetime value functions do not all use the same
	// instant (General Rules, 8.a.iii), which is #742.
	is_select := stmt.diag.dynamic_function == 'SELECT CURSOR'
	name := if is_select { normalize_cursor_name(stmt.get_cursor_name()) } else { '' }
	// A closed cursor (for example, after CloseCursor) is still declared. The
	// new cursor replaces it.
	if is_select {
		stmt.remove_dynamic_cursor()
	}
	conn.clear_warnings()
	was_active := conn.in_transaction()
	result := query_statement(mut prepared, name, stmt.cursor_holdable == sql_holdable,
		params) or {
		stmt.diag.statement_warnings(conn, true)
		// An error that is a transaction rollback (such as a serialization
		// failure) also ends the SQL-transaction and its other branches.
		if was_active && !conn.in_transaction() {
			stmt.diag.transactions_rolled_back++
			rollback_branches(mut stmt.diag, stmt.dbc, err)
		}
		autocommit(mut stmt.diag, stmt.dbc, false) or {}
		// ISO/IEC 9075-3:2003, 6.19, ExecDirect, General Rules, 13 to 15 (and
		// 6.20, Execute, General Rules, 6 to 8): a statement that fails has no
		// rows, and does not become the executed statement.
		stmt.row_count = 0
		return err
	}
	stmt.diag.statement_warnings(conn, false)
	stmt.executed = true
	command, _ := prepared.command_function()
	stmt.is_call = command == 'CALL'
	stmt.output = none
	stmt.fetched_column = 0

	// - 13, 14. S keeps the ROW_COUNT of the statement, for RowCount.
	stmt.row_count = row_count_of(result)
	stmt.diag.row_count = stmt.row_count

	// - 12.a. A <dynamic select statement> opens a cursor (see 5.4, "Implicit
	// cursor"). A statement that does not return rows has a msg instead. In
	// the two cases, the IRD describes its result columns (see 5.5, "Implicit
	// DESCRIBE USING clause").
	stmt.is_query = result.msg == ''
	if stmt.is_query {
		stmt.open_cursor(result)
		stmt.dynamic_cursor = name
		stmt.has_cursor = is_select
	}
	if stmt.is_call {
		// - 12.b.iv. The bound output parameters get their values. If a value
		// cannot go into its bound target, it is an error. AUTOCOMMIT then
		// rolls back the CALL.
		describe(stmt, mut conn, [])
		stmt.output = CallOutput{result, prepared.call_parameters()!}
		call_using(mut stmt) or {
			stmt.executed = false
			stmt.output = none
			stmt.row_count = 0
			autocommit(mut stmt.diag, stmt.dbc, false) or {}
			return err
		}
	} else {
		describe(stmt, mut conn, result.columns)
	}
	autocommit(mut stmt.diag, stmt.dbc, true)!

	return stmt.diag.result()
}

// query_statement executes a statement. If the statement is a query (name is
// not empty), it opens a cursor of the connection with that name.
fn query_statement(mut prepared vsql.PreparedStmt, name string, hold bool, params map[string]vsql.Value) !vsql.Result {
	if name == '' {
		return db_run(mut prepared, params)
	}

	released := release()
	defer {
		reacquire(released)
	}

	return prepared.open_cursor(name, hold, params)
}

// stmt_connection is the established SQL-connection of a statement.
fn stmt_connection(stmt &Stmt) !&vsql.Connection {
	dbc := cli_dbcs[stmt.dbc] or { return cli_error('08003', 'connection does not exist') }

	return dbc.conn or { return cli_error('08003', 'connection does not exist') }
}

// contains_simple_comment is true if text has a <simple comment> ("--" until
// the end of the line) that is not in a literal, a delimited identifier or a
// <bracketed comment>. A <bracketed comment> ("/* ... */") is permitted.
fn contains_simple_comment(text string) bool {
	mut i := 0
	for i < text.len {
		if text[i] == `'` || text[i] == `"` {
			// A quote in a literal (or identifier) is two quotes. This is the
			// same as the end of a literal and the start of a different
			// literal.
			i = (text.index_after(text[i].ascii_str(), i + 1) or { return false }) + 1
		} else if text[i..].starts_with('--') {
			return true
		} else if text[i..].starts_with('/*') {
			i = skip_bracketed_comment(text, i)
		} else {
			i++
		}
	}

	return false
}
