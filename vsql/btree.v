// btree.v contains the B-tree that keeps all of the data in pages, in a file
// (or in memory). The B-tree adds pages when it needs them, and it removes
// pages when it gets smaller (see store_leaf).
//
// All objects (tables, rows and others) are in one tree. A key alone is not
// unique, but the key and the tid (the ID of the transaction that created the
// object) together are unique.
//
// Two important rules:
//
// 1. If an object is larger than half a page, the B-tree moves it to blob
//    storage (see add). It splits the bytes of the object into blob objects
//    (key prefix "B") and an optional fragment object (key prefix "F"). Then
//    the object becomes a reference to them (see new_reference_object()).
//
// 2. The key and tid together are the true key in the file. There can be only
//    1 or 2 versions of a key. If a transaction tries to add a third version
//    of a key, it gets a SQLSTATE 40001 error. MVCC does not let a different
//    transaction make a new version while a version is from a transaction that
//    did not end.

module vsql

struct Btree {
	page_size int
mut:
	pager Pager
	// written_pages contains each page number that the B-tree stored or
	// appended. A split can move objects to a new page. Thus Storage uses
	// written_pages (not the page numbers that the methods return) to find
	// all of the pages that a transaction changed.
	written_pages map[int]bool
	// written_keys contains the key of each object that the B-tree added,
	// updated or expired. A different connection can split a page later, and
	// move objects to a page that this connection did not write. Thus Storage
	// uses written_keys to find the objects again at the end of a
	// transaction.
	written_keys map[string]bool
	// undo is the same UndoLog as in Storage. The B-tree owns it, and Storage
	// borrows it.
	undo &UndoLog = unsafe { nil }
}

// free frees what the B-tree owns: its maps, its undo log and a MemoryPager.
// Storage owns a FilePager (see Storage.file_pager), so free does not free it.
// Each catalog has one Btree (in Storage). A PageIterator borrows it, and does
// not copy it, because a change must go to the same maps and undo log. With the
// statement arena (-d vsql_arena), Storage.free_heap frees this data instead,
// so free does nothing.
@[unsafe]
fn (mut p Btree) free() {
	$if autofree {
		$if !vsql_arena ? {
			unsafe { p.free_owned() }
		}
	}
}

@[unsafe]
fn (mut p Btree) free_owned() {
	if mut p.pager is MemoryPager {
		p.pager.free_pages()
	}
	if p.undo != unsafe { nil } {
		// trim frees each entry (and its object), but free() does not.
		p.undo.entries.trim(0)
		unsafe {
			p.undo.entries.free()
			free(p.undo)
		}
		p.undo = unsafe { nil }
	}
	unsafe {
		free_map(&p.written_pages)
		free_map(&p.written_keys)
	}
}

// set_pager replaces the pager. It frees a MemoryPager that it replaces,
// because the B-tree owns it (see free).
fn (mut p Btree) set_pager(pager Pager) {
	$if autofree {
		$if !vsql_arena ? {
			if mut p.pager is MemoryPager {
				p.pager.free_pages()
			}
		}
	}
	p.pager = pager
}

// drop frees a B-tree that new_btree allocated (not the B-tree of a Storage).
@[unsafe]
fn (mut p Btree) drop() {
	$if autofree {
		$if vsql_arena ? {
			// The arena has the B-tree and its undo log. Only the pages and
			// the maps are on the heap (see arena_pause).
			if mut p.pager is MemoryPager {
				p.pager.free_pages()
			}
			unsafe {
				free_map(&p.written_pages)
				free_map(&p.written_keys)
			}
		} $else {
			unsafe {
				p.free_owned()
				free(p)
			}
		}
	}
}

// UndoLog has each change to an object in the B-tree since the first savepoint
// of the transaction, in order. Thus Btree.undo_to can undo the changes. The
// log contains objects, so a blob is only the objects that it contains. The
// log does not include a change to the value of a sequence
// (Btree.replace_value), because such changes are not part of the transaction.
struct UndoLog {
mut:
	// recording is true while a savepoint exists.
	recording bool
	entries   []UndoEntry
}

enum UndoKind {
	added   // The B-tree added obj. To undo it, delete obj.
	deleted // The B-tree deleted obj. To undo it, add obj.
	expired // The xid of obj changed. To undo it, set the xid to obj.xid.
}

struct UndoEntry {
	kind UndoKind
	obj  PageObject
}

fn new_btree(pager Pager, page_size int) &Btree {
	return &Btree{
		pager:     pager
		page_size: page_size
		undo:      &UndoLog{}
	}
}

