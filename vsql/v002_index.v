// v002_index.v contains CREATE INDEX and DROP INDEX, which are not part of the
// SQL standard (V002 and V003, see the SQL Flagger). It also contains how vsql
// changes the entries of each index when it writes rows.

module vsql

import time

// index_file_format_version is the Write Version that the first index sets in
// the file. An older version of vsql does not change the index when it changes
// a row. See "Compatibility" in the "File Format" docs.
const index_file_format_version = u16(2)

// json_index_file_format_version is the Read Version and the Write Version
// that the first index with a JSON column sets in the header (see
// Storage.create_index).
const json_index_file_format_version = u16(7)

// An Index is a copy of the values of some columns of a table, with the row ID
// of each row. The copy is in the order of those values. It is stored as an
// index object (the definition) and an index entry object for each row. See
// "File Format" in the docs.
pub struct Index implements IClone {
mut:
	// tid is the transaction ID that created this index.
	tid u64
	// id is unique for each index in the file, and vsql never uses it again.
	// The key of each entry starts with it (see index_entry_prefix).
	id u64
	// table_id is the id of the table. The key of the index has it (see
	// index_object_key).
	table_id u64
pub:
	// name includes the catalog and schema, which are always the same as the
	// table.
	name Identifier
	// table_name is the table that the index is on.
	table_name Identifier
	// columns are the columns of the table in the index, in order.
	columns []IndexColumn
	// unique is true for a UNIQUE index, where no two rows can have the same
	// values (unless any of them are NULL).
	unique bool
}

// An IndexColumn is a column of an Index.
pub struct IndexColumn {
pub:
	// name is the name of the column in the table.
	name string
	// desc is true when the values are in descending order (DESC).
	desc bool
}

// str returns the column as it is written in CREATE INDEX: its name
// (delimited), and DESC if it is in descending order.
pub fn (c IndexColumn) str() string {
	return if c.desc {
		'${delimit_identifier(c.name)} DESC'
	} else {
		delimit_identifier(c.name)
	}
}

// bytes is how the index is stored in the file: its CREATE INDEX statement,
// like:
//
//   CREATE UNIQUE INDEX "FOO_BAR" ON "PUBLIC"."FOO" ("BAR", "BAZ" DESC)
//
// The name has no schema, because an index is always in the schema of its
// table. vsql finds the table by the table ID in the key (see
// index_object_key), not by the name.
fn (i Index) bytes() []u8 {
	// A local, because -autofree does not free a call result that is a
	// receiver.
	definition := i.definition()
	return definition.bytes()
}

// definition is the CREATE INDEX statement, without the semicolon (see bytes).
// The parts are locals, because -autofree does not free every call result in
// an interpolation.
fn (i Index) definition() string {
	unique := if i.unique { 'UNIQUE ' } else { '' }
	name := delimit_identifier(i.name.entity_name)
	table := i.table_name.storage_sql()
	mut parts := []string{cap: i.columns.len}
	for j in 0 .. i.columns.len {
		parts << i.columns[j].str()
	}
	columns := parts.join(', ')

	return 'CREATE ${unique}INDEX ${name} ON ${table} (${columns})'
}

// str returns the CREATE INDEX statement, with the semicolon at the end. It is
// the same as the definition that is stored in the file.
pub fn (i Index) str() string {
	return i.definition() + ';'
}

// sort_key sorts indexes by the name of their table, then their name.
fn (i Index) sort_key() string {
	return '${i.table_name.entity_name}\0${i.name.entity_name}'
}

// index_object_key is the key of the definition of an index. The index objects
// of a table are in the range from index_object_key(table_id, 0) to
// index_object_key(table_id + 1, 0).
fn index_object_key(table_id u64, index_id u64) []u8 {
	mut key := new_empty_bytes()
	key.write_u8(`N`)
	key.write_u64(table_id)
	key.write_u64(index_id)

	return key.bytes()
}

// index_entry_prefix is the start of the key of every entry of an index. The
// entries are in the range from index_entry_prefix(id) to
// index_entry_prefix(id + 1).
fn index_entry_prefix(index_id u64) []u8 {
	mut key := new_empty_bytes()
	key.write_u8(`X`)
	key.write_u64(index_id)

	return key.bytes()
}

// entry_key is the key of the entry of a row (which has an id) in the index:
// the value of each column (see entry_values), and then the row ID.
fn (i Index) entry_key(t Table, row Row) ![]u8 {
	mut key := i.entry_values(t, row)!
	key << row.id

	return key
}

