module vsql

// isolation_test.v tests the isolation levels and the isolation lock.

import os
import time

fn test_transaction_isolation_level() ! {
	mut db := open(':memory:')!
	for level in ['READ UNCOMMITTED', 'READ COMMITTED', 'REPEATABLE READ', 'SERIALIZABLE'] {
		db.query('START TRANSACTION ISOLATION LEVEL ${level}')!
		assert db.transaction_isolation_level() == level
		db.query('COMMIT')!
	}
	db.query('START TRANSACTION')!
	assert db.transaction_isolation_level() == 'SERIALIZABLE'
	db.query('COMMIT')!
}

fn test_default_isolation_level() ! {
	mut options := default_connection_options()
	options.isolation_level = .read_committed
	mut db := open_database(':memory:', options)!
	assert db.transaction_isolation_level() == 'READ COMMITTED'
	db.query('START TRANSACTION')!
	assert db.transaction_isolation_level() == 'READ COMMITTED'
	db.query('COMMIT')!
	db.query('START TRANSACTION ISOLATION LEVEL SERIALIZABLE')!
	assert db.transaction_isolation_level() == 'SERIALIZABLE'
	db.query('COMMIT')!
	// A statement on its own, and the next SQL-transaction, use the default
	// again.
	db.query('CREATE TABLE t (x INT)')!
	assert db.transaction_isolation_level() == 'READ COMMITTED'
	db.query('SET TRANSACTION DIAGNOSTICS SIZE 1')!
	assert db.next_transaction_characteristics() == 'ISOLATION LEVEL READ COMMITTED, DIAGNOSTICS SIZE 1'
	assert db.enduring_isolation_level() == 'READ COMMITTED'
}

