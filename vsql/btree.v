// btree.v implements the btree that stores all data on disk (or memory) as
// pages. The B-tree will allocate more pages as needed, but will also shrink
// as data is deleted.
//
// All objects (tables, rows, etc) exist in a single tree. Keys are not unique
// on their own but they become unique when combined with the tid (the
// transaction ID that created them.)
//
// Some important caveats to note:
//
// 1. When objects are larger than a single page, they will be moved to blob
// storage. In a nutshell this means the data is split into sequential
// page-sized objects using the 'B' prefixed and an optional 'F' (fragment)
// object. Then the original object is converted into a reference. See
// new_reference_object().
//
// 2. The combination of the key (which could be the PRIMARY KEY) and tid make
// up the true key in the file, it is expected that only 1 or 2 versions of the
// key may exist. Trying to add a third version of a key will result in an
// error. This is because under MVCC the in-flight version would block new
// versions from being created.

module vsql

struct Btree {
	page_size int
mut:
	pager Pager
	// written_pages contains every page number that has been stored or appended.
	// A split can move objects to a new page, so Storage uses this (rather
	// than the page numbers returned) to find all the pages a transaction
	// changed.
	written_pages map[int]bool
	// written_keys contains the key of every object that has been added,
	// updated or expired. Another connection can split a page later, which
	// moves objects to a page this one never wrote, so Storage uses these to
	// find them again at the end of a transaction.
	written_keys map[string]bool
	// undo is shared with Storage, see UndoLog.
	undo &UndoLog = unsafe { nil }
}

// free stops -autofree from freeing what a Btree has, since it's copied (for
// example, by each PageIterator) and every copy shares the pager and maps.
fn (mut p Btree) free() {}

// UndoLog has every change to an object in the B-tree since the first savepoint
// of the transaction, in order, so that they can be undone (see Btree.undo_to).
// It's at the level of objects, so a blob is just the objects that it's made of.
// A change to the value of a sequence (Btree.replace_value) isn't included,
// because they aren't part of the transaction.
struct UndoLog {
mut:
	// recording is true while a savepoint exists.
	recording bool
	entries   []UndoEntry
}