fn (mut p Btree) store_page(page_number int, page Page) ! {
	p.pager.store_page(page_number, page)!
	p.mark_written_page(page_number)
}

fn (mut p Btree) append_page(page Page) !int {
	page_number := p.pager.append_page(page)!
	p.mark_written_page(page_number)

	return page_number
}

// search_page returns the path to the page that contains the key, or that
// must contain the key if the B-tree stores it.
//
// If the key is before the first page, the result is the first page. If the
// key is after the last page, the result is the last page.
//
// path gets each page to go through, and the last page is the only leaf page.
// depth_iterator gets the index of the pointer in each non-leaf page, so its
// length is one less than the length of the path. The arrays are arguments and
// not results, because -autofree does not free the values of a multiple
// assignment (https://github.com/vlang/v/issues/33544).
//
// The B-tree must have one or more pages. A caller uses search_page only for
// an object that exists (to change or remove it). add() and PageIterator
// examine an empty B-tree themselves.
fn (mut p Btree) search_page(key []u8, mut path []int, mut depth_iterator []int) ! {
	path.clear()
	depth_iterator.clear()
	mut current_page := p.pager.root_page()
	for {
		path << current_page
		page := p.pager.read_page(current_page)!

		// A leaf page is the end of the path. The key can be in it or not,
		// but this is the page for the key. When the B-tree adds the key, it
		// can split this page.
		if page.kind == kind_leaf {
			break
		}

		// Go to the next page.
		index, pointer := page.find_pointer(key)
		depth_iterator << index
		current_page = pointer
	}
}

// search_path is the path of search_page, without the depth iterator. Use it
// when you need only the path, because -autofree does not free a result that
// the caller ignores with _.
fn (mut p Btree) search_path(key []u8) ![]int {
	mut path := []int{}
	mut current_page := p.pager.root_page()
	for {
		path << current_page
		page := p.pager.read_page(current_page)!
		if page.kind == kind_leaf {
			break
		}
		_, pointer := page.find_pointer(key)
		current_page = pointer
	}

	return path
}

// update replaces the version of the object that obj.tid (the current
// transaction) created with the same key. If there is no such version, it
// expires the visible version. Then it adds obj as the new version. The key
// never changes, because vsql deletes and adds again a row that gets a new
// PRIMARY KEY (see UpdateStatementSearched).
fn (mut p Btree) update(obj PageObject) !int {
	// A local, because -autofree does not free the argument.
	written_key := obj.key.bytestr()
	p.mark_written_key(written_key)
	// Find the page for the old object (if it exists).
	mut path := p.search_path(obj.key)!
	page_number := path[path.len - 1]
	mut page := p.pager.fetch_page(page_number)!

	// If this transaction created a version, Page.update replaces it. The
	// blob objects of the two versions have the same keys and tid. Thus
	// remove the blob of the old version before the B-tree adds the new
	// version.
	own_version := page.get(obj.key, obj.tid)
	// A local, because -autofree does not free a call result that is
	// indexed.
	versions := page.versions(obj.key)
	other_version := page.get(obj.key, versions[0] or { 0 })
	page.update(obj, obj.tid)!
	if own_version.key.len > 0 {
		p.record_undo(.deleted, own_version)
	} else if other_version.key.len > 0 {
		p.record_undo(.expired, other_version)
	}

	// Usually the new version fits in the same page. Then update adds it
	// there, and does not store the page and find it again (see add). It has
	// the same key, so add finds the same page.
	obj_len := obj.length()
	if !own_version.is_blob_ref && obj_len <= p.max_allowed_in_page() / 2
		&& page.used + obj_len <= p.page_size {
		page.add(obj)!
		p.record_undo(.added, obj)
		p.store_page(page_number, page)!
		p.fix_parent_pages(path)!

		return page_number
	}

	p.store_page(page_number, page)!
	if own_version.is_blob_ref {
		p.remove_blob(own_version)!
	}

	p.add(obj)!

	path = p.search_path(obj.key)!
	p.fix_parent_pages(path)!

	return page_number
}

// get returns the object that has the key and tid. Its key and value are part
// of the page, and nothing changes the page in place (see Pager.read_page).
fn (mut p Btree) get(key []u8, tid u64) !PageObject {
	path := p.search_path(key)!
	page := p.pager.read_page(path[path.len - 1])!
	obj := page.get_in_place(key, tid)
	if obj.key.len == 0 {
		return sqlstate_xx001('object does not exist: ${key.bytestr()}')
	}

	return obj
}

