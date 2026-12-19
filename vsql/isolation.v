// isolation.v contains the SERIALIZABLE isolation level.
//
// Each statement sees only the changes that transactions committed before the
// statement started (see object_is_visible). This is READ COMMITTED. A
// REPEATABLE READ transaction sees the snapshot that it took when it started
// (see Storage.take_snapshot). Thus other transactions can commit while it is
// active.
//
// A snapshot is not serializable: each of two transactions can read data that
// the other transaction changes (write skew). Thus, while a SERIALIZABLE
// transaction is active, no other transaction can commit. A lock on the
// isolation file (the name of the database file, and then ".isolation") does
// this:
//
// - A READ WRITE transaction has an exclusive lock until it ends. Thus only one
//   READ WRITE transaction can be active at a time.
// - A statement that changes the database outside of a transaction is a
//   transaction of its own. Thus it also has an exclusive lock until it ends.
// - A READ ONLY transaction has a shared lock. Thus many READ ONLY
//   transactions can be active at the same time.
// - If a different connection has the lock, the transaction waits for the
//   lock, for a maximum of lock_timeout (see ConnectionOptions). After that, it
//   fails with a 40001 error (serialization failure). It waits before it locks
//   the database file, so the transaction that has the lock can still do its
//   statements.
// - To wait, a connection tries to get the lock again at short intervals. The
//   operating system does not keep a queue of these connections. A connection
//   that releases the lock and needs it again gets it again almost
//   immediately. Thus that connection can keep the lock until it does all of
//   its work, and the other connections can wait for too long.
// - To prevent this, each connection first gets a second lock (the isolation
//   file, and then ".queue"). Only the connection that is next has this lock,
//   until it gets the first lock. The connection that is next is random (not
//   the first to arrive), but it is never the connection that has the first
//   lock.
//
// Thus the transaction is serializable: no transaction commits while it is
// active. The result is the same as if it occurred after each transaction that
// committed before it started. It is also the same as if it occurred before
// each transaction that commits after it ends.
//
// A READ COMMITTED (or READ UNCOMMITTED) or REPEATABLE READ transaction does
// not get the lock. But a commit of its changes needs an exclusive lock, until
// the end of the statement. At that time, the database file is already
// locked, so the commit cannot wait. It fails immediately with a 40001 error,
// and the transaction rolls back.
//
// But READ COMMITTED and REPEATABLE READ transactions can still read and write
// while a different connection has the lock. They cannot commit. This is
// safe, because they cannot see changes that other transactions did not
// commit. Also, a change to a row that a different active transaction changed
// is already a 40001 error. If the isolation file does not exist, no
// transaction has a lock on it. Thus a commit does not create the file.
//
// A SERIALIZABLE transaction can change the database while no other
// transaction is active. Then it keeps the pages that it changed in memory
// until it ends (see Storage.prepare_commit). During this time, it has an
// exclusive lock on a third file (the isolation file, and then ".deferred").
// Each statement on a different connection that changes the database waits
// for a shared lock on this file (see CatalogConnection.open_write_connection).
//
// A query through Connection.direct that starts an SQL-transaction does not get
// the lock. The lock needs the isolation file, and possibly vsql cannot create
// it for a database that it can only read. Also, readers then do not wait for
// each other, and they do not stop a commit. But the transaction is still
// isolated. If a query can see a change that a different transaction committed
// after the first query of the transaction, the query fails (see
// check_direct_query). This is also true for a REPEATABLE READ transaction,
// which takes its snapshot only when the transaction starts in storage.

module vsql

import os
import sync.stdatomic
import time

enum IsolationLockState {
	unlocked
	shared
	exclusive
}

// isolation_path is the file that SERIALIZABLE transactions on the database at
// path lock.
fn isolation_path(path string) string {
	return '${path}.isolation'
}

// deferral_path is the file that a SERIALIZABLE transaction on the database at
// path locks while it keeps the pages that it changed in memory (see
// Storage.prepare_commit).
fn deferral_path(path string) string {
	return '${path}.isolation.deferred'
}

