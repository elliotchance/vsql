// mvcc.v contains the multiversion concurrency control (MVCC) of transactions:
// the IDs of the active transactions, and which versions of an object each
// transaction can see.

module vsql

// TransactionIDs are the IDs of the active transactions. The header of the
// file has the 256 slots (see Header.active_transaction_ids).
struct TransactionIDs {
mut:
	// tids has 256 slots (2 KB) for the IDs of the active transactions. An empty
	// slot is 0.
	tids [256]u64
	// end is one more than the last slot that has an ID, so a search examines
	// only the slots before it (usually there is only one). The file does not
	// have end (see update_end).
	end int
}

// update_end sets end after a change to tids that did not use add or
// remove.
fn (mut t TransactionIDs) update_end() {
	t.end = 256
	for t.end > 0 && t.tids[t.end - 1] == 0 {
		t.end--
	}
}

fn (mut t TransactionIDs) add(transaction_id u64) ! {
	for i in 0 .. 256 {
		if t.tids[i] == 0 {
			t.tids[i] = transaction_id
			if i >= t.end {
				t.end = i + 1
			}
			return
		}
	}

	return sqlstate_0b000('max concurrent transactions reached')
}

fn (mut t TransactionIDs) remove(transaction_id u64) {
	for i in 0 .. t.end {
		if t.tids[i] == transaction_id {
			t.tids[i] = 0
			t.update_end()
			return
		}
	}
}

// has_other returns true if a transaction other than transaction_id is active.
// vsql calls it for each row that it writes. Thus it does not copy t (it is
// 2 KB), and it examines only the slots before end.
fn (t &TransactionIDs) has_other(transaction_id u64) bool {
	for i in 0 .. t.end {
		if t.tids[i] != 0 && t.tids[i] != transaction_id {
			return true
		}
	}

	return false
}

fn (t &TransactionIDs) exists(transaction_id u64) bool {
	for i in 0 .. t.end {
		if t.tids[i] == transaction_id {
			return true
		}
	}

	return false
}

// object_is_visible is true if a statement of the transaction current_tid can
// see an object. active_tids are the transactions that are active now. READ
// COMMITTED and SERIALIZABLE use it. A REPEATABLE READ transaction uses its
// TransactionSnapshot (see Storage.is_visible).
fn object_is_visible(object_tid u64, object_xid u64, current_tid u64, active_tids &TransactionIDs) bool {
	// A different transaction that is still active created the object.
	if active_tids.exists(object_tid) && object_tid != current_tid {
		return false
	}

	// This transaction, or a transaction that committed, expired the object.
	if object_xid != 0 && (!active_tids.exists(object_xid) || object_xid == current_tid) {
		return false
	}

	return true
}

// snapshot_file_format_version is the Write Version that the first REPEATABLE
// READ transaction sets in the file. An older version of vsql removes versions
// of rows that the snapshot of the transaction still needs. See
// "Compatibility" in the "File Format" docs.
const snapshot_file_format_version = u16(3)

// A TransactionSnapshot is the data that a REPEATABLE READ transaction can see:
// the changes of the transactions that committed before it started, and its
// own changes. This is snapshot isolation. The snapshot is in memory, because
// vsql reads the header again for each statement (see take_snapshot).
//
// The snapshot prevents dirty reads, non-repeatable reads and phantoms (as the
// standard describes them, for rows that a transaction reads again). But it is
// not serializable: each of two transactions can read rows that the other
// transaction changes (write skew). This is permitted, because REPEATABLE READ
// permits phantoms. SERIALIZABLE uses the isolation lock (see isolation.v).
//
// ISO/IEC 9075-2:2023, 4.43.4, Isolation levels of SQL-transactions
struct TransactionSnapshot {
	// xmax is the ID of the transaction. A transaction with a higher ID started
	// after it.
	xmax u64
	// active are the other transactions that were active when this transaction
	// started.
	active []u64
	// xmin is the lowest ID of active, or xmax if active is empty. Each
	// transaction with a lower ID ended before this transaction started.
	xmin u64
	// start_schema_version is the Schema Version when the transaction started.
	// schema_version is the Schema Version after the last change that the
	// transaction made to the schema. See Storage.end_snapshot and
	// Storage.schema_changed.
	start_schema_version int
mut:
	schema_version int
}