// read_blob assembles again an object that add moved to blob storage, because
// it is larger than half a page. ref is the blob reference, so the result has
// the tid and xid of ref.
fn (mut p Btree) read_blob(ref PageObject) !PageObject {
	blob_peices, has_fragment := ref.blob_info()
	mut parts := [][]u8{cap: blob_peices + 1}
	for part in 0 .. blob_peices {
		parts << (p.get(blob_object_key(ref.key, part), ref.tid)!).value
	}

	if has_fragment {
		parts << (p.get(fragment_object_key(ref.key), ref.tid)!).value
	}

	// Copy the parts only one time, into data that has the correct size. The
	// loops use an index, because -autofree copies each value of a for loop.
	mut size := 0
	for i in 0 .. parts.len {
		size += parts[i].len
	}
	mut data := []u8{cap: size}
	for i in 0 .. parts.len {
		data << parts[i]
	}

	// data is the object as it is in a page (see bytes_range), with the same
	// key as ref. Its value is the remaining part of data, which does not have
	// to be a copy (without unsafe, V copies the slice). With -autofree it is a
	// copy, because -autofree frees data when the function returns.
	return PageObject{ref.key, own_array(unsafe { data[page_object_prefix_length + ref.key.len..] }), false, ref.tid, ref.xid}
}

// remove_blob removes the blob and fragment objects of a blob reference. It
// does not remove the reference.
//
// If a page has no objects after that, store_leaf puts it on the free list.
fn (mut p Btree) remove_blob(ref PageObject) ! {
	blob_peices, has_fragment := ref.blob_info()
	mut keys := [][]u8{}
	for part in 0 .. blob_peices {
		keys << blob_object_key(ref.key, part)
	}

	if has_fragment {
		keys << fragment_object_key(ref.key)
	}

	for key in keys {
		path := p.search_path(key)!
		page_number := path[path.len - 1]
		mut page := p.pager.fetch_page(page_number)!
		object := page.get(key, ref.tid)
		if page.delete(key, ref.tid) {
			p.store_leaf(path, page)!
			p.record_undo(.deleted, object)
		}
	}
}

// remove_dead_version removes the version of key that the transaction tid
// created and then deleted (its xid is also tid), and its blob objects. No
// other transaction can see it, and COMMIT and ROLLBACK both remove it. If the
// version stays, a new version of the key can make three versions, and a page
// does not let that occur (see the rules at the top of the file).
fn (mut p Btree) remove_dead_version(key []u8, tid u64) ! {
	path := p.search_path(key)!
	page_number := path[path.len - 1]
	mut page := p.pager.fetch_page(page_number)!
	dead := page.get(key, tid)
	if dead.key.len == 0 || dead.xid != tid {
		return
	}

	page.delete(key, tid)
	p.store_page(page_number, page)!
	p.record_undo(.deleted, dead)
	if dead.is_blob_ref {
		p.remove_blob(dead)!
	}
}

