// v004_vacuum_analyze.v contains VACUUM ANALYZE, which is not part of the
// standard. It calculates the space that the objects use in the database
// files, and the result of each mode of VACUUM. It does not change data.

module vsql

import encoding.binary
import time

// AnalyzeCounts are the leaf pages and objects of one object (see
// vacuum_object), or of all of the leaf pages of the file.
struct AnalyzeCounts {
mut:
	pages            int
	used_bytes       i64
	versions         int
	expired_versions int
	// pages_freed is the number of pages that COMPACT makes empty.
	// pages_after_full is the number of leaf pages that FULL puts the objects
	// in.
	pages_freed      int
	pages_after_full int
	// last_key is the first key of the last page of the object that VACUUM
	// ANALYZE read.
	last_key []u8
}

// AnalyzeLevel is one level of the B-tree that FULL makes (the leaves are level
// 0), and its last page until now.
struct AnalyzeLevel {
mut:
	pages     int
	first_key []u8
	consumed  int
	count     int
	last_key  []u8
	last_len  int
}

// AnalyzeFill calculates the size of the B-tree that FULL makes (see
// Storage.vacuum), but it does not make the B-tree. It adds each object in
// order, which fills each page before the next page (see fill_objects). When a
// level has more than one page, each new page adds a pointer to the level above
// it.
struct AnalyzeFill {
mut:
	max    int
	levels []AnalyzeLevel
}

// add adds an object (or a pointer, above level 0), and returns true if it
// starts a new page. Like fill_objects, it keeps two versions of the same key
// on the same page when they fit.
fn (mut f AnalyzeFill) add(level int, key []u8, length int) bool {
	for f.levels.len <= level {
		f.levels << AnalyzeLevel{}
	}

	// The level is changed in place, and not copied, because -autofree does not
	// free the keys of a copy. It also does not free a key that an assignment
	// through a reference replaces. The recursive add can grow levels, so it
	// reads the level again by index.
	mut l := unsafe { &f.levels[level] }
	mut new_page := l.count == 0
	if !new_page && l.consumed + length > f.max {
		new_page = true
		if l.count > 1 && l.last_key == key && l.last_len + length <= f.max {
			l.consumed = l.last_len
			l.count = 1
		} else {
			l.consumed = 0
			l.count = 0
		}
	}
	if new_page {
		l.pages++
		if l.pages == 1 {
			l.first_key = key.clone()
		}
	}
	l.consumed += length
	l.count++
	$if autofree {
		unsafe { l.last_key.free() }
	}
	l.last_key = key.clone()
	l.last_len = length
	pages := l.pages

	if new_page && pages > 1 {
		if pages == 2 {
			first_key := f.levels[level].first_key.clone()
			f.add(level + 1, first_key, analyze_pointer_length(first_key))
		}
		f.add(level + 1, key, analyze_pointer_length(key))
	}

	return new_page
}

// total is the number of pages of the B-tree.
fn (f AnalyzeFill) total() int {
	mut total := 0
	for level in f.levels {
		total += level.pages
	}

	return total
}

fn analyze_pointer_length(key []u8) int {
	return new_page_object(key, 0, 0, []u8{len: 4}).length()
}

// VacuumAnalysis is the result of VACUUM ANALYZE for one catalog.
struct VacuumAnalysis {
	// whole is true for all of the leaf pages of the B-tree. If it is false,
	// VACUUM ANALYZE reads only the pages of the objects in ids (see
	// VacuumTarget).
	whole bool
	ids   []string
mut:
	page_size   int
	total_pages int
	free_pages  int
	active      TransactionIDs
	objects     map[string]AnalyzeCounts
	file        AnalyzeCounts
	fill        AnalyzeFill
	// seen are the leaf pages that VACUUM ANALYZE counted, because the ranges
	// of two objects can start and end in the same page. Only ranges need it.
	seen map[int]bool
	// internal are the pages above the leaf pages (other than the root). The
	// value is true for a page that has a leaf page with objects below it.
	// COMPACT frees the other pages (see analyze_leaves). VACUUM ANALYZE keeps
	// it only for all of the leaf pages.
	internal map[int]bool
	// pages_read is the number of leaf pages that VACUUM ANALYZE read.
	// finished is true after it read all of the pages. If finished is false,
	// stop is the key where the next batch starts, or unfinished has the
	// objects that it did not read.
	pages_read int
	finished   bool
	stop       []u8
	unfinished map[string]bool
	// collectors collect the statistics of the tables, by their IDs (see
	// TableStatistics).
	collectors map[u64]StatisticsCollector
}

