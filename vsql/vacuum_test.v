module vsql

import os

// VACUUM makes the file as small as possible, and the rows are the same after
// the file opens again.
fn test_vacuum_shrinks_file() ! {
	file_name := 'test_vacuum_shrinks_file.vsql'
	if os.exists(file_name) {
		os.rm(file_name)!
	}

	mut db := open(file_name)!
	db.query('CREATE TABLE t (id INT PRIMARY KEY, body VARCHAR(200))')!
	db.query('CREATE INDEX t_body ON t (body)')!
	for round in 0 .. 5 {
		mut values := []string{}
		for i in 0 .. 1000 {
			id := round * 1000 + i
			values << "(${id}, 'row ${id} ${'x'.repeat(100)}')"
		}
		db.query('INSERT INTO t (id, body) VALUES ${values.join(', ')}')!
	}

	// Only every 10th row is left, so no page is empty.
	db.query('DELETE FROM t WHERE MOD(id, 10) <> 0')!
	before := os.file_size(file_name)
	vacuum := db.query('VACUUM')!
	after := os.file_size(file_name)
	assert after < before / 4, '${before} -> ${after}'

	// The result has the number of pages of the B-tree that VACUUM read (not
	// the free pages), and the number of pages that it removed from the file.
	page_size := default_connection_options().page_size
	total := (before - header_size) / page_size
	removed := (before - after) / page_size
	message := vacuum.msg.split(' ')
	assert message.len == 3 && message[0] == 'VACUUM', message.str()
	assert message[1].int() > 0 && message[1].int() < total, '${message} of ${total} pages'
	assert message[2].i64() == removed, '${message} ${removed}'
	db.close()

	mut db2 := open(file_name)!
	mut result := db2.query("SELECT COUNT(*), SUM(id) FROM t WHERE body >= 'row'")!
	row := result.next()?
	assert row.get('COL1')!.int_value() == 500
	assert row.get('COL2')!.int_value() == 1247500
	db2.query("INSERT INTO t (id, body) VALUES (5000, 'new')")!
	db2.close()

	os.rm(file_name)!
}

// vacuum_check returns the number of rows, the sum of their IDs, and the sum of
// the lengths of their large values. It reads them from the table, and then
// through the index, and the two results must be equal.
fn vacuum_check(mut db Connection) ![]i64 {
	mut table := db.query('SELECT COUNT(*), SUM(id), SUM(CHAR_LENGTH(c)) FROM t')!
	row := table.next() or { return error('no row') }
	mut index := db.query("SELECT COUNT(*), SUM(id) FROM t WHERE body >= ''")!
	row2 := index.next() or { return error('no row') }
	assert row.get('COL1')!.int_value() == row2.get('COL1')!.int_value()
	assert row.get('COL2')!.int_value() == row2.get('COL2')!.int_value()

	return [row.get('COL1')!.int_value(), row.get('COL2')!.int_value(), row.get('COL3')!.int_value()]
}

// COMPACT, FREE PAGES and FULL keep all of the rows, index entries and large
// values. The B-tree has more than one level, and VACUUM moves pages from the
// end of the file. The file becomes smaller, and it still operates correctly
// after it opens again.
fn test_vacuum_modes_keep_rows() ! {
	for mode in ['COMPACT', 'FREE PAGES', 'FULL'] {
		file_name := 'test_vacuum_modes_keep_rows.vsql'
		if os.exists(file_name) {
			os.rm(file_name)!
		}

		mut options := default_connection_options()
		options.page_size = 512
		mut db := open_database(file_name, options)!
		db.query('CREATE TABLE t (id INT PRIMARY KEY, body VARCHAR(100), c CLOB)')!
		db.query('CREATE INDEX t_body ON t (body)')!
		for round in 0 .. 20 {
			mut values := []string{}
			for i in 0 .. 100 {
				id := round * 100 + i
				c := if id % 7 == 0 { "REPEAT('c', ${id})" } else { 'NULL' }
				values << "(${id}, 'row ${(id * 7919) % 2000} ${'x'.repeat(id % 50)}', ${c})"
			}
			db.query('INSERT INTO t (id, body, c) VALUES ${values.join(', ')}')!
		}
		db.query('DELETE FROM t WHERE MOD(id, 3) <> 0')!
		db.query("UPDATE t SET body = 'updated ' || body WHERE MOD(id, 5) = 0")!
		db.query('DELETE FROM t WHERE id >= 1500')!
		expected := vacuum_check(mut db)!

		before := os.file_size(file_name)
		db.query('VACUUM ${mode}')!
		after := os.file_size(file_name)
		assert after < before, '${mode}: ${before} -> ${after}'
		assert vacuum_check(mut db)! == expected, mode

		// vsql can use all of the pages again, and the free pages are not in
		// the B-tree.
		db.query("INSERT INTO t (id, body, c) VALUES (5000, 'new', REPEAT('n', 3000))")!
		db.query('DELETE FROM t WHERE id = 5000')!
		assert vacuum_check(mut db)! == expected, mode
		db.close()

		mut db2 := open_database(file_name, options)!
		assert vacuum_check(mut db2)! == expected, mode
		db2.query('VACUUM ${mode}')!
		assert vacuum_check(mut db2)! == expected, mode
		db2.close()

		os.rm(file_name)!
	}
}

