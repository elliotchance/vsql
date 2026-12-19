// storage.v contains Storage, which does the usual operations on the objects
// in the pages of a catalog, such as to read tables and rows.
//
// A Storage stays between the operations on the file, because it keeps the
// schema in memory.
//
// ISO/IEC 9075-1:2023, 4.4.12, SQL-data

module vsql

import os

enum TransactionState {
	not_active
	// reading is an SQL-transaction (from START TRANSACTION, not an implicit
	// transaction) that did not change data yet. It does not have a
	// transaction ID. Thus it does not need a write lock or a change to the
	// header, and it operates on a database that vsql can only read.
	//
	// Each statement reads like a statement on its own (see isolation_start).
	// The isolation lock keeps a SERIALIZABLE transaction isolated (see
	// isolation.v). A REPEATABLE READ transaction is in this state only if vsql
	// could only read the database when the transaction started (see
	// snapshot_pending). The first statement that changes the database makes
	// the transaction active (see CatalogConnection.open_write_connection).
	reading
	// active is an SQL-transaction (from START TRANSACTION, not an implicit
	// transaction) that changed the database. While a transaction is active,
	// an isolation block does not start or end a transaction (see
	// isolation_start).
	active
}

struct Storage {
mut:
	header Header
	// schema_loads increases each time that the schema in memory changes, see
	// PlanCache.
	schema_loads u64
	// catalog is the connection of the storage. A large value uses it to lock
	// the file, to read the value after its statement (see read_large_value).
	// file_locks is the number of locks on the file now.
	catalog    &CatalogConnection = unsafe { nil }
	file_locks int
	// chunk_arena is the arena for each chunk of a large value that vsql writes
	// while a statement arena is active. vsql uses it again for each chunk (see
	// Storage.chunk_arena_begin).
	chunk_arena voidptr
	// definitions_arena has the tables, views, schemas and indexes of the
	// catalog (see definitions_begin).
	definitions_arena voidptr
	// definition_boxes are the nodes of the table definitions that vsql parsed
	// (see table_definition_boxes). A Table shares them (for example, in the
	// search condition of a CHECK constraint), and so does each copy of the
	// Table. Thus, they stay until the connection closes.
	definition_boxes &AstBoxes = unsafe { nil }
	// cache_size is the number of pages that the pager of each operation keeps
	// in memory (see ConnectionOptions.cache_size).
	cache_size int
	// vsql replaces btree for each operation, because each operation needs a
	// new pager.
	btree Btree
	// The table definitions are in memory, because most operations need them
	// (for example, to read and write rows). vsql loads all of the tables when
	// it opens the database.
	tables map[string]Table
	// views are in memory, like tables (see View).
	views map[string]View
	// The first statement opens file. It stays open until the connection
	// closes, because to open and close it takes more time than the
	// statement. vsql locks it only during each statement. It is unbuffered,
	// so vsql does not use data that it read before the lock. If a different
	// file replaces the file at the path, vsql uses file_identity to open it
	// again (see lock_file).
	file          os.File
	file_identity FileIdentity
	// log is the write-ahead log, which also stays open.
	log WalLog
	// vsql has data_lock while file is open (see DataFileLock).
	data_lock DataFileLock
	// transaction_state is the state of the SQL-transaction (see
	// TransactionState).
	transaction_state TransactionState
	// transaction_id is the ID of the active transaction, or zero if no
	// transaction is active. If no transaction is active, each statement gets
	// an implicit transaction.
	transaction_id u64
	// isolation_depth is the number of isolation blocks that are open. Thus an
	// isolation block inside a different isolation block (such as when
	// delete_table calls delete_identity) is part of the same implicit
	// transaction.
	isolation_depth int
	// transaction_pages has the numbers of all of the pages that this
	// transaction changed. COMMIT and ROLLBACK read these pages again, to
	// remove the old versions or the new versions of its objects.
	transaction_pages map[int]bool
	// transaction_keys has the key of each object that an explicit
	// transaction created or expired. While the transaction is active, a
	// different connection can split a page. This moves objects to a page that
	// is not in transaction_pages (see transaction_page_numbers).
	transaction_keys map[string]bool
	// The schemas are in memory, like the tables.
	schemas map[string]Schema
	// The indexes are also in memory, because each write to a table must change
	// its indexes. Their keys are the storage_id of their name (which is in the
	// schema of their table).
	indexes map[string]Index
	// read_only is true when the file has only a shared lock. A read only
	// statement (outside of an explicit transaction) uses the transaction ID 0,
	// because it must not change the header (see isolation_start).
	read_only bool
	// undo is the UndoLog of btree, which owns it (vsql replaces btree for
	// each operation). See UndoLog.
	undo &UndoLog = unsafe { nil }
	// file_pager is the pager of btree when the database is a file. It keeps
	// the pages that the current statement changed until the commit.
	file_pager &FilePager = unsafe { nil }
	// pager_wal is the position of the write-ahead log (its salt and tail) at
	// the last time that the cache of file_pager was the same as the file (see
	// open). It is none when vsql does not know this.
	pager_wal ?WalPosition
	// deferred is true while file_pager has pages that vsql did not write to
	// the file yet. Statements of the current SERIALIZABLE transaction changed
	// these pages (see prepare_commit).
	deferred bool
	// rollback_needs_pages is true after the current transaction wrote a page
	// to the file, or changed a sequence (a rollback must keep that change).
	// Then ROLLBACK cannot only discard the pages that it kept (see
	// drop_kept_pages).
	rollback_needs_pages bool
	// snapshot is the state before the current statement that changes the
	// database (see begin_statement).
	snapshot StatementSnapshot
	// sequence_values has the values of the sequences that the current
	// statement changed. vsql keeps them if the statement fails (see
	// discard_statement).
	sequence_values map[string]PageObject
	// vsql has the session lock while the connection is open. It uses the lock
	// to find transactions of connections that do not exist now (see
	// recover).
	session SessionLock
	// isolation_error is the first error from isolation_end in end_isolation.
	// The statement must fail with this error (see take_isolation_error).
	isolation_error ?IError
	// constraint_modes are the constraint modes that SET CONSTRAINTS set for
	// the current (or next) transaction. The value is true for DEFERRED. The
	// key is the schema and name of the constraint (see constraint_key). A
	// deferrable constraint that is not here has its initial constraint mode.
	constraint_modes map[string]bool
	// deferred_checks are the deferred constraints that a statement in the
	// current transaction did not check, with the storage ID of their table.
	// When a constraint becomes immediate, vsql checks it for all of the rows
	// of its table (see check_deferred_constraints).
	deferred_checks map[string]string
	// checks_arena has the storage IDs of deferred_checks (-d vsql_arena).
	// They stay only until the transaction ends (see defer_check and
	// end_constraint_modes).
	checks_arena voidptr
	// isolation is the isolation lock. SERIALIZABLE transactions lock it, and a
	// commit of changes needs it (see isolation.v).
	isolation IsolationLock
	// commit_locked is true when the current statement knows that it can
	// commit (see lock_commit).
	commit_locked bool
	// deferral is the deferral lock. This connection has an exclusive lock
	// while it keeps pages in memory (see prepare_commit). A statement on a
	// different connection that changes the database has a shared lock (see
	// CatalogConnection.open_write_connection). statement_deferral is true when
	// the current statement has the lock.
	deferral           IsolationLock
	statement_deferral bool
	// wal_prepared is the current statement after vsql added it to the
	// write-ahead log, but before it commits (see prepare_commit).
	wal_prepared ?&WalPrepared
	// snapshot_isolation is true while a REPEATABLE READ transaction is active.
	// The transaction sees transaction_snapshot (see take_snapshot).
	snapshot_isolation   bool
	transaction_snapshot TransactionSnapshot
	// snapshot_pending is true for a REPEATABLE READ transaction that did not
	// take its snapshot yet, because vsql could only read the database when it
	// started (see CatalogConnection.start_transaction). The transaction takes
	// the snapshot when it first changes the database (see begin_transaction).
	//
	// Until then, no transaction that it cannot see can commit after
	// snapshot_header (the header when it started). This is because a COMMIT
	// can remove the versions of rows that it must see (see remove_expired).
	// Thus, if a transaction ended after snapshot_header, a statement fails
	// with a serialization failure (see open).
	snapshot_pending bool
	snapshot_header  Header
}

// StatementSnapshot is the state in memory of Storage before a statement that
// changes the database. A statement that fails must not change data (ISO/IEC
// 9075-2:2023, 4.41.5). Thus vsql puts this state back, and never writes the
// pages that the statement changed.
struct StatementSnapshot {
mut:
	header            Header
	tables            map[string]Table
	views             map[string]View
	schemas           map[string]Schema
	indexes           map[string]Index
	transaction_state TransactionState
	transaction_id    u64
	transaction_pages map[int]bool
	transaction_keys  map[string]bool
	isolation_depth   int
	// vsql puts back snapshot_isolation and transaction_snapshot, because a
	// START TRANSACTION, COMMIT or ROLLBACK that fails does not change them.
	snapshot_isolation   bool
	transaction_snapshot TransactionSnapshot
	// in_statement is true between begin_statement and the end of the
	// statement.
	in_statement bool
	// schema_saved is true after vsql copies tables, schemas and indexes (see
	// save_schema). pages_saved is true after vsql copies transaction_pages
	// (see save_transaction_pages). begin_statement does not copy them,
	// because most statements do not change them.
	schema_saved bool
	pages_saved  bool
	// added_pages and added_keys are the pages and keys that the statement
	// added to transaction_pages and transaction_keys (see
	// add_transaction_pages). If the statement fails, vsql removes them. vsql
	// does not copy transaction_pages and transaction_keys, because they become
	// larger with each statement of a transaction.
	added_pages []int
	added_keys  []string
	// A statement that fails did not change data, so vsql removes the entries
	// that it added to the undo log. A statement that changes older entries
	// also puts a copy of them in undo_entries (see keep_undo_log).
	undo_length    int
	undo_recording bool
	undo_kept      bool
	undo_entries   []UndoEntry
}

