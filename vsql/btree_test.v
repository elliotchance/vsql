// btree_test.v tests the B-tree in a file and in memory, with more data than
// the SQL tests can use.

module vsql

import os
import rand
import rand.config

// times is the number of times to run each test (the TIMES environment
// variable). When you change the B-tree (or something that can have an effect
// on it), use a higher value to test more. Use 10 or more (100 is best) before
// the final diff.
const times = os.getenv_opt('TIMES') or { '1' }.int()

fn test_btree_test() ! {
	// This test runs with each pager (file and memory), each blob size (below)
	// and different sizes of tree. Thus it tests many different conditions.
	blob_sizes := [
		// With 48, each page has space for several objects, and the B-tree
		// never uses blob storage.
		48,
		// With 148, each object is larger than half a page (120 bytes of the
		// 256), so the B-tree moves it to blob storage (two blob objects and a
		// fragment object).
		148,
		// With 348, each object is larger than a full page, so the B-tree
		// moves it to blob storage (four blob objects and a fragment object).
		348,
	]

	page_size := 256
	file_name := 'btree.vsql'

	for tt in 0 .. times {
		for size := 1; size <= 1000; size *= 10 {
			for blob_size in blob_sizes {
				if os.exists(file_name) {
					os.rm(file_name) or {}
				}

				init_database_file(file_name, page_size)!

				mut db_file := os.open_file('btree.vsql', 'r+') or { return err }
				mut file_pager := new_file_pager(mut db_file, page_size, 0, 3)!
				run_btree_test(mut file_pager, size, blob_size, page_size, true, true)!
				db_file.close()

				mut memory_pager := new_memory_pager()
				run_btree_test(mut memory_pager, size, blob_size, page_size, true, true)!
			}
		}
	}
}

fn run_btree_test(mut pager Pager, size int, object_size int, page_size int, randomize bool, run_validate bool) ! {
	transaction_id := u64(123)

	mut objs := []PageObject{len: size}
	for i in 0 .. objs.len {
		objs[i] = new_page_object('R${i:07d}'.bytes(), transaction_id, 0, []u8{len: object_size})
	}

	if randomize {
		rand.shuffle(mut objs, config.ShuffleConfigStruct{}) or { return err }
	}

	mut btree := new_btree(pager, page_size)
	mut expected_objects := 0
	for obj in objs {
		btree.add(obj)!
		expected_objects++

		if run_validate {
			total_found_objects := validate(mut pager)!
			assert total_found_objects == expected_objects
		}
	}

	mut all := []string{}
	for object in btree.new_range_iterator('R'.bytes(), 'S'.bytes()) {
		all << object.key.bytestr()
	}

	assert all.len == objs.len
	for i in 0 .. all.len {
		assert all[i] == 'R${i:07d}'
	}
}

fn visualize(mut p Pager) ! {
	println('\n=== VISUALIZE (root = ${p.root_page()}) ===')
	for i := 0; i < p.total_pages(); i++ {
		page := p.fetch_page(i)!

		match page.kind {
			kind_leaf {
				println('${i} (leaf, ${page.used} b used): ${strkeys(page)}')
			}
			kind_not_leaf {
				println('${i} (non-leaf, ${page.used} b used): ${strobjects(page)}')
			}
			else {
				panic(page.kind)
			}
		}
	}

	leaf_objects, non_leaf_objects := count(mut p)!

	println('total: ${leaf_objects} leaf objects + ${non_leaf_objects} non-leaf objects\n')
}

// validate makes sure that the tree is valid. It returns the number of objects
// in the leaf pages, without the blob objects and fragment objects.
fn validate(mut p Pager) !int {
	if p.total_pages() == 0 {
		return 0
	}

	_, _, total_objects := validate_page(mut p, p.root_page())!

	// Also make sure that no page is empty.
	for i := 0; i < p.total_pages(); i++ {
		page := p.fetch_page(i)!

		if page.is_empty() {
			panic('found empty page')
		}
	}

	return total_objects
}

