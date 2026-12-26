// walk.v contains the iterator that reads a range of keys from the B-tree.

module vsql

struct PageIterator {
	// min and max are inclusive.
	min []u8
	max []u8
	// one_key is true when min and max are the same key. All of the versions
	// of a key are in one leaf (see the rules at the top of btree.v), the leaf
	// that search_page finds. Thus, the iterator stops at the end of the leaf,
	// and does not read the parent pages to find the next leaf.
	one_key bool
	// peek is true when the caller uses each object only until it changes the
	// B-tree. Then the iterator reads the pages with peek_page, so the pager
	// can still change them without a copy (see Pager).
	peek bool
	// reverse is true when the iterator returns the objects from max to min
	// (see prev).
	reverse bool
mut:
	// btree is the B-tree of the Storage (see Btree.free).
	btree &Btree = unsafe { nil }
	// leaf is the leaf page that the iterator reads now, and leaf_end is where
	// its objects end. The iterator reads only the objects that it returns, not
	// all of the objects of each page (a search for one key reads one page).
	leaf     Page
	leaf_end int
	// path has the page numbers from the root page to the leaf.
	// depth_iterator has a position for each page of path:
	//
	// - For a page before the leaf, it is the index of the pointer to the next
	//   page of path.
	// - For the leaf, it is the offset of the next object.
	path           []int
	depth_iterator []int
	// parents are the objects of the pages of path before the leaf. The
	// iterator keeps them, so it does not read them again when it goes to the
	// next leaf. It reads each one when it first needs it (see parent_len), so
	// parents can have fewer pages than path.
	parents [][]PageObject
	// pages_read is the number of pages of the B-tree that the iterator read
	// (leaf pages and other pages). It counts each page one time. It does not
	// count the blob objects of a large object again (see read_blob), because
	// they are in leaf pages of the B-tree.
	pages_read int
	// err is the error when the iterator cannot read a page. The error also
	// stops the iterator. A V iterator cannot return an error, so the caller
	// must examine err after the loop.
	err ?IError
	// offsets are the offsets of the objects of the leaf, when reverse is true.
	// The objects of a page do not have the same length. Thus, to go back, the
	// iterator must know where each object starts. For a reverse iterator, the
	// position of the leaf in depth_iterator is the number of offsets that it
	// did not return.
	offsets []int
}

// parent_len is the number of objects of the page at depth in path, which is
// not a leaf. If necessary, it reads the page (and each page before it in path
// that it did not read). It does not return the objects, because -autofree
// copies them and does not free the copy.
fn (mut iter PageIterator) parent_len(depth int) !int {
	iter.load_parents(depth)!
	return iter.parents[depth].len
}

// load_parents reads the objects of each page of path to depth that the
// iterator did not read.
fn (mut iter PageIterator) load_parents(depth int) ! {
	for iter.parents.len <= depth {
		mut objects := []PageObject{}
		(iter.read_page(iter.path[iter.parents.len])!).objects_in_place(mut objects)
		iter.parents << objects
	}
}

// read_page reads a page with peek_page if peek is true, or else with
// read_page.
fn (mut iter PageIterator) read_page(page_number int) !Page {
	return if iter.peek {
		iter.btree.pager.peek_page(page_number)!
	} else {
		iter.btree.pager.read_page(page_number)!
	}
}

// fail stops the iterator because of err (see PageIterator.err).
fn (mut iter PageIterator) fail(err IError) ?PageObject {
	iter.err = err
	return none
}

fn (mut iter PageIterator) next() ?PageObject {
	// The B-tree has no pages.
	if iter.btree.pager.total_pages() == 0 {
		return none
	}
	if iter.reverse {
		return iter.prev()
	}

	// The first call finds the leaf page that has min.
	if iter.path.len == 0 {
		iter.btree.search_page(iter.min, mut iter.path, mut iter.depth_iterator) or {
			return iter.fail(err)
		}
		iter.pages_read += iter.path.len

		// search_page does not return a position for the leaf, because it does
		// not search the leaf.
		iter.depth_iterator << 0

		// Go past the keys of this leaf that are before min. The keys of a page
		// are in order.
		iter.leaf = iter.read_page(iter.path[iter.path.len - 1]) or { return iter.fail(err) }
		iter.leaf_end = int(iter.leaf.used) - page_header_size
		mut offset := 0
		for offset < iter.leaf_end && iter.leaf.compare_key_at(offset, iter.min) < 0 {
			offset += iter.leaf.object_len(offset)
		}
		iter.depth_iterator[iter.depth_iterator.len - 1] = offset
	}

	if iter.one_key && iter.depth_iterator[iter.depth_iterator.len - 1] >= iter.leaf_end {
		return none
	}

	// After the last object of the leaf, go up to the first parent that has a
	// next pointer, and then down to the next leaf. A leaf can be empty, so
	// this can occur more than one time. For example, ROLLBACK removes objects
	// from a page, but it does not remove the page from the B-tree.
	for iter.depth_iterator[iter.depth_iterator.len - 1] >= iter.leaf_end {
		for {
			if iter.path.len == 1 {
				return none
			}

			// delete_last and pop, not slices. -autofree does not free a slice,
			// or the new buffer of a slice that grows.
			iter.path.delete_last()
			iter.depth_iterator.delete_last()
			for iter.parents.len > iter.path.len {
				objects := iter.parents.pop()
				_ = objects
			}
			iter.depth_iterator[iter.depth_iterator.len - 1]++

			if iter.depth_iterator[iter.depth_iterator.len - 1] < iter.parent_len(iter.path.len - 1) or {
				return iter.fail(err)
			} {
				break
			}
		}

		// Go down to the next leaf. A page in parents is not a leaf, so the
		// iterator does not read it again.
		for {
			depth := iter.path.len - 1
			if depth >= iter.parents.len {
				page := iter.read_page(iter.path[depth]) or { return iter.fail(err) }
				iter.pages_read++
				if page.kind != kind_not_leaf {
					// Only the iterator uses the page, so it does not copy the
					// objects.
					iter.leaf = page
					iter.leaf_end = int(page.used) - page_header_size
					break
				}
				mut objects := []PageObject{}
				page.objects_in_place(mut objects)
				iter.parents << objects
			}

			mut buf := new_bytes(iter.parents[depth][iter.depth_iterator[depth]].value)
			iter.path << buf.read_i32()
			iter.depth_iterator << 0
		}
	}

	offset := iter.depth_iterator[iter.depth_iterator.len - 1]
	o := iter.leaf.object_in_place(offset)
	iter.depth_iterator[iter.depth_iterator.len - 1] = offset + iter.leaf.object_len(offset)

	// Stop at the first key that is after max.
	if compare_bytes(o.key, iter.max) > 0 {
		return none
	}

	return iter.found(o)
}

