// large_value.v stores long character strings and binary strings outside of
// their row. Thus a read of a row (such as for a table scan) does not read
// them.

module vsql

import math

// If a character string or binary string is longer than the threshold (see
// large_value_threshold), the row has a reference to the string. The octets of
// the string are in chunks, in Large Value Objects (see large_value_key). If a
// row does not change, it keeps the same reference, so vsql does not copy the
// value.
//
// The reference is where the 4 byte length of the string would be. It has these
// fields:
//
// - large_value_marker (i32). A length cannot be negative, so the marker
//   identifies a reference.
// - The value ID (u64).
// - The length in octets (i32).
// - The length in characters (i32). For a binary string, it is the same as the
//   length in octets.
// - The size of each chunk (i32).
//
// Each value shows if it is in the row or if it is a reference. Thus the
// threshold (and the chunk size) can change, and the file format stays the
// same.
const large_value_marker = i32(-1)

// large_value_threshold is the maximum number of octets of a string that is in
// its row. It is a quarter of a page.
fn large_value_threshold(page_size int) int {
	return page_size / 4
}

// large_value_chunk_size is the maximum number of octets in each Large Value
// Object. With its prefix and key, an object is not larger than half a page.
// Two versions of an object must fit in one page (see Btree.add), so the
// B-tree does not move a chunk to blob storage.
fn large_value_chunk_size(page_size int) int {
	return (page_size - page_header_size) / 2 - page_object_prefix_length - large_value_key_length
}

const large_value_key_length = 21

// large_value_key is the key of a chunk of a large value: L, the table ID, the
// value ID and the chunk number.
fn large_value_key(table_id u64, value_id u64, chunk int) []u8 {
	mut key := new_empty_bytes()
	key.write_u8(`L`)
	key.write_u64(table_id)
	key.write_u64(value_id)
	key.write_i32(chunk)

	return key.bytes()
}

// LargeValue is a string value that is outside of its row. vsql reads the
// octets only when it needs them (see load), and then it keeps them.
@[heap]
struct LargeValue {
	table_id   u64
	value_id   u64
	octets     int
	characters int
	chunk_size int
mut:
	// storage is where vsql reads the value from. Storage.resolve_row sets it
	// when it reads the row.
	storage &Storage = unsafe { nil }
	loaded  bool
	data    string
}

// new_large_value is a Value that is a reference to a large value of type typ.
fn new_large_value(typ Type, lv &LargeValue) Value {
	return Value{
		typ:      typ
		is_large: true
		v:        InternalValue{
			large_value: voidptr(lv)
		}
	}
}

// large_value is the reference of a Value that is_large.
fn (v Value) large_value() &LargeValue {
	return unsafe { &LargeValue(v.v.large_value) }
}

// chunks is the number of Large Value Objects of the value.
fn (lv &LargeValue) chunks() int {
	return (lv.octets + lv.chunk_size - 1) / lv.chunk_size
}

// load is the octets of the value. It reads them the first time only.
fn (mut lv LargeValue) load() !string {
	lv.read_all()!

	return lv.data
}

// read_all reads the value from the storage, if load or read_all did not do it
// before.
fn (mut lv LargeValue) read_all() ! {
	if lv.loaded {
		return
	}

	mut buf := []u8{len: lv.octets}
	n := lv.read_at(0, mut buf)!
	lv.data = buf[..n].bytestr()
	lv.loaded = true
}

// read_at reads the octets from offset into buf, and returns how many it read
// (less than buf.len at the end of the value). It reads only the chunks that
// have these octets.
fn (mut lv LargeValue) read_at(offset i64, mut buf []u8) !int {
	if offset >= lv.octets || buf.len == 0 {
		return 0
	}
	end := math.min(i64(lv.octets), offset + buf.len)
	if lv.loaded {
		for i in offset .. end {
			buf[i - offset] = lv.data[i]
		}

		return int(end - offset)
	}

	first := int(offset / lv.chunk_size)
	last := int((end - 1) / lv.chunk_size)
	objects := lv.storage.read_large_value(lv.table_id, lv.value_id, first, last)!
	if objects.len != last - first + 1 {
		return sqlstate_0f001()
	}

	mut n := 0
	for object in objects {
		mut key := new_bytes(object.key[17..])
		chunk_start := i64(key.read_i32()) * lv.chunk_size
		from := math.max(offset, chunk_start)
		to := math.min(end, chunk_start + object.value.len)
		for i in from .. to {
			buf[i - offset] = object.value[i - chunk_start]
			n++
		}
	}

	return n
}