// validate_page validates the page and the pages under it. It returns the
// smallest and largest keys of the leaf pages under it, and the number of
// objects in them (see validate).
fn validate_page(mut p Pager, page_number int) !([]u8, []u8, int) {
	page := p.fetch_page(page_number)!
	objects := page.objects()
	mut total_objects := 0

	// For each kind of page, the keys must be in order.
	mut min := objects[0].key.clone()
	for object in objects[1..] {
		assert compare_bytes(object.key, min) >= 0
		min = object.key.clone()
	}

	// For a non-leaf page, make sure that the child pages are valid, and agree
	// with the pointers. The key of a pointer is a lower bound of the keys
	// under it, and more than the keys under the pointer before it (see
	// separator_key).
	if page.kind == kind_not_leaf {
		mut smallest := []u8{}
		mut largest := []u8{}
		for i, object in objects {
			mut buf := new_bytes(object.value)
			object_value := buf.read_i32()
			child_smallest, child_largest, new_objects := validate_page(mut p, object_value)!
			total_objects += new_objects

			if compare_bytes(object.key, child_smallest) > 0 {
				panic('${object.key.bytestr()} in page ${page_number} points to ${object_value}, but child page has smaller key ${child_smallest.bytestr()}')
			}
			if i > 0 && compare_bytes(largest, object.key) >= 0 {
				panic('${object.key.bytestr()} in page ${page_number} is not more than ${largest.bytestr()} before it')
			}

			if i == 0 {
				smallest = child_smallest.clone()
			}
			largest = child_largest.clone()
		}

		return smallest, largest, total_objects
	}

	for obj in objects {
		// Ignore the blob objects and fragment objects.
		if obj.key[0] == `B` || obj.key[0] == `F` {
			continue
		}

		total_objects++
	}

	return objects[0].key.clone(), objects[objects.len - 1].key.clone(), total_objects
}

fn count(mut p Pager) !(int, int) {
	mut total_leaf_objects := 0
	mut total_non_leaf_objects := 0
	for i := 0; i < p.total_pages(); i++ {
		page := p.fetch_page(i)!

		match page.kind {
			kind_leaf {
				total_leaf_objects += page.keys().len
			}
			kind_not_leaf {
				total_non_leaf_objects += page.keys().len
			}
			else {
				panic(page.kind)
			}
		}
	}

	return total_leaf_objects, total_non_leaf_objects
}

fn strkeys(p Page) []string {
	mut keys := []string{}
	for object in p.objects() {
		if object.tid == 0 && object.xid == 0 {
			keys << object.key.bytestr()
		} else {
			keys << object.tid.str() + '/' + object.xid.str() + '-' + object.key.bytestr()
		}
	}

	return keys
}

fn strobjects(p Page) []string {
	mut keys := []string{}
	for object in p.objects() {
		mut buf := new_bytes(object.value)
		keys << '${object.key.bytestr()}:${buf.read_i32()}'
	}

	return keys
}

// The expire test does not have to test as much as the add test, because it
// does not remove keys. The pages do not change, except for the new versions.
//
// The test starts with a tree of 1000 objects. Then it makes two versions of
// some of the objects (as an UPDATE of the rows does), and makes sure that the
// objects and their tid and xid are correct.
fn test_btree_expire_test() ! {
	tid1 := u64(123) // the first transaction, which creates the data
	tid2 := u64(456) // the second transaction, which expires half of the data
	tid3 := u64(789) // the third transaction, which updates the other half

	page_size := 256
	file_name := 'btree.vsql'
	size := 1000

	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	init_database_file(file_name, page_size)!

	mut db_file := os.open_file('btree.vsql', 'r+') or { return err }
	mut file_pager := new_file_pager(mut db_file, page_size, 0, 3)!
	mut btree := new_btree(file_pager, page_size)

	// 1. Insert the keys. The add test already tests this part.
	mut objs := []PageObject{len: size}
	for i in 0 .. objs.len {
		objs[i] = new_page_object('R${i:07d}'.bytes(), tid1, 0, []u8{len: 48})
	}
	rand.shuffle(mut objs, config.ShuffleConfigStruct{}) or { return err }

	for obj in objs {
		btree.add(obj)!
	}

	// 2. Expire half of the objects, which are random objects in a random
	// order.
	for obj in objs[..objs.len / 2] {
		btree.expire(obj.key, tid1, tid2)!
	}

	// The number of objects stays the same. The test examines their tid and
	// xid at the end.
	mut total_leaf_objects, _ := count(mut file_pager)!
	assert total_leaf_objects == size
	validate(mut file_pager)!

	// 3. Add a new version of each object of the other half (in a random
	// order).
	for mut obj in objs[objs.len / 2..] {
		btree.expire(obj.key, tid1, tid3)!

		obj.tid = tid3
		btree.add(obj)!
	}

	// The number of objects increases by 50%.
	total_leaf_objects, _ = count(mut file_pager)!
	assert total_leaf_objects == size + (size / 2)
	validate(mut file_pager)!

	// Lastly, make sure that the tid and xid of each object are correct.
	mut created_by_tid1 := 0
	mut deleted_by_tid2 := 0
	mut created_by_tid3 := 0
	for object in btree.new_range_iterator('R'.bytes(), 'S'.bytes()) {
		if object.tid == tid1 {
			created_by_tid1++
		}
		if object.xid == tid2 {
			deleted_by_tid2++
		}
		if object.tid == tid3 {
			created_by_tid3++
		}
	}

	assert created_by_tid1 == size
	assert deleted_by_tid2 == size / 2
	assert created_by_tid3 == size / 2

	db_file.close()
}