// free_saved frees the data that the snapshot owns before vsql replaces the
// snapshot, because -autofree does not free a struct field that the code
// replaces. Its transaction_snapshot has its own copy of the list of active
// transactions, because begin_statement copies the list.
@[manualfree]
fn (mut s StatementSnapshot) free_saved() {
	$if autofree {
		unsafe {
			s.header.reserved.free()
			s.transaction_snapshot.active.free()
			s.added_pages.free()
			// Each key is a copy (see add_transaction_pages), and free() also
			// frees the keys.
			s.added_keys.free()
			if s.undo_kept {
				free_undo_entries(mut s.undo_entries)
			}
			if s.schema_saved {
				// The tables, views, schemas and indexes are copies (see
				// save_schema). drop_map also frees each value, which free()
				// does not.
				drop_map(mut s.tables)
				drop_map(mut s.views)
				drop_map(mut s.schemas)
				drop_map(mut s.indexes)
			} else {
				free_map(&s.tables)
				free_map(&s.views)
				free_map(&s.schemas)
				free_map(&s.indexes)
			}
			free_map(&s.transaction_pages)
			free_map(&s.transaction_keys)
		}
	}
}

fn C.map__free(m voidptr)

fn C.map__set(m voidptr, key voidptr, value voidptr)

// free_map frees a map before the code replaces the map. Use it instead of
// map.free(). The map that map.free() leaves can be read but not changed. Do
// not change the map again until the code replaces it.
@[unsafe]
fn free_map(m voidptr) {
	$if autofree {
		C.map__free(m)
	}
}

// free_unfreed_string frees a local string that -autofree does not free,
// for example because the local was an argument of a call.
@[unsafe]
fn free_unfreed_string(s string) {
	$if autofree {
		$if !vsql_arena ? {
			unsafe { s.free() }
		}
	}
}

// StringMapBox has the same layout as a map[string]string. -autofree frees
// the fields of a struct copy, but not a copy of a map
// (https://github.com/vlang/v/issues/33839).
struct StringMapBox {
	m map[string]string
}

// drop_string_map frees m with its keys and values, for a manualfree function.
// owned is a copy that the function owns, so -autofree frees it at the end.
fn drop_string_map(m &map[string]string) {
	owned := unsafe { *(&StringMapBox(m)) }
	_ = owned
}

// drop_map frees the keys and the values of a map of definitions (such as the
// tables). Use it before vsql replaces the map, and do not use the map again
// until then. An assignment to a field through a reference, and free_map, do
// not free the values. An assignment through the dereferenced pointer frees
// them. free_map then frees the new empty map.
fn drop_map[T](mut m map[string]T) {
	$if autofree {
		$if !vsql_arena ? {
			unsafe {
				*m = map[string]T{}
				free_map(m)
			}
		}
	}
}

// clear_sequence_values empties sequence_values (with the arena paused, see
// arena_pause). free_sequence_values frees a copy of sequence_values. The key
// and the value of each item are copies (see sequence_next_value), and clear()
// and free_map do not free them.
//
// vsql frees and replaces the map, and does not clear it, because clear() also
// does not free its keys.
fn (mut f Storage) clear_sequence_values() {
	$if autofree {
		if f.sequence_values.len > 0 {
			free_sequence_values(mut f.sequence_values)
			f.sequence_values = map[string]PageObject{}
		}
	} $else {
		f.sequence_values.clear()
	}
}

// set_sequence_value keeps the new value of a sequence (or of an identity
// column) that the statement issued. The value stays after the statement ends
// (see arena_pause), thus set_sequence_value copies the key and value while the
// arena is paused. The key of the map is in the arena of the statement, and the
// map keeps a copy. If the statement already issued a value, set_sequence_value
// replaces and frees that value.
fn (mut f Storage) set_sequence_value(object PageObject, value []u8) {
	// A local, because -autofree does not free a call result in an
	// interpolation.
	object_key := object.key.bytestr()
	key := '${object_key}:${object.tid}'
	// Free the old value through a pointer into the map, because "for k, mut
	// old in" can give a copy of the value (with -autofree).
	$if autofree {
		if key in f.sequence_values {
			mut old := unsafe { &f.sequence_values[key] }
			unsafe {
				old.key.free()
				old.value.free()
			}
		}
	}
	arena_h := arena_pause()
	f.sequence_values[key] = PageObject{
		...object
		key:   object.key.clone()
		value: value.clone()
	}
	arena_resume(arena_h)
}

fn free_sequence_values(mut values map[string]PageObject) {
	$if autofree {
		for _, mut obj in values {
			unsafe {
				obj.key.free()
				obj.value.free()
			}
		}
		unsafe { free_map(&values) }
	}
}

// begin_statement starts a statement that changes the database. Call it at the
// start of the statement, after vsql locks the file. The statement must end
// with commit_statement or discard_statement.
fn (mut f Storage) begin_statement() {
	// The changes that this makes stay after the statement ends (see
	// arena_pause).
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	f.snapshot.free_saved()
	f.snapshot = StatementSnapshot{
		header:               Header{
			...f.header
			reserved: f.header.reserved.clone()
		}
		transaction_state:    f.transaction_state
		transaction_id:       f.transaction_id
		isolation_depth:      f.isolation_depth
		snapshot_isolation:   f.snapshot_isolation
		transaction_snapshot: f.transaction_snapshot
		in_statement:         true
		undo_length:          f.undo.entries.len
		undo_recording:       f.undo.recording
	}
	f.btree.written_pages.clear()
	f.btree.written_keys.clear()
	f.clear_sequence_values()
	if f.file_pager != unsafe { nil } {
		f.file_pager.begin()
	}
}

// save_schema copies tables, schemas and indexes, so vsql can put them back if
// the statement fails. Call it before a change to them.
fn (mut f Storage) save_schema() {
	// The definitions stay as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	if f.snapshot.in_statement && !f.snapshot.schema_saved {
		drop_map(mut f.snapshot.tables)
		drop_map(mut f.snapshot.views)
		drop_map(mut f.snapshot.schemas)
		drop_map(mut f.snapshot.indexes)
		f.snapshot.tables = f.tables.clone()
		f.snapshot.views = f.views.clone()
		f.snapshot.schemas = f.schemas.clone()
		f.snapshot.indexes = f.indexes.clone()
		f.snapshot.schema_saved = true
	}
}

// save_transaction_pages copies transaction_pages and transaction_keys, so
// vsql can put them back if the statement fails. Call it before vsql replaces
// them. To add to them, use add_transaction_pages.
fn (mut f Storage) save_transaction_pages() {
	// The changes that this makes stay after the statement ends (see
	// arena_pause).
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	if f.snapshot.in_statement && !f.snapshot.pages_saved {
		unsafe {
			free_map(&f.snapshot.transaction_pages)
			free_map(&f.snapshot.transaction_keys)
		}
		f.snapshot.transaction_pages = f.transaction_pages.clone()
		f.snapshot.transaction_keys = f.transaction_keys.clone()
		f.snapshot.pages_saved = true
	}
}

// add_transaction_pages adds the pages and keys that the B-tree wrote to the
// transaction. It records only the new pages and keys, so vsql can remove them
// if the statement fails (see discard_statement).
@[manualfree]
fn (mut f Storage) add_transaction_pages(keys bool) {
	// The changes that this makes stay after the statement ends (see
	// arena_pause).
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	for page_number, _ in f.btree.written_pages {
		if page_number !in f.transaction_pages {
			f.transaction_pages[page_number] = true
			if f.snapshot.in_statement {
				f.snapshot.added_pages << page_number
			}
		}
	}

	// Each key is a copy (-autofree copies the key of "for key, _ in"), and
	// vsql frees it. The map makes its own copy, and added_keys gets a clone.
	if keys {
		for key, _ in f.btree.written_keys {
			if key !in f.transaction_keys {
				f.transaction_keys[key] = true
				if f.snapshot.in_statement {
					// The function is manualfree, so the push does not copy.
					f.snapshot.added_keys << key.clone()
				}
			}
			$if autofree {
				unsafe { key.free() }
			}
		}
	}
}

// transaction_page_numbers returns the pages that can have objects that the
// explicit transaction created or expired. These are the pages that it
// changed, and the page that has each key that it wrote now.
//
// While the transaction is active, a different connection can split a page
// (the transaction does not lock the file between statements). This moves
// objects into a new page that this connection did not write. Without these
// pages, COMMIT and ROLLBACK do not find those objects. Then a rolled back
// change stays visible, or an expired version stops all changes to the row. A
// split keeps the versions of a key together (see split_objects), so they are
// all on the page that has the key.
fn (mut f Storage) transaction_page_numbers() ![]int {
	mut pages := map[int]bool{}
	leaf_pages := f.transaction_leaf_pages()!
	for page_number in leaf_pages {
		pages[page_number] = true
	}
	for key, _ in f.transaction_keys {
		// A local, because -autofree does not free the argument (it cannot
		// prove that search_path does not keep it).
		key_bytes := key.bytes()
		path := f.btree.search_path(key_bytes)!
		pages[path.last()] = true
	}

	return pages.keys()
}

