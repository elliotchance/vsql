module vsql

import os

// Reopen a copy while the connections to the source are still open. With
// small pages both versions of the value have blob and fragment objects.
fn test_vacuum_into_committed_versions() ! {
	dir := os.join_path(sql_test_dir(), 'vacuum-into')
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	mut options := sql_test_options()
	options.files = [FileAlias{dir, '/out', .write_only}]
	path := os.join_path(dir, 'source.vsql')
	mut db := open_database(path, options)!
	defer { db.close() }
	db.query('CREATE TABLE t (id INT PRIMARY KEY, n INT UNIQUE, v VARCHAR(4096))')!
	db.query("INSERT INTO t (id, n, v) VALUES (1, 11, REPEAT('a', 1201)), (2, 22, 'keep')")!
	db.query('CREATE SEQUENCE seq START WITH 42')!
	db.query('SELECT NEXT VALUE FOR seq FROM (VALUES 1) AS t')!
	mut writer := open_database(path, options)!
	defer { writer.close() }
	writer.query('START TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	writer.query("UPDATE t SET n = 33, v = REPEAT('b', 1301) WHERE id = 1")!
	writer.query('DELETE FROM t WHERE id = 2')!
	writer.query("INSERT INTO t (id, n, v) VALUES (3, 44, 'new')")!

	before := os.read_bytes(path)!
	db.query("VACUUM INTO '/out/first.vsql'")!
	assert os.read_bytes(path)! == before
	writer.query('COMMIT')!

	copy_path := os.join_path(dir, 'first.vsql')
	check_vacuum_copy(copy_path)!
	mut copy := open(copy_path)!
	defer { copy.close() }
	assert copy.query('SELECT id FROM t ORDER BY id')!.rows.len == 2
	assert copy.query('SELECT id FROM t WHERE n IN (33, 44)')!.rows.len == 0
	assert copy.query('SELECT v FROM t WHERE n = 11')!.rows[0].get('V')!.string_value() == 'a'.repeat(1201)
	assert copy.query('SELECT v FROM t WHERE n = 22')!.rows[0].get('V')!.string_value() == 'keep'
	assert copy.query('SELECT NEXT VALUE FOR seq FROM (VALUES 1) AS t')!.rows[0].get('COL1')!.int_value() == 43
	copy.query("INSERT INTO t (id, n, v) VALUES (3, 33, 'local')")!
	copy.query('UPDATE t SET n = 44 WHERE id = 1')!
	assert db.query('SELECT v FROM t WHERE n = 33')!.rows[0].get('V')!.string_value() == 'b'.repeat(1301)
	assert db.query('SELECT v FROM t WHERE n = 44')!.rows[0].get('V')!.string_value() == 'new'
	assert db.query('SELECT NEXT VALUE FOR seq FROM (VALUES 1) AS t')!.rows[0].get('COL1')!.int_value() == 43

	// A reader keeps an older version of a large value after a commit.
	// Only the source needs it.
	writer.query('START TRANSACTION ISOLATION LEVEL REPEATABLE READ')!
	writer.query('SELECT * FROM t')!
	db.query("UPDATE t SET v = REPEAT('c', 1401) WHERE id = 1")!
	assert writer.query('SELECT v FROM t WHERE id = 1')!.rows[0].get('V')!.string_value() == 'b'.repeat(1301)
	db.query("VACUUM INTO '/out/second.vsql'")!
	second_path := os.join_path(dir, 'second.vsql')
	check_vacuum_copy(second_path)!
	mut second := open(second_path)!
	defer { second.close() }
	assert second.query('SELECT v FROM t WHERE id = 1')!.rows[0].get('V')!.string_value() == 'c'.repeat(1401)
	assert writer.query('SELECT v FROM t WHERE id = 1')!.rows[0].get('V')!.string_value() == 'b'.repeat(1301)
	writer.query('COMMIT')!
}

// Without ON only the current catalog is copied. INTO always writes the
// file, also when it cannot save a page.
fn test_vacuum_into_memory_catalog() ! {
	dir := os.join_path(sql_test_dir(), 'vacuum-memory')
	os.mkdir_all(dir)!
	defer { os.rmdir_all(dir) or {} }
	mut options := sql_test_options()
	options.files = [FileAlias{dir, '/out', .read_write}]
	mut db := open_database(':memory:', options)!
	defer { db.close() }
	db.query("VACUUM INTO '/out/empty.vsql'")!
	empty_path := os.join_path(dir, 'empty.vsql')
	assert new_header_from_bytes(os.read_bytes(empty_path)!)!.page_size == options.page_size
	mut empty := open(empty_path)!
	defer { empty.close() }
	empty.query('CREATE TABLE first_table (i INT)')!
	db.query('CREATE TABLE first_table (i INT)')!
	db.add_catalog('OTHER', ':memory:', options)!
	db.query("SET CATALOG 'OTHER'")!
	db.query('CREATE TABLE second_table (id INT PRIMARY KEY, v CLOB)')!
	db.query("INSERT INTO second_table (id, v) VALUES (9, REPEAT('cat', 2000))")!
	db.query("VACUUM INTO '/out/current.vsql'")!
	db.query('VACUUM ON CATALOG ":memory:" INTO \'/out/first.vsql\'')!
	check_vacuum_copy(os.join_path(dir, 'current.vsql'))!
	mut current := open(os.join_path(dir, 'current.vsql'))!
	defer { current.close() }
	assert current.query('SELECT CHAR_LENGTH(v) FROM second_table WHERE id = 9')!.rows[0].get('COL1')!.int_value() == 6000
	mut first := open(os.join_path(dir, 'first.vsql'))!
	defer { first.close() }
	first.query('INSERT INTO first_table (i) VALUES (1)')!
	assert first.query('SELECT * FROM first_table')!.rows.len == 1
}

// A key needs its type. Each part also needs the key of its reference.
fn test_vacuum_into_incomplete_keys() ! {
	mut tree := new_btree(new_memory_pager(), 512)
	for key in ['', 'B', 'F'] {
		object := new_page_object(key.bytes(), 3, 0, []u8{})
		if _ := tree.copy_visible(object, &TransactionIDs{}) {
			assert false
		} else {
			assert sqlstate_from_int(err.code()) == 'XX001'
		}
	}
}

// Check the file before open() can recover a stopped transaction. Even
// the parts of a large value must have only the committed version.
fn check_vacuum_copy(path string) ! {
	mut file := os.open(path)!
	defer { file.close() }
	h := read_header(mut file)!
	assert h.active_transaction_ids.end == 0
	assert h.free_page == -1
	pager := new_file_pager(mut file, h.page_size, h.root_page, 0)!
	mut iter := PageIterator{
		btree: new_btree(pager, h.page_size)
		min:   [u8(0)]
		max:   [u8(255)]
		raw:   true
	}
	mut previous := []u8{}
	mut parts := 0
	for {
		obj := iter.next() or { break }
		assert compare_bytes(previous, obj.key) < 0
		assert obj.key[0] !in [`G`, `P`]
		assert obj.xid == 0
		assert obj.tid >= 3 && obj.tid <= h.transaction_id
		if obj.key[0] in [`B`, `F`] {
			parts++
			end := if obj.key[0] == `B` { obj.key.len - 5 } else { obj.key.len }
			assert iter.btree.get(obj.key[1..end], obj.tid)!.is_blob_ref
		}
		previous = obj.key.clone()
	}
	assert iter.err == none
	assert parts > 0
	assert iter.pages_read == pager.total_pages()
}
