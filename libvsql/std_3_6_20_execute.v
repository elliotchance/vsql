module libvsql

// ISO/IEC 9075-3:2003, 6.20, Execute
//
// This file contains Execute, which executes a prepared statement.

@[export: 'SQLExecute']
fn sql_execute(statement_handle SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()
	stmt.diag.is_execute = true

	return execute(mut stmt) or { stmt.diag.error(err) }
}

fn execute(mut stmt Stmt) !i16 {
	stmt.invoke(false)!

	// ISO/IEC 9075-3:2003, 6.20, Execute, General Rules, 1 and 2: there must
	// be a prepared statement.
	mut prepared := stmt.prepared or { return cli_error('HY010', 'function sequence error') }
	stmt.diag.dynamic_function = stmt.prepared_function
	stmt.diag.dynamic_function_code = stmt.prepared_function_code

	// ISO/IEC 9075-3:2003, 6.20, Execute, General Rules, 3: the statement
	// must not have an open cursor.
	if stmt.cursor != none {
		return cli_error('24000', 'invalid cursor state')
	}

	// ISO/IEC 9075-3:2003, 6.20, Execute, General Rules, 4-8: execute P with
	// the values of its dynamic parameters. P becomes the executed statement
	// only if it is successful. If not, the executed statement (if there is
	// one) does not change.
	return execute_statement(mut stmt, mut prepared)
}
