// v004_vacuum_sample.v contains VACUUM ANALYZE with SAMPLE, which
// is not part of the standard. It collects the statistics of the tables from
// only some of their leaf pages, so it is faster for a large table.

module vsql

import math
import time

// TableSample is the statistics of a table that VACUUM ANALYZE collected from
// some of its leaf pages, before it saves them.
struct TableSample {
	catalog    string
	table_id   u64
	statistics TableStatistics
}

// analyze_sample is VACUUM ANALYZE with SAMPLE. It collects the
// statistics of each table of the objects (all of the tables, if there are no
// objects) from percent of the leaf pages of the table (see sample_table). It
// does not calculate the space of the objects, because that needs all of the
// leaf pages. Thus VSQL.LAST_VACUUM_ANALYZE has no rows after it.
//
// TIMEOUT stops it before the next page. A table that it did not read all of
// the sample of keeps the statistics that it had. The other tables get their
// new statistics.
//
// The result is "VACUUM ANALYZE pages", the number of leaf pages that it read.
fn (stmt VacuumStatement) analyze_sample(mut conn Connection, elapsed_parse time.Duration, percent f64) !Result {
	t := start_timer()
	no_rows := [][]Value{}
	conn.set_last_vacuum(no_rows, true)

	run := VacuumRun{
		stmt:  stmt
		timer: t
	}
	mut read := 0
	mut samples := []TableSample{}
	targets := stmt.targets(mut conn)!
	defer {
		free_vacuum_targets(targets)
	}
	for target in targets {
		read += sample_target(mut conn, target, percent, run, mut samples)!
	}

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}
	for sample in samples {
		mut catalog := conn.catalog_for(Identifier{ catalog_name: sample.catalog })
		// A different connection can drop the table before the write
		// connection opens.
		if catalog.storage.tables.values().any(it.id == sample.table_id) {
			catalog.storage.save_statistics(sample.table_id, sample.statistics)!
		}
	}

	return new_result_msg('VACUUM ANALYZE ${read}', elapsed_parse, t.elapsed())
}

// sample_target samples each table of a target (see sample_table), while the
// file has a shared lock. It returns the number of leaf pages that it read.
fn sample_target(mut conn Connection, target VacuumTarget, percent f64, run VacuumRun, mut samples []TableSample) !int {
	mut catalog := conn.catalog_for(Identifier{ catalog_name: target.catalog })
	catalog.open_read_connection()!
	defer {
		catalog.release_read_connection()
	}

	mut read := 0
	for _, table in catalog.storage.tables {
		if !target.whole && 'TABLE ${table.id}' !in target.ids {
			continue
		}
		statistics, pages := sample_table(mut catalog.storage.btree, catalog.storage.header.active_transaction_ids,
			table, percent, run)!
		read += pages
		if s := statistics {
			samples << TableSample{target.catalog, table.id, s}
		}
	}

	return read
}

// sample_table collects the statistics of a table from percent of its leaf
// pages (see sample_positions). It finds the leaf pages from the pages above
// them (see Btree.leaf_pages), so it does not read the other leaf pages.
//
// The rows, NULLs and distinct values are estimated for all of the leaf pages
// (see StatisticsCollector.statistics). The smallest and largest values are
// only the ones that it read. It also returns the number of leaf pages that it
// read. The statistics are none when the TIMEOUT stopped it.
fn sample_table(mut btree Btree, active TransactionIDs, table Table, percent f64, run VacuumRun) !(?TableStatistics, int) {
	mut start := new_empty_bytes()
	start.write_u8(`R`)
	start.write_u64(table.id)
	mut end := new_empty_bytes()
	end.write_u8(`R`)
	end.write_u64(table.id + 1)

	// Locals, because -autofree does not free a call result that is an
	// argument or a loop container.
	first_key := start.bytes()
	last_key := end.bytes()
	leaves := btree.leaf_pages(first_key, last_key)!
	positions := sample_positions(leaves.len, percent)
	mut collector := new_statistics_collector(table)
	for i, position in positions {
		if run.timed_out() {
			return none, i
		}
		page := btree.pager.read_page(leaves[position])!
		objects := page.objects()
		for object in objects {
			// The first and last pages can have the keys of other objects.
			if compare_bytes(object.key, first_key) >= 0
				&& compare_bytes(object.key, last_key) < 0
				&& (object.xid == 0 || active.exists(object.xid)) {
				collector.add(object)
			}
		}
	}

	path := btree.search_path(first_key)!
	mut statistics := collector.statistics(f64(leaves.len) / f64(positions.len))
	statistics.layout = TableLayout{
		pages: i64(leaves.len)
		depth: path.len
	}

	return statistics, positions.len
}

// sample_positions are the positions of the pages that SAMPLE
// reads, of total pages, in order. It splits the pages into parts of 100 /
// percent pages, and takes one page from each part. The page is random, so
// that the sample does not follow a pattern of the rows (such as a column that
// is MOD of the primary key). But it is the same each time (see sample_mix),
// so that the statistics do not change if the rows do not change.
//
// The first and the last page are always in the sample. They have the rows
// with the smallest and the largest keys, which are often outside of the
// other pages of the sample.
fn sample_positions(total int, percent f64) []int {
	mut positions := [0]
	mut start := 0
	for i in 0 .. total {
		if math.floor(f64(i + 1) * percent / 100) > math.floor(f64(i) * percent / 100) {
			position := start + int(sample_mix(u64(i)) % u64(i - start + 1))
			if position > positions.last() {
				positions << position
			}
			start = i + 1
		}
	}
	if total - 1 > positions.last() {
		positions << total - 1
	}

	return positions
}

// sample_mix is a fixed random number for n (the SplitMix64 finalizer).
fn sample_mix(n u64) u64 {
	mut z := n + 0x9e3779b97f4a7c15
	z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ^ (z >> 27)) * 0x94d049bb133111eb
	return z ^ (z >> 31)
}

// leaf_pages are the page numbers of the leaf pages that can have keys from
// start to end (but not end), in order. It reads only the pages above the leaf
// pages.
fn (mut p Btree) leaf_pages(start []u8, end []u8) ![]int {
	mut pages := []int{}
	mut key := start.clone()
	for key.len > 0 && compare_bytes(key, end) < 0 {
		mut path := []int{}
		mut positions := []int{}
		p.search_page(key, mut path, mut positions)!
		if path.len < 2 {
			// The root is the only page.
			return [path.last()]
		}

		parent := (p.pager.read_page(path[path.len - 2])!).objects()
		for i in positions.last() .. parent.len {
			if i > positions.last() && compare_bytes(parent[i].key, end) >= 0 {
				return pages
			}
			pages << page_pointer(parent[i])
		}
		key = p.next_subtree(path, positions)!
	}

	return pages
}
