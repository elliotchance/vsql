module main

import vsql

// ISO/IEC 9075-3:2003, 6.19, ExecDirect
//
// Execute a statement directly.
//
// An SQL-transaction is started if one isn't active, and it must be ended with
// EndTran (see 4.1, "Introduction to SQL/CLI").
//
// The rows of the cursor of a positioned DELETE or UPDATE were copied when it was
// opened, so its fetched row isn't changed (General Rules 12.b.iii.1.C and
// 12.b.iii.2.C, which are implementation-defined).
//
// The data type of each dynamic parameter is determined when the statement is
// prepared, and one that can't be determined is a syntax error (General Rules
// 7.c and 8, see vsql.PreparedStmt.dynamic_parameter_type). There are no
// user-defined types, so there's no transform group (General Rules 9), and no
// <call statement> (General Rules 12.b.iv), which is #733.

@[export: 'SQLExecDirect']
fn sql_exec_direct(statement_handle SQLInteger, statement_text &char, text_length SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.i
	stmt.invoke(false) or { return stmt.diag.error(err) }
	stmt.diag.is_execute = true

	return exec_direct(mut stmt, statement_text, text_length) or { stmt.diag.error(err) }
}

fn exec_direct(mut stmt Stmt, statement_text &char, text_length SQLInteger) !i16 {
	p := preparable_statement(mut stmt, statement_text, text_length)!

	// - 6, 7, 11. P is prepared, which raises a syntax error or an invalid
	// cursor name.
	mut prepared := prepare_statement(mut stmt, p)!

	// - 10. Any prepared statement, cursor and select source associated with S
	// are destroyed.
	stmt.prepared = none
	stmt.destroy_cursor()

	// - 12. P is executed.
	return execute_statement(mut stmt, mut prepared)
}

// exec_direct_text implicitly invokes ExecDirect, for a catalog routine.
fn exec_direct_text(mut stmt Stmt, text string) !i16 {
	return exec_direct(mut stmt, &char(text.str), SQLInteger(text.len))
}

// implicit_first_row is the first row of a query that's executed by an implicit
// ExecDirect for a CLI routine of the connection dh (as the values of its
// columns), or no values if it has no rows. The statement handle that's
// allocated for it is freed with its cursor, and an SQL-transaction that was
// started for it is committed if AUTOCOMMIT is on, the same as FreeHandle.
// Otherwise the cursor would still be open after the routine returns, and as a
// holdable cursor it would stop the next SQL-transaction from having another
// isolation level (#1851).
fn implicit_first_row(mut diag Diagnostics, dh i64, text string) ![]vsql.Value {
	sh := new_stmt(dh)
	mut stmt := stmts[sh] or { return cli_error('HY000', 'statement handle not allocated') }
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
	// - 2. If an open cursor is associated with S, then an exception condition
	// is raised: invalid cursor state.
	if stmt.cursor != none {
		return cli_error('24000', 'invalid cursor state')
	}

	if statement_text == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	// - 4, 5. If L is zero, then an exception condition is raised: CLI-specific
	// condition — invalid string length or buffer length.
	p := input_string(statement_text, i64(text_length))!
	if p.len == 0 {
		return cli_error('HY090', 'invalid string length or buffer length')
	}

	// - 7. If P contains a <simple comment>, then an exception condition is
	// raised: syntax error or access rule violation. The other statements that
	// aren't allowed are checked by prepare_statement.
	if contains_simple_comment(p) {
		return cli_error('42000', 'syntax error or access rule violation: -- comments are not allowed')
	}

	return p
}

