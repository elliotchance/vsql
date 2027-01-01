// page.v contains the operations on one page, such as to add and remove
// objects.

module vsql

import encoding.binary
import math

// The kinds of page are u8 constants, not an enum, because Page.kind is a u8
// (the same as in the file).
const kind_leaf = 0 // page contains only objects.

const kind_not_leaf = 1 // page contains only links to other pages.

// kind_free is a page on the free list (see Pager.free_page), which is not in
// the B-tree. It has no objects, but its kind is not kind_leaf, so vsql never
// reads it as an empty leaf page. Its data starts with the number of the next
// free page (i32), or -1 if there is no next free page.
const kind_free = 2

// page_object_prefix_length is the length of the fields of an object that have
// a fixed length (see PageObject.prefix_bytes). These fields are the length (4
// bytes), tid (8), xid (8), the length of the key (2) and is_blob_ref (1).
const page_object_prefix_length = 23

// page_object_tid_at and page_object_xid_at are the positions of the tid and
// xid in an object (see PageObject.prefix_bytes).
const page_object_tid_at = 4

const page_object_xid_at = 12

struct PageObject {
	// The key does not have to be unique in the page. The key and tid together
	// are unique. But a page can have a maximum of two versions of the same
	// key (see the caveats at the top of btree.v). The first byte of the key
	// is the kind of object (such as R for a row). Thus the objects of the
	// same kind are next to each other in the B-tree.
	key []u8
	// The value is the encoded data of the object.
	value []u8
	// When is_blob_ref is true, the value is always 5 bytes (see blob_info()).
	is_blob_ref bool
mut:
	// The tid is the transaction that created the object.
	tid u64
	// The xid is the transaction that deleted the object, or zero if no
	// transaction deleted it.
	xid u64
}

fn new_page_object(key []u8, tid u64, xid u64, value []u8) PageObject {
	return PageObject{key, value, false, tid, xid}
}

fn blob_object_key(key []u8, part int) []u8 {
	mut buf := new_empty_bytes()
	buf.write_u8(`B`)
	buf.write_u8s(key)
	buf.write_u8(`0`)
	buf.write_i32(part)

	return buf.bytes()
}

fn new_blob_object(key []u8, tid u64, xid u64, part int, value []u8) PageObject {
	return PageObject{blob_object_key(key, part), value, false, tid, xid}
}

fn fragment_object_key(key []u8) []u8 {
	mut buf := new_empty_bytes()
	buf.write_u8(`F`)
	buf.write_u8s(key)

	return buf.bytes()
}

fn new_fragment_object(key []u8, tid u64, xid u64, value []u8) PageObject {
	return PageObject{fragment_object_key(key), value, false, tid, xid}
}

fn new_reference_object(key []u8, tid u64, xid u64, blob_peices int, has_fragment bool) PageObject {
	mut buf := new_empty_bytes()
	buf.write_i32(blob_peices)
	buf.write_bool(has_fragment)

	return PageObject{key, buf.bytes(), true, tid, xid}
}

fn (o PageObject) length() int {
	return page_object_prefix_length + o.key.len + o.value.len
}

// blob_info is the number of blob objects and if there is a fragment object,
// from the value of a blob reference (is_blob_ref).
fn (o PageObject) blob_info() (int, bool) {
	mut buf := new_bytes(o.value)
	blob_peices := buf.read_i32()
	has_fragment := buf.read_bool()

	return blob_peices, has_fragment
}

// prefix_bytes is the start of an object in a page, before its value. It has
// the length of the object (see length), tid, xid, the length of the key, the
// key and is_blob_ref. The value is directly after it (see Page.add).
fn (o PageObject) prefix_bytes() []u8 {
	mut buf := new_bytes_with_capacity(page_object_prefix_length + o.key.len)
	buf.write_i32(o.length())
	buf.write_u64(o.tid)
	buf.write_u64(o.xid)
	buf.write_i16(i16(o.key.len))
	buf.write_u8s(o.key)
	buf.write_bool(o.is_blob_ref)

	return buf.bytes()
}