// counts is true for an object that has a row in the result.
fn (a VacuumAnalysis) counts(id string) bool {
	return id != '' && (a.whole || id in a.ids)
}

// leaf counts the objects of a leaf page, and counts the page for the object of
// its first key (see analyze_leaves for a page without objects). It returns
// false if it already counted the page.
fn (mut a VacuumAnalysis) leaf(number int, first_key []u8, objects []PageObject) bool {
	if !a.whole {
		if number in a.seen {
			return false
		}
		a.seen[number] = true
	}

	a.file.pages++
	if first_key.len > 0 {
		id := vacuum_object(first_key)
		if a.counts(id) {
			mut c := a.objects[id] or { AnalyzeCounts{} }
			c.pages++
			// c is a copy of the counts with its own last_key, and -autofree
			// does not free the key that an assignment to a field replaces.
			$if autofree {
				unsafe { c.last_key.free() }
			}
			c.last_key = first_key.clone()
			a.objects[id] = c
		}
	}

	for object in objects {
		id := vacuum_object(object.key)
		length := object.length()
		expired := object.xid != 0 && !a.active.exists(object.xid)
		a.file.used_bytes += length
		a.file.versions++
		if expired {
			a.file.expired_versions++
		}
		new_page := a.whole && a.fill.add(0, object.key, length)
		if !expired && object.key[0] == `R` {
			table_id := binary.big_endian_u64(object.key[1..9])
			if mut collector := a.collectors[table_id] {
				collector.add(object)
				a.collectors[table_id] = collector
			}
		}
		if a.counts(id) {
			mut c := a.objects[id] or { AnalyzeCounts{} }
			c.used_bytes += length
			c.versions++
			if expired {
				c.expired_versions++
			}
			if new_page {
				c.pages_after_full++
			}
			a.objects[id] = c
		}
	}

	return true
}

// freed counts a leaf page that COMPACT makes empty.
fn (mut a VacuumAnalysis) freed(key []u8) {
	a.file.pages_freed++
	id := vacuum_object(key)
	if a.counts(id) {
		mut c := a.objects[id] or { AnalyzeCounts{} }
		c.pages_freed++
		a.objects[id] = c
	}
}

// analyze calculates the number of pages that the objects (all objects, if
// there are no objects) use in the files of their catalogs. It also calculates
// the number of pages after each mode of VACUUM. It does not change data.
//
// It only reads, so it can be in a transaction. It reads the B-tree in batches
// (vacuum_batch_pages), so other connections can change the database between
// the batches (and the totals are possibly not exact). TIMEOUT stops it after
// the current batch.
//
// It also collects the statistics of each table that it read all of the rows
// of (see TableStatistics), and saves them. This is the only change that it
// makes, so it waits like any statement that changes the database. A ROLLBACK
// undoes it.
//
// The result is "VACUUM ANALYZE pages", the number of leaf pages that it read.
// It clears the rows of VSQL.LAST_VACUUM_ANALYZE (see
// Connection.last_vacuum_analyze) first, so they are empty if it fails.
fn (stmt VacuumStatement) analyze(mut conn Connection, elapsed_parse time.Duration) !Result {
	if percent := stmt.sample {
		return stmt.analyze_sample(mut conn, elapsed_parse, percent)
	}

	return stmt.analyze_objects(mut conn, elapsed_parse, true)
}