// read_large_value is the Large Value Objects of a value, from the chunk first
// to last. The chunks never change. Thus it reads them, even if they are not
// visible, because the reference to them is in a row that was visible. The
// file has no lock if vsql reads the value after the statement that read the
// row. Then read_large_value locks the file to read the chunks.
fn (mut f Storage) read_large_value(table_id u64, value_id u64, first int, last int) ![]PageObject {
	if !isnil(f.catalog) && f.catalog.path != ':memory:' && f.file_locks == 0 {
		f.catalog.open_read_connection()!
		defer {
			f.catalog.release_read_connection()
		}

		return f.raw_objects(large_value_key(table_id, value_id, first), large_value_key(table_id,
			value_id, last))
	}

	return f.raw_objects(large_value_key(table_id, value_id, first), large_value_key(table_id,
		value_id, last))
}

// write_large_value stores the octets of s as a new large value of the table,
// with the next value ID (value IDs and row IDs use the same counter). The
// first large value increases the Read Version and the Write Version, because
// older versions of vsql cannot read it.
fn (mut f Storage) write_large_value(table_id u64, s string, characters int) !&LargeValue {
	f.header.row_id++
	if f.header.read_version < data_types_file_format_version {
		f.header.read_version = data_types_file_format_version
	}
	if f.header.write_version < data_types_file_format_version {
		f.header.write_version = data_types_file_format_version
	}

	chunk_size := large_value_chunk_size(f.btree.page_size)
	lv := &LargeValue{
		table_id:   table_id
		value_id:   f.header.row_id
		octets:     s.len
		characters: characters
		chunk_size: chunk_size
		storage:    unsafe { &f }
		loaded:     true
		data:       s
	}

	for chunk in 0 .. lv.chunks() {
		start := chunk * chunk_size
		end := math.min(s.len, start + chunk_size)
		f.btree.add(new_page_object(large_value_key(table_id, lv.value_id, chunk),
			f.transaction_id, 0, s[start..end].bytes())) or {
			return err
		}
	}

	return lv
}

// expire_large_value expires the chunks of a value. Thus remove_expired
// removes them with the version of the row that had the value.
fn (mut f Storage) expire_large_value(lv &LargeValue) ! {
	for object in f.raw_objects(large_value_key(lv.table_id, lv.value_id, 0), large_value_key(lv.table_id,
		lv.value_id, max_i32))! {
		if object.xid == 0 {
			f.btree.expire(object.key, object.tid, f.transaction_id)!
		}
	}
}

// store_large_values is the row to write for table t. In this row, each string
// that is longer than the threshold is a reference to a large value. old is
// the version of the row that the new row replaces, if there is one. If a
// value was already a large value of the same column of old, it keeps the same
// reference. The other large values of old are not in use now, so
// store_large_values expires them.
fn (mut f Storage) store_large_values(r Row, t Table, old ?Row) !Row {
	threshold := large_value_threshold(f.btree.page_size)
	mut kept := map[u64]bool{}
	mut new_row := Row{
		...r
		data: r.data.clone()
	}
	for col in t.columns {
		if !col.typ.uses_string() {
			continue
		}

		name := col.name.sub_entity_name
		v := r.data.value(name)
		if v.is_null {
			continue
		}

		if v.is_large {
			lv := v.large_value()
			if old_row := old {
				old_value := old_row.data.value(name)
				if old_value.is_large && old_value.large_value().table_id == lv.table_id
					&& old_value.large_value().value_id == lv.value_id {
					kept[lv.value_id] = true
					continue
				}
			}
		}

		s := if v.is_large {
			mut lv := v.large_value()
			lv.load()!
		} else {
			v.string_value()
		}
		// A large value stays a large value, even if it is not longer than the
		// threshold now. If the threshold changes, vsql reads a short large
		// value the same way.
		if !v.is_large && s.len <= threshold {
			continue
		}

		characters := if col.typ.typ.is_string() { char_count(s) } else { s.len }
		lv := f.write_large_value(t.id, s, characters)!
		// A local, because -autofree does not free a call result that is an
		// argument (set copies it).
		large := new_large_value(v.typ, lv)
		new_row.data.set(name, large)
	}

	if old_row := old {
		f.expire_large_values(old_row, kept)!
	}

	return new_row
}

