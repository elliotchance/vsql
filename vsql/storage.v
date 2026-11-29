// storage.v acts as the gateway for common operations against the raw objects
// on from the pager, such as fetching tables and rows.
//
// Storage is maintained over individual operations on the file because it
// caches the schema.

module vsql

import os

// The concept is described by ISO/IEC 9075-1:2023, 4.4.12, SQL-data.

enum TransactionState {
	not_active
	// reading is an SQL-transaction (started by START TRANSACTION, not an
	// implicit transaction) that hasn't changed anything yet. It doesn't have a
	// transaction ID, so it doesn't need a write lock or a change to the
	// header, and it works on a database that can only be read. Each statement
	// reads like a statement on its own (see isolation_start), and a
	// SERIALIZABLE transaction is kept isolated by the isolation lock (see
	// isolation.v). A REPEATABLE READ transaction is only in this state if the
	// database could only be read when it started, see snapshot_pending. The
	// first statement that changes the database makes it active, see
	// CatalogConnection.open_write_connection.
	reading
	// Whilst in a transaction (specifically START TRANSACTION, not an implicit
	// transaction) that has changed the database. This is important to stop a
	// nested transaction from starting or closing an unstarted transaction.
	active
}

struct Storage {
mut:
	header Header
	// catalog is the connection that the storage belongs to, so that a large
	// value can lock the file to be read after its statement (see
	// read_large_value). file_locks is how many times the file is locked now.
	catalog    &CatalogConnection = unsafe { nil }
	file_locks int
	// chunk_arena is reused for each chunk of a large value that's written
	// while a statement arena is running (see Storage.chunk_arena_begin).
	chunk_arena voidptr
	// definitions_arena has the tables, views, schemas and indexes of the
	// catalog (see definitions_begin).
	definitions_arena voidptr
	// cache_size is the number of pages the pager of each operation keeps in
	// memory, see ConnectionOptions.cache_size.
	cache_size int
	// btree is replaced for each operation (because it needs a new pager for
	// each operation).
	btree Btree
	// We keep the table definitions in memory because they are needed for most
	// operations (including read and writing rows). All tables must be loaded
	// when the database is opened.
	tables map[string]Table
	// views are kept in memory like tables, see View.
	views map[string]View
	// file is opened by the first statement and stays open (but is only locked
	// during each statement) until the connection is closed, because opening
	// and closing it takes longer than the statement. It's unbuffered, so
	// nothing read before the lock is used. file_identity is used to open it
	// again if the file at the path is replaced, see lock_file.
	file          os.File
	file_identity FileIdentity
	// log is the write-ahead log, which also stays open.
	log WalLog
	// data_lock is held while file is open. See DataFileLock.
	data_lock DataFileLock
	// See TransactionState for docs.
	transaction_state TransactionState
	// transaction_id is the current active transaction ID, or zero if there is
	// no active transaction. If there is no active transaction, each statement
	// will be given an implicit transaction.
	transaction_id u64
	// isolation_depth is the number of isolation blocks that are open, so that
	// an isolation block inside another one (such as delete_table calling
	// delete_identity) is part of the same implicit transaction.
	isolation_depth int
	// transaction_pages contains all the page numbers that have been modified
	// during this transaction. This is important for COMMIT and ROLLBACK to
	// revisit pages that need to be cleaned up or frozen.
	transaction_pages map[int]bool
	// transaction_keys contains the key of every object that has been created
	// or expired during an explicit transaction. Another connection can split
	// a page while the transaction is active, which moves its objects to a
	// page that isn't in transaction_pages, see transaction_page_numbers.
	transaction_keys map[string]bool
	// Like the tables we keep the schemas in memory.
	schemas map[string]Schema
	// The indexes are also kept in memory, because every write to a table must
	// change its indexes. They're keyed by the storage_id of their name (which
	// is in the schema of their table).
	indexes map[string]Index
	// read_only is true when the file is only locked for reading. A read only
	// statement (outside of an explicit transaction) uses a transaction ID of 0
	// because it must not modify the header, see isolation_start.
	read_only bool
	// undo is shared with btree (which is replaced for each operation), see UndoLog.
	undo &UndoLog = unsafe { nil }
	// file_pager is the pager of btree when the database is a file. It holds
	// the pages changed by the current statement until commit.
	file_pager &FilePager = unsafe { nil }
	// pager_wal is where the write-ahead log was (its salt and tail) when the
	// pages in the cache of file_pager were last known to be the same as the
	// file, see open. It's none when that isn't known.
	pager_wal ?WalPosition
	// deferred is true while file_pager has pages that statements of the
	// current SERIALIZABLE transaction changed, which haven't been written to
	// the file yet, see prepare_commit.
	deferred bool
	// rollback_needs_pages is true once the current transaction has written a
	// page to the file, or changed a sequence (which a rollback must keep), so
	// that ROLLBACK can't just drop the pages it kept, see drop_kept_pages.
	rollback_needs_pages bool
	// snapshot is the state before the current statement that changes the
	// database, see begin_statement.
	snapshot StatementSnapshot
	// sequence_values contains the values of sequences changed by the current
	// statement, so that they can be kept if it fails, see discard_statement.
	sequence_values map[string]PageObject
	// session is held for as long as the connection is open. It is used to
	// detect transactions left behind by connections that no longer exist. See
	// recover().
	session SessionLock
	// isolation_error is the first error from isolation_end in end_isolation,
	// which the statement must fail with, see take_isolation_error.
	isolation_error ?IError
	// constraint_modes are the constraint modes set by SET CONSTRAINTS for the
	// current (or next) transaction, true for DEFERRED, keyed by the schema
	// and name of the constraint (see constraint_key). A deferrable constraint
	// that isn't here has its initial constraint mode.
	constraint_modes map[string]bool
	// deferred_checks are the deferred constraints that a statement in the
	// current transaction didn't check, with the storage ID of their table.
	// Each is checked against every row of its table once it's immediate (see
	// check_deferred_constraints).
	deferred_checks map[string]string
	// checks_arena has the storage IDs of deferred_checks (-d vsql_arena),
	// which only live as long as the transaction (see defer_check and
	// end_constraint_modes).
	checks_arena voidptr
	// isolation is locked by REPEATABLE READ and SERIALIZABLE transactions, and
	// when committing changes, see isolation.v.
	isolation IsolationLock
	// commit_locked is true when the current statement has checked that it can
	// commit, see lock_commit.
	commit_locked bool
	// deferral is locked exclusively while this connection is keeping pages in
	// memory (see prepare_commit), and shared by a statement on another
	// connection that changes the database, see
	// CatalogConnection.open_write_connection. statement_deferral is true when
	// it's held for the current statement.
	deferral           IsolationLock
	statement_deferral bool
	// wal_prepared is the current statement once it has been added to the
	// write-ahead log, but not committed yet, see prepare_commit.
	wal_prepared ?&WalPrepared
	// snapshot_isolation is true while a REPEATABLE READ transaction is active,
	// which sees transaction_snapshot (see take_snapshot).
	snapshot_isolation   bool
	transaction_snapshot TransactionSnapshot
	// snapshot_pending is true for a REPEATABLE READ transaction that hasn't
	// taken its snapshot yet, because the database could only be read when it
	// started (see CatalogConnection.start_transaction). It takes it when it
	// first changes the database (see begin_transaction). Until then, nothing
	// it can't see may have committed since snapshot_header, which was the
	// header when it started, since a COMMIT may remove the versions of rows
	// that it would have to see (see remove_expired). So a statement fails
	// with a serialization failure if a transaction has ended since then, see
	// open.
	snapshot_pending bool
	snapshot_header  Header
}

