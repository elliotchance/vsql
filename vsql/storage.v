// storage.v contains Storage, which does the usual operations on the objects
// in the pages of a catalog, such as to read tables and rows.
//
// A Storage stays between the operations on the file, because it keeps the
// schema in memory.
//
// ISO/IEC 9075-1:2023, 4.4.12, SQL-data

module vsql

import os
import time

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
	// cache_size is the number of pages that the pager of each operation keeps
	// in memory (see ConnectionOptions.cache_size).
	cache_size int
	// The storage owns btree, and uses it for all of its statements. A file can
	// need a new pager for a statement (see reset_btree).
	btree Btree
	// rows_read is the number of rows that vsql read from the tables and
	// indexes (see StepWork).
	rows_read u64
	// The table definitions are in memory, because most operations need them
	// (for example, to read and write rows). vsql loads all of the tables when
	// it opens the database.
	tables map[string]Table
	// lazy has the views and indexes, which vsql reads only when it needs them
	// (see LazySchema).
	lazy &LazySchema = &LazySchema{}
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
	// collations are the collations of the schemas, by their storage_id (see
	// CollationObject).
	collations map[string]CollationObject
	// domains are the domains of the schemas, by their storage_id (see
	// Domain).
	domains map[string]Domain
	// casts are the user-defined casts of the catalog, by cast_key.
	casts map[string]UserDefinedCast
	// distinct_types are the distinct types of the schemas, by their storage_id
	// (see DistinctType).
	distinct_types map[string]DistinctType
	// read_only is true when the file has only a shared lock. A read only
	// statement (outside of an explicit transaction) uses the transaction ID 0,
	// because it must not change the header (see isolation_start).
	read_only bool
	// btree uses the same undo. See UndoLog.
	undo &UndoLog = unsafe { nil }
	// file_pager is the pager of btree when the database is a file. It keeps
	// the pages that the current statement changed until the commit.
	file_pager &FilePager = unsafe { nil }
	// pager_wal is the position of the write-ahead log (its salt and tail) at
	// the last time that the cache of file_pager was the same as the file (see
	// open). It is none when vsql does not know this.
	pager_wal ?WalPosition
	// pager_header is the header of the file at the last time that the cache
	// of file_pager was the same as the file. vsql uses it only when the file
	// has no log (or an empty log). Then pager_wal cannot show changes by other
	// connections. But each change starts a transaction, and this changes the
	// header (see isolation_start). It is empty when vsql does not know this.
	pager_header []u8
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
	// lock_wait_ns is the total time that the connection waited for the mutex
	// of the file and for the lock of the file, in nanoseconds (see
	// Connection.lock_wait_ns).
	lock_wait_ns u64
	// io_ns is the time that the connection waited to read the header of the
	// file and to commit (see wal_finish), in nanoseconds. The pager and the
	// log count the other reads and writes (see io_wait_ns).
	io_ns u64
	// wal_prepared is the current statement after vsql added it to the
	// write-ahead log, but before it commits (see prepare_commit).
	wal_prepared ?WalPrepared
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
	lazy              &LazySchema = &LazySchema{}
	schemas           map[string]Schema
	collations        map[string]CollationObject
	domains           map[string]Domain
	casts             map[string]UserDefinedCast
	distinct_types    map[string]DistinctType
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

// begin_statement starts a statement that changes the database. Call it at the
// start of the statement, after vsql locks the file. The statement must end
// with commit_statement or discard_statement.
fn (mut f Storage) begin_statement() {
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
	f.btree.forget_written()
	if f.sequence_values.len > 0 {
		f.sequence_values = map[string]PageObject{}
	}
	if f.file_pager != unsafe { nil } {
		f.file_pager.begin()
	}
}

// save_schema copies tables, schemas and indexes, so vsql can put them back if
// the statement fails. Call it before a change to them.
fn (mut f Storage) save_schema() {
	if f.snapshot.in_statement && !f.snapshot.schema_saved {
		f.snapshot.tables = f.tables.clone()
		f.snapshot.lazy = f.lazy.clone()
		f.snapshot.schemas = f.schemas.clone()
		f.snapshot.collations = f.collations.clone()
		f.snapshot.domains = f.domains.clone()
		f.snapshot.casts = f.casts.clone()
		f.snapshot.distinct_types = f.distinct_types.clone()
		f.snapshot.schema_saved = true
	}
}

