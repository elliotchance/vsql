module vsql

import os
import os.filelock
import sync
import time

const connection_test_verbose = os.getenv('VERBOSE') != ''

fn test_concurrent_writes() ! {
	file_name := 'test_concurrent_writes.vsql'
	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	// When more than one goroutine calls open_database() for the same file,
	// they must use the same mutex (see ConnectionOptions.mutex).
	mut options := default_connection_options()
	options.mutex = sync.new_rwmutex()

	// Each INSERT waits for the other connections' transactions, which can take
	// longer than the default lock_timeout on a slow machine.
	options.lock_timeout = time.minute

	mut db := open_database(file_name, options)!
	db.query('CREATE TABLE foo (x INT)')!

	mut waits := []thread{}
	for i in 0 .. 10 {
		waits << spawn fn (file_name string, i int, options ConnectionOptions) {
			mut db := open_database(file_name, options) or { panic(err) }
			for j in 0 .. 100 {
				if connection_test_verbose {
					println('${i}.${j}: INSERT start')
				}
				db.query('INSERT INTO foo (x) VALUES (1)') or { panic(err) }
				if connection_test_verbose {
					println('${i}.${j}: INSERT done')
				}
			}
		}(file_name, i, options)
	}
	waits.wait()

	result := db.query('SELECT * FROM foo')!
	mut total := 0
	for row in result {
		total += row.get_int('X')!
	}

	assert total == 1000
}

fn test_datetime_types_survive_reopen() ! {
	file_name := 'test_datetime_types_survive_reopen.vsql'
	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	mut db := open(file_name)!
	db.query('CREATE TABLE t (x TIMESTAMP WITH TIME ZONE, y TIME WITH TIME ZONE, z TIMESTAMP(3), w TIME(2))')!
	db.query("INSERT INTO t (x, y, z, w) VALUES (TIMESTAMP '2022-06-30 21:47:32+05:00', TIME '01:02:03+05:00', TIMESTAMP '2022-06-30 21:47:32.123', TIME '01:02:03.45')")!

	// A new connection reads the table definition back from the file.
	mut db2 := open(file_name)!
	result := db2.query('SELECT * FROM t')!
	mut rows := 0
	for row in result {
		rows++
		assert row.get_string('X')! == '2022-06-30T21:47:32.000000+0500'
		assert row.get_string('Y')! == '01:02:03+0500'
		assert row.get_string('Z')! == '2022-06-30T21:47:32.123'
		assert row.get_string('W')! == '01:02:03.45'
	}
	assert rows == 1
}

fn test_row_ids_survive_reopen() ! {
	file_name := 'test_row_ids_survive_reopen.vsql'
	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	// Many quick INSERTs must not make the same row ID two times. Also, vsql
	// must not give a new row the row ID of a row that was rolled back.
	mut db := open(file_name)!
	db.query('CREATE TABLE t (x INT)')!
	for i in 0 .. 100 {
		db.query('INSERT INTO t (x) VALUES (${i})')!
	}
	db.query('START TRANSACTION')!
	db.query('INSERT INTO t (x) VALUES (-1)')!
	db.query('ROLLBACK')!

	// A new connection continues from the last row ID in the file.
	mut db2 := open(file_name)!
	db2.query('INSERT INTO t (x) VALUES (100)')!

	mut f := os.open(file_name)!
	header := read_header(mut f)!
	f.close()
	assert header.row_id == 102

	mut xs := []int{}
	for row in db2.query('SELECT * FROM t')! {
		xs << row.get_int('X')!
	}
	assert xs == []int{len: 101, init: index}
}

fn test_duplicate_column_names() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE a (id INT)')!
	db.query('CREATE TABLE b (id INT)')!
	db.query('INSERT INTO a (id) VALUES (1)')!
	db.query('INSERT INTO b (id) VALUES (2)')!

	result := db.query('SELECT a.id, b.id FROM a JOIN b ON TRUE')!
	assert result.columns.map(it.name.sub_entity_name) == ['ID', 'ID']
	for row in result {
		// get returns the first column with the name.
		assert row.get_int('ID')! == 1
		assert row.get_column(result.columns[0])!.int_value() == 1
		assert row.get_column(result.columns[1])!.int_value() == 2
	}
}