// transaction_leaf_pages returns the pages that the transaction changed, but
// not the pages that are no longer leaf pages of the B-tree.
//
// While the transaction is active, a different connection can do a VACUUM,
// which replaces all of the pages (see Storage.vacuum). Then a page that the
// transaction changed can be after the end of the file, or not a leaf. vsql
// reads the other pages only for the objects of this transaction. Thus a page
// that does not have these objects now is not a problem, and
// transaction_page_numbers finds the pages of its keys again.
fn (mut f Storage) transaction_leaf_pages() ![]int {
	mut pages := []int{}
	total := f.btree.pager.total_pages()
	for page_number, _ in f.transaction_pages {
		if page_number < total && f.btree.pager.read_page(page_number)!.kind == kind_leaf {
			pages << page_number
		}
	}

	return pages
}

// set_deferred_checks replaces the deferred constraints that vsql checks at the
// end of the transaction (see deferred_checks) with a copy of checks. This is
// because they stay after the statement ends (see arena_pause). It frees the
// map that it replaces, and copies each storage ID into checks_arena (see
// add_deferred_check).
fn (mut f Storage) set_deferred_checks(checks map[string]string) {
	arena_h := arena_pause()
	unsafe { free_map(&f.deferred_checks) }
	f.deferred_checks = map[string]string{}
	arena_resume(arena_h)
	keys := checks.keys()
	for key in keys {
		f.add_deferred_check(key, checks[key])
	}
}

// keep_undo_log copies the undo log, so vsql can put it back if the current
// statement fails. Call it before the statement removes entries from the undo
// log.
fn (mut f Storage) keep_undo_log() {
	// The changes that this makes stay after the statement ends (see
	// arena_pause).
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	if f.snapshot.undo_kept {
		free_undo_entries(mut f.snapshot.undo_entries)
	}
	f.snapshot.undo_kept = true
	f.snapshot.undo_entries = f.undo.entries.clone()
}

// free_undo_entries frees the copies of the objects that the entries have (see
// Btree.record_undo and keep_undo_log), and empties the list. This is because
// -autofree does not free them when the code replaces the list. Call it only
// while the arena is paused (see arena_pause).
//
// With -autofree, trim frees each entry (and its object), and free() makes a
// new empty list.
@[manualfree]
fn free_undo_entries(mut entries []UndoEntry) {
	$if autofree {
		entries.trim(0)
		unsafe { entries.free() }
	} $else {
		entries = []UndoEntry{}
	}
}

// end_savepoints forgets the undo log at the end of a transaction.
fn (mut f Storage) end_savepoints() {
	// The changes that this makes stay after the statement ends (see
	// arena_pause).
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	f.keep_undo_log()
	f.undo.recording = false
	free_undo_entries(mut f.undo.entries)
}

// commit_statement keeps the changes of the current statement. For a file,
// vsql writes them through the write-ahead log (see wal_prepare and
// wal_finish).
fn (mut f Storage) commit_statement(path string) ! {
	f.prepare_commit(path)!
	f.finish_commit(path)!
}

// prepare_commit is the first half of commit_statement. It does the steps that
// can fail, but it does not commit (see wal_prepare). After it, call
// finish_commit, or call discard_statement to stop.
fn (mut f Storage) prepare_commit(path string) ! {
	// The log that this writes stays only until finish_commit, in the same
	// statement. Thus, it does not pause the arena (see arena_pause), but it
	// pauses the arena to lock.
	if path == ':memory:' {
		return
	}

	f.header.root_page = f.btree.pager.root_page()
	f.header.free_page = f.btree.pager.first_free_page()

	// A SERIALIZABLE transaction that changes the database has an exclusive
	// isolation lock until it ends. While it has the lock, no other connection
	// can change the file (see CatalogConnection.open_write_connection). Thus
	// vsql can keep the pages that its statements change (and the header) in
	// memory, and write them to the file one time, when it ends. vsql writes
	// them before that if their total size is more than max_kept_pages_size.
	//
	// This occurs only while no other transaction is active. A transaction that
	// is already active can need to change the file (possibly only to roll
	// back) before this transaction ends. A transaction that starts later
	// waits for this transaction. This starts with the first statement that
	// changes a page. Thus the start of the transaction (which changes only the
	// header) does not make other transactions wait.
	if f.transaction_state == .active && f.isolation.state == .exclusive
		&& f.file_pager.dirty.len > 0
		&& i64(f.file_pager.dirty.len) * f.header.page_size <= max_kept_pages_size
		&& f.is_only_transaction()
		&& f.lock_deferral_paused() {
		f.deferred = true
		return
	}

	// An earlier statement can leave its prepared frames (see
	// discard_statement), and -autofree does not free the old value of a field
	// that is assigned.
	if prepared := f.wal_prepared {
		free_wal_prepared(prepared)
		f.wal_prepared = none
	}
	f.wal_prepared = wal_prepare(mut f.file, path, mut f.log, f.header, f.file_pager,
		f.transaction_state == .active) or {
		f.must_undo_pages()
		return io_error(err)
	}
}

// must_undo_pages is for when vsql cannot write the kept pages to the log. Some
// of them can be in the log already (without a commit frame). Thus a ROLLBACK
// must undo the changes and commit the undo. It must not only discard the pages
// (see drop_kept_pages). vsql still keeps the pages, because the transaction
// can still be active.
fn (mut f Storage) must_undo_pages() {
	f.rollback_needs_pages = true
}

// max_kept_pages_size is the maximum memory for the pages that a transaction
// keeps until it ends (see prepare_commit). Thus a transaction that changes
// many rows needs less memory. When the pages become larger, vsql writes them
// to the file, and the transaction starts to keep pages again.
const max_kept_pages_size = i64(64 * 1024 * 1024)

// lock_deferral_paused is lock_deferral for prepare_commit, because the lock
// stays after the statement ends (see arena_pause).
fn (mut f Storage) lock_deferral_paused() bool {
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	return f.lock_deferral()
}

// lock_deferral returns true if this connection has an exclusive deferral
// lock. It tries to get the lock, but it does not wait (see prepare_commit).
fn (mut f Storage) lock_deferral() bool {
	if f.deferral.state == .exclusive {
		return true
	}
	f.deferral.acquire(.exclusive, 0, '') or { return false }

	return f.deferral.state == .exclusive
}

// drop_kept_pages discards all of the changes that the transaction kept in
// memory (see prepare_commit), when the file has none of its changes (see
// rollback_needs_pages). Thus a ROLLBACK does not have to undo them. vsql reads
// the header from the file again. That header still shows the transaction as
// active. vsql does not use the IDs that the transaction used again (like a
// ROLLBACK that undoes its changes).
fn (mut f Storage) drop_kept_pages() ! {
	// The header is read in the statement's arena, and set_header keeps a copy
	// of it (see arena_pause).
	mut header := read_header(mut f.file)!
	f.file_pager.drop_dirty(header.root_page, header.free_page)
	header.row_id = f.header.row_id
	header.table_id = f.header.table_id
	header.index_id = f.header.index_id
	f.set_header(&header)

	// The file does not have the pages and keys that the transaction changed.
	// The maps stay after the statement ends, thus vsql clears them and does
	// not replace them.
	f.save_transaction_pages()
	arena_h := arena_pause()
	f.transaction_pages.clear()
	f.transaction_keys.clear()
	arena_resume(arena_h)
}

// is_only_transaction is true if no transaction other than the current one is
// active.
fn (f Storage) is_only_transaction() bool {
	for tid in f.header.active_transaction_ids.tids {
		if tid != 0 && tid != f.transaction_id {
			return false
		}
	}

	return true
}

// finish_commit is the second half of commit_statement, after prepare_commit.
fn (mut f Storage) finish_commit(path string) ! {
	f.snapshot.in_statement = false
	if path == ':memory:' {
		if mut f.btree.pager is MemoryPager {
			f.btree.pager.commit()
		}

		return
	}

	mut prepared := f.wal_prepared or {
		// vsql keeps the pages until the transaction ends (see
		// prepare_commit).
		return
	}
	f.wal_prepared = none
	defer {
		free_wal_prepared(prepared)
	}
	wal_finish(mut f.file, path, mut prepared) or {
		f.pager_wal = none
		f.must_undo_pages()
		return io_error(err)
	}
	// The data about the log, the cache and the locks stays after the
	// statement ends (see arena_pause).
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	f.log.finished(prepared)

	// The pages are in the file now, so the cache also has them. The end of the
	// log is now after this statement (see open).
	if f.transaction_state == .active && prepared.pages.len > 0 {
		f.rollback_needs_pages = true
	}
	f.file_pager.committed()
	f.pager_wal = WalPosition{prepared.salt, prepared.tail + prepared.size}
	f.deferred = false
	f.deferral.release()
}