// save_transaction_pages copies transaction_pages and transaction_keys, so
// vsql can put them back if the statement fails. Call it before vsql replaces
// them. To add to them, use add_transaction_pages.
fn (mut f Storage) save_transaction_pages() {
	if f.snapshot.in_statement && !f.snapshot.pages_saved {
		f.snapshot.transaction_pages = f.transaction_pages.clone()
		f.snapshot.transaction_keys = f.transaction_keys.clone()
		f.snapshot.pages_saved = true
	}
}

// add_transaction_pages adds the pages and keys that the B-tree wrote to the
// transaction. It records only the new pages and keys, so vsql can remove them
// if the statement fails (see discard_statement).
fn (mut f Storage) add_transaction_pages(keys bool) {
	for page_number, _ in f.btree.written_pages {
		if page_number !in f.transaction_pages {
			f.transaction_pages[page_number] = true
			if f.snapshot.in_statement {
				f.snapshot.added_pages << page_number
			}
		}
	}

	if keys {
		for key, _ in f.btree.written_keys {
			if key !in f.transaction_keys {
				f.transaction_keys[key] = true
				if f.snapshot.in_statement {
					f.snapshot.added_keys << key
				}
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
	for page_number in f.transaction_leaf_pages()! {
		pages[page_number] = true
	}
	for key, _ in f.transaction_keys {
		path := f.btree.search_path(key.bytes())!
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
		if page_number < total && f.btree.pager.peek_page(page_number)!.kind == kind_leaf {
			pages << page_number
		}
	}

	return pages
}

// keep_undo_log copies the undo log, so vsql can put it back if the current
// statement fails. Call it before the statement removes entries from the undo
// log.
fn (mut f Storage) keep_undo_log() {
	f.snapshot = StatementSnapshot{
		...f.snapshot
		undo_kept:    true
		undo_entries: f.undo.entries.clone()
	}
}

// end_savepoints forgets the undo log at the end of a transaction.
fn (mut f Storage) end_savepoints() {
	f.keep_undo_log()
	f.undo.recording = false
	f.undo.entries = []UndoEntry{}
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
		&& f.lock_deferral() {
		f.deferred = true
		return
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
	mut header := read_header(mut f.file)!
	f.file_pager.drop_dirty(header.root_page, header.free_page)
	header.row_id = f.header.row_id
	header.table_id = f.header.table_id
	header.index_id = f.header.index_id
	f.header = header

	// The file does not have the pages and keys that the transaction changed.
	f.save_transaction_pages()
	f.transaction_pages = map[int]bool{}
	f.transaction_keys = map[string]bool{}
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
	wal_finish(mut f.file, path, mut prepared) or {
		f.io_ns += prepared.io_ns
		f.pager_wal = none
		f.pager_header = []u8{}
		f.must_undo_pages()
		return io_error(err)
	}
	f.io_ns += prepared.io_ns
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
fn (mut f Storage) discard_statement(path string) ! {
	sequence_values := f.sequence_values.clone()

	// vsql ignores the frames in the log, because they have no commit frame.
	// The log stays open for the next statement.
	f.wal_prepared = none
	// The pages that earlier statements of the transaction kept are still the
	// newest pages (see FilePager.discard).
	if !f.deferred {
		f.pager_wal = none
		f.pager_header = []u8{}
	}

	f.header = f.snapshot.header
	if f.snapshot.schema_saved {
		f.tables = f.snapshot.tables.clone()
		f.lazy = f.snapshot.lazy.clone()
		f.schemas = f.snapshot.schemas.clone()
		f.collations = f.snapshot.collations.clone()
		f.domains = f.snapshot.domains.clone()
		f.casts = f.snapshot.casts.clone()
		f.distinct_types = f.snapshot.distinct_types.clone()
	}
	f.transaction_state = f.snapshot.transaction_state
	f.transaction_id = f.snapshot.transaction_id
	f.isolation_depth = f.snapshot.isolation_depth
	f.snapshot_isolation = f.snapshot.snapshot_isolation
	f.transaction_snapshot = f.snapshot.transaction_snapshot
	// A transaction that did not change data has no rows for a deferred
	// constraint to check. COMMIT does not lock its file to check them (see
	// TransactionState).
	if f.transaction_state == .reading {
		f.deferred_checks = map[string]string{}
	}
	if f.snapshot.pages_saved {
		f.transaction_pages = f.snapshot.transaction_pages.clone()
		f.transaction_keys = f.snapshot.transaction_keys.clone()
	}
	// vsql possibly made the copy after the statement added to them.
	for page_number in f.snapshot.added_pages {
		f.transaction_pages.delete(page_number)
	}
	for key in f.snapshot.added_keys {
		f.transaction_keys.delete(key)
	}
	f.snapshot.in_statement = false
	f.undo.recording = f.snapshot.undo_recording
	if f.snapshot.undo_kept {
		f.undo.entries = f.snapshot.undo_entries
	} else {
		f.undo.entries.trim(f.snapshot.undo_length)
	}
	f.btree.pager.discard()
	f.btree.forget_written()
	if f.sequence_values.len > 0 {
		f.sequence_values = map[string]PageObject{}
	}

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

// io_wait_ns is the total time that the connection waited for the database
// file and its log, in nanoseconds (see Connection.io_wait_ns). That is:
//
// - the reads of pages that are not in memory.
// - the reads of the header and the log.
// - the writes and syncs of a commit.
// - a recovery.
fn (f &Storage) io_wait_ns() u64 {
	pager_ns := if f.file_pager != unsafe { nil } { f.file_pager.io_ns } else { 0 }
	return f.io_ns + f.log.io_ns + pager_ns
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
	f.file = os.open_file(path, 'rb+') or { return sqlstate_58030('unable to open ${path}: ${err}') }
	f.file.set_unbuffered()
	f.file_identity = open_file_identity(f.file)
}

// reset_btree prepares btree for a statement that uses file_pager. It does not
// change undo, because the undo log is for all of the transaction.
fn (mut f Storage) reset_btree(page_size int) {
	f.btree.pager = f.file_pager
	f.btree.page_size = page_size
	f.btree.forget_written()
}

// open reads the header and prepares the B-tree for an operation. Call it after
// open_file, and after vsql locks the file. exclusive must be true only if the
// file has an exclusive lock.
fn (mut f Storage) open(catalog_name string, exclusive bool) ! {
	fault_point('read_header')!
	start := time.sys_mono_now()
	mut header := read_header(mut f.file)!
	f.io_ns += io_ns_since(start)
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
	//
	// Without a log (such as before the first change, or after a checkpoint),
	// the header shows the same thing (see pager_header).
	wal := f.log.position(header.page_size)
	header_bytes := if wal == none { header.bytes() } else { []u8{} }
	same_log := if wal == none {
		f.pager_wal == none && f.pager_header.len > 0 && f.pager_header == header_bytes
	} else {
		f.pager_wal == wal
	}
	if f.file_pager != unsafe { nil } && same_log && f.file_pager.page_size == header.page_size {
		f.file_pager.root_page = header.root_page
	} else {
		// The count of the pages that were read, and the time of the reads, go
		// on (see StepWork and io_wait_ns).
		pages_read := if f.file_pager != unsafe { nil } { f.file_pager.pages_read } else { 0 }
		io_ns := if f.file_pager != unsafe { nil } { f.file_pager.io_ns } else { 0 }
		f.file_pager = new_file_pager(mut f.file, header.page_size, header.root_page,
			f.cache_size)!
		f.file_pager.pages_read = pages_read
		f.file_pager.io_ns = io_ns
	}
	f.file_pager.free = header.free_page
	f.pager_wal = wal
	f.pager_header = header_bytes
	f.reset_btree(header.page_size)

	if exclusive && f.other_transaction_ids(header).len > 0 {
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
		f.header = header
		return
	}
	f.header = header

	f.load_schema(catalog_name)!
}

// load_schema reads the tables, schemas and indexes that the current
// transaction can see from the file.
fn (mut f Storage) load_schema(catalog_name string) ! {
	f.schema_loads++
	// vsql must read the schema in an isolation block. The block can be part of
	// an active transaction, or not.
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.save_schema()
	// The types of the columns of a table need the collations.
	f.collations = map[string]CollationObject{}
	mut iter := f.btree.new_range_iterator('O'.bytes(), 'P'.bytes())
	for {
		object := iter.next() or { break }
		if f.is_visible(object.tid, object.xid) {
			collation := new_collation_from_bytes(object.value, object.tid)!
			f.collations[collation.name.storage_id()] = collation
		}
	}
	if err := iter.err {
		return err
	}

	// The domains are read first, because a table definition can use one.
	f.domains = map[string]Domain{}
	iter = f.btree.new_range_iterator('D'.bytes(), 'E'.bytes())
	for {
		object := iter.next() or { break }
		if f.is_visible(object.tid, object.xid) {
			domain := new_domain_from_bytes(object.value, object.tid)!
			f.domains[domain.name.storage_id()] = domain
		}
	}
	if err := iter.err {
		return err
	}

	// A table definition and a cast can also use a distinct type.
	f.distinct_types = map[string]DistinctType{}
	iter = f.btree.new_range_iterator('M'.bytes(), 'N'.bytes())
	for {
		object := iter.next() or { break }
		if f.is_visible(object.tid, object.xid) {
			typ := new_distinct_type_from_bytes(object.value, object.tid)!
			f.distinct_types[typ.name.storage_id()] = typ
		}
	}
	if err := iter.err {
		return err
	}

	f.casts = map[string]UserDefinedCast{}
	iter = f.btree.new_range_iterator('Y'.bytes(), 'Z'.bytes())
	for {
		object := iter.next() or { break }
		if f.is_visible(object.tid, object.xid) {
			cast := f.new_user_defined_cast_from_bytes(object.value, object.tid,
				catalog_name)!
			f.casts[cast_key(cast.source, cast.target)] = cast
		}
	}
	if err := iter.err {
		return err
	}

	f.tables = map[string]Table{}
	iter = f.btree.new_range_iterator('T'.bytes(), 'U'.bytes())
	for {
		object := iter.next() or { break }
		if f.is_visible(object.tid, object.xid) {
			table := f.resolve_column_types(new_table_from_bytes(object.key, object.value,
				object.tid, catalog_name)!)!
			f.tables[table.name.storage_id()] = table
		}
	}
	if err := iter.err {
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
	if err := iter.err {
		return err
	}

	// The views and indexes are read when a statement needs them (see
	// LazySchema).
	f.lazy = &LazySchema{}
}

// parse_definition parses the definition of a schema object (such as a table).
// The file has the definition as SQL. See "Schema Objects" in the "File Format"
// docs.
fn parse_definition(data []u8) !Stmt {
	text := data.bytestr()

	return parse_tokens(tokenize(text)!, text)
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

	// Possibly only a dead REPEATABLE READ transaction needed the versions that
	// vsql kept for it.
	f.remove_retained_versions(header.active_transaction_ids)!

	// The dead transactions possibly created or dropped tables, so each
	// connection must load the schema again.
	header.schema_version++
}

// is_schema_snapshot_old is true if a different transaction changed the schema
// after the snapshot of a REPEATABLE READ transaction (see schema_changed).
fn (f &Storage) is_schema_snapshot_old() bool {
	return f.snapshot_isolation
		&& f.header.schema_version != f.transaction_snapshot.schema_version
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
		if f.is_schema_snapshot_old() {
			return sqlstate_40001('avoiding concurrent change to the schema')
		}
		f.transaction_snapshot.schema_version = f.header.schema_version + 1
	}

	// vsql does not read the header again. A write to a file has an exclusive
	// lock, so the header in memory is current.
	f.header.schema_version++
}

// close_files closes the database file and the log, when the connection
// closes, or when a different file replaces the file.
fn (mut f Storage) close_files() {
	f.file.close()
	f.log.file.close()
	f.pager_wal = none
	f.pager_header = []u8{}
}

// table returns the definition of a table that the caller already found (such
// as with Connection.resolve_table_identifier). A Table has pointers (in the
// search condition of a CHECK constraint). Thus, without this function, V
// needs an "or" block that vsql never uses.
fn (f Storage) table(storage_id string) Table {
	// With "or", vsql makes an empty Table only when there is no table, not
	// for each lookup.
	return f.tables[storage_id] or { Table{} }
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
fn (f &Storage) references(storage_id string, referenced_id string) bool {
	foreign_keys := (f.tables[storage_id] or { return false }).foreign_keys
	for key in foreign_keys {
		if key.referenced_table.storage_id() == referenced_id {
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

fn (mut f Storage) create_table(definition Table) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.check_concurrent_referenced_tables(definition, [])!
	f.check_concurrent_domains(definition)!
	f.check_concurrent_name(`T`, definition.name)!
	f.check_concurrent_name(`W`, definition.name)!

	f.header.table_id++
	table := Table{
		...f.resolve_column_types(definition)!
		tid: f.transaction_id
		id:  f.header.table_id
	}

	f.use_data_types(table)
	f.use_character_sets(table.bytes().bytestr())!
	obj := new_page_object(table_object_key(table.id), f.transaction_id, 0, table.bytes())
	f.btree.add(obj)!

	if column := table.identity_column() {
		f.add_identity(table.id, (column.identity or { &IdentityColumn{} }).sequence)!
	}

	f.save_schema()
	f.tables[table.name.storage_id()] = table
	f.schema_changed()!

	// The fault makes a table like a table from before indexes. It does not
	// have the indexes of its constraints until vsql needs them.
	if !fault_reached('constraint_index') {
		f.build_constraint_indexes(Table{}, table)!
	}
}

// schema_index_names are the names of the indexes in the schema of the table.
fn (f Storage) schema_index_names(table_name Identifier) ![]string {
	mut names := []string{}
	for _, index in f.all_indexes()! {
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
	for _, table in f.tables {
		if table.name.schema_name == table_name.schema_name
			&& table.name.storage_id() != table_name.storage_id() {
			names << table.constraint_names()
		}
	}
	for _, domain in f.domains {
		if domain.name.schema_name == table_name.schema_name {
			names << domain.constraint_names().map(it.entity_name)
		}
	}

	return names
}

// update_table replaces the definition of a table with a new version that has
// the same id (such as from an ALTER TABLE).
fn (mut f Storage) update_table(definition Table) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	old := f.table(definition.name.storage_id())
	f.check_concurrent_rows(definition)!
	f.check_concurrent_referenced_tables(definition, old.foreign_keys)!
	f.check_concurrent_domains(definition)!

	table := Table{
		...f.resolve_column_types(definition)!
		tid: f.transaction_id
	}
	f.use_data_types(table)
	f.use_character_sets(table.bytes().bytestr())!
	f.btree.update(new_page_object(table_object_key(table.id), f.transaction_id, 0,
		table.bytes()))!
	f.move_object_properties(table_object_key(table.id), old.tid)!

	f.save_schema()
	f.tables[table.name.storage_id()] = table
	f.schema_changed()!
	f.build_constraint_indexes(old, table)!
}

// create_schema creates a schema. character_set is its default character set,
// as Type.character_set has it (an empty name is UTF8).
fn (mut f Storage) create_schema(schema_name string, character_set string, is_temporary bool) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := 'S${schema_name}'.bytes()
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on schema ${schema_name}')
	}

	schema := Schema{
		tid:           f.transaction_id
		name:          schema_name
		character_set: character_set
		is_temporary:  is_temporary
	}
	if character_set != '' {
		f.use_schema_character_set()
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
	key := 'Q${sequence.name.storage_id()}'.bytes()
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on sequence ${sequence.name}')
	}

	// The definition of the sequence.
	obj1 := new_page_object(key, f.transaction_id, 0, sequence.definition_bytes())
	f.btree.add(obj1)!

	// The value of the sequence is a different object, so NEXT VALUE FOR can
	// change it outside of the transaction isolation (see
	// sequence_next_value). This transaction creates it, so a ROLLBACK
	// removes it.
	obj2 := new_page_object('V${sequence.name.storage_id()}'.bytes(), f.transaction_id, 0,
		sequence.value_bytes())
	f.btree.add(obj2)!
	// Thus, publish_temporary_names finds the change. The Schema Version does not
	// change, because no other connection keeps the sequences.
	f.schema_loads++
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

fn (mut f Storage) create_domain(domain Domain) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// A domain that a different active transaction created or dropped is not
	// visible (see check_concurrent_name).
	key := 'D${domain.name.storage_id()}'.bytes()
	f.check_concurrent_type_name(domain.name)!

	// An older version of vsql cannot read a table that uses a domain.
	if f.header.read_version < domains_file_format_version {
		f.header.read_version = domains_file_format_version
	}
	if f.header.write_version < domains_file_format_version {
		f.header.write_version = domains_file_format_version
	}

	f.save_schema()
	f.btree.add(new_page_object(key, f.transaction_id, 0, domain.bytes()))!
	f.domains[domain.name.storage_id()] = Domain{
		...domain
		tid: f.transaction_id
	}
	f.schema_changed()!
}

// update_domain replaces the definition of a domain with a new version that has
// the same name (see AlterDomainStatement).
fn (mut f Storage) update_domain(domain Domain) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// The key also finds a domain that a different active transaction changed.
	key := 'D${domain.name.storage_id()}'.bytes()
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on domain ${domain.name}')
	}
	f.check_concurrent_domain_uses(domain)!

	f.save_schema()
	f.btree.update(new_page_object(key, f.transaction_id, 0, domain.bytes()))!
	f.domains[domain.name.storage_id()] = Domain{
		...domain
		tid: f.transaction_id
	}
	f.schema_changed()!
}

fn (mut f Storage) delete_domain(domain Domain) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.check_concurrent_domain_uses(domain)!

	f.save_schema()
	f.btree.expire('D${domain.name.storage_id()}'.bytes(), domain.tid, f.transaction_id)!
	f.domains.delete(domain.name.storage_id())
	f.schema_changed()!
}

// check_concurrent_type_name is check_concurrent_name for a domain or a distinct
// type, which cannot have the same name (see check_type_name).
fn (mut f Storage) check_concurrent_type_name(name Identifier) ! {
	f.check_concurrent_name(`D`, name)!
	f.check_concurrent_name(`M`, name)!
}

fn (mut f Storage) create_distinct_type(typ DistinctType) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// A type that a different active transaction created or dropped is not
	// visible (see check_concurrent_name).
	f.check_concurrent_type_name(typ.name)!

	if f.header.read_version < distinct_types_file_format_version {
		f.header.read_version = distinct_types_file_format_version
	}
	if f.header.write_version < distinct_types_file_format_version {
		f.header.write_version = distinct_types_file_format_version
	}

	f.save_schema()
	f.btree.add(new_page_object(named_object_key(`M`, typ.name), f.transaction_id, 0,
		typ.bytes()))!
	f.distinct_types[typ.name.storage_id()] = DistinctType{
		...typ
		tid: f.transaction_id
	}
	f.schema_changed()!
}

fn (mut f Storage) delete_distinct_type(typ DistinctType) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.save_schema()
	f.btree.expire(named_object_key(`M`, typ.name), typ.tid, f.transaction_id)!
	f.distinct_types.delete(typ.name.storage_id())
	f.schema_changed()!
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
	f.sequence_values['${value_object.key.bytestr()}:${value_object.tid}'] = PageObject{
		...value_object
		value: new_value
	}

	return next_sequence.current_value
}

// sequence_value_object returns the current version of the value of a
// sequence (see current_object).
fn (mut f Storage) sequence_value_object(storage_id string) !PageObject {
	return f.current_object('V${storage_id}'.bytes(), 'value for sequence ${storage_id}')
}

// is_sequence_dropped is true if a REPEATABLE READ transaction continues to see a
// sequence that a different transaction dropped. create_sequence then returns a
// SQLSTATE 40001, because the name is not a duplicate.
fn (mut f Storage) is_sequence_dropped(name Identifier) !bool {
	key := sequence_object_key(name)
	value_key := 'V${name.storage_id()}'.bytes()

	return f.snapshot_isolation && f.read_visible_objects(key, key)!.len > 0
		&& f.read_current_objects(value_key, value_key)!.len == 0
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
	definition_key := sequence_object_key(new_sequence.name)

	new_obj := new_page_object(definition_key, f.transaction_id, 0, new_sequence.definition_bytes())
	f.btree.update(new_obj)!
	f.move_object_properties(definition_key, old_sequence.tid)!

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
	f.sequence_values['${value_object.key.bytestr()}:${value_object.tid}'] = PageObject{
		...value_object
		value: new_value
	}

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
	for index in f.table_indexes(table_id)! {
		f.delete_index(index)!
	}
	f.btree.expire(table_object_key(table_id), tid, f.transaction_id)!
	if _ := f.table(table_name).identity_column() {
		f.delete_identity(table_id)!
	}
	f.delete_statistics(table_id)!
	f.expire_object_properties(table_object_key(table_id), tid)!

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

	f.btree.expire(schema_object_key(schema_name), tid, f.transaction_id)!
	f.expire_object_properties(schema_object_key(schema_name), tid)!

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
	f.btree.expire(sequence_object_key(name), tid, f.transaction_id)!
	f.expire_object_properties(sequence_object_key(name), tid)!
	f.btree.expire(value_obj.key, value_obj.tid, f.transaction_id)!
	f.schema_loads++
}

// cast_key is the key of the definition of a user-defined cast in the B-tree.
// The casts have their own range (Y), after the views (W).
fn cast_key(source Type, target Type) string {
	return 'Y${source} AS ${target}'
}

fn (mut f Storage) create_user_defined_cast(cast UserDefinedCast) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// A cast that a different active transaction created or dropped is not
	// visible (see has_concurrent_objects).
	name := cast_key(cast.source, cast.target)
	key := name.bytes()
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on cast ${cast.source} AS ${cast.target}')
	}

	// An older version of vsql would ignore the cast, so it must not change
	// this file.
	if f.header.write_version < casts_file_format_version {
		f.header.write_version = casts_file_format_version
	}

	f.save_schema()
	f.btree.add(new_page_object(key, f.transaction_id, 0, cast.definition_bytes()))!
	f.casts[name] = UserDefinedCast{
		...cast
		tid: f.transaction_id
	}
	f.schema_changed()!
}

