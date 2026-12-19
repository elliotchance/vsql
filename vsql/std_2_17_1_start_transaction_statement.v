module vsql

import time

// ISO/IEC 9075-2:2023, 17.1, <start transaction statement>
//
// This file contains START TRANSACTION, which starts an SQL-transaction with
// its characteristics.
//
// ISO/IEC 9075-1:2023, 4.10.6, SQL-transactions
//
// The concept is also in:
//
// ISO/IEC 9075-2:2023, 4.43, SQL-transactions

struct StartTransactionStatement {
	// modes is empty when there are no <transaction characteristics>.
	modes []TransactionMode
	// implicit is set when a statement that is not a START TRANSACTION starts
	// the SQL-transaction. Then the statement has these characteristics, not
	// modes (see Connection.direct).
	implicit ?TransactionCharacteristics
}

fn (stmt StartTransactionStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	check_transaction_modes(stmt.modes)!

	// An SQL-transaction that is active on a different SQL-connection (T262) is
	// also active here, if this is not the start of a branch of it.
	//
	// ISO/IEC 9075-2:2023, 17.1, <start transaction statement>, General Rules, 1
	if conn.in_transaction() || (stmt.implicit == none && conn.branch_of != none) {
		return sqlstate_25001()
	}

	// A SET TRANSACTION before this statement does not change the
	// characteristics (NOTE 710).
	//
	// ISO/IEC 9075-2:2023, 17.1, <start transaction statement>, General Rules, 2 to 5
	characteristics := stmt.implicit or {
		new_transaction_characteristics(mut conn, params, stmt.modes)!
	}
	if characteristics.isolation_level.locks_transaction() {
		conn.lock_transaction(characteristics.read_only)!
	}
	conn.start_transaction(characteristics.isolation_level)!
	conn.initiate_transaction(characteristics)

	return new_result_msg('START TRANSACTION', elapsed_parse, t.elapsed())
}

// chain_transaction starts the SQL-transaction of an AND CHAIN, after the last
// SQL-transaction ended. The new SQL-transaction has the same access mode,
// isolation level and condition area limit. Its constraint modes do not go
// back to their initial modes.
//
// A SERIALIZABLE transaction keeps the isolation lock (see
// IsolationLevel.locks_transaction). Thus the new transaction cannot fail after
// the last transaction ended, and no other transaction can commit between
// them. A lower level must release the lock that the commit took. If not, it
// keeps the lock until the next transaction ends.
//
// First, vsql completes the end of the last transaction, as at the end of a
// statement. This also unlocks the file. If the next transaction cannot
// start, the last transaction is still ended.
fn (mut conn Connection) chain_transaction(characteristics TransactionCharacteristics, constraint_modes map[string]map[string]bool) ! {
	// The functions that it calls pause the arena for the data that they keep
	// (see arena_pause).
	conn.take_isolation_error()!
	conn.finish_write(true)!
	if !characteristics.isolation_level.locks_transaction() {
		conn.unlock_transactions()
	}
	conn.start_transaction(characteristics.isolation_level)!
	conn.initiate_transaction(characteristics)
	// vsql frees the old map, because -autofree does not free a field when it
	// gets a new value. The loop copies each name, so vsql copies only the map
	// while the arena is paused.
	for name, mut catalog in conn.catalogs {
		modes := constraint_modes[name]
		arena_h := arena_pause()
		unsafe { free_map(&catalog.storage.constraint_modes) }
		catalog.storage.constraint_modes = modes.clone()
		arena_resume(arena_h)
	}
}

// constraint_modes are the constraint modes of every catalog, by its name.
fn (conn Connection) constraint_modes() map[string]map[string]bool {
	mut modes := map[string]map[string]bool{}
	for name, catalog in conn.catalogs {
		modes[name] = catalog.storage.constraint_modes.clone()
	}

	return modes
}

// start_transaction starts the SQL-transaction in storage. The SQL-transaction
// includes every catalog, since a statement can use any of them.
fn (mut conn Connection) start_transaction(level IsolationLevel) ! {
	for _, mut catalog in conn.catalogs {
		catalog.start_transaction(level)!
	}
}

// start_transaction starts an SQL-transaction that did not change data, so it
// does not lock or change the file (see TransactionState). begin_transaction
// makes it a transaction that can write.
//
// REPEATABLE READ is different, because it takes its snapshot now (see
// Storage.take_snapshot). vsql must write the snapshot with the transaction
// ID. Then a COMMIT on a different connection keeps the versions of rows that
// the snapshot can see. Thus the transaction gets an ID immediately. If vsql
// can only read the database, this is not possible. Then the transaction
// starts like the other levels, without a snapshot, until it changes data
// (see Storage.snapshot_pending).
fn (mut catalog CatalogConnection) start_transaction(level IsolationLevel) ! {
	catalog.storage.snapshot_pending = level == .repeatable_read
	if level != .repeatable_read {
		catalog.storage.transaction_state = .reading
		return
	}

	catalog.open_write_connection() or {
		if err !is SQLState25006 {
			return err
		}
		catalog.storage.transaction_state = .reading
		catalog.storage.snapshot_header = catalog.storage.header
		return
	}
	defer {
		catalog.release_write_connection()
	}
	catalog.storage.begin_transaction()!
}

// begin_transaction makes an SQL-transaction that did not change data yet (see
// TransactionState) active, so it can write. Call it while the write
// connection is open.
fn (mut f Storage) begin_transaction() ! {
	// It does not pause the arena (see arena_pause). The changes that outlive
	// the statement are in place, or functions that pause for them write them
	// (see take_snapshot).
	// isolation_start registers the transaction. Then, because of
	// transaction_state, the next calls to isolation_start for each operation
	// use the same transaction.
	f.isolation_start()!
	f.transaction_state = .active
	f.rollback_needs_pages = false

	// These fail if an implicit or explicit transaction did not clear its
	// pages and keys.
	assert f.transaction_pages.len == 0
	assert f.transaction_keys.len == 0

	f.transaction_pages.clear()

	if f.snapshot_pending {
		f.take_snapshot()!
	}
}

fn (stmt StartTransactionStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN START TRANSACTION')
}

// start_transaction_statement is a <start transaction statement>. BEGIN (with
// TRANSACTION or WORK) is not part of the standard (see the V114 feature in the
// SQL Flagger).
//
// ISO/IEC 9075-2:2023, 17.1, <start transaction statement>, Conformance Rules, 1
fn (mut p Parser) start_transaction_statement() !Stmt {
	if p.accept(token_begin) {
		p.flag(vsql_begin)
		if !p.accept(token_transaction) {
			p.accept(token_work)
		}
	} else {
		p.expect(token_start)!
		p.expect(token_transaction)!
	}
	p.flag('T241')
	if p.pos == p.tokens.len {
		return Stmt(StartTransactionStatement{})
	}

	return Stmt(StartTransactionStatement{
		modes: p.transaction_characteristics()!
	})
}