// StatementSnapshot is the state of Storage that is kept in memory, from before
// a statement that changes the database. A statement that fails must not
// change anything (ISO/IEC 9075-2:2023, 4.41.5), so this is put back, and
// the pages it changed are never written.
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
	// snapshot_isolation and transaction_snapshot are put back because a
	// START TRANSACTION, COMMIT or ROLLBACK that fails doesn't change them.
	snapshot_isolation   bool
	transaction_snapshot TransactionSnapshot
	// in_statement is true between begin_statement and the end of the
	// statement.
	in_statement bool
	// schema_saved is true once tables, schemas and indexes have been copied
	// (see save_schema), and pages_saved once transaction_pages has been (see
	// save_transaction_pages). They aren't copied by begin_statement because
	// most statements don't change them.
	schema_saved bool
	pages_saved  bool
	// added_pages and added_keys are what the statement added to
	// transaction_pages and transaction_keys (see add_transaction_pages), so
	// that they can be removed if it fails. They're used instead of copying
	// them, because they get bigger with every statement of a transaction.
	added_pages []int
	added_keys  []string
	// A statement that fails hasn't changed anything, so what it added to the
	// undo log is removed. A statement that changes older entries also puts a copy
	// of them in undo_entries, see keep_undo_log.
	undo_length    int
	undo_recording bool
	undo_kept      bool
	undo_entries   []UndoEntry
}

// free_saved frees what the snapshot owns before it's replaced, since -autofree
// doesn't free a struct field that's replaced
// (https://github.com/vlang/v/issues/32943). Its transaction_snapshot has its
// own copy of the list of active transactions, since begin_statement copies it.
@[manualfree]
fn (mut s StatementSnapshot) free_saved() {
	$if autofree {
		unsafe {
			s.header.reserved.free()
			s.transaction_snapshot.active.free()
			s.added_pages.free()
			// Each key is a copy (see add_transaction_pages), which free() frees
			// as well.
			s.added_keys.free()
			if s.undo_kept {
				free_undo_entries(mut s.undo_entries)
			}
			if s.schema_saved {
				// The tables, schemas and indexes are copies (see save_schema).
				s.tables.free()
				s.schemas.free()
				s.indexes.free()
			}
			free_map(&s.tables)
			free_map(&s.views)
			free_map(&s.schemas)
			free_map(&s.indexes)
			free_map(&s.transaction_pages)
			free_map(&s.transaction_keys)
		}
	}
}

fn C.map__free(m voidptr)

// free_map frees a map that's about to be replaced. It's used instead of
// map.free(), because -autofree makes that also create a new empty map, which
// leaks when the map is replaced. The map can't be used again until it's
// replaced.
@[unsafe]
fn free_map(m voidptr) {
	$if autofree {
		C.map__free(m)
	}
}

// clear_sequence_values empties sequence_values (with the arena paused, see
// arena_pause), and free_sequence_values frees a copy of it: the key and value
// of each one are copies (see sequence_next_value), which neither clear() nor
// free_map frees.
//
// The map is freed and replaced, rather than cleared, since clear() doesn't
// free its keys either.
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