// discard_statement discards the changes of the current statement, because it
// failed. But it keeps the values that sequences issued: "changes to the
// current base value of a sequence generator are not controlled by
// SQL-transactions" (ISO/IEC 9075-2:2023, 4.29.2).
@[manualfree]
fn (mut f Storage) discard_statement(path string) ! {
	// The changes that this makes stay after the statement ends (see
	// arena_pause). But at the end, it writes the sequence values again in the
	// arena of the statement (the functions that it calls pause the arena for
	// the data that they keep).
	arena_h := arena_pause()
	// Replace the sequence values with an empty map (clone() copies each value,
	// and the values in the map then leak). vsql frees them after it writes
	// them again.
	mut sequence_values := map[string]PageObject{}
	unsafe {
		mut tmp := [128]u8{}
		n := int(sizeof(map[string]PageObject))
		vmemcpy(&tmp[0], &sequence_values, n)
		vmemcpy(&sequence_values, &f.sequence_values, n)
		vmemcpy(&f.sequence_values, &tmp[0], n)
	}
	defer {
		free_sequence_values(mut sequence_values)
	}

	// vsql ignores the frames in the log, because they have no commit frame.
	// The log stays open for the next statement.
	if prepared := f.wal_prepared {
		free_wal_prepared(prepared)
	}
	f.wal_prepared = none
	// The pages that earlier statements of the transaction kept are still the
	// newest pages (see FilePager.discard).
	if !f.deferred {
		f.pager_wal = none
	}

	f.set_header(&f.snapshot.header)
	// The definitions that vsql puts back stay as long as the catalog, as the
	// definitions that they replace do (see definitions_begin).
	if f.snapshot.schema_saved {
		definitions_h := f.definitions_begin()
		drop_map(mut f.tables)
		drop_map(mut f.views)
		drop_map(mut f.schemas)
		drop_map(mut f.indexes)
		f.tables = f.snapshot.tables.clone()
		f.views = f.snapshot.views.clone()
		f.schemas = f.snapshot.schemas.clone()
		f.indexes = f.snapshot.indexes.clone()
		f.definitions_end(definitions_h)
	}
	f.transaction_state = f.snapshot.transaction_state
	f.transaction_id = f.snapshot.transaction_id
	f.isolation_depth = f.snapshot.isolation_depth
	f.snapshot_isolation = f.snapshot.snapshot_isolation
	// Free the list of active transactions that this replaces (see
	// take_snapshot). The snapshot keeps its own list (see free_saved).
	$if autofree {
		unsafe { f.transaction_snapshot.active.free() }
	}
	f.transaction_snapshot = f.snapshot.transaction_snapshot
	// A transaction that did not change data has no rows for a deferred
	// constraint to check. COMMIT does not lock its file to check them (see
	// TransactionState).
	if f.transaction_state == .reading {
		f.deferred_checks.clear()
	}
	if f.snapshot.pages_saved {
		unsafe {
			free_map(&f.transaction_pages)
			free_map(&f.transaction_keys)
		}
		f.transaction_pages = f.snapshot.transaction_pages.clone()
		f.transaction_keys = f.snapshot.transaction_keys.clone()
	}
	// vsql possibly made the copy after the statement added to them.
	for page_number in f.snapshot.added_pages {
		f.transaction_pages.delete(page_number)
	}
	// Use an index. "for key in" copies each key (with -autofree), and vsql
	// does not free the copies while the arena is paused.
	for i in 0 .. f.snapshot.added_keys.len {
		f.transaction_keys.delete(f.snapshot.added_keys[i])
	}
	f.snapshot.in_statement = false
	f.undo.recording = f.snapshot.undo_recording
	if f.snapshot.undo_kept {
		// Move the entries back from the snapshot (with -autofree, an
		// assignment copies them).
		free_undo_entries(mut f.undo.entries)
		unsafe {
			vmemcpy(&f.undo.entries, &f.snapshot.undo_entries, int(sizeof([]UndoEntry)))
			vmemset(&f.snapshot.undo_entries, 0, int(sizeof([]UndoEntry)))
		}
		f.snapshot.undo_kept = false
	} else {
		f.undo.entries.trim(f.snapshot.undo_length)
	}
	f.btree.pager.discard()
	f.btree.written_pages.clear()
	f.btree.written_keys.clear()
	arena_resume(arena_h)

	if sequence_values.len > 0 {
		// A mut loop, because the function is manualfree, and a for-in loop
		// copies each value.
		for _, mut obj in sequence_values {
			f.btree.replace_value(obj, obj.value)!
		}

		f.commit_statement(path)!
	}
}

// new_storage makes the B-tree in place, because Storage owns it (see
// Btree.free).
fn new_storage(pager Pager, page_size int) Storage {
	undo := &UndoLog{}
	return Storage{
		btree: Btree{
			pager:     pager
			page_size: page_size
			undo:      undo
		}
		undo:  undo
	}
}

// open_file opens the database file. Call it before vsql locks the file,
// because the lock is on the open file. It does nothing if the file is already
// open.
fn (mut f Storage) open_file(path string) ! {
	fault_point('open')!
	if f.file.is_opened {
		return
	}

	// Windows needs the "b". Without it, Windows opens the file in text mode.
	// An error is in the arena of the statement, and the data that vsql keeps
	// stays after the statement ends (see arena_pause).
	file := os.open_file(path, 'rb+') or {
		// A local, because -autofree does not free a call result in an
		// interpolation. V never frees an error
		// (https://github.com/vlang/v/issues/33843).
		msg := err.str()
		unsafe { free_error(err) }
		return sqlstate_58030('unable to open ${path}: ${msg}')
	}
	arena_h := arena_pause()
	f.file = file
	f.file.set_unbuffered()
	f.file_identity = open_file_identity(f.file)
	arena_resume(arena_h)
}

// reset_btree makes the B-tree use the file pager for the statement. If
// possible, vsql uses the B-tree of the last statement again, and does not
// allocate a new B-tree for each statement.
fn (mut f Storage) reset_btree(page_size int) {
	// The B-tree stays after the statement ends (see arena_pause).
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	if f.btree.undo != unsafe { nil } && f.btree.undo == f.undo && f.btree.page_size == page_size {
		f.btree.set_pager(f.file_pager)
		f.btree.written_pages.clear()
		f.btree.written_keys.clear()
		return
	}
	// Move the undo log to the new B-tree. -autofree does not free a field that
	// the code replaces, so free the old B-tree here.
	f.btree.undo = unsafe { nil }
	unsafe { f.btree.free() }
	f.btree = Btree{
		pager:     f.file_pager
		page_size: page_size
		undo:      f.undo
	}
}

// set_header replaces the header. The header stays after the statement ends
// (see arena_pause), thus it has its own copy of reserved. Its argument is a
// reference, because -autofree copies a header that the code gives by value
// (for example f.snapshot.header), and never frees the copy. set_header frees
// the header that it replaces, because -autofree does not free a struct field
// that the code replaces.
@[manualfree]
fn (mut f Storage) set_header(header &Header) {
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	// Copy the header without "...header", because with "...header",
	// -autofree also copies reserved. Move reserved in, because -autofree also
	// copies an assignment from a local variable (or a field).
	reserved := header.reserved.clone()
	$if autofree {
		unsafe { f.header.reserved.free() }
	}
	unsafe {
		vmemcpy(&f.header, header, int(sizeof(Header)))
		vmemcpy(&f.header.reserved, &reserved, int(sizeof([]u8)))
	}
}

// open reads the header and makes the B-tree for an operation. Call it after
// open_file, and after vsql locks the file. exclusive must be true only if the
// file has an exclusive lock.
fn (mut f Storage) open(catalog_name string, exclusive bool) ! {
	// A statement that only reads never calls begin_statement. Thus, free the
	// pages that it removed from the cache here (see FilePager.retired).
	if f.file_pager != unsafe { nil } {
		f.file_pager.free_retired()
	}

	// Read the header in the arena of the statement. Pause the arena only for
	// the data that stays after the statement ends (see arena_pause).
	fault_point('read_header')!
	mut header := read_header(mut f.file)!
	f.read_only = !exclusive

	// The header and pages in memory are newer than the file. No other
	// connection changed the file (see prepare_commit).
	if f.deferred {
		f.reset_btree(f.header.page_size)
		return
	}

	// Each change to the file commits through the log, which moves its tail
	// (or starts a new log, with a new salt). Thus, if the log is at the same
	// position as after the last statement of this connection, no other
	// connection changed the file. Then the cached pages are still correct,
	// and vsql does not read them again for each statement.
	wal := f.log.position(header.page_size)
	if f.file_pager != unsafe { nil } && wal != none && f.pager_wal == wal
		&& f.file_pager.page_size == header.page_size {
		f.file_pager.root_page = header.root_page
	} else {
		arena_h := arena_pause()
		new_pager := new_file_pager(mut f.file, header.page_size, header.root_page,
			f.cache_size) or {
			arena_resume(arena_h)
			return err
		}
		// Free the pager that this replaces, and its cache (see
		// FilePager.free_all).
		f.free_file_pager()
		f.file_pager = new_pager
		arena_resume(arena_h)
	}
	f.file_pager.free = header.free_page
	f.pager_wal = wal
	f.reset_btree(header.page_size)

	if exclusive && f.other_transaction_ids(header).len > 0 {
		// Do not pause the arena (see arena_pause). The recovery stores the
		// pages that it changes (the pager keeps its own copies), and the
		// caller puts back the header.
		if f.session.try_exclusive()! {
			// The session lock must become shared again, also if the recovery
			// fails. If not, no other connection can open the database.
			f.recover(mut header) or {
				f.session.shared() or {}
				return err
			}
			f.session.shared()!
		}
	}

	if f.transaction_state == .reading && f.snapshot_pending
		&& header.has_ended_since(f.snapshot_header) {
		return sqlstate_40001('another connection has committed since this transaction started reading')
	}

	// If the schema did not change, do not load it again.
	if header.schema_version == f.header.schema_version {
		f.set_header(&header)
		return
	}
	f.set_header(&header)

	f.load_schema(catalog_name)!
}