fn test_enduring_isolation_level() ! {
	mut db := open(':memory:')!
	assert db.enduring_isolation_level() == 'SERIALIZABLE'
	db.query('SET SESSION CHARACTERISTICS AS TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	assert db.enduring_isolation_level() == 'READ COMMITTED'
}

fn test_next_transaction_characteristics() ! {
	mut db := open(':memory:')!
	assert db.next_transaction_characteristics() == ''
	assert db.next_diagnostics_size() == 0
	db.query('SET TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	assert db.next_transaction_characteristics() == 'ISOLATION LEVEL READ COMMITTED'
	assert db.next_diagnostics_size() == 0
	db.query('SET TRANSACTION DIAGNOSTICS SIZE 1')!
	assert db.next_transaction_characteristics() == 'ISOLATION LEVEL SERIALIZABLE, DIAGNOSTICS SIZE 1'
	assert db.next_diagnostics_size() == 1
	db.query('SET TRANSACTION READ ONLY')!
	assert db.next_transaction_characteristics() == 'ISOLATION LEVEL SERIALIZABLE, READ ONLY'
	db.query('SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED')!
	assert db.next_transaction_characteristics() == 'ISOLATION LEVEL READ UNCOMMITTED'

	// The next SQL-transaction uses them, and then they are empty.
	db.query('START TRANSACTION')!
	assert db.next_transaction_characteristics() == ''
	db.query('COMMIT')!
}

// A connection that is a branch of the SQL-transaction of a different
// connection (T262) gets the characteristics of that transaction. This stops
// when set_branch_of gets the connection itself.
fn test_set_branch_of() ! {
	mut a := open(':memory:')!
	mut b := open(':memory:')!
	b.set_branch_of(a)
	assert b.next_transaction_characteristics() == ''
	a.query('START TRANSACTION ISOLATION LEVEL READ COMMITTED, READ ONLY')!
	b.set_branch_of(a)
	assert b.next_transaction_characteristics() == 'ISOLATION LEVEL READ COMMITTED, READ ONLY, DIAGNOSTICS SIZE 100'
	b.set_branch_of(b)
	assert b.next_transaction_characteristics() == ''
	a.query('COMMIT')!
}

// A direct SQL statement that starts a transaction uses the isolation level of
// a SET TRANSACTION, and of the transaction that a query started.
fn test_direct_isolation_level() ! {
	mut db := open(':memory:')!
	db.direct('CREATE TABLE t (x INT);')!
	assert db.transaction_isolation_level() == 'SERIALIZABLE'
	db.direct('COMMIT;')!
	db.direct('SET TRANSACTION ISOLATION LEVEL READ COMMITTED;')!
	db.direct('INSERT INTO t (x) VALUES (1);')!
	assert db.transaction_isolation_level() == 'READ COMMITTED'
	db.direct('COMMIT;')!
	db.direct('SET TRANSACTION ISOLATION LEVEL READ COMMITTED;')!
	db.direct('SELECT * FROM t;')!
	db.direct('INSERT INTO t (x) VALUES (2);')!
	assert db.in_transaction() && db.transaction_isolation_level() == 'READ COMMITTED'
	db.direct('COMMIT;')!
}

// A query that starts an SQL-transaction in direct does not lock a file, so a
// different connection can commit. Then the next statement fails, and does not
// see the change.
fn test_direct_query_isolation() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-direct-query-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path := os.join_path(dir, 'test.vsql')
	options := isolation_test_options(0)
	conflict := '40001 serialization failure: another connection has committed since this transaction started reading'

	mut a := open_database(path, options)!
	defer {
		a.close()
	}
	mut b := open_database(path, options)!
	defer {
		b.close()
	}
	b.query('CREATE TABLE t (x INT)')!
	b.query('INSERT INTO t (x) VALUES (1)')!

	// A different connection commits after the first query. The next query
	// fails, and the transaction rolls back. The query after it starts a new
	// transaction, which sees the change and can commit.
	assert a.direct('SELECT * FROM t;')!.rows.len == 1
	assert a.direct('SELECT * FROM t;')!.rows.len == 1
	b.query('INSERT INTO t (x) VALUES (2)')!
	assert direct_error(mut a, 'SELECT * FROM t;') == conflict
	assert !a.is_active()
	assert a.direct('SELECT * FROM t;')!.rows.len == 2
	assert a.direct('COMMIT;')!.msg == 'COMMIT'

	// A transaction that is still active has no effect until it commits. This
	// is true if it started after the first query or before it.
	a.direct('SELECT * FROM t;')!
	b.query('START TRANSACTION')!
	b.query('INSERT INTO t (x) VALUES (3)')!
	assert a.direct('SELECT * FROM t;')!.rows.len == 2
	b.query('COMMIT')!
	assert direct_error(mut a, 'SELECT * FROM t;') == conflict
	b.query('START TRANSACTION')!
	b.query('INSERT INTO t (x) VALUES (4)')!
	assert a.direct('SELECT * FROM t;')!.rows.len == 3
	assert a.direct('SELECT * FROM t;')!.rows.len == 3
	b.query('COMMIT')!
	assert direct_error(mut a, 'SELECT * FROM t;') == conflict

	// A transaction that was active when the first query read the file. It is
	// READ COMMITTED, because a SERIALIZABLE transaction keeps its pages and the
	// header in memory until it ends (see Storage.prepare_commit). A rollback
	// also causes the error.
	b.query('START TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	b.query('INSERT INTO t (x) VALUES (5)')!
	assert a.direct('SELECT * FROM t;')!.rows.len == 4
	b.query('ROLLBACK')!
	assert direct_error(mut a, 'SELECT * FROM t;') == conflict

	// In the file, a rollback is the same as a commit. (A transaction that did
	// not change data does not change the file, see TransactionState.)
	a.direct('SELECT * FROM t;')!
	b.query('START TRANSACTION')!
	b.query('ROLLBACK')!
	assert a.direct('SELECT * FROM t;')!.rows.len == 4
	b.query('START TRANSACTION')!
	b.query('INSERT INTO t (x) VALUES (0)')!
	b.query('ROLLBACK')!
	assert direct_error(mut a, 'SELECT * FROM t;') == conflict

	// This is also true for the statement that starts the transaction in
	// storage. The transaction rolls back, and vsql releases the lock.
	a.direct('SELECT * FROM t;')!
	b.query('INSERT INTO t (x) VALUES (5)')!
	assert direct_error(mut a, 'INSERT INTO t (x) VALUES (6);') == conflict
	assert !a.is_active()
	assert b.query('SELECT * FROM t')!.rows.len == 5
	b.query('INSERT INTO t (x) VALUES (6)')!

	// If no different transaction ended, the statement starts a usual
	// transaction, which also has the lock.
	a.direct('SELECT * FROM t;')!
	a.direct('INSERT INTO t (x) VALUES (7);')!
	assert a.in_transaction()
	assert query_error(mut b, 'INSERT INTO t (x) VALUES (8)') == '40001 serialization failure: another connection has a transaction that must finish first'
	assert a.direct('SELECT * FROM t;')!.rows.len == 7
	a.direct('COMMIT;')!

	// Queries do not conflict with each other, and they do not create the
	// isolation file (possibly vsql cannot create it). On Windows, vsql cannot
	// remove a file that a connection keeps open, so the test closes the
	// connections and opens them again. On other systems, the last connection
	// to close already removed the file.
	a.close()
	b.close()
	os.rm(isolation_path(path)) or {}
	assert !os.exists(isolation_path(path))
	a = open_database(path, options)!
	b = open_database(path, options)!
	mut c := open_database(path, options)!
	defer {
		c.close()
	}
	a.direct('SELECT * FROM t;')!
	c.direct('SELECT * FROM t;')!
	a.direct('SELECT * FROM t;')!
	c.direct('SELECT * FROM t;')!
	assert !os.exists(isolation_path(path))
	a.direct('COMMIT;')!
	c.direct('COMMIT;')!

	// A READ COMMITTED transaction sees the change, and does not fail.
	a.direct('SET TRANSACTION ISOLATION LEVEL READ COMMITTED;')!
	a.direct('SELECT * FROM t;')!
	b.query('INSERT INTO t (x) VALUES (9)')!
	assert a.direct('SELECT * FROM t;')!.rows.len == 8
	a.direct('COMMIT;')!

	// A REPEATABLE READ transaction fails, like a SERIALIZABLE transaction. It
	// takes its snapshot only when the transaction starts in storage.
	a.direct('SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;')!
	a.direct('SELECT * FROM t;')!
	b.query('INSERT INTO t (x) VALUES (10)')!
	assert direct_error(mut a, 'SELECT * FROM t;') == conflict
}

fn direct_error(mut conn Connection, sql_stmt string) string {
	conn.direct(sql_stmt) or { return '${sqlstate_from_int(err.code())} ${err.msg()}' }

	return ''
}

fn test_isolation_lock() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-isolation-lock-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path := isolation_path(os.join_path(dir, 'test.vsql'))

	mut a := IsolationLock{
		path: path
	}
	mut b := IsolationLock{
		path: path
	}

	// An exclusive lock conflicts with every other lock.
	a.acquire(.exclusive, 0, 'busy')!
	assert os.exists(path)
	assert isolation_lock_error(mut b, .shared, 0) == '40001 serialization failure: busy'
	assert b.state == .unlocked
	assert isolation_lock_error(mut b, .exclusive, 0) == '40001 serialization failure: busy'
	a.release()

	// The file stays open, so vsql does not open it again.
	assert a.file.is_opened && a.state == .unlocked
	b.acquire(.exclusive, 0, 'busy')!
	b.release()

	// Shared locks do not conflict with each other. If a connection already
	// has a lock, acquire keeps it as it is.
	a.acquire(.shared, 0, 'busy')!
	b.acquire(.shared, 0, 'busy')!
	a.acquire(.exclusive, 0, 'busy')!
	assert a.state == .shared
	b.release()
	b.release()
	a.release()

	// acquire waits for a maximum of the timeout.
	a.acquire(.exclusive, 0, 'busy')!
	t := time.now()
	assert isolation_lock_error(mut b, .exclusive, 20 * time.millisecond) == '40001 serialization failure: busy'
	assert time.since(t) >= 20 * time.millisecond

	// A different thread releases the lock while the waiter waits. The waiter
	// gets the lock only after the release. (A thread can start late, so the
	// test does not examine the time that the waiter waited.)
	waiter := spawn fn [path] () !time.Time {
		mut l := IsolationLock{
			path: path
		}
		l.acquire(.exclusive, 5 * time.second, 'busy')!
		got := time.now()
		l.close()
		return got
	}()
	time.sleep(50 * time.millisecond)
	released := time.now()
	a.release()
	assert waiter.wait()! >= released

	// A connection that releases the lock and needs it again must wait for the
	// connection that was already in the queue.
	a.acquire(.exclusive, 0, 'busy')!
	next := spawn fn [path] () !time.Time {
		mut l := IsolationLock{
			path: path
		}
		l.acquire(.exclusive, 5 * time.second, 'busy')!
		got := time.now()
		time.sleep(20 * time.millisecond)
		l.close()
		return got
	}()
	time.sleep(50 * time.millisecond)
	a.release()
	a.acquire(.exclusive, 5 * time.second, 'busy')!
	again := time.now()
	a.release()
	assert next.wait()! < again

	// The timeout includes the time in the queue. Without a timeout, there is
	// no queue.
	mut turn := IsolationLock{
		path: isolation_queue_path(path)
	}
	turn.acquire(.exclusive, 0, 'busy')!
	assert isolation_lock_error(mut a, .exclusive, 20 * time.millisecond) == '40001 serialization failure: busy'
	a.acquire(.exclusive, 0, 'busy')!
	turn.release()

	// close releases the lock and closes the two files.
	a.close()
	assert !a.file.is_opened && !a.queue[0].file.is_opened && a.state == .unlocked
	b.acquire(.exclusive, 0, 'busy')!
	b.close()
	assert !b.file.is_opened && !b.queue[0].file.is_opened
	turn.close()

	// A database in memory has no lock and no queue.
	mut m := IsolationLock{}
	m.acquire(.exclusive, 0, 'busy')!
	assert m.state == .unlocked
	m.close()
	assert m.queue.len == 0
}

// The isolation files of a connection stay open between statements, and they
// close with the connection.
fn test_isolation_files_closed_with_connection() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-isolation-files-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path := os.join_path(dir, 'test.vsql')

	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	mut catalog := db.catalogs[catalog_name_from_path(path)] or { panic('no catalog') }
	assert catalog.storage.isolation.file.is_opened
	assert catalog.storage.isolation.state == .unlocked
	assert catalog.storage.isolation.queue[0].file.is_opened
	db.close()
	// With -autofree, close frees the catalog.
	$if !autofree {
		assert !catalog.storage.isolation.file.is_opened
		assert !catalog.storage.isolation.queue[0].file.is_opened
	}
}