// entry_values is the start of the key of the entry of a row in the index,
// without the row ID. Each value is:
//
// - A byte that is 0 for NULL (which sorts before all other values, like
//   ORDER BY), or 1 for a value.
// - If the value is not NULL, the value written like a PRIMARY KEY (see
//   write_key_value).
//
// Each byte of a DESC column is inverted, so it sorts in the opposite order.
// The entries of rows with the same values start with the same bytes, because
// each value has a known length (see key_value_length).
fn (i Index) entry_values(t Table, row Row) ![]u8 {
	return i.entry_prefix(t, row, i.columns.len)
}

// entry_prefix is the start of the key of the entry of a row in the index. It
// has only the values of the first n columns (see entry_values). Each entry for
// a row with those values starts with it. row needs only those columns.
fn (i Index) entry_prefix(t Table, row Row, n int) ![]u8 {
	mut key := index_entry_prefix(i.id)
	// Index loops and locals, because -autofree does not free a call result
	// that is a loop container or that the code reads a field of.
	for c in 0 .. n {
		column := i.columns[c]
		value := row.data.value(column.name)
		mut part := new_empty_bytes()
		if value.is_null {
			part.write_u8(0)
		} else {
			part.write_u8(1)
			col := t.column(column.name)!
			write_key_value(mut part, value, col.typ.typ)
		}
		part_bytes := part.bytes()
		for b in part_bytes {
			key << if column.desc { ~b } else { b }
		}
	}

	return key
}

// entry_row_id is the row ID at the end of the key of an entry (see entry_key),
// after the value of each column.
fn (i Index) entry_row_id(t Table, key []u8) ![]u8 {
	prefix := index_entry_prefix(i.id)
	mut pos := prefix.len
	for column in i.columns {
		flip := if column.desc { u8(255) } else { u8(0) }
		is_null := key[pos] ^ flip == 0
		pos++
		if !is_null {
			pos += key_value_length(key[pos..], t.column_ref(column.name)!.typ.typ, flip)
		}
	}

	return key[pos..]
}

// key_value_length is the number of bytes at the start of key that
// write_key_value wrote for a value of type typ. key_value_length first does
// an xor of each byte of key with flip (see Index.entry_key).
fn key_value_length(key []u8, typ SQLType, flip u8) int {
	return match typ {
		.is_boolean {
			1
		}
		.is_smallint {
			2
		}
		.is_integer, .is_real {
			4
		}
		.is_bigint, .is_double_precision, .is_date, .is_time_with_time_zone,
		.is_time_without_time_zone, .is_timestamp_with_time_zone,
		.is_timestamp_without_time_zone, .is_interval_year_month, .is_interval_day_time {
			8
		}
		.is_numeric, .is_decimal, .is_decfloat {
			key_numeric_length(key, flip)
		}
		.is_binary, .is_varbinary, .is_blob {
			key_binary_length(key, flip)
		}
		.is_json {
			key_json_length(key, flip)
		}
		.is_character, .is_varchar, .is_clob {
			// A byte comes after each space. The byte is 1 only at the end (see
			// write_key_string).
			mut n := 0
			for {
				n++
				if key[n - 1] ^ flip == ` ` {
					n++
					if key[n - 1] ^ flip == 1 {
						break
					}
				}
			}
			n
		}
	}
}

// key_numeric_length is the number of bytes of a number at the start of key
// (see key_value_length). The key is the sign, and then (if the value is not
// zero) the exponent and each digit until a 0. For a negative number, these
// bytes are inverted. See write_key_numeric and write_key_decfloat.
fn key_numeric_length(key []u8, flip u8) int {
	sign := key[0] ^ flip
	if sign == 1 {
		return 1
	}

	end := if sign == 0 { u8(255) } else { u8(0) }
	mut n := 3
	for key[n] ^ flip != end {
		n++
	}

	return n + 1
}

// key_binary_length is the number of bytes of a binary string at the start of
// key (see key_value_length). FF comes after each X'00', and the end is 00 00
// (see write_key_binary).
fn key_binary_length(key []u8, flip u8) int {
	mut n := 0
	for {
		n++
		if key[n - 1] ^ flip == 0 {
			n++
			if key[n - 1] ^ flip == 0 {
				break
			}
		}
	}

	return n
}