// bytes_range is the bytes from start to end of the object, as they are in a
// page (prefix, which is prefix_bytes, and then the value). It copies only the
// part of the prefix that is in the range. Thus, when Btree.add splits a long
// value into blob objects, it does not copy the full value.
fn (o PageObject) bytes_range(prefix []u8, start int, end int) []u8 {
	if start >= prefix.len {
		return o.value[start - prefix.len..end - prefix.len]
	}

	mut data := []u8{cap: end - start}
	data << prefix[start..math.min(end, prefix.len)]
	data << o.value[..math.max(end - prefix.len, 0)]

	return data
}

fn parse_page_object(data []u8) (int, PageObject) {
	// read_u8s copies the key and value, so data does not have to be a copy.
	mut buf := Bytes{
		data: data
	}
	total_len := buf.read_i32()
	tid := buf.read_u64()
	xid := buf.read_u64()
	key_len := buf.read_i16()
	key := buf.read_u8s(key_len)
	is_blob_ref := buf.read_bool()
	value := buf.read_u8s(total_len - page_object_prefix_length - key_len)

	return total_len, PageObject{key, value, is_blob_ref, tid, xid}
}

// page_header_size is the number of bytes at the start of a page that are for
// the page header, not for objects. See "Page" in the file format docs for the
// layout.
const page_header_size = 16

// max_page_size is the largest page possible, because Used in the page header
// is a u16.
const max_page_size = 65535

// check_page_size returns an error if a page cannot be page_size bytes.
fn check_page_size(page_size int) ! {
	if page_size <= page_header_size || page_size > max_page_size {
		return sqlstate_54000('page size ${page_size} must be more than ${page_header_size} and at most ${max_page_size} bytes')
	}
}

struct Page {
	kind u8 // kind_leaf, kind_not_leaf or kind_free.
mut:
	used u16  // number of bytes in use, with the header.
	data []u8 // len = page size - page_header_size
}

fn new_page(kind u8, page_size int) &Page {
	return &Page{
		kind: kind
		used: page_header_size // includes kind and self
		data: []u8{len: page_size - page_header_size}
	}
}

fn (p Page) page_size() int {
	return p.data.len + page_header_size
}

fn (mut p Page) update(old PageObject, tid u64) ! {
	old_versions := p.versions(old.key)
	match old_versions.len {
		1 {
			// If this transaction created the record, it replaces the record.
			// If not, there are two versions with the same tid, and a delete of
			// the expired version (see Page.delete) removes the two versions.
			if old_versions[0] == tid {
				p.delete(old.key, tid)
			} else {
				// Expire the existing record.
				p.expire(old.key, old_versions[0], tid)!
			}
		}
		2 {
			// Delete only the version of this transaction. If the delete
			// removes it, the add() after this also works. Thus a transaction
			// can update a record again.
			//
			// If the version is from a different transaction, the delete does
			// nothing. Then the add() after this fails with SQLSTATE 40001
			// (serialization failure).
			p.delete(old.key, tid)
		}
		else {
			// There are no versions. The add() after this adds the record.
		}
	}
}

// read_u16, read_u32 and read_u64 read a big endian number at offset. A search
// calls them for each object that it examines, so they are inline, unlike the
// functions of encoding.binary. If the number is not in the page (which occurs
// only if the page is damaged), the function of encoding.binary panics.
@[inline]
fn (p &Page) read_u16(offset int) int {
	in_page := offset >= 0 && offset <= p.data.len - 2
	value := if in_page { p.page_u16(offset) } else { binary.big_endian_u16_at(p.data, offset) }

	return int(value)
}

@[inline]
fn (p &Page) read_u32(offset int) u32 {
	in_page := offset >= 0 && offset <= p.data.len - 4

	return if in_page { p.page_u32(offset) } else { binary.big_endian_u32_at(p.data, offset) }
}

@[inline]
fn (p &Page) read_u64(offset int) u64 {
	return u64(p.read_u32(offset)) << 32 | u64(p.read_u32(offset + 4))
}

// page_u16 and page_u32 do not examine offset, so use read_u16 and read_u32.
@[direct_array_access; inline]
fn (p &Page) page_u16(offset int) u16 {
	return u16(p.data[offset]) << 8 | u16(p.data[offset + 1])
}

@[direct_array_access; inline]
fn (p &Page) page_u32(offset int) u32 {
	high := u32(p.data[offset]) << 24 | u32(p.data[offset + 1]) << 16

	return high | u32(p.data[offset + 2]) << 8 | u32(p.data[offset + 3])
}