fn isolation_lock_error(mut l IsolationLock, state IsolationLockState, timeout time.Duration) string {
	l.acquire(state, timeout, 'busy') or { return '${sqlstate_from_int(err.code())} ${err.msg()}' }

	return ''
}

// When many connections need the isolation lock again and again, they get it
// in turns (#559). Without the queue, the connection that released the lock
// gets it again immediately, and keeps it until it does all of its work.
fn test_isolation_lock_turns() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-isolation-turns-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path := isolation_path(os.join_path(dir, 'test.vsql'))

	mut a := IsolationLock{
		path: path
	}
	a.acquire(.exclusive, 0, 'busy')!
	shared turns := []int{}
	mut threads := []thread !{}
	for id in 0 .. 3 {
		threads << spawn isolation_lock_take_turns(path, id, shared turns)
	}
	time.sleep(50 * time.millisecond)
	a.release()
	threads.wait()

	// Each thread gets the lock 15 times. While a different thread waits, a
	// thread cannot get the lock two times in sequence. But on a slow computer,
	// a thread can get a second turn, so only three turns in sequence is a
	// failure. After one thread stops, the other threads do not always wait, so
	// the test stops there.
	rlock turns {
		assert turns.len == 45
		mut taken := [0, 0, 0]
		mut run := 0
		for i, id in turns {
			if 15 in taken {
				break
			}
			taken[id]++
			run = if i > 0 && id == turns[i - 1] { run + 1 } else { 1 }
			assert run <= 2, 'turns: ${turns}'
		}
	}
}

