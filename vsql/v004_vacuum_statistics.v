// v004_vacuum_statistics.v contains the statistics of the tables, which VACUUM
// ANALYZE collects while it reads the rows. The planner uses them to estimate
// the number of rows of each step of a plan (see estimate.v).

module vsql

import hash
import math

// statistics_sketch_size is the number of hashes that a DistinctSketch keeps.
const statistics_sketch_size = 256

// TableStatistics are the statistics of a table, from the last VACUUM ANALYZE
// of the table. They are stored in a Statistics Object (see
// statistics_key). The rows of the table can change after VACUUM ANALYZE,
// so they are only estimates.
struct TableStatistics {
mut:
	// rows is the number of rows (the versions that are not expired).
	rows i64
	// layout is the pages of the table. It is none in the statistics that an
	// older version of vsql saved, because it did not save it.
	layout ?TableLayout
	// columns are the statistics of each column, by the name of the column.
	columns map[string]ColumnStatistics
}

// TableLayout is how a table is kept in the B-tree of its file. pages is the
// number of leaf pages of the table. depth is the number of pages from the
// root of the B-tree to a leaf page. The planner uses them to estimate the
// pages that a step reads (see estimate_work).
struct TableLayout {
	pages i64
	depth int
}

// ColumnStatistics are the statistics of a column. has_range is true when the
// column is a number, and then min and max are its smallest and largest
// values (that are not NULL).
struct ColumnStatistics {
mut:
	nulls     i64
	distinct  i64
	has_range bool
	min       f64
	max       f64
}

// DistinctSketch estimates the number of distinct values. It keeps the
// smallest statistics_sketch_size hashes of the values, in order. When there
// are fewer distinct values than that, the number is exact. Otherwise, the
// hashes are spread evenly, so the largest hash that it keeps shows how many
// values there are. It needs the same memory for any number of rows.
//
// counts are the number of times that it saw each hash. A hash that it keeps
// was never smaller than the largest hash at an earlier time, so each count
// is exact (see population_estimate).
struct DistinctSketch {
mut:
	hashes []u64
	counts []int
}

fn (mut s DistinctSketch) add(h u64) {
	if s.hashes.len == statistics_sketch_size && h >= s.hashes.last() {
		return
	}

	mut low := 0
	mut high := s.hashes.len
	for low < high {
		middle := (low + high) / 2
		if s.hashes[middle] < h {
			low = middle + 1
		} else {
			high = middle
		}
	}
	if low < s.hashes.len && s.hashes[low] == h {
		s.counts[low]++
		return
	}

	s.hashes.insert(low, h)
	s.counts.insert(low, 1)
	if s.hashes.len > statistics_sketch_size {
		s.hashes.delete_last()
		s.counts.delete_last()
	}
}

fn (s DistinctSketch) estimate() i64 {
	if s.hashes.len < statistics_sketch_size {
		return s.hashes.len
	}

	fraction := f64(s.hashes.last()) / f64(max_u64)
	return i64(f64(statistics_sketch_size - 1) / fraction)
}

// population_estimate is the number of distinct values of all of the rows.
// The sketch saw the values of one row in each scale rows (see
// VacuumStatement.analyze_sample). A value that the sample has more than one
// time is probably in many rows. But each value that the sample has only one
// time can be one of many values that are not in the sample. Thus it
// multiplies the number of those values by the square root of scale. This is
// the GEE estimator of Charikar, Chaudhuri, Motwani and Narasayya (2000).
fn (s DistinctSketch) population_estimate(scale f64) i64 {
	seen := s.estimate()
	if scale <= 1 || s.hashes.len == 0 {
		return seen
	}

	// The hashes that it keeps are a random sample of the values that it saw.
	once := f64(s.counts.filter(it == 1).len) * f64(seen) / f64(s.hashes.len)
	return i64(math.round(math.sqrt(scale) * once + f64(seen) - once))
}

// StatisticsCollector collects the statistics of one table while VACUUM
// ANALYZE reads its rows (see VacuumAnalysis.leaf).
struct StatisticsCollector {
	table Table
	ids   &RowKeys = empty_row_keys
mut:
	rows int
	// decoded is the number of rows that the collector read the values of. A
	// row that is too large for a page (see "Blob Object") is counted, but its
	// values are not read.
	decoded  int
	nulls    []i64
	sketches []DistinctSketch
	ranges   []bool
	min      []f64
	max      []f64
}

fn new_statistics_collector(table Table) StatisticsCollector {
	n := table.columns.len
	return StatisticsCollector{
		table:    table
		ids:      table.column_keys()
		nulls:    []i64{len: n}
		sketches: []DistinctSketch{len: n}
		ranges:   []bool{len: n}
		min:      []f64{len: n}
		max:      []f64{len: n}
	}
}

// add adds a row (a version that is not expired) of the table.
fn (mut c StatisticsCollector) add(object PageObject) {
	c.rows++
	if object.is_blob_ref {
		return
	}

	c.decoded++
	row := new_row_from_bytes_with_ids(c.table, c.ids, object.value, object.tid)
	for i, value in row.data.values {
		if value.is_null {
			c.nulls[i]++
			continue
		}
		// A large value (see LargeValue) is not read only for the statistics.
		if !value.is_large {
			c.sketches[i].add(hash.sum64_string(value.str(), 0))
		}
		if value.typ.typ in statistics_range_types {
			number := value.as_f64() or { continue }
			if !c.ranges[i] || number < c.min[i] {
				c.min[i] = number
			}
			if !c.ranges[i] || number > c.max[i] {
				c.max[i] = number
			}
			c.ranges[i] = true
		}
	}
}