// compare_key_at compares the key of the object at offset with key, like
// compare_bytes. But it does not make a slice of the key, because a search
// calls it for each key that it examines.
@[direct_array_access; inline]
fn (p &Page) compare_key_at(offset int, key []u8) int {
	key_len := p.read_u16(offset + 20)
	min := if key_len < key.len { key_len } else { key.len }
	if min > 0 {
		cmp := unsafe {
			int(C.memcmp(&u8(p.data.data) + offset + page_object_prefix_length - 1, key.data,
				u32(min)))
		}
		if cmp != 0 {
			return cmp
		}
	}

	return key_len - key.len
}

// object_len returns the length of the object at offset.
@[inline]
fn (p &Page) object_len(offset int) int {
	return int(p.read_u32(offset))
}

// object_tid returns the tid of the object at offset.
@[inline]
fn (p &Page) object_tid(offset int) u64 {
	return p.read_u64(offset + page_object_tid_at)
}

// object_key returns the key of the object at offset. It does not copy the
// key, so do not keep the key after a change to the page.
fn (p Page) object_key(offset int) []u8 {
	return p.data[offset + page_object_prefix_length - 1..page_object_value_at(p.data, offset) - 1]
}

// object_xid returns the xid of the object at offset, without reading the
// object.
@[inline]
fn (p &Page) object_xid(offset int) u64 {
	return p.read_u64(offset + page_object_xid_at)
}

// expired_objects are the objects of the page that xid expired (see
// Storage.isolation_end). It reads them in place (see object_in_place), and it
// does not read the other objects.
fn (p Page) expired_objects(xid u64) []PageObject {
	mut expired := []PageObject{}
	end := int(p.used) - page_header_size
	mut offset := 0
	for offset < end {
		if p.object_xid(offset) == xid {
			expired << p.object_in_place(offset)
		}
		offset += p.object_len(offset)
	}

	return expired
}

// has_object_of is true if the page has an object that was created or expired
// by the transaction.
fn (p Page) has_object_of(transaction_id u64) bool {
	end := int(p.used) - page_header_size
	mut offset := 0
	for offset < end {
		if p.object_tid(offset) == transaction_id || p.object_xid(offset) == transaction_id {
			return true
		}
		offset += p.object_len(offset)
	}

	return false
}

// schema_object_kinds are the kinds of the objects that Storage has in memory.
// After a rollback that removes or restores one, vsql must load the schema
// again (see load_schema).
//
// - T is a table, S is a schema, N is an index and W is a view.
// - A is a character set or a translation, and O is a collation.
// - K is a function, D is a domain, M is a distinct type and Y is a cast.
const schema_object_kinds = [u8(`T`), `S`, `N`, `W`, `A`, `O`, `K`, `D`, `M`, `Y`]

// unloaded_name_kinds are the kinds of the objects that can be temporary, but
// that Storage does not have in memory. A rollback that removes or restores one
// does not load the schema again. But it must increase Storage.schema_loads, so
// that publish_temporary_names finds the change.
//
// - Q is a sequence, H is a character set and U is a translation.
const unloaded_name_kinds = [u8(`Q`), `H`, `U`]

// has_schema_object_of is true if the page has an object of the schema (a
// table, view, index, name, collation, function, cast or the statistics of a table, see
// Storage.load_schema) that was created or expired by the transaction.
fn (p Page) has_schema_object_of(transaction_id u64) bool {
	end := int(p.used) - page_header_size
	mut offset := 0
	for offset < end {
		if (p.object_tid(offset) == transaction_id || p.object_xid(offset) == transaction_id)
			&& p.data[offset + page_object_prefix_length - 1] in schema_object_kinds {
			return true
		}
		offset += p.object_len(offset)
	}

	return false
}

// versions returns all versions of a record. The result will have 0, 1 or 2
// elements. The objects are in the order of their keys, so versions stops at the
// first key that is greater (the same as find, delete and expire).
fn (p Page) versions(key []u8) []u64 {
	mut versions := []u64{}
	end := int(p.used) - page_header_size
	mut offset := 0
	for offset < end {
		cmp := p.compare_key_at(offset, key)
		if cmp > 0 {
			break
		}
		if cmp == 0 {
			versions << p.object_tid(offset)
		}
		offset += p.object_len(offset)
	}

	return versions
}