// add returns the page number that the object was added to.
fn (mut p Btree) add(object PageObject) !int {
	// A local, because -autofree does not free the argument.
	written_key := object.key.bytestr()
	p.mark_written_key(written_key)
	mut obj := object

	// If the object is larger than half a page, move it to blob storage first.
	// The limit is half a page, not a full page, because two versions of the
	// same key must fit on one page (see the rules at the top of the file).
	// This includes the blob objects.
	maximum_size := p.max_allowed_in_page() / 2
	obj_len := obj.length()
	if obj_len > maximum_size {
		// The blob objects of a dead version (see remove_dead_version) have
		// the same keys and tid as the new blob objects, so remove the dead
		// version first. An empty tree has no versions.
		if p.pager.total_pages() > 0 {
			p.remove_dead_version(obj.key, obj.tid)!
		}

		// The bytes of the object contain the key and the value. Each blob
		// object also has its own key, so the size of each part is less than
		// the maximum size of an object.
		//
		// The formula comes from PageObject.length(), with 5 bytes for the
		// size of the blob value.
		mut blob_size := maximum_size - page_object_prefix_length -
			blob_object_key(obj.key, 0).len - 5

		// The key is in each part, so there must be space for the value. This
		// error occurs only with a small page and a long name (see
		// max_identifier_length).
		if blob_size < 1 {
			return sqlstate_54000('the key of an object (${obj.key.len} bytes) is too long for a page of ${p.page_size} bytes')
		}
		// bytes_range gets the bytes of each part separately. Thus add does
		// not copy a long value first.
		prefix := obj.prefix_bytes()
		mut part_number := 0
		mut remaining := obj_len
		for remaining >= blob_size {
			blob_object := new_blob_object(obj.key, obj.tid, obj.xid, part_number, obj.bytes_range(prefix,
				obj_len - remaining, obj_len - remaining + blob_size))
			part_number++
			remaining -= blob_size
			p.add(blob_object)!
		}

		// If bytes remain, put them in a fragment object.
		has_fragment := remaining > 0
		if has_fragment {
			fragment_object := new_fragment_object(obj.key, obj.tid, obj.xid, obj.bytes_range(prefix,
				obj_len - remaining, obj_len))
			p.add(fragment_object)!
		}

		// Call add() again with the reference object.
		obj = new_reference_object(obj.key, obj.tid, obj.xid, part_number, has_fragment)

		return p.add(obj)
	}

	// The first page is a special condition.
	if p.pager.total_pages() == 0 {
		mut page := new_page(kind_leaf, p.page_size)
		page.add(obj)!
		p.record_undo(.added, obj)

		// The B-tree had no pages, but the object can go into a page that is
		// not page 0 (for example, a page from the free list). Thus set the
		// root page to the page that append_page gives.
		page_number := p.append_page(page)!
		free_new_page(page)
		p.pager.set_root_page(page_number)!

		return page_number
	}

	// Find the page for the object.
	mut path := p.search_path(obj.key)!
	left_page_number := path[path.len - 1]

	// If the key is less than the keys of the page, update the parent pages
	// too (see fix_parent_pages). If the page splits, the minimum key is
	// still in the left page (this page).
	mut page := p.pager.fetch_page(left_page_number)!

	// First, remove a version of the key that this transaction created and
	// then deleted (see remove_dead_version). For example, this occurs when
	// UPDATEs of a PRIMARY KEY move one row to a key, and then a different row
	// to the same key.
	dead := page.get_in_place(obj.key, obj.tid)
	if dead.key.len > 0 && dead.xid == obj.tid {
		p.remove_dead_version(obj.key, obj.tid)!
		return p.add(object)
	}

	// Record the object after the B-tree removes a dead version. Thus the undo
	// removes this object before it puts the dead version back (they have the
	// same key and tid).
	p.record_undo(.added, obj)

	// If the object fits in the page, add it. Split the page only if the
	// object does not fit, because a split must divide the objects into two or
	// more pages.
	if page.used + obj.length() <= p.page_size {
		page.add(obj)!
		p.store_page(left_page_number, page)!
	} else {
		// Page.add does not accept a third version of a key (see the rules at
		// the top of the file), but a split does not use Page.add. A split
		// keeps only two versions of a key on the same page (see
		// fill_objects), so a third version can be on a different page. There,
		// vsql does not find it with the other versions, and the key has two
		// current versions (for example, when a different active transaction
		// already updated the row). Thus, when the page already has two
		// versions of the key, the object is a 40001 error and not a split.
		if page.versions(obj.key).len >= 2 {
			return sqlstate_40001('avoiding concurrent write on individual row')
		}

		p.split_page(path, page, obj, kind_leaf)!

		// The split can put the key in a different page, so find the page
		// again.
		path = p.search_path(obj.key)!
	}

	p.fix_parent_pages(path)!

	return left_page_number
}

fn (mut p Btree) fix_parent_pages(path []int) ! {
	// Make sure that each parent page has the correct minimum key.
	if path.len < 2 {
		return
	}

	// Nothing changes a stored page in place (see Pager), so the key does not
	// have to be a copy. Read only the key. The value of the first object in
	// a leaf page can be a full blob object.
	min_key := (p.pager.read_page(path[path.len - 1])!).object_key(0)
	for path_index in 0 .. path.len - 1 {
		t_head := (p.pager.read_page(path[path_index])!).head()
		if compare_bytes(min_key, t_head.key) < 0 {
			mut t := p.pager.fetch_page(path[path_index])!
			// new_page_object copies the key and value.
			new_object := new_page_object(min_key, 0, 0, t_head.value)
			if p.replace_pointer(path[..path_index + 1], mut t, t_head.key, new_object)! {
				// The page split, so the remaining part of the path changed.
				new_path := p.search_path(min_key)!
				return p.fix_parent_pages(new_path)
			}
		}
	}
}

// replace_pointer replaces the pointer with old_key (if there is one) in the
// non-leaf page at the end of path. The new key can be longer than the old key,
// so if the page does not have space for it, replace_pointer splits the page.
// It returns true if it split the page.
fn (mut p Btree) replace_pointer(path []int, mut page Page, old_key []u8, pointer PageObject) !bool {
	if old_key.len > 0 {
		page.delete(old_key, 0)
	}

	if page.used + pointer.length() > p.page_size {
		p.split_page(path, page, pointer, kind_not_leaf)!
		return true
	}

	page.add(pointer)!
	p.store_page(path[path.len - 1], page)!

	return false
}