// analyze_objects is VACUUM ANALYZE. SHOW STORAGE also uses it, but it does not
// change the database, so it does not collect the statistics.
fn (stmt VacuumStatement) analyze_objects(mut conn Connection, elapsed_parse time.Duration, collect bool) !Result {
	t := start_timer()
	conn.set_last_vacuum([][]Value{}, true)

	run := VacuumRun{
		stmt:  stmt
		timer: t
	}
	targets := stmt.targets(mut conn)!
	defer {
		free_vacuum_targets(targets)
	}

	mut read := 0
	mut rows := [][]Value{}
	mut analyses := []VacuumAnalysis{}
	for target in targets {
		mut a := VacuumAnalysis{
			whole: target.whole
			ids:   target.ids
		}
		a.file_pages(mut conn, target.catalog)!
		if collect {
			a.add_collectors(mut conn, target.catalog)!
		}
		a.read(mut conn, run, target)!
		read += a.pages_read
		// A local, because -autofree does not free a call result that is an
		// argument.
		names := vacuum_names(mut conn, target.catalog)!
		rows << a.rows(target.catalog, names)
		analyses << a
	}

	if collect {
		conn.open_write_connection()!
		defer {
			conn.release_write_connection()
		}
		for i, a in analyses {
			a.save_statistics(mut conn, targets[i].catalog)!
		}
	}
	conn.set_last_vacuum(rows, true)

	return new_result_msg('VACUUM ANALYZE ${read}', elapsed_parse, t.elapsed())
}

// file_pages finds the size of the pages, and the number of pages (and free
// pages) of the file.
fn (mut a VacuumAnalysis) file_pages(mut conn Connection, catalog_name string) ! {
	mut catalog := conn.catalog_for(Identifier{ catalog_name: catalog_name })
	catalog.open_read_connection()!
	defer {
		catalog.release_read_connection()
	}

	a.page_size = catalog.storage.btree.page_size
	a.fill.max = a.page_size - page_header_size
	a.total_pages = catalog.storage.btree.pager.total_pages()
	a.free_pages = catalog.storage.btree.free_pages()!
}

// read reads the leaf pages of the B-tree (or of each range), one batch at a
// time (see Btree.analyze_leaves).
fn (mut a VacuumAnalysis) read(mut conn Connection, run VacuumRun, target VacuumTarget) ! {
	if target.whole {
		mut start := []u8{}
		for !run.timed_out() {
			done, next := a.batch(mut conn, target.catalog, start, []u8{})!
			if done {
				// A loop, because -autofree does not free the arrays of
				// values() and filter() in a chain.
				for _, used in a.internal {
					if !used {
						a.file.pages_freed++
					}
				}
				a.finished = true
				return
			}
			start = next.clone()
			// -autofree does not free a value of a multi-return.
			$if autofree {
				unsafe { next.free() }
			}
		}
		a.stop = start
		return
	}

	for i, range in target.ranges {
		mut start := range.start.clone()
		for {
			if run.timed_out() {
				for unfinished in target.ranges[i..] {
					a.unfinished[unfinished.id] = true
				}
				return
			}

			done, next := a.batch(mut conn, target.catalog, start, range.end)!
			if done {
				break
			}
			start = next.clone()
			// -autofree does not free a value of a multi-return.
			$if autofree {
				unsafe { next.free() }
			}
		}
	}
	a.finished = true
}

fn (mut a VacuumAnalysis) batch(mut conn Connection, catalog_name string, start []u8, end []u8) !(bool, []u8) {
	mut catalog := conn.catalog_for(Identifier{ catalog_name: catalog_name })
	catalog.open_read_connection()!
	defer {
		catalog.release_read_connection()
	}

	a.active = catalog.storage.header.active_transaction_ids
	read, done, next := catalog.storage.btree.analyze_leaves(start, end, vacuum_batch_pages, mut
		a)!
	a.pages_read += read

	return done, next
}

// add_collectors adds a StatisticsCollector for each table that VACUUM ANALYZE
// reads.
fn (mut a VacuumAnalysis) add_collectors(mut conn Connection, catalog_name string) ! {
	mut catalog := conn.catalog_for(Identifier{ catalog_name: catalog_name })
	catalog.open_read_connection()!
	defer {
		catalog.release_read_connection()
	}

	for _, table in catalog.storage.tables {
		// A local, because -autofree does not free an interpolation that is an
		// argument.
		id := 'TABLE ${table.id}'
		if a.counts(id) {
			a.collectors[table.id] = new_statistics_collector(table)
		}
	}
}