fn (mut f Storage) delete_user_defined_cast(cast UserDefinedCast) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.save_schema()
	name := cast_key(cast.source, cast.target)
	f.btree.expire(name.bytes(), cast.tid, f.transaction_id)!
	f.casts.delete(name)
	f.schema_changed()!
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
	obj := new_page_object(r.object_key(t)!, f.transaction_id, 0, stored.bytes(t)!)
	f.btree.add(obj)!
	f.add_index_entries(t, r)!
}

// assign_row_id gives the next row ID to a new row in a table without a
// PRIMARY KEY. A write has an exclusive lock on the file, so the header in
// memory is current. The commit writes the new value to the file.
fn (mut f Storage) assign_row_id(mut r Row, t Table) {
	if t.key_columns().len > 0 || r.id.len > 0 {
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
	f.btree.update(new_page_object(new.object_key(t)!, f.transaction_id, 0, stored.bytes(t)!))!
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
	old := old_keys.map(it.str())
	for key in definition.foreign_keys {
		referenced := f.tables[key.referenced_table.storage_id()] or { continue }
		if key.str() !in old {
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

		referencing := new_table_from_bytes(object.key, object.value, object.tid, t.name.catalog_name)!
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

// check_concurrent_domains returns a SQLSTATE 40001 if a different active
// transaction changed or dropped the domain of a column of definition. That
// change is not visible. Thus, without this error, the table does not get it.
// Call it only in an isolation block.
fn (mut f Storage) check_concurrent_domains(definition Table) ! {
	for column in definition.columns {
		if column.domain_name.entity_name == '' {
			continue
		}
		key := named_object_key(`D`, column.domain_name)
		if f.has_concurrent_objects(key, key)! {
			return sqlstate_40001('avoiding concurrent write on domain ${column.domain_name}')
		}
	}
}

// check_concurrent_domain_uses is the opposite of check_concurrent_domains. It
// returns a SQLSTATE 40001 if a different active transaction created, changed or
// dropped a table with a column that uses the domain. Call it only in an
// isolation block.
fn (mut f Storage) check_concurrent_domain_uses(domain Domain) ! {
	// Only a different transaction can write a concurrent object. If there is
	// no such transaction, do not read the objects.
	if !f.may_have_concurrent_writes() {
		return
	}

	id := domain.name.storage_id()
	mut iter := f.btree.new_range_iterator('T'.bytes(), 'U'.bytes())
	for {
		object := iter.next() or { break }
		if !f.is_concurrent_write(object) {
			continue
		}

		table := new_table_from_bytes(object.key, object.value, object.tid, domain.name.catalog_name)!
		if table.columns.any(it.uses_domain(id)) {
			return sqlstate_40001('avoiding concurrent write on table ${table.name}, which uses domain ${domain.name}')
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

	if kind !in [`T`, `W`, `N`] {
		key := named_object_key(kind, name)
		if f.has_concurrent_objects(key, key)! {
			return sqlstate_40001('avoiding concurrent write on ${name}')
		}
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
	return f.read_rows_needed(table_name, [], false)
}

// read_rows_needed is read_rows, but if needed is not empty, it reads only the
// columns that needed has (see new_row_from_bytes_needed). If reverse is true,
// the rows are in the reverse order of the PRIMARY KEY.
fn (mut f Storage) read_rows_needed(table_name Identifier, needed []bool, reverse bool) ![]Row {
	mut scanner := f.scan_rows(table_name, needed, reverse)!
	defer {
		scanner.finish()
	}

	return scanner.next_rows(max_int)
}

// count_rows is the number of visible rows of a table, the same rows that
// read_rows_needed reads. vsql does not decode the rows or make a row for
// each. It also does not copy the pages (see Btree.new_peek_iterator), because
// it does not change the B-tree.
fn (mut f Storage) count_rows(table_name Identifier) !int {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}
	table := f.table(table_name.storage_id())

	mut iter := f.btree.new_peek_iterator(row_key_prefix(table.id), row_key_prefix(table.id + 1))
	mut count := 0
	for {
		object := iter.next() or { break }
		f.rows_read++
		if f.is_visible(object.tid, object.xid) {
			count++
		}
	}
	if err := iter.err {
		return err
	}

	return count
}

// RowScanner reads the visible rows of a table, some rows at a time (see
// Plan.execute). Thus they do not all need to be in memory at the same time. It
// is in an isolation block until vsql calls finish.
struct RowScanner {
	table Table
	ids   []string
	// needed tells if vsql reads each column. If it is empty, vsql reads all of
	// them (see new_row_from_bytes_needed).
	needed []bool
mut:
	// unloaded tells if vsql keeps a large value of each column as a reference,
	// because the query uses only its NULL flag (see unloaded_columns).
	unloaded []bool
	storage  &Storage
	iter     PageIterator
}

// scan_rows starts a RowScanner for the rows of a table. If reverse is true, the
// rows are in the reverse order of the PRIMARY KEY.
fn (mut f Storage) scan_rows(table_name Identifier, needed []bool, reverse bool) !RowScanner {
	f.isolation_start()!
	table := f.table(table_name.storage_id())

	return RowScanner{
		table:   table
		ids:     table.column_ids()
		needed:  needed
		storage: unsafe { &f }
		iter:    f.btree.new_scan_iterator(row_key_prefix(table.id), row_key_prefix(table.id + 1),
			reverse)
	}
}

// next_rows returns a maximum of limit more rows, or none after the last
// row.
fn (mut s RowScanner) next_rows(limit int) ![]Row {
	mut rows := []Row{}
	for rows.len < limit {
		object := s.iter.next() or { break }
		s.storage.rows_read++
		if s.storage.is_visible(object.tid, object.xid) {
			mut row := new_row_from_bytes_needed(s.table, s.ids, s.needed, object.value,
				object.tid)
			rows << s.storage.resolve_row_unloaded(mut row, s.unloaded)!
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
	return f.read_objects_with(mut f.btree.new_range_iterator(start, end))
}

// read_objects_with is read_objects with an iterator. With a peek iterator
// (see Btree.new_peek_iterator), the key and value of each object are part of
// a page that the B-tree can change. Btree.expire can change it, because it
// changes only the xid of an object, so the other objects do not move.
fn (mut f Storage) read_objects_with(mut iter PageIterator) ![]PageObject {
	mut objs := []PageObject{}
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
		if f.isolation_error == none {
			f.isolation_error = err
		}
	}
}

// take_isolation_error returns (and clears) the error from end_isolation, if
// there is one.
fn (mut f Storage) take_isolation_error() ! {
	if err := f.isolation_error {
		f.isolation_error = none
		return err
	}
}

// isolation_end ends an isolation block that isolation_start started. The
// implicit transaction ends with the outermost block (see isolation_depth). A
// block in an active transaction does not end the transaction.
fn (mut f Storage) isolation_end() ! {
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
	f.btree.forget_written()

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
	f.remove_expired(f.transaction_leaf_pages()!, false)!

	f.save_transaction_pages()
	if f.transaction_pages.len > 0 {
		f.transaction_pages = map[int]bool{}
	}

	f.header.active_transaction_ids.remove(f.transaction_id)
}
