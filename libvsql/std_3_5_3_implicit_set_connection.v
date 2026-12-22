module libvsql

import vsql

// ISO/IEC 9075-3:2003, 5.3, Implicit set connection
//
// This file contains implicit_set_connection, which makes the connection of a
// handle the current SQL-connection.
//
// Each SQL-connection is to a different SQL-server (a database file, or a new
// in-memory database). An SQL-transaction can change more than one SQL-server
// (ISO/IEC 9075-2:2023, Feature T262). The part of the SQL-transaction on each
// SQL-connection is a branch. Each branch starts with the same
// characteristics, unless SET LOCAL TRANSACTION changes them (see set_branch).
// EndTran with one of the connections ends all of the branches (see end_tran).

// Each SQL-environment is its own SQL-agent, with its own current
// SQL-connection (Env.current_connection). Thus, connections in different
// SQL-environments can each have an active SQL-transaction. Different threads
// can use them at the same time.

// current_connection is the handle of the current SQL-connection of an
// SQL-environment, or 0 if there is no current SQL-connection.
fn current_connection(env i64) i64 {
	return (cli_envs[env] or { return 0 }).current_connection
}

fn set_current_connection(env i64, dc i64) {
	mut e := cli_envs[env] or { return }
	e.current_connection = dc
}

fn implicit_set_connection(dc i64) {
	env := (cli_dbcs[dc] or { return }).env
	current := current_connection(env)
	if dc == current {
		return
	}

	// ISO/IEC 9075-3:2003, 5.3, Implicit set connection, General Rules, 2:
	// the current SQL-connection can have an active SQL-transaction, since
	// vsql supports transactions over more than one SQL-server.

	// ISO/IEC 9075-3:2003, 5.3, Implicit set connection, General Rules, 4-6:
	// the connection of the handle (DC) replaces the current connection. The
	// old connection keeps its own SQL-session (and server) for later.
	// This change of connection cannot fail (General Rules, 3).
	set_current_connection(env, dc)
}

// active_branches are the connections of the SQL-environment of dh, other than
// dh, that have an active branch of its SQL-transaction, by handle.
fn active_branches(dh i64) []i64 {
	env := (cli_dbcs[dh] or { return [] }).env
	mut l := []i64{}
	for h, dbc in cli_dbcs {
		if h != dh && dbc.env == env && connection_active(h) {
			l << h
		}
	}
	l.sort()

	return l
}

// set_branch sets the next SQL-transaction of the connection dh. If the
// SQL-transaction of its SQL-environment is active on a different connection,
// the next SQL-transaction is a branch of it. If not, the next SQL-transaction
// is not a branch (see vsql.Connection.set_branch_of).
//
// ISO/IEC 9075-2:2023, 4.43.7.2, Encompassing transaction belonging to the SQL-agent
fn set_branch(mut conn vsql.Connection, dh i64) {
	for h in active_branches(dh) {
		dbc := cli_dbcs[h] or { continue }
		if other := dbc.conn {
			conn.set_branch_of(other)
			return
		}
	}
	conn.set_branch_of(conn)
}