// open_small_pages opens a new file with pages of 4 KiB (the default before
// v1.11). Then the rows of a few hundred bytes of the tests below split pages.
fn open_small_pages(file_name string) !&Connection {
	mut options := default_connection_options()
	options.page_size = 4096
	return open_database(file_name, options)
}

fn test_empty_pages_after_rollback() ! {
	file_name := 'test_empty_pages_after_rollback.vsql'
	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	// A ROLLBACK of sufficient rows leaves some empty leaf pages in the
	// B-tree.
	mut db := open_small_pages(file_name)!
	db.query('CREATE TABLE t (id INT NOT NULL, s VARCHAR(200), PRIMARY KEY (id))')!
	db.query('START TRANSACTION')!
	for i in 0 .. 60 {
		db.query("INSERT INTO t (id, s) VALUES (${i}, '${'y'.repeat(100)}')")!
	}
	db.query('ROLLBACK')!

	mut result := db.query('SELECT COUNT(*) FROM t')!
	assert (result.next() or { return error('no rows') }).get_int('COL1')! == 0
}

fn test_split_with_stale_parent_key() ! {
	file_name := 'test_split_with_stale_parent_key.vsql'
	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	// When vsql deletes the first row of a page, the old key stays in the
	// parent. A new first row that splits the page must replace that key. If
	// it adds a second key for the same page, the page shows two times.
	mut db := open_small_pages(file_name)!
	db.query('CREATE TABLE t (id INT NOT NULL, s VARCHAR(1000), PRIMARY KEY (id))')!
	for i in 2 .. 41 {
		db.query("INSERT INTO t (id, s) VALUES (${i}, '${'y'.repeat(200)}')")!
	}
	db.query('DELETE FROM t WHERE id = 2')!
	db.query("INSERT INTO t (id, s) VALUES (1, '${'y'.repeat(1000)}')")!

	mut result := db.query('SELECT COUNT(*) FROM t')!
	assert (result.next() or { return error('no rows') }).get_int('COL1')! == 39
}

fn test_rollback_after_split() ! {
	file_name := 'test_rollback_after_split.vsql'
	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	// The INSERTs that are rolled back split pages, so some of the rows are on
	// the new pages of the split. ROLLBACK must also remove those rows.
	mut db := open_small_pages(file_name)!
	db.query('CREATE TABLE t (id INT NOT NULL, s VARCHAR(900), PRIMARY KEY (id))')!
	for i in 0 .. 10 {
		db.query("INSERT INTO t (id, s) VALUES (${i}, '${'y'.repeat(300)}')")!
	}
	db.query('START TRANSACTION')!
	for i in 0 .. 30 {
		db.query("INSERT INTO t (id, s) VALUES (${100 + i * 7 % 30}, '${'z'.repeat(800)}')")!
	}
	db.query('ROLLBACK')!

	mut result := db.query('SELECT COUNT(*) FROM t')!
	assert (result.next() or { return error('no rows') }).get_int('COL1')! == 10
}

fn test_large_rows() ! {
	file_name := 'test_large_rows.vsql'
	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	// The B-tree moves a row that is larger than half a page to blob storage.
	// When vsql reads the row, it must put the parts together again.
	mut db := open_small_pages(file_name)!
	db.query('CREATE TABLE t (id INT NOT NULL, s VARCHAR(20000), PRIMARY KEY (id))')!
	db.query("INSERT INTO t (id, s) VALUES (1, '${'a'.repeat(5000)}')")!
	db.query("INSERT INTO t (id, s) VALUES (2, '${'b'.repeat(100)}')")!

	db.query('START TRANSACTION')!
	db.query("UPDATE t SET s = '${'c'.repeat(12000)}' WHERE id = 1")!
	db.query("UPDATE t SET s = '${'d'.repeat(9000)}' WHERE id = 1")!
	db.query("UPDATE t SET s = '${'e'.repeat(3000)}' WHERE id = 2")!
	db.query('COMMIT')!

	db.query('START TRANSACTION')!
	db.query("UPDATE t SET s = '${'f'.repeat(7000)}' WHERE id = 1")!
	db.query('DELETE FROM t WHERE id = 2')!
	db.query('ROLLBACK')!

	db = open(file_name)!
	mut result := db.query('SELECT id, CHAR_LENGTH(s), SUBSTRING(s FROM 1 FOR 1) FROM t')!
	mut rows := []string{}
	for row in result {
		rows << '${row.get_int('ID')!} ${row.get_int('COL2')!} ${row.get_string('COL3')!}'
	}
	assert rows == ['1 9000 d', '2 3000 e']

	// A DELETE of the rows also removes their blobs.
	db.query('DELETE FROM t')!
	mut f := os.open(file_name)!
	defer {
		f.close()
	}
	mut pager := new_file_pager(mut f, 4096, 0, 0)!
	for i in 0 .. pager.total_pages() {
		page := pager.fetch_page(i)!
		if page.kind == kind_leaf {
			for object in page.objects() {
				assert object.key[0] !in [`B`, `F`, `R`]
			}
		}
	}
}