// max_allowed_in_page returns the maximum number of bytes of objects in a page.
// It does not include the page header.
fn (p Btree) max_allowed_in_page() int {
	return p.page_size - page_header_size
}

fn (mut p Btree) split_page(path []int, page Page, obj PageObject, kind u8) ! {
	// It is not sufficient to put half of the objects into each page. The new
	// object can be larger than the remaining space in the left or right
	// page. Thus put the object in the sorted objects, and divide the
	// pages by size (see split_objects). page does not change, so only the new
	// pages get copies of the objects.
	mut objects := []PageObject{}
	page.objects_in_place(mut objects)
	mut inserted_at := -1
	// An index, because -autofree copies each object of a for loop.
	for pos in 0 .. objects.len {
		if compare_bytes(obj.key, objects[pos].key) <= 0 {
			inserted_at = pos
			break
		}
	}
	// objects grows in place, because -autofree does not free the memory that
	// objects_in_place gave it when objects is replaced. objects gets a copy of
	// obj from a call. If objects gets obj, -autofree copies obj to the heap and
	// does not free it.
	if inserted_at != -1 {
		objects.insert(inserted_at, obj.owned_copy())
	}

	if inserted_at == -1 {
		objects << obj.owned_copy()
	}

	groups := p.split_objects(objects, inserted_at == -1
		|| !is_same_key_space(obj.key, objects[inserted_at + 1].key))
	defer {
		free_object_groups(groups)
	}

	// The first group stays in the page that splits, and the other groups go
	// into new pages.
	left_page_number := path[path.len - 1]
	mut page_numbers := []int{}
	for i, group in groups {
		// If the object is after all of the objects that stay in the page
		// (such as the next blob object), the page does not change. This is
		// true only for a leaf page, which splits as it was stored (see add).
		// It is not true for a page that replace_pointer already changed.
		if i == 0 && kind == kind_leaf && inserted_at == -1 && group.len == objects.len - 1 {
			page_numbers << left_page_number
			continue
		}

		mut split := new_page(kind, p.page_size)
		for object in group {
			split.add(object)!
		}

		if i == 0 {
			p.store_page(left_page_number, split)!
			page_numbers << left_page_number
		} else {
			page_numbers << p.append_page(split)!
		}
		free_new_page(split)
	}

	// The object is in the sorted objects, so the old pointers can be wrong.
	// Use the first object of each page (new or not).
	//
	// The tids are zero, because the pointers in non-leaf pages are not
	// versions of objects (all transactions can see them).
	mut pointers := []PageObject{}
	for i, group in groups {
		mut buf := new_empty_bytes()
		buf.write_i32(page_numbers[i])
		// new_page_object makes copies, so the arguments are not copies. V
		// does not free a copy from buf.bytes().
		pointers << new_page_object(group[0].key, 0, 0, buf.data)
	}

	// If the page was the root, make a new root.
	if path.len == 1 {
		mut root := new_page(kind_not_leaf, p.page_size)
		for pointer in pointers {
			root.add(pointer)!
		}

		new_root_page := p.append_page(root)!
		free_new_page(root)
		p.pager.set_root_page(new_root_page)!

		return
	}

	// If the object is at the start of the left page, update the pointer to
	// the left page. The start of a different page has no effect, because the
	// B-tree always adds the pointers to the other pages to the parent page.
	//
	// The key of the parent for the left page can be older than the first key
	// of the page. When vsql removes objects from a page (see isolation_end),
	// it does not update the parent. Thus find the pointer by its page
	// number.
	mut parent_split := false
	if inserted_at == 0 {
		mut parent := p.pager.fetch_page(path[path.len - 2])!
		mut old_key := []u8{}
		// A local, because -autofree does not free a call result that is a
		// loop container.
		parent_objects := parent.objects()
		for parent_object in parent_objects {
			mut buf := new_bytes(parent_object.value)
			if buf.read_i32() == left_page_number {
				old_key = parent_object.key.clone()
				break
			}
		}
		parent_split = p.replace_pointer(path[..path.len - 1], mut parent, old_key,
			pointers[0])!
	}

	// Add a pointer to each new page to the parent of the page before it. A
	// new page (or the pointer that replace_pointer replaced) can split the
	// parent, so find the path to the page before it again.
	mut previous_path := path.clone()
	for i in 1 .. pointers.len {
		if i > 1 || parent_split {
			search_path := p.search_path(pointers[i - 1].key)!
			index := search_path.index(page_numbers[i - 1])
			if index < 1 {
				return sqlstate_xx001('cannot find page ${page_numbers[i - 1]} after split')
			}
			previous_path = search_path[..index + 1].clone()
		}

		p.add_page_pointer(previous_path, pointers[i])!
	}
}