// load_schema reads the tables, schemas and indexes that the current
// transaction can see from the file.
fn (mut f Storage) load_schema(catalog_name string) ! {
	f.schema_loads++
	// The definitions stay as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	// vsql must read the schema in an isolation block. The block can be part of
	// an active transaction, or not.
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.save_schema()
	drop_map(mut f.tables)
	f.tables = map[string]Table{}
	mut iter := f.btree.new_range_iterator('T'.bytes(), 'U'.bytes())
	for {
		object := iter.next() or { break }
		if f.is_visible(object.tid, object.xid) {
			table := new_table_from_bytes(object.key, object.value, object.tid, catalog_name,
				f.table_definition_boxes())!
			f.tables[table.name.storage_id()] = table
		}
	}
	if err := iter.err {
		return err
	}

	drop_map(mut f.schemas)
	f.schemas = map[string]Schema{}
	iter = f.btree.new_range_iterator('S'.bytes(), 'T'.bytes())
	for {
		object := iter.next() or { break }
		if f.is_visible(object.tid, object.xid) {
			schema := new_schema_from_bytes(object.value, object.tid)!
			f.schemas[schema.name] = schema
		}
	}
	if err := iter.err {
		return err
	}

	f.load_indexes()!
	f.load_views()!
}

// parse_definition parses the definition of a schema object (such as a table).
// The file has the definition as SQL. See "Schema Objects" in the "File Format"
// docs.
fn parse_definition(data []u8) !Stmt {
	return parse_definition_boxes(data, unsafe { nil })
}

// parse_definition_boxes is parse_definition. The nodes of the statement on the
// heap go into boxes, if it is not nil (see AstBoxes).
fn parse_definition_boxes(data []u8, boxes &AstBoxes) !Stmt {
	text := data.bytestr()
	return parse_text_boxes(text, boxes)
}

// parse_text_boxes parses a statement that vsql made, such as the query of
// SHOW. The nodes of the statement on the heap go into boxes, if it is not nil
// (see AstBoxes).
fn parse_text_boxes(text string, boxes &AstBoxes) !Stmt {
	tokens := tokenize(text)!
	defer {
		$if autofree {
			// -autofree does not free the tokens (because the lexer had them).
			// The syntax tree has its own copies of their values. Each value is
			// a copy (a slice of a string is a copy with -autofree).
			for token in tokens {
				unsafe { token.str.free() }
			}
			unsafe { tokens.free() }
		}
	}

	return parse_tokens_boxes(tokens, text, boxes)
}

// table_definition_boxes returns the owner of the nodes of the table
// definitions (see definition_boxes). It is nil without -autofree, or with
// -d vsql_arena.
fn (mut f Storage) table_definition_boxes() &AstBoxes {
	if isnil(f.definition_boxes) {
		f.definition_boxes = unsafe { new_ast_boxes() }
	}
	return f.definition_boxes
}

// other_transaction_ids returns the active transaction IDs that do not belong
// to this connection.
fn (f Storage) other_transaction_ids(header Header) []u64 {
	mut tids := []u64{}
	for tid in header.active_transaction_ids.tids {
		if tid != 0 && (f.transaction_state != .active || tid != f.transaction_id) {
			tids << tid
		}
	}

	return tids
}

// recover rolls back the active transactions of connections that do not exist
// now, such as a process that stopped during a transaction. Call it only when
// this is the only connection to the file (it has an exclusive session lock).
// Then vsql knows that each active transaction of a different connection is
// dead.
fn (mut f Storage) recover(mut header Header) ! {
	dead_tids := f.other_transaction_ids(header)

	// vsql does not know which pages a dead transaction changed, so it examines
	// all of the pages.
	for page_number in 0 .. f.btree.pager.total_pages() {
		mut page := f.btree.pager.fetch_page(page_number)!
		if page.kind != kind_leaf {
			continue
		}

		mut modified := false
		// A local, because -autofree does not free a call result that is a
		// loop container.
		page_objects := page.objects()
		for obj in page_objects {
			if obj.tid in dead_tids {
				page.delete(obj.key, obj.tid)
				modified = true
			} else if obj.xid in dead_tids {
				page.expire(obj.key, obj.tid, 0)!
				modified = true
			}
		}

		if modified {
			f.btree.pager.store_page(page_number, page)!
		}
	}

	for tid in dead_tids {
		header.active_transaction_ids.remove(tid)
	}

	// Possibly only a dead REPEATABLE READ transaction needed the versions that
	// vsql kept for it.
	f.remove_retained_versions(header.active_transaction_ids)!

	// The dead transactions possibly created or dropped tables, so each
	// connection must load the schema again.
	header.schema_version++
}

// schema_changed increases the Schema Version, so other connections load the
// schema again. Call it when the schema changes.
//
// A REPEATABLE READ transaction can change the schema only if no other
// transaction changed it after the transaction started (or after its own last
// change). This is because the schema that it can see is possibly not the
// newest. This rule is stricter than necessary (all changes to the schema
// count). But it also prevents two names that are unique only until both
// transactions commit.
fn (mut f Storage) schema_changed() ! {
	f.schema_loads++
	if f.snapshot_isolation {
		if f.header.schema_version != f.transaction_snapshot.schema_version {
			return sqlstate_40001('avoiding concurrent change to the schema')
		}
		f.transaction_snapshot.schema_version = f.header.schema_version + 1
	}

	// vsql does not read the header again. A write to a file has an exclusive
	// lock, so the header in memory is current.
	f.header.schema_version++
}

// free_file_pager frees the file pager (with -autofree), if there is one.
fn (mut f Storage) free_file_pager() {
	$if autofree {
		if f.file_pager != unsafe { nil } {
			f.file_pager.free_all()
			f.file_pager = unsafe { nil }
		}
	}
}

// free_btree frees the B-tree and the file pager (with -autofree), when the
// connection closes.
fn (mut f Storage) free_btree() {
	unsafe { f.btree.free() }
	f.undo = unsafe { nil }
	f.free_file_pager()
}

// close_files closes the database file and the log, when the connection
// closes, or when a different file replaces the file.
fn (mut f Storage) close_files() {
	f.chunk_arena_free()
	f.file.close()
	f.log.file.close()
	f.pager_wal = none
}

// free_schema frees the definitions that the storage and its snapshot have.
// Use it when the connection closes the file. Do not use the storage after.
fn (mut f Storage) free_schema() {
	drop_map(mut f.tables)
	drop_map(mut f.views)
	drop_map(mut f.schemas)
	drop_map(mut f.indexes)
	drop_map(mut f.snapshot.tables)
	drop_map(mut f.snapshot.views)
	drop_map(mut f.snapshot.schemas)
	drop_map(mut f.snapshot.indexes)
}

// table returns the definition of a table that the caller already found (such
// as with Connection.resolve_table_identifier). A Table has pointers (in the
// search condition of a CHECK constraint). Thus, without this function, V
// needs an "or" block that vsql never uses.
fn (f Storage) table(storage_id string) Table {
	return f.find_table(storage_id) or { Table{} }
}

// table_named is table(name.storage_id()). The id is a local, because -autofree
// does not free it as an argument.
fn (f Storage) table_named(name Identifier) Table {
	id := name.storage_id()
	return f.table(id)
}

// table_ref returns the table with storage_id (see Identifier.storage_id),
// which must exist. It is not a copy, so it is for a manualfree function that
// does not change the tables.
//
// It does not use "&f.tables[storage_id]", because V makes a zero Table (with
// new maps) for the default value of that lookup, and -autofree never frees
// it. map__get_check returns nil for a missing key, and has no default.
fn (f &Storage) table_ref(storage_id string) &Table {
	key := storage_id
	found := unsafe { C.map__get_check(&f.tables, &key) }
	if found != unsafe { nil } {
		return unsafe { &Table(found) }
	}

	return &Table{}
}

fn C.map__get_check(m voidptr, key voidptr) voidptr

// find_table returns a copy of the table with storage_id (see
// Identifier.storage_id), or none.
//
// Use these functions to read tables and indexes from the maps. The copy is a
// clone, because the caller can free it.
fn (f Storage) find_table(storage_id string) ?Table {
	// The "or" form borrows the value of the map. "&f.tables[storage_id]" makes
	// a zero Table (with new maps), which -autofree never frees.
	table := f.tables[storage_id] or { return none }
	return table.clone()
}

// find_index returns a copy of the index with storage_id, or none. See
// find_table.
fn (f Storage) find_index(storage_id string) ?Index {
	if storage_id in f.indexes {
		index := unsafe { &f.indexes[storage_id] }
		return index.clone()
	}

	return none
}

// is_referenced is true if a foreign key of a table (also of the table itself)
// references the table.
fn (f &Storage) is_referenced(referenced_id string) bool {
	for _, table in f.tables {
		for key in table.foreign_keys {
			if key.referenced_table.storage_id() == referenced_id {
				return true
			}
		}
	}

	return false
}

// references is true when the table has a FOREIGN KEY that references the
// table with referenced_id (see Identifier.storage_id). It does not copy the
// table, so it is faster than an examination of the foreign keys of table().
//
// It reads the table and its keys in place. find_table would copy the table,
// and -autofree does not free the rest of a call result when the function
// reads one of its fields.
fn (f &Storage) references(storage_id string, referenced_id string) bool {
	if storage_id !in f.tables {
		return false
	}
	table := f.table_ref(storage_id)
	for i in 0 .. table.foreign_keys.len {
		id := table.foreign_keys[i].referenced_table.storage_id()
		if id == referenced_id {
			return true
		}
	}

	return false
}

// data_types_file_format_version is the Read Version and Write Version that
// the first table with a column of a new type (see uses_new_encoding) sets in
// the file. All types that the same release added use this version.
const data_types_file_format_version = u16(4)

// json_file_format_version is the Read Version and Write Version that the
// first table with a JSON column sets in the file (see jsonb.v).
const json_file_format_version = u16(6)

// json_datetime_file_format_version is the Read Version and Write Version that
// the first JSON value with an SQL/JSON datetime sets in the file (see
// jsonb_datetime).
const json_datetime_file_format_version = u16(8)

