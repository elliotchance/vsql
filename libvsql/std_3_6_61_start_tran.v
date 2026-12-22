module libvsql

import vsql

// ISO/IEC 9075-3:2003, 6.61, StartTran
//
// This file contains StartTran, which starts an SQL-transaction and sets its
// access mode and isolation level.
//
// READ WRITE with READ UNCOMMITTED is 42601, as it is for START TRANSACTION
// (ISO/IEC 9075-2:2023, 17.3, Syntax Rules, 4).
//
// For an SQL-environment, L1 is only its active SQL-connections (General Rules,
// 3.d.ii.3). These are the connections that executed a statement in the current
// SQL-transaction (ISO/IEC 9075-2:2023, 4.44, SQL-connections). Each of them
// has an active SQL-transaction, which is an exception condition (General
// Rules, 4). Thus, when StartTran succeeds, L1 is empty, and TXN starts without
// an SQL-connection (General Rules, 10).
//
// TXN starts in the first connection that executes a statement (see
// run_statement). After that, a change to a different connection is 0A001, the
// same as for all other SQL-transactions (see 5.3, "Implicit set connection").
// Before that, you can use any of its connections. TXN is the active
// SQL-transaction of the SQL-environment (4.1, Introduction to SQL/CLI), so a
// statement does not start a different SQL-transaction.
//
// None of the connections is active, so L1 is also empty for a later StartTran,
// for the SQL-environment or for one of its connections (General Rules,
// 3.c.ii.4). Thus, General Rules 4 does not raise an exception, and TXN is a
// new SQL-transaction (General Rules, 7). An SQL-agent has one current
// SQL-transaction. Thus, TXN replaces the SQL-transaction that did not start in
// a connection yet, which had no effects.
//
// For a connection, TXN is started in its SQL-connection straight away, since
// that is the only one it can be in.
//
// StartTran does not have a DIAGNOSTICS SIZE, so a SET TRANSACTION before it
// still sets the DIAGNOSTICS SIZE of TXN (but not its access mode or isolation
// level). That is how a <start transaction statement> in an SQL-client module
// is
// done, since it effectively executes a SET TRANSACTION first (ISO/IEC
// 9075-2:2023, 17.1, <start transaction statement>, General Rules, 4).

// Codes from Table 36, "Values for TRANSACTION ACCESS MODE with StartTran".
const sql_transaction_read_only = 0x00000001
const sql_transaction_read_write = 0x00000002

// Codes from Table 35, "Values for TRANSACTION ISOLATION OPTION with GetInfo
// and StartTran".
const sql_transaction_read_uncommitted = 0x00000001
const sql_transaction_read_committed = 0x00000002
const sql_transaction_repeatable_read = 0x00000004
const sql_transaction_serializable = 0x00000008

@[export: 'SQLStartTran']
fn sql_start_tran(handle_type i16, handle SQLInteger, access_mode SQLInteger, isolation_level SQLInteger) i16 {
	entry := enter(handle_type, i64(handle))
	defer {
		entry.leave()
	}
	h := i64(handle)
	mut diag, l1 := transaction_handles(handle_type, h) or { return sql_invalid_handle }
	diag.clear()

	return start_tran(handle_type, h, l1, i64(access_mode), i64(isolation_level)) or {
		diag.error(err)
	}
}

fn start_tran(handle_type i16, h i64, l1 []i64, access_mode i64, isolation_level i64) !i16 {
	// - 3.a.ii, 3.b.ii. A statement or descriptor handle is HY092 (CLI-specific
	//   condition — invalid attribute identifier).
	if handle_type in [sql_handle_stmt, sql_handle_desc] {
		return cli_error('HY092', 'invalid attribute identifier')
	}

	// - 3.c.ii.3. C must have an established SQL-connection (08003, connection
	//   exception — connection does not exist).
	if handle_type == sql_handle_dbc && l1.len == 0 {
		return cli_error('08003', 'connection does not exist')
	}

	// - 4. No SQL-connection in L1 can have an active SQL-transaction (25001,
	//   invalid transaction state — active SQL-transaction).
	for dh in l1 {
		if connection_active(dh) {
			return cli_error('25001', 'active SQL-transaction')
		}
	}

	// - 5, 6. AM must be a code from Table 36, and IL a code from Table 35
	//   (HY092, CLI-specific condition — invalid attribute identifier).
	if access_mode !in [i64(sql_transaction_read_only), sql_transaction_read_write]
		|| isolation_level !in [i64(sql_transaction_read_uncommitted), sql_transaction_read_committed,
			sql_transaction_repeatable_read, sql_transaction_serializable] {
		return cli_error('HY092', 'invalid attribute identifier')
	}

	// - 8, 9. StartTran sets the access mode and isolation level of TXN.
	access := if access_mode == sql_transaction_read_only { 'READ ONLY' } else { 'READ WRITE' }
	level := match isolation_level {
		i64(sql_transaction_read_uncommitted) { 'READ UNCOMMITTED' }
		i64(sql_transaction_read_committed) { 'READ COMMITTED' }
		i64(sql_transaction_repeatable_read) { 'REPEATABLE READ' }
		else { 'SERIALIZABLE' }
	}

	// - 10. TXN starts in each SQL-connection in L1. For an SQL-environment, L1
	//   is empty, so TXN starts in the first connection that executes a
	//   statement. In the two cases, TXN replaces an SQL-transaction that
	//   StartTran started for the SQL-environment, if that SQL-transaction did
	//   not start in a connection yet.
	mut e := cli_envs[handle_env(handle_type, h)] or { return sql_invalid_handle }
	if handle_type == sql_handle_env {
		e.start_tran = '${access}, ISOLATION LEVEL ${level}'
		return sql_success
	}
	mut dbc := cli_dbcs[h] or { return sql_invalid_handle }
	mut conn := dbc.conn or { return cli_error('08003', 'connection does not exist') }
	implicit_set_connection(h)
	// The SQL-transaction is already active when it has a branch on another
	// connection, so this is 25001 (see set_branch).
	set_branch(mut conn, h)
	db_query(mut conn, 'START TRANSACTION ${access}, ISOLATION LEVEL ${level}${diagnostics_size(conn)}')!
	e.start_tran = ''
	dbc.autocommit_transaction = false
	dbc.rolled_back = none

	return sql_success
}

// start_tran_pending is true if StartTran started an SQL-transaction for an
// SQL-environment, and that SQL-transaction did not start in one of its
// connections yet.
fn start_tran_pending(env i64) bool {
	return (cli_envs[env] or { return false }).start_tran != ''
}

// join_start_tran starts the SQL-transaction that StartTran started for the
// SQL-environment of a connection in that connection (General Rules, 10),
// when it does not have an active SQL-transaction.
fn join_start_tran(mut conn vsql.Connection, dh i64) ! {
	mut dbc := cli_dbcs[dh] or { return }
	mut e := cli_envs[dbc.env] or { return }
	if e.start_tran == '' || conn.in_transaction() {
		return
	}

	db_query(mut conn, 'START TRANSACTION ${e.start_tran}${diagnostics_size(conn)}')!
	e.start_tran = ''
	dbc.autocommit_transaction = false
	dbc.rolled_back = none
}

// diagnostics_size is the DIAGNOSTICS SIZE that a SET TRANSACTION before
// StartTran set for the next SQL-transaction of a connection, if there was one.
fn diagnostics_size(conn vsql.Connection) string {
	size := conn.next_diagnostics_size()
	return if size > 0 { ', DIAGNOSTICS SIZE ${size}' } else { '' }
}