// split_objects divides the objects (which are in order) into the pages of a
// split. is_append is true when the new object is after all of the other
// objects of the same table or index (see is_same_key_space).
//
// If is_append is true, split_objects fills the first pages as much as
// possible. The keys are probably sequential (such as a row ID), so the next
// object is after this object again, and the left page gets no more objects.
//
// If not, split_objects divides the objects in half (by size), so that both
// pages have space for more objects. If it filled the left page, the right
// page has only the objects that did not fit (frequently only one). Then the
// next object that the B-tree adds to the left page splits it again. With keys
// in a random order (such as an index on a column that is not sequential), the
// pages are then almost empty, and the file is many times larger than
// necessary.
fn (p Btree) split_objects(objects []PageObject, is_append bool) [][]PageObject {
	if !is_append {
		if groups := p.split_objects_in_half(objects) {
			return groups
		}
	}

	return p.fill_objects(objects)
}

// is_same_key_space is true when the two keys are of the same kind of object,
// for the same table or index (or other object). For example, the two keys are
// rows of the same table, or entries of the same index. Each key starts with
// its kind (one byte) and the ID of its table or index (eight bytes). See
// row_key_prefix and index_entry_prefix. All of the data is in one tree. Thus,
// even when the B-tree adds the rows of a table in order, the objects of a
// different table usually come after them.
fn is_same_key_space(a []u8, b []u8) bool {
	n := 9
	if a.len < n || b.len < n {
		return false
	}

	return a[..n] == b[..n]
}

// split_objects_in_half divides the objects into two pages that have sizes
// that are as near to equal as possible. The result is none when it cannot
// divide the objects into two pages (for example, when some objects are
// large). Then split_objects uses fill_objects.
fn (p Btree) split_objects_in_half(objects []PageObject) ?[][]PageObject {
	max_allowed_in_page := p.max_allowed_in_page()
	mut total := 0
	for object in objects {
		total += object.length()
	}

	mut best := -1
	mut best_difference := total
	mut left := 0
	for i in 1 .. objects.len {
		left += objects[i - 1].length()
		right := total - left
		// Two versions of the same key must stay on the same page (see
		// fill_objects).
		if left > max_allowed_in_page || right > max_allowed_in_page
			|| compare_bytes(objects[i - 1].key, objects[i].key) == 0 {
			continue
		}

		difference := if left > right { left - right } else { right - left }
		if difference < best_difference {
			best = i
			best_difference = difference
		}
	}

	if best == -1 {
		return none
	}

	return [objects[..best], objects[best..]]
}

// free_object_groups frees the lists of groups (from split_objects), and not
// the objects in them, which the lists share with the objects that they were
// split from. -autofree does not free the lists, because it cannot see that
// split_objects makes new lists (https://github.com/vlang/v/issues/35119).
fn free_object_groups(groups [][]PageObject) {
	$if autofree {
		$if !vsql_arena ? {
			for i in 0 .. groups.len {
				// free does not free a slice (see split_objects_in_half).
				unsafe { groups[i].free() }
			}
			unsafe { groups.free() }
		}
	}
}

// fill_objects divides the objects (which are in order) into the minimum number
// of pages. It fills each page before it starts the next page.
//
// Usually there are two pages, but there can be three. Two versions of the same
// key must be on the same page. If they do not fit with the objects before
// them, they start a new page. Then the objects after them can need one more
// page.
fn (p Btree) fill_objects(objects []PageObject) [][]PageObject {
	max_allowed_in_page := p.max_allowed_in_page()
	mut groups := [][]PageObject{}
	mut group := []PageObject{}
	mut consumed := 0
	for object in objects {
		object_size := object.length()
		if group.len > 0 && consumed + object_size > max_allowed_in_page {
			// Two versions of the same key (see the rules at the top of the
			// file) must stay on the same page. If not, the next page can start
			// with one of the versions, and the key of the parent for that page
			// is that key. After vsql removes the expired version, the key can
			// be only in the page before it. Then a search for the key finds
			// the wrong page.
			last := group.last()
			if group.len > 1 && compare_bytes(last.key, object.key) == 0
				&& last.length() + object_size <= max_allowed_in_page {
				// A slice would keep the memory of group, which -autofree does
				// not free. Thus the last object is removed in place.
				group.delete_last()
				groups << group
				group = [last]
				consumed = last.length()
			} else {
				groups << group
				group = []PageObject{}
				consumed = 0
			}
		}

		group << object
		consumed += object_size
	}
	groups << group

	return groups
}