fn test_big_btree_test() ! {
	page_size := 1024
	file_name := 'btree.vsql'

	if os.exists(file_name) {
		os.rm(file_name) or { return err }
	}

	init_database_file(file_name, page_size)!

	mut db_file := os.open_file('btree.vsql', 'r+') or { return err }
	mut file_pager := new_file_pager(mut db_file, page_size, 0, 3)!
	run_btree_test(mut file_pager, 100000, 48, page_size, false, false)!

	mut total_found_objects := validate(mut file_pager)!
	assert total_found_objects == 100000

	db_file.close()

	mut memory_pager := new_memory_pager()
	run_btree_test(mut memory_pager, 100000, 48, page_size, false, false)!

	total_found_objects = validate(mut memory_pager)!
	assert total_found_objects == 100000
}

// Keys of different lengths can make the new first key of a page longer than
// the key of the parent for it. Thus a change to the key of the parent can
// split the parent (#564).
fn test_btree_variable_length_keys() ! {
	for tt in 0 .. times * 20 {
		rand.seed([u32(tt), 564])
		mut pager := new_memory_pager()
		mut btree := new_btree(pager, 256)
		mut keys := map[string]bool{}
		for _ in 0 .. 300 {
			key := 'R' + rand.string_from_set('ab', rand.intn(40)!)
			if key in keys {
				continue
			}

			keys[key] = true
			btree.add(new_page_object(key.bytes(), 1, 0, []u8{len: rand.intn(400)!}))!
		}

		mut expected := keys.keys()
		expected.sort()
		mut all := []string{}
		for object in btree.new_range_iterator('R'.bytes(), 'S'.bytes()) {
			all << object.key.bytestr()
		}

		assert all == expected
	}
}

// If the keys come in a random order (such as an index on a column that is not
// sequential), the pages must not become almost empty. Keys that come in order
// fill the pages, even when the keys of a different table come after them.
fn test_btree_page_usage() ! {
	page_size := 1024
	n := 5000
	mut ids := []int{len: n, init: index}
	rand.seed([u32(1), 1712])
	rand.shuffle(mut ids)!

	for is_random in [false, true] {
		mut pager := new_memory_pager()
		mut btree := new_btree(pager, page_size)
		btree.add(new_page_object('T'.bytes(), 1, 0, []u8{}))!
		mut size := 0
		for i in 0 .. n {
			id := if is_random { ids[i] } else { i }
			mut key := new_empty_bytes()
			key.write_u8(`R`)
			key.write_u64(1)
			key.write_i64(id)
			object := new_page_object(key.bytes(), 1, 0, []u8{len: 20})
			size += object.length()
			btree.add(object)!
		}

		// The number of pages if each page is full.
		full := size / (page_size - page_header_size)
		if is_random {
			// After a split in half, a page is half full or more.
			assert pager.total_pages() < full * 2
		} else {
			// The count also includes the non-leaf pages.
			assert pager.total_pages() < full * 12 / 10
		}
	}
}

fn (p Page) is_empty() bool {
	return p.used == page_header_size
}