fn new_transaction_snapshot(xmax u64, active []u64, schema_version int) TransactionSnapshot {
	mut xmin := xmax
	for tid in active {
		if tid < xmin {
			xmin = tid
		}
	}

	return TransactionSnapshot{
		xmax:                 xmax
		active:               active
		xmin:                 xmin
		start_schema_version: schema_version
		schema_version:       schema_version
	}
}

// new_transaction_snapshot_from_bytes reads the value of a Snapshot Object (see
// TransactionSnapshot.bytes).
fn new_transaction_snapshot_from_bytes(data []u8) TransactionSnapshot {
	mut b := new_bytes(data)
	xmax := b.read_u64()
	mut active := []u64{}
	for b.has_more() {
		active << b.read_u64()
	}

	return new_transaction_snapshot(xmax, active, 0)
}

// bytes is the value of the Snapshot Object of a transaction (see
// take_snapshot): xmax, and then each ID of active.
fn (s TransactionSnapshot) bytes() []u8 {
	mut b := new_empty_bytes()
	b.write_u64(s.xmax)
	for tid in s.active {
		b.write_u64(tid)
	}

	return b.bytes()
}

// is_committed is true if the transaction tid committed before the snapshot
// started. It is also true for a transaction that rolled back before then, but
// that transaction has no objects in the file.
fn (s &TransactionSnapshot) is_committed(tid u64) bool {
	return tid < s.xmin || (tid < s.xmax && tid !in s.active)
}

// is_visible is true if the transaction current_tid can see an object in this
// snapshot. It is object_is_visible for REPEATABLE READ.
fn (s &TransactionSnapshot) is_visible(object_tid u64, object_xid u64, current_tid u64) bool {
	if object_tid != current_tid && !s.is_committed(object_tid) {
		return false
	}

	return object_xid == 0 || (object_xid != current_tid && !s.is_committed(object_xid))
}

// is_visible is true if the current transaction can see an object.
fn (f &Storage) is_visible(object_tid u64, object_xid u64) bool {
	if f.snapshot_isolation {
		return f.transaction_snapshot.is_visible(object_tid, object_xid, f.transaction_id)
	}

	return object_is_visible(object_tid, object_xid, f.transaction_id, f.header.active_transaction_ids)
}

// snapshot_key is the key of the Snapshot Object of a transaction (see
// take_snapshot).
fn snapshot_key(tid u64) []u8 {
	mut key := new_empty_bytes()
	key.write_u8(`P`)
	key.write_u64(tid)

	return key.bytes()
}

// retained_key is the key of the Retained Version Object for a version of key
// that the transaction xid expired (see remove_expired).
fn retained_key(xid u64, key []u8) []u8 {
	mut buf := new_empty_bytes()
	buf.write_u8(`G`)
	buf.write_u64(xid)
	buf.write_u8s(key)

	return buf.bytes()
}

// take_snapshot starts the snapshot of a REPEATABLE READ transaction. Call it
// when the transaction starts, after it gets its transaction ID (while the
// file has an exclusive lock).
//
// Other transactions can commit while this transaction is active. COMMIT
// removes the versions of rows that its transaction expired, but the snapshot
// can still need them. Thus vsql writes the snapshot to the file as a Snapshot
// Object, and each COMMIT examines it (see remove_expired). The transaction
// creates the Snapshot Object, so recover removes it if the process stops.
// end_snapshot also removes it.
fn (mut f Storage) take_snapshot() ! {
	// The snapshot outlives the statement, but what adding its object makes is
	// freed with the statement (the pager keeps its own copy of the pages, see
	// Pager.store_page). The list of active transactions that it replaces is
	// freed, because -autofree does not free a field that is replaced.
	others := f.other_transaction_ids(f.header)
	$if autofree {
		unsafe { f.transaction_snapshot.active.free() }
	}
	// new_transaction_snapshot keeps its own copy of others (with -autofree).
	f.transaction_snapshot = new_transaction_snapshot(f.transaction_id, others, f.header.schema_version)
	f.snapshot_isolation = true

	// vsql never decreases the Write Version.
	if f.header.write_version < snapshot_file_format_version {
		f.header.write_version = snapshot_file_format_version
	}

	f.btree.add(new_page_object(snapshot_key(f.transaction_id), f.transaction_id, 0,
		f.transaction_snapshot.bytes()))!
}