// expire_large_values expires each large value of the row, except the values
// in kept. The row is a version that vsql deletes or replaces.
fn (mut f Storage) expire_large_values(r Row, kept map[u64]bool) ! {
	for v in r.data.values {
		if v.is_large && !v.is_null && v.large_value().value_id !in kept {
			f.expire_large_value(v.large_value())!
		}
	}
}

// resolve_row makes the large values of a row (that vsql read from the
// storage) ready to read. vsql reads a CHARACTER LARGE OBJECT or BINARY LARGE
// OBJECT only when it needs it. But resolve_row reads each other string now,
// like a value in the row. It changes r, and does not return a copy, because
// -autofree does not free a copy that is used as the receiver of a call.
fn (mut f Storage) resolve_row(mut r Row) ! {
	f.resolve_row_unloaded(mut r, [])!
}

// resolve_row_unloaded is resolve_row, but it does not read a large value of
// a column where unloaded is true (see unloaded_columns). If vsql uses the
// value after all, string_value reads it then.
fn (mut f Storage) resolve_row_unloaded(mut r Row, unloaded []bool) ! {
	// The values are read by index, because the loop variable of "for v in"
	// is a copy with -autofree (see Value.clone), with a LargeValue of its own.
	for i in 0 .. r.data.values.len {
		if r.data.values[i].is_large && !r.data.values[i].is_null {
			mut lv := r.data.values[i].large_value()
			lv.storage = unsafe { &f }
			if r.data.values[i].typ.typ !in [.is_clob, .is_blob]
				&& (i >= unloaded.len || !unloaded[i]) {
				lv.read_all()!
			}
		}
	}
}

// octet_length is the length in octets of a character string or binary string.
// It does not read a large value.
fn (v Value) octet_length() int {
	if v.is_large {
		return v.large_value().octets
	}

	return v.string_value().len
}

// char_length is the length in characters of a character string. It does not
// read a large value.
fn (v Value) char_length() int {
	if v.is_large {
		return v.large_value().characters
	}

	return char_count(v.string_value())
}

// is_large_single_octet is true for a large value where each character is one
// octet (or a binary string). Thus the position of a character is the position
// of its octet. To find a character, vsql does not have to read the full
// value.
fn (v Value) is_large_single_octet() bool {
	return v.is_large && v.large_value().characters == v.large_value().octets
}

// octets is a part of a character string or binary string, from the octet
// start to end (exclusive). For a large value, it reads only the chunks that
// have these octets.
fn (v Value) octets(start int, end int) !string {
	if v.is_large {
		mut lv := v.large_value()
		mut buf := []u8{len: end - start}
		n := lv.read_at(start, mut buf)!

		return buf[..n].bytestr()
	}

	return v.string_value().substr(start, end)
}

// Lob reads a value of a CHARACTER LARGE OBJECT or BINARY LARGE OBJECT (or any
// other string), but not all of it at once. See Row.get_lob. You can read a
// value that is stored outside of its row until another transaction that
// changes the row commits, or the connection closes.
pub struct Lob {
	value Value
}

// len is the length of the value in octets.
pub fn (l Lob) len() i64 {
	if l.value.is_null {
		return 0
	}
	if l.value.is_large {
		return l.value.large_value().octets
	}

	return l.value.string_value().len
}

// read_at reads the octets of the value from offset into buf, and returns how
// many it read. That is less than buf.len at the end of the value. It loads
// only the part of the value that it reads.
pub fn (l Lob) read_at(offset i64, mut buf []u8) !int {
	if l.value.is_null {
		return 0
	}
	if l.value.is_large {
		mut lv := l.value.large_value()
		return lv.read_at(offset, mut buf)
	}

	s := l.value.string_value()
	if offset >= s.len {
		return 0
	}
	n := int(math.min(i64(buf.len), s.len - offset))
	for i in 0 .. n {
		buf[i] = s[int(offset) + i]
	}

	return n
}
