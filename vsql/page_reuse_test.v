module vsql

import os
import rand

// When a statement deletes rows, their pages become empty (or less than a
// quarter full). vsql puts these pages on the free list and uses them again
// (see Btree.store_leaf). Thus, if rows are deleted and other rows are added,
// the file does not continue to get larger. This is true in these conditions:
//
// - The new rows have the same keys as the deleted rows.
// - The new rows have keys after the deleted rows.
// - The new rows have keys in a random order.
// - Some of the old rows stay.
fn test_page_reuse() ! {
	rows := 1000
	rounds := 12
	for pattern in ['same', 'sequential', 'random', 'kept'] {
		file_name := 'test_page_reuse_${pattern}.vsql'
		if os.exists(file_name) {
			os.rm(file_name)!
		}

		rand.seed([u32(1736), 1])
		// The sizes below are for pages of 4 KiB.
		mut options := default_connection_options()
		options.page_size = 4096
		mut db := open_database(file_name, options)!
		db.query('CREATE TABLE t (id INT PRIMARY KEY, round INT, body VARCHAR(200))')!
		mut sizes := []i64{}
		mut used := map[int]bool{}
		for round in 0 .. rounds {
			if pattern == 'kept' {
				// Each 10th row stays, so the old pages are never empty.
				db.query('DELETE FROM t WHERE round < ${round} AND MOD(id, 10) <> 0')!
			} else {
				db.query('DELETE FROM t WHERE round < ${round}')!
			}

			mut values := []string{}
			for i in 0 .. rows {
				id := match pattern {
					'same' {
						i
					}
					'random' {
						mut id := rand.intn(1000000000)!
						for (id in used) {
							id = rand.intn(1000000000)!
						}
						used[id] = true
						id
					}
					else {
						round * rows + i
					}
				}
				values << "(${id}, ${round}, '${'x'.repeat(150)}')"
			}
			db.query('INSERT INTO t (id, round, body) VALUES ${values.join(', ')}')!
			sizes << os.file_size(file_name)
		}

		expected := if pattern == 'kept' { (rounds - 1) * rows / 10 + rows } else { rows }
		mut result := db.query('SELECT COUNT(*) FROM t')!
		count := result.next()?.get('COL1')!.int_value()
		assert count == expected, pattern
		db.close()

		// With keys in a random order, a new row often goes into the middle of a
		// full page. The page then becomes two pages that are each approximately
		// half full (see split_objects). Thus the pages have less data than in
		// the first rounds, until the number of pages becomes stable. From the
		// 11th round to at least the 40th, there are approximately 9% more pages
		// than in the third round.
		if pattern == 'kept' {
			// Only the rows that stay (100 each round, approximately 5 pages)
			// need more pages.
			assert sizes.last() - sizes[2] < (rounds - 3) * 10 * 4096, '${pattern}: ${sizes}'
		} else {
			assert sizes.last() <= sizes[2] * 11 / 10, '${pattern}: ${sizes}'
		}

		os.rm(file_name)!
	}
}

// The next page that vsql adds is the page that it put on the free list last
// (the newest first). This is the same for a file and for memory.
fn test_free_page_list() ! {
	mut pager := new_memory_pager()
	for _ in 0 .. 3 {
		pager.append_page(new_page(kind_leaf, 256))!
	}
	pager.free_page(0)!
	pager.free_page(2)!
	assert pager.first_free_page() == 2
	assert pager.append_page(new_page(kind_leaf, 256))! == 2
	assert pager.first_free_page() == 0
	assert pager.append_page(new_page(kind_leaf, 256))! == 0
	assert pager.first_free_page() == -1
	assert pager.append_page(new_page(kind_leaf, 256))! == 3
}