// statistics_range_types are the types that have a range (see
// ColumnStatistics).
const statistics_range_types = [SQLType.is_smallint, .is_integer, .is_bigint, .is_real,
	.is_double_precision, .is_numeric, .is_decimal, .is_decfloat]

// statistics are the statistics of the rows that the collector read. The
// NULLs of the rows that it did not read the values of (see decoded) are
// estimated from the rows that it did.
//
// scale is 1 when the collector read all of the rows of the table. For
// SAMPLE, it is the number of leaf pages of the table for each
// page that the collector read. The rows and NULLs are multiplied by it, and
// the distinct values are estimated (see population_estimate). A column has no
// more distinct values than rows that are not NULL.
fn (c StatisticsCollector) statistics(scale f64) TableStatistics {
	rows := i64(math.round(f64(c.rows) * scale))
	mut s := TableStatistics{
		rows: rows
	}
	for i, column in c.table.columns {
		mut nulls := c.nulls[i]
		if c.decoded > 0 && c.decoded < c.rows {
			nulls = nulls * c.rows / c.decoded
		}
		nulls = i64(math.round(f64(nulls) * scale))
		s.columns[column.name.sub_entity_name] = ColumnStatistics{
			nulls:     nulls
			distinct:  math.min(c.sketches[i].population_estimate(scale), rows - nulls)
			has_range: c.ranges[i]
			min:       c.min[i]
			max:       c.max[i]
		}
	}

	return s
}

// statistics_key is the key of the Statistics Object of a table: "A" and the
// table ID. See "Statistics Object" in the "File Format" docs.
fn statistics_key(table_id u64) []u8 {
	mut key := new_empty_bytes()
	key.write_u8(`A`)
	key.write_u64(table_id)

	return key.bytes()
}

fn (s TableStatistics) bytes() []u8 {
	mut b := new_empty_bytes()
	b.write_i64(s.rows)
	mut names := s.columns.keys()
	names.sort()
	b.write_i32(names.len)
	for name in names {
		column := s.columns[name] or { ColumnStatistics{} }
		b.write_string4(name)
		b.write_i64(column.nulls)
		b.write_i64(column.distinct)
		b.write_bool(column.has_range)
		b.write_f64(column.min)
		b.write_f64(column.max)
	}
	layout := s.layout or { TableLayout{} }
	b.write_i64(layout.pages)
	b.write_i32(layout.depth)

	return b.bytes()
}

fn new_table_statistics_from_bytes(data []u8) TableStatistics {
	mut b := new_bytes(data)
	mut s := TableStatistics{
		rows: b.read_i64()
	}
	count := b.read_i32()
	for _ in 0 .. count {
		name := b.read_string4()
		s.columns[name] = ColumnStatistics{
			nulls:     b.read_i64()
			distinct:  b.read_i64()
			has_range: b.read_bool()
			min:       b.read_f64()
			max:       b.read_f64()
		}
	}
	// The statistics of an older version of vsql end after the columns.
	if b.has_more() {
		s.layout = TableLayout{
			pages: b.read_i64()
			depth: b.read_i32()
		}
	}

	return s
}

// table_statistics returns the statistics of a table (and true), or false if
// VACUUM ANALYZE did not collect them. It reads them from the file if
// necessary (see LazySchema).
fn (f &Storage) table_statistics(table_id u64) !(TableStatistics, bool) {
	mut lazy := f.lazy
	if table_id !in lazy.statistics_tables {
		key := statistics_key(table_id)
		for object in f.read_visible_objects(key, key)! {
			lazy.statistics[table_id] = new_table_statistics_from_bytes(object.value)
		}
		lazy.statistics_tables[table_id] = true
	}

	if table_id in lazy.statistics {
		// A reference and a copy, because the cache owns the statistics, and
		// -autofree frees a copy of them and the result.
		statistics := unsafe { &lazy.statistics[table_id] }
		return TableStatistics{
			rows:    statistics.rows
			layout:  statistics.layout
			columns: statistics.columns.clone()
		}, true
	}

	return TableStatistics{}, false
}

// save_statistics replaces the statistics of a table. It is a new version,
// like a change to a table, so a ROLLBACK undoes it. It changes the schema, so
// that the other connections read the statistics again.
fn (mut f Storage) save_statistics(table_id u64, statistics TableStatistics) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := statistics_key(table_id)
	object := new_page_object(key, f.transaction_id, 0, statistics.bytes())
	if f.read_current_objects(key, key)!.len > 0 {
		f.btree.update(object)!
	} else {
		f.btree.add(object)!
	}
	f.save_schema()
	f.lazy.statistics[table_id] = statistics
	f.lazy.statistics_tables[table_id] = true
	f.schema_changed()!
}

// delete_statistics expires the statistics of a table that is dropped, if it
// has any.
fn (mut f Storage) delete_statistics(table_id u64) ! {
	key := statistics_key(table_id)
	for object in f.read_current_objects(key, key)! {
		f.btree.expire(object.key, object.tid, f.transaction_id)!
	}
	f.lazy.statistics.delete(table_id)
	f.lazy.statistics_tables[table_id] = true
}
