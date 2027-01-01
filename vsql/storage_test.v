module vsql

// storage_test.v tests the parts of the file, the WAL, the B-tree and rows that
// SQL cannot get to. It also tests the panics for conditions that cannot
// occur.

import encoding.binary
import hash.crc32
import os

// A file cannot have more than 256 transactions at the same time, because its
// header has space for only 256.
fn test_too_many_transactions() {
	mut ids := TransactionIDs{}
	for i in 0 .. 256 {
		ids.add(u64(i + 1)) or { panic(err) }
	}

	ids.add(257) or {
		assert sqlstate_from_int(err.code()) == '0B000'
		assert err.msg() == 'invalid transaction initiation: max concurrent transactions reached'
		return
	}
	assert false, '257th transaction was added'
}

// Each error has a SQLSTATE, also an error that SQL did not cause, such as a
// file that is not a vsql database (E171).
fn test_sqlstate_for_other_errors() ! {
	assert header_error('nope'.bytes()) == 'XX001 not a vsql database, or it was created by a version of vsql before the file format had a magic number'

	mut data := new_header(4096).bytes()
	binary.big_endian_put_u16_at(mut data, file_format_version + 1, header_magic.len)
	assert header_error(data) == '0A000 database needs file format ${file_format_version + 1} to be read, but this version of vsql only supports up to ${file_format_version}, upgrade vsql to open it'

	binary.big_endian_put_u16_at(mut data, oldest_file_format_version - 1, header_magic.len)
	assert header_error(data) == '0A000 database uses file format ${oldest_file_format_version - 1}, which is older than this version of vsql supports (${oldest_file_format_version}), you will need to recreate it'

	data = new_header(4096).bytes()
	binary.big_endian_put_u32_at(mut data, 0, header_magic.len + 8)
	assert header_error(data) == 'XX001 invalid page size 0'

	mut db := open(':memory:')!
	db.add_catalog('FOO', ':memory:', default_connection_options())!
	mut got := ''
	db.add_catalog('FOO', ':memory:', default_connection_options()) or {
		got = '${sqlstate_from_int(err.code())} ${err.msg()}'
	}
	assert got == '42P04 duplicate catalog: FOO'

	got = ''
	create_plan(CommitStatement{}, map[string]Value{}, mut db) or {
		got = sqlstate_from_int(err.code())
	}
	assert got == 'XX000'

	// An error from the os module has no SQLSTATE, but one that already has a
	// SQLSTATE keeps it.
	assert sqlstate_from_int(io_error(error_with_code('no space left on device', 28)).code()) == '58030'
	assert sqlstate_from_int(io_error(sqlstate_22012()).code()) == '22012'
}

fn header_error(data []u8) string {
	new_header_from_bytes(data) or { return '${sqlstate_from_int(err.code())} ${err.msg()}' }

	return ''
}

// A page cannot be larger than 65535 bytes, because the Used field of the page
// header is a u16 (#519).
fn test_page_size_limits() ! {
	data := new_header(65536).bytes()
	assert header_error(data) == 'XX001 invalid page size 65536'

	for page_size in [16, 65536] {
		mut options := default_connection_options()
		options.page_size = page_size
		message := '54000 page size ${page_size} must be more than 16 and at most 65535 bytes'

		if _ := open_database(':memory:', options) {
			assert false, 'opened :memory: with a page size of ${page_size}'
		} else {
			assert '${sqlstate_from_int(err.code())} ${err.msg()}' == message
		}

		// vsql does not create the file.
		path := os.join_path(os.temp_dir(), 'vsql-sql-test-page-size-${os.getpid()}.vsql')
		if _ := open_database(path, options) {
			assert false, 'created a file with a page size of ${page_size}'
		} else {
			assert '${sqlstate_from_int(err.code())} ${err.msg()}' == message
		}
		assert !os.exists(path)
	}

	// The largest page holds a value that fills most of it.
	path := os.join_path(os.temp_dir(), 'vsql-sql-test-page-size-${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm(session_path(path)) or {}
	}
	mut options := default_connection_options()
	options.page_size = 65535
	mut db := open_database(path, options)!
	db.query('CREATE TABLE t (x VARCHAR(65000))')!
	db.query("INSERT INTO t (x) VALUES ('${'a'.repeat(60000)}')")!
	db.close()

	db = open_database(path, default_connection_options())!
	defer {
		db.close()
	}
	mut result := db.query('SELECT CHAR_LENGTH(x) AS l FROM t')!
	assert result.next()?.get_int('L')! == 60000
}