// add_page_pointer adds the pointer to a new page to the parent of the last
// page in path (the page before the new page). If necessary, it splits the
// parent. The page before the new page must not be the root.
fn (mut p Btree) add_page_pointer(path []int, pointer PageObject) ! {
	// The non-leaf pages contain only page pointers, so the objects are
	// usually small. But they do not have a fixed size, because the keys can
	// have different lengths.
	mut parent := p.pager.fetch_page(path[path.len - 2])!
	if parent.used > p.page_size - pointer.length() {
		// A local, because -autofree does not free a call result that is an
		// argument.
		parent_path := path[..path.len - 1].clone()
		p.split_page(parent_path, parent, pointer, kind_not_leaf)!
	} else {
		parent.add(pointer)!
		p.store_page(path[path.len - 2], parent)!
	}
}

// new_range_iterator returns an iterator that borrows the B-tree. Thus the
// B-tree must stay until the iterator is finished.
fn (mut p Btree) new_range_iterator(min []u8, max []u8) PageIterator {
	return PageIterator{
		btree: unsafe { &p }
		min:   min
		max:   max
	}
}

// expire sets the xid (the transaction that deleted the object) of the object
// that has the key and tid. It returns the number of the page that it changed,
// or -1 if the object does not exist.
fn (mut p Btree) expire(key []u8, tid u64, xid u64) !int {
	// Find the page for the key.
	mut path := p.search_path(key)!
	page_number := path[path.len - 1]

	mut page := p.pager.fetch_page(page_number)!

	old := page.get(key, tid)
	if page.expire(key, tid, xid)! {
		// A local, because -autofree does not free the argument.
		written_key := key.bytestr()
		p.mark_written_key(written_key)
		p.store_page(page_number, page)!
		p.record_undo(.expired, old)
		return page_number
	}

	return -1
}

// replace_value changes the value of an object that exists. It does not change
// the tid or xid. The new value must have the same size, so that it fits in the
// page.
fn (mut p Btree) replace_value(obj PageObject, value []u8) ! {
	path := p.search_path(obj.key)!
	page_number := path[path.len - 1]
	mut page := p.pager.fetch_page(page_number)!
	if !page.delete(obj.key, obj.tid) {
		return sqlstate_xx001('object does not exist: ${obj.key.bytestr()}')
	}

	// A local, because -autofree does not free the copies of the fields of a
	// struct literal that is an argument.
	replaced := PageObject{obj.key, value, false, obj.tid, obj.xid}
	page.add(replaced)!
	p.store_page(page_number, page)!
}

// store_leaf stores a leaf page (at the end of path, see search_page) after the
// B-tree removed objects from it:
//
// - If the page has no objects, store_leaf removes it from the B-tree, and puts
//   it on the free list (see free_path). Thus, when rows are deleted and other
//   rows are added, the file does not continue to get larger.
// - If the page is less than a quarter full, store_leaf merges it with the page
//   next to it (see merge_leaf). It does this only if the two pages fit in one
//   page.
//
// The root page always stays.
//
// The empty_leaf fault keeps a page without objects, like vsql before v1.7.18,
// to test the files that have such pages (see Btree.pack_leaves).
fn (mut p Btree) store_leaf(path []int, page Page) ! {
	if path.len > 1 {
		if page.used == page_header_size {
			if fault_reached('empty_leaf') {
				return p.store_page(path.last(), page)
			}
			return p.free_path(path)
		}

		if page.used < p.page_size / 4 && p.merge_leaf(path, page)! {
			return
		}
	}

	p.store_page(path.last(), page)!
}