// use_json_datetimes increases the Read Version and the Write Version when a
// JSON value of the row r has an SQL/JSON datetime. An older version cannot
// read it. A large value is not checked. It is a value that vsql already
// stored, so the versions are already increased if it has a datetime.
fn (mut f Storage) use_json_datetimes(r Row, t Table) {
	if f.header.read_version >= json_datetime_file_format_version {
		return
	}

	for col in t.columns {
		if col.typ.typ != .is_json {
			continue
		}

		v := r.data.value(col.name.sub_entity_name)
		if !v.is_null && !v.is_large && jsonb_has_datetime(jsonb_root(v.string_value())) {
			f.header.read_version = json_datetime_file_format_version
			if f.header.write_version < json_datetime_file_format_version {
				f.header.write_version = json_datetime_file_format_version
			}
			return
		}
	}
}

// use_data_types increases the Read Version and the Write Version when the
// table has a column with a type that an older version cannot read. vsql never
// decreases them, also when the table is dropped.
fn (mut f Storage) use_data_types(t Table) {
	// The definitions stay as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	mut version := u16(0)
	if t.columns.any(it.typ.uses_new_encoding()) {
		version = data_types_file_format_version
	}
	if t.columns.any(it.typ.typ == .is_json) {
		version = json_file_format_version
	}

	if f.header.read_version < version {
		f.header.read_version = version
	}
	if f.header.write_version < version {
		f.header.write_version = version
	}
}

// create_table keeps a copy of definition. Without foreign keys (see
// TableDefinition.create_defined_table), the copy has none.
fn (mut f Storage) create_table(definition Table, without_foreign_keys bool) ! {
	// The definitions stay as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.check_concurrent_referenced_tables(definition, [])!
	f.check_concurrent_name(`T`, definition.name)!
	f.check_concurrent_name(`W`, definition.name)!

	f.header.table_id++
	mut table := Table{
		...definition
		tid: f.transaction_id
		id:  f.header.table_id
	}
	if without_foreign_keys {
		table.foreign_keys = []ForeignKey{}
	}

	f.use_data_types(table)
	obj := new_page_object(table_object_key(table.id), f.transaction_id, 0, table.bytes())
	f.btree.add(obj)!

	if column := table.identity_column() {
		f.add_identity(table.id, (column.identity or { IdentityColumn{} }).sequence)!
	}

	f.save_schema()
	f.tables[table.name.storage_id()] = table
	f.schema_changed()!

	// The fault makes a table like a table from before indexes. It does not
	// have the indexes of its constraints until vsql needs them.
	if !fault_reached('constraint_index') {
		// The empty table is a local, because -autofree does not free a
		// struct literal argument.
		empty := Table{}
		f.build_constraint_indexes(empty, table)!
	}
}

// schema_index_names are the names of the indexes in the schema of the table.
fn (f Storage) schema_index_names(table_name Identifier) []string {
	mut names := []string{}
	for _, index in f.indexes {
		if index.name.schema_name == table_name.schema_name {
			names << index.name.entity_name
		}
	}

	return names
}

// schema_constraint_names are the names of the constraints of the other tables
// in the schema of the table.
fn (f Storage) schema_constraint_names(table_name Identifier) []string {
	mut names := []string{}
	// A local, because -autofree does not free a call result that is an
	// operand of !=.
	table_id := table_name.storage_id()
	for _, table in f.tables {
		if table.name.schema_name != table_name.schema_name {
			continue
		}
		other_id := table.name.storage_id()
		if other_id != table_id {
			table_names := table.constraint_names()
			for name in table_names {
				names << name
			}
		}
	}

	return names
}

// update_table replaces the definition of a table with a new version that has
// the same id (such as from an ALTER TABLE).
fn (mut f Storage) update_table(definition Table) ! {
	// The definitions stay as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	old := f.table_named(definition.name)
	f.check_concurrent_rows(definition)!
	f.check_concurrent_referenced_tables(definition, old.foreign_keys)!

	table := Table{
		...definition
		tid: f.transaction_id
	}
	f.use_data_types(table)
	f.btree.update(new_page_object(table_object_key(table.id), f.transaction_id, 0,
		table.bytes()))!

	f.save_schema()
	f.tables[table.name.storage_id()] = table
	f.schema_changed()!
	f.build_constraint_indexes(old, table)!
}

fn (mut f Storage) create_schema(schema_name string) ! {
	// The definitions stay as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// Locals, because -autofree does not free an interpolated string that is
	// the receiver of a call, or a call result that is an argument.
	key_text := 'S${schema_name}'
	key := key_text.bytes()
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on schema ${schema_name}')
	}

	schema := Schema{
		tid:  f.transaction_id
		name: schema_name
	}

	value := schema.bytes()
	obj := new_page_object(key, f.transaction_id, 0, value)
	f.btree.add(obj)!

	f.save_schema()
	f.schemas[schema_name] = schema
	f.schema_changed()!
}

fn (mut f Storage) create_sequence(sequence Sequence) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// A sequence that a different active transaction created or dropped is not
	// visible (see check_concurrent_name).
	storage_id := sequence.name.storage_id()
	key_text := 'Q${storage_id}'
	key := key_text.bytes()
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on sequence ${sequence.name}')
	}

	// The definition of the sequence. Locals, because -autofree does not free
	// a call result that is an argument, or a string that is only the receiver
	// of a call.
	definition := sequence.definition_bytes()
	obj1 := new_page_object(key, f.transaction_id, 0, definition)
	f.btree.add(obj1)!

	// The value of the sequence is a different object, so NEXT VALUE FOR can
	// change it outside of the transaction isolation (see
	// sequence_next_value). This transaction creates it, so a ROLLBACK
	// removes it.
	value_text := 'V${storage_id}'
	value_key := value_text.bytes()
	value := sequence.value_bytes()
	obj2 := new_page_object(value_key, f.transaction_id, 0, value)
	f.btree.add(obj2)!
}

fn (mut f Storage) sequence(name Identifier) !Sequence {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// Locals, because -autofree does not free an interpolated string that is
	// the receiver of a call, or a call result that is an argument.
	storage_id := name.storage_id()
	definition_text := 'Q${storage_id}'
	definition_key := definition_text.bytes()
	definition_objects := f.read_objects(definition_key, definition_key)!
	if definition_objects.len == 0 {
		return sqlstate_42p01('sequence', name.str()) // sequence does not exist
	}
	value_object := f.sequence_value_object(storage_id)!

	sequence := new_sequence_from_bytes(definition_objects[0].value, value_object.value,
		definition_objects[0].tid)!

	return sequence
}

fn (mut f Storage) sequences() ![]Sequence {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	mut sequences := []Sequence{}
	for definition_object in f.read_objects('Q'.bytes(), 'R'.bytes())! {
		value_object := f.sequence_value_object(definition_object.key[1..].bytestr())!
		sequences << new_sequence_from_bytes(definition_object.value, value_object.value,
			definition_object.tid)!
	}

	return sequences
}

fn (mut f Storage) sequence_next_value(name Identifier) !i64 {
	// This is a bug (see PreparedStmt.writes).
	if f.read_only {
		return sqlstate_xx000('cannot use NEXT VALUE FOR without a write connection')
	}

	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	mut sequence := f.sequence(name)!
	next_sequence := sequence.next()!

	// The new value is not part of the transaction, so vsql changes the
	// visible version. It does not create a new version.
	value_object := f.sequence_value_object(name.storage_id())!
	new_value := next_sequence.value_bytes()
	f.btree.replace_value(value_object, new_value)!
	f.rollback_needs_pages = true
	// The values that vsql issued stay after the statement ends (see
	// set_sequence_value), and the pager keeps the pages. vsql reads (and
	// parses) the definition in the arena of the statement.
	f.set_sequence_value(value_object, new_value)

	return next_sequence.current_value
}

// sequence_value_object returns the current version of the value of a
// sequence (see current_object).
fn (mut f Storage) sequence_value_object(storage_id string) !PageObject {
	// Locals, because -autofree does not free an interpolated string that is
	// the receiver of a call, or an argument.
	key_text := 'V${storage_id}'
	key := key_text.bytes()
	description := 'value for sequence ${storage_id}'
	return f.current_object(key, description)
}

// current_object returns the version of the value of a sequence (or of an
// identity column) that is visible now. The value is not part of a
// transaction (see sequence_next_value). Thus a REPEATABLE READ transaction
// uses the newest value, not the value in its snapshot. If there is no value,
// a different transaction dropped the sequence after this transaction
// started.
fn (mut f Storage) current_object(key []u8, description string) !PageObject {
	objects := f.read_current_objects(key, key)!
	if objects.len == 0 {
		if f.snapshot_isolation {
			return sqlstate_40001('avoiding concurrent write on sequence')
		}
		return sqlstate_xx001('no ${description}')
	}

	return objects[0]
}

fn (mut f Storage) update_sequence(old_sequence Sequence, new_sequence Sequence) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	mut canonical_name := new_sequence.name.storage_id()
	definition_key := 'Q${canonical_name}'.bytes()

	new_obj := new_page_object(definition_key, f.transaction_id, 0, new_sequence.definition_bytes())
	f.btree.update(new_obj)!

	// A new value (such as from RESTART) is a new version, so a ROLLBACK
	// undoes it.
	if new_sequence.current_value != old_sequence.current_value
		|| new_sequence.exhausted != old_sequence.exhausted
		|| new_sequence.unused != old_sequence.unused {
		old_value_obj := f.sequence_value_object(canonical_name)!
		new_value_obj := new_page_object(old_value_obj.key, f.transaction_id, 0, new_sequence.value_bytes())
		f.btree.update(new_value_obj)!
	}
}