// set_sequence_value remembers the new value of a sequence (or of an identity
// column) that the statement issued. It outlives the statement (see
// arena_pause), so the key and value are copied with the arena paused. The key
// of the map is made in the statement's arena, and the map keeps a copy. A
// value that the statement already issued is replaced, and freed.
fn (mut f Storage) set_sequence_value(object PageObject, value []u8) {
	key := '${object.key.bytestr()}:${object.tid}'
	// The old value is freed through a pointer into the map, since "for k, mut
	// old in" may give a copy of it (with -autofree).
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

// begin_statement must be called at the start of a statement that changes the
// database, once the file is locked. The statement must end with either
// commit_statement or discard_statement.
fn (mut f Storage) begin_statement() {
	// What this changes outlives the statement (see arena_pause).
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

// save_schema must be called before tables, schemas or indexes are changed, so
// that they can be put back if the statement fails.
fn (mut f Storage) save_schema() {
	// The definitions live as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	if f.snapshot.in_statement && !f.snapshot.schema_saved {
		unsafe {
			free_map(&f.snapshot.tables)
			free_map(&f.snapshot.views)
			free_map(&f.snapshot.schemas)
			free_map(&f.snapshot.indexes)
		}
		f.snapshot.tables = f.tables.clone()
		f.snapshot.views = f.views.clone()
		f.snapshot.schemas = f.schemas.clone()
		f.snapshot.indexes = f.indexes.clone()
		f.snapshot.schema_saved = true
	}
}

// save_transaction_pages must be called before transaction_pages (or
// transaction_keys) is replaced, so that it can be put back if the statement
// fails. Adding to them is add_transaction_pages.
fn (mut f Storage) save_transaction_pages() {
	// What this changes outlives the statement (see arena_pause).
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
// transaction. Only the ones that are new are remembered, so that they can be
// removed if the statement fails (see discard_statement).
@[manualfree]
fn (mut f Storage) add_transaction_pages(keys bool) {
	// What this changes outlives the statement (see arena_pause).
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	for page_number, _ in f.btree.written_pages {
		if page_number !in f.transaction_pages {
			f.transaction_pages[page_number] = true
			if f.snapshot.in_statement {
				free_when_grown(mut f.snapshot.added_pages)
				f.snapshot.added_pages << page_number
			}
		}
	}

	// Each key is a copy (-autofree copies the key of "for key, _ in"), which
	// added_keys keeps, or is freed.
	if keys {
		for key, _ in f.btree.written_keys {
			if key !in f.transaction_keys {
				f.transaction_keys[key] = true
				if f.snapshot.in_statement {
					free_when_grown(mut f.snapshot.added_keys)
					f.snapshot.added_keys << key
					continue
				}
			}
			$if autofree {
				unsafe { key.free() }
			}
		}
	}
}

// transaction_page_numbers returns the pages that can have objects created or
// expired by the explicit transaction: the pages that it changed, and the page
// that each key it wrote is on now. Another connection can split a page while
// the transaction is active (it doesn't hold the file between statements),
// which moves objects into a new page that this connection never wrote. COMMIT
// and ROLLBACK would otherwise miss them, leaving a rolled back change visible,
// or an expired version that stops the row from being changed again. A split
// keeps the versions of a key together (see split_objects), so they're all on
// the page that the key is found on.
fn (mut f Storage) transaction_page_numbers() ![]int {
	mut pages := map[int]bool{}
	for page_number in f.transaction_leaf_pages()! {
		pages[page_number] = true
	}
	for key, _ in f.transaction_keys {
		path, _ := f.btree.search_page(key.bytes())!
		pages[path.last()] = true
	}

	return pages.keys()
}

// transaction_leaf_pages returns the pages that the transaction changed, other
// than the ones that are no longer leaf pages of the B-tree. Another connection
// can VACUUM while the transaction is active, which replaces every page (see
// Storage.vacuum), so a page that the transaction changed can be past the end
// of the file, or a page that isn't a leaf. Any other page is only read for the
// objects of this transaction, so a page that now has none of them is harmless,
// and transaction_page_numbers finds the pages of its keys again.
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

// set_deferred_checks replaces the deferred constraints that are checked at the
// end of the transaction (see deferred_checks) with a copy of checks, since
// they outlive the statement (see arena_pause). The map it replaces is freed
// (https://github.com/vlang/v/issues/32943), and each storage ID is copied
// into checks_arena (see add_deferred_check).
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

// keep_undo_log must be called before the current statement removes anything from
// the undo log, so that it's put back if the statement fails.
fn (mut f Storage) keep_undo_log() {
	// What this changes outlives the statement (see arena_pause).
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
// Btree.record_undo and keep_undo_log), and empties the list, since -autofree
// doesn't free them when the list is replaced
// (https://github.com/vlang/v/issues/32943). It must be called with the arena
// paused (see arena_pause).
//
// With -autofree, free() frees each entry (and its object) as well, and makes
// a new empty list.
@[manualfree]
fn free_undo_entries(mut entries []UndoEntry) {
	$if autofree {
		unsafe { entries.free() }
	} $else {
		entries = []UndoEntry{}
	}
}

// end_savepoints forgets the undo log at the end of a transaction.
fn (mut f Storage) end_savepoints() {
	// What this changes outlives the statement (see arena_pause).
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	f.keep_undo_log()
	f.undo.recording = false
	free_undo_entries(mut f.undo.entries)
}

// commit_statement keeps the changes made by the current statement. For a file,
// they are written through the write-ahead log, see wal_prepare and wal_finish.
fn (mut f Storage) commit_statement(path string) ! {
	f.prepare_commit(path)!
	f.finish_commit(path)!
}

// prepare_commit is the first half of commit_statement, which does everything
// that's likely to fail without committing anything, see wal_prepare. It must
// be followed by finish_commit, or by discard_statement to give up.
fn (mut f Storage) prepare_commit(path string) ! {
	// The log that this writes is only kept until finish_commit, in the same
	// statement, so it's not paused (see arena_pause), except to lock.
	if path == ':memory:' {
		return
	}

	f.header.root_page = f.btree.pager.root_page()
	f.header.free_page = f.btree.pager.first_free_page()

	// A SERIALIZABLE transaction that changes the database holds the isolation
	// lock exclusively until it ends, and no other connection can change the
	// file while it's held (see CatalogConnection.open_write_connection). So the
	// pages that its statements change (and the header) can be kept in memory,
	// and written to the file once, when it ends. They're written sooner if
	// they add up to more than max_kept_pages_size.
	//
	// That's only while no other transaction is active, because one that's
	// already active may still need to change the file (if only to roll back)
	// before this one ends. One that starts later waits for this one instead.
	// It starts with the first statement that changes a page, so that starting
	// the transaction (which only changes the header) doesn't make others wait.
	if f.transaction_state == .active && f.isolation.state == .exclusive
		&& f.file_pager.dirty.len > 0
		&& i64(f.file_pager.dirty.len) * f.header.page_size <= max_kept_pages_size
		&& f.is_only_transaction()
		&& f.lock_deferral_paused() {
		f.deferred = true
		return
	}

	f.wal_prepared = wal_prepare(mut f.file, path, mut f.log, f.header, f.file_pager,
		f.transaction_state == .active) or {
		f.must_undo_pages()
		return io_error(err)
	}
}

// must_undo_pages is for when writing the kept pages to the log failed. Some
// of them may be in the log already (without a commit frame), so a ROLLBACK
// must undo the changes and commit that, rather than drop the pages, see
// drop_kept_pages. The pages are still kept, since the transaction may still be
// active.
fn (mut f Storage) must_undo_pages() {
	f.rollback_needs_pages = true
}

// max_kept_pages_size is the most memory that the pages a transaction keeps
// until it ends can take up (see prepare_commit), so that a transaction that
// changes a lot of rows doesn't need as much memory. Once they get bigger, they
// are written to the file, and it starts keeping them again.
const max_kept_pages_size = i64(64 * 1024 * 1024)

// lock_deferral_paused is lock_deferral for prepare_commit, since the lock
// outlives the statement (see arena_pause).
fn (mut f Storage) lock_deferral_paused() bool {
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	return f.lock_deferral()
}

// lock_deferral returns true if the deferral lock is held exclusively, which
// it tries to get without waiting, see prepare_commit.
fn (mut f Storage) lock_deferral() bool {
	if f.deferral.state == .exclusive {
		return true
	}
	f.deferral.acquire(.exclusive, 0, '') or { return false }

	return f.deferral.state == .exclusive
}

// drop_kept_pages forgets every change that the transaction kept in memory
// (see prepare_commit), when none of its changes are in the file (see
// rollback_needs_pages), so that a ROLLBACK doesn't have to undo them. The
// header is read from the file again, which still has the transaction as
// active. The IDs that the transaction used are still used up, so they're
// never used again (like a ROLLBACK that undoes its changes).
fn (mut f Storage) drop_kept_pages() ! {
	// The header is read in the statement's arena, and set_header keeps a copy
	// of it (see arena_pause).
	mut header := read_header(mut f.file)!
	f.file_pager.drop_dirty(header.root_page, header.free_page)
	header.row_id = f.header.row_id
	header.table_id = f.header.table_id
	header.index_id = f.header.index_id
	f.set_header(&header)

	// The pages and keys that the transaction changed aren't in the file. The
	// maps outlive the statement, so they're cleared rather than replaced.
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
		// The pages are kept until the transaction ends, see prepare_commit.
		return
	}
	f.wal_prepared = none
	wal_finish(mut f.file, path, mut prepared) or {
		f.pager_wal = none
		f.must_undo_pages()
		return io_error(err)
	}
	// What's known about the log, the cache and the locks outlive the
	// statement (see arena_pause).
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	f.log.finished(prepared)

	// The pages are in the file now, so the cache has them too, and the log
	// has moved on by this statement (see open).
	if f.transaction_state == .active && prepared.pages.len > 0 {
		f.rollback_needs_pages = true
	}
	f.file_pager.committed()
	f.pager_wal = WalPosition{prepared.salt, prepared.tail + prepared.size}
	f.deferred = false
	f.deferral.release()
}

// discard_statement forgets the changes made by the current statement, because
// it failed. Except that values issued by sequences are kept: "changes to the
// current base value of a sequence generator are not controlled by
// SQL-transactions" (ISO/IEC 9075-2:2023, 4.29.2).
@[manualfree]
fn (mut f Storage) discard_statement(path string) ! {
	// What this changes outlives the statement (see arena_pause), up to the
	// sequence values that are written again at the end, which is done in the
	// statement's arena (the functions it calls pause for what they keep).
	arena_h := arena_pause()
	// The sequence values are swapped out for an empty map (clone() would copy
	// each value, and the ones in the map would leak), and they're freed once
	// they're written again.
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

	// The frames already in the log are ignored without a commit frame, and
	// the log stays open for the next statement.
	f.wal_prepared = none
	// The pages that earlier statements of the transaction kept are still the
	// newest, see FilePager.discard.
	if !f.deferred {
		f.pager_wal = none
	}

	f.set_header(&f.snapshot.header)
	// The definitions that are put back live as long as the catalog, like the
	// ones they replace (see definitions_begin).
	if f.snapshot.schema_saved {
		definitions_h := f.definitions_begin()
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
	// The list of active transactions that it replaces is freed (see
	// take_snapshot), and the snapshot keeps its own (see free_saved).
	$if autofree {
		unsafe { f.transaction_snapshot.active.free() }
	}
	f.transaction_snapshot = f.snapshot.transaction_snapshot
	// A transaction that still hasn't changed anything has no rows for a
	// deferred constraint to check, and COMMIT doesn't lock its file to check
	// them (see TransactionState).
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
	// The copy may have been made after the statement added to them.
	for page_number in f.snapshot.added_pages {
		f.transaction_pages.delete(page_number)
	}
	// It's indexed, since "for key in" would copy each key (with -autofree),
	// which isn't freed while the arena is paused.
	for i in 0 .. f.snapshot.added_keys.len {
		f.transaction_keys.delete(f.snapshot.added_keys[i])
	}
	f.snapshot.in_statement = false
	f.undo.recording = f.snapshot.undo_recording
	if f.snapshot.undo_kept {
		// The entries are moved back from the snapshot (an assignment would
		// copy them with -autofree).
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
		for _, obj in sequence_values {
			f.btree.replace_value(obj, obj.value)!
		}

		f.commit_statement(path)!
	}
}

fn new_storage(btree Btree) Storage {
	return Storage{
		btree: btree
		undo:  btree.undo
	}
}

// open_file must be called before the file is locked, since the lock is placed
// on the file that is opened. It does nothing if the file is already open.
fn (mut f Storage) open_file(path string) ! {
	fault_point('open')!
	if f.file.is_opened {
		return
	}

	// The "b" is needed on Windows, otherwise the file is opened in text mode.
	// An error is made in the statement's arena, and what's kept outlives the
	// statement (see arena_pause).
	file := os.open_file(path, 'rb+') or { return sqlstate_58030('unable to open ${path}: ${err}') }
	arena_h := arena_pause()
	f.file = file
	f.file.set_unbuffered()
	f.file_identity = open_file_identity(f.file)
	arena_resume(arena_h)
}

// reset_btree makes the B-tree use the file pager for the statement. The
// B-tree of the last statement is used again when it can be, rather than
// allocating a new one for each statement.
fn (mut f Storage) reset_btree(page_size int) {
	// The B-tree outlives the statement (see arena_pause).
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	if f.btree.undo != unsafe { nil } && f.btree.undo == f.undo && f.btree.page_size == page_size {
		f.btree.pager = f.file_pager
		f.btree.written_pages.clear()
		f.btree.written_keys.clear()
		return
	}
	f.btree = new_btree(f.file_pager, page_size)
	f.btree.undo = f.undo
}

// set_header replaces the header, which outlives the statement (see
// arena_pause), so it has its own copy of reserved. It's given a reference, since
// -autofree would copy a header that's passed by value (such as
// f.snapshot.header), and never free the copy. The one it replaces is
// freed, since -autofree doesn't free a struct field that's replaced
// (https://github.com/vlang/v/issues/32943).
@[manualfree]
fn (mut f Storage) set_header(header &Header) {
	arena_h := arena_pause()
	defer {
		arena_resume(arena_h)
	}
	// The header is copied without "...header", which -autofree would copy
	// reserved for as well, and reserved is moved in, since an assignment
	// from a local (or a field) is copied too.
	reserved := header.reserved.clone()
	$if autofree {
		unsafe { f.header.reserved.free() }
	}
	unsafe {
		vmemcpy(&f.header, header, int(sizeof(Header)))
		vmemcpy(&f.header.reserved, &reserved, int(sizeof([]u8)))
	}
}

// open must be called after open_file and the file being locked. exclusive
// must only be true if the file is locked exclusively.
fn (mut f Storage) open(catalog_name string, exclusive bool) ! {
	// A statement that only reads never calls begin_statement, so the pages it
	// removed from the cache are freed here (see FilePager.retired).
	if f.file_pager != unsafe { nil } {
		f.file_pager.free_retired()
	}

	// The header is read in the statement's arena, and only what outlives the
	// statement is paused (see arena_pause).
	fault_point('read_header')!
	mut header := read_header(mut f.file)!
	f.read_only = !exclusive

	// The header and pages in memory are newer than the file, which no other
	// connection can have changed (see prepare_commit).
	if f.deferred {
		f.reset_btree(f.header.page_size)
		return
	}

	// Every change to the file is committed through the log, which moves its
	// tail (or starts a new log, with a new salt). So if the log is where it
	// was after the last statement on this connection, no other connection has
	// changed the file since, and the pages it cached are still the same. That
	// saves reading them again for each statement.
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
		// The pager it replaces (and its cache) is freed (see FilePager.free_all).
		f.free_file_pager()
		f.file_pager = new_pager
		arena_resume(arena_h)
	}
	f.file_pager.free = header.free_page
	f.pager_wal = wal
	f.reset_btree(header.page_size)

	if exclusive && f.other_transaction_ids(header).len > 0 {
		// It isn't paused (see arena_pause): recovering stores the pages it
		// changes (the pager keeps its own copies), and the header is put back
		// by the caller.
		if f.session.try_exclusive()! {
			// The session lock must go back to shared even if recovering fails,
			// otherwise no other connection can open the database.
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

	// Avoid reloading the schema if it hasn't changed.
	if header.schema_version == f.header.schema_version {
		f.set_header(&header)
		return
	}
	f.set_header(&header)

	f.load_schema(catalog_name)!
}

// load_schema reads the tables, schemas and indexes that are visible to the current
// transaction from the file.
fn (mut f Storage) load_schema(catalog_name string) ! {
	// The definitions live as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	// The schema must be read in an isolation block, which may or may not
	// belong to an active transaction.
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.save_schema()
	f.tables = map[string]Table{}
	mut iter := f.btree.new_range_iterator('T'.bytes(), 'U'.bytes())
	for {
		object := iter.next() or { break }
		if f.is_visible(object.tid, object.xid) {
			table := new_table_from_bytes(object.key, object.value, object.tid, catalog_name)!
			f.tables[table.name.storage_id()] = table
		}
	}
	if err := opt_copy(iter.err) {
		return err
	}

	f.schemas = map[string]Schema{}
	iter = f.btree.new_range_iterator('S'.bytes(), 'T'.bytes())
	for {
		object := iter.next() or { break }
		if f.is_visible(object.tid, object.xid) {
			schema := new_schema_from_bytes(object.value, object.tid)!
			f.schemas[schema.name] = schema
		}
	}
	if err := opt_copy(iter.err) {
		return err
	}

	f.load_indexes()!
	f.load_views()!
}

// parse_definition parses the definition of a schema object (such as a table),
// which is stored in the file as SQL. See "Schema Objects" in the "File Format"
// docs.
fn parse_definition(data []u8) !Stmt {
	text := data.bytestr()
	tokens := tokenize(text)!
	defer {
		$if autofree {
			// -autofree doesn't free the tokens (since the lexer had them). The
			// syntax tree has its own copies of their values.
			unsafe { tokens.free() }
		}
	}

	return parse_tokens(tokens, text)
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

// recover rolls back the transactions that were left active by connections
// that no longer exist, such as a process that crashed in the middle of a
// transaction. It must only be called when this is the only connection to the
// file (the session lock is held exclusively), so that every active
// transaction other than our own is known to be dead.
fn (mut f Storage) recover(mut header Header) ! {
	dead_tids := f.other_transaction_ids(header)

	// We do not know which pages a dead transaction modified, so all of them
	// need to be checked.
	for page_number in 0 .. f.btree.pager.total_pages() {
		mut page := f.btree.pager.fetch_page(page_number)!
		if page.kind != kind_leaf {
			continue
		}

		mut modified := false
		for obj in page.objects() {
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

	// A dead REPEATABLE READ transaction may have been the only one that
	// needed the versions that were kept for it.
	f.remove_retained_versions(header.active_transaction_ids)!

	// The dead transactions may have created or dropped tables, so any cached
	// schema must be reloaded.
	header.schema_version++
}

// schema_changed must be called when the schema is changed, so that other
// connections load it again. A REPEATABLE READ transaction can only change the
// schema if no other transaction has changed it since it started (or since its
// own last change), because the schema it can see might not be the latest one.
// That's stricter than it needs to be (any change to the schema counts), but
// it also covers names that are only unique once both transactions commit.
fn (mut f Storage) schema_changed() ! {
	if f.snapshot_isolation {
		if f.header.schema_version != f.transaction_snapshot.schema_version {
			return sqlstate_40001('avoiding concurrent change to the schema')
		}
		f.transaction_snapshot.schema_version = f.header.schema_version + 1
	}

	// We don't need to read the header again because write operations on a file
	// are exclusive so the version (and the header itself) we already have can
	// be incremented.
	f.header.schema_version++
}

// close_files closes the database file and the log, when the connection is
// closed, or when the file is replaced.
fn (mut f Storage) close_files() {
	f.chunk_arena_free()
	f.file.close()
	f.log.file.close()
	f.pager_wal = none
}

// table returns the definition of a table, which the caller has already found
// (such as with Connection.resolve_table_identifier). A Table contains pointers
// (in the search condition of a CHECK constraint), so V would otherwise need an
// "or" block that's never used.
fn (f Storage) table(storage_id string) Table {
	return f.find_table(storage_id) or { Table{} }
}

// find_table returns a copy of the table with storage_id (see
// Identifier.storage_id), or none.
//
// Tables and indexes are read from the maps with these functions, because
// reading a map value into a local or returning it with "or" doesn't copy it
// with -autofree, so the map's value is freed:
// https://github.com/vlang/v/issues/32937. The copy is a clone, because the
// caller may free it.
fn (f Storage) find_table(storage_id string) ?Table {
	if storage_id in f.tables {
		table := unsafe { &f.tables[storage_id] }
		return table.clone()
	}

	return none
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

// is_referenced is true if a foreign key of any table (including the table
// itself) references the table.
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
// table with referenced_id (see Identifier.storage_id). It doesn't copy the
// table, so it's cheaper than looking at the foreign keys of table().
fn (f &Storage) references(storage_id string, referenced_id string) bool {
	foreign_keys := (f.find_table(storage_id) or { return false }).foreign_keys
	for key in foreign_keys {
		if key.referenced_table.storage_id() == referenced_id {
			return true
		}
	}

	return false
}

// data_types_file_format_version is the version of the file format that the
// first table with a column of a type that's written in a new way (see
// uses_new_encoding) raises the Read Version and the Write Version to. Every
// type that's added in the same release shares this version.
const data_types_file_format_version = u16(4)

// use_data_types raises the Read Version and the Write Version when the table
// has a column with a type that an older version can't read. They are never
// lowered, even when the table is dropped.
fn (mut f Storage) use_data_types(t Table) {
	// The definitions live as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	if !t.columns.any(it.typ.uses_new_encoding()) {
		return
	}

	if f.header.read_version < data_types_file_format_version {
		f.header.read_version = data_types_file_format_version
	}
	if f.header.write_version < data_types_file_format_version {
		f.header.write_version = data_types_file_format_version
	}
}

fn (mut f Storage) create_table(definition Table) ! {
	// The definitions live as long as the catalog (see definitions_begin).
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
	table := Table{
		...definition
		tid: f.transaction_id
		id:  f.header.table_id
	}

	f.use_data_types(table)
	obj := new_page_object(table_object_key(table.id), f.transaction_id, 0, table.bytes())
	f.btree.add(obj)!

	if column := table.identity_column() {
		f.add_identity(table.id, (column.identity or { &IdentityColumn{} }).sequence)!
	}

	f.save_schema()
	f.tables[table.name.storage_id()] = table
	f.schema_changed()!

	// The fault makes a table like one from before indexes, which doesn't have
	// the indexes of its constraints until they're needed.
	if !fault_reached('constraint_index') {
		f.build_constraint_indexes(Table{}, table)!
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

// schema_constraint_names are the names of the constraints of the tables in the
// schema of the table, other than the table itself.
fn (f Storage) schema_constraint_names(table_name Identifier) []string {
	mut names := []string{}
	for _, table in f.tables {
		if table.name.schema_name == table_name.schema_name
			&& table.name.storage_id() != table_name.storage_id() {
			names << table.constraint_names()
		}
	}

	return names
}

// update_table replaces the definition of a table, which has the same id, with
// a new version (such as from an ALTER TABLE).
fn (mut f Storage) update_table(definition Table) ! {
	// The definitions live as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	old := f.table(definition.name.storage_id())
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
	// The definitions live as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := 'S${schema_name}'.bytes()
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on schema ${schema_name}')
	}

	schema := Schema{
		tid:  f.transaction_id
		name: schema_name
	}

	obj := new_page_object(key, f.transaction_id, 0, schema.bytes())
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

	// A sequence that another transaction is creating or dropping isn't visible,
	// see check_concurrent_name.
	key := 'Q${sequence.name.storage_id()}'.bytes()
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on sequence ${sequence.name}')
	}

	// The sequence defintion.
	obj1 := new_page_object(key, f.transaction_id, 0, sequence.definition_bytes())
	f.btree.add(obj1)!

	// The value for the sequence is stored as a separate object so that NEXT
	// VALUE FOR can change it outside of any transaction isolation (see
	// sequence_next_value). It's created in this transaction, so that it's
	// removed by a ROLLBACK.
	obj2 := new_page_object('V${sequence.name.storage_id()}'.bytes(), f.transaction_id, 0,
		sequence.value_bytes())
	f.btree.add(obj2)!
}

fn (mut f Storage) sequence(name Identifier) !Sequence {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	definition_key := 'Q${name.storage_id()}'.bytes()
	definition_objects := f.read_objects(definition_key, definition_key)!
	if definition_objects.len == 0 {
		return sqlstate_42p01('sequence', name.str()) // sequence does not exist
	}
	value_object := f.sequence_value_object(name.storage_id())!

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
	// This would be a bug. See PreparedStmt.writes.
	if f.read_only {
		return sqlstate_xx000('cannot use NEXT VALUE FOR without a write connection')
	}

	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	mut sequence := f.sequence(name)!
	next_sequence := sequence.next()!

	// The new value is not part of the transaction, so the version that's
	// visible is changed in place, rather than creating a new version.
	value_object := f.sequence_value_object(name.storage_id())!
	new_value := next_sequence.value_bytes()
	f.btree.replace_value(value_object, new_value)!
	f.rollback_needs_pages = true
	// The values that were issued outlive the statement (see
	// set_sequence_value), and the pages are kept by the pager. The definition
	// is read (and parsed) in the statement's arena.
	f.set_sequence_value(value_object, new_value)

	return next_sequence.current_value
}

// sequence_value_object returns the current version of the value of a
// sequence, see current_object.
fn (mut f Storage) sequence_value_object(storage_id string) !PageObject {
	return f.current_object('V${storage_id}'.bytes(), 'value for sequence ${storage_id}')
}

// current_object returns the version of the value of a sequence (or of an
// identity column) that's visible now. The value isn't part of any transaction
// (see sequence_next_value), so a REPEATABLE READ transaction uses the latest
// one, rather than the one in its snapshot. If there isn't one, but there was
// when it started, another transaction has dropped the sequence since then.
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

	// A new value (such as from RESTART) is a new version, so that it's undone
	// by a ROLLBACK.
	if new_sequence.current_value != old_sequence.current_value
		|| new_sequence.exhausted != old_sequence.exhausted
		|| new_sequence.unused != old_sequence.unused {
		old_value_obj := f.sequence_value_object(canonical_name)!
		new_value_obj := new_page_object(old_value_obj.key, f.transaction_id, 0, new_sequence.value_bytes())
		f.btree.update(new_value_obj)!
	}
}

// create_identity stores the current value of the sequence of the identity
// column that's added to a table (see AddColumnDefinition).
fn (mut f Storage) create_identity(table_id u64, sequence Sequence) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.add_identity(table_id, sequence)!
}

// add_identity adds the current value of the sequence of the identity column of
// a table. Like the value of a sequence (see create_sequence), it's a separate
// object, so that it can be changed outside of any transaction isolation (see
// identity_next_value), and it's created in this transaction.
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

	return (column.identity or { &IdentityColumn{} }).sequence.with_value(value_object.value)
}

// identity_next_value returns the next value of the identity column of a table,
// the same way as NEXT VALUE FOR (see sequence_next_value).
fn (mut f Storage) identity_next_value(table Table) !i64 {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	next_sequence := f.identity_sequence(table)!.next()!
	value_object := f.identity_value_object(table.id)!
	new_value := next_sequence.value_bytes()
	f.btree.replace_value(value_object, new_value)!
	f.rollback_needs_pages = true
	// Like sequence_next_value, only the value that was issued outlives the
	// statement (see set_sequence_value).
	f.set_sequence_value(value_object, new_value)

	return next_sequence.current_value
}

// update_identity changes the current value of the sequence of the identity
// column of a table (such as from RESTART). It's a new version, so that it's
// undone by a ROLLBACK.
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
	for index in f.table_indexes(table_id) {
		f.delete_index(index)!
	}
	f.btree.expire(table_object_key(table_id), tid, f.transaction_id)!
	if _ := f.table(table_name).identity_column() {
		f.delete_identity(table_id)!
	}

	// The rows are expired the same way as a DELETE, so they are removed when
	// the transaction ends.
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

	f.check_concurrent_definition(f.table(table_name))!
	f.check_concurrent_references(f.table(table_name))!
	page_number := f.btree.expire(row.object_key(f.table(table_name))!, row.tid, f.transaction_id)!
	f.delete_index_entries(f.table(table_name), row)!
	f.expire_large_values(row, map[u64]bool{})!

	// A negative page_number means the object didn't exist so there's nothing to
	// save. This should not be possible because the delete_row will only be
	// issued on a row that already exists, but I guess to be safe let's not let
	// it panic.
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
	stored := f.store_large_values(r, t, none)!
	obj := new_page_object(r.object_key(t)!, f.transaction_id, 0, stored.bytes(t)!)
	f.btree.add(obj)!
	f.add_index_entries(t, r)!
}

// assign_row_id gives a new row in a table without a PRIMARY KEY the next row
// ID. Writes hold an exclusive lock on the file, so the header we have is
// current, and flush saves the new value.
fn (mut f Storage) assign_row_id(mut r Row, t Table) {
	if t.key_columns().len > 0 || r.id.len > 0 {
		return
	}

	f.header.row_id++

	// Big-endian keeps the rows in the order they were inserted.
	mut buf := new_empty_bytes()
	buf.write_u64(f.header.row_id)
	r.id = buf.bytes()
}

// update_row replaces a row (the old version) with a new version that has the
// same key. A row that gets a new PRIMARY KEY is deleted and written again
// instead (see UpdateStatementSearched).
fn (mut f Storage) update_row(old Row, mut new Row, t Table) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.check_concurrent_definition(t)!
	f.check_concurrent_references(t)!
	f.assign_row_id(mut new, t)
	stored := f.store_large_values(new, t, old)!
	f.btree.update(new_page_object(new.object_key(t)!, f.transaction_id, 0, stored.bytes(t)!))!
	f.update_index_entries(t, old, new)!
}

// check_concurrent_definition returns a SQLSTATE 40001 if another active
// transaction has changed or dropped the definition of t, or created or dropped
// an index of t. Otherwise, a row written with the old definition would not
// have the columns (or pass the constraints) of the new one, would be written
// into a dropped table, or wouldn't be in an index that's being created. It must
// be called from inside an isolation block.
fn (mut f Storage) check_concurrent_definition(t Table) ! {
	f.check_concurrent_objects(table_object_key(t.id), table_object_key(t.id))!
	f.check_concurrent_objects(index_object_key(t.id, 0), index_object_key(t.id + 1, 0))!
}

// check_concurrent_rows returns a SQLSTATE 40001 if another active transaction
// has written or deleted a row of t. Those rows are not visible, so ALTER TABLE
// and DROP TABLE would otherwise miss them. It must be called from inside an
// isolation block.
fn (mut f Storage) check_concurrent_rows(t Table) ! {
	f.check_concurrent_objects(row_key_prefix(t.id), row_key_prefix(t.id + 1))!
}

// check_concurrent_referenced_tables returns a SQLSTATE 40001 if another active
// transaction has changed, dropped or written a row of a table that's
// referenced by a FOREIGN KEY of definition (other than the old_keys it already
// had). Those changes are not visible, so the rows of definition would otherwise
// not be checked against them. It must be called from inside an isolation
// block.
fn (mut f Storage) check_concurrent_referenced_tables(definition Table, old_keys []ForeignKey) ! {
	old := old_keys.map(it.str())
	for key in definition.foreign_keys {
		referenced := f.find_table(key.referenced_table.storage_id()) or { continue }
		if key.str() !in old {
			f.check_concurrent_definition(referenced)!
			f.check_concurrent_rows(referenced)!
		}
	}
}

// check_concurrent_references returns a SQLSTATE 40001 if another active
// transaction has created, changed or dropped a table with a FOREIGN KEY that
// references t. That definition is not visible, so deleting or updating a row
// of t would otherwise not check the rows that reference it. It must be called
// from inside an isolation block.
fn (mut f Storage) check_concurrent_references(t Table) ! {
	// Only another transaction can have written a concurrent object, so
	// there's no need to read them.
	if !f.may_have_concurrent_writes() {
		return
	}

	mut iter := f.btree.new_range_iterator('T'.bytes(), 'U'.bytes())
	for {
		object := iter.next() or { break }
		if !f.is_concurrent_write(object) {
			continue
		}

		referencing := new_table_from_bytes(object.key, object.value, object.tid, t.name.catalog_name)!
		for key in referencing.foreign_keys {
			if key.referenced_table.storage_id() == t.name.storage_id() {
				return sqlstate_40001('avoiding concurrent write on referencing table definition')
			}
		}
	}
	if err := opt_copy(iter.err) {
		return err
	}
}

// check_concurrent_name returns a SQLSTATE 40001 if another active transaction
// has created or dropped a table (when kind is `T`) or an index (`N`) with the
// same name. It isn't visible, so the name would otherwise be used twice once
// both transactions are committed. Whether it will exist depends on how that
// transaction ends, so it's a serialization failure rather than a duplicate
// name, the same as a PRIMARY KEY (see check_primary_key). It must be called
// from inside an isolation block.
fn (mut f Storage) check_concurrent_name(kind u8, name Identifier) ! {
	// Only another transaction can have written a concurrent object, so there's
	// no need to read them.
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
	if err := opt_copy(iter.err) {
		return err
	}
}

fn (mut f Storage) check_concurrent_objects(start []u8, end []u8) ! {
	if f.has_concurrent_objects(start, end)! {
		return sqlstate_40001('avoiding concurrent write on table definition')
	}
}

// has_concurrent_objects is true if another active transaction has created or
// expired an object from start to end (inclusive).
fn (mut f Storage) has_concurrent_objects(start []u8, end []u8) !bool {
	// Only another transaction can have written a concurrent object, so
	// there's no need to read them.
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
	if err := opt_copy(iter.err) {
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

// RowScanner reads the visible rows of a table, some at a time (see
// Plan.execute), so that they don't all need to be in memory at once. It's in
// an isolation block until finish is called.
struct RowScanner {
	table Table
	ids   []string
	// needed is whether each column is read, or empty for all of them, see
	// new_row_from_bytes_needed.
	needed []bool
mut:
	storage &Storage
	iter    PageIterator
}

fn (mut f Storage) scan_rows(table_name Identifier, needed []bool) !RowScanner {
	f.isolation_start()!
	table := f.table(table_name.storage_id())

	return RowScanner{
		table:   table
		ids:     table.column_ids()
		needed:  needed
		storage: unsafe { &f }
		iter:    f.btree.new_range_iterator(row_key_prefix(table.id), row_key_prefix(table.id + 1))
	}
}

// next_rows returns up to limit more rows, or none after the last row.
fn (mut s RowScanner) next_rows(limit int) ![]Row {
	mut rows := []Row{}
	for rows.len < limit {
		object := s.iter.next() or { break }
		if s.storage.is_visible(object.tid, object.xid) {
			mut row := new_row_from_bytes_needed(s.table, s.ids, s.needed, object.value,
				object.tid)
			rows << s.storage.resolve_row(mut row)!
		}
	}
	if err := opt_copy(s.iter.err) {
		return err
	}

	return rows
}

// finish ends the isolation block of scan_rows.
fn (mut s RowScanner) finish() {
	s.storage.end_isolation()
}

// read_current_objects is read_objects, but without the snapshot of a
// REPEATABLE READ transaction, so it's the versions that are visible now.
fn (mut f Storage) read_current_objects(start []u8, end []u8) ![]PageObject {
	snapshot_isolation := f.snapshot_isolation
	f.snapshot_isolation = false
	defer {
		f.snapshot_isolation = snapshot_isolation
	}

	return f.read_objects(start, end)
}

// may_have_concurrent_writes is false when there can't be any objects that
// is_concurrent_write would be true for: no other transaction is active, and
// for a REPEATABLE READ transaction, none could have committed since it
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
	if err := opt_copy(iter.err) {
		return err
	}

	return objs
}

// isolation_start signals the start of an operation that shall be atomic until
// isolation_end is invoked. If there is no active transaction (including a
// transaction that hasn't changed anything yet, see TransactionState), a new
// transaction will be created. Otherwise, this isolation block will be part of
// the current transaction.
fn (mut f Storage) isolation_start() ! {
	fault_point('isolation_start')!

	match f.transaction_state {
		.not_active, .reading {
			// Fallthrough to the logic below.
		}
		.active {
			return
		}
	}

	// An isolation block inside another one is part of its implicit
	// transaction.
	if f.isolation_depth > 0 {
		f.isolation_depth++
		return
	}

	// A reader holds a shared lock, so it must not write to the header. It
	// doesn't need its own transaction ID either: no writer can run while the
	// lock is held, and with an ID of 0 only committed objects (and objects
	// deleted by transactions that are still active) are visible.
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

// end_isolation is isolation_end for a defer, which can't return an error. The
// error is kept for take_isolation_error instead, so that the statement fails
// (and is discarded) rather than the process stopping.
fn (mut f Storage) end_isolation() {
	f.isolation_end() or {
		if f.isolation_error == none {
			f.isolation_error = err
		}
	}
}

// take_isolation_error returns (and forgets) the error from end_isolation, if
// there was one.
fn (mut f Storage) take_isolation_error() ! {
	if err := opt_copy(f.isolation_error) {
		f.isolation_error = none
		return err
	}
}

// isolation_end must be called at some point after isolation_start to signal
// the end of the atomic blocks. At the moment blocks cannot be nested so the
// state of the active or implicit transaction state is expected to be
// maintained.
fn (mut f Storage) isolation_end() ! {
	// It isn't paused (see arena_pause): what it changes that outlives the
	// statement is written by functions that pause for it (the pager copies
	// the pages that it stores, see Pager.store_page).
	//
	// The implicit transaction ends with the outermost isolation block. This
	// is counted before anything can fail, so that the next statement still
	// starts its own transaction.
	if f.transaction_state != .active {
		f.isolation_depth--
	}

	fault_point('isolation_end')!

	// The B-tree is replaced for each operation, so the pages it changed must
	// be kept with the transaction before then. An implicit transaction ends in
	// the same statement, while the file is locked, so its pages can't be split
	// by another connection, and it doesn't need the keys.
	f.add_transaction_pages(f.transaction_state == .active)
	f.btree.written_pages.clear()
	f.btree.written_keys.clear()

	match f.transaction_state {
		.not_active, .reading {
			// Fallthrough to logic below.
		}
		.active {
			// Do nothing. COMMIT, ROLLBACK or some other transaction terminator
			// will take care of this later.
			return
		}
	}

	if f.isolation_depth > 0 || f.read_only {
		return
	}

	// Revist any remaining pages to clean out any expired rows. Only the
	// objects expired in this transaction are removed.
	f.remove_expired(f.transaction_leaf_pages()!, false)!

	f.save_transaction_pages()
	f.transaction_pages.clear()

	f.header.active_transaction_ids.remove(f.transaction_id)
}