// add puts the object in the page, in the order of the keys. It returns a
// SQLSTATE 40001 error if the page already has two versions of the key. Then
// the client must try the transaction again. The object must fit in the page.
// If not, add panics.
fn (mut p Page) add(obj PageObject) ! {
	// If there are two versions, one version is committed (all transactions
	// can see it). The other version is from a transaction that did not end
	// yet, and only that transaction can see it.
	//
	// A different transaction must not make a new version, because the two
	// transactions cannot both commit.
	//
	// The SQLSTATE 40001 tells the client to try the full transaction again.
	end := int(p.used) - page_header_size
	mut versions := 0
	mut at := 0
	for at < end {
		cmp := p.compare_key_at(at, obj.key)
		if cmp > 0 {
			break
		}
		if cmp == 0 {
			versions++
		}
		at += p.object_len(at)
	}
	if versions >= 2 {
		return sqlstate_40001('avoiding concurrent write on individual row')
	}

	p.insert_at(at, obj)
}

// append_stored copies an object that is already in key order. The source
// tree already checked the number of versions of its key.
fn (mut p Page) append_stored(obj PageObject) {
	p.insert_at(int(p.used) - page_header_size, obj)
}

// insert_at makes space at the byte offset at, and writes the object
// directly into the page (PageObject.prefix_bytes, then the value).
fn (mut p Page) insert_at(at int, obj PageObject) {
	len := obj.length()
	if int(p.used) + len > p.page_size() {
		panic('page cannot fit object of ${len} b in page using ${p.used} b')
	}

	end := int(p.used) - page_header_size
	if at < end {
		unsafe { vmemmove(&p.data[at + len], &p.data[at], end - at) }
	}
	binary.big_endian_put_u32_at(mut p.data, u32(len), at)
	binary.big_endian_put_u64_at(mut p.data, obj.tid, at + page_object_tid_at)
	binary.big_endian_put_u64_at(mut p.data, obj.xid, at + page_object_xid_at)
	binary.big_endian_put_u16_at(mut p.data, u16(obj.key.len), at + 20)
	key_at := at + page_object_prefix_length - 1
	unsafe { vmemcpy(&u8(p.data.data) + key_at, obj.key.data, obj.key.len) }
	p.data[key_at + obj.key.len] = u8(obj.is_blob_ref)
	unsafe { vmemcpy(&u8(p.data.data) + key_at + obj.key.len + 1, obj.value.data, obj.value.len) }

	p.used += u16(len)
}

// delete removes each object in the page that has the key and tid. It returns
// true if it removed an object, and false if there was no object to remove.
fn (mut p Page) delete(key []u8, tid u64) bool {
	mut end := int(p.used) - page_header_size
	mut offset := 0
	mut did_delete := false
	for offset < end {
		len := p.object_len(offset)
		cmp := p.compare_key_at(offset, key)
		if cmp > 0 {
			break
		}
		if cmp != 0 || p.object_tid(offset) != tid {
			offset += len
			continue
		}

		// Move the objects after it into its position.
		if offset + len < end {
			unsafe { vmemmove(&p.data[offset], &p.data[offset + len], end - offset - len) }
		}
		end -= len
		p.used -= u16(len)
		did_delete = true
	}

	return did_delete
}

// get returns a copy of the object that has the key and tid. If there is no
// object, the result is an object with an empty key.
fn (p Page) get(key []u8, tid u64) PageObject {
	offset := p.find(key, tid)
	if offset < 0 {
		return PageObject{}
	}
	_, object := parse_page_object(p.data[offset..])

	return object
}

// get_in_place is get, but the key and value of the object are part of the
// page (see objects_in_place).
fn (p Page) get_in_place(key []u8, tid u64) PageObject {
	offset := p.find(key, tid)
	return if offset < 0 { PageObject{} } else { p.object_in_place(offset) }
}

// find returns the offset of the object that has the key and tid, or -1 if
// there is no object.
fn (p Page) find(key []u8, tid u64) int {
	end := int(p.used) - page_header_size
	mut offset := 0
	for offset < end {
		cmp := p.compare_key_at(offset, key)
		if cmp > 0 {
			break
		}
		if cmp == 0 && p.object_tid(offset) == tid {
			return offset
		}
		offset += p.object_len(offset)
	}

	return -1
}