// merge_leaf moves the objects of a leaf page (at the end of path, which the
// B-tree did not store yet) into the page before it with the same parent. If
// the page is the first page of its parent, merge_leaf moves the objects of
// the page after it into it. Then free_path frees the empty page. The keys
// move only to an earlier page, so the pointers in the parent are still the
// lower bound of each page. It returns false when the objects do not fit in
// one page.
fn (mut p Btree) merge_leaf(path []int, page Page) !bool {
	page_number := path.last()
	parent := p.pager.read_page(path[path.len - 2])!
	pointers := parent.pointers()
	index := pointers.index(page_number)
	if index < 0 || pointers.len < 2 {
		return false
	}

	left_number := pointers[if index > 0 { index - 1 } else { 0 }]
	right_number := pointers[if index > 0 { index } else { 1 }]
	mut left := if left_number == page_number {
		page.clone()
	} else {
		p.pager.fetch_page(left_number)!
	}
	right := if right_number == page_number { page } else { p.pager.read_page(right_number)! }
	if left.used + right.used - page_header_size > p.page_size {
		return false
	}

	// A local, because -autofree does not free a call result that is a
	// loop container.
	right_objects := right.objects()
	for object in right_objects {
		left.add(object)!
	}
	p.store_page(left_number, left)!

	mut right_path := path[..path.len - 1].clone()
	right_path << right_number
	p.free_path(right_path)!

	return true
}

// page_pointer is the page number that a pointer in a non-leaf page points to.
fn page_pointer(pointer PageObject) int {
	mut buf := new_bytes(pointer.value)
	return buf.read_i32()
}

// free_path puts the page at the end of path (see search_page) on the free list
// (see Pager.free_page), and removes the pointer to it from its parent. If the
// parent then has no pointers, free_path removes it too. But if the parent is
// the root, it becomes an empty leaf page.
//
// The key of the parent for a page is only a lower bound, so the remaining
// pointers do not have to change. A search for a key that was in the removed
// page now finds the page before it (or the first page).
fn (mut p Btree) free_path(path []int) ! {
	page_number := path.last()
	p.pager.free_page(page_number)!
	p.mark_written_page(page_number)

	parent_number := path[path.len - 2]
	mut parent := p.pager.fetch_page(parent_number)!
	// A local, because -autofree does not free a call result that is a loop
	// container.
	objects := parent.objects()
	// An index and a local, because -autofree copies each value of a for
	// loop, and does not free a call result that is an argument. The key is
	// a copy, because delete changes the page that it is in.
	for i in 0 .. objects.len {
		if page_pointer(objects[i]) == page_number {
			key := objects[i].key.clone()
			parent.delete(key, 0)
			break
		}
	}

	if parent.used > page_header_size {
		return p.store_page(parent_number, parent)
	}

	if path.len > 2 {
		return p.free_path(path[..path.len - 1])
	}

	empty := new_page(kind_leaf, p.page_size)
	p.store_page(parent_number, empty)!
	free_new_page(empty)
}

fn (mut p Btree) record_undo(kind UndoKind, obj PageObject) {
	if p.undo.recording {
		// The undo log stays after the statement ends (see arena_pause).
		h := arena_pause()
		// "&obj" would copy the parameter to the heap, and nothing frees it.
		p.undo.entries << UndoEntry{kind, PageObject{obj.key.clone(), obj.value.clone(), obj.is_blob_ref, obj.tid, obj.xid}}
		arena_resume(h)
	}
}

// mark_written_page and mark_written_key remember what the statement wrote.
// This data stays after the statement ends (see arena_pause).
fn (mut p Btree) mark_written_page(page_number int) {
	h := arena_pause()
	p.written_pages[page_number] = true
	arena_resume(h)
}

fn (mut p Btree) mark_written_key(key string) {
	h := arena_pause()
	p.written_keys[key.clone()] = true
	arena_resume(h)
}

// undo_to undoes each change in the undo log after position, newest first, and
// removes the changes from the log. It finds each object by its key, because a
// page split can move objects after they change. If a page has no objects
// after that, store_leaf puts it on the free list.
fn (mut p Btree) undo_to(position int) ! {
	p.undo.recording = false
	for i := p.undo.entries.len - 1; i >= position; i-- {
		// A copy of the entry would free the object at the end of the scope,
		// before trim frees it again. The address is computed, because V
		// drops a copy of the entry for "&p.undo.entries[i]".
		entry := unsafe { &UndoEntry(voidptr(usize(p.undo.entries.data) + usize(i) * sizeof(UndoEntry))) }
		match entry.kind {
			.added {
				path := p.search_path(entry.obj.key)!
				page_number := path[path.len - 1]
				mut page := p.pager.fetch_page(page_number)!
				page.delete(entry.obj.key, entry.obj.tid)
				p.store_leaf(path, page)!
			}
			.deleted {
				p.add(entry.obj)!
			}
			.expired {
				p.expire(entry.obj.key, entry.obj.tid, entry.obj.xid)!
			}
		}
	}
	// trim frees the objects of the entries that it removes.
	p.undo.entries.trim(position)
	p.undo.recording = true
}
