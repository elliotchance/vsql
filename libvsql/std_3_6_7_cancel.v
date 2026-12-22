module libvsql

// ISO/IEC 9075-3:2003, 6.7, Cancel
//
// This file contains Cancel, which cancels a routine that runs on a statement,
// or a statement that waits for its deferred parameters.
//
// Cancel stops a routine that runs on the statement in a different thread
// (- 2.a). It also stops a statement that waits for the values of its deferred
// parameters (- 2.b).

@[export: 'SQLCancel']
fn sql_cancel(statement_handle SQLInteger) i16 {
	// - 2.a. A routine RN runs on S. The SQL-server (vsql) always accepts the
	// request (- 2.a.iv to 2.a.vi). It cancels the SQL-statement that RN
	// executes, if there is one. RN then returns HY008, operation canceled
	// (see Diagnostics.error) (- 2.a.vii). Cancel does not wait for RN. It
	// does not change the diagnostics area of S, because RN uses it.
	if cancel_running(i64(statement_handle)) {
		return sql_success
	}

	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.i: the connection of a statement is always established, because
	// Disconnect frees its statements (3.b.i.4). Cancel can also operate on a
	// statement that waits for the values of deferred parameters (3.b.i.6).
	implicit_set_connection(stmt.dbc)

	// ISO/IEC 9075-3:2003, 6.7, Cancel, General Rules, 2.b and 2.c.i: empty
	// the diagnostics area, and remove the deferred parameter number and the
	// statement source, if there are any.
	stmt.diag.clear()
	stmt.cancel_deferred()

	// ISO/IEC 9075-3:2003, 6.7, Cancel, General Rules, 2.c.ii
	return sql_success
}