// save_statistics saves the statistics of each table that VACUUM ANALYZE read
// all of the rows of. A TIMEOUT can stop it before that, and then the table
// keeps the statistics that it had.
fn (a VacuumAnalysis) save_statistics(mut conn Connection, catalog_name string) ! {
	if a.whole && !a.finished {
		return
	}

	mut catalog := conn.catalog_for(Identifier{ catalog_name: catalog_name })
	// Each leaf page of the B-tree has the same depth.
	// Locals, because search_page fills the arrays (see Btree.search_page).
	mut path := []int{}
	mut positions := []int{}
	empty_key := []u8{}
	catalog.storage.btree.search_page(empty_key, mut path, mut positions)!
	for table_id, collector in a.collectors {
		// A different connection can drop the table while VACUUM ANALYZE reads
		// it.
		if 'TABLE ${table_id}' !in a.unfinished
			&& catalog.storage.tables.values().any(it.id == table_id) {
			mut statistics := collector.statistics(1)
			statistics.layout = TableLayout{
				pages: i64((a.objects['TABLE ${table_id}'] or { AnalyzeCounts{} }).pages)
				depth: path.len
			}
			catalog.storage.save_statistics(table_id, statistics)!
		}
	}
}

// free_pages is the number of free pages in the file.
fn (mut p Btree) free_pages() !int {
	mut count := 0
	mut page_number := p.pager.first_free_page()
	for page_number >= 0 {
		count++
		page_number = next_free_page(p.pager.read_page(page_number)!)
	}

	return count
}

// analyze_leaves reads the leaf pages of the B-tree like pack_leaves, but it
// does not change them. It counts each page (see VacuumAnalysis.leaf). It also
// finds the pages that COMPACT makes empty. For this, it calculates the objects
// of each page that fit into the page before it with the same parent (see
// objects_that_fit).
//
// A leaf page without objects (see pack_leaves) starts at the key of its
// pointer, and COMPACT frees it. COMPACT also frees a page above the leaf pages
// that has no pointers after this (see free_path), but not the root. For all of
// the leaf pages, analyze_leaves counts those pages after it reads all of them
// (see VacuumAnalysis.internal). For ranges, it does not count them, because
// the pages above them can have pointers to the pages of other objects.
//
// It stops at the first page with a key that is not less than end (if end is
// not empty). It also stops after the last page of a parent, when it read
// max_pages leaf pages or more. It returns the number of leaf pages that it
// read, and true if it got to the end. If it did not get to the end, it
// returns the key where the next batch starts.
fn (mut p Btree) analyze_leaves(start []u8, end []u8, max_pages int, mut a VacuumAnalysis) !(int, bool, []u8) {
	mut read := 0
	mut key := start.clone()
	for read < max_pages {
		mut path := []int{}
		mut positions := []int{}
		p.search_page(key, mut path, mut positions)!
		if path.len < 2 {
			// The root is the only page.
			root := p.pager.read_page(path.last())!
			objects := root.objects()
			a.leaf(path.last(), if objects.len > 0 { objects[0].key } else { []u8{} },
				objects)
			return read + 1, true, []u8{}
		}

		parent := (p.pager.read_page(path[path.len - 2])!).objects()
		// used is -1 until there is a page to move objects into.
		mut used := -1
		mut empty := true
		for i in positions.last() .. parent.len {
			number := page_pointer(parent[i])
			page := p.pager.read_page(number)!
			objects := page.objects()
			read++
			first_key := if objects.len > 0 { objects[0].key } else { parent[i].key }
			if i > positions.last() && end.len > 0 && compare_bytes(first_key, end) >= 0 {
				return read, true, []u8{}
			}

			counted := a.leaf(number, first_key, objects)
			if objects.len == 0 {
				if counted {
					a.freed(first_key)
				}
				continue
			}
			empty = false
			if used < 0 {
				used = int(page.used)
				continue
			}

			moved, size := objects_that_fit(used, objects, p.page_size)
			if moved == objects.len {
				used += size
				if counted {
					a.freed(first_key)
				}
				continue
			}
			used = int(page.used) - size
		}

		if a.whole {
			for number in path[1..path.len - 1] {
				a.internal[number] = a.internal[number] || !empty
			}
		}

		key = p.next_subtree(path, positions)!
		if key.len == 0 || (end.len > 0 && compare_bytes(key, end) >= 0) {
			return read, true, []u8{}
		}
	}

	return read, false, key
}

