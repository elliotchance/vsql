// header.v contains the logic to read and write the page header of a file.

module vsql

import os

// header_size is the number of bytes reserved for the header at the start of
// the file. The header is always this size, regardless of the page size.
const header_size = 4096

// header_magic identifies a vsql database file. It's always the first 8 bytes
// of the file. The \r\n, \x1a and \n catch files that have been damaged by
// line ending conversion or read as text.
const header_magic = 'vsql\r\n\x1a\n'.bytes()

// file_format_version is the newest version of the file format that this
// version of vsql can read and write. See "Compatibility" in the "File Format"
// docs for how it relates to the read and write versions in the header.
// Version 2 added indexes (see index_file_format_version), version 3 added the
// snapshots of REPEATABLE READ transactions (see snapshot_file_format_version),
// and version 4 added the binary string, large object, DECFLOAT and INTERVAL
// types (see data_types_file_format_version).
const file_format_version = u16(5)

// oldest_file_format_version is the oldest version of the file format that
// can still be opened. A new file starts with this version, see new_header.
const oldest_file_format_version = u16(1)

// header_reserved_offset is where the reserved space of the header starts.
// Fields that are added to the header in the future must go in this space, and
// it must be zero until then.
const header_reserved_offset = 2108

// The Header contains important metadata about the database and always occupies
// the first header_size bytes of the database. It's encoded by write_header and
// decoded by read_header, see "File Format" in the docs for the layout.
struct Header {
mut:
	// The read_version is the oldest file_format_version that can read this
	// file, and the write_version is the oldest file_format_version that can
	// change it. They stay at the same offset in every version of the format,
	// so that any version of vsql can check them.
	read_version  u16
	write_version u16
	// The schema_version is incremented whenever there is a change to the
	// schema, such as creating or removing a table. This is an optimisation
	// that prevents connections (even if there is only one) from needing to
	// reread the schema if it has not changed.
	schema_version int
	// The page_size is always set to 4kb (4096 bytes). It's possible we can
	// make this configurable in the future, but for now changing it may break
	// stuff.
	page_size int
	// The root_page is the virtual page number (not including the header) of
	// the page that is the top of the B-tree. This may move around (potentially
	// anywhere in the file) as the root page needs to be divided or merged -
	// although this should be quite infrequent.
	root_page int
	// The transaction_id is the next transaction ID. This will be incremented
	// immediately after being accessed. The transaction ID starts at 2 because
	// there are two special values reserved:
	//
	//   0 indicates not set - specifically for expiries.
	//   1 indicates the frozen transaction.
	transaction_id u64
	// The row_id is the last row ID that was issued for a row in a table without
	// a PRIMARY KEY. Row IDs are never reused, even if the transaction that
	// used them is rolled back.
	row_id u64
	// active_transaction_ids maintains the transactions that are currently
	// in-flight.
	active_transaction_ids TransactionIDs
	// The table_id is the last table ID that was issued. Table IDs are never
	// reused, so rows are keyed by the table ID rather than its name.
	table_id u64
	// The index_id is the last index ID that was issued. Like table IDs, index
	// IDs are never reused. It was added in version 2 of the file format, in
	// space that was reserved (and so is zero in an older file).
	index_id u64
	// free_page is the first page of the free list (see Pager.free_page), or -1
	// when there are no free pages. It's stored as the page number plus one, so
	// that a file from before the free list (where it's zero) doesn't have any.
	free_page int
	// reserved is the rest of the header. It's written back exactly as it was
	// read, so that a version of vsql that doesn't know about a field added by
	// a newer version doesn't erase it.
	reserved []u8
}

fn new_header(page_size int) Header {
	return Header{
		// Set all default here - even if they are zero - to be explicit. A new
		// file can be read and changed by any version of vsql, until it uses a
		// feature that needs a newer version (such as an index).
		read_version:   oldest_file_format_version
		write_version:  oldest_file_format_version
		schema_version: 0
		page_size:      page_size
		root_page:      0
		// 2 is a reserved number for freezing rows, but the transaction_is is
		// always incremented before returning the next value.
		transaction_id: 2
		row_id:         0
		free_page:      -1
		reserved:       []u8{len: header_size - header_reserved_offset}
	}
}

// is_writable returns false if the file was changed by a newer version of vsql
// in a way that this version cannot safely change it.
fn (h Header) is_writable() bool {
	return h.write_version <= file_format_version
}

@[manualfree]
fn init_database_file(path string, page_size int) ! {
	header := new_header(page_size)
	defer {
		unsafe { header.reserved.free() }
	}

	mut tmpf := os.create(path) or { return sqlstate_58030('cannot create file ${path}: ${err}') }
	write_header(mut tmpf, header)!
	tmpf.close()
}

fn (h Header) bytes() []u8 {
	mut b := new_empty_bytes()
	b.write_u8s(header_magic)
	b.write_u16(h.read_version)
	b.write_u16(h.write_version)
	b.write_i32(h.schema_version)
	b.write_i32(h.page_size)
	b.write_i32(h.root_page)
	b.write_u64(h.transaction_id)
	b.write_u64(h.row_id)
	for tid in h.active_transaction_ids.tids {
		b.write_u64(tid)
	}
	b.write_u64(h.table_id)
	b.write_u64(h.index_id)
	b.write_i32(h.free_page + 1)

	b.write_u8s(h.reserved)

	return b.bytes()
}

fn new_header_from_bytes(data []u8) !Header {
	if data.len < header_size || data[..header_magic.len] != header_magic {
		return sqlstate_xx001('not a vsql database, or it was created by a version of vsql before the file format had a magic number')
	}

	mut b := new_bytes(data)
	b.set_pos(header_magic.len)

	read_version := b.read_u16()
	write_version := b.read_u16()
	if read_version > file_format_version {
		return sqlstate_0a000('database needs file format ${read_version} to be read, but this version of vsql only supports up to ${file_format_version}, upgrade vsql to open it')
	}
	if read_version < oldest_file_format_version {
		return sqlstate_0a000('database uses file format ${read_version}, which is older than this version of vsql supports (${oldest_file_format_version}), you will need to recreate it')
	}

	mut header := Header{
		read_version:   read_version
		write_version:  write_version
		schema_version: b.read_i32()
		page_size:      b.read_i32()
		root_page:      b.read_i32()
		transaction_id: b.read_u64()
		row_id:         b.read_u64()
	}
	for i in 0 .. header.active_transaction_ids.tids.len {
		header.active_transaction_ids.tids[i] = b.read_u64()
	}
	header.active_transaction_ids.update_end()
	header.table_id = b.read_u64()
	header.index_id = b.read_u64()
	header.free_page = b.read_i32() - 1
	header.reserved = b.read_u8s(header_size - header_reserved_offset)

	if header.page_size <= page_header_size || header.page_size > max_page_size {
		return sqlstate_xx001('invalid page size ${header.page_size}')
	}

	return header
}

fn read_header(mut file os.File) !Header {
	file.seek(0, .start) or { return sqlstate_58030('unable seek start: ${err}') }

	mut data := []u8{len: header_size}
	n := file.read(mut data) or { 0 }

	return new_header_from_bytes(data[..n])
}

// write_header frees the bytes it writes, since -autofree doesn't free an
// array that's passed straight to another function
// (https://github.com/vlang/v/issues/32980).
@[manualfree]
fn write_header(mut file os.File, header Header) ! {
	file.seek(0, .start) or { return sqlstate_58030('unable seek start: ${err}') }

	data := header.bytes()
	defer {
		unsafe { data.free() }
	}
	file.write(data) or { return sqlstate_58030('unable to write header: ${err}') }
}