fn test_split_into_three_pages() ! {
	file_name := 'test_split_into_three_pages.vsql'
	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	// The UPDATE adds a second version of the middle row to a full page. The
	// two versions must stay on the same page. The other rows do not fit with
	// them, so vsql must split the page into three pages.
	mut db := open(file_name)!
	db.query('CREATE TABLE t (id INT NOT NULL, s VARCHAR(2000), PRIMARY KEY (id))')!
	db.query("INSERT INTO t (id, s) VALUES (1, '${'a'.repeat(800)}')")!
	db.query("INSERT INTO t (id, s) VALUES (2, '${'b'.repeat(1900)}')")!
	db.query("INSERT INTO t (id, s) VALUES (3, '${'c'.repeat(800)}')")!
	db.query('START TRANSACTION')!
	db.query("UPDATE t SET s = '${'d'.repeat(1900)}' WHERE id = 2")!
	db.query('COMMIT')!

	db = open(file_name)!
	mut result := db.query('SELECT id, CHAR_LENGTH(s), SUBSTRING(s FROM 1 FOR 1) FROM t')!
	mut rows := []string{}
	for row in result {
		rows << '${row.get_int('ID')!} ${row.get_int('COL2')!} ${row.get_string('COL3')!}'
	}
	assert rows == ['1 800 a', '2 1900 d', '3 800 c']
}

fn test_virtual_table_where() ! {
	mut db := open(':memory:')!
	db.create_virtual_table('CREATE VIRTUAL TABLE foo (num INT, word VARCHAR(32))', fn (mut t VirtualTable) ! {
		t.next_values([new_integer_value(1), new_varchar_value('hi')])
		t.next_values([new_integer_value(2), new_varchar_value('there')])
		t.done()
	})!

	mut result := db.query('SELECT word FROM foo WHERE num = 2')!
	mut words := []string{}
	for row in result {
		words << row.get_string('WORD')!
	}
	assert words == ['there']
}

// test_virtual_table_operation_str tests the text of the step that reads a
// virtual table. EXPLAIN does not use it, but each PlanOperation has one.
fn test_virtual_table_operation_str() ! {
	mut db := open(':memory:')!
	db.create_virtual_table('CREATE VIRTUAL TABLE foo (num INT)', fn (mut t VirtualTable) ! {
		t.done()
	})!

	mut texts := []string{}
	for id, table in db.catalog().virtual_tables {
		texts << VirtualTableOperation{id, table, none, db, StepStats{}}.str()
	}
	assert texts.filter(it.starts_with('VIRTUAL TABLE ') && it.contains('FOO')).len == 1
}

fn test_random_updates() ! {
	file_name := 'test_random_updates.vsql'
	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	// UPDATEs that split pages must not lose a row or its value. This is a
	// simple LCG so the sequence of statements is always the same.
	mut db := open(file_name)!
	db.query('CREATE TABLE t (id INT NOT NULL, v INT, s VARCHAR(400), PRIMARY KEY (id))')!
	mut expected := map[int]int{}
	mut seed := u32(1)
	for _ in 0 .. 1500 {
		seed = seed * 1103515245 + 12345
		id := int(seed >> 16) % 81
		seed = seed * 1103515245 + 12345
		len := 10 + int(seed >> 16) % 290
		v := int(seed >> 8) % 1000
		if id in expected {
			result := db.query("UPDATE t SET v = ${v}, s = '${'q'.repeat(len)}' WHERE id = ${id}")!
			assert result.msg == 'UPDATE 1'
		} else {
			db.query("INSERT INTO t (id, v, s) VALUES (${id}, ${v}, '${'p'.repeat(len)}')")!
		}
		expected[id] = v
	}

	mut actual := map[int]int{}
	for row in db.query('SELECT id, v FROM t')! {
		actual[row.get_int('ID')!] = row.get_int('V')!
	}
	assert actual == expected
}