// create_identity stores the current value of the sequence of an identity
// column that ALTER TABLE adds to a table (see AddColumnDefinition).
fn (mut f Storage) create_identity(table_id u64, sequence Sequence) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.add_identity(table_id, sequence)!
}

// add_identity adds the current value of the sequence of the identity column of
// a table. Like the value of a sequence (see create_sequence), it is a
// different object, so vsql can change it outside of the transaction isolation
// (see identity_next_value). This transaction creates it.
fn (mut f Storage) add_identity(table_id u64, sequence Sequence) ! {
	f.btree.add(new_page_object(identity_key(table_id), f.transaction_id, 0, sequence.value_bytes()))!
}

// identity_sequence returns the sequence of the identity column of a table,
// with its current value.
fn (mut f Storage) identity_sequence(table Table) !Sequence {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	column := table.identity_column() or {
		return sqlstate_xx000('table ${table.name} has no identity column')
	}
	value_object := f.identity_value_object(table.id)!

	// A local, because -autofree does not free a value that is a receiver.
	identity := column.identity or { IdentityColumn{} }
	sequence := identity.sequence.with_value(value_object.value)

	return sequence
}

// identity_next_value returns the next value of the identity column of a table,
// the same way as NEXT VALUE FOR (see sequence_next_value).
fn (mut f Storage) identity_next_value(table Table) !i64 {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// A local, because -autofree does not free a call result that is a
	// receiver.
	sequence := f.identity_sequence(table)!
	next_sequence := sequence.next()!
	value_object := f.identity_value_object(table.id)!
	new_value := next_sequence.value_bytes()
	f.btree.replace_value(value_object, new_value)!
	f.rollback_needs_pages = true
	// As for sequence_next_value, only the value that vsql issued stays after
	// the statement ends (see set_sequence_value).
	f.set_sequence_value(value_object, new_value)

	return next_sequence.current_value
}

// update_identity changes the current value of the sequence of the identity
// column of a table (such as from RESTART). It is a new version, so a ROLLBACK
// undoes it.
fn (mut f Storage) update_identity(table_id u64, sequence Sequence) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.btree.update(new_page_object(identity_key(table_id), f.transaction_id, 0, sequence.value_bytes()))!
}

// delete_identity expires the current value of the sequence of the identity
// column of a table, when the column or the table is dropped.
fn (mut f Storage) delete_identity(table_id u64) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	value_object := f.identity_value_object(table_id)!
	f.btree.expire(value_object.key, value_object.tid, f.transaction_id)!
}

fn (mut f Storage) identity_value_object(table_id u64) !PageObject {
	return f.current_object(identity_key(table_id), 'identity value for table ${table_id}')
}

fn (mut f Storage) delete_table(table_name string, tid u64) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.check_concurrent_rows(f.table(table_name))!
	f.check_concurrent_references(f.table(table_name))!

	table_id := f.table(table_name).id
	// A local, because -autofree does not free the array of a for-in over a call.
	table_indexes := f.table_indexes(table_id)
	for index in table_indexes {
		f.delete_index(index)!
	}
	f.btree.expire(table_object_key(table_id), tid, f.transaction_id)!
	if _ := f.table(table_name).identity_column() {
		f.delete_identity(table_id)!
	}

	// vsql expires the rows like a DELETE, so it removes them when the
	// transaction ends.
	for object in f.read_objects(row_key_prefix(table_id), row_key_prefix(table_id + 1))! {
		f.btree.expire(object.key, object.tid, f.transaction_id)!
	}
	for object in f.read_objects(large_value_key(table_id, 0, 0), large_value_key(table_id + 1,
		0, 0))! {
		f.btree.expire(object.key, object.tid, f.transaction_id)!
	}

	f.save_schema()
	f.tables.delete(table_name)
	f.schema_changed()!
}

fn (mut f Storage) delete_schema(schema_name string, tid u64) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.btree.expire('S${schema_name}'.bytes(), tid, f.transaction_id)!

	f.save_schema()
	f.schemas.delete(schema_name)
	f.schema_changed()!
}

fn (mut f Storage) delete_sequence(name Identifier, tid u64) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	value_obj := f.sequence_value_object(name.storage_id())!
	f.btree.expire('Q${name.storage_id()}'.bytes(), tid, f.transaction_id)!
	f.btree.expire(value_obj.key, value_obj.tid, f.transaction_id)!
}

fn (mut f Storage) delete_row(table_name string, mut row Row) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// One table, because -autofree does not free a call result that is an
	// argument of a call that returns an error.
	table := f.table(table_name)
	f.check_concurrent_definition(table)!
	f.check_concurrent_references(table)!
	// Locals, because -autofree does not free a call result or a map literal
	// that is an argument of a call that returns an error.
	key := row.object_key(table)!
	page_number := f.btree.expire(key, row.tid, f.transaction_id)!
	f.delete_index_entries(table, row)!
	kept := map[u64]bool{}
	f.expire_large_values(row, kept)!

	// A negative page_number shows that the object does not exist. This is not
	// possible, because vsql calls delete_row only for a row that exists. But
	// it is safer to return an error than to panic.
	if page_number < 0 {
		return sqlstate_xx001('DELETE: integrity issue, preventing panic')
	}
}

fn (mut f Storage) write_row(mut r Row, t Table) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.check_concurrent_definition(t)!
	f.assign_row_id(mut r, t)
	f.check_primary_key(mut r, t)!
	f.use_json_datetimes(r, t)
	stored := f.store_large_values(r, t, none)!
	// Locals, because -autofree does not free a call result that is an
	// argument.
	key := r.object_key(t)!
	value := stored.bytes(t)!
	obj := new_page_object(key, f.transaction_id, 0, value)
	f.btree.add(obj)!
	f.add_index_entries(t, r)!
}

// assign_row_id gives the next row ID to a new row in a table without a
// PRIMARY KEY. A write has an exclusive lock on the file, so the header in
// memory is current. The commit writes the new value to the file.
fn (mut f Storage) assign_row_id(mut r Row, t Table) {
	if t.has_key_columns() || r.id.len > 0 {
		return
	}

	f.header.row_id++

	// Big-endian keeps the rows in the sequence that they were inserted.
	mut buf := new_empty_bytes()
	buf.write_u64(f.header.row_id)
	r.id = buf.bytes()
}

// update_row replaces a row (the old version) with a new version that has the
// same key. For a row that gets a new PRIMARY KEY, vsql deletes the row and
// writes it again (see UpdateStatementSearched).
fn (mut f Storage) update_row(old Row, mut new Row, t Table) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.check_concurrent_definition(t)!
	f.check_concurrent_references(t)!
	f.assign_row_id(mut new, t)
	f.use_json_datetimes(new, t)
	stored := f.store_large_values(new, t, old)!
	// A local, like write_row, because -autofree does not free a page object
	// that is an argument.
	obj := new_page_object(new.object_key(t)!, f.transaction_id, 0, stored.bytes(t)!)
	f.btree.update(obj)!
	f.update_index_entries(t, old, new)!
}

// check_concurrent_definition returns a SQLSTATE 40001 if a different active
// transaction changed or dropped the definition of t, or created or dropped an
// index of t. Without this error, a row with the old definition can have
// incorrect columns (or not satisfy the new constraints). It can also go into
// a dropped table, or not be in a new index. Call it only in an isolation
// block.
fn (mut f Storage) check_concurrent_definition(t Table) ! {
	f.check_concurrent_objects(table_object_key(t.id), table_object_key(t.id))!
	f.check_concurrent_objects(index_object_key(t.id, 0), index_object_key(t.id + 1, 0))!
}

// check_concurrent_rows returns a SQLSTATE 40001 if a different active
// transaction wrote or deleted a row of t. Those rows are not visible, so
// without this error, ALTER TABLE and DROP TABLE do not find them. Call it
// only in an isolation block.
fn (mut f Storage) check_concurrent_rows(t Table) ! {
	f.check_concurrent_objects(row_key_prefix(t.id), row_key_prefix(t.id + 1))!
}

// check_concurrent_referenced_tables returns a SQLSTATE 40001 if a different
// active transaction changed or dropped a table, or wrote a row of a table. The
// table is one that a FOREIGN KEY of definition references (but not old_keys,
// which definition already had). Those
// changes are not visible, so without this error, vsql does not check the rows
// of definition against them. Call it only in an isolation block.
fn (mut f Storage) check_concurrent_referenced_tables(definition Table, old_keys []ForeignKey) ! {
	// A loop, and not map(), because -autofree does not free the local
	// (https://github.com/vlang/v/issues/34325).
	mut old := []string{cap: old_keys.len}
	for i in 0 .. old_keys.len {
		old << old_keys[i].str()
	}
	for key in definition.foreign_keys {
		referenced := f.find_table(key.referenced_table.storage_id()) or { continue }
		// A local, because -autofree does not free a call result that is an
		// operand.
		key_str := key.str()
		if key_str !in old {
			f.check_concurrent_definition(referenced)!
			f.check_concurrent_rows(referenced)!
		}
	}
}

// check_concurrent_references returns a SQLSTATE 40001 if a different active
// transaction created, changed or dropped a table with a FOREIGN KEY that
// references t. That definition is not visible. Thus, without this error, a
// delete or update of a row of t does not check the rows that reference it.
// Call it only in an isolation block.
fn (mut f Storage) check_concurrent_references(t Table) ! {
	// Only a different transaction can write a concurrent object. If there is
	// no such transaction, do not read the objects.
	if !f.may_have_concurrent_writes() {
		return
	}

	mut iter := f.btree.new_range_iterator('T'.bytes(), 'U'.bytes())
	for {
		object := iter.next() or { break }
		if !f.is_concurrent_write(object) {
			continue
		}

		referencing := new_table_from_bytes(object.key, object.value, object.tid, t.name.catalog_name,
			f.table_definition_boxes())!
		for key in referencing.foreign_keys {
			if key.referenced_table.storage_id() == t.name.storage_id() {
				return sqlstate_40001('avoiding concurrent write on referencing table definition')
			}
		}
	}
	if err := iter.err {
		return err
	}
}