// key_json_length is the number of bytes of a JSON value at the start of key
// (see key_value_length). The first byte is the kind of the value. An array
// and an object end with a 0 (see write_key_json).
fn key_json_length(key []u8, flip u8) int {
	match key[0] ^ flip {
		2 {
			return 1 + key_binary_length(key[1..], flip)
		}
		3 {
			// A datetime is 3 and 3, then a class and 8 bytes (see
			// write_key_json).
			if key[1] ^ flip == 3 {
				return 11
			}
			return 1 + key_numeric_length(key[1..], flip)
		}
		6 {
			mut n := 1
			for key[n] ^ flip != 0 {
				n += key_json_length(key[n..], flip)
			}
			return n + 1
		}
		7 {
			mut n := 1
			for key[n] ^ flip != 0 {
				n += key_binary_length(key[n..], flip)
				n += key_json_length(key[n..], flip)
			}
			return n + 1
		}
		else {
			// The SQL/JSON null, false and true.
			return 1
		}
	}
}

fn new_index_from_bytes(key []u8, data []u8, tid u64, table Table) !Index {
	stmt := parse_definition(data)!
	if stmt is CreateIndexStatement {
		mut buf := new_bytes(key[1..])
		table_id := buf.read_u64()

		return Index{
			tid:        tid
			id:         buf.read_u64()
			table_id:   table_id
			name:       Identifier{
				catalog_name: table.name.catalog_name
				schema_name:  table.name.schema_name
				entity_name:  stmt.index_name.entity_name
			}
			table_name: table.name
			columns:    stmt.columns
			unique:     stmt.unique
		}
	}

	return sqlstate_xx001('not an index definition: ${data.bytestr()}')
}

// table_indexes are the indexes of a table, sorted by name.
fn (f Storage) table_indexes(table_id u64) []Index {
	mut indexes := []Index{}
	for _, index in f.indexes {
		if index.table_id == table_id {
			indexes << index
		}
	}
	indexes.sort(a.name.entity_name < b.name.entity_name)

	return indexes
}

// load_indexes reads the indexes that the current transaction can see from the
// file, after vsql loads the tables. Call it only in an isolation block.
fn (mut f Storage) load_indexes() ! {
	// The definitions stay as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	// Keep the storage IDs of the tables, not copies of the tables (see
	// Storage.find_table).
	mut storage_ids := map[u64]string{}
	for storage_id, table in f.tables {
		storage_ids[table.id] = storage_id.clone()
	}

	f.save_schema()
	drop_map(mut f.indexes)
	f.indexes = map[string]Index{}
	for object in f.read_objects('N'.bytes(), 'O'.bytes())! {
		mut buf := new_bytes(object.key[1..])
		table_id := buf.read_u64()
		if table_id !in storage_ids {
			continue
		}
		table := f.find_table(storage_ids[table_id]) or { continue }
		index := new_index_from_bytes(object.key, object.value, object.tid, table)!
		f.indexes[index.name.storage_id()] = index
	}
}

// create_index adds the index (to table t), with an entry for each visible row.
// The caller must make sure that the table has no rows that are not visible
// (see has_concurrent_changes).
//
// If check_unique is true, and two rows have the same values (that are not
// NULL), a UNIQUE index fails, and create_index changes nothing. vsql does not
// check the index of a UNIQUE constraint here, because it checks the
// constraint (and a constraint can be DEFERRABLE).
fn (mut f Storage) create_index(definition Index, t Table, check_unique bool) ! {
	// The definitions stay as long as the catalog (see definitions_begin).
	arena_h := f.definitions_begin()
	defer {
		f.definitions_end(arena_h)
	}
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	mut rows := []Row{}
	mut seen := map[string]bool{}
	// Locals, because -autofree does not free a call result that is an
	// argument.
	rows_start := row_key_prefix(t.id)
	rows_end := row_key_prefix(t.id + 1)
	for object in f.read_objects(rows_start, rows_end)! {
		mut decoded := new_row_from_bytes(t, object.value, object.tid)
		f.resolve_row(mut decoded)!
		row := decoded.for_storage()
		if check_unique && definition.unique && !definition.has_null(row) {
			// A local, because -autofree does not free a call result that is
			// a receiver.
			entry := definition.entry_values(t, row)!
			values := entry.bytestr()
			if values in seen {
				return definition.unique_violation(t)
			}
			seen[values] = true
		}
		rows << row
	}

	// vsql never decreases the Write Version, also when the last index is
	// dropped.
	if f.header.write_version < index_file_format_version {
		f.header.write_version = index_file_format_version
	}

	// An older version cannot read the key of a JSON (see write_key_json) in
	// an index, but it can parse the definition of the index. Thus, the first
	// index that has a JSON column raises the Read Version and the Write
	// Version. The index of a UNIQUE constraint also does this, but it does not
	// need to, because an older version rejects the definition of its table.
	for column in definition.columns {
		if t.column_ref(column.name)!.typ.typ == .is_json {
			if f.header.read_version < json_index_file_format_version {
				f.header.read_version = json_index_file_format_version
			}
			if f.header.write_version < json_index_file_format_version {
				f.header.write_version = json_index_file_format_version
			}
		}
	}

	f.check_concurrent_name(`N`, definition.name)!

	f.header.index_id++
	index := Index{
		...definition
		tid:      f.transaction_id
		id:       f.header.index_id
		table_id: t.id
	}
	// Locals, because -autofree does not free a call result that is an
	// argument of a call that is an argument.
	object_key := index_object_key(t.id, index.id)
	object_value := index.bytes()
	object := new_page_object(object_key, f.transaction_id, 0, object_value)
	f.btree.add(object)!

	for row in rows {
		f.btree.add(new_page_object(index.entry_key(t, row)!, f.transaction_id, 0, []u8{}))!
	}

	// The index is a copy (in the definitions arena), because the names of the
	// definition can be in the arena of the statement. For example, the index
	// of a constraint that an INSERT creates (see constraint_index).
	f.save_schema()
	f.indexes[index.name.storage_id()] = own_copy(&index)
	f.schema_changed()!
}