fn test_virtual_table_on_new_connection() ! {
	file_name := 'test_virtual_table_on_new_connection.vsql'
	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	mut db := open(file_name)!
	db.query('CREATE TABLE t (x INT)')!

	// A new connection to a file that exists did not read the schemas yet.
	mut db2 := open(file_name)!
	db2.create_virtual_table('CREATE VIRTUAL TABLE foo (num INT)', fn (mut t VirtualTable) ! {
		t.next_values([new_integer_value(1)])
		t.done()
	})!

	mut nums := []int{}
	for row in db2.query('SELECT num FROM foo')! {
		nums << row.get_int('NUM')!
	}
	assert nums == [1]
}

fn test_open_new_file_at_same_time() ! {
	// Connections that open a new file at the same time must not fail, and
	// each one must see the PUBLIC schema. Each connection has its own
	// options (and thus its own mutex), like connections in different
	// processes.
	file_name := 'test_open_new_file_at_same_time.vsql'
	for _ in 0 .. 20 {
		if os.exists(file_name) {
			os.rm(file_name)!
		}
		mut waits := []thread !{}
		for i in 0 .. 8 {
			waits << spawn fn (file_name string, i int) ! {
				mut db := open(file_name)!
				defer {
					db.close()
				}
				db.query('CREATE TABLE t${i} (x INT)')!
			}(file_name, i)
		}
		for w in waits {
			w.wait()!
		}
	}
	os.rm(file_name)!
}

// A connection that cannot create a new file must release the exclusive
// session lock, so that a different connection can create the file.
fn test_open_new_file_fails() ! {
	file_name := 'test_open_new_file_fails.vsql'
	if os.exists(file_name) {
		os.rm(file_name)!
	}
	arm_fault('create_file', 1)!
	mut got := ''
	open(file_name) or { got = '${sqlstate_from_int(err.code())} ${err.msg()}' }
	assert got == '58030 create_file failed (fault injected by test)'
	assert !os.exists(file_name)

	mut db := open(file_name)!
	db.query('CREATE TABLE t (x INT)')!
	db.close()
	os.rm(file_name)!
}

// A connection that does not find the file must not wait for the connection
// that makes it to close. That connection keeps its shared session lock while
// it is open, like a connection in a connection pool. The shared lock that the
// test holds is that connection: it moves a database file to the path while it
// holds the lock.
fn test_open_new_file_while_creator_is_open() ! {
	file_name := 'test_open_new_file_while_creator_is_open.vsql'
	made_name := 'test_open_new_file_while_creator_is_open_made.vsql'
	for name in [file_name, made_name] {
		if os.exists(name) {
			os.rm(name)!
		}
	}
	mut made := open(made_name)!
	made.close()

	mut creator := new_session_lock(session_path(file_name))
	creator.acquire()!
	defer {
		creator.close()
	}
	mover := spawn fn (from string, to string) ! {
		time.sleep(50 * time.millisecond)
		os.mv(from, to)!
	}(made_name, file_name)

	mut db := open(file_name)!
	mover.wait()!
	db.query('CREATE TABLE t (x INT)')!
	db.close()
	os.rm(file_name)!
}

// data_file_locked returns true if a lock is on the database file at path. It
// tries to get an exclusive lock through a different open file, which fails if
// a connection has a lock.
fn data_file_locked(path string) !bool {
	$if windows {
		mut l := filelock.new_file('${path}.lock', mode: .exclusive)
		if l.try_acquire() {
			l.release()
			return false
		}
		return true
	} $else {
		mut f := os.open(path)!
		defer {
			f.close()
		}
		if C.flock(f.fd, C.LOCK_EX | C.LOCK_NB) == 0 {
			C.flock(f.fd, C.LOCK_UN)
			return false
		}
		return true
	}
}

