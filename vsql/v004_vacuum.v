// v004_vacuum.v contains VACUUM, which is not part of the standard. It makes
// the database file smaller, while other connections can still use the
// database.

module vsql

import encoding.binary
import time

// VacuumMode is how VACUUM makes the file smaller (see VacuumStatement).
enum VacuumMode {
	compact
	full
	free_pages
}

enum VacuumOptionKind {
	compact
	full
	free_pages
	timeout
	sample
}

fn (kind VacuumOptionKind) sql() string {
	return match kind {
		.compact { 'COMPACT' }
		.full { 'FULL' }
		.free_pages { 'FREE PAGES' }
		.timeout { 'TIMEOUT' }
		.sample { 'SAMPLE' }
	}
}

// VacuumOption is one of the options of VACUUM, before vsql checks the options
// (see new_vacuum_statement). value is the seconds of TIMEOUT, or the percent
// of SAMPLE.
struct VacuumOption {
	kind  VacuumOptionKind
	value Value
}

enum VacuumObjectKind {
	all
	catalog
	schema
	table
	index
}

// VacuumObject is one of the objects of VACUUM, before vsql resolves it (see
// VacuumStatement.targets).
struct VacuumObject {
	kind          VacuumObjectKind
	name          Identifier
	indexes       bool = true
	large_objects bool = true
}

// VacuumTableClause is WITH or WITHOUT INDEXES (or LARGE OBJECTS) of a TABLE.
struct VacuumTableClause {
	large_objects bool
	with          bool
}

// new_vacuum_table makes sure that INDEXES and LARGE OBJECTS each occur only
// one time.
fn new_vacuum_table(name Identifier, clauses []VacuumTableClause) !VacuumObject {
	mut seen := []bool{}
	mut indexes := true
	mut large_objects := true
	for clause in clauses {
		if clause.large_objects in seen {
			what := if clause.large_objects { 'LARGE OBJECTS' } else { 'INDEXES' }
			return sqlstate_42601('VACUUM TABLE can only have one of WITH ${what} and WITHOUT ${what}')
		}
		seen << clause.large_objects
		if clause.large_objects {
			large_objects = clause.with
		} else {
			indexes = clause.with
		}
	}

	return VacuumObject{
		kind:          .table
		name:          name
		indexes:       indexes
		large_objects: large_objects
	}
}

// new_vacuum_catalog is the name of a catalog, which is one identifier (it can
// need delimiters, such as "my-db").
fn new_vacuum_catalog(s string) !VacuumObject {
	parts := split_identifier_parts(s)!
	if parts.len != 1 {
		return sqlstate_42602('invalid catalog name: ${s}')
	}

	return VacuumObject{
		kind: .catalog
		name: Identifier{
			catalog_name: parts[0]
		}
	}
}

// VACUUM [ ON object ... ] [ COMPACT | FULL | FREE PAGES ] [ TIMEOUT seconds ]
//
// VACUUM ANALYZE [ ON object ... ] [ SAMPLE percent PERCENT ]
// [ TIMEOUT seconds ]
//
// object is ALL (the default), CATALOG name, SCHEMA name, TABLE name [ { WITH
// | WITHOUT } INDEXES ] [ { WITH | WITHOUT } LARGE OBJECTS ] or INDEX name. The
// options can be in any order, but each option can occur only one time.
struct VacuumStatement {
	objects     []VacuumObject
	mode        VacuumMode
	has_timeout bool
	timeout     time.Duration
	// analyze is true for VACUUM ANALYZE, which does not change data (see
	// VacuumStatement.analyze). sample is the percent of SAMPLE,
	// which only VACUUM ANALYZE can have (see VacuumStatement.analyze_sample).
	analyze bool
	sample  ?f64
}

// new_vacuum_statement makes sure that:
//
// - Each option occurs only one time.
// - There is only one mode.
// - ALL is the only object, if it occurs.
// - FULL is only for whole catalogs.
// - Only VACUUM ANALYZE has SAMPLE, and its percent is not more than 100
//   (a 22023 error).
fn new_vacuum_statement(objects []VacuumObject, options []VacuumOption, analyze bool) !VacuumStatement {
	if objects.len > 1 && objects.any(it.kind == .all) {
		return sqlstate_42601('VACUUM ALL can only be on its own')
	}

	mut seen := []VacuumOptionKind{}
	mut mode := VacuumMode.compact
	mut has_mode := false
	mut has_timeout := false
	mut timeout := time.Duration(0)
	mut sample := ?f64(none)
	for option in options {
		if option.kind in seen {
			return sqlstate_42601('VACUUM ${option.kind.sql()} is given more than once')
		}
		seen << option.kind

		match option.kind {
			.compact, .full, .free_pages {
				if has_mode {
					return sqlstate_42601('VACUUM can only have one of COMPACT, FULL and FREE PAGES')
				}
				has_mode = true
				mode = match option.kind {
					.full { VacuumMode.full }
					.free_pages { VacuumMode.free_pages }
					else { VacuumMode.compact }
				}
			}
			.timeout {
				has_timeout = true
				timeout = time.Duration(i64(option.value.as_f64()! * f64(time.second)))
			}
			.sample {
				if !analyze {
					return sqlstate_42601('only VACUUM ANALYZE can have SAMPLE')
				}
				percent := option.value.as_f64()!
				if percent > 100 {
					return sqlstate_22023('SAMPLE must be from 0 to 100 PERCENT')
				}
				sample = percent
			}
		}
	}

	if mode == .full && objects.any(it.kind !in [.all, .catalog]) {
		return sqlstate_42601('VACUUM FULL can only be used for ALL or a CATALOG')
	}

	return VacuumStatement{
		objects:     objects
		mode:        mode
		has_timeout: has_timeout
		timeout:     timeout
		analyze:     analyze
		sample:      sample
	}
}

// new_vacuum_analyze_statement is VACUUM ANALYZE. It can have objects,
// SAMPLE and a TIMEOUT. It cannot have COMPACT, FULL or FREE PAGES (a 42601 error), because
// it calculates the result of each of them.
fn new_vacuum_analyze_statement(objects []VacuumObject, options []VacuumOption) !VacuumStatement {
	for option in options {
		if option.kind !in [.timeout, .sample] {
			return sqlstate_42601("VACUUM ANALYZE can't have ${option.kind.sql()}")
		}
	}

	return new_vacuum_statement(objects, options, true)!
}