// prepare_statement prepares the text of a statement for ExecDirect or Prepare,
// and sets the DYNAMIC_FUNCTION and DYNAMIC_FUNCTION_CODE that identify it.
// It's only parsed, the names that it uses are resolved by Prepare (or when
// it's executed).
fn prepare_statement(mut stmt Stmt, p string) !&vsql.PreparedStmt {
	mut conn := stmt_connection(stmt)!
	prepared := &vsql.PreparedStmt{
		...conn.parse(p)!
	}
	stmt.diag.dynamic_function, stmt.diag.dynamic_function_code = prepared.command_function()

	// A positioned DELETE or UPDATE is a <preparable dynamic delete statement:
	// positioned> (or update), because the cursor is a dynamic cursor (of
	// another statement), which must exist.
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

	// - 7. If P is a <start transaction statement>, a <commit statement> or a
	// <rollback statement>, then an exception condition is raised: syntax
	// error or access rule violation. A ROLLBACK TO SAVEPOINT is a <rollback
	// statement> too, it's done by EndTran with SAVEPOINT NAME ROLLBACK and the
	// savepoint in the SAVEPOINT NAME attribute of the connection.
	if prepared.rollback_savepoint() != '' {
		return cli_error('42000', 'syntax error or access rule violation: rollback to savepoint can only be done with SQLEndTran (SQL_SAVEPOINT_NAME_ROLLBACK) and SQL_ATTR_SAVEPOINT_NAME')
	}
	if stmt.diag.dynamic_function in ['START TRANSACTION', 'COMMIT WORK', 'ROLLBACK WORK'] {
		return cli_error('42000', 'syntax error or access rule violation: ${stmt.diag.dynamic_function.to_lower()} can only be done with SQLStartTran or SQLEndTran')
	}

	// - 7.a. If P doesn't conform to a <preparable statement>, then an
	// exception condition is raised: syntax error or access rule violation
	// (see ISO/IEC 9075-2:2023, 20.7, <prepare statement>, Format). A cursor
	// is opened by executing a query, and a connection is made by SQLConnect.
	if stmt.diag.dynamic_function in ['DECLARE CURSOR', 'OPEN', 'FETCH', 'CLOSE CURSOR', 'CONNECT',
		'SET CONNECTION', 'DISCONNECT'] {
		return cli_error('42000', 'syntax error or access rule violation: ${stmt.diag.dynamic_function.to_lower()} is not a preparable statement')
	}

	return prepared
}