// A read connection in a read connection keeps the lock of the first one. The
// file is locked until the first one releases its lock.
fn test_nested_read_connection() ! {
	file_name := 'test_nested_read_connection.vsql'
	if os.exists(file_name) {
		os.rm(file_name)!
	}
	mut db := open(file_name)!
	db.query('CREATE TABLE t (x INT)')!
	mut catalog := db.catalogs[db.name_scope.catalog] or { return error('no catalog') }
	assert !data_file_locked(file_name)!

	catalog.open_read_connection()!
	catalog.open_read_connection()!
	assert catalog.storage.file_locks == 2
	catalog.release_read_connection()
	assert catalog.storage.file_locks == 1
	assert data_file_locked(file_name)!
	catalog.release_read_connection()
	assert catalog.storage.file_locks == 0
	assert !data_file_locked(file_name)!

	// A different connection can write.
	mut db2 := open(file_name)!
	db2.query('INSERT INTO t (x) VALUES (1)')!
	db2.close()
	db.close()
	os.rm(file_name)!
}

fn test_open_during_statement() ! {
	// A statement of a connection opens a new connection. vsql makes the
	// closures of the new connection in the frame of that statement (see
	// Connection.keep), so the new connection works until the statement ends.
	mut db := open(':memory:')!
	db.create_virtual_table('CREATE VIRTUAL TABLE foo (num INT)', fn (mut t VirtualTable) ! {
		mut db2 := open(':memory:')!
		db2.query('CREATE TABLE bar (x INT)')!
		mut tables := 0
		for _ in db2.query("SELECT * FROM information_schema.tables WHERE table_schema = 'PUBLIC'")! {
			tables++
		}
		db2.close()
		t.next_values([new_integer_value(tables)])
		t.done()
	})!

	mut nums := []int{}
	for row in db.query('SELECT num FROM foo')! {
		nums << row.get_int('NUM')!
	}
	assert nums == [1]
}

// file_pager_of returns the pager of the only catalog of a connection.
fn file_pager_of(db &Connection) voidptr {
	for _, catalog in db.catalogs {
		return voidptr(&catalog.storage.file_pager)
	}

	return unsafe { nil }
}

fn test_page_cache_without_log() ! {
	file_name := 'test_page_cache_without_log.vsql'
	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	mut db := open(file_name)!
	db.query('CREATE TABLE t (id INT NOT NULL, PRIMARY KEY (id))')!
	db.query('INSERT INTO t (id) VALUES (1)')!
	db.close()

	// The file has no log now, so the pager (and its cache) must last after
	// each statement that only reads.
	mut reader := open(file_name)!
	mut writer := open(file_name)!
	reader.query('SELECT id FROM t')!
	pager := file_pager_of(reader)
	reader.query('SELECT id FROM t')!
	assert file_pager_of(reader) == pager

	// A change by a different connection must not use the old cache.
	writer.query('INSERT INTO t (id) VALUES (2)')!
	mut ids := []int{}
	for row in reader.query('SELECT id FROM t')! {
		ids << row.get_int('ID')!
	}
	assert ids == [1, 2]
	writer.close()
	reader.close()
}

// storage_of returns the storage of the only catalog of a connection.
fn storage_of(db &Connection) &Storage {
	for _, catalog in db.catalogs {
		return &catalog.storage
	}

	panic('the connection has no catalog')
}