// vacuum_batch_pages is the maximum number of pages that COMPACT and FREE
// PAGES change before each commit. Thus other connections can use the database
// between the batches, and the changes do not need much memory. It is smaller
// for the SQL tests, so the tests have more than one batch.
const vacuum_batch_pages = $if vsqltest ? { 4 } $else { 1000 }

// VacuumRange is the keys of one of the objects (see vacuum_object), from
// start to end (but not end).
struct VacuumRange {
	start []u8
	end   []u8
	id    string
}

// VacuumTarget is a catalog that VACUUM makes smaller, and the work that VACUUM
// did on it.
@[heap]
struct VacuumTarget {
	catalog string
mut:
	// whole is true for all of the pages of the B-tree (ALL or CATALOG). If it
	// is false, VACUUM packs only the pages of ranges, which are the objects of
	// ids.
	whole  bool
	ranges []VacuumRange
	ids    []string
	// total_before and total_after are the pages of the file before the first
	// batch and after the last one.
	total_before int = -1
	total_after  int
	// packed is true after VACUUM packed all of the pages. If it is false,
	// pack_stop is the key where the next batch starts (for a whole catalog),
	// or unfinished has the objects that VACUUM did not pack.
	packed     bool
	pack_stop  []u8
	unfinished map[string]bool
	// shrunk is true when there are no free pages before the end of the file
	// (or after FULL made the file again).
	shrunk bool
	// ordered is true when the leaf pages are in the order of their keys (see
	// VacuumRun.order). Only COMPACT moves them, the other modes set it to
	// true.
	ordered bool
	// objects are the packed pages of each object (see vacuum_object).
	// file_pages_read is the number of pages that shrink moved (or that FULL
	// read).
	objects         map[string]VacuumObjectCounts
	file_pages_read int
}

// VacuumObjectCounts is the number of leaf pages of an object (see
// vacuum_object) that Btree.pack_leaves read and freed.
struct VacuumObjectCounts {
mut:
	pages_read  int
	pages_freed int
	// last_key is the first key of the last page that was read.
	last_key []u8
}

// count_read counts a leaf page that VACUUM read for owner (the object that it
// packs). If owner is empty, it counts the page for the object of its first
// key.
fn (mut objects map[string]VacuumObjectCounts) count_read(owner string, key []u8) {
	// A clone of owner, so that id is always a new string, which -autofree
	// frees.
	id := if owner != '' { owner.clone() } else { vacuum_object(key) }
	if id == '' {
		return
	}
	// The counts are changed in place, because -autofree does not free the
	// old key of a copy.
	if id !in objects {
		objects[id] = VacuumObjectCounts{}
	}
	mut object := unsafe { &objects[id] }
	object.pages_read++
	$if autofree {
		unsafe { object.last_key.free() }
	}
	object.last_key = key.clone()
}

// count_freed counts a leaf page that was freed, like count_read.
fn (mut objects map[string]VacuumObjectCounts) count_freed(owner string, key []u8) {
	id := if owner != '' { owner } else { vacuum_object(key) }
	if id == '' {
		return
	}
	mut object := objects[id] or { VacuumObjectCounts{} }
	object.pages_freed++
	objects[id] = object
}

// observe keeps the number of pages of the file, after the write connection
// opens.
fn (mut target VacuumTarget) observe(total_pages int) {
	if target.total_before < 0 {
		target.total_before = total_pages
	}
	target.total_after = total_pages
}

// add_range adds the range of the keys of an object. The keys start with
// prefix, and then the ID as a u64. It also adds the blob and fragment objects
// of the large values of the object (see blob_object_key and
// fragment_object_key).
fn (mut target VacuumTarget) add_range(prefix u8, id u64, object string) {
	if object !in target.ids {
		target.ids << object
	}
	// The keys start with prefix, or with B or F and then prefix. Locals and
	// loops, because -autofree does not free an array literal in a for loop,
	// or a call result in an expression.
	for kind in [u8(0), `B`, `F`]! {
		mut start := new_empty_bytes()
		mut end := new_empty_bytes()
		if kind != 0 {
			start.write_u8(kind)
			end.write_u8(kind)
		}
		start.write_u8(prefix)
		start.write_u64(id)
		end.write_u8(prefix)
		end.write_u64(id + 1)
		start_key := start.bytes()
		mut exists := false
		for i in 0 .. target.ranges.len {
			if target.ranges[i].start == start_key {
				exists = true
				break
			}
		}
		if !exists {
			end_key := end.bytes()
			target.ranges << VacuumRange{start_key, end_key, object}
		}
	}
}

// add_table adds the rows of a table, and its indexes and large objects.
fn (mut target VacuumTarget) add_table(storage &Storage, table Table, indexes bool, large_objects bool) ! {
	// Locals, because -autofree does not free an interpolation that is an
	// argument.
	table_object := 'TABLE ${table.id}'
	target.add_range(`R`, table.id, table_object)
	if large_objects {
		large_objects_object := 'LARGE OBJECTS ${table.id}'
		target.add_range(`L`, table.id, large_objects_object)
	}
	if indexes {
		for index in storage.table_indexes(table.id)! {
			if index.table_id == table.id {
				index_object := 'INDEX ${index.id}'
				target.add_range(`X`, index.id, index_object)
			}
		}
	}
}