fn isolation_lock_take_turns(path string, id int, shared turns []int) ! {
	mut l := IsolationLock{
		path: path
	}
	for _ in 0 .. 15 {
		l.acquire(.exclusive, 5 * time.second, 'busy')!
		lock turns {
			turns << id
		}
		time.sleep(10 * time.millisecond)
		l.release()
	}
}

// A statement that waits for the isolation lock stops immediately when it is
// canceled (see Connection.cancel). It does not wait until the end of
// lock_timeout.
fn test_cancel_isolation_lock_wait() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-isolation-cancel-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path := os.join_path(dir, 'test.vsql')
	options := isolation_test_options(30 * time.second)

	mut a := open_database(path, options)!
	defer {
		a.close()
	}
	a.query('CREATE TABLE t (x INT)')!
	a.query('START TRANSACTION')!
	a.query('INSERT INTO t (x) VALUES (1)')!

	mut b := open_database(path, options)!
	defer {
		b.close()
	}
	started := time.now()
	t := spawn fn (mut b Connection) string {
		return query_error(mut b, 'INSERT INTO t (x) VALUES (2)')
	}(mut b)
	for !b.cancel() {
		time.sleep(time.millisecond)
	}
	assert t.wait() == '57014 query canceled'
	assert time.since(started) < 10 * time.second

	// The next statement is not canceled, and it waits for the lock as
	// usual.
	a.query('COMMIT')!
	b.query('INSERT INTO t (x) VALUES (3)')!
	assert b.query('SELECT * FROM t')!.rows.map(it.get_int('X')!) == [1, 3]
}

