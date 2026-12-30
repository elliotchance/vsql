// header.v contains the logic to read and write the page header of a file.

module vsql

import os

// header_size is the number of bytes reserved for the header at the start of
// the file. The header is always this size, regardless of the page size.
const header_size = 4096

// header_magic identifies a vsql database file. It is always the first 8 bytes
// of the file. The \r\n, \x1a and \n find files that a conversion of line
// endings damaged, or that a program read as text.
const header_magic = 'vsql\r\n\x1a\n'.bytes()

// file_format_version is the newest version of the file format that this
// version of vsql can read and write. See "Compatibility" in the "File Format"
// docs for how it relates to the read and write versions in the header.
//
// - Version 2 added indexes (see index_file_format_version).
// - Version 3 added the snapshots of REPEATABLE READ transactions (see
//   snapshot_file_format_version).
// - Version 4 added the binary string, large object, DECFLOAT and INTERVAL
//   types (see data_types_file_format_version).
// - Version 5 added views (see view_file_format_version).
// - Version 6 added the JSON type (see json_file_format_version).
// - Version 7 added a JSON in an index (see json_index_file_format_version).
// - Version 8 added SQL/JSON datetimes in a JSON value (see
//   json_datetime_file_format_version).
// - Version 9 added collations (see collation_file_format_version).
// - Version 10 added character sets (see character_set_file_format_version).
// - Version 11 added translations (see translation_file_format_version).
// - Version 12 added the default character set of a schema (see
//   schema_character_set_file_format_version).
// - Version 13 added SQL functions (see sql_function_file_format_version).
// - Version 14 added domains (see domains_file_format_version).
// - Version 15 added user-defined casts (see casts_file_format_version).
// - Version 16 added SQL procedures (see sql_procedure_file_format_version).
// - Version 17 added distinct types (see distinct_types_file_format_version).
const file_format_version = u16(17)

// oldest_file_format_version is the oldest version of the file format that
// vsql can open. A new file starts with this version (see new_header).
const oldest_file_format_version = u16(1)

// header_reserved_offset is where the reserved space of the header starts.
// Fields that are added to the header in the future must go in this space, and
// it must be zero until then.
const header_reserved_offset = 2108

// The Header contains important metadata about the database, and is always the
// first header_size bytes of the file. write_header encodes it and read_header
// decodes it. See "File Format" in the docs for the layout.
struct Header {
mut:
	// The read_version is the oldest file_format_version that can read this
	// file, and the write_version is the oldest file_format_version that can
	// change it. They stay at the same offset in every version of the format,
	// so that any version of vsql can check them.
	read_version  u16
	write_version u16
	// The schema_version increases by one for each change to the schema, such
	// as CREATE TABLE or DROP TABLE. A connection (even if it is the only
	// connection) reads the schema again only if the schema changed.
	schema_version int
	// The page_size is the size of each page in bytes. The default is 16384
	// bytes (see ConnectionOptions.page_size).
	page_size int
	// The root_page is the number of the page at the top of the B-tree. Page 0
	// is the first page after the header. When the root page splits or merges,
	// the root page can move to a different position in the file, but this
	// does not occur frequently.
	root_page int
	// The transaction_id is the last transaction ID that vsql issued. A new
	// transaction adds one to it, and uses the result. A new file starts with
	// 2, so the first transaction ID is 3. vsql does not issue the IDs 0, 1
	// and 2. The xid of an object is 0 when the object did not expire, and
	// vsql does not use 1 and 2.
	transaction_id u64
	// The row_id is the last row ID that was issued for a row in a table without
	// a PRIMARY KEY. Row IDs are never reused, even if the transaction that
	// used them is rolled back.
	row_id u64
	// active_transaction_ids are the IDs of the transactions that are active
	// (they started, but did not commit or roll back).
	active_transaction_ids TransactionIDs
	// The table_id is the last table ID that was issued. Table IDs are never
	// reused, so the key of a row has the ID of its table, not the name.
	table_id u64
	// The index_id is the last index ID that was issued. Like table IDs, index
	// IDs are never reused. Version 2 of the file format added it, in space
	// that was reserved (so it is zero in an older file).
	index_id u64
	// free_page is the first page of the free list (see Pager.free_page), or -1
	// when there are no free pages. The file has the page number plus one, so
	// a file from before the free list (where the value is zero) does not have
	// free pages.
	free_page int
	// reserved is the remaining part of the header. vsql writes it again
	// exactly as it read it. Thus, if a newer version of vsql added a field,
	// the field stays in the file, even if this version does not know it.
	reserved []u8
}

fn new_header(page_size int) Header {
	return Header{
		// Each field has a value here, even if the value is zero, to make the
		// defaults clear. All versions of vsql can read and change a new
		// file, until it uses a feature that needs a newer version (such as an
		// index).
		read_version:   oldest_file_format_version
		write_version:  oldest_file_format_version
		schema_version: 0
		page_size:      page_size
		root_page:      0
		// The first transaction ID is 3 (see Header.transaction_id).
		transaction_id: 2
		row_id:         0
		free_page:      -1
		reserved:       []u8{len: header_size - header_reserved_offset}
	}
}

// is_writable returns false if a newer version of vsql changed the file, and
// this version cannot safely change it after that.
fn (h Header) is_writable() bool {
	return h.write_version <= file_format_version
}

fn init_database_file(path string, page_size int) ! {
	fault_point('create_file')!
	header := new_header(page_size)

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

fn write_header(mut file os.File, header Header) ! {
	file.seek(0, .start) or { return sqlstate_58030('unable seek start: ${err}') }

	file.write(header.bytes()) or { return sqlstate_58030('unable to write header: ${err}') }
}