// targets resolves the objects into their catalogs (in the order of their
// names), while the files have a shared lock. Each table (42P01), index
// (42704), schema (3F000) and catalog (3D000) must exist.
fn (stmt VacuumStatement) targets(mut conn Connection) ![]&VacuumTarget {
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	mut targets := map[string]&VacuumTarget{}
	objects := if stmt.objects.len > 0 { stmt.objects } else { [VacuumObject{}] }
	for object in objects {
		match object.kind {
			.all {
				for name, _ in conn.catalogs {
					vacuum_target(mut targets, name).whole = true
				}
			}
			.catalog {
				name := conn.resolve_catalog_identifier(object.name)!
				vacuum_target(mut targets, name.catalog_name).whole = true
			}
			.schema {
				name := conn.resolve_schema_identifier(object.name)!
				catalog := conn.catalog_for(name)
				mut target := vacuum_target(mut targets, name.catalog_name)
				for _, table in catalog.storage.tables {
					if table.name.schema_name == name.schema_name {
						target.add_table(catalog.storage, table, true, true)!
					}
				}
			}
			.table {
				name := conn.resolve_table_identifier(object.name, false)!
				catalog := conn.catalog_for(name)
				mut target := vacuum_target(mut targets, name.catalog_name)
				target.add_table(catalog.storage, catalog.storage.table_named(name),
					object.indexes, object.large_objects)!
			}
			.index {
				name := conn.resolve_schema_identifier(object.name)!
				catalog := conn.catalog_for(name)
				// Locals, because -autofree does not free a call result that
				// an index reads.
				all_indexes := catalog.storage.all_indexes()!
				index_id := name.storage_id()
				index := all_indexes[index_id] or {
					return sqlstate_42704('index', name.str())
				}
				// A local, because -autofree does not free an interpolation
				// that is an argument.
				index_object := 'INDEX ${index.id}'
				vacuum_target(mut targets, name.catalog_name).add_range(`X`, index.id,
					index_object)
			}
		}
	}

	mut names := targets.keys()
	names.sort()
	mut sorted := []&VacuumTarget{}
	for name in names {
		mut target := targets[name] or { continue }
		target.ranges.sort_with_compare(fn (a &VacuumRange, b &VacuumRange) int {
			return compare_bytes(a.start, b.start)
		})
		sorted << target
	}

	return sorted
}

fn vacuum_target(mut targets map[string]&VacuumTarget, catalog string) &VacuumTarget {
	if catalog !in targets {
		targets[catalog] = &VacuumTarget{
			catalog: catalog
		}
	}

	return targets[catalog] or { panic(catalog) }
}

// VacuumRun is a VACUUM that runs now.
struct VacuumRun {
	stmt  VacuumStatement
	timer Timer
mut:
	// scanned is the number of pages that VACUUM read (and moved). See
	// VacuumStatement.execute.
	scanned int
}

fn (run VacuumRun) timed_out() bool {
	return run.stmt.has_timeout && run.timer.elapsed() >= run.stmt.timeout
}

// execute makes the files of the catalogs of the objects smaller (all of the
// catalogs, if there are no objects). It cannot be in a transaction (a 25001
// error), because it changes pages, not rows, and a ROLLBACK cannot undo that.
// A different connection can have a transaction (see
// Storage.transaction_leaf_pages).
//
// The modes are:
//
// - COMPACT (the default) packs the objects of the leaf pages of the B-tree (or
//   only the pages of the objects, see VacuumTarget) into the minimum number of
//   pages (see Btree.pack_leaves). Then it makes the file shorter (see
//   Btree.shrink). Then it puts the leaf pages into the order of their keys
//   (see Btree.order_leaves). It does all three in batches of
//   vacuum_batch_pages. Each batch commits, so the file is unlocked between
//   the batches.
// - FREE PAGES only makes the files of the objects shorter.
// - FULL makes all of the B-tree again in one step (see Storage.vacuum).
//
// TIMEOUT stops VACUUM after the current batch when the time ends, and keeps
// the completed work (FULL is complete, or it changes nothing). This is not an
// error.
//
// The result is "VACUUM scanned removed": the number of pages that VACUUM read
// (and moved), and the number of pages that it removed from the files (also
// free pages). The rows of VSQL.LAST_VACUUM (see Connection.last_vacuum) have
// the same numbers for each object and file. VACUUM clears them first, so they
// are empty if VACUUM fails.
fn (stmt VacuumStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	if stmt.analyze {
		return stmt.analyze(mut conn, elapsed_parse)
	}

	t := start_timer()

	if conn.in_transaction() {
		return sqlstate_25001()
	}
	conn.set_last_vacuum([][]Value{}, false)

	mut run := VacuumRun{
		stmt:  stmt
		timer: t
	}
	mut targets := stmt.targets(mut conn)!
	defer {
		free_vacuum_targets(targets)
	}

	for mut target in targets {
		match stmt.mode {
			.full {
				target.ordered = true
				run.full(mut conn, mut target)!
			}
			.compact {
				run.pack(mut conn, mut target)!
				run.shrink(mut conn, mut target)!
				run.order(mut conn, mut target)!
			}
			.free_pages {
				target.packed = true
				target.ordered = true
				run.shrink(mut conn, mut target)!
			}
		}
	}

	mut removed := 0
	mut rows := [][]Value{}
	for target in targets {
		removed += target.pages_removed()
		// A local, because -autofree does not free a call result that is an
		// argument.
		names := vacuum_names(mut conn, target.catalog)!
		rows << target.rows(names)
	}
	conn.set_last_vacuum(rows, false)

	return new_result_msg('VACUUM ${run.scanned} ${removed}', elapsed_parse, t.elapsed())
}

fn (stmt VacuumStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN VACUUM')
}

// full makes the B-tree again (see Storage.vacuum).
fn (mut run VacuumRun) full(mut conn Connection, mut target VacuumTarget) ! {
	run.full_batch(mut conn, mut target)!
	conn.finish_write(true)!
}

fn (mut run VacuumRun) full_batch(mut conn Connection, mut target VacuumTarget) ! {
	mut catalog := conn.catalog_for(Identifier{ catalog_name: target.catalog })
	catalog.open_write_connection()!
	defer {
		catalog.release_write_connection()
	}

	target.observe(catalog.storage.btree.pager.total_pages())
	scanned, finished := catalog.storage.vacuum(run)!
	run.scanned += scanned
	target.file_pages_read += scanned
	target.packed = finished
	target.shrunk = finished
	target.observe(catalog.storage.btree.pager.total_pages())
}