// check_concurrent_name returns a SQLSTATE 40001 if a different active
// transaction created or dropped an object with the same name. The object is a
// table (when kind is `T`), a view (`W`) or an index (`N`).
//
// That object is not visible. Thus, without this error, two objects can have
// the name after both transactions commit. The object exists only if that
// transaction commits, so the error is a serialization failure, not a duplicate
// name. This is the same as for a PRIMARY KEY (see check_primary_key). Call it
// only in an isolation block.
fn (mut f Storage) check_concurrent_name(kind u8, name Identifier) ! {
	// Only a different transaction can write a concurrent object. If there is
	// no such transaction, do not read the objects.
	if !f.may_have_concurrent_writes() {
		return
	}

	mut iter := f.btree.new_range_iterator([kind], [kind + 1])
	for {
		object := iter.next() or { break }
		if !f.is_concurrent_write(object) {
			continue
		}

		stmt := parse_definition(object.value)!
		mut other := Identifier{}
		if stmt is TableDefinition {
			other = stmt.table_name
		} else if stmt is ViewDefinition {
			other = stmt.table_name
		} else if stmt is CreateIndexStatement {
			other = Identifier{
				schema_name: stmt.table_name.schema_name
				entity_name: stmt.index_name.entity_name
			}
		}
		if other.schema_name == name.schema_name && other.entity_name == name.entity_name {
			kind_name := match kind {
				`T` { 'table' }
				`W` { 'view' }
				else { 'index' }
			}
			return sqlstate_40001('avoiding concurrent write on ${kind_name} ${name}')
		}
	}
	if err := iter.err {
		return err
	}
}

fn (mut f Storage) check_concurrent_objects(start []u8, end []u8) ! {
	if f.has_concurrent_objects(start, end)! {
		return sqlstate_40001('avoiding concurrent write on table definition')
	}
}

// has_concurrent_objects is true if a different active transaction created or
// expired an object from start to end (inclusive).
fn (mut f Storage) has_concurrent_objects(start []u8, end []u8) !bool {
	// Only a different transaction can write a concurrent object. If there is
	// no such transaction, do not read the objects.
	if !f.may_have_concurrent_writes() {
		return false
	}

	mut iter := f.btree.new_range_iterator(start, end)
	for {
		object := iter.next() or { break }
		if f.is_concurrent_write(object) {
			return true
		}
	}
	if err := iter.err {
		return err
	}

	return false
}

fn (mut f Storage) read_rows(table_name Identifier) ![]Row {
	mut scanner := f.scan_rows(table_name, [])!
	defer {
		scanner.finish()
	}

	return scanner.next_rows(max_int)
}

// RowScanner reads the visible rows of a table, some rows at a time (see
// Plan.execute). Thus they do not all need to be in memory at the same time. It
// is in an isolation block until vsql calls finish.
struct RowScanner {
	table Table
	ids   &RowKeys
	// needed tells if vsql reads each column. If it is empty, vsql reads all of
	// them (see new_row_from_bytes_needed).
	needed []bool
mut:
	storage &Storage
	iter    PageIterator
}

fn (mut f Storage) scan_rows(table_name Identifier, needed []bool) !RowScanner {
	f.isolation_start()!
	table := f.table_named(table_name)

	return RowScanner{
		table:   table
		ids:     table.column_keys()
		needed:  needed
		storage: unsafe { &f }
		iter:    f.btree.new_range_iterator(row_key_prefix(table.id), row_key_prefix(table.id + 1))
	}
}

// next_rows returns a maximum of limit more rows, or none after the last
// row.
fn (mut s RowScanner) next_rows(limit int) ![]Row {
	mut rows := []Row{}
	for rows.len < limit {
		object := s.iter.next() or { break }
		if s.storage.is_visible(object.tid, object.xid) {
			mut row := new_row_from_bytes_needed(s.table, s.ids, s.needed, object.value,
				object.tid)
			s.storage.resolve_row(mut row)!
			rows << row
		}
	}
	if err := s.iter.err {
		return err
	}

	return rows
}

// finish ends the isolation block of scan_rows.
fn (mut s RowScanner) finish() {
	s.storage.end_isolation()
}

// drop_row_scanner frees what s owns (such as its table), for a caller that
// is manualfree. owned is a copy that the function owns, so -autofree frees
// each of its fields at the end.
fn drop_row_scanner(s &RowScanner) {
	owned := unsafe { *s }
	_ = owned
}

// read_current_objects is read_objects, but without the snapshot of a
// REPEATABLE READ transaction. Thus it returns the versions that are visible
// now.
fn (mut f Storage) read_current_objects(start []u8, end []u8) ![]PageObject {
	snapshot_isolation := f.snapshot_isolation
	f.snapshot_isolation = false
	defer {
		f.snapshot_isolation = snapshot_isolation
	}

	return f.read_objects(start, end)
}

// may_have_concurrent_writes is false when is_concurrent_write cannot be true
// for an object. This occurs when no other transaction is active, and (for a
// REPEATABLE READ transaction) no other transaction committed after it
// started.
fn (f &Storage) may_have_concurrent_writes() bool {
	return f.header.active_transaction_ids.has_other(f.transaction_id)
		|| (f.snapshot_isolation && (f.transaction_snapshot.active.len > 0
			|| f.header.transaction_id > f.transaction_snapshot.xmax))
}

fn (mut f Storage) read_objects(start []u8, end []u8) ![]PageObject {
	mut objs := []PageObject{}
	mut iter := f.btree.new_range_iterator(start, end)
	for {
		object := iter.next() or { break }
		if f.is_visible(object.tid, object.xid) {
			objs << object
		}
	}
	if err := iter.err {
		return err
	}

	return objs
}

// isolation_start starts an operation that is atomic until isolation_end. If
// no transaction is active (also a transaction that did not change data yet,
// see TransactionState), it starts an implicit transaction. If not, this
// isolation block is part of the active transaction.
fn (mut f Storage) isolation_start() ! {
	fault_point('isolation_start')!

	match f.transaction_state {
		.not_active, .reading {
			// Continue below.
		}
		.active {
			return
		}
	}

	// An isolation block inside a different isolation block is part of its
	// implicit transaction.
	if f.isolation_depth > 0 {
		f.isolation_depth++
		return
	}

	// A reader has a shared lock, so it must not write to the header. It also
	// does not need its own transaction ID. No writer can run while the reader
	// has the lock. With the ID 0, only committed objects (and objects that
	// active transactions deleted) are visible.
	if f.read_only {
		f.transaction_id = 0
		f.isolation_depth = 1
		return
	}

	f.header.transaction_id++

	f.transaction_id = f.header.transaction_id
	f.header.active_transaction_ids.add(f.transaction_id)!
	f.isolation_depth = 1
}

// end_isolation is isolation_end for a defer, which cannot return an error. It
// keeps the error for take_isolation_error. Thus the statement fails (and vsql
// discards it), and the process does not stop.
fn (mut f Storage) end_isolation() {
	f.isolation_end() or {
		// Only the first error is kept. The others are not used.
		if f.isolation_error == none {
			f.isolation_error = err
		} else {
			unsafe { free_error(err) }
		}
	}
}

// take_isolation_error returns (and clears) the error from end_isolation, if
// there is one.
fn (mut f Storage) take_isolation_error() ! {
	// -autofree copies an error that is returned from an if-unwrap, and the
	// error in the field then leaks (see Connection.keep).
	if err := f.isolation_error {
		f.isolation_error = none
		e := copy_error(err)
		unsafe { free_error(err) }
		return e
	}
}

// isolation_end ends an isolation block that isolation_start started. The
// implicit transaction ends with the outermost block (see isolation_depth). A
// block in an active transaction does not end the transaction.
fn (mut f Storage) isolation_end() ! {
	// It does not pause the arena (see arena_pause). The functions that write
	// the changes that stay after the statement pause the arena for them (the
	// pager copies the pages that it stores, see Pager.store_page).
	//
	// The implicit transaction ends with the outermost isolation block. vsql
	// decreases the depth before a step can fail, so the next statement still
	// starts its own transaction.
	if f.transaction_state != .active {
		f.isolation_depth--
	}

	fault_point('isolation_end')!

	// vsql replaces the B-tree for each operation, so the transaction must
	// keep the pages that the B-tree changed before then. An implicit
	// transaction ends in the same statement, while the file is locked. Thus no
	// other connection can split its pages, and it does not need the keys.
	f.add_transaction_pages(f.transaction_state == .active)
	f.btree.written_pages.clear()
	f.btree.written_keys.clear()

	match f.transaction_state {
		.not_active, .reading {
			// Continue below.
		}
		.active {
			// Do nothing. COMMIT, ROLLBACK or a different statement that ends the
			// transaction does this later.
			return
		}
	}

	if f.isolation_depth > 0 || f.read_only {
		return
	}

	// vsql reads the pages again and removes the expired rows. It removes only
	// the objects that this transaction expired.
	// The pages are a local, because -autofree does not free an argument
	// that is the result of a call with "!".
	pages := f.transaction_leaf_pages()!
	f.remove_expired(pages, false)!

	f.save_transaction_pages()
	f.transaction_pages.clear()

	f.header.active_transaction_ids.remove(f.transaction_id)
}