// expire sets the xid (the transaction that expired the object) of the object
// that has the key and tid. It returns true if it changed the page.
//
// If a different transaction already expired the object, expire cannot expire
// it again. A rollback of one of the transactions sets the xid to 0, and then
// the delete of the other transaction is gone too. Thus expire returns a
// SQLSTATE 40001, and the client tries the transaction again (the same as two
// writes in add()). An xid of 0 always works. A rollback or recovery uses it
// to make the object visible again.
fn (mut p Page) expire(key []u8, tid u64, xid u64) !bool {
	end := int(p.used) - page_header_size
	mut offset := 0
	mut modified := false
	for offset < end {
		cmp := p.compare_key_at(offset, key)
		if cmp > 0 {
			break
		}
		if cmp == 0 && p.object_tid(offset) == tid {
			object_xid := p.object_xid(offset)
			if xid != 0 && object_xid != 0 && object_xid != xid {
				return sqlstate_40001('avoiding concurrent write on individual row')
			}
			binary.big_endian_put_u64_at(mut p.data, xid, offset + page_object_xid_at)
			modified = true
		}
		offset += p.object_len(offset)
	}

	return modified
}

// objects_in_place puts the objects of the page into objects, and uses the
// memory of objects again. The key and value of each object are not copies.
// They are part of the page, so do not change the page while you use them. See
// PageObject.prefix_bytes for the layout.
fn (p Page) objects_in_place(mut objects []PageObject) {
	objects.clear()
	end := int(p.used) - page_header_size

	// Count the objects first. Thus objects grows only one time, and does not
	// double its size again and again.
	mut count := 0
	mut offset := 0
	for offset < end {
		count++
		offset += p.object_len(offset)
	}
	if objects.cap < count {
		objects = []PageObject{cap: count}
	}

	offset = 0
	for offset < end {
		objects << p.object_in_place(offset)
		offset += p.object_len(offset)
	}
}

// object_in_place is the object at offset, which is part of the page (see
// objects_in_place).
fn (p Page) object_in_place(offset int) PageObject {
	total_len := p.object_len(offset)
	key_len := int(binary.big_endian_u16_at(p.data, offset + 20))
	key_at := offset + page_object_prefix_length - 1
	value_at := key_at + key_len + 1
	return PageObject{
		key:         p.data[key_at..value_at - 1]
		value:       p.data[value_at..offset + total_len]
		is_blob_ref: p.data[value_at - 1] != 0
		tid:         binary.big_endian_u64_at(p.data, offset + page_object_tid_at)
		xid:         binary.big_endian_u64_at(p.data, offset + page_object_xid_at)
	}
}

fn (p Page) objects() []PageObject {
	mut objects := []PageObject{}
	mut n := 0

	for n < p.used - page_header_size {
		m, object := parse_page_object(p.data[n..])
		objects << object
		n += m
	}

	return objects
}

// page_object_value_at returns the position of the value of the object at
// offset (see the layout in PageObject.prefix_bytes).
fn page_object_value_at(data []u8, offset int) int {
	key_at := offset + page_object_prefix_length - 1
	key_len := int(binary.big_endian_u16_at(data, key_at - 2))

	return key_at + key_len + 1
}

// find_pointer returns the index and page number of the last pointer in a
// non-leaf page that has a key that is not greater than key. If there is no
// such pointer, key is before the first page, so the result is the first
// pointer. It reads the objects in place, because each search calls it for each
// page.
fn (p Page) find_pointer(key []u8) (int, int) {
	end := int(p.used) - page_header_size
	mut offset := 0
	mut index := 0
	mut pointer_object := 0
	for i := 0; offset < end; i++ {
		if p.compare_key_at(offset, key) > 0 {
			break
		}

		index = i
		pointer_object = offset
		offset += p.object_len(offset)
	}
	pointer_at := page_object_value_at(p.data, pointer_object)

	return index, int(i32(binary.big_endian_u32_at(p.data, pointer_at)))
}

// head returns a copy of the first object in the page.
fn (p Page) head() PageObject {
	_, object := parse_page_object(p.data)

	return object
}