// pack packs the leaf pages (of all of the B-tree, or of each range), one batch
// at a time (see Btree.pack_leaves).
fn (mut run VacuumRun) pack(mut conn Connection, mut target VacuumTarget) ! {
	if target.whole {
		mut start := []u8{}
		for !run.timed_out() {
			done, next := run.pack_batch(mut conn, mut target, start, []u8{}, '')!
			if done {
				target.packed = true
				return
			}
			start = next.clone()
			// -autofree does not free a value of a multi-return.
			$if autofree {
				unsafe { next.free() }
			}
		}
		target.pack_stop = start
		return
	}

	for i, range in target.ranges {
		// VACUUM does not pack or count a range without keys (such as the large
		// objects of a table that has no large objects).
		if !run.has_keys(mut conn, target, range)! {
			continue
		}

		mut start := range.start.clone()
		for {
			if run.timed_out() {
				for unfinished in target.ranges[i..] {
					target.unfinished[unfinished.id] = true
				}
				return
			}

			done, next := run.pack_batch(mut conn, mut target, start, range.end, range.id)!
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
	target.packed = true
}

// has_keys is true if there is an object in the range.
fn (run VacuumRun) has_keys(mut conn Connection, target VacuumTarget, range VacuumRange) !bool {
	mut catalog := conn.catalog_for(Identifier{ catalog_name: target.catalog })
	catalog.open_read_connection()!
	defer {
		catalog.release_read_connection()
	}

	// The end is not a key, because a key always has more bytes after the ID.
	mut iter := catalog.storage.btree.new_range_iterator(range.start, range.end)
	if _ := iter.next() {
		return true
	}
	if err := iter.err {
		return err
	}

	return false
}

fn (mut run VacuumRun) pack_batch(mut conn Connection, mut target VacuumTarget, start []u8, end []u8, owner string) !(bool, []u8) {
	done, next := run.pack_pages(mut conn, mut target, start, end, owner)!
	conn.finish_write(true)!

	return done, next
}

fn (mut run VacuumRun) pack_pages(mut conn Connection, mut target VacuumTarget, start []u8, end []u8, owner string) !(bool, []u8) {
	mut catalog := conn.catalog_for(Identifier{ catalog_name: target.catalog })
	catalog.open_write_connection()!
	defer {
		catalog.release_write_connection()
	}

	target.observe(catalog.storage.btree.pager.total_pages())
	read, done, next := catalog.storage.btree.pack_leaves(start, end, vacuum_batch_pages, owner, mut
		target.objects)!
	run.scanned += read
	target.observe(catalog.storage.btree.pager.total_pages())

	return done, next
}

// shrink moves pages from the end of the file into free pages, and makes the
// file shorter, one batch at a time (see Btree.shrink).
fn (mut run VacuumRun) shrink(mut conn Connection, mut target VacuumTarget) ! {
	for !run.timed_out() {
		done := run.shrink_batch(mut conn, mut target)!
		conn.finish_write(true)!
		if done {
			target.shrunk = true
			return
		}
	}
}

fn (mut run VacuumRun) shrink_batch(mut conn Connection, mut target VacuumTarget) !bool {
	mut catalog := conn.catalog_for(Identifier{ catalog_name: target.catalog })
	catalog.open_write_connection()!
	defer {
		catalog.release_write_connection()
	}

	target.observe(catalog.storage.btree.pager.total_pages())
	moved, done := catalog.storage.btree.shrink(vacuum_batch_pages)!
	run.scanned += moved
	target.file_pages_read += moved
	target.observe(catalog.storage.btree.pager.total_pages())

	return done
}

// order moves the leaf pages (of all of the B-tree, or of each range) into the
// order of their keys, one batch at a time (see Btree.order_leaves). Thus a
// scan reads pages that are next to each other in the file. This is much
// faster on a disk that must seek. order is after shrink, because shrink moves
// pages from the end of the file into pages that are not in order.
fn (mut run VacuumRun) order(mut conn Connection, mut target VacuumTarget) ! {
	ranges := if target.whole { [VacuumRange{}] } else { target.ranges }
	for range in ranges {
		mut plan := []int{}
		for {
			if run.timed_out() {
				return
			}
			done := run.order_batch(mut conn, mut target, range, mut plan)!
			conn.finish_write(true)!
			if done {
				break
			}
		}
	}
	target.ordered = true
}

fn (mut run VacuumRun) order_batch(mut conn Connection, mut target VacuumTarget, range VacuumRange, mut plan []int) !bool {
	mut catalog := conn.catalog_for(Identifier{ catalog_name: target.catalog })
	catalog.open_write_connection()!
	defer {
		catalog.release_write_connection()
	}

	moved, done := catalog.storage.btree.order_leaves(range.start, range.end, vacuum_batch_pages, mut
		plan)!
	run.scanned += moved
	target.file_pages_read += moved

	return done
}

// vacuum makes the B-tree again, so the file is as small as possible. It adds
// each object to a new B-tree in order, which fills each page (see
// split_objects). Then the new pages replace all of the pages of the file (see
// Pager.replace_pages). The file becomes shorter when the statement commits
// (see wal_checkpoint), and it has no free pages.
//
// The iterator joins the parts of a large value (see read_blob), and Btree.add
// splits it again. Thus vacuum does not copy its blob and fragment objects.
//
// A different connection can have a transaction that is still active. vacuum
// copies all of the versions of all of the objects, also the versions that a
// transaction created or expired and did not commit yet. Thus the transaction
// sees the same rows after the vacuum. The pages that it changed are now
// different pages (or after the end of the file). But it also keeps each key
// that it changed, and COMMIT and ROLLBACK find the page that has each key now
// (see Storage.transaction_page_numbers). The new B-tree stays in memory until
// vsql writes it, so it needs as much memory as the file (without its free
// space).
//
// It returns the number of pages of the B-tree that it read (it does not read
// free pages). It returns false if the TIMEOUT of the VACUUM ended first, and
// then it changes nothing. It also does not change the file when the new
// B-tree does not have fewer pages. This can occur when there is nothing to
// remove. A large value is in objects of half a page, and VACUUM cannot pack
// them closer.
fn (mut f Storage) vacuum(run VacuumRun) !(int, bool) {
	mut pager := new_memory_pager()
	// drop also frees the pager. replace_pages copies the pages it keeps.
	mut btree := new_btree(pager, f.btree.page_size)
	defer {
		unsafe { btree.drop() }
	}
	mut iter := f.btree.new_range_iterator([u8(0)], [u8(255)])
	for {
		if run.timed_out() {
			return iter.pages_read, false
		}

		object := iter.next() or { break }
		if object.key[0] in [`B`, `F`] {
			continue
		}

		// add copies the object. -autofree does not free a struct literal
		// that is an argument.
		btree.add(object)!
	}
	if err := iter.err {
		return err
	}

	pager.commit()
	if pager.pages.len < f.btree.pager.total_pages() {
		f.btree.pager.replace_pages(pager.pages, pager.root_page)!
	}

	return iter.pages_read, true
}

// pack_leaves packs the leaf pages of the B-tree. It starts at the leaf page
// that has the key start. It moves the objects of each page into the page
// before it with the same parent, while they fit (see move_objects).
//
// - If a page becomes empty, pack_leaves removes it from the B-tree (see
//   free_path). Then a search finds its keys in the page before it.
// - If not, pack_leaves changes the pointer to the page in the parent to the
//   shortest key after the keys that moved (see separator_key). It is the
//   lower bound of the keys in the page. This is not the first pointer of the
//   parent, so the pages above it do not change.
//
// pack_leaves does not pack pages of different parents together.
//
// pack_leaves also frees a leaf page without objects. vsql before v1.7.18 kept
// these pages in the B-tree (see store_leaf). Such a page has no first key, so
// pack_leaves uses the key of its pointer in the parent.
//
// It stops at the first page with a key that is not less than end (if end is
// not empty), or after it reads approximately max_pages leaf pages. It returns
// the number of leaf pages that it read, and true if it got to the end. If it
// did not get to the end, it returns the key where the next batch starts. It
// counts each page that it reads (and frees) in objects, for owner (the object
// of the range, if there is one). See count_read.
fn (mut p Btree) pack_leaves(start []u8, end []u8, max_pages int, owner string, mut objects map[string]VacuumObjectCounts) !(int, bool, []u8) {
	mut read := 0
	mut key := start.clone()
	for read < max_pages {
		mut path := []int{}
		mut positions := []int{}
		p.search_page(key, mut path, mut positions)!
		if path.len < 2 {
			// The root is the only page.
			root := p.pager.read_page(path.last())!
			if root.used > page_header_size {
				// A local, because -autofree does not free a call result that is an
				// argument.
				first_key := root.object_key(0)
				objects.count_read(owner, first_key)
			}
			return read + 1, true, []u8{}
		}

		parent_path := path[..path.len - 1].clone()
		parent := (p.pager.read_page(parent_path.last())!).objects()
		mut left_number := path.last()
		mut left := p.pager.fetch_page(left_number)!
		mut changed := false
		mut stopped := false
		mut split := false
		mut reached_end := false
		read++
		if left.used == page_header_size {
			// A search now finds the keys of the page in the page before it, or
			// in the first page of the parent. Thus pack_leaves continues from
			// the same key.
			left_key := parent[positions.last()].key
			objects.count_read(owner, left_key)
			objects.count_freed(owner, left_key)
			p.free_path(path)!
			continue
		}
		// A local, because -autofree does not free a call result that is an
		// argument.
		first_key := left.object_key(0)
		objects.count_read(owner, first_key)
		for i in positions.last() + 1 .. parent.len {
			if read >= max_pages {
				stopped = true
				break
			}

			right_number := page_pointer(parent[i])
			right := (p.pager.read_page(right_number)!).objects()
			read++
			right_key := if right.len > 0 { right[0].key } else { parent[i].key }
			objects.count_read(owner, right_key)
			if end.len > 0 && compare_bytes(right_key, end) >= 0 {
				reached_end = true
				break
			}
			moved := p.move_objects(mut left, right)!
			changed = changed || moved > 0
			if moved == right.len {
				objects.count_freed(owner, right_key)
				mut right_path := parent_path.clone()
				right_path << right_number
				p.free_path(right_path)!
				continue
			}

			if changed {
				p.store_page(left_number, left)!
			}
			left_number = right_number
			left = new_page_value(kind_leaf, p.page_size)
			for object in right[moved..] {
				left.add(object)!
			}
			changed = false
			if moved > 0 {
				p.store_page(left_number, left)!
				mut parent_page := p.pager.fetch_page(parent_path.last())!
				// Locals, because -autofree does not free a call result that is
				// an argument.
				new_key := separator_key(right[moved - 1].key, right[moved].key)
				pointer := new_page_object(new_key, 0, 0, parent[i].value)
				if p.replace_pointer(parent_path, mut parent_page, parent[i].key, pointer)! {
					// The parent split (the new key is longer), so the
					// pointers changed. pack_leaves continues from this page.
					split = true
					break
				}
			}
		}
		if changed {
			p.store_page(left_number, left)!
		}

		if stopped {
			return read, false, left.object_key(0).clone()
		}
		if reached_end {
			return read, true, []u8{}
		}
		if split {
			key = left.object_key(0).clone()
			continue
		}

		key = p.next_subtree(path, positions)!
		if key.len == 0 || (end.len > 0 && compare_bytes(key, end) >= 0) {
			return read, true, []u8{}
		}
	}

	return read, false, key
}

// move_objects moves the objects (from the start of the next page) into page
// while they fit (see objects_that_fit). It returns the number of objects that
// it moved.
fn (mut p Btree) move_objects(mut page Page, objects []PageObject) !int {
	moved, _ := objects_that_fit(int(page.used), objects, p.page_size)
	for object in objects[..moved] {
		page.add(object)!
	}

	return moved
}

// objects_that_fit is the number of the objects (from the start of the next
// page) that fit into a page with `used` bytes in it, and their size. The
// versions of a key stay together (like split_objects), so all of them fit, or
// none.
fn objects_that_fit(used int, objects []PageObject, page_size int) (int, int) {
	mut moved := 0
	mut size := 0
	for moved < objects.len {
		mut end := moved + 1
		mut group := objects[moved].length()
		for end < objects.len && objects[end].key == objects[moved].key {
			group += objects[end].length()
			end++
		}
		if used + size + group > page_size {
			break
		}

		size += group
		moved = end
	}

	return moved, size
}

// next_subtree returns the key of the pointer after the parent of the leaf page
// at the end of path (from search_page). This key is the lower bound of the
// next leaf page with a different parent. If there is no such page, the key is
// empty.
fn (mut p Btree) next_subtree(path []int, positions []int) ![]u8 {
	for level := path.len - 3; level >= 0; level-- {
		pointers := (p.pager.read_page(path[level])!).objects()
		if positions[level] + 1 < pointers.len {
			return pointers[positions[level] + 1].key.clone()
		}
	}

	return []u8{}
}

// shrink makes the file shorter. It moves the pages at the end of the file into
// the free pages before them (see move_page), lowest first. Then it removes the
// free pages at the end. It moves a maximum of max_pages pages. It returns the
// number of pages that it moved, and true if there are no free pages now. It
// links the remaining free pages again in order, so the next batch also uses
// the lowest free pages first.
fn (mut p Btree) shrink(max_pages int) !(int, bool) {
	mut free := []int{}
	mut page_number := p.pager.first_free_page()
	for page_number >= 0 {
		free << page_number
		page_number = next_free_page(p.pager.read_page(page_number)!)
	}
	free.sort()

	mut total := p.pager.total_pages()
	mut lowest := 0
	mut highest := free.len - 1
	mut moved := 0
	for {
		for highest >= lowest && free[highest] == total - 1 {
			total--
			highest--
		}
		if highest < lowest || moved >= max_pages {
			break
		}

		p.move_page(total - 1, free[lowest])!
		lowest++
		total--
		moved++
	}

	left := free[lowest..highest + 1]
	for i, number in left {
		next := if i + 1 < left.len { left[i + 1] } else { -1 }
		if next_free_page(p.pager.read_page(number)!) != next {
			p.store_page(number, new_free_page(next, p.page_size))!
		}
	}
	p.pager.set_first_free_page(if left.len > 0 { left[0] } else { -1 })
	p.pager.truncate(total)

	return moved, left.len == 0
}

// move_page copies the page from one page number to a different page number (a
// free page). It changes the pointer to the page in its parent (or the root
// page in the header). It finds the parent with a search for the first key of
// the page, or with parent_of for a leaf page without objects. Only the parent
// has the number of a page. After move_page, the caller must remove the old
// page.
fn (mut p Btree) move_page(from int, to int) ! {
	page := p.pager.fetch_page(from)!
	p.store_page(to, page)!
	if from == p.pager.root_page() {
		return p.pager.set_root_page(to)
	}

	mut parent_number := 0
	if page.used == page_header_size {
		parent_number = p.parent_of(from)!
	} else {
		path := p.search_path(page.object_key(0))!
		parent_number = path[path.index(from) - 1]
	}
	// A local, because -autofree does not free a map literal that is an
	// argument.
	moves := {
		from: to
	}
	p.repoint(parent_number, moves)!
}

// repoint changes the pointers of a page above the leaf pages. A pointer to a
// page number in moves then points to the page number that moves maps it to.
fn (mut p Btree) repoint(parent_number int, moves map[int]int) ! {
	mut parent := p.pager.fetch_page(parent_number)!
	for object in parent.objects() {
		to := moves[page_pointer(object)] or { continue }
		mut pointer := new_empty_bytes()
		pointer.write_i32(to)
		parent.delete(object.key, 0)
		parent.add(new_page_object(object.key, 0, 0, pointer.bytes()))!
	}
	p.store_page(parent_number, parent)!
}

// parent_of is the page that points to a leaf page without objects (see
// pack_leaves). A search for a key cannot find this page. parent_of reads the
// pages above the leaf pages until it finds the page. All of the leaf pages
// are at the same depth. Thus parent_of reads only the first page that a page
// points to, to find if they are leaf pages.
fn (mut p Btree) parent_of(page_number int) !int {
	mut pages := [p.pager.root_page()]
	for pages.len > 0 {
		number := pages.pop()
		pointers := (p.pager.read_page(number)!).objects().map(page_pointer(it))
		if page_number in pointers {
			return number
		}
		if (p.pager.read_page(pointers[0])!).kind != kind_leaf {
			pages << pointers
		}
	}

	return sqlstate_xx001('page ${page_number} is not in the B-tree')
}

// LeafPointer is a leaf page, and the page above it that points to it.
struct LeafPointer {
	number int
	parent int
}

// leaf_pointers returns the leaf pages that can have keys from start to end
// (but not end), in the order of their keys. Empty start and end are the first
// and last keys. It reads only the first leaf page and the pages above the
// leaf pages. If the root is the only page, it returns only the root (and its
// parent is -1). There is always at least one leaf page.
fn (mut p Btree) leaf_pointers(start []u8, end []u8) ![]LeafPointer {
	// All of the leaf pages are at the same depth.
	mut depth := 0
	mut number := p.pager.root_page()
	for {
		page := p.pager.read_page(number)!
		if page.kind == kind_leaf {
			break
		}
		number = page_pointer(page.objects()[0])
		depth++
	}

	if depth == 0 {
		return [LeafPointer{number, -1}]
	}

	mut leaves := []LeafPointer{}
	p.collect_leaves(p.pager.root_page(), depth, start, end, mut leaves)!

	return leaves
}

// collect_leaves adds the leaf pages below the page (see leaf_pointers). depth
// is the number of pages from the page to its leaf pages.
fn (mut p Btree) collect_leaves(number int, depth int, start []u8, end []u8, mut leaves []LeafPointer) ! {
	pointers := (p.pager.read_page(number)!).objects()
	for i, pointer in pointers {
		// The keys below a pointer are before the key of the next pointer. The
		// first pointer can also have keys before its own key.
		if start.len > 0 && i + 1 < pointers.len && compare_bytes(pointers[i + 1].key, start) <= 0 {
			continue
		}
		if end.len > 0 && i > 0 && compare_bytes(pointer.key, end) >= 0 {
			break
		}

		if depth == 1 {
			leaves << LeafPointer{page_pointer(pointer), number}
		} else {
			p.collect_leaves(page_pointer(pointer), depth - 1, start, end, mut leaves)!
		}
	}
}

// order_leaves moves the leaf pages from start to end (see leaf_pointers) into
// the order of their keys, or closer to it (see leaf_order). The leaf pages
// keep the same page numbers, but each can get the page number of a different
// leaf page. The pages above the leaf pages do not move. Thus a scan reads
// the leaf pages in the order of the file, and most of them are next to each
// other.
//
// Each change swaps two leaf pages (see swap_leaves). order_leaves stops after
// it moves approximately max_pages pages. It returns the number of pages that
// it moved, and true if all of the leaf pages have their new page numbers.
//
// plan has the new page numbers (see leaf_order). The next batch continues
// with the same plan. A new plan from the pages after a batch can be very
// different, because leaf_order sees only some pages in their new places. But
// if the leaf pages are not the same pages as in the plan (because a different
// connection changed the B-tree between the batches), order_leaves makes a new
// plan.
fn (mut p Btree) order_leaves(start []u8, end []u8, max_pages int, mut plan []int) !(int, bool) {
	mut leaves := p.leaf_pointers(start, end)!
	numbers := leaves.map(it.number)
	mut planned := plan.clone()
	planned.sort()
	mut sorted := numbers.clone()
	sorted.sort()
	if planned != sorted {
		plan = leaf_order(numbers)
	}
	targets := plan.clone()
	mut positions := map[int]int{}
	for i, leaf in leaves {
		positions[leaf.number] = i
	}

	mut moved := 0
	for i, target in targets {
		if leaves[i].number == target {
			continue
		}
		if moved >= max_pages {
			return moved, false
		}

		// Each leaf page before i already has its new page number. Thus the
		// leaf page that has the new page number of i now is after i.
		j := positions[target]
		p.swap_leaves(leaves[i], leaves[j])!
		positions[leaves[i].number] = j
		leaves[j] = LeafPointer{leaves[i].number, leaves[j].parent}
		leaves[i] = LeafPointer{target, leaves[i].parent}
		moved += 2
	}

	return moved, true
}

// leaf_order_steps is the maximum number of times that leaf_order sorts the
// leaf pages that are out of order (see leaf_order).
const leaf_order_steps = 20

// leaf_order returns the new page number of each leaf page. numbers are the
// page numbers of the leaf pages now, in the order of their keys. There are
// two possible orders:
//
// 1. All of the leaf pages are in order. The first leaf page gets the lowest
//    page number, the second leaf page gets the next, and so on.
// 2. The leaf pages of the longest increasing subsequence of numbers keep
//    their page numbers. Only the other leaf pages get the page numbers of
//    each other, in order (see sort_misplaced). Then the longest increasing
//    subsequence can be different, so leaf_order does this again until the
//    order does not change.
//
// The first is the best order, but a small change can move almost all of the
// pages. For example, after a page splits, its new page is at the end of the
// file. Then each leaf page after it must move by one. The second moves only
// the new page. leaf_order uses the first order, unless it moves more than two
// times the pages of the second order.
fn leaf_order(numbers []int) []int {
	mut all := numbers.clone()
	all.sort()

	// Each step only sorts some of the numbers, so the numbers are more in
	// order after each step, until a step does not change them. Then the next
	// VACUUM gets the same order, and does not move pages again.
	mut some := numbers.clone()
	for _ in 0 .. leaf_order_steps {
		before := some.clone()
		sort_misplaced(mut some)
		if some == before {
			break
		}
	}

	if pages_moved(numbers, all) <= 2 * pages_moved(numbers, some) {
		return all
	}

	return some
}

// sort_misplaced sorts the numbers that are not part of the longest increasing
// subsequence. They get the places of each other, the other numbers do not
// move.
fn sort_misplaced(mut numbers []int) {
	kept := longest_increasing(numbers)
	mut slots := []int{}
	for i, number in numbers {
		if !kept[i] {
			slots << number
		}
	}
	slots.sort()
	mut next := 0
	for i, _ in kept {
		if !kept[i] {
			numbers[i] = slots[next]
			next++
		}
	}
}

// pages_moved is the number of pages that get a different page number.
fn pages_moved(numbers []int, targets []int) int {
	mut moved := 0
	for i, number in numbers {
		if number != targets[i] {
			moved++
		}
	}

	return moved
}

// longest_increasing returns true for each number that is part of a longest
// increasing subsequence of numbers. The numbers are all different.
fn longest_increasing(numbers []int) []bool {
	// tails has the index of the last number of the best subsequence of each
	// length (the subsequence that ends with the smallest number).
	mut tails := []int{}
	mut previous := []int{len: numbers.len, init: -1}
	for i, number in numbers {
		mut low := 0
		mut high := tails.len
		for low < high {
			middle := (low + high) / 2
			if numbers[tails[middle]] < number {
				low = middle + 1
			} else {
				high = middle
			}
		}
		if low > 0 {
			previous[i] = tails[low - 1]
		}
		if low == tails.len {
			tails << i
		} else {
			tails[low] = i
		}
	}

	mut kept := []bool{len: numbers.len}
	mut i := tails.last()
	for i >= 0 {
		kept[i] = true
		i = previous[i]
	}

	return kept
}

// swap_leaves swaps the page numbers of two leaf pages. It changes the
// pointers to them in the pages above them. A leaf page does not point to
// other pages, so no other page changes.
fn (mut p Btree) swap_leaves(a LeafPointer, b LeafPointer) ! {
	page_a := (p.pager.read_page(a.number)!).clone()
	page_b := (p.pager.read_page(b.number)!).clone()
	p.store_page(a.number, page_b)!
	p.store_page(b.number, page_a)!
	if a.parent == b.parent {
		// A local, because -autofree does not free a map literal that is an
		// argument.
		swap := {
			a.number: b.number
			b.number: a.number
		}
		p.repoint(a.parent, swap)!
		return
	}

	from_a := {
		a.number: b.number
	}
	p.repoint(a.parent, from_a)!
	from_b := {
		b.number: a.number
	}
	p.repoint(b.parent, from_b)!
}

// vacuum_names has the schema, name, table name (to sort by) and type of each
// object of a catalog (see vacuum_object), for each table and index.
fn vacuum_names(mut conn Connection, catalog_name string) !map[string][]string {
	mut catalog := conn.catalog_for(Identifier{ catalog_name: catalog_name })
	catalog.open_read_connection()!
	defer {
		catalog.release_read_connection()
	}

	// The names are copies, because the map owns them. The loops borrow each
	// table and index ("mut"). -autofree copies a value of a map that a loop
	// reads, and does not free all of the copy of an index.
	mut names := map[string][]string{}
	for _, mut table in catalog.storage.tables {
		schema_name := table.name.schema_name
		name := table.name.entity_name
		names['TABLE ${table.id}'] = copy_strings([schema_name, name, name, '1 TABLE'])
		names['LARGE OBJECTS ${table.id}'] = copy_strings([schema_name, name, name, '3 LARGE OBJECTS'])
	}
	// A local, because -autofree does not free a call result that a loop or an
	// index reads.
	all_indexes := catalog.storage.all_indexes()!
	for _, index in all_indexes {
		// Locals, because an array literal copies the fields, and only the
		// array is freed after copy_strings.
		schema_name := index.name.schema_name
		name := index.name.entity_name
		table_name := index.table_name.entity_name
		names['INDEX ${index.id}'] = copy_strings([schema_name, name, table_name, '2 INDEX'])
	}

	return names
}

// pages_removed is the number of pages that VACUUM removed from the file.
fn (target VacuumTarget) pages_removed() int {
	return if target.total_before > target.total_after {
		target.total_before - target.total_after
	} else {
		0
	}
}

// rows are the rows of VSQL.LAST_VACUUM for the catalog (see
// register_vsql_schema), in the order of their names. There is one row for each
// table, index and the large objects of a table, if VACUUM packed some of its
// pages (or did not finish it). Then there is one row for the file.
//
// For a whole catalog, VACUUM counts a page for the object of its first key (it
// does not count a page with only definitions). If not, it counts each page
// that it read to pack an object for that object. This includes the pages at
// the start and end that the object shares with a different object. An object
// is finished when VACUUM packed all of its pages before the TIMEOUT.
//
// The row of the file has the pages that VACUUM moved (or that FULL read) and
// removed. The file is finished when there are no free pages.
fn (target VacuumTarget) rows(names map[string][]string) [][]Value {
	// vsql sorts the objects by their schema, table name, type and name, and
	// then the ID, so it can find the object again. An object that was
	// created or dropped after VACUUM started has no name, so the rows do not
	// have it.
	mut ids := target.objects.keys()
	for id, _ in target.unfinished {
		if id !in target.objects {
			ids << id
		}
	}
	mut sorted := []string{}
	for id in ids {
		name := names[id] or { continue }
		sorted << '${name[0]}\x00${name[2]}\x00${name[3]}\x00${name[1]}\x01${id}'
	}
	sorted.sort()

	mut rows := [][]Value{}
	for key in sorted {
		id := key.all_after('\x01')
		name := names[id] or { continue }
		object := target.objects[id] or { VacuumObjectCounts{} }
		finished := if target.whole {
			target.packed || compare_bytes(object.last_key, target.pack_stop) < 0
		} else {
			id !in target.unfinished
		}
		// A local, because -autofree does not free a call result that is an
		// argument.
		object_name := name[3][2..]
		rows << [
			new_varchar_value(target.catalog),
			new_varchar_value(name[0]),
			new_varchar_value(name[1]),
			new_varchar_value(object_name),
			new_integer_value(object.pages_read),
			new_integer_value(object.pages_freed),
			yes_or_no(finished),
		]
	}
	rows << [
		new_varchar_value(target.catalog),
		new_null_value(.is_varchar),
		new_null_value(.is_varchar),
		new_varchar_value('FILE'),
		new_integer_value(target.file_pages_read),
		new_integer_value(target.pages_removed()),
		yes_or_no(target.shrunk && target.ordered),
	]

	return rows
}

// vacuum_statement is a VACUUM or VACUUM ANALYZE (V004-01), with the objects
// after ON and its options.
fn (mut p Parser) vacuum_statement() !Stmt {
	p.expect(token_vacuum)!
	p.flag(vsql_vacuum)
	analyze := p.accept(token_analyze)
	mut objects := []VacuumObject{}
	if p.accept(token_on) {
		objects << p.vacuum_object()!
		for p.peek() in [token_all, token_catalog, token_schema, token_table, token_index] {
			objects << p.vacuum_object()!
		}
	}
	mut options := []VacuumOption{}
	for p.peek() in [token_compact, token_full, token_free, token_timeout, token_sample] {
		token := p.peek()
		p.pos++
		options << match token {
			token_compact {
				VacuumOption{
					kind: .compact
				}
			}
			token_full {
				VacuumOption{
					kind: .full
				}
			}
			token_free {
				p.expect(token_pages)!
				VacuumOption{
					kind: .free_pages
				}
			}
			token_timeout {
				VacuumOption{
					kind:  .timeout
					value: p.unsigned_numeric_literal()!
				}
			}
			token_sample {
				percent := p.unsigned_numeric_literal()!
				p.expect(token_percent)!
				VacuumOption{
					kind:  .sample
					value: percent
				}
			}
			else {
				return unhandled()
			}
		}
	}

	if analyze {
		return Stmt(new_vacuum_analyze_statement(objects, options)!)
	}
	if objects.len == 0 && options.len == 0 {
		return Stmt(VacuumStatement{})
	}

	return Stmt(new_vacuum_statement(objects, options, false)!)
}

// vacuum_object is an object of a VACUUM: ALL, or a catalog, schema, table
// (with its clauses) or index.
fn (mut p Parser) vacuum_object() !VacuumObject {
	token := p.peek()
	p.pos++
	match token {
		token_all {
			return VacuumObject{
				kind: .all
			}
		}
		token_catalog {
			return new_vacuum_catalog(p.identifier_name()!)!
		}
		token_schema {
			return VacuumObject{
				kind: .schema
				name: p.schema_name()!
			}
		}
		token_table {
			name := p.table_name()!
			mut clauses := []VacuumTableClause{}
			for p.peek() in [token_with, token_without] {
				with := p.peek() == token_with
				p.pos++
				if p.accept(token_indexes) {
					clauses << VacuumTableClause{
						with: with
					}
				} else {
					p.expect(token_large)!
					p.expect(token_objects)!
					clauses << VacuumTableClause{
						large_objects: true
						with:          with
					}
				}
			}
			return new_vacuum_table(name, clauses)!
		}
		token_index {
			// A local, because -autofree does not free the argument of
			// new_*_identifier.
			qualified := p.local_or_schema_qualified_name()!
			return VacuumObject{
				kind: .index
				name: new_table_identifier(qualified.identifier)!
			}
		}
		else {
			return unhandled()
		}
	}
}

// vacuum_object is the object of a key:
//
// - "TABLE id" for a row.
// - "INDEX id" for an index entry.
// - "LARGE OBJECTS id" for a part of a large value (id is the table ID).
// - Empty for all other keys (such as a table definition).
//
// A blob or fragment object is part of the object of the value.
fn vacuum_object(key []u8) string {
	if key.len < 9 {
		return ''
	}

	id := binary.big_endian_u64(key[1..9])
	return match key[0] {
		`B`, `F` { vacuum_object(key[1..]) }
		`R` { 'TABLE ${id}' }
		`X` { 'INDEX ${id}' }
		`L` { 'LARGE OBJECTS ${id}' }
		else { '' }
	}
}