// delete_index expires the definition and every entry of the index, like
// delete_table does for a table and its rows.
fn (mut f Storage) delete_index(index Index) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	object_key := index_object_key(index.table_id, index.id)
	f.btree.expire(object_key, index.tid, f.transaction_id)!
	// Locals, because -autofree does not free a call result that is an
	// argument.
	entries_start := index_entry_prefix(index.id)
	entries_end := index_entry_prefix(index.id + 1)
	f.expire_objects(entries_start, entries_end)!

	f.save_schema()
	f.indexes.delete(index.name.storage_id())
	f.schema_changed()!
}

// expire_objects expires each visible object from start to end (inclusive).
fn (mut f Storage) expire_objects(start []u8, end []u8) ! {
	// A local, because -autofree does not free the array of a for loop that
	// is a call result.
	objects := f.read_objects(start, end)!
	for object in objects {
		f.btree.expire(object.key, object.tid, f.transaction_id)!
	}
}

// add_index_entries adds the entry of a new row (or a new version of a row,
// which has an id) to each index of t. If the entry already exists, because
// the current transaction expired it, the entry gets a new version.
fn (mut f Storage) add_index_entries(t Table, row Row) ! {
	// A local, because -autofree does not free the array of a for-in over a call.
	table_indexes := f.table_indexes(t.id)
	for index in table_indexes {
		// Locals, because -autofree does not free a call result that is an
		// argument of a ! call.
		key := index.entry_key(t, row)!
		object := new_page_object(key, f.transaction_id, 0, []u8{})
		f.btree.update(object)!
	}
}

// delete_index_entries expires the entry of a row (which has an id) in each
// index of t.
fn (mut f Storage) delete_index_entries(t Table, row Row) ! {
	// A local, because -autofree does not free the array of a for-in over a call.
	table_indexes := f.table_indexes(t.id)
	for index in table_indexes {
		key := index.entry_key(t, row)!
		f.expire_objects(key, key)!
	}
}

// update_index_entries replaces the entry of the old version of a row with the
// entry of the new version (which has the same id). It does this in each index
// where the two entries are different. If they are the same, it does not change
// the entry.
fn (mut f Storage) update_index_entries(t Table, old Row, new Row) ! {
	// Locals and indexes, because -autofree does not free a call result or a
	// struct literal that is an argument, and copies each value of a for
	// loop.
	indexes := f.table_indexes(t.id)
	old_row := Row{
		...old
		id: new.id
	}
	for i in 0 .. indexes.len {
		old_key := indexes[i].entry_key(t, old_row)!
		new_key := indexes[i].entry_key(t, new)!
		if old_key != new_key {
			f.expire_objects(old_key, old_key)!
			object := new_page_object(new_key, f.transaction_id, 0, []u8{})
			f.btree.update(object)!
		}
	}
}

// has_null is true when a column of the index is NULL in row. A UNIQUE index
// can have many rows like that.
fn (i Index) has_null(row Row) bool {
	// Each value is a local, because -autofree does not free a call result
	// that the code reads a field of.
	for j in 0 .. i.columns.len {
		value := row.data.value(i.columns[j].name)
		if value.is_null {
			return true
		}
	}
	return false
}