fn (p Page) keys() [][]u8 {
	mut keys := [][]u8{}
	for object in p.objects() {
		keys << object.key
	}

	return keys
}

// A small page puts the objects and their parts on many levels. Both
// versions of each key must be on the same leaf after pack. A search
// must find both of them with the same contents as before.
fn test_pack_versions_and_parts() ! {
	mut source := new_btree(new_memory_pager(), 256)
	for i in 0 .. 120 {
		key := 'R${i:04d}'.bytes()
		source.add(new_page_object(key, 1, 2, []u8{len: i % 67, init: u8(i)}))!
		source.add(new_page_object(key, 2, 0, []u8{len: 3 * i, init: u8(i + 1)}))!
	}

	mut out := new_memory_pager()
	mut iter := PageIterator{
		btree: source
		min:   [u8(0)]
		max:   [u8(255)]
		raw:   true
	}
	root, done := iter.pack(mut out, VacuumRun{})!
	assert done
	out.set_root_page(root)!
	assert validate(mut out)! == 240

	mut tree := new_btree(out, 256)
	for i in 0 .. 120 {
		key := 'R${i:04d}'.bytes()
		old := tree.get(key, 1)!
		assert old.xid == 2
		assert old.value == []u8{len: i % 67, init: u8(i)}
		current := tree.get(key, 2)!
		assert current.xid == 0
		value := if current.is_blob_ref { tree.read_blob(current)! } else { current }
		assert value.value == []u8{len: 3 * i, init: u8(i + 1)}
	}
}

// Two versions of the same key must stay on the same page, even when the new
// version exactly fills the page (#825).
fn test_btree_versions_exactly_fill_page() ! {
	page_size := 256
	mut btree := new_btree(new_memory_pager(), page_size)
	key := 'z'.bytes()
	mut remaining := page_size - page_header_size
	for name in ['a', 'b', 'c'] {
		object := new_page_object(name.bytes(), 1, 0, []u8{len: 30})
		btree.add(object)!
		remaining -= object.length()
	}
	old_version := new_page_object(key, 1, 0, []u8{len: 20})
	btree.add(old_version)!
	remaining -= old_version.length()

	new_version := new_page_object(key, 2, 0, []u8{len: remaining - page_object_prefix_length - key.len})
	assert new_version.length() == remaining
	btree.add(new_version)!

	assert btree.get(key, 1)!.tid == 1
	assert btree.get(key, 2)!.tid == 2
	assert btree.expire(key, 1, 2)! >= 0
}

// A third version of a key is a serialization failure, even when the page is
// full and must split (a split can put the versions on different pages).
fn test_btree_third_version_in_full_page() ! {
	page_size := 256
	mut btree := new_btree(new_memory_pager(), page_size)
	key := 'z'.bytes()
	mut remaining := page_size - page_header_size
	for object in [
		new_page_object('a'.bytes(), 1, 0, []u8{len: 30}),
		new_page_object('b'.bytes(), 1, 0, []u8{len: 30}),
		new_page_object(key, 1, 2, []u8{len: 20}),
		new_page_object(key, 2, 0, []u8{len: 20}),
	] {
		btree.add(object)!
		remaining -= object.length()
	}

	// Fill the remaining part of the page.
	filler := new_page_object('c'.bytes(), 1, 0, []u8{len: remaining - page_object_prefix_length - 1})
	assert filler.length() == remaining
	btree.add(filler)!

	btree.add(new_page_object(key, 3, 0, []u8{len: 20})) or {
		assert sqlstate_from_int(err.code()) == '40001'
		return
	}
	assert false, 'a third version was added'
}

fn test_separator_key() {
	assert separator_key('apple'.bytes(), 'mango'.bytes()) == 'm'.bytes()
	assert separator_key('mango'.bytes(), 'mangos'.bytes()) == 'mangos'.bytes()
	assert separator_key('mango'.bytes(), 'mangosteen'.bytes()) == 'mangos'.bytes()
	assert separator_key('/music/a/1.mp3'.bytes(), '/music/b/2.mp3'.bytes()) == '/music/b'.bytes()

	// Two versions of one key can be on different pages.
	assert separator_key('kiwi'.bytes(), 'kiwi'.bytes()) == 'kiwi'.bytes()
}