// execute_statement executes a prepared statement (for ExecDirect or
// Execute) with the values of its dynamic parameters (see 5.6, "Implicit
// EXECUTE USING and OPEN USING clauses"). If any of them are deferred, the
// first one becomes the deferred parameter number, and the statement isn't
// executed until their values are provided by ParamData and PutData (ISO/IEC
// 9075-3:2003, 5.6, Implicit EXECUTE USING and OPEN USING clauses, General
// Rules, 4.q).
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
	// cursor is always a copy of the result (General Rules, 8.e.i), so it can't
	// be SENSITIVE: cursor sensitivity exception — request rejected. It's
	// always INSENSITIVE, which can be guaranteed (General Rules, 9).
	if stmt.diag.dynamic_function == 'SELECT CURSOR' && stmt.cursor_sensitivity == sql_sensitive {
		return cli_error('36001', 'cursor sensitivity exception — request rejected')
	}

	// An SQL-transaction that StartTran started for the SQL-environment is
	// started in the first connection that executes a statement. It's active,
	// so it can't be changed by a <set transaction statement>.
	//
	// ISO/IEC 9075-3:2003, 6.61, StartTran, General Rules, 10
	// ISO/IEC 9075-2:2023, 17.2, <set transaction statement>, General Rules, 1.a.i
	set_branch(mut conn, stmt.dbc)
	if stmt.diag.dynamic_function == 'SET TRANSACTION' && !conn.in_transaction()
		&& start_tran_pending(handle_env(sql_handle_stmt, stmt.handle)) {
		return cli_error('25001', 'active SQL-transaction')
	}
	join_start_tran(mut conn, stmt.dbc)!

	// A <set transaction statement> doesn't initiate an SQL-transaction, it sets
	// the characteristics of the next one, which is started here. A branch of
	// an SQL-transaction that's active on another connection has its
	// characteristics (see set_branch), and isn't committed by AUTOCOMMIT, since
	// it's part of a longer SQL-transaction.
	//
	// ISO/IEC 9075-2:2023, 17.2, <set transaction statement>, General Rules, 1.a.i and 7
	if !conn.in_transaction() && stmt.diag.dynamic_function != 'SET TRANSACTION' {
		is_branch := active_branches(stmt.dbc).len > 0
		characteristics := conn.next_transaction_characteristics()
		conn.set_branch_of(conn)
		db_query(mut conn, 'START TRANSACTION ${characteristics}')!
		mut dbc := dbcs[stmt.dbc] or { return cli_error('08003', 'connection does not exist') }
		dbc.autocommit_transaction = dbc.autocommit && !is_branch
		dbc.rolled_back = none
	}
	// ISO/IEC 9075-3:2003, 5.4, Implicit cursor, General Rules, 2 and 7:
	// the cursor of a query is also a cursor of the connection, with the
	// cursor name of S (which is generated if it doesn't have one), so that it
	// can be the cursor of a positioned DELETE or UPDATE. It's WITH HOLD if
	// CURSOR HOLDABLE is HOLDABLE (General Rules, 6). It can always be
	// scrolled, but FetchScroll checks CURSOR SCROLLABLE (General Rules, 4).
	// The dynamic parameters are replaced by their values (General Rules, 3
	// and 8.a.i), but the datetime value functions aren't evaluated at the
	// same instant (General Rules, 8.a.iii), which is #742.
	is_select := stmt.diag.dynamic_function == 'SELECT CURSOR'
	name := if is_select { normalize_cursor_name(stmt.get_cursor_name()) } else { '' }
	// A cursor that was closed (by CloseCursor, for example) is still declared,
	// and is replaced by the cursor that's opened.
	if is_select {
		stmt.remove_dynamic_cursor()
	}
	conn.clear_warnings()
	was_active := conn.in_transaction()
	result := query_statement(mut prepared, name, stmt.cursor_holdable == sql_holdable,
		params) or {
		stmt.diag.statement_warnings(conn, true)
		// An error that is a transaction rollback (such as a serialization
		// failure) also ends the SQL-transaction, including its other branches.
		if !conn.in_transaction() {
			stmt.diag.transactions_rolled_back++
			if was_active {
				rollback_branches(mut stmt.diag, stmt.dbc, err)
			}
		}
		autocommit(mut stmt.diag, stmt.dbc, false) or {}
		// ISO/IEC 9075-3:2003, 6.19, ExecDirect, General Rules, 13 to 15 (and
		// 6.20, Execute, General Rules, 6 to 8): a statement that fails has no
		// rows, and doesn't become the executed statement.
		stmt.row_count = 0
		return err
	}
	stmt.diag.statement_warnings(conn, false)
	stmt.executed = true

	// - 13, 14. The ROW_COUNT becomes the row count associated with S.
	stmt.row_count = row_count_of(result, stmt.diag.dynamic_function)
	stmt.diag.row_count = stmt.row_count

	// - 12.a. A <dynamic select statement> opens a cursor (see 5.4, "Implicit
	// cursor"). A statement that doesn't return rows has a msg instead. Either
	// way, the IRD describes its result columns (see 5.5, "Implicit DESCRIBE
	// USING clause").
	stmt.is_query = result.msg == ''
	if stmt.is_query {
		stmt.open_cursor(result)
		stmt.dynamic_cursor = name
		stmt.has_cursor = is_select
	}
	describe(stmt, mut conn, result.columns)
	autocommit(mut stmt.diag, stmt.dbc, true)!

	return stmt.diag.result()
}

// query_statement executes a statement, and opens a cursor of the connection
// with the name if it's a query (name isn't empty).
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
	dbc := dbcs[stmt.dbc] or { return cli_error('08003', 'connection does not exist') }

	return dbc.conn or { return cli_error('08003', 'connection does not exist') }
}

// contains_simple_comment is true if text contains a <simple comment> ("--"
// until the end of the line) outside of a literal, a delimited identifier or a
// <bracketed comment> ("/* ... */", which is allowed).
fn contains_simple_comment(text string) bool {
	mut i := 0
	for i < text.len {
		if text[i] == `'` || text[i] == `"` {
			// A quote inside a literal (or identifier) is doubled, which is the
			// same as the literal ending and another one starting.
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