// leaf_page_numbers returns the page number of each leaf page of the B-tree of
// the current catalog, in the order of their keys.
fn leaf_page_numbers(mut db Connection) ![]int {
	mut catalog := db.catalog()
	catalog.open_read_connection()!
	defer {
		catalog.release_read_connection()
	}

	return catalog.storage.btree.leaf_pointers([]u8{}, []u8{})!.map(it.number)
}

// in_order is the number of leaf pages that come directly after the leaf page
// before them in the file.
fn in_order(pages []int) int {
	mut count := 0
	for i in 1 .. pages.len {
		if pages[i] == pages[i - 1] + 1 {
			count++
		}
	}

	return count
}

// Two tables that get rows in turns have their leaf pages mixed together in a
// random order. Then a scan of a table must seek for each page. COMPACT puts
// the leaf pages into the order of their keys, so the pages of a table are
// next to each other. The rows are the same after the file opens again.
fn test_vacuum_orders_leaf_pages() ! {
	file_name := 'test_vacuum_orders_leaf_pages.vsql'
	if os.exists(file_name) {
		os.rm(file_name)!
	}

	mut options := default_connection_options()
	options.page_size = 1024
	mut db := open_database(file_name, options)!
	db.query('CREATE TABLE artists (name VARCHAR(100) NOT NULL, PRIMARY KEY (name))')!
	db.query('CREATE TABLE files (path VARCHAR(300) NOT NULL, PRIMARY KEY (path))')!
	for i in 0 .. 2000 {
		db.query("INSERT INTO artists (name) VALUES ('artist ${i * 7919 % 2000:05}')")!
		db.query("INSERT INTO files (path) VALUES ('/music/${i * 104729 % 2000:05} ${'x'.repeat(50)}.mp3')")!
	}

	before := leaf_page_numbers(mut db)!
	assert before.len > 100
	assert in_order(before) < before.len / 4, before.str()

	// Only the pages above the leaf pages are between them.
	db.query('VACUUM')!
	after := leaf_page_numbers(mut db)!
	mut sorted := after.clone()
	sorted.sort()
	assert after == sorted, after.str()
	assert in_order(after) > after.len * 9 / 10, after.str()

	// The next VACUUM does not move the pages again.
	db.query('VACUUM')!
	assert leaf_page_numbers(mut db)! == after
	db.close()

	mut db2 := open_database(file_name, options)!
	mut result := db2.query('SELECT COUNT(*) FROM artists')!
	assert result.next()?.get('COL1')!.int_value() == 2000
	result = db2.query("SELECT COUNT(*) FROM files WHERE path >= '/music/01000'")!
	assert result.next()?.get('COL1')!.int_value() == 1000
	db2.close()

	os.rm(file_name)!
}

// An empty tree needs no root. A time limit that ended after the
// iterator started must not write even the first leaf.
fn test_pack_empty_and_timeout() ! {
	mut source := new_memory_pager()
	mut out := new_memory_pager()
	mut iter := PageIterator{
		btree: new_btree(source, 512)
		min:   [u8(0)]
		max:   [u8(255)]
		raw:   true
	}
	_, done := iter.pack(mut out, VacuumRun{})!
	assert done
	assert out.total_pages() == 0

	mut page := new_page(kind_leaf, 512)
	page.add(new_page_object('x'.bytes(), 1, 0, 'y'.bytes()))!
	source.append_page(*page)!
	expired := VacuumRun{
		stmt:  VacuumStatement{ has_timeout: true }
		timer: start_timer()
	}
	_, finished := iter.pack(mut out, expired)!
	assert !finished
	assert iter.pages_read == 1
	assert out.total_pages() == 0
}
