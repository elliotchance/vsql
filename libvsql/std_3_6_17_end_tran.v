module libvsql

import vsql

// ISO/IEC 9075-3:2003, 6.17, EndTran
//
// This file contains EndTran, which commits or rolls back an SQL-transaction.
//
// Each SQL-connection has its own branch of the SQL-transaction of its
// SQL-environment (ISO/IEC 9075-2:2023, Feature T262). Thus, when EndTran ends
// the transactions of an SQL-environment, it ends the branch of each of its
// connections. L1 is all of the established SQL-connections. For a connection
// that does not have an active SQL-transaction, EndTran only closes its cursors
// (General Rules 3.c.ii.3 and 3.d.ii.3). When EndTran ends the transaction of a
// connection, it ends the SQL-transaction. Thus, L1 also has the other
// connections of its SQL-environment that have an active branch.
//
// Before a commit of more than one branch, EndTran examines the deferred
// constraints of each branch. If one of them is not satisfied, EndTran rolls
// back all of the branches. But a commit of more than one SQL-server is not
// atomic. If the commit of one SQL-server fails after that (which can only be
// because of the SQL-server, such as a disk error), the SQL-servers before it
// stay committed.
//
// EndTran executes a COMMIT or ROLLBACK on each connection, so its General
// Rules apply. They examine the deferred constraints. If a constraint (or a
// different problem) stops the commit, they roll back the SQL-transaction
// (General Rules 12.c and 12.d). There is no encompassing transaction, atomic
// execution context, temporary table, trigger or locator (General Rules 7,
// 12.a, 12.b, 12.d.ii, 12.f, 14.a, 14.d, 15.d and 15.g). COMMIT and ROLLBACK
// destroy all of the savepoints (General Rules 12.e and 14.c).

// Codes from Table 14, "Codes used for transaction termination".
const sql_commit = i16(0)
const sql_rollback = i16(1)
const sql_savepoint_name_rollback = i16(2)
const sql_savepoint_name_release = i16(4)
const sql_commit_and_chain = i16(6)
const sql_rollback_and_chain = i16(7)

@[export: 'SQLEndTran']
fn sql_end_tran(handle_type i16, handle SQLInteger, completion_type i16) i16 {
	entry := enter(handle_type, i64(handle))
	defer {
		entry.leave()
	}
	h := i64(handle)

	// - 3. A statement or descriptor handle is not permitted. The connections
	//   are the established SQL-connection of a connection, or all of them for
	//   an SQL-environment.
	mut diag, l1 := transaction_handles(handle_type, h) or { return sql_invalid_handle }
	diag.clear()

	return end_tran(mut diag, handle_type, l1, completion_type) or { diag.error(err) }
}

