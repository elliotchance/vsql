// replication_online_test.v tests the apply of a replication batch while
// connections read the replica (see apply_replication_batch_online).

module vsql

import os
import sync
import time

// online_test_dir makes a new directory for the files of a test, and returns
// it with the paths of a primary and its replica.
fn online_test_dir(name string) !(string, string, string) {
	dir := os.join_path(os.vtmp_dir(), 'vsql_online_${name}_${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!

	return dir, os.join_path(dir, 'primary.vsql'), os.join_path(dir, 'replica.vsql')
}

// online_test_options returns the options of a connection to a replica. The
// connections of a file in the same process must share the mutex (see
// ConnectionOptions.mutex).
fn online_test_options(mutex &sync.RwMutex) ConnectionOptions {
	mut options := default_connection_options()
	options.replica = true
	options.mutex = mutex

	return options
}

// online_test_create_primary makes the primary with the statements, and closes
// it, so it has no log.
fn online_test_create_primary(primary string, statements []string) ! {
	mut db := open(primary)!
	for statement in statements {
		db.query(statement)!
	}
	db.close()
}

// online_test_copy copies the database file of the primary (without a log) to
// the replica.
fn online_test_copy(primary string, replica string) ! {
	os.write_file_array(replica, os.read_bytes(primary)!)!
}

// online_test_values returns the values of column X of table t, in order.
fn online_test_values(mut db Connection) ![]int {
	result := db.query('SELECT x FROM t ORDER BY x')!
	mut values := []int{}
	for row in result {
		values << row.get_int('X')!
	}

	return values
}

// online_test_reader reads the count of table t until the stop file exists. It
// returns the number of counts that are not before or after (with -1 for an
// error), so the test checks it after it waits for the thread.
fn online_test_reader(path string, options ConnectionOptions, stop string, ready string, before int, after int) int {
	mut db := open_database(path, options) or { return -1 }
	defer {
		db.close()
	}
	os.write_file(ready, '') or { return -1 }

	mut bad := 0
	for !os.exists(stop) {
		result := db.query('SELECT COUNT(*) AS n FROM t') or { return -1 }
		mut n := -1
		for row in result {
			n = row.get_int('N') or { return -1 }
		}
		if n != before && n != after {
			bad++
		}
		time.sleep(time.millisecond)
	}

	return bad
}

// A reader connection stays open while a sync applies a batch. The reader sees
// the rows before the batch, then the rows and the schema after it.
fn test_apply_replication_batch_online_with_reader() ! {
	dir, primary, replica := online_test_dir('reader')!
	defer {
		os.rmdir_all(dir) or {}
	}

	online_test_create_primary(primary, ['CREATE TABLE t (x INT)', 'INSERT INTO t (x) VALUES (1)',
		'INSERT INTO t (x) VALUES (2)'])!
	online_test_copy(primary, replica)!

	mutex := sync.new_rwmutex()
	options := online_test_options(mutex)
	mut reader := open_database(replica, options)!
	defer {
		reader.close()
	}
	mut applier := open_database(replica, options)!
	defer {
		applier.close()
	}
	assert online_test_values(mut reader)! == [1, 2]

	// The primary changes the data and the schema after the replica was
	// copied.
	mut primary_db := open(primary)!
	primary_db.query('INSERT INTO t (x) VALUES (3)')!
	primary_db.query('CREATE TABLE u (y INT)')!
	primary_db.query('INSERT INTO u (y) VALUES (7)')!
	batch := replication_batch(primary) or { panic('the log has no committed statements') }
	primary_db.close()

	apply_replication_batch_online(mut applier, batch)!

	// The reader reads the new header and schema at its next statement.
	assert online_test_values(mut reader)! == [1, 2, 3]
	result := reader.query('SELECT y FROM u')!
	mut y := 0
	for row in result {
		y = row.get_int('Y')!
	}
	assert y == 7
	// The applier read them in the apply.
	assert online_test_values(mut applier)! == [1, 2, 3]
	for row in applier.query('SELECT y FROM u')! {
		assert row.get_int('Y')! == 7
	}
}

// A replica connection rejects every statement that changes the database,
// also in a transaction that asks for READ WRITE.
fn test_replica_rejects_writes() ! {
	dir, primary, replica := online_test_dir('read_only')!
	defer {
		os.rmdir_all(dir) or {}
	}

	online_test_create_primary(primary, ['CREATE TABLE t (x INT)', 'INSERT INTO t (x) VALUES (1)',
		'CREATE SEQUENCE s'])!
	online_test_copy(primary, replica)!

	mutex := sync.new_rwmutex()
	mut db := open_database(replica, online_test_options(mutex))!
	defer {
		db.close()
	}

	writes := ['INSERT INTO t (x) VALUES (2)', 'UPDATE t SET x = 2', 'DELETE FROM t',
		'CREATE TABLE u (y INT)', 'DROP TABLE t', 'SELECT NEXT VALUE FOR s']
	for statement in writes {
		db.query(statement) or {
			assert sqlstate_from_int(err.code()) == '25006', '${statement}: ${err}'
			continue
		}
		assert false, 'the replica ran ${statement}'
	}

	db.query('START TRANSACTION READ WRITE')!
	db.query('INSERT INTO t (x) VALUES (2)') or {
		assert sqlstate_from_int(err.code()) == '25006'
	}
	db.query('ROLLBACK')!

	assert online_test_values(mut db)! == [1]
}

// The header of a batch can have an active transaction of the primary, because
// the log of a statement is synced before the transaction commits. The apply
// keeps it active: it is not a crashed transaction of this process, so a
// statement on the replica must not roll it back (see Storage.recover).
fn test_apply_replication_batch_online_keeps_primary_transactions() ! {
	dir, primary, replica := online_test_dir('active')!
	defer {
		os.rmdir_all(dir) or {}
	}

	online_test_create_primary(primary, ['CREATE TABLE t (x INT)', 'INSERT INTO t (x) VALUES (1)'])!
	online_test_copy(primary, replica)!

	mutex := sync.new_rwmutex()
	mut db := open_database(replica, online_test_options(mutex))!
	defer {
		db.close()
	}

	mut primary_db := open(primary)!
	defer {
		primary_db.close()
	}
	primary_db.query('START TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	primary_db.query('INSERT INTO t (x) VALUES (2)')!
	primary_catalog := primary_db.catalogs[primary_db.current_catalog] or {
		panic('no catalog')
	}
	primary_tid := primary_catalog.storage.transaction_id
	assert primary_tid > 2
	batch := replication_batch(primary) or { panic('the log has no committed statements') }

	apply_replication_batch_online(mut db, batch)!

	mut catalog := db.catalogs[db.current_catalog] or { panic('no catalog') }
	schema_version := catalog.storage.header.schema_version
	assert catalog.storage.header.active_transaction_ids.exists(primary_tid)
	// The row of the active transaction is invisible, like on the primary.
	assert online_test_values(mut db)! == [1]

	// A write fails, and it does not recover (roll back) the transaction of the
	// primary, which removes its row and changes the schema version.
	if _ := db.query('INSERT INTO t (x) VALUES (3)') {
		assert false, 'the replica accepted a write'
	} else {
		assert sqlstate_from_int(err.code()) == '25006'
	}
	assert online_test_values(mut db)! == [1]
	assert catalog.storage.header.active_transaction_ids.exists(primary_tid)
	assert catalog.storage.header.schema_version == schema_version

	// The transaction of the primary rolls back, and the replica follows it.
	primary_db.query('ROLLBACK')!
	next := replication_batch(primary) or { panic('the log has no committed statements') }
	apply_replication_batch_online(mut db, next)!
	assert online_test_values(mut db)! == [1]
}

// Readers on their own connections read the replica while a batch is applied.
// Each count is the count before the batch or after it, never a part of it.
fn test_apply_replication_batch_online_concurrent_readers() ! {
	dir, primary, replica := online_test_dir('concurrent')!
	defer {
		os.rmdir_all(dir) or {}
	}

	online_test_create_primary(primary, ['CREATE TABLE t (x INT)', 'INSERT INTO t (x) VALUES (1)',
		'INSERT INTO t (x) VALUES (2)'])!
	online_test_copy(primary, replica)!

	mutex := sync.new_rwmutex()
	options := online_test_options(mutex)
	mut applier := open_database(replica, options)!
	defer {
		applier.close()
	}

	stop := os.join_path(dir, 'stop')
	readers := 2
	mut handles := []thread int{}
	for i in 0 .. readers {
		ready := os.join_path(dir, 'ready_${i}')
		handles << spawn online_test_reader(replica, options, stop, ready, 2, 3)
	}
	for i in 0 .. readers {
		ready := os.join_path(dir, 'ready_${i}')
		mut waited := 0
		for !os.exists(ready) {
			time.sleep(time.millisecond)
			waited++
			assert waited < 60_000, 'a reader did not start'
		}
	}

	mut primary_db := open(primary)!
	primary_db.query('INSERT INTO t (x) VALUES (3)')!
	batch := replication_batch(primary) or { panic('the log has no committed statements') }
	primary_db.close()
	apply_replication_batch_online(mut applier, batch)!

	os.write_file(stop, '')!
	bad := handles.wait()
	for n in bad {
		assert n == 0, 'a reader saw a count that is not 2 or 3'
	}
}