// rows are the rows of VSQL.LAST_VACUUM_ANALYZE for the catalog (see
// register_vsql_schema), in the order of their names. There is one row for each
// table and index (and for the large objects of a table that has them). Then
// there is one row for the file. Without objects, there is a row for each table
// and index of the catalog.
//
// VACUUM ANALYZE counts a page for the object of its first key. Thus an object
// that has only some of the objects of a page can have USED_BYTES, but no
// PAGES. For ranges, the columns of the file that need all of the leaf pages
// are NULL. PAGES_AFTER_FULL is also NULL, because FULL is not possible for
// ranges.
fn (a VacuumAnalysis) rows(catalog string, names map[string][]string) [][]Value {
	mut sorted := []string{}
	for id, name in names {
		if a.counts(id) && (!id.starts_with('LARGE OBJECTS ') || id in a.objects) {
			sorted << '${name[0]}\x00${name[2]}\x00${name[3]}\x00${name[1]}\x01${id}'
		}
	}
	sorted.sort()

	null_integer := new_null_value(.is_integer)
	null_bigint := new_null_value(.is_bigint)
	mut rows := [][]Value{}
	for key in sorted {
		id := key.all_after('\x01')
		name := names[id] or { continue }
		c := a.objects[id] or { AnalyzeCounts{} }
		finished := if a.whole {
			a.finished || (c.last_key.len > 0 && vacuum_object(a.stop) != id
				&& compare_bytes(c.last_key, a.stop) < 0)
		} else {
			id !in a.unfinished
		}
		after_compact := c.pages - c.pages_freed
		// The number before the kind is only for the order. A local, because
		// -autofree does not free a slice that is an argument.
		kind := name[3].substr(2, name[3].len)
		rows << [
			new_varchar_value(catalog),
			new_varchar_value(name[0]),
			new_varchar_value(name[1]),
			new_varchar_value(kind),
			new_integer_value(a.page_size),
			new_integer_value(c.pages),
			a.bytes(c.pages),
			new_bigint_value(c.used_bytes),
			new_integer_value(c.versions),
			new_integer_value(c.expired_versions),
			null_integer,
			null_integer,
			new_integer_value(after_compact),
			if a.whole { new_integer_value(c.pages_after_full) } else { null_integer },
			new_integer_value(c.pages),
			a.bytes(after_compact),
			if a.whole { a.bytes(c.pages_after_full) } else { null_bigint },
			a.bytes(c.pages),
			yes_or_no(finished),
		]
	}

	after_free_pages := a.total_pages - a.free_pages
	after_compact := after_free_pages - a.file.pages_freed
	after_full := if a.fill.total() < a.total_pages { a.fill.total() } else { a.total_pages }
	rows << [
		new_varchar_value(catalog),
		new_null_value(.is_varchar),
		new_null_value(.is_varchar),
		new_varchar_value('FILE'),
		new_integer_value(a.page_size),
		new_integer_value(a.total_pages),
		a.bytes(a.total_pages),
		if a.whole { new_bigint_value(a.file.used_bytes) } else { null_bigint },
		if a.whole { new_integer_value(a.file.versions) } else { null_integer },
		if a.whole { new_integer_value(a.file.expired_versions) } else { null_integer },
		if a.whole { new_integer_value(after_free_pages - a.file.pages) } else { null_integer },
		new_integer_value(a.free_pages),
		new_integer_value(after_compact),
		if a.whole { new_integer_value(after_full) } else { null_integer },
		new_integer_value(after_free_pages),
		a.bytes(after_compact),
		if a.whole { a.bytes(after_full) } else { null_bigint },
		a.bytes(after_free_pages),
		yes_or_no(a.finished),
	]

	return rows
}

fn (a VacuumAnalysis) bytes(pages int) Value {
	return new_bigint_value(i64(pages) * a.page_size)
}