// isolation_queue_path is the file that the next connection to get the lock on
// the file at path locks (see acquire).
fn isolation_queue_path(path string) string {
	return '${path}.queue'
}

// acquire gets the lock. If a different connection has a lock that conflicts,
// acquire waits for a maximum of timeout. After that, it fails with a
// serialization failure that has message. If this connection already has a
// lock, acquire keeps it as it is. Only one connection can use a database in
// memory, so acquire never locks it.
fn (mut l IsolationLock) acquire(state IsolationLockState, timeout time.Duration, message string) ! {
	l.acquire_cancelable(state, timeout, message, unsafe { nil })!
}

// acquire_cancelable is acquire for a statement. If the statement is
// canceled, the wait fails immediately with a 57014 error (query canceled, see
// Connection.cancel). cancel_state is from the connection.
fn (mut l IsolationLock) acquire_cancelable(state IsolationLockState, timeout time.Duration, message string, cancel_state &stdatomic.AtomicVal[u32]) ! {
	if l.path == '' || l.state != .unlocked {
		return
	}

	// Without a timeout, there is only one try, so it does not wait in the
	// queue.
	if timeout <= 0 {
		if !l.try_lock(state)! {
			return sqlstate_40001(message)
		}
		return
	}

	deadline := time.now().add(timeout)
	if isnil(l.queue) {
		// The queue is kept for as long as the connection (see arena_pause).
		h := arena_pause()
		l.queue = &IsolationLock{
			path: isolation_queue_path(l.path)
		}
		arena_resume(h)
	}
	l.queue.wait(.exclusive, deadline, message, cancel_state)!
	defer {
		l.queue.release()
	}
	l.wait(state, deadline, message, cancel_state)!
}

// close releases the lock and closes its files. Call it when the connection
// closes. The files stay open until then, so vsql does not open them again for
// each statement.
fn (mut l IsolationLock) close() {
	l.release()
	l.close_file()
	if !isnil(l.queue) {
		l.queue.close()
		// The queue was made when it was first needed (see acquire_cancelable).
		$if autofree {
			unsafe {
				l.queue.path.free()
				free(l.queue)
			}
			l.queue = unsafe { nil }
		}
	}
}

// wait polls for the lock until the deadline, or until the statement is
// canceled.
fn (mut l IsolationLock) wait(state IsolationLockState, deadline time.Time, message string, cancel_state &stdatomic.AtomicVal[u32]) ! {
	if l.try_lock(state)! {
		return
	}

	// The interval between tries must be shorter than a short transaction. If
	// not, the connection that released the lock gets the queue lock again
	// before the waiting connection tries again (see acquire).
	begin_precise_sleep()
	defer {
		end_precise_sleep()
	}
	for !l.try_lock(state)! {
		if time.now() >= deadline {
			return sqlstate_40001(message)
		}
		if !isnil(cancel_state) {
			mut canceled := cancel_state
			if canceled.load() == statement_canceled {
				return sqlstate_57014()
			}
		}
		time.sleep(time.millisecond)
	}
}

// lock_transaction gets the isolation lock of each catalog for a SERIALIZABLE
// transaction. Call it before the transaction starts, and before vsql locks a
// database file. Each connection locks the catalogs in the same order, so two
// connections cannot wait for each other.
fn (mut conn Connection) lock_transaction(read_only bool) ! {
	mut catalogs := conn.catalogs.values()
	catalogs.sort(a.path < b.path)
	for mut catalog in catalogs {
		catalog.lock_transaction(read_only)!
	}
}

// lock_timeout_message is the message of the error when a lock waits for the
// timeout.
fn lock_timeout_message(timeout time.Duration) string {
	if timeout <= 0 {
		return 'another connection has a transaction that must finish first'
	}
	duration := timeout.str()
	return 'timed out after ${duration} waiting for another connection to finish its transaction'
}

fn (mut catalog CatalogConnection) lock_transaction(read_only bool) ! {
	timeout := catalog.options.lock_timeout
	// The message is a local, because -autofree does not free a string that an
	// if expression makes for an argument.
	message := lock_timeout_message(timeout)
	catalog.storage.isolation.acquire_cancelable(if read_only { .shared } else { .exclusive }, timeout,
		message, catalog.cancel_state)!
}