// end_snapshot ends the snapshot of a REPEATABLE READ transaction. Call it when
// the transaction commits or rolls back. It removes the Snapshot Object, and
// the versions of rows that vsql kept only for this snapshot. It returns true
// if vsql must load the schema again, because it loaded the schema of the
// snapshot.
fn (mut f Storage) end_snapshot() !bool {
	if !f.snapshot_isolation {
		return false
	}

	f.delete_object(snapshot_key(f.transaction_id), f.transaction_id)!
	f.snapshot_isolation = false
	f.remove_retained_versions(f.header.active_transaction_ids)!

	return f.header.schema_version != f.transaction_snapshot.start_schema_version
}

// published_snapshots are the snapshots of the active REPEATABLE READ
// transactions, but not the snapshot of exclude.
fn (mut f Storage) published_snapshots(active &TransactionIDs, exclude u64) ![]TransactionSnapshot {
	mut snapshots := []TransactionSnapshot{}

	// Only a different active transaction can have a snapshot. If there is no
	// such transaction, do not read the Snapshot Objects.
	if !active.has_other(exclude) {
		return snapshots
	}

	for object in f.raw_objects('P'.bytes(), 'Q'.bytes())! {
		mut key := new_bytes(object.key[1..])
		owner := key.read_u64()
		if owner != exclude && active.exists(owner) {
			snapshots << new_transaction_snapshot_from_bytes(object.value)
		}
	}

	return snapshots
}

// raw_objects are all of the objects from start to end (inclusive), visible or
// not.
fn (mut f Storage) raw_objects(start []u8, end []u8) ![]PageObject {
	mut objects := []PageObject{}
	mut iter := f.btree.new_range_iterator(start, end)
	for {
		object := iter.next() or { break }
		objects << PageObject{
			...object
			key:   object.key.clone()
			value: object.value.clone()
		}
	}
	if err := iter.err {
		return err
	}

	return objects
}