enum UndoKind {
	added   // obj was added, which is undone by deleting it.
	deleted // obj was deleted, which is undone by adding it.
	expired // obj had its xid changed, which is undone by setting it to obj.xid.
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

// search_page returns the traversal path to the page that either contains the
// key, or would contain the key if it needed to be stored.
//
// If the key is out of bounds (before the first page or after the last page)
// then the first or last page is returned respectively.
//
// The first parameter returned is the path (with each page that needs to be
// visited and the last element being the only leaf page). The second parameter
// is the depth iterator at each non-leaf page (so it will have a len of the
// path - 1).
//
// The B-tree must have at least one page. It's only searched for an object that
// exists (to change or remove it), and add() and PageIterator check for an
// empty B-tree themselves.
fn (mut p Btree) search_page(key []u8) !([]int, []int) {
	mut path := []int{}
	mut depth_iterator := []int{}
	mut current_page := p.pager.root_page()
	for {
		path << current_page
		page := p.pager.read_page(current_page)!

		// Leaf node is the end of the line. The key may or may not exist, but
		// this is the page that would contain it. In the case of adding the
		// key, this page would be split.
		if page.kind == kind_leaf {
			break
		}

		// Continue to traverse through the next page.
		index, pointer := page.find_pointer(key)
		depth_iterator << index
		current_page = pointer
	}

	return path, depth_iterator
}

// update replaces the version of the object with the same key that was created
// by obj.tid (the current transaction), or expires the visible version, and adds
// obj as the new version. The key never changes, because a row that gets a new
// PRIMARY KEY is deleted and added again (see UpdateStatementSearched).
fn (mut p Btree) update(obj PageObject) !int {
	p.mark_written_key(obj.key.bytestr())
	// Find the page that would contain our old object (if it exists).
	mut path, _ := p.search_page(obj.key)!
	page_number := path[path.len - 1]
	mut page := p.pager.fetch_page(page_number)!

	// If there is a version created by this transaction, it's replaced (see
	// Page.update). Its blob must be removed before the new version is added,
	// because the blob objects of both versions would have the same keys and
	// tid.
	own_version := page.get(obj.key, obj.tid)
	other_version := page.get(obj.key, page.versions(obj.key)[0] or { 0 })
	page.update(obj, obj.tid)!
	if own_version.key.len > 0 {
		p.record_undo(.deleted, own_version)
	} else if other_version.key.len > 0 {
		p.record_undo(.expired, other_version)
	}

	// Usually the new version fits in the same page, so it's added there rather
	// than storing the page and finding it again (see add). It has the same key,
	// so it's on the same page that add would find.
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

	path, _ = p.search_page(obj.key)!
	p.fix_parent_pages(path)!

	return page_number
}

// get returns the object with the key that was created by tid. Its key and value
// are part of the page, which is never changed in place (see Pager.read_page).
fn (mut p Btree) get(key []u8, tid u64) !PageObject {
	path, _ := p.search_page(key)!
	page := p.pager.read_page(path[path.len - 1])!
	obj := page.get_in_place(key, tid)
	if obj.key.len == 0 {
		return sqlstate_xx001('object does not exist: ${key.bytestr()}')
	}

	return obj
}

// read_blob puts back together the object that was moved to blob storage
// because it's larger than half a page (see add). ref is the blob reference,
// so the returned object has its tid and xid.
fn (mut p Btree) read_blob(ref PageObject) !PageObject {
	blob_peices, has_fragment := ref.blob_info()
	mut parts := [][]u8{cap: blob_peices + 1}
	for part in 0 .. blob_peices {
		parts << (p.get(blob_object_key(ref.key, part), ref.tid)!).value
	}

	if has_fragment {
		parts << (p.get(fragment_object_key(ref.key), ref.tid)!).value
	}

	// The parts are only copied once, into data that's the right size.
	mut size := 0
	for part in parts {
		size += part.len
	}
	mut data := []u8{cap: size}
	for part in parts {
		data << part
	}

	// data is the object as it would be in a page (see bytes_range), which has the
	// same key as ref. Its value is the rest of data, which doesn't need to be
	// copied (unsafe stops V from copying the slice).
	return PageObject{ref.key, unsafe { data[page_object_prefix_length + ref.key.len..] }, false, ref.tid, ref.xid}
}

// remove_blob removes the blob and fragment objects of a blob reference. The
// reference itself must be removed separately.
//
// A page that's left without any objects is put on the free list (see
// store_leaf).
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
		path, _ := p.search_page(key)!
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
// created and then deleted itself (its xid is also tid), and its blob objects.
// No other transaction can see it, and COMMIT and ROLLBACK would both remove
// it. If it was kept, adding another version of the key could make three (see
// the caveats at the top of the file), which a page doesn't allow.
fn (mut p Btree) remove_dead_version(key []u8, tid u64) ! {
	path, _ := p.search_page(key)!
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
	p.mark_written_key(object.key.bytestr())
	mut obj := object

	// If the object is larger than half a page it needs to be moved to blob
	// storage first. Half, rather than a whole page, because two versions of the
	// same key (see the caveats at the top of the file) must fit on one page,
	// and that includes the blob objects.
	maximum_size := p.max_allowed_in_page() / 2
	obj_len := obj.length()
	if obj_len > maximum_size {
		// The blob objects of a dead version (see remove_dead_version) would
		// have the same keys and tid as the new ones, so it's removed first. An
		// empty tree has no versions.
		if p.pager.total_pages() > 0 {
			p.remove_dead_version(obj.key, obj.tid)!
		}

		// One important consideration is that the actual bytes of the page
		// object contains the key and the value. Since we're going to be
		// splitting it up into smaller peices each with their own key we cannot
		// simply divide the object into a fixed size.
		//
		// Formula derived from PageObject.length() and using 5 bytes for the
		// blob value size.
		mut blob_size := maximum_size - page_object_prefix_length -
			blob_object_key(obj.key, 0).len - 5

		// The key is in every part, so it must leave room for the value. This is
		// only possible with a small page and a long name, see
		// max_identifier_length.
		if blob_size < 1 {
			return sqlstate_54000('the key of an object (${obj.key.len} bytes) is too long for a page of ${p.page_size} bytes')
		}
		// The bytes of the object are split up as they're needed, so that a long
		// value isn't copied first (see bytes_range).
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

		// With the remaining amount (if any) create a blob fragement page.
		has_fragment := remaining > 0
		if has_fragment {
			fragment_object := new_fragment_object(obj.key, obj.tid, obj.xid, obj.bytes_range(prefix,
				obj_len - remaining, obj_len))
			p.add(fragment_object)!
		}

		// Rather than fall through, we need to call add() again with the proper
		// object.
		obj = new_reference_object(obj.key, obj.tid, obj.xid, part_number, has_fragment)

		return p.add(obj)
	}

	// First page is a special condition.
	if p.pager.total_pages() == 0 {
		mut page := new_page(kind_leaf, p.page_size)
		page.add(obj)!
		p.record_undo(.added, obj)

		// Just because there was no pages previously, doesn't mean that the
		// object will get put into the 0th page. We need to be careful to set
		// the root page to whatever the destination is now.
		page_number := p.append_page(page)!
		p.pager.set_root_page(page_number)!

		return page_number
	}

	// Find the page that is suitable for our insertion.
	mut path, _ := p.search_page(obj.key)!
	left_page_number := path[path.len - 1]

	// If we add to the page and the key is less than the page has we also
	// need to update the parent(s). In the case of a split the minimum key will
	// still appear in the left (same page).
	mut page := p.pager.fetch_page(left_page_number)!

	// A version of the key that this transaction created and then deleted is
	// removed first (see remove_dead_version), such as when UPDATEs of a
	// PRIMARY KEY move one row onto a key and then another row onto it.
	dead := page.get_in_place(obj.key, obj.tid)
	if dead.key.len > 0 && dead.xid == obj.tid {
		p.remove_dead_version(obj.key, obj.tid)!
		return p.add(object)
	}

	// It's recorded after a dead version is removed, so that undoing them
	// removes this object before the dead version is put back (they have the
	// same key and tid).
	p.record_undo(.added, obj)

	// Does it fit into the desired page? A page is only split when it doesn't,
	// because a split must divide the objects into at least two pages.
	if page.used + obj.length() <= p.page_size {
		page.add(obj)!
		p.store_page(left_page_number, page)!
	} else {
		// Page.add refuses a third version of a key (see the caveats at the top
		// of the file), but a split doesn't use it. split_objects only keeps two
		// versions together, so a third would go on another page, where it
		// isn't found with the others. Then the key would have two current
		// versions, such as when another active transaction has already
		// updated the row.
		if page.versions(obj.key).len >= 2 {
			return sqlstate_40001('avoiding concurrent write on individual row')
		}

		p.split_page(path, page, obj, kind_leaf)!

		// The key may not be inserted into the existing page. So be careful to
		// find the actual page.
		path, _ = p.search_page(obj.key)!
	}

	p.fix_parent_pages(path)!

	return left_page_number
}

fn (mut p Btree) fix_parent_pages(path []int) ! {
	// Make sure we correct the minimum bound up the tree, if needed.
	if path.len < 2 {
		return
	}

	// A page that's been stored is never changed in place (see Pager), so the
	// key doesn't need to be copied. Only the key is read, because the value of
	// the first object in a leaf page may be a whole blob object.
	min_key := (p.pager.read_page(path[path.len - 1])!).object_key(0)
	for path_index in 0 .. path.len - 1 {
		t_head := (p.pager.read_page(path[path_index])!).head()
		if compare_bytes(min_key, t_head.key) < 0 {
			mut t := p.pager.fetch_page(path[path_index])!
			new_object := new_page_object(min_key.clone(), 0, 0, t_head.value.clone())
			if p.replace_pointer(path[..path_index + 1], mut t, t_head.key, new_object)! {
				// The page was split, so the rest of the path has changed.
				new_path, _ := p.search_page(min_key)!
				return p.fix_parent_pages(new_path)
			}
		}
	}
}

// replace_pointer replaces the pointer with old_key (if any) in the non-leaf
// page at the end of path. The new key may be longer than the old one, so the
// page is split if it no longer fits. It returns true if the page was split.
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

// max_allowed_in_page returns the maximum bytes a page can hold of data. That
// is, not including the space required for the page metadata.
fn (p Btree) max_allowed_in_page() int {
	return p.page_size - page_header_size
}

fn (mut p Btree) split_page(path []int, page Page, obj PageObject, kind u8) ! {
	// A simple (but unsuccessful) way to split a page is to put half of the
	// objects into each page. This doesn't work because the new object might be
	// larger than the remaining space on the left or right page. Instead we
	// need to insert sort the object and divide the pages by size, see
	// split_objects. The objects are only copied into the new pages, because
	// page isn't changed.
	mut objects := []PageObject{}
	page.objects_in_place(mut objects)
	mut inserted_at := -1
	for pos, object in objects {
		if compare_bytes(obj.key, object.key) <= 0 {
			mut new_objects := objects[..pos].clone()
			new_objects << obj
			new_objects << objects[pos..]
			objects = new_objects.clone()
			inserted_at = pos
			break
		}
	}

	if inserted_at == -1 {
		objects << obj
	}

	groups := p.split_objects(objects, inserted_at == -1
		|| !is_same_key_space(obj.key, objects[inserted_at + 1].key))

	// The first group stays in the page being split, and the others go into
	// new pages.
	left_page_number := path[path.len - 1]
	mut page_numbers := []int{}
	for i, group in groups {
		// When the object is added after the objects that all stay in the page
		// (such as the next blob object), the page doesn't change. That's only
		// for a leaf page, which is split as it was stored (see add), unlike a
		// page that replace_pointer has already changed.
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
	}

	// Important: The object is inserted in sorted order, so we cannot rely on
	// the existing split values. We need to read the head object from each
	// (potentially new) page.
	//
	// The tids are zero here because non-leaf pages do not have transaction
	// visibility for their nodes.
	mut pointers := []PageObject{}
	for i, group in groups {
		mut buf := new_empty_bytes()
		buf.write_i32(page_numbers[i])
		pointers << new_page_object(group[0].key.clone(), 0, 0, buf.bytes())
	}

	// If this was the root, we're going to need to create a new root.
	if path.len == 1 {
		mut root := new_page(kind_not_leaf, p.page_size)
		for pointer in pointers {
			root.add(pointer)!
		}

		new_root_page := p.append_page(root)!
		p.pager.set_root_page(new_root_page)!

		return
	}

	// Update the page head, if the object was inserted at the start of the
	// left page. It doesn't matter if it was inserted at the start of another
	// page because those are always added to the parent non-leaf page.
	//
	// The parent's key for the left page may be older than the head of the
	// page, because removing objects from a page (see isolation_end) does not
	// update the parent. So we find it by the page number instead.
	mut parent_split := false
	if inserted_at == 0 {
		mut parent := p.pager.fetch_page(path[path.len - 2])!
		mut old_key := []u8{}
		for parent_object in parent.objects() {
			mut buf := new_bytes(parent_object.value)
			if buf.read_i32() == left_page_number {
				old_key = parent_object.key.clone()
				break
			}
		}
		parent_split = p.replace_pointer(path[..path.len - 1], mut parent, old_key,
			pointers[0])!
	}

	// Register each new page with the parent of the page before it. Adding a
	// page (or replacing the pointer above) can split the parent, so the path
	// to the page before it has to be found again.
	mut previous_path := path.clone()
	for i in 1 .. pointers.len {
		if i > 1 || parent_split {
			search_path, _ := p.search_page(pointers[i - 1].key)!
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
// split. is_append is true when the new object is after all of the others of
// the same table or index (see is_same_key_space).
//
// When it is, the earlier pages are filled as much as possible, because the
// keys are probably sequential (such as a row ID), so the next object is
// added after it again, and the left page wouldn't get any more objects.
//
// Otherwise, they're divided in half (by size), so that both pages have room
// for more objects. Filling the left page here would leave the right page with
// only the objects that didn't fit (often only one), and the next object added
// to the left page splits it again. With keys in a random order (such as an
// index on a column that isn't sequential) the pages end up mostly empty, and
// the file many times larger than it needs to be.
fn (p Btree) split_objects(objects []PageObject, is_append bool) [][]PageObject {
	if !is_append {
		if groups := p.split_objects_in_half(objects) {
			return groups
		}
	}

	return p.fill_objects(objects)
}

// is_same_key_space is true when both keys are of the same kind of object for
// the same table or index (or other object), such as the rows of a table, or
// the entries of an index. Every key starts with its kind (one byte) and the
// ID it belongs to (eight bytes), see row_key_prefix and index_entry_prefix.
// All of the B-tree is in one tree, so the rows of a table are usually followed
// by the objects of another table, even when they're added in order.
fn is_same_key_space(a []u8, b []u8) bool {
	n := 9
	if a.len < n || b.len < n {
		return false
	}

	return a[..n] == b[..n]
}

// split_objects_in_half divides the objects into two pages that are as close
// to the same size as possible. It's none when they can't be divided into two
// pages (such as when some objects are large), so fill_objects is used
// instead.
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

// fill_objects divides the objects (which are in order) into as few pages as
// possible, filling each page before starting the next.
//
// Usually this is two pages, but it can be three. Two versions of the same key
// must be on the same page, so when they don't fit with the objects before
// them they start a new page, and the objects after them may need another.
fn (p Btree) fill_objects(objects []PageObject) [][]PageObject {
	max_allowed_in_page := p.max_allowed_in_page()
	mut groups := [][]PageObject{}
	mut group := []PageObject{}
	mut consumed := 0
	for object in objects {
		object_size := object.length()
		if group.len > 0 && consumed + object_size > max_allowed_in_page {
			// Two versions of the same key (see the caveats at the top of the
			// file) must stay on the same page. Otherwise, once the expired
			// version is removed, the parent's key for the next page is a key
			// that is still in the previous page and searching for it finds the
			// wrong page.
			last := group.last()
			if group.len > 1 && compare_bytes(last.key, object.key) == 0
				&& last.length() + object_size <= max_allowed_in_page {
				groups << group[..group.len - 1]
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
// page in path (the page before the new one), splitting the parent if needed.
// The page before must not be the root.
fn (mut p Btree) add_page_pointer(path []int, pointer PageObject) ! {
	// The non-leaf pages only contain page pointers, so the objects are
	// usually quite small. However, they are not a fixed size because the
	// keys can be variable length.
	mut parent := p.pager.fetch_page(path[path.len - 2])!
	if parent.used > p.page_size - pointer.length() {
		p.split_page(path[..path.len - 1].clone(), parent, pointer, kind_not_leaf)!
	} else {
		parent.add(pointer)!
		p.store_page(path[path.len - 2], parent)!
	}
}

fn (p Btree) new_range_iterator(min []u8, max []u8) PageIterator {
	return PageIterator{
		btree: p
		min:   min
		max:   max
	}
}

// expire will set the deleted transaction ID for the key, effectively making
// the object invisible to the current transaction. The page modified will be
// returned, or -1 if the object does not exist.
fn (mut p Btree) expire(key []u8, tid u64, xid u64) !int {
	// Find the page that will contain the key, if it exists.
	mut path, _ := p.search_page(key)!
	page_number := path[path.len - 1]

	mut page := p.pager.fetch_page(page_number)!

	old := page.get(key, tid)
	if page.expire(key, tid, xid)! {
		p.mark_written_key(key.bytestr())
		p.store_page(page_number, page)!
		p.record_undo(.expired, old)
		return page_number
	}

	return -1
}

// replace_value changes the value of an existing object, without changing its
// tid or xid. The new value must be the same size, so that it fits in the page.
fn (mut p Btree) replace_value(obj PageObject, value []u8) ! {
	path, _ := p.search_page(obj.key)!
	page_number := path[path.len - 1]
	mut page := p.pager.fetch_page(page_number)!
	if !page.delete(obj.key, obj.tid) {
		return sqlstate_xx001('object does not exist: ${obj.key.bytestr()}')
	}

	page.add(PageObject{obj.key, value, false, obj.tid, obj.xid})!
	p.store_page(page_number, page)!
}

// store_leaf stores a leaf page (at the end of path, see search_page) that
// objects were removed from. When it has no objects left it's removed from the
// B-tree instead, and put on the free list (see free_path), so that the file
// doesn't keep growing when rows are deleted and others are added. When it's
// less than a quarter full, it's merged with the page next to it if they fit in
// one page (see merge_leaf). The root page is always kept.
fn (mut p Btree) store_leaf(path []int, page Page) ! {
	if path.len > 1 {
		if page.used == page_header_size {
			return p.free_path(path)
		}

		if page.used < p.page_size / 4 && p.merge_leaf(path, page)! {
			return
		}
	}

	p.store_page(path.last(), page)!
}

// merge_leaf moves the objects of a leaf page (at the end of path, which hasn't
// been stored yet) into the page before it with the same parent, or the objects
// of the page after it into it when it's the first page of its parent. Then the
// page that's left empty is freed (see free_path). The keys only move to an
// earlier page, so the pointers in the parent are still the lower bound of
// each page. It returns false when the objects don't fit in one page.
fn (mut p Btree) merge_leaf(path []int, page Page) !bool {
	page_number := path.last()
	parent := p.pager.read_page(path[path.len - 2])!
	pointers := parent.objects().map(page_pointer(it))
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

	for object in right.objects() {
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
// (see Pager.free_page), and removes the pointer to it from its parent. A parent
// that's left without any pointers is removed as well, except for the root,
// which becomes an empty leaf page.
//
// The parent's key for a page is only a lower bound, so the pointers that are
// left don't need to change: a key that was in the removed page is now found in
// the page before it (or the first page).
fn (mut p Btree) free_path(path []int) ! {
	page_number := path.last()
	p.pager.free_page(page_number)!
	p.mark_written_page(page_number)

	parent_number := path[path.len - 2]
	mut parent := p.pager.fetch_page(parent_number)!
	for object in parent.objects() {
		if page_pointer(object) == page_number {
			parent.delete(object.key.clone(), 0)
			break
		}
	}

	if parent.used > page_header_size {
		return p.store_page(parent_number, parent)
	}

	if path.len > 2 {
		return p.free_path(path[..path.len - 1])
	}

	p.store_page(parent_number, new_page(kind_leaf, p.page_size))!
}

fn (mut p Btree) record_undo(kind UndoKind, obj PageObject) {
	if p.undo.recording {
		// The undo log outlives the statement (see arena_pause).
		h := arena_pause()
		free_when_grown(mut p.undo.entries)
		p.undo.entries << UndoEntry{kind, own_copy(&obj)}
		arena_resume(h)
	}
}

// mark_written_page and mark_written_key remember what the statement wrote,
// which outlives it (see arena_pause).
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

// undo_to undoes every change in the undo log after position, newest first, and
// removes them from the log. Each object is found by its key, because a page
// split can move objects after they are changed. A page that's left without any
// objects is put on the free list (see store_leaf).
fn (mut p Btree) undo_to(position int) ! {
	p.undo.recording = false
	for i := p.undo.entries.len - 1; i >= position; i-- {
		entry := p.undo.entries[i]
		match entry.kind {
			.added {
				path, _ := p.search_page(entry.obj.key)!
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
	p.undo.entries.trim(position)
	p.undo.recording = true
}
