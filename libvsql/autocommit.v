module libvsql

// AUTOCOMMIT is an implementation-defined connection attribute (it has the
// same code and values as in ODBC). The standard does not have it: the first
// statement starts an SQL-transaction, which continues until EndTran.
//
// When AUTOCOMMIT is on, libvsql commits an SQL-transaction that a statement
// started when the statement is complete and no cursor of the connection is
// open. Thus, libvsql commits a query when its cursor closes. libvsql does not
// commit an SQL-transaction that StartTran started, so it continues until
// EndTran.

const sql_attr_autocommit = 102
const sql_autocommit_off = 0
const sql_autocommit_on = 1

// autocommit ends the SQL-transaction of a connection if a statement started
// it while AUTOCOMMIT was on, and no cursor of the connection is open.
fn autocommit(mut diag Diagnostics, dh i64, is_commit bool) ! {
	mut dbc := cli_dbcs[dh] or { return }
	mut conn := dbc.conn or { return }
	if !dbc.autocommit_transaction || !conn.in_transaction() {
		return
	}
	for _, stmt in cli_stmts {
		if stmt.dbc == dh && stmt.cursor != none {
			return
		}
	}

	dbc.autocommit_transaction = false
	end_transaction(mut diag, mut conn, dh, is_commit, false)!
}

// set_autocommit sets the AUTOCOMMIT attribute. When it sets AUTOCOMMIT to on,
// it commits the SQL-transaction, if there is one, the same as in ODBC.
fn set_autocommit(mut dbc Dbc, h i64, value voidptr) ! {
	v := read_integer(value)!
	if v !in [sql_autocommit_off, sql_autocommit_on] {
		return cli_error('HY024', 'invalid attribute value')
	}

	on := v == sql_autocommit_on
	if on && !dbc.autocommit {
		if mut conn := dbc.conn {
			if conn.in_transaction() {
				close_cursors(h, true)
				end_transaction(mut dbc.diag, mut conn, h, true, false)!
			}
		}
	}
	dbc.autocommit = on
	dbc.autocommit_transaction = false
}
