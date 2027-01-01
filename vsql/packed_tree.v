// packed_tree.v writes a B-tree from objects in key order.

module vsql

// PageAppender starts empty. A page is complete when the tree adds it.
// The page number stays the same.
interface PageAppender {
mut:
	append_page(page Page) !int
}

// PackedTree only keeps the last page of each level above the leaves.
// When a page is full, its pointer goes into the page one level up.
struct PackedTree {
	page_size int
mut:
	parents []Page
}

// pack copies the stored objects in order. It copies each part of a large
// object without the full value in memory. It returns the
// root page number and whether it finished.
fn (mut iter PageIterator) pack(mut out PageAppender, run VacuumRun) !(int, bool) {
	mut tree := PackedTree{
		page_size: iter.btree.page_size
	}
	mut leaf := new_page(kind_leaf, tree.page_size)
	mut lower := []u8{}
	mut previous := PageObject{}
	mut next := iter.next()
	for {
		if run.timed_out() {
			return 0, false
		}
		mut object := next or { break }
		next = iter.next()

		if active := run.active {
			if !iter.btree.copy_visible(object, active)! {
				continue
			}
			// A transaction on the source may have expired this version.
			// The copy has no such transaction.
			object.xid = 0
		}

		// Two versions of a key must stay together (see Btree.fill_objects).
		// Each object uses at most half of a page.
		mut space := object.length()
		if following := next {
			if run.active == none && following.key == object.key {
				space += following.length()
			}
		}
		if int(leaf.used) + space > tree.page_size {
			tree.write(mut out, *leaf, lower, 0, false)!
			leaf = new_page(kind_leaf, tree.page_size)
			lower = separator_key(previous.key, object.key)
		} else if leaf.used == page_header_size {
			lower = object.key.clone()
		}

		leaf.append_stored(object)
		previous = object
	}
	if err := iter.err {
		return err
	}

	if leaf.used == page_header_size {
		return 0, true
	}

	root := tree.write(mut out, *leaf, lower, 0, true)!
	return root, true
}

// write adds a page to the output. lower is the key of its pointer. Only
// a leaf can use a shorter key (see Btree.split_page). For the last page,
// write also adds the remaining parents and the root.
fn (mut tree PackedTree) write(mut out PageAppender, page Page, lower []u8, level int, last bool) !int {
	number := out.append_page(page)!
	if level == tree.parents.len {
		if last {
			return number
		}
		tree.parents << *new_page(kind_not_leaf, tree.page_size)
	}

	mut buf := new_empty_bytes()
	buf.write_i32(number)
	pointer := new_page_object(lower, 0, 0, buf.bytes())
	if int(tree.parents[level].used) + pointer.length() > tree.page_size {
		full := tree.parents[level]
		tree.write(mut out, full, full.object_key(0), level + 1, false)!
		tree.parents[level] = *new_page(kind_not_leaf, tree.page_size)
	}

	tree.parents[level].append_stored(pointer)
	if last {
		parent := tree.parents[level]
		return tree.write(mut out, parent, parent.object_key(0), level + 1, true)
	}
	return number
}