// found is the object that the iterator returns. A large object is in blob
// objects, so the iterator reads them.
fn (mut iter PageIterator) found(o PageObject) ?PageObject {
	if o.is_blob_ref {
		return iter.btree.read_blob(o) or { return iter.fail(err) }
	}

	return o
}

// prev is next for a reverse iterator. It returns the objects in the reverse
// order of their keys, from max to min. The versions of a key are next to
// each other, so they are also in the reverse order. The caller examines
// each version, the same as for next.
fn (mut iter PageIterator) prev() ?PageObject {
	// The first call finds the leaf page that has max. The leaves after it
	// have only keys after max.
	if iter.path.len == 0 {
		iter.btree.search_page(iter.max, mut iter.path, mut iter.depth_iterator) or {
			return iter.fail(err)
		}
		iter.pages_read += iter.path.len
		iter.leaf = iter.read_page(iter.path[iter.path.len - 1]) or { return iter.fail(err) }
		iter.depth_iterator << iter.leaf_offsets()
	}

	// Before the first object of the leaf, go up to the first parent that has
	// a pointer before. Then go down to the last leaf of that pointer. A leaf
	// can be empty, so this can occur more than one time.
	for iter.depth_iterator[iter.depth_iterator.len - 1] == 0 {
		for {
			// The root has no parent. Then there is no leaf before this one.
			index := iter.depth_iterator[iter.depth_iterator.len - 2] or { return none }
			iter.path = iter.path[..iter.path.len - 1]
			iter.depth_iterator = iter.depth_iterator[..iter.depth_iterator.len - 1]
			if iter.parents.len > iter.path.len {
				iter.parents = iter.parents[..iter.path.len]
			}
			iter.depth_iterator[iter.depth_iterator.len - 1] = index - 1

			// parent reads the page, so that the loop below has it.
			iter.load_parents(iter.path.len - 1) or { return iter.fail(err) }
			if iter.depth_iterator[iter.depth_iterator.len - 1] >= 0 {
				break
			}
		}

		// Go down to the last leaf. A page in parents is not a leaf, so the
		// iterator does not read it again.
		for {
			depth := iter.path.len - 1
			if depth >= iter.parents.len {
				page := iter.read_page(iter.path[depth]) or { return iter.fail(err) }
				iter.pages_read++
				if page.kind != kind_not_leaf {
					iter.leaf = page
					iter.depth_iterator[depth] = iter.leaf_offsets()
					break
				}
				mut objects := []PageObject{}
				page.objects_in_place(mut objects)
				iter.parents << objects
				iter.depth_iterator[depth] = objects.len - 1
			}

			mut buf := new_bytes(iter.parents[depth][iter.depth_iterator[depth]].value)
			iter.path << buf.read_i32()
			iter.depth_iterator << 0
		}
	}

	position := iter.depth_iterator[iter.depth_iterator.len - 1] - 1
	iter.depth_iterator[iter.depth_iterator.len - 1] = position
	o := iter.leaf.object_in_place(iter.offsets[position])

	// Stop at the first key that is before min.
	if compare_bytes(o.key, iter.min) < 0 {
		return none
	}

	return iter.found(o)
}

// leaf_offsets sets offsets to the offsets of the objects of the leaf that
// are not after max, and returns how many there are.
fn (mut iter PageIterator) leaf_offsets() int {
	iter.offsets.clear()
	end := int(iter.leaf.used) - page_header_size
	mut offset := 0
	for offset < end && iter.leaf.compare_key_at(offset, iter.max) <= 0 {
		iter.offsets << offset
		offset += iter.leaf.object_len(offset)
	}

	return iter.offsets.len
}