fn end_tran(mut diag Diagnostics, handle_type i16, l1 []i64, completion_type i16) !i16 {
	// - 3.a.ii, 3.b.ii. A statement or descriptor handle is HY092 (CLI-specific
	//   condition — invalid attribute identifier).
	if handle_type in [sql_handle_stmt, sql_handle_desc] {
		return cli_error('HY092', 'invalid attribute identifier')
	}

	// - 5. CT must be a code from Table 14 (HY012, CLI-specific condition —
	//   invalid transaction operation code).
	if completion_type !in [sql_commit, sql_rollback, sql_savepoint_name_rollback,
		sql_savepoint_name_release, sql_commit_and_chain, sql_rollback_and_chain] {
		return cli_error('HY012', 'invalid transaction operation code')
	}

	// - 6. If L1 is empty, EndTran does nothing more.
	// L1 has only the active connections (General Rules, 3.d.ii.3). StartTran
	// can start an SQL-transaction for the SQL-environment that is not in one
	// of its connections yet. EndTran does not end that SQL-transaction, and it
	// stays active.
	if l1.len == 0 {
		return sql_success
	}

	// - 13, 15. You can use SAVEPOINT NAME RELEASE and SAVEPOINT NAME ROLLBACK
	//   only with a connection. The SAVEPOINT NAME must be a savepoint of the
	//   current SQL-transaction.
	if completion_type in [sql_savepoint_name_rollback, sql_savepoint_name_release] {
		if handle_type != sql_handle_dbc {
			return sql_invalid_handle
		}
		return end_savepoint(l1[0], completion_type == sql_savepoint_name_rollback)
	}

	// - 9. No statement of the connections can have a deferred parameter number
	//   (HY010, CLI-specific condition — function sequence error).
	mut branches := l1.clone()
	if handle_type == sql_handle_dbc {
		branches << active_branches(l1[0])
	}
	for _, stmt in cli_stmts {
		if stmt.dbc in branches {
			stmt.check_deferred()!
		}
	}

	is_commit := completion_type in [sql_commit, sql_commit_and_chain]
	is_chain := completion_type in [sql_commit_and_chain, sql_rollback_and_chain]

	// A statement that raised an exception condition in class 40 (transaction
	// rollback) rolled back the SQL-transaction before (ISO/IEC 9075-2:2023,
	// 4.43.5, Implicit rollbacks). Thus, a commit of it would commit nothing. A
	// commit does not succeed. It raises the same exception condition, the same
	// as a commit that cannot complete (General Rules, 12.d), and EndTran rolls
	// back all of the other branches. When EndTran ends it (with a commit or a
	// rollback), it forgets the exception condition.
	mut rolled_back := ?CLIError(none)
	for dh in branches {
		mut dbc := cli_dbcs[dh] or { continue }
		if err := dbc.rolled_back {
			if rolled_back == none {
				rolled_back = err
			}
		}
		dbc.rolled_back = none
	}
	if is_commit {
		if err := rolled_back {
			for dh in branches {
				mut conn := (cli_dbcs[dh] or { continue }).conn or { continue }
				close_cursors(dh, false)
				if conn.in_transaction() {
					end_transaction(mut diag, mut conn, dh, false, false) or {}
				}
			}
			return err
		}
	}
	if is_commit && branches.filter(connection_active(it)).len > 1 {
		for dh in branches {
			mut conn := (cli_dbcs[dh] or { continue }).conn or { continue }
			if !conn.in_transaction() {
				continue
			}
			db_query(mut conn, 'SET CONSTRAINTS ALL IMMEDIATE') or {
				for other in branches {
					mut c := (cli_dbcs[other] or { continue }).conn or { continue }
					close_cursors(other, false)
					if c.in_transaction() {
						end_transaction(mut diag, mut c, other, false, false) or {}
					}
				}
				return err
			}
		}
	}
	mut errors := []IError{}
	for dh in branches {
		mut dbc := cli_dbcs[dh] or { continue }
		mut conn := dbc.conn or { continue }

		// - 10, 11. A rollback closes every open cursor, and a commit closes
		// every cursor that is not holdable.
		close_cursors(dh, is_commit)

		if !conn.in_transaction() {
			continue
		}

		// - 12, 14. EndTran ends the current SQL-transaction. For COMMIT AND
		//   CHAIN or ROLLBACK AND CHAIN, it starts a new SQL-transaction with
		//   the same access mode, isolation level and condition area limit.
		end_transaction(mut diag, mut conn, dh, is_commit, is_chain) or {
			errors << err
			continue
		}
		if is_chain {
			dbc.autocommit_transaction = false
		}
	}

	// Each error is a status record. The last one is the error of EndTran.
	mut code := sql_success
	for err in errors {
		code = diag.error(err)
	}

	return code
}

// rollback_branches rolls back the other branches of the SQL-transaction of the
// connection dh, after err (an error) rolled back its own branch. A commit of
// any of the branches then raises err (see mark_rolled_back).
fn rollback_branches(mut diag Diagnostics, dh i64, err IError) {
	for h in active_branches(dh) {
		mut conn := (cli_dbcs[h] or { continue }).conn or { continue }
		close_cursors(h, false)
		end_transaction(mut diag, mut conn, h, false, false) or {}
		mark_rolled_back(h, err)
	}
	mark_rolled_back(dh, err)
}