fn isolation_test_options(lock_timeout time.Duration) ConnectionOptions {
	mut options := default_connection_options()
	options.lock_timeout = lock_timeout
	return options
}

// A transaction includes all of the catalogs:
//
// - A SERIALIZABLE transaction locks each database file.
// - A REPEATABLE READ transaction has a snapshot of each database file.
// - A commit of changes needs each changed file to have no isolation lock.
fn test_isolation_with_catalogs() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-isolation-catalogs-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path_a := os.join_path(dir, 'a.vsql')
	path_b := os.join_path(dir, 'b.vsql')
	// Each catalog of a connection needs its own mutex.
	options := isolation_test_options(0)
	options_b := isolation_test_options(0)

	mut a := open_database(path_a, options)!
	defer {
		a.close()
	}
	a.query('CREATE TABLE t (x INT)')!

	mut b := open_database(path_b, options)!
	defer {
		b.close()
	}
	b.query('CREATE TABLE t (x INT)')!

	mut both := open_database(path_a, options)!
	defer {
		both.close()
	}
	both.add_catalog('b', path_b, options_b)!

	// A READ COMMITTED transaction that changes the two files cannot commit
	// while b has a lock. Thus the change to a also rolls back.
	b.query('START TRANSACTION ISOLATION LEVEL SERIALIZABLE')!
	both.query('START TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	both.query('INSERT INTO "a".public.t (x) VALUES (1)')!
	both.query('INSERT INTO "b".public.t (x) VALUES (2)')!
	assert query_error(mut both, 'COMMIT') == '40001 serialization failure: cannot commit while another connection has a SERIALIZABLE transaction'
	assert !both.in_transaction()
	assert a.query('SELECT * FROM t')!.rows.len == 0

	// A change to only a can still commit. But a SERIALIZABLE statement on its
	// own needs the lock of each file.
	both.query('SET TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	both.query('INSERT INTO "a".public.t (x) VALUES (3)')!
	assert a.query('SELECT * FROM t')!.rows.len == 1
	assert query_error(mut both, 'INSERT INTO "a".public.t (x) VALUES (3)') == '40001 serialization failure: another connection has a transaction that must finish first'
	b.query('COMMIT')!

	// A SERIALIZABLE transaction locks the two files.
	both.query('START TRANSACTION')!
	assert query_error(mut a, 'INSERT INTO t (x) VALUES (4)') != ''
	assert query_error(mut b, 'INSERT INTO t (x) VALUES (4)') != ''
	both.query('ROLLBACK')!
	a.query('INSERT INTO t (x) VALUES (4)')!
	b.query('INSERT INTO t (x) VALUES (4)')!

	// A catalog that the transaction adds joins the transaction, so the
	// transaction also locks it.
	mut c := open_database(path_a, options)!
	defer {
		c.close()
	}
	c.query('START TRANSACTION ISOLATION LEVEL SERIALIZABLE')!
	b.query('INSERT INTO t (x) VALUES (5)')!
	c.add_catalog('b', path_b, options_b)!
	assert query_error(mut b, 'INSERT INTO t (x) VALUES (6)') != ''
	c.query('COMMIT')!
	b.query('INSERT INTO t (x) VALUES (6)')!
	assert b.query('SELECT * FROM t')!.rows.len == 3

	// A REPEATABLE READ transaction takes a snapshot of a catalog when it joins.
	mut e := open_database(path_a, options)!
	defer {
		e.close()
	}
	e.query('START TRANSACTION ISOLATION LEVEL REPEATABLE READ')!
	b.query('INSERT INTO t (x) VALUES (7)')!
	e.add_catalog('b', path_b, options_b)!
	b.query('INSERT INTO t (x) VALUES (8)')!
	assert e.query('SELECT * FROM "b".public.t')!.rows.len == 4
	e.query('COMMIT')!
	assert e.query('SELECT * FROM "b".public.t')!.rows.len == 5

	// A catalog cannot join a transaction if a different connection locked
	// it.
	mut d := open_database(path_a, isolation_test_options(0))!
	defer {
		d.close()
	}
	b.query('START TRANSACTION')!
	d.query('START TRANSACTION')!
	mut got := ''
	d.add_catalog('b', path_b, isolation_test_options(0)) or { got = err.msg() }
	assert got == 'serialization failure: another connection has a transaction that must finish first'
	assert 'b' !in d.catalogs
	d.query('COMMIT')!
	b.query('COMMIT')!
}

// A transaction does not lock or change the file until it changes data (#672).
// But it is still isolated at each level, and it operates on a database that
// vsql can only read.
fn test_read_transaction() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-read-transaction-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path := os.join_path(dir, 'test.vsql')
	options := isolation_test_options(0)

	mut a := open_database(path, options)!
	defer {
		a.close()
	}
	a.query('CREATE TABLE t (x INT NOT NULL)')!
	a.query('INSERT INTO t (x) VALUES (1)')!

	mut b := open_database(path, options)!
	defer {
		b.close()
	}

	// Neither a query nor the end of the transaction changes the file.
	for level in ['READ COMMITTED', 'SERIALIZABLE'] {
		before := os.read_bytes(path)!
		a.query('START TRANSACTION ISOLATION LEVEL ${level}')!
		assert a.query('SELECT * FROM t')!.rows.len == 1
		assert transaction_state(a) == .reading
		a.query('COMMIT')!
		a.query('START TRANSACTION ISOLATION LEVEL ${level}')!
		a.query('ROLLBACK')!
		assert os.read_bytes(path)! == before
	}

	// A SERIALIZABLE transaction that only read data still stops the commit of
	// a different connection. (A query through direct does not start a
	// transaction, see check_direct_query.)
	a.query('START TRANSACTION ISOLATION LEVEL SERIALIZABLE')!
	assert a.query('SELECT * FROM t')!.rows.len == 1
	assert transaction_state(a) == .reading
	assert query_error(mut b, 'INSERT INTO t (x) VALUES (2)').starts_with('40001 ')
	b.query('SET TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	assert query_error(mut b, 'INSERT INTO t (x) VALUES (2)') == '40001 serialization failure: cannot commit while another connection has a SERIALIZABLE transaction'
	assert a.query('SELECT * FROM t')!.rows.len == 1
	a.query('COMMIT')!

	// For each statement, a READ COMMITTED transaction sees the committed data.
	// The first statement that changes data gives it a transaction ID.
	a.query('START TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	assert a.query('SELECT * FROM t')!.rows.len == 1
	b.query('INSERT INTO t (x) VALUES (2)')!
	assert a.query('SELECT * FROM t')!.rows.len == 2
	a.query('INSERT INTO t (x) VALUES (3)')!
	assert transaction_state(a) == .active
	assert b.query('SELECT * FROM t')!.rows.len == 2
	a.query('COMMIT')!
	assert b.query('SELECT * FROM t')!.rows.len == 3

	// A statement that fails did not change data, so the transaction also did
	// not change data. This is also true when vsql cannot give it a transaction
	// ID.
	a.query('START TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	assert query_error(mut a, 'INSERT INTO t (x) VALUES (NULL)').starts_with('23502 ')
	assert transaction_state(a) == .reading
	arm_fault('isolation_start', 1)!
	assert query_error(mut a, 'INSERT INTO t (x) VALUES (4)') == '58030 isolation_start failed (fault injected by test)'
	assert transaction_state(a) == .reading
	b.query('INSERT INTO t (x) VALUES (5)')!
	a.query('INSERT INTO t (x) VALUES (6)')!
	a.query('COMMIT')!
	assert b.query('SELECT * FROM t')!.rows.len == 5

	// vsql does not check a deferred constraint for a statement that failed,
	// because the transaction still did not change data.
	a.query('CREATE TABLE u (x INT NOT NULL UNIQUE DEFERRABLE INITIALLY DEFERRED)')!
	a.query('INSERT INTO u (x) VALUES (1)')!
	a.query('START TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	assert query_error(mut a, 'INSERT INTO u (x) VALUES (1), (NULL)').starts_with('23502 ')
	assert transaction_state(a) == .reading
	a.query('COMMIT')!

	// A REPEATABLE READ transaction gets its transaction ID when it starts, so
	// it can write its snapshot to the file (see
	// CatalogConnection.start_transaction). If it cannot get an ID, there is no
	// transaction.
	a.query('START TRANSACTION ISOLATION LEVEL REPEATABLE READ')!
	assert transaction_state(a) == .active
	b.query('INSERT INTO t (x) VALUES (7)')!
	assert a.query('SELECT * FROM t')!.rows.len == 5
	a.query('COMMIT')!
	b.query('DELETE FROM t WHERE x = 7')!
	arm_fault('isolation_start', 1)!
	assert query_error(mut a, 'START TRANSACTION ISOLATION LEVEL REPEATABLE READ') == '58030 isolation_start failed (fault injected by test)'
	assert !a.in_transaction()

	// If vsql can only read the database, the transaction starts without a
	// snapshot. Then, after a transaction that it cannot see ends, a statement
	// fails and the transaction rolls back. This is because vsql possibly
	// removed the versions of rows that the transaction must see.
	arm_fault('write_version', 1)!
	a.query('START TRANSACTION ISOLATION LEVEL REPEATABLE READ')!
	assert transaction_state(a) == .reading
	assert a.query('SELECT * FROM t')!.rows.len == 5
	b.query('INSERT INTO t (x) VALUES (7)')!
	assert query_error(mut a, 'SELECT * FROM t') == '40001 serialization failure: another connection has committed since this transaction started reading'
	assert !a.in_transaction()
	b.query('DELETE FROM t WHERE x = 7')!

	// Before that, the transaction takes its snapshot when it first changes the
	// database. This snapshot is the same as a snapshot from the start of the
	// transaction. A different transaction that was active (or started after
	// it) is still not visible after it commits.
	arm_fault('write_version', 1)!
	a.query('START TRANSACTION ISOLATION LEVEL REPEATABLE READ')!
	b.query('START TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	b.query('INSERT INTO t (x) VALUES (8)')!
	assert a.query('SELECT * FROM t')!.rows.len == 5
	a.query('INSERT INTO t (x) VALUES (9)')!
	assert transaction_state(a) == .active
	b.query('COMMIT')!
	assert a.query('SELECT * FROM t')!.rows.len == 6
	a.query('COMMIT')!
	assert b.query('SELECT * FROM t')!.rows.len == 7

	// A transaction can read a file that has a newer Write Version, but it
	// cannot change it. The test first opens the file again, which copies the
	// log into the file. Thus the log does not put the old header back.
	b.close()
	a.close()
	a = open_database(path, options)!
	a.close()
	mut f := os.open_file(path, 'r+')!
	f.write_to(10, [u8(0xff), 0xff])!
	f.close()
	a = open_database(path, options)!
	a.query('START TRANSACTION')!
	assert a.query('SELECT * FROM t')!.rows.len == 7
	assert query_error(mut a, 'INSERT INTO t (x) VALUES (10)').starts_with('25006 ')
	assert a.in_transaction()
	a.query('COMMIT')!
	a.query('START TRANSACTION ISOLATION LEVEL REPEATABLE READ')!
	assert transaction_state(a) == .reading
	assert a.query('SELECT * FROM t')!.rows.len == 7
	a.query('COMMIT')!
	assert a.direct('SELECT * FROM t;')!.rows.len == 7
	a.direct('ROLLBACK;')!
	b = open_database(path, options)!
}

// A SERIALIZABLE transaction waits for the transaction of a different
// connection to end. It does not fail immediately.
fn test_isolation_waits() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-isolation-waits-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path := os.join_path(dir, 'test.vsql')
	options := isolation_test_options(5 * time.second)

	mut db := open_database(path, options)!
	defer {
		db.close()
	}
	db.query('CREATE TABLE t (x INT)')!
	db.query('START TRANSACTION')!
	db.query('INSERT INTO t (x) VALUES (1)')!

	// The other transaction starts after this transaction commits, so it sees
	// the changes. A statement on its own also sees them.
	other := spawn fn [path, options] () !(int, int) {
		mut db := open_database(path, options)!
		defer {
			db.close()
		}
		db.query('START TRANSACTION')!
		count := db.query('SELECT * FROM t')!.rows.len
		db.query('COMMIT')!
		db.query('INSERT INTO t (x) VALUES (2)')!
		return count, db.query('SELECT * FROM t')!.rows.len
	}()
	statement := spawn fn [path, options] () !int {
		mut db := open_database(path, options)!
		defer {
			db.close()
		}
		db.query('INSERT INTO t (x) VALUES (3)')!
		return db.query('SELECT * FROM t WHERE x = 1')!.rows.len
	}()
	time.sleep(50 * time.millisecond)
	db.query('INSERT INTO t (x) VALUES (4)')!
	db.query('COMMIT')!
	seen, total := other.wait()!
	assert seen in [2, 3]
	assert total >= 3
	assert statement.wait()! == 1

	// READ ONLY transactions do not wait for each other.
	db.query('START TRANSACTION READ ONLY')!
	reader := spawn fn [path] () !int {
		mut db := open_database(path, isolation_test_options(0))!
		defer {
			db.close()
		}
		db.query('START TRANSACTION READ ONLY')!
		count := db.query('SELECT * FROM t')!.rows.len
		db.query('COMMIT')!
		return count
	}()
	assert reader.wait()! == 4
	db.query('COMMIT')!

	// The transaction stops and fails after the timeout.
	db.query('START TRANSACTION')!
	t := time.now()
	timeout := 30 * time.millisecond
	mut quick := open_database(path, isolation_test_options(timeout))!
	defer {
		quick.close()
	}
	assert query_error(mut quick, 'START TRANSACTION') == '40001 serialization failure: timed out after 30.000ms waiting for another connection to finish its transaction'
	assert time.since(t) >= timeout
	assert !quick.in_transaction()
	db.query('COMMIT')!
	quick.query('START TRANSACTION')!
	quick.query('COMMIT')!
}

// A statement that waits for the transaction of a different connection has
// the time that it waited in Result.elapsed_lock and in VSQL.LAST_EXPLAIN.
fn test_lock_wait_time() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-lock-wait-time-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path := os.join_path(dir, 'test.vsql')
	options := isolation_test_options(5 * time.second)

	mut db := open_database(path, options)!
	defer {
		db.close()
	}
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!

	// A lock that no other connection has is quick to get, but the time to
	// get it is not always 0.
	assert db.query('UPDATE t SET x = 2')!.elapsed_lock < 20 * time.millisecond
	assert db.query('SELECT DISTINCT lock_wait_time FROM vsql.last_explain')!.rows[0].get_f64('LOCK_WAIT_TIME')! < 0.02

	db.query('START TRANSACTION')!
	db.query('UPDATE t SET x = 3')!

	// The other connection waits until this transaction ends. The thread
	// sends to ready before it starts the statement, so the wait is almost
	// all of the sleep.
	ready := chan bool{cap: 1}
	waiter := spawn fn [path, options, ready] () !(time.Duration, f64, f64) {
		mut other := open_database(path, options)!
		defer {
			other.close()
		}
		ready <- true
		result := other.query('UPDATE t SET x = 4')!
		row := other.query('SELECT DISTINCT statement_time, lock_wait_time FROM vsql.last_explain')!.rows[0]
		return result.elapsed_lock, row.get_f64('STATEMENT_TIME')!, row.get_f64('LOCK_WAIT_TIME')!
	}()
	_ := <-ready
	time.sleep(100 * time.millisecond)
	db.query('COMMIT')!
	elapsed_lock, statement_time, lock_wait_time := waiter.wait()!
	assert elapsed_lock >= 20 * time.millisecond
	assert lock_wait_time >= 0.02
	assert statement_time >= lock_wait_time
	assert db.query('SELECT x FROM t')!.rows[0].get_int('X')! == 4
}

// A SERIALIZABLE transaction keeps its pages in memory only while it has an
// exclusive deferral lock (see Storage.prepare_commit). A statement on a
// different connection that changes the database has a shared deferral lock.
// Until that statement ends, vsql writes the pages for each statement.
fn test_kept_pages_need_deferral_lock() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-kept-pages-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path := os.join_path(dir, 'test.vsql')

	mut db := open_database(path, isolation_test_options(0))!
	defer {
		db.close()
	}
	db.query('CREATE TABLE t (x INT)')!

	mut other := IsolationLock{
		path: deferral_path(path)
	}
	other.acquire(.shared, 0, 'busy')!
	db.query('START TRANSACTION ISOLATION LEVEL SERIALIZABLE')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	assert !db.catalog().storage.deferred
	other.close()

	db.query('INSERT INTO t (x) VALUES (2)')!
	assert db.catalog().storage.deferred
	db.query('COMMIT')!
	assert db.query('SELECT * FROM t')!.rows.len == 2
}