// remove_expired removes the objects in page_numbers that the committing
// transaction expired. It removes them immediately (not later), so a
// different transaction can change the row again. A key can have only two
// versions (see Page.add).
//
// But an active REPEATABLE READ transaction can still need an object. This
// occurs if the transaction that created the object committed before the
// snapshot started. (The committing transaction did not commit before then.)
// vsql keeps these objects, with a Retained Version Object, until no snapshot
// needs them (see remove_retained_versions). Until then, a different
// transaction cannot change the row (it gets a 40001 error), because the key
// already has two versions.
//
// If check_schema is true, it returns true if the transaction created or
// expired an object of the schema.
fn (mut f Storage) remove_expired(page_numbers []int, check_schema bool) !bool {
	// There are no pages, so do not read the snapshots.
	if page_numbers.len == 0 {
		return false
	}

	snapshots := f.published_snapshots(f.header.active_transaction_ids, f.transaction_id)!
	mut blob_refs := []PageObject{}
	mut retained := []PageObject{}
	// The objects have their own copies of the key and value, which -autofree
	// does not free.
	defer {
		free_object_copies(blob_refs)
		free_object_copies(retained)
	}
	mut schema_changed := false
	// shrunk has a key from each page that is now empty, or less than a quarter
	// full. vsql uses the key to find the page again, and then removes the page
	// from the B-tree, or merges it with a different page (see store_leaf).
	mut shrunk := map[int][]u8{}
	for page_number in page_numbers {
		// vsql changes a page and writes it again only if it has an object to
		// remove. peek_page lets fetch_page give the same page without a copy
		// (see Pager), so the objects in expired are part of the page that
		// changes.
		page_in_place := f.btree.pager.peek_page(page_number)!
		if !f.commit_locked && page_in_place.has_object_of(f.transaction_id) {
			f.lock_commit()!
		}
		schema_changed = schema_changed
			|| (check_schema && page_in_place.has_schema_object_of(f.transaction_id))

		expired := page_in_place.expired_objects(f.transaction_id)
		if expired.len == 0 {
			continue
		}

		// A delete moves only the objects after it, so delete the last object
		// first. Then each object in expired is still in place when vsql reads
		// it. Copy the key for shrunk before the deletes. Page.delete needs a
		// copy of the key too. It moves the next object over the key, and then
		// it compares the next object with the key (see free_path).
		first_key := expired[0].key.clone()
		mut page := f.btree.pager.fetch_page(page_number)!
		for i := expired.len - 1; i >= 0; i-- {
			// A reference, because a copy of the element is a deep copy that
			// nothing frees.
			obj := unsafe { &expired[i] }
			if obj.tid != f.transaction_id && snapshots.any(it.is_committed(obj.tid)) {
				retained << PageObject{
					...*obj
					key:   obj.key.clone()
					value: []u8{}
				}
				continue
			}

			if obj.is_blob_ref {
				blob_refs << PageObject{
					...*obj
					key:   obj.key.clone()
					value: obj.value.clone()
				}
			}
			// A local, because -autofree does not free a call result that is
			// an argument.
			key := obj.key.clone()
			page.delete(key, obj.tid)
			$if autofree {
				unsafe { key.free() }
			}
		}

		f.btree.pager.store_page(page_number, page)!
		if page.used < f.btree.page_size / 4 {
			shrunk[page_number] = first_key
		}
		// The objects are slices of page_in_place, so only the list is freed.
		// -autofree does not free the list, because it cannot see that
		// expired_objects makes a new list
		// (https://github.com/vlang/v/issues/35119).
		$if autofree {
			unsafe { expired.free() }
		}
	}

	// vsql removes or merges pages only after it reads all of the pages,
	// because a remove or a merge changes their parents and other pages.
	for page_number, key in shrunk {
		path := f.btree.search_path(key)!
		if path.last() == page_number {
			f.btree.store_leaf(path, f.btree.pager.read_page(page_number)!)!
		}
	}

	for obj in blob_refs {
		f.btree.remove_blob(obj)!
	}

	// vsql adds the objects only after it reads all of the pages. A new object
	// can cause a page to become two pages. That can move objects that vsql did
	// not remove yet to a page that is not in page_numbers.
	for obj in retained {
		mut value := new_empty_bytes()
		value.write_u64(obj.tid)
		f.btree.add(new_page_object(retained_key(f.transaction_id, obj.key), f.transaction_id,
			0, value.bytes()))!
	}

	return schema_changed
}

// remove_retained_versions removes the objects that remove_expired kept, when
// no active snapshot needs them now. A snapshot needs an object only if the
// transaction that created it committed before the snapshot started, and the
// transaction that expired it did not.
fn (mut f Storage) remove_retained_versions(active &TransactionIDs) ! {
	snapshots := f.published_snapshots(active, 0)!
	for object in f.raw_objects('G'.bytes(), 'H'.bytes())! {
		mut key := new_bytes(object.key[1..])
		xid := key.read_u64()
		mut value := new_bytes(object.value)
		tid := value.read_u64()
		if !snapshots.any(it.is_committed(tid) && !it.is_committed(xid)) {
			f.delete_object(object.key[9..], tid)!
			f.delete_object(object.key, object.tid)!
		}
	}
}

// delete_object removes the object with key that the transaction tid created,
// and its blob objects. If the object does not exist, it does nothing.
fn (mut f Storage) delete_object(key []u8, tid u64) ! {
	path := f.btree.search_path(key)!
	page_number := path.last()
	mut page := f.btree.pager.fetch_page(page_number)!
	obj := page.get(key, tid)
	if obj.key.len == 0 {
		return
	}

	page.delete(key, tid)
	f.btree.store_leaf(path, page)!
	if obj.is_blob_ref {
		f.btree.remove_blob(obj)!
	}
}