// mark_rolled_back remembers that an exception condition in class 40
// (transaction rollback), such as a serialization failure, rolled back the
// SQL-transaction of the connection dh. Thus, EndTran cannot commit it. EndTran
// does not end an SQL-transaction that AUTOCOMMIT started, so mark_rolled_back
// does not remember it.
fn mark_rolled_back(dh i64, err IError) {
	mut dbc := cli_dbcs[dh] or { return }
	if dbc.autocommit_transaction {
		return
	}
	sqlstate := if err is CLIError { err.sqlstate } else { vsql.sqlstate_from_int(err.code()) }
	dbc.rolled_back = CLIError{
		sqlstate: sqlstate
		message:  '${err.msg()} (the SQL-transaction was rolled back)'
	}
}

// end_savepoint releases, or rolls back to, the savepoint in the SAVEPOINT NAME
// attribute, which is an identifier. A rollback closes every cursor that is not
// holdable. The others stay open, which is implementation-defined.
//
// - 15.h. The standard lets each implementation decide the status of the
//   cursors from before the savepoint.
// - 15.i. EndTran does not deallocate the prepared statements.
fn end_savepoint(dh i64, is_rollback bool) !i16 {
	mut dbc := cli_dbcs[dh] or { return sql_invalid_handle }
	mut conn := dbc.conn or { return sql_invalid_handle }
	name := savepoint_identifier(dbc.savepoint_name) or {
		return cli_error('3B001', 'savepoint exception: invalid specification: ${dbc.savepoint_name}')
	}
	if is_rollback {
		db_query(mut conn, 'ROLLBACK TO SAVEPOINT ${name}')!
		close_cursors(dh, true)
	} else {
		db_query(mut conn, 'RELEASE SAVEPOINT ${name}')!
	}

	return sql_success
}

// savepoint_identifier is a savepoint name as a delimited identifier, so it
// cannot be a reserved word or a different thing than a name. It returns an
// error if the name is not an identifier.
fn savepoint_identifier(name string) !string {
	if name.len > 2 && name.starts_with('"') && name.ends_with('"') {
		inner := name[1..name.len - 1]
		if inner.replace('""', '').contains('"') {
			return error('not an identifier')
		}

		return name
	}

	is_regular := name.len > 0 && (name[0].is_letter() || name[0] == `_`)
		&& name.bytes().all(it.is_letter() || it.is_digit() || it == `_`)
	if !is_regular {
		return error('not an identifier')
	}

	return '"${name.to_upper()}"'
}

// end_transaction commits or rolls back the SQL-transaction of an established
// connection. A commit that fails rolls back the SQL-transaction instead
// (General Rules 12.d.i and 12.d.iii), which also closes the holdable cursors,
// if that does not fail too.
fn end_transaction(mut diag Diagnostics, mut conn vsql.Connection, dh i64, is_commit bool, is_chain bool) ! {
	statement := if is_commit { 'COMMIT' } else { 'ROLLBACK' }
	db_query(mut conn, if is_chain { '${statement} AND CHAIN' } else { statement }) or {
		if !conn.in_transaction() {
			diag.transactions_rolled_back++
			close_cursors(dh, false)
		}
		return err
	}

	if is_commit {
		diag.transactions_committed++
	} else {
		diag.transactions_rolled_back++
	}
}

// transaction_handles returns the diagnostics area of the handle that EndTran
// or StartTran got. It also returns the allocated SQL-connections of the handle
// that have an established SQL-connection, or none if the handle is not an
// allocated handle.
fn transaction_handles(handle_type i16, h i64) ?(&Diagnostics, []i64) {
	mut diag := handle_diagnostics(handle_type, h)?
	mut l1 := []i64{}
	for dh, dbc in cli_dbcs {
		if dbc.conn != none && ((handle_type == sql_handle_dbc && dh == h)
			|| (handle_type == sql_handle_env && dbc.env == h)) {
			l1 << dh
		}
	}
	l1.sort()

	return diag, l1
}

// close_cursors closes the open cursor of every statement of a connection, or
// only the cursors that are not holdable for a commit.
fn close_cursors(dbc i64, is_commit bool) {
	for _, mut stmt in cli_stmts {
		if stmt.dbc == dbc && !(is_commit && stmt.cursor_holdable == sql_holdable) {
			stmt.close_cursor()
		}
	}
}
