module libvsql

// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation
//
// This file contains the checks that each CLI routine does when you invoke it.
//
// Each routine is a C function. Thus, the C compiler checks the number and the
// types of the arguments (Syntax Rules 2 to 4). The routine returns its return
// code (General Rules 4.a).
//
// Each routine first finds its handle. If the handle is not allocated, the
// routine returns SQL_INVALID_HANDLE without a status record (General Rules
// 3.b.i.1 and 3.b.ii.1). The Diagnostics set the return code and the status
// records for each condition (General Rules 5 and 6). An SQL-statement that
// fails has no effect, also in an SQL-transaction (General Rules 5.c.i).

// invoke applies General Rule 3.b.i to a routine with a statement handle (not
// Error). The SQL-connection of the statement must exist, and it becomes the
// current SQL-connection. If deferred is false, the statement must not wait
// for the values of deferred parameters. Only Cancel, ParamData and PutData
// can operate on a statement that waits for them.
fn (stmt &Stmt) invoke(deferred bool) ! {
	// - 3.b.i.4. The connection must have an established SQL-connection
	// (08003, connection exception — connection does not exist).
	dbc := cli_dbcs[stmt.dbc] or { return cli_error('08003', 'connection does not exist') }
	if dbc.conn == none {
		return cli_error('08003', 'connection does not exist')
	}

	// - 3.b.i.5. The SQL-connection becomes the current SQL-connection (see
	// implicit_set_connection).
	implicit_set_connection(stmt.dbc)

	// - 3.b.i.6. Only Cancel, ParamData and PutData can operate on a
	// statement that has a deferred parameter number (HY010, CLI-specific
	// condition — function sequence error).
	if !deferred {
		stmt.check_deferred()!
	}
}

// invoke applies General Rule 3.b.ii to a routine with a descriptor handle (not
// CopyDesc).
fn (desc &Desc) invoke() ! {
	// - 3.b.ii.4. The connection must have an established SQL-connection
	// (08003, connection exception — connection does not exist).
	dbc := cli_dbcs[desc.dbc] or { return cli_error('08003', 'connection does not exist') }
	if dbc.conn == none {
		return cli_error('08003', 'connection does not exist')
	}

	// - 3.b.ii.5. The SQL-connection becomes the current SQL-connection (see
	// implicit_set_connection).
	implicit_set_connection(desc.dbc)
}