// unique_violation is the error for a row that has the same values as another
// row of t in a UNIQUE index.
fn (i Index) unique_violation(t Table) IError {
	return sqlstate_23505('UNIQUE INDEX ${i.name.entity_name} on ${t.name}', i.name,
		t.name)
}

// check_unique_indexes returns an error if two rows of t (one of them in rows)
// have the same values in the columns of a UNIQUE index. It also returns
// an error if this can occur after a different transaction ends. A row with a
// NULL in one of the columns never conflicts.
//
// Like for check_unique_constraints, vsql writes the rows before this check,
// so UPDATE t SET u = u + 1 operates correctly. check_unique_constraints checks
// the index of a UNIQUE constraint.
fn (mut f Storage) check_unique_indexes(t Table, rows []Row) ! {
	if rows.len == 0 {
		return
	}

	// Indexes, because -autofree does not free a call result that is the
	// receiver of a call, or the result of filter() in a variable
	// (https://github.com/vlang/v/issues/33831), and it copies each element of
	// a for-in loop.
	indexes := f.table_indexes(t.id)
	for i in 0 .. indexes.len {
		if !indexes[i].unique || t.is_constraint_index(indexes[i]) {
			continue
		}
		for j in 0 .. rows.len {
			if f.has_duplicate_entry(indexes[i], t, rows[j], true)! {
				return indexes[i].unique_violation(t)
			}
		}
	}
}

// has_duplicate_entry is true when a different row of t (also a different new
// row) has an entry in the index with the same values as row. vsql already
// wrote row.
//
// It is an error if a different active transaction created or deleted such an
// entry, because the entry exists only if that transaction commits. If
// nulls_distinct is true, a row with a NULL in one of the columns never has a
// duplicate. If not, a NULL is the same as a different NULL. It reads only the
// entries with the same values.
fn (mut f Storage) has_duplicate_entry(index Index, t Table, row Row, nulls_distinct bool) !bool {
	if nulls_distinct && index.has_null(row) {
		return false
	}

	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	mut r := row
	r.object_key(t)!
	values := index.entry_values(t, r)!
	mut iter := f.btree.new_range_iterator(values, next_key(values))
	for {
		object := iter.next() or { break }

		// The entry of the row itself is not a duplicate.
		if object.key[values.len..] == r.id {
			continue
		}

		if f.is_concurrent_write(object) {
			return sqlstate_40001('avoiding concurrent write on individual row')
		}

		if object.xid == 0 {
			return true
		}
	}
	if err := iter.err {
		return err
	}

	return false
}

// is_constraint_index is true when the index is the index of a UNIQUE
// constraint of t, which has the same name. vsql creates and drops it with the
// constraint (see build_constraint_indexes).
fn (t Table) is_constraint_index(index Index) bool {
	// A local, because -autofree does not free a call result that is a
	// receiver.
	constraints := t.unique_constraints_to_check()
	return constraints.any(it.name == index.name.entity_name)
}

// constraint_index is the index of the UNIQUE constraint of t (see
// build_constraint_indexes). A table in a file from before indexes does not
// have this index until vsql needs it. Then vsql creates it.
fn (mut f Storage) constraint_index(t Table, constraint UniqueConstraint) !Index {
	name := t.constraint_identifier(constraint.name)
	return f.find_index(name.storage_id()) or {
		f.create_constraint_index(t, name, constraint.columns, true)!
	}
}

// foreign_key_index is the index that a FOREIGN KEY of t uses to find the rows
// that reference a row. It is the first index of t (by name) whose first
// columns are the columns of the FOREIGN KEY (in any order). Thus the entries
// of the rows that reference a row are together. All indexes are possible,
// also an index with more columns, the index of a UNIQUE constraint, or an
// index that was created after the FOREIGN KEY.
//
// A FOREIGN KEY does not need an index. Without an index, vsql reads all of
// the rows of t to find the rows that reference a row (see
// scan_referencing_rows). vsql does this only when a referenced row is
// deleted, or when its key changes.
fn (f Storage) foreign_key_index(t Table, key ForeignKey) ?Index {
	mut columns := key.columns.clone()
	columns.sort()
	// A local, because -autofree does not free the array of a for-in over a call.
	table_indexes := f.table_indexes(t.id)
	for index in table_indexes {
		if index.columns.len < columns.len {
			continue
		}

		// A push loop, because -autofree does not free a local from map()
		// (https://github.com/vlang/v/issues/34325).
		mut leading := []string{cap: columns.len}
		for i in 0 .. columns.len {
			leading << index.columns[i].name
		}
		leading.sort()
		if leading == columns {
			return index
		}
	}

	return none
}