fn test_lazy_views_and_indexes() ! {
	file_name := 'test_lazy_views_and_indexes.vsql'
	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	mut db := open(file_name)!
	db.query('CREATE TABLE t1 (id INT NOT NULL, x INT, PRIMARY KEY (id))')!
	db.query('CREATE INDEX t1_x ON t1 (x)')!
	db.query('CREATE TABLE t2 (id INT NOT NULL, PRIMARY KEY (id))')!
	db.query('INSERT INTO t2 (id) VALUES (1)')!
	db.query('CREATE VIEW v1 AS SELECT x FROM t1')!
	db.close()

	// A statement that uses only t2 does not read the view or the index of
	// t1.
	db = open(file_name)!
	db.query('SELECT id FROM t2')!
	mut storage := storage_of(db)
	assert !storage.lazy.all_views
	assert storage.lazy.views.len == 0
	assert !storage.lazy.all_indexes
	assert storage.lazy.indexes.len == 0

	// The index of t1 is read when an INSERT must change it, so a SELECT that
	// uses the index finds the row.
	db.query('INSERT INTO t1 (id, x) VALUES (1, 10)')!
	assert storage_of(db).lazy.indexes.len == 1
	mut ids := []int{}
	for row in db.query('SELECT id FROM t1 WHERE x = 10')! {
		ids << row.get_int('ID')!
	}
	assert ids == [1]
	for row in db.query('SELECT x FROM v1')! {
		assert row.get_int('X')! == 10
	}

	// A view that a ROLLBACK removes is not found again.
	db.query('START TRANSACTION')!
	db.query('CREATE VIEW v2 AS SELECT id FROM t2')!
	db.query('SELECT id FROM v2')!
	db.query('ROLLBACK')!
	if _ := db.query('SELECT id FROM v2') {
		assert false
	}
	db.close()
}

// test_disabled_optimizations tests that ConnectionOptions.disabled_optimizations
// turns the optimizations off when the connection opens, and that a code that
// is not known stops the open.
fn test_disabled_optimizations() ! {
	mut options := default_connection_options()
	options.disabled_optimizations = 'q301, Q401-01'
	mut db := open_database(':memory:', options)!
	mut result := db.query("SELECT code FROM vsql.optimizations WHERE is_enabled = 'NO'")!
	mut codes := []string{}
	for row in result {
		codes << row.get_string('CODE')!
	}
	assert codes == ['Q301-01', 'Q401-01']

	options.disabled_optimizations = 'Q999'
	open_database(':memory:', options) or {
		assert err.msg() == 'invalid parameter value: unknown query optimization: Q999'
		return
	}
	assert false
}

// A statement on a file has the time that it waited for the disk in
// Result.elapsed_io and in VSQL.LAST_EXPLAIN. A commit always writes and syncs
// the log, and a new connection reads the pages of its first scan from the
// file. A database in memory does not wait for the disk.
fn test_io_wait_time() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-test-io-wait-time-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	path := os.join_path(dir, 'test.vsql')

	mut db := open(path)!
	db.query('CREATE TABLE t (id INT PRIMARY KEY, x VARCHAR(100))')!
	db.query('START TRANSACTION')!
	for i in 0 .. 500 {
		db.query("INSERT INTO t (id, x) VALUES (${i}, '${'x'.repeat(90)}')")!
	}
	db.query('COMMIT')!
	result := db.query('UPDATE t SET x = x')!
	assert result.elapsed_io > 0
	assert db.query('SELECT DISTINCT io_wait_time FROM vsql.last_explain')!.rows[0].get_f64('IO_WAIT_TIME')! > 0
	db.close()

	mut other := open(path)!
	defer {
		other.close()
	}
	assert other.query('SELECT COUNT(*) AS c FROM t')!.rows[0].get_int('C')! == 500
	scan := other.query("SELECT actual_time, actual_wait_time, io_wait_time, sleep_time FROM vsql.last_explain WHERE operator = 'SCAN'")!.rows[0]
	assert scan.get_f64('ACTUAL_WAIT_TIME')! > 0
	assert scan.get_f64('ACTUAL_TIME')! >= scan.get_f64('ACTUAL_WAIT_TIME')!
	assert scan.get_f64('IO_WAIT_TIME')! >= scan.get_f64('ACTUAL_WAIT_TIME')!
	assert scan.get_f64('SLEEP_TIME')! == 0

	mut memory := open(':memory:')!
	defer {
		memory.close()
	}
	memory.query('CREATE TABLE t (x INT)')!
	memory.query('INSERT INTO t (x) VALUES (1)')!
	assert memory.query('UPDATE t SET x = 2')!.elapsed_io == 0
	assert memory.query('SELECT DISTINCT io_wait_time FROM vsql.last_explain')!.rows[0].get_f64('IO_WAIT_TIME')! == 0
}