// check_direct_query makes sure that an SQL-transaction that did not start in
// storage (see Connection.direct) is still isolated. Call it after each query
// of the SQL-transaction. Also call it after the statement after these queries
// starts the transaction (see check_direct_transaction).
//
// The header is the header that the query read while the database file was
// locked, so no transaction can commit between the two. If a REPEATABLE READ or
// SERIALIZABLE transaction is not isolated now, it rolls back with a
// serialization failure. There are no changes to undo.
//
// ISO/IEC 9075-2:2023, 4.43.5, Implicit rollbacks
fn (mut conn Connection) check_direct_query() ! {
	if conn.isolation_level !in [.repeatable_read, .serializable] {
		return
	}

	for name, catalog in conn.catalogs {
		// Only one connection can use a database in memory.
		if catalog.path == ':memory:' {
			continue
		}

		before := conn.direct_query_headers[name] or {
			// The header outlives the statement (see arena_pause).
			// It is copied without "...", because -autofree then also copies
			// reserved.
			h := arena_pause()
			mut header := Header{}
			unsafe { vmemcpy(&header, &catalog.storage.header, int(sizeof(Header))) }
			reserved := catalog.storage.header.reserved.clone()
			unsafe { vmemcpy(&header.reserved, &reserved, int(sizeof([]u8))) }
			conn.direct_query_headers[name] = header
			arena_resume(h)
			continue
		}
		if catalog.storage.header.has_ended_since(before) {
			conn.direct_query_transaction = false
			return sqlstate_40001('another connection has committed since this transaction started reading')
		}
	}
}

// check_direct_transaction is check_direct_query for the statement that starts
// the SQL-transaction of the queries before it (see Connection.direct). The
// start of the transaction does not read the file (see TransactionState).
// Thus check_direct_transaction reads the header again, after the transaction
// gets the isolation lock (if there is one).
fn (mut conn Connection) check_direct_transaction() ! {
	conn.open_read_connection()!
	conn.release_read_connection()
	conn.check_direct_query()!
}

// has_ended_since is true if a transaction ended after vsql read the before
// header. The transaction was active in before, or started after it. The file
// does not show if a transaction committed or rolled back, so a rollback is
// also an end.
fn (h Header) has_ended_since(before Header) bool {
	mut active := h.active_transaction_ids
	for tid in before.active_transaction_ids.tids {
		if tid != 0 && !active.exists(tid) {
			return true
		}
	}

	// The loop stops at the first ID that is not active, and a maximum of 256
	// transactions can be active. Thus the loop is fast, even after many
	// transactions.
	for tid := before.transaction_id + 1; tid <= h.transaction_id; tid++ {
		if !active.exists(tid) {
			return true
		}
	}

	return false
}

// unlock_transactions releases the locks of a statement: the isolation lock (if
// the transaction is not active), and the shared lock on the deferral file.
// Call it at the end of each statement.
fn (mut conn Connection) unlock_transactions() {
	for _, mut catalog in conn.catalogs {
		catalog.storage.commit_locked = false
		if catalog.storage.transaction_state == .not_active {
			catalog.storage.isolation.release()
		}
		if catalog.storage.statement_deferral {
			catalog.storage.deferral.release()
			catalog.storage.statement_deferral = false
		}
	}
}

// lock_commit gets the isolation lock for a commit. Call it before a READ
// COMMITTED or REPEATABLE READ transaction (or a statement on its own) lets
// other transactions see its changes. vsql keeps the lock until the end of
// the statement (see unlock_transactions). Call lock_commit only while
// commit_locked is false. Thus, when vsql already has the lock, it does not
// read a page to find if the page needs the lock.
fn (mut f Storage) lock_commit() ! {
	// It is not paused (see arena_pause), as in lock_transaction: what the lock
	// keeps is in place (the state and the open file), and its error is the
	// statement's.
	f.commit_locked = true

	if f.isolation.file.is_opened || os.exists(f.isolation.path) {
		f.isolation.acquire(.exclusive, 0, 'cannot commit while another connection has a SERIALIZABLE transaction')!
	}
}