// build_constraint_indexes creates an index for each UNIQUE constraint of a new
// definition of t (old is the old definition) that does not have an index. It
// also drops the index of each dropped constraint. With these indexes, vsql
// can check the constraints without a read of all of the rows of a table.
//
// A UNIQUE constraint has its own UNIQUE index, with the same name as the
// constraint. vsql drops the index with the constraint. A FOREIGN KEY does not
// get an index. It uses an index that has its columns (see foreign_key_index).
//
// A new UNIQUE constraint cannot have the same name as an index in the schema
// of the table, because its index needs the name.
fn (mut f Storage) build_constraint_indexes(old Table, t Table) ! {
	// Locals, because -autofree does not free a call result that is a
	// receiver or a loop container.
	old_constraints := old.unique_constraints_to_check()
	new_constraints := t.unique_constraints_to_check()
	for constraint in old_constraints {
		if new_constraints.any(it.name == constraint.name) {
			continue
		}

		name := t.constraint_identifier(constraint.name)
		if index := f.find_index(name.storage_id()) {
			f.delete_index(index)!
		}
	}

	for constraint in new_constraints {
		if !old_constraints.any(it.name == constraint.name) {
			f.create_constraint_index(t, t.constraint_identifier(constraint.name), constraint.columns,
				true)!
		}
	}
}

// create_constraint_index creates the index of a constraint of t (see
// build_constraint_indexes) and returns it. If a different active transaction
// wrote or deleted a row of t, it is an error. This is because the index
// cannot have the entry of that row.
fn (mut f Storage) create_constraint_index(t Table, name Identifier, columns []string, unique bool) !Index {
	if name.storage_id() in f.indexes {
		return sqlstate_42p07('index', name.str()) // duplicate index
	}

	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.check_concurrent_rows(t)!
	// A loop and a local, because -autofree does not free the result of a
	// map(), or a struct literal that is an argument.
	mut index_columns := []IndexColumn{cap: columns.len}
	for column in columns {
		index_columns << IndexColumn{
			name: column
		}
	}
	index := Index{
		name:       name
		table_name: t.name
		columns:    index_columns
		unique:     unique
	}
	f.create_index(index, t, false)!

	return f.find_index(name.storage_id()) or { Index{} }
}

// check_drop_index returns an error if the index is the index of a UNIQUE
// constraint of t, because a DROP INDEX cannot drop it (see
// build_constraint_indexes). A DROP INDEX can drop an index that a FOREIGN KEY
// uses (see foreign_key_index).
fn (f Storage) check_drop_index(t Table, index Index) ! {
	if t.is_constraint_index(index) {
		return sqlstate_2bp01('constraint ${requote_identifier(index.name.entity_name)} on ${t.name}')
	}
}

// has_concurrent_changes is true when a different active transaction changed
// the definition (or an index) of t, or wrote or deleted a row of t. Then vsql
// cannot create an index, because the index cannot have the rows that it
// cannot see.
fn (mut f Storage) has_concurrent_changes(t Table) !bool {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	return f.has_concurrent_objects(table_object_key(t.id), table_object_key(t.id))!
		|| f.has_concurrent_objects(index_object_key(t.id, 0), index_object_key(t.id + 1, 0))!
		|| f.has_concurrent_objects(row_key_prefix(t.id), row_key_prefix(t.id + 1))!
}

// check_indexes returns an error if an index has incorrect entries. An index
// must have exactly one entry for each visible row of its table, with the
// values of the row. The tests use it
// after each test, to find an index that vsql did not keep correct.
fn (mut conn Connection) check_indexes() ! {
	// It runs in the statement arena (with -d vsql_arena), as a statement does.
	if conn.arena_begin() {
		conn.check_indexes_in_arena() or {
			conn.arena_pop()
			e := conn.error_copy(err)
			conn.arena_release()
			return e
		}
		conn.arena_pop()
		conn.arena_release()
		return
	}
	conn.check_indexes_in_arena()!
}

fn (mut conn Connection) check_indexes_in_arena() ! {
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	for _, mut catalog in conn.catalogs {
		catalog.storage.check_indexes()!
	}
}

