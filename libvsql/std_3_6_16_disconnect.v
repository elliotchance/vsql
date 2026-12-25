module libvsql

// ISO/IEC 9075-3:2003, 6.16, Disconnect
//
// This file contains Disconnect, which closes an established connection.

@[export: 'SQLDisconnect']
fn sql_disconnect(connection_handle SQLInteger) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	h := i64(connection_handle)
	// ISO/IEC 9075-3:2003, 6.16, Disconnect, General Rules, 1
	mut dbc := cli_dbcs[h] or { return sql_invalid_handle }
	dbc.diag.clear()

	return disconnect(mut dbc, h) or { dbc.diag.error(err) }
}

fn disconnect(mut dbc Dbc, h i64) !i16 {
	// ISO/IEC 9075-3:2003, 6.16, Disconnect, General Rules, 2: the
	// connection must be an established connection.
	mut conn := dbc.conn or { return cli_error('08003', 'connection does not exist') }

	// An SQL-transaction that is only active because of an open cursor is
	// committed when AUTOCOMMIT is on (see autocommit.v).
	if dbc.autocommit_transaction && conn.in_transaction() {
		close_cursors(h, false)
		autocommit(mut dbc.diag, h, true)!
	}

	// ISO/IEC 9075-3:2003, 6.16, Disconnect, General Rules, 3 and 4: there
	// cannot be an active SQL-transaction, which is a different error (4.a) if
	// a statement also has a deferred parameter number. Without an active
	// SQL-transaction, a deferred parameter does not stop the free of the
	// statement.
	if conn.in_transaction() {
		for _, stmt in cli_stmts {
			if stmt.dbc == h {
				stmt.check_deferred()!
			}
		}

		return cli_error('25001', 'active SQL-transaction')
	}

	// ISO/IEC 9075-3:2003, 6.16, Disconnect, General Rules, 5 and 6: Disconnect
	// frees all of the allocated SQL-statements and CLI descriptor areas.
	mut statements := []i64{}
	for sh, stmt in cli_stmts {
		if stmt.dbc == h {
			statements << sh
		}
	}
	for sh in statements {
		free_stmt(sh)
	}
	mut descriptors := []i64{}
	for dh, desc in cli_descs {
		if desc.dbc == h {
			descriptors << dh
		}
	}
	for dh in descriptors {
		free_desc(dh)
	}

	// ISO/IEC 9075-3:2003, 6.16, Disconnect, General Rules, 8
	db_close(mut conn)
	dbc.conn = none
	dbc.rolled_back = none
	dbc.is_default = false
	extension_cursors.delete(h)

	// ISO/IEC 9075-3:2003, 6.16, Disconnect, General Rules, 7 and 10: if it was
	// the current SQL-connection, there is no current SQL-connection after it.
	if current_connection(dbc.env) == h {
		set_current_connection(dbc.env, 0)
	}

	return sql_success
}