// A new file has pages of 16 KiB. A file with pages of 4 KiB (the default
// before v1.11) keeps them, and still opens and changes with the default
// options.
fn test_default_page_size() ! {
	assert default_connection_options().page_size == 16384

	path := os.join_path(os.temp_dir(), 'vsql-default-page-size-${os.getpid()}.vsql')
	old_path := os.join_path(os.temp_dir(), 'vsql-old-page-size-${os.getpid()}.vsql')
	defer {
		for name in [path, old_path] {
			os.rm(name) or {}
			os.rm(session_path(name)) or {}
		}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	db.close()
	mut file := os.open(path)!
	assert read_header(mut file)!.page_size == 16384
	file.close()

	mut options := default_connection_options()
	options.page_size = 4096
	db = open_database(old_path, options)!
	db.query('CREATE TABLE t (x INT PRIMARY KEY, s VARCHAR(100))')!
	db.query("INSERT INTO t (x, s) VALUES (1, 'one')")!
	db.close()

	db = open(old_path)!
	for i in 2 .. 200 {
		db.query("INSERT INTO t (x, s) VALUES (${i}, '${'x'.repeat(90)}')")!
	}
	mut result := db.query('SELECT COUNT(*) AS c, SUM(x) AS s FROM t')!
	row := result.next()?
	assert row.get_int('C')! == 199
	assert row.get_int('S')! == 19900
	db.close()
	file = os.open(old_path)!
	header := read_header(mut file)!
	file.close()
	assert header.page_size == 4096
	assert (os.file_size(old_path) - header_size) % 4096 == 0
}

// A cache_size of 0 reads every page from the file.
fn test_page_cache_off() ! {
	path := os.join_path(os.temp_dir(), 'vsql-sql-test-cache-off-${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm(session_path(path)) or {}
	}
	mut options := sql_test_options()
	options.cache_size = 0
	mut db := open_database(path, options)!
	defer {
		db.close()
	}
	db.query('CREATE TABLE t (x INT)')!
	for i in 0 .. 50 {
		db.query('INSERT INTO t (x) VALUES (${i})')!
	}
	mut result := db.query('SELECT COUNT(*) AS c FROM t')!
	assert result.next()?.get_int('C')! == 50
}

// full_fsync uses F_FULLFSYNC on macOS. The first statement starts a new log,
// which syncs the two files. The first connection to a file copies the log into
// it, which syncs it again.
fn test_full_fsync() ! {
	path := os.join_path(os.temp_dir(), 'vsql-sql-test-full-fsync-${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm(wal_path(path)) or {}
		os.rm(session_path(path)) or {}
		os.rm(isolation_path(path)) or {}
	}
	mut options := sql_test_options()
	options.full_fsync = true
	mut db := open_database(path, options)!
	db.query('CREATE TABLE t (x INT)')!
	for i in 0 .. 3 {
		db.query('INSERT INTO t (x) VALUES (${i})')!
	}
	db.close()

	db = open_database(path, options)!
	defer {
		db.close()
	}
	mut result := db.query('SELECT COUNT(*) AS c FROM t')!
	assert result.next()?.get_int('C')! == 3
}

// A statement that fails in a transaction removes the pages and keys that it
// added to the transaction. vsql does not copy them for each statement.
fn test_failed_statement_keeps_transaction_pages() ! {
	path := os.join_path(os.temp_dir(), 'vsql-transaction-pages-${os.getpid()}.vsql')
	defer {
		for file in [path, wal_path(path), session_path(path)] {
			os.rm(file) or {}
		}
	}

	mut db := open(path)!
	defer {
		db.close()
	}
	db.query('CREATE TABLE t (x INT, PRIMARY KEY (x))')!
	db.query('START TRANSACTION')!
	for x in 1 .. 21 {
		db.query('INSERT INTO t (x) VALUES (${x})')!
	}
	pages := db.catalog().storage.transaction_pages.clone()
	keys := db.catalog().storage.transaction_keys.clone()

	// vsql writes the first row before the second row fails.
	db.query('INSERT INTO t (x) VALUES (100), (1)') or {
		assert sqlstate_from_int(err.code()) == '23505'
	}
	assert db.catalog().storage.transaction_pages == pages
	assert db.catalog().storage.transaction_keys == keys

	db.query('INSERT INTO t (x) VALUES (100)')!
	assert db.catalog().storage.transaction_keys.len == keys.len + 1
	db.query('COMMIT')!
	assert db.query('SELECT * FROM t')!.rows.len == 21
}

// testsuite_begin runs the child function, and nothing else, in a child process
// on Windows (see run_in_child).
fn testsuite_begin() {
	name := os.getenv('VSQL_TEST_CHILD')
	if name != '' {
		child_function(name)()
		exit(0)
	}
}

fn test_panics() ! {
	mut code, mut stderr := run_in_child('catalog')!
	assert code in panic_exit_codes
	assert stderr.contains('unknown catalog: NOPE')

	code, stderr = run_in_child('catalog_for')!
	assert code in panic_exit_codes
	assert stderr.contains('unknown catalog: NOPE')

	code, stderr = run_in_child('page_add')!
	assert code in panic_exit_codes
	assert stderr.contains('page cannot fit object of 124 b in page using 16 b')
}

// crash_point stops the process at the call number in VSQL_CRASH_AT, without a
// flush (see cmd/tests/crash-recovery.sh).
fn test_crash_point() ! {
	code, stderr := run_in_child('crash_point')!
	assert code == 1
	assert stderr.contains('first crash point passed\n')
	assert !stderr.contains('second crash point passed')
}

// crc32_update reads 8 bytes at a time. Thus the test compares it with
// hash.crc32 for each length that has a different number of bytes after the
// last 8. It also compares a checksum that continues from a different
// checksum.
fn test_crc32_update() {
	mut data := []u8{}
	for i in 0 .. 100 {
		assert crc32_update(0, data) == crc32.sum(data)
		data << u8(i * 37 + 11)
	}
	for at in [0, 3, 8, 50, 100] {
		assert crc32_update(crc32_update(0, data[..at]), data[at..]) == crc32.sum(data)
	}
}

// log_has_statements and log_needs_recovery open the log at path to check it
// with wal_has_statements or wal_needs_recovery.
fn log_has_statements(path string) bool {
	mut wal := WalLog{
		path: wal_path(path)
	}
	wal.sync()
	defer {
		wal.file.close()
	}

	return wal_has_statements(mut wal)
}

fn log_needs_recovery(path string) bool {
	mut wal := WalLog{
		path: wal_path(path)
	}
	wal.sync()
	defer {
		wal.file.close()
	}

	return wal_needs_recovery(mut wal)
}

// vsql does not sync the database file for each statement. Thus, after a power
// failure, the file can be without statements that are in the log. To simulate
// this, the test puts back the file as it was on the disk.
fn test_wal_recovers_statements_lost_from_the_file() ! {
	path := os.join_path(os.temp_dir(), 'vsql-wal-${os.getpid()}.vsql')
	defer {
		for file in [path, wal_path(path), session_path(path)] {
			os.rm(file) or {}
		}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	db.close()

	// When vsql opens the file, it empties the log, so now the file has all of
	// the data.
	db = open(path)!
	assert !log_has_statements(path)
	on_disk := os.read_bytes(path)!

	db.query('INSERT INTO t (x) VALUES (1)')!
	db.query('INSERT INTO t (x) VALUES (2)')!
	assert log_has_statements(path)
	assert !log_needs_recovery(path)

	// vsql does not copy the log while there is a different connection. When
	// that connection closes, the log stays.
	mut other := open(path)!
	assert log_has_statements(path)
	other.close()
	assert log_has_statements(path)

	// The power fails now, before the last connection is closed (which removes
	// the log).
	log := os.read_bytes(wal_path(path))!
	db.close()
	assert !os.exists(wal_path(path))
	os.write_file_array(path, on_disk)!
	os.write_file_array(wal_path(path), log)!
	db = open(path)!
	assert !log_has_statements(path)
	assert db.query('SELECT * FROM t')!.rows.len == 2

	// vsql can use the log again.
	db.query('INSERT INTO t (x) VALUES (3)')!
	db.close()
	db = open(path)!
	assert db.query('SELECT * FROM t')!.rows.len == 3
	db.close()

	// vsql does not keep a log for a file that was deleted. The last connection
	// removes the log, so a process that stopped left this log.
	db = open(path)!
	db.query('INSERT INTO t (x) VALUES (4)')!
	stopped_log := os.read_bytes(wal_path(path))!
	db.close()
	os.rm(path)!
	os.write_file_array(wal_path(path), stopped_log)!
	db = open(path)!
	db.query('CREATE TABLE t (x INT)')!
	assert db.query('SELECT * FROM t')!.rows.len == 0
	db.close()
}

// The position after a large statement can be too large for the tail.
// Use the size without a large file, so the test also works on 32 bits.
fn test_wal_large_statement_tail() ! {
	path := os.join_path(os.temp_dir(), 'vsql-wal-tail-${os.getpid()}.vsql')
	mut file := os.open_file(path, 'wb+')!
	mut wal := WalLog{
		path: wal_path(path)
	}
	defer {
		file.close()
		wal.file.close()
		os.rm(wal.path) or {}
		os.rm(path) or {}
	}

	header := new_header(4096)
	pager := &FilePager{
		page_size: header.page_size
	}
	mut prepared := wal_prepare(mut file, path, mut wal, header, pager, false)!
	prepared.size = i64(max_i32) - prepared.tail
	assert prepared.next_tail() == max_i32
	prepared.size++
	assert prepared.next_tail() == 0
	prepared.size = i64(1) << 32
	assert prepared.next_tail() == 0
	wal_finish(mut file, path, mut prepared)!
	wal.finished(prepared)
	assert wal.tail == 0
	assert !wal_has_statements(mut wal)
	assert os.read_bytes(path)! == header.bytes()

	// If the sync fails, the statement stays committed and the log
	// still has it. Lose the copy in the database file, then recover.
	prepared = wal_prepare(mut file, path, mut wal, header, pager, false)!
	prepared.size = i64(1) << 32
	arm_fault('checkpoint_sync', 1)!
	wal_finish(mut file, path, mut prepared)!
	assert wal_needs_recovery(mut wal)
	file.seek(0, .start)!
	file.write([]u8{len: header_size})!
	file.flush()
	wal_recover(mut file, path, mut wal)!
	assert !wal_has_statements(mut wal)
	assert os.read_bytes(path)! == header.bytes()
}

// A log can have a new version of one page in each statement. Recovery
// must ignore the last version if its commit frame is not complete.
fn test_wal_copy_through_last_commit() ! {
	path := os.join_path(os.temp_dir(), 'vsql-wal-copy-${os.getpid()}.vsql')
	mut file := os.open_file(path, 'wb+')!
	mut log := os.open_file(wal_path(path), 'wb+')!
	defer {
		log.close()
		file.close()
		os.rm(wal_path(path)) or {}
		os.rm(path) or {}
	}

	_, _, empty := wal_read(mut log, wal_path(path))!
	assert empty == 0

	size := 512
	salt := u32(17)
	header := new_header(size).bytes()
	log.write(wal_header(salt, size, wal_state_committed, wal_header_size, salt))!
	mut checksum := salt
	for i in 1 .. 4 {
		page, next := wal_frame(wal_frame_page, 0, []u8{len: size, init: u8(i)}, checksum)
		log.write(page)!
		commit, last := wal_frame(wal_frame_commit, 1, header, next)
		if i == 3 {
			log.write(commit[..commit.len - 1])!
		} else {
			log.write(commit)!
		}
		checksum = last
	}
	log.flush()

	page_size, first, end := wal_read(mut log, wal_path(path))!
	assert page_size == size
	assert first == salt
	assert end == wal_header_size + 2 * (2 * wal_frame_header_size + size + header_size)
	wal_copy(mut file, path, mut log, page_size, first, end)!
	data := os.read_bytes(path)!
	assert data[..header_size] == header
	assert data[header_size..] == []u8{len: size, init: u8(2)}

	// The copy must also fail if it cannot read the commit frame again.
	mut code := ''
	wal_copy(mut file, path, mut log, page_size, first, end - 1) or {
		code = sqlstate_from_int(err.code())
	}
	assert code == '58030'

	// A newer version can use a different checksum. Check the version first.
	mut newer := wal_header(salt, size, wal_state_committed, wal_header_size, salt)
	binary.big_endian_put_u16_at(mut newer, wal_version + 1, wal_magic.len)
	wal_write_header(mut log, newer)!
	mut wal := WalLog{
		path: wal_path(path)
		file: log
	}
	wal_replay(mut file, path, mut wal) or { code = sqlstate_from_int(err.code()) }
	assert code == '0A000'
}

// When the last connection to a file closes, it removes the log, like SQLite
// removes its -wal file. A connection that is not the last connection keeps the
// log, because the other connections still use it.
fn test_last_connection_removes_log() ! {
	path := os.join_path(os.temp_dir(), 'vsql-wal-last-${os.getpid()}.vsql')
	defer {
		for file in [path, wal_path(path), session_path(path)] {
			os.rm(file) or {}
		}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	assert log_has_statements(path)
	db.close()
	assert !os.exists(wal_path(path))

	// A connection that only reads does not create the log.
	db = open(path)!
	assert db.query('SELECT * FROM t')!.rows.len == 1
	db.close()
	assert !os.exists(wal_path(path))

	mut first := open(path)!
	mut second := open(path)!
	first.query('INSERT INTO t (x) VALUES (2)')!
	first.close()
	assert log_has_statements(path)
	second.query('INSERT INTO t (x) VALUES (3)')!
	second.close()
	assert !os.exists(wal_path(path))

	// If vsql cannot remove the log, it keeps the log, and the next connection
	// copies it again.
	db = open(path)!
	db.query('INSERT INTO t (x) VALUES (4)')!
	arm_fault('remove_log', 1)!
	db.close()
	disarm_faults()
	assert log_has_statements(path)

	db = open(path)!
	assert !log_has_statements(path)
	assert db.query('SELECT * FROM t')!.rows.len == 4
	db.close()
	assert !os.exists(wal_path(path))
}

// The process stops after vsql syncs the database file, but before it removes
// the log. The next connection copies the log again, which does not change the
// file.
fn test_last_connection_stops_before_removing_log() ! {
	path := os.join_path(os.temp_dir(), 'vsql-wal-last-stops-${os.getpid()}.vsql')
	defer {
		for file in [path, wal_path(path), session_path(path)] {
			os.rm(file) or {}
		}
	}

	os.setenv('VSQL_TEST_REMOVE_LOG_PATH', path, true)
	code, stderr := run_in_child('remove_log')!
	os.unsetenv('VSQL_TEST_REMOVE_LOG_PATH')
	assert code == 1, stderr
	assert stderr.contains('closing\n')
	assert log_has_statements(path)

	mut db := open(path)!
	assert !log_has_statements(path)
	assert db.query('SELECT * FROM t')!.rows.len == 2
	db.close()
	assert !os.exists(wal_path(path))
}

// lock_files are the lock files next to the database file at path.
fn lock_files(path string) []string {
	return [session_path(path), isolation_path(path), isolation_queue_path(isolation_path(path)),
		deferral_path(path), isolation_queue_path(deferral_path(path))]
}

// The last connection to a file deletes its lock files, but not on Windows (see
// CatalogConnection.remove_lock_files). A connection that is not the last
// connection keeps them.
fn test_last_connection_removes_lock_files() ! {
	path := os.join_path(os.temp_dir(), 'vsql-lock-files-${os.getpid()}.vsql')
	defer {
		for file in [path, wal_path(path), '${path}.lock'] {
			os.rm(file) or {}
		}
		for file in lock_files(path) {
			os.rm(file) or {}
		}
	}

	// A SERIALIZABLE transaction that changes the database (when no other
	// transaction is active) creates all of the lock files.
	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	db.query('START TRANSACTION')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	db.query('COMMIT')!
	assert os.exists(session_path(path))
	assert os.exists(isolation_path(path))

	mut other := open(path)!
	db.close()
	assert os.exists(session_path(path))
	assert os.exists(isolation_path(path))
	assert other.query('SELECT * FROM t')!.rows.len == 1
	other.close()

	$if windows {
		assert os.exists(session_path(path))
	} $else {
		for file in lock_files(path) {
			assert !os.exists(file), file
		}
	}

	// vsql creates the files again when it needs them.
	db = open(path)!
	db.query('START TRANSACTION')!
	db.query('INSERT INTO t (x) VALUES (2)')!
	db.query('COMMIT')!
	assert db.query('SELECT * FROM t')!.rows.len == 2
	db.close()
}

// The last connection deletes the lock files (see
// CatalogConnection.remove_lock_files). A lock on a lock file after the delete
// is not the lock that other connections use. Thus vsql locks the new file (see
// lock_path_file). Windows keeps the lock files.
fn test_lock_on_deleted_file() ! {
	// The lock functions of this test exist only on other systems.
	$if !windows {
		path := os.join_path(os.temp_dir(), 'vsql-lock-deleted-${os.getpid()}.vsql')
		defer {
			for file in lock_files(path) {
				os.rm(file) or {}
			}
		}

		mut isolation := IsolationLock{
			path: isolation_path(path)
		}
		assert isolation.try_lock(.exclusive)!
		isolation.release()
		os.rm(isolation.path)!
		assert isolation.try_lock(.exclusive)!
		assert lock_is_path_file(isolation.file, isolation.path)
		isolation.close()

		// The session lock becomes exclusive on the deleted file, so this
		// connection cannot know if it is the only connection. Thus it gets
		// the shared lock on the new file.
		mut session := session_lock(session_path(path))!
		os.rm(session_path(path))!
		assert !session.try_exclusive()!
		assert lock_is_path_file(session.file, session_path(path))
		assert session.try_exclusive()!
		session.remove()
		assert !os.exists(session_path(path))
		session.close()

		// A lock file that vsql cannot open or lock.
		if _ := session_lock(os.join_path(path, 'missing', 'x.session')) {
			assert false
		} else {
			assert err.msg().starts_with('unable to open ')
		}
		mut file := os.File{}
		if _ := lock_path_file(mut file, session_path(path), 0) {
			assert false
		} else {
			assert err.msg().starts_with('cannot acquire lock on ')
		}
		file.close()
	}
}

// A statement in an explicit transaction does not sync the log if each page
// that it changes is one of these (see WalLog.can_skip_sync):
//
// - A page that already has a synced frame in the log.
// - A new page.
//
// This test simulates a power failure during the transaction, in a bad
// condition. The disk has none of the log after the last sync. It has the
// changed pages of the database file, but not the new pages.
fn test_wal_power_fails_during_transaction() ! {
	path := os.join_path(os.temp_dir(), 'vsql-wal-power-${os.getpid()}.vsql')
	copy := os.join_path(os.temp_dir(), 'vsql-wal-power-copy-${os.getpid()}.vsql')
	defer {
		for file in [path, wal_path(path), session_path(path), copy, wal_path(copy),
			session_path(copy)] {
			os.rm(file) or {}
		}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (x INT, s VARCHAR(40), PRIMARY KEY (x))')!
	for x in 1 .. 101 {
		db.query("INSERT INTO t (x, s) VALUES (${x * 10}, '${'a'.repeat(40)}')")!
	}
	db.close()

	// When vsql opens the file, it empties the log. Thus the transaction
	// changes pages that are not in the log yet. vsql must sync each of these
	// pages before a statement that does not sync can change it.
	db = open(path)!
	on_disk_len := os.file_size(path)
	// A SERIALIZABLE transaction keeps the pages in memory until it ends (see
	// Storage.prepare_commit), so the test uses READ COMMITTED.
	db.query('START TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	mut synced_tail := 0
	mut skipped := 0
	for x in 1 .. 101 {
		db.query("INSERT INTO t (x, s) VALUES (${x * 10 + 5}, '${'b'.repeat(40)}')")!
		log := db.catalog().storage.log
		if log.unsynced_pages.len == 0 {
			synced_tail = log.tail
		} else {
			skipped++
		}
	}
	assert skipped > 50

	os.write_file_array(copy, os.read_bytes(path)![..on_disk_len])!
	os.write_file_array(wal_path(copy), os.read_bytes(wal_path(path))![..synced_tail])!

	// The transaction rolls back, and an INSERT of the rows can occur again.
	mut other := open(copy)!
	mut rows := other.query('SELECT x FROM t')!.rows
	assert rows.len == 100
	for i, row in rows {
		assert row.get_int('X')! == (i + 1) * 10
	}
	for x in 1 .. 101 {
		other.query("INSERT INTO t (x, s) VALUES (${x * 10 + 5}, '${'c'.repeat(40)}')")!
	}
	assert other.query('SELECT * FROM t')!.rows.len == 200
	other.close()

	// COMMIT syncs the log.
	db.query('COMMIT')!
	assert db.catalog().storage.log.unsynced_pages.len == 0
	assert db.query('SELECT * FROM t')!.rows.len == 200
	db.close()
}

// The database file and the log stay open between statements. If a different
// program replaces or deletes a file while the connection is open, vsql must
// open it again. Windows does not let a program replace or delete an open file
// (see FileIdentity), so this cannot occur on Windows.
fn test_kept_files_are_replaced() ! {
	$if windows {
		return
	}

	path := os.join_path(os.temp_dir(), 'vsql-kept-${os.getpid()}.vsql')
	other_path := os.join_path(os.temp_dir(), 'vsql-kept-other-${os.getpid()}.vsql')
	defer {
		for file in [path, other_path] {
			for suffix in ['', '.wal', '.session', '.isolation', '.isolation.queue',
				'.isolation.deferred', '.lock'] {
				os.rm(file + suffix) or {}
			}
		}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!

	mut other := open(other_path)!
	other.query('CREATE TABLE t (x INT)')!
	other.query('INSERT INTO t (x) VALUES (2)')!
	other.query('INSERT INTO t (x) VALUES (3)')!

	// The test replaces the two files (with new inodes). The other connection
	// is still open, because when it closes, it removes its log.
	os.mv(other_path, path)!
	os.mv(wal_path(other_path), wal_path(path))!
	other.close()
	assert db.query('SELECT * FROM t')!.rows.len == 2
	db.query('INSERT INTO t (x) VALUES (4)')!
	assert db.query('SELECT * FROM t')!.rows.len == 3

	// vsql starts a log that was deleted again.
	os.rm(wal_path(path))!
	db.query('INSERT INTO t (x) VALUES (5)')!
	assert log_has_statements(path)
	assert db.query('SELECT * FROM t')!.rows.len == 4

	// After the file is deleted, vsql cannot use it.
	os.rm(path)!
	if _ := db.query('SELECT * FROM t') {
		assert false
	} else {
		assert err.msg().contains('unable to open')
	}
	db.close()
}

// If the copy of the log fails, or vsql cannot make the session lock shared
// again after the copy, the connection fails. But vsql can still open the
// file.
fn test_wal_recover_log_fails() ! {
	path := os.join_path(os.temp_dir(), 'vsql-wal-fails-${os.getpid()}.vsql')
	defer {
		for file in [path, wal_path(path), session_path(path)] {
			os.rm(file) or {}
		}
	}

	// vsql copies the log only if a process left it. If not, the last
	// connection removes it.
	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	arm_fault('remove_log', 1)!
	db.close()
	disarm_faults()

	for fault in ['recover', 'session_shared'] {
		arm_fault(fault, 1)!
		if _ := open(path) {
			assert false, fault
		}
		disarm_faults()

		db = open(path)!
		db.query('INSERT INTO t (x) VALUES (1)')!
		arm_fault('remove_log', 1)!
		db.close()
		disarm_faults()
	}

	db = open(path)!
	assert db.query('SELECT * FROM t')!.rows.len == 2
	db.close()
}

// A statement that writes recovers the write-ahead log itself, when no
// statement read the file before it. A prepared statement reads the file first
// (see PreparedStmt.resolve_names), but query() does not.
fn test_wal_recover_fails_for_write() ! {
	path := os.join_path(os.temp_dir(), 'vsql-wal-write-fails-${os.getpid()}.vsql')
	defer {
		for file in [path, wal_path(path), session_path(path)] {
			os.rm(file) or {}
		}
	}

	mut db := open(path)!
	defer {
		db.close()
	}
	db.query('CREATE TABLE t (x INT)')!
	arm_fault('checkpoint', 1)!
	db.query('INSERT INTO t (x) VALUES (1)')!
	disarm_faults()

	arm_fault('recover', 1)!
	assert query_error(mut db, 'INSERT INTO t (x) VALUES (2)') == '58030 recover failed (fault injected by test)'
	disarm_faults()
	assert db.query('SELECT * FROM t')!.rows.len == 1
}

// A COMMIT that changes two files writes the pages of the two files before it
// commits one of them. Thus, if vsql cannot write the second file, the first
// file also rolls back (#942). The create_catalog directive makes only catalogs
// in memory, so this needs a direct test. There is still a gap between the
// commit of one file and the next file (see commit_catalogs).
fn test_commit_catalogs_faults() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-commit-catalogs-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path_a := os.join_path(dir, 'a.vsql')
	path_b := os.join_path(dir, 'b.vsql')

	mut b := open_database(path_b, default_connection_options())!
	b.query('CREATE TABLE t (x INT)')!
	b.close()

	mut db := open_database(path_a, default_connection_options())!
	defer {
		db.close()
	}
	db.query('CREATE TABLE t (x INT)')!
	// Each catalog of a connection needs its own mutex.
	db.add_catalog('b', path_b, default_connection_options())!
	defer {
		disarm_faults()
	}

	// vsql writes the pages of a, but does not commit them, when it cannot
	// write b.
	db.query('START TRANSACTION')!
	db.query('INSERT INTO "a".public.t (x) VALUES (1)')!
	db.query('INSERT INTO "b".public.t (x) VALUES (1)')!
	arm_fault('wal_write', 2)!
	assert query_error(mut db, 'COMMIT') == '40V01 transaction rollback: wal_write failed (fault injected by test)'
	assert !db.in_transaction()
	assert db.query('SELECT * FROM "a".public.t')!.rows.len == 0
	assert db.query('SELECT * FROM "b".public.t')!.rows.len == 0

	// This is the gap: a commits before b cannot add its commit frame.
	db.query('START TRANSACTION')!
	db.query('INSERT INTO "a".public.t (x) VALUES (2)')!
	db.query('INSERT INTO "b".public.t (x) VALUES (2)')!
	arm_fault('wal_torn_frame', 2)!
	assert query_error(mut db, 'COMMIT') == '40V01 transaction rollback: wal_torn_frame failed (fault injected by test)'
	assert !db.in_transaction()
	assert db.query('SELECT * FROM "a".public.t')!.rows.len == 1
	assert db.query('SELECT * FROM "b".public.t')!.rows.len == 0

	// The two files can still change.
	db.query('START TRANSACTION')!
	db.query('INSERT INTO "a".public.t (x) VALUES (3)')!
	db.query('INSERT INTO "b".public.t (x) VALUES (3)')!
	db.query('COMMIT')!
	assert db.query('SELECT * FROM "a".public.t')!.rows.len == 2
	assert db.query('SELECT * FROM "b".public.t')!.rows.len == 1
}

// expire returns -1 when there is no object with the key and tid.
fn test_btree_expire_missing_object() ! {
	mut btree := new_btree(new_memory_pager(), 256)
	btree.add(new_page_object('a'.bytes(), 1, 0, 'x'.bytes()))!

	assert btree.expire('b'.bytes(), 1, 2)! == -1
	assert btree.expire('a'.bytes(), 2, 3)! == -1
	assert btree.expire('a'.bytes(), 1, 2)! >= 0
}

// A merge of the values of two rows (such as for a join) keeps the order of the
// keys. A value of the second row replaces the value with the same key.
fn test_row_data_merged() {
	a := new_row_data_from_map({
		'X': new_integer_value(1)
		'Y': new_integer_value(2)
	})
	b := new_row_data_from_map({
		'Y': new_integer_value(3)
		'Z': new_integer_value(4)
	})
	merged := a.merged(b)
	assert merged.keys == ['X', 'Y', 'Z']
	assert merged.values.map(it.int_value()) == [i64(1), 3, 4]
	assert a.value('Y').int_value() == 2
}

// The rows of a RowMerger share their keys while the keys of the rows that it
// merges stay the same.
fn test_row_merger() {
	a := new_row_data_from_map({
		'T.X': new_integer_value(1)
	})
	b := new_row_data_from_map({
		'U.Y': new_integer_value(2)
	})
	c := new_row_data_from_map({
		'U.Y': new_integer_value(3)
	})
	mut m := RowMerger{}
	first := m.merge(a, b)
	second := m.merge(a, c)
	assert first.keys == ['T.X', 'U.Y']
	assert first.values.map(it.int_value()) == [i64(1), 2]
	assert second.values.map(it.int_value()) == [i64(1), 3]
	assert unsafe { first.keys.data == second.keys.data }

	d := new_row_data_from_map({
		'V.Z': new_integer_value(4)
	})
	third := m.merge(a, d)
	assert third.keys == ['T.X', 'V.Z']
	assert first.keys == ['T.X', 'U.Y']
}

// A row has only the columns that the table had when vsql wrote it, so the
// columns after them are NULL.
fn test_row_with_fewer_columns() ! {
	x := Column{
		name: Identifier{
			entity_name:     'T'
			sub_entity_name: 'X'
		}
		typ:  new_type('INTEGER', 0, 0)
	}
	y := Column{
		name: Identifier{
			entity_name:     'T'
			sub_entity_name: 'Y'
		}
		typ:  new_type('INTEGER', 0, 0)
	}

	row := new_row({
		'X': new_integer_value(123)
	})
	data := row.bytes(Table{ columns: [x] })!
	read := new_row_from_bytes(Table{ columns: [x, y] }, data, 1)

	assert read.data.value(x.name.id()).int_value() == 123
	assert read.data.value(y.name.id()).is_null
	assert read.data.value(y.name.id()).typ.typ == .is_integer
}

// The maximum size of a row is a little less than 2 GB, which is too much
// memory for a test. Thus the test uses a smaller limit. vsql examines the size
// only for strings.
fn test_row_too_big() ! {
	x := Column{
		name: Identifier{
			entity_name:     'T'
			sub_entity_name: 'X'
		}
		typ:  new_type('CHARACTER VARYING', 10, 0)
	}
	row := new_row({
		'X': new_varchar_value('abcdef')
	})
	table := Table{
		columns: [x]
	}

	// The row ID length (2), column count (2), NULL indicator (1), string
	// length (4) and string (6).
	assert row.bytes_with_limit(table, 15)!.len == 15
	row.bytes_with_limit(table, 14) or {
		assert sqlstate_from_int(err.code()) == '54000'
		assert err.msg() == 'row is bigger than the maximum of 14 bytes'
		return
	}
	assert false
}

// old_sequence is a sequence from a version of vsql that used the range of a
// BIGINT as its implicit MINVALUE and MAXVALUE.
fn old_sequence(definition string, current_value i64, unused bool) !Sequence {
	mut value := new_empty_bytes()
	value.write_i64(current_value)
	if unused {
		value.write_bool(false)
		value.write_bool(true)
	}

	return new_sequence_from_bytes('CREATE SEQUENCE "PUBLIC"."S"\n  ${definition}'.bytes(),
		value.bytes(), 0)
}

// vsql cannot now create a foreign key of a datetime without a time zone that
// references a datetime with a time zone. But a file can already have one. vsql
// compares its value in the session time zone.
fn test_old_foreign_key_time_zone() {
	value := new_time_value('12:00:00')!
	assert key_type_value(value, .is_time_with_time_zone, 300).time_value().time_zone == 300
	assert key_type_value(value, .is_time_without_time_zone, 300).time_value().time_zone == 0
}

// An old sequence (see old_sequence) uses the new implicit limits only if all
// of its values are in them. If not, it keeps the range of a BIGINT.
fn test_old_sequence_implicit_limits() ! {
	// The values are in the new implicit limits, so the sequence uses them.
	mut s := old_sequence('START WITH 5\n  INCREMENT BY 1', 4, true)!
	assert !s.has_min_value && !s.has_max_value
	assert s.min() == 1

	// An unused sequence with a START WITH less than 1 can continue down to the
	// smallest BIGINT.
	s = old_sequence('START WITH -5\n  INCREMENT BY 1', -6, true)!
	assert s.min() == min_i64 && s.max() == max_i64
	assert s.next()!.current_value == -5

	// A descending sequence that started at the old default of 1.
	s = old_sequence('START WITH 1\n  INCREMENT BY -1', 0, false)!
	assert s.min() == min_i64 && s.max() == max_i64
	assert s.next()!.current_value == -1

	// The current value of a used sequence is outside the new implicit limits,
	// but the START WITH is not.
	s = old_sequence('START WITH -5\n  INCREMENT BY -1', 3, false)!
	assert s.max() == max_i64
	assert s.next()!.current_value == 2
}

// The entries of an index are in the order of the values, and then by row ID.
// NULL is first, and then the values go from low to high. For DESC, the values
// go from high to low, and NULL is last.
fn test_index_entry_order() {
	table := Table{
		columns: [Column{
			name: Identifier{
				sub_entity_name: 'A'
			}
			typ:  Type{ typ: .is_integer }
		}]
	}
	values := [Value{
		typ:     Type{ typ: .is_integer }
		is_null: true
	}, new_integer_value(-5), new_integer_value(0), new_integer_value(7)]
	for desc in [false, true] {
		index := Index{
			id:      1
			columns: [IndexColumn{'A', desc}]
		}
		mut keys := []string{}
		for i, value in values {
			keys << index.entry_key(table, Row{
				id:   [u8(9 - i)]
				data: new_row_data_from_map({
					'A': value
				})
			}) or { panic(err) }.hex()
		}
		mut sorted := keys.clone()
		sorted.sort()
		assert sorted == if desc { keys.reverse() } else { keys }
	}
}

// The changes that stay after a ROLLBACK TO SAVEPOINT are in the file after it
// closes and opens again.
fn test_savepoint_persists() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-savepoint-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path := os.join_path(dir, 'test.vsql')

	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	db.query('START TRANSACTION')!
	db.query('INSERT INTO t (x) VALUES (2)')!
	db.query('SAVEPOINT s')!
	db.query('INSERT INTO t (x) VALUES (3)')!
	db.query('UPDATE t SET x = 10 WHERE x = 1')!
	db.query('ROLLBACK TO SAVEPOINT s')!
	db.query('COMMIT')!
	db.close()

	mut db2 := open(path)!
	assert db2.query('SELECT x FROM t')!.rows.map(it.get_int('X') or { 0 }) == [1, 2]
	db2.close()
}

// A catalog that joins a transaction has nothing to undo from before it joined.
fn test_savepoint_add_catalog() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE t (x INT)')!
	db.query('START TRANSACTION')!
	db.query('SAVEPOINT s')!
	db.add_catalog('OTHER', ':memory:', default_connection_options())!
	db.query('CREATE TABLE other.public.t2 (x INT)')!
	db.query('ROLLBACK TO SAVEPOINT s')!
	db.query('SELECT * FROM other.public.t2') or {
		assert sqlstate_from_int(err.code()) == '42P01'
		db.query('ROLLBACK')!
		return
	}
	assert false
}