fn (mut f Storage) check_indexes() ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	for _, index in f.indexes {
		// Locals, because -autofree does not free a call result that is an
		// argument or the receiver of a call.
		table_id := index.table_name.storage_id()
		table := f.find_table(table_id) or {
			return sqlstate_xx001('index ${index.name} is on table ${index.table_name}, which does not exist')
		}
		expected := f.expected_index_entries(table, index)!
		actual := f.index_entries(index)!
		if actual != expected {
			return sqlstate_xx001('index ${index.name} has entries ${actual}, but the rows of ${table.name} need ${expected}')
		}
	}
}

// expected_index_entries is the key of the entry of each row of table in
// index, in hex and sorted (see check_indexes). The objects and keys are
// locals, because -autofree does not free a call result that is an argument,
// or the receiver of a call, or the list of a for-in loop.
fn (mut f Storage) expected_index_entries(table Table, index Index) ![]string {
	start := row_key_prefix(table.id)
	end := row_key_prefix(table.id + 1)
	objects := f.read_objects(start, end)!
	mut expected := []string{cap: objects.len}
	for i in 0 .. objects.len {
		mut decoded := new_row_from_bytes(table, objects[i].value, objects[i].tid)
		f.resolve_row(mut decoded)!
		row := decoded.for_storage()
		key := index.entry_key(table, row)!
		expected << key.hex()
	}
	expected.sort()

	return expected
}

// index_entries is the key of each entry of index, in hex (see check_indexes).
fn (mut f Storage) index_entries(index Index) ![]string {
	start := index_entry_prefix(index.id)
	end := index_entry_prefix(index.id + 1)
	objects := f.read_objects(start, end)!
	mut entries := []string{cap: objects.len}
	for i in 0 .. objects.len {
		entries << objects[i].key.hex()
	}

	return entries
}

// CREATE [UNIQUE] INDEX name ON table (column [ASC | DESC], ...)
//
// The index is in the schema of the table. Its name must be unique for the
// indexes of the schema. But a different kind of object, such as a table, can
// have the same name.
struct CreateIndexStatement {
	unique        bool
	index_name    Identifier
	table_name    Identifier
	columns       []IndexColumn
	if_not_exists bool // V002-03, an index that already exists is not an error
}

fn (stmt CreateIndexStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// vsql cannot create the index while a different transaction has changes
	// to the table that the index cannot see. Thus it waits for them to end.
	// Between each try, it unlocks the file, so the other transactions can
	// end.
	mut created := false
	for {
		result := stmt.create(mut conn)!
		if result.done {
			created = result.created
			break
		}

		conn.finish_write(false)!
		if t.elapsed() >= result.timeout {
			return sqlstate_55p03('cannot create index ${stmt.index_name.entity_name} while another transaction has changes to ${stmt.table_name}')
		}
		time.sleep(10 * time.millisecond)
	}

	return new_result_msg('CREATE INDEX ${int(created)}', elapsed_parse, t.elapsed())
}

// CreateIndexResult is the result of CreateIndexStatement.create. It is a
// struct, because -autofree does not free the locals of a function that has a
// multiple return.
struct CreateIndexResult {
	done    bool
	created bool
	timeout time.Duration
}

// create creates the index, and done and created are true. It can also return:
//
// - done and not created with IF NOT EXISTS, if an index with the same name
//   (in the schema of the table) exists. It does not check the remaining
//   statement.
// - not done (and the time to wait) when a different transaction has changes
//   to the table (see Storage.has_concurrent_changes). Then the statement did
//   not change data, but the file stays locked until finish_write.
fn (stmt CreateIndexStatement) create(mut conn Connection) !CreateIndexResult {
	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	table_name := conn.resolve_table_identifier(stmt.table_name, false)!
	mut catalog := conn.catalog_for(table_name)
	table := catalog.storage.table_named(table_name)
	// -autofree does not free a local that is an argument of a call.
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { table.free() }
			}
		}
	}

	name := Identifier{
		catalog_name: table_name.catalog_name
		schema_name:  table_name.schema_name
		entity_name:  stmt.index_name.entity_name
	}
	if name.storage_id() in catalog.storage.indexes {
		if stmt.if_not_exists {
			return CreateIndexResult{
				done: true
			}
		}

		return sqlstate_42p07('index', name.str()) // duplicate index
	}

	mut seen := map[string]bool{}
	for column in stmt.columns {
		// A large object has no order, so it cannot be in an index.
		//
		// ISO/IEC 9075-2:2023, 9.14, Ordering operations, Syntax Rules, 3
		typ := table.column_ref(column.name)!.typ
		if typ.typ in [.is_clob, .is_blob] {
			return sqlstate_42601('column ${requote_identifier(column.name)} in index ${name} cannot be a ${typ.typ}')
		}
		if column.name in seen {
			return sqlstate_42601('column ${requote_identifier(column.name)} is in index ${name} more than once')
		}
		seen[column.name] = true
	}

	if catalog.storage.has_concurrent_changes(table)! {
		return CreateIndexResult{
			timeout: catalog.options.create_index_timeout
		}
	}

	index := Index{
		name:       name
		table_name: table_name
		columns:    stmt.columns
		unique:     stmt.unique
	}
	// -autofree does not free a struct literal, or a local, that is an
	// argument. create_index keeps a copy.
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { index.free() }
			}
		}
	}
	catalog.storage.create_index(index, table, true)!

	return CreateIndexResult{
		done:    true
		created: true
	}
}

fn (stmt CreateIndexStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE INDEX')
}

// DROP INDEX [IF EXISTS] [schema.]name
struct DropIndexStatement {
	index_name Identifier
	if_exists  bool // V003-02, an index that does not exist is not an error
}

fn (stmt DropIndexStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	// An index cannot be in a schema that does not exist.
	name := conn.resolve_schema_identifier(stmt.index_name) or {
		if stmt.if_exists && err is SQLState3F000 {
			unsafe { free_error(err) }
			return new_result_msg('DROP INDEX 0', elapsed_parse, t.elapsed())
		}

		return err
	}
	mut catalog := conn.catalog_for(name)
	index := catalog.storage.find_index(name.storage_id()) or {
		if stmt.if_exists {
			return new_result_msg('DROP INDEX 0', elapsed_parse, t.elapsed())
		}

		return sqlstate_42704('index', name.str())
	}
	catalog.storage.check_drop_index(catalog.storage.table_named(index.table_name),
		index)!
	catalog.storage.delete_index(index)!

	return new_result_msg('DROP INDEX 1', elapsed_parse, t.elapsed())
}

fn (stmt DropIndexStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP INDEX')
}

// create_index_statement is a CREATE INDEX (V002-01). The standard does not
// have CREATE INDEX, UNIQUE (V002-02) or IF NOT EXISTS (V002-03).
fn (mut p Parser) create_index_statement() !Stmt {
	p.expect(token_create)!
	unique := p.accept(token_unique)
	p.expect(token_index)!
	if_not_exists := p.if_not_exists()!
	// A local, because -autofree does not free the argument of new_*_identifier.
	identifier_name := p.identifier_name()!
	index_name := new_table_identifier(identifier_name)!
	p.expect(token_on)!
	table_name := p.table_name()!
	p.expect(token_operator_left_paren)!
	mut columns := []IndexColumn{}
	columns << p.index_column()!
	for p.accept(token_operator_comma) {
		columns << p.index_column()!
	}
	p.expect(token_operator_right_paren)!
	p.flag(vsql_create_index)
	if unique {
		p.flag(vsql_create_unique_index)
	}
	if if_not_exists {
		p.flag(vsql_create_index_if_not_exists)
	}

	return Stmt(CreateIndexStatement{
		unique:        unique
		index_name:    index_name
		table_name:    table_name
		columns:       columns
		if_not_exists: if_not_exists
	})
}

// index_column is a column of an index, which is ASC or DESC.
//
// The name is not a local, because -autofree does not free a local string
// that it copies into the result.
fn (mut p Parser) index_column() !IndexColumn {
	column := p.column_name()!
	desc := p.accept(token_desc)
	if !desc {
		p.accept(token_asc)
	}

	return IndexColumn{
		name: column.sub_entity_name
		desc: desc
	}
}

// drop_index_statement is a DROP INDEX (V003-01). The standard does not have
// DROP INDEX or IF EXISTS (V003-02).
fn (mut p Parser) drop_index_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_index)!
	if_exists := p.if_exists()
	// A local, because -autofree does not free the argument of new_*_identifier.
	qualified := p.local_or_schema_qualified_name()!
	index_name := new_table_identifier(qualified.identifier)!
	p.flag(vsql_drop_index)
	if if_exists {
		p.flag(vsql_drop_index_if_exists)
	}

	return Stmt(DropIndexStatement{
		index_name: index_name
		if_exists:  if_exists
	})
}
