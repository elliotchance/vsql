// row.v contains Row, which vsql uses for the rows that it stores and for the
// rows of a Result. It also contains how a row is written in a page object, and
// the key of a row.

module vsql

import math

// A Row is a row of a Result, with a value for each column, see Result.next.
struct Row {
mut:
	// id identifies the row in the table. If the table has a PRIMARY KEY, id
	// is the key values, written in bytes (see object_key). If not, id is the
	// next value from Storage.next_row_id.
	id []u8
	// tid is the transaction ID that created this row.
	tid  u64
	data RowData
}

// RowData is the value of each column of a Row, by the id of the column. Rows
// with the same columns (such as the rows of a scan) share their keys (see
// RowKeys). This is much smaller than a map for each row, and faster to make.
struct RowData {
mut:
	keys   &RowKeys = empty_row_keys
	values []Value
}

fn new_row(data map[string]Value) Row {
	return Row{
		data: new_row_data_from_map(data)
	}
}

fn new_row_data_from_map(data map[string]Value) RowData {
	mut d := RowData{
		values: []Value{cap: data.len}
	}
	for k, v in data {
		d.keys = d.keys.with(k)
		d.values << v
	}

	return d
}

// index is the position of key, or -1 if the row does not have key.
fn (d RowData) index(key string) int {
	for i in 0 .. d.keys.names.len {
		if d.keys.names[i] == key {
			return i
		}
	}

	return -1
}

fn (d RowData) get(key string) ?Value {
	i := d.index(key)
	if i < 0 {
		return none
	}

	return d.values[i]
}

// is_null is true if the value of key is NULL. It is false if the row does
// not have key, like value(key).is_null, but it does not copy the value.
fn (d RowData) is_null(key string) bool {
	i := d.index(key)
	return i >= 0 && d.values[i].is_null
}

// value is the value of key, or the zero Value if the row does not have key.
fn (d RowData) value(key string) Value {
	return d.get(key) or { Value{} }
}

// clone is a copy of r. The copy has its own data, because the caller can
// change its values (see RowData.set). With -autofree, it also has its own id,
// because each row frees its id. Without -autofree, it shares the id.
//
// clone names each field and does not use "...r". With -autofree, "...r" puts
// the id of r into the copy without a copy of it.
fn (r Row) clone() Row {
	return Row{
		id:   own_array(r.id)
		tid:  r.tid
		data: r.data.clone()
	}
}

// set replaces the value of key, or adds key after the other keys. To add a
// key, set copies the values.
//
// -autofree copies value and the values, and does not free what an assignment
// to a field replaces. Thus, set frees the old value or values.
fn (mut d RowData) set(key string, value Value) {
	i := d.index(key)
	if i >= 0 {
		$if autofree {
			unsafe { d.values[i].free() }
		}
		d.values[i] = value
		return
	}

	// The values move to the new list: push_many copies their bytes. Thus,
	// only the buffer of the old list is freed. "values << d.values" would
	// copy each value into a list that -autofree does not free.
	mut values := []Value{cap: d.values.len + 1}
	unsafe { values.push_many(d.values.data, d.values.len) }
	values << value
	$if autofree {
		unsafe { free_array_buffer(&d.values) }
	}
	d.keys = d.keys.with(key)
	d.values = values
}

// clone copies the values, so a change to the copy does not change d. The copy
// uses the same keys, because they never change (see RowKeys).
fn (d RowData) clone() RowData {
	return RowData{
		keys:   d.keys
		values: d.values.clone()
	}
}

// merge_data replaces the data of r with the data merged with other (see
// RowData.merged). It frees the old values, because -autofree does not free
// the old value of a field that an assignment replaces.
fn (mut r Row) merge_data(other RowData) {
	merged := r.data.merged(other)
	drop_values(&r.data.values)
	r.data = merged.clone()
}

// merged is the keys and values of d, then those of other. A value of other
// replaces the value of d with the same key.
fn (d RowData) merged(other RowData) RowData {
	if d.keys.names.len == 0 {
		return other.clone()
	}

	mut r := RowData{
		keys:   d.keys
		values: []Value{cap: d.keys.names.len + other.keys.names.len}
	}
	// One at a time, because -autofree copies each array on the right of <<
	// into a new array that it does not free.
	for i in 0 .. d.keys.names.len {
		r.values << d.values[i]
	}
	for i in 0 .. other.keys.names.len {
		j := r.index(other.keys.names[i])
		if j >= 0 {
			r.values[j] = other.values[i]
		} else {
			r.keys = r.keys.with(other.keys.names[i])
			r.values << other.values[i]
		}
	}

	return r
}

// A RowMerger makes the rows of a join. A row of a join has the keys of the
// left row, then the keys of the right row. They never have the same key.
// Each key has the correlation name of its table, and two tables in a FROM
// cannot have the same correlation name (42712). Thus, the RowMerger
// does not look for each key, as merged does.
//
// The rows of one step usually share one RowKeys. Thus, the RowMerger makes
// the merged keys one time for each pair of keys, and the merged rows share
// them (see RowKeys). Then each row only copies its values.
struct RowMerger {
mut:
	left_keys  &RowKeys = unsafe { nil }
	right_keys &RowKeys = unsafe { nil }
	keys       &RowKeys = empty_row_keys
}

// merge is the keys and values of left, then those of right.
fn (mut m RowMerger) merge(left RowData, right RowData) RowData {
	if !same_keys(m.left_keys, left.keys) || !same_keys(m.right_keys, right.keys) {
		m.left_keys = left.keys
		m.right_keys = right.keys
		mut keys := left.keys
		for i in 0 .. right.keys.names.len {
			keys = keys.with(right.keys.names[i])
		}
		m.keys = keys
	}

	mut values := []Value{cap: m.keys.names.len}
	// One at a time, because -autofree copies each array on the right of <<
	// into a new array that it does not free.
	for i in 0 .. left.values.len {
		values << left.values[i]
	}
	for i in 0 .. right.values.len {
		values << right.values[i]
	}

	return RowData{
		keys:   m.keys
		values: values
	}
}

fn (d RowData) len() int {
	return d.keys.names.len
}

// get_null returns true if the column name is NULL. It returns an error if the
// column does not exist.
pub fn (r Row) get_null(name string) !bool {
	value := r.get(name)!

	return value.is_null
}

// get_f64 only works for columns that are numerical (DOUBLE PRECISION, FLOAT,
// REAL and other numeric types). If the value is NULL, it returns 0. See
// get_null().
pub fn (r Row) get_f64(name string) !f64 {
	value := r.get(name)!
	if value.typ.uses_f64() {
		return value.f64_value()
	}

	return error("cannot use get_f64('${name}') when type is ${value.typ}")
}

// get_int only works for columns that are integers (SMALLINT, INTEGER or
// BIGINT). If the value is NULL, it returns 0. See get_null().
pub fn (r Row) get_int(name string) !int {
	value := r.get(name)!
	if value.typ.uses_int() {
		return int(value.int_value())
	}

	return error("cannot use get_int('${name}') when type is ${value.typ}")
}

// get_string is the most flexible getter. It tries to coerce the value (also
// values that are not strings, such as numbers, booleans and NULL) into a
// string.
//
// It returns an error if the column does not exist, or if it is a large value
// (see get_lob) that vsql cannot read anymore.
pub fn (r Row) get_string(name string) !string {
	value := r.get(name)!
	if value.is_large && !value.is_null {
		mut lv := value.large_value()
		lv.read_all()!
	}

	return value.str()
}

// get_lob returns a reader for a character string or binary string value, which
// only reads the part of the value that you ask for. It is for a CHARACTER
// LARGE OBJECT or BINARY LARGE OBJECT, which vsql does not read with the row
// when it is long (only when it is used). But you can read any string this way.
// A JSON is not a string (use get_string for its JSON text).
pub fn (r Row) get_lob(name string) !Lob {
	value := r.get(name)!
	if !value.typ.uses_string() || value.typ.typ == .is_json {
		return error("cannot use get_lob('${name}') when type is ${value.typ}")
	}

	return Lob{value}
}

// get_bool only works on a BOOLEAN value. A NULL value is UNKNOWN.
//
// It returns an error if the type is not a BOOLEAN, or the column name does not
// exist.
pub fn (r Row) get_bool(name string) !Boolean {
	value := r.get(name)!

	match value.typ.typ {
		.is_boolean {
			return value.bool_value()
		}
		else {
			return error("cannot use get_bool('${name}') when type is ${value.typ}")
		}
	}
}

// get_column returns the value of a column in a Result. Unlike get, this works
// when the result has more than one column with the same name.
pub fn (r Row) get_column(column Column) !Value {
	if column.name.custom_id != '' && column.name.sub_entity_name != '' {
		return r.get(column.name.custom_id)
	}

	return r.get(column.name.sub_entity_name)
}

// get returns the value of a column. It is an error if the column does not
// exist. The error suggests a column with the same name in a different case.
pub fn (r Row) get(name string) !Value {
	return r.data.get(name) or {
		// Be helpful and look for silly mistakes.
		for i in 0 .. r.data.keys.names.len {
			n := r.data.keys.names[i]
			if n.to_upper() == name.to_upper() {
				return error('no such column ${name}, did you mean ${n}?')
			}
		}

		return error('no such column ${name}')
	}
}

fn (r Row) for_storage() Row {
	// The keys and values are added in place, and set is not used. set copies
	// the keys and values each time, and -autofree does not free the old ones.
	mut new_data := RowData{
		values: []Value{cap: r.data.keys.names.len}
	}
	for i in 0 .. r.data.keys.names.len {
		parts := r.data.keys.names[i].split('.')
		name := parts[parts.len - 1]
		j := new_data.index(name)
		if j >= 0 {
			new_data.values[j] = r.data.values[i]
		} else {
			new_data.keys = new_data.keys.with(name)
			new_data.values << r.data.values[i]
		}
	}

	return Row{r.id, r.tid, new_data}
}

// new_empty_row makes a row with a zero value for each column. vsql uses it to
// examine expressions without a real row.
fn new_empty_row(columns Columns, table_name string) Row {
	mut r := Row{}
	for col in columns {
		v := new_empty_value(col.typ)

		key := if table_name == '' { col.name.sub_entity_name } else { col.name.id() }
		r.data.set(key, v)
	}

	return r
}

fn new_empty_value(typ Type) Value {
	value := match typ.typ {
		.is_date, .is_time_with_time_zone, .is_time_without_time_zone,
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
			new_null_value(typ.typ)
		}
		.is_bigint {
			new_bigint_value(0)
		}
		.is_double_precision {
			new_double_precision_value(0)
		}
		.is_integer {
			new_integer_value(0)
		}
		.is_real {
			new_real_value(0)
		}
		.is_smallint {
			new_smallint_value(0)
		}
		.is_boolean {
			new_boolean_value(false)
		}
		.is_character {
			new_character_value('')
		}
		.is_varchar {
			new_varchar_value('')
		}
		.is_numeric, .is_decimal {
			new_numeric_value('0')
		}
		.is_clob {
			new_clob_value('')
		}
		.is_binary, .is_varbinary, .is_blob {
			new_binary_string_value(typ.typ, '')
		}
		.is_json {
			// Locals, because -autofree does not free a call result or an
			// array literal that is an argument.
			node := [jsonb_null]
			encoded := json_encoding(node)
			new_json_value(encoded)
		}
		.is_decfloat {
			new_decfloat_value(typ, DecFloat{})
		}
		.is_interval_year_month, .is_interval_day_time {
			new_interval_value(typ, 0)
		}
	}

	// A local, because -autofree frees value after a spread only when the
	// spread is not returned.
	retyped := Value{
		...value
		typ: Type{
			...value.typ
			not_null: typ.not_null
		}
	}
	return retyped
}

// max_row_size is the maximum number of bytes of a written row. The length of
// its page object (see PageObject.length), with the key, must fit in an int.
// The key fits in a page.
const max_row_size = max_i32 - page_object_prefix_length - max_page_size

// size_hint is approximately the number of bytes of the written row (see
// bytes), so vsql copies a long value only one time. It is not exact, because
// the size of a NUMERIC or DECIMAL depends on its digits.
fn (r Row) size_hint(t Table) i64 {
	mut size := i64(4 + r.id.len)
	for col in t.columns {
		v := r.data.value(col.name.sub_entity_name)
		size += 1 + if !v.is_null && !v.is_large && col.typ.uses_string() {
			4 + v.string_value().len
		} else {
			16
		}
	}

	return size
}

// write_string_value writes the octets of a string value that is not large
// (see large_value_marker). It reads the string in place, because it does not
// keep it. string_value would make a copy, which -autofree does not free
// (https://github.com/vlang/v/issues/33647).
fn write_string_value(mut buf Bytes, v Value, limit i64) ! {
	if i64(buf.data.len) + 4 + unsafe { v.v.string_value.len } > limit {
		return sqlstate_54000('row is bigger than the maximum of ${limit} bytes')
	}
	buf.write_string4(unsafe { v.v.string_value })
}

// bytes is the row, written for a page object. A row that is larger than
// max_row_size is a 54000 error (program limit exceeded).
fn (r Row) bytes(t Table) ![]u8 {
	return r.bytes_with_limit(t, max_row_size)
}

// bytes_with_limit is bytes, but with a smaller limit for tests. Only a
// character string or binary string can be large enough to get to the limit.
// Thus bytes_with_limit examines the size before it writes each string, not
// after the buffer is already too large.
fn (r Row) bytes_with_limit(t Table, limit i64) ![]u8 {
	mut buf := new_bytes_with_capacity(int(math.min(r.size_hint(t), limit)))

	buf.write_u16(u16(r.id.len))
	buf.write_u8s(r.id)

	// With the number of columns, vsql can read a row that it wrote before a
	// column was added to the table.
	buf.write_u16(u16(t.columns.len))

	for col in t.columns {
		v := r.data.value(col.name.sub_entity_name)

		// If the column can be NULL, write a NULL flag before the value. A
		// BOOLEAN does not need this flag, because one of its values is NULL.
		if !col.not_null {
			match col.typ.typ {
				.is_varchar, .is_character, .is_date, .is_time_with_time_zone,
				.is_time_without_time_zone, .is_timestamp_with_time_zone,
				.is_timestamp_without_time_zone, .is_bigint, .is_double_precision, .is_integer,
				.is_real, .is_smallint, .is_numeric, .is_decimal, .is_clob, .is_binary,
				.is_varbinary, .is_blob, .is_decfloat, .is_interval_year_month,
				.is_interval_day_time, .is_json {
					buf.write_bool(v.is_null)
				}
				.is_boolean {
					// BOOLEAN: NULL is encoded as one of the values.
				}
			}
		}

		// If v is NULL, there is no more data to write.
		if !v.is_null || col.typ.typ == .is_boolean {
			match col.typ.typ {
				.is_boolean {
					// 0 is NULL.
					buf.write_u8(if v.is_null { 0 } else { u8(v.bool_value()) })
				}
				.is_bigint {
					buf.write_i64(v.int_value())
				}
				.is_double_precision {
					buf.write_f64(v.f64_value())
				}
				.is_integer {
					buf.write_i32(int(v.int_value()))
				}
				.is_real {
					buf.write_f32(f32(v.f64_value()))
				}
				.is_smallint {
					buf.write_i16(i16(v.int_value()))
				}
				.is_varchar, .is_character, .is_clob, .is_binary, .is_varbinary, .is_blob,
				.is_json {
					// A large value is a reference, see large_value_marker.
					if v.is_large {
						lv := v.large_value()
						buf.write_i32(large_value_marker)
						buf.write_u64(lv.value_id)
						buf.write_i32(lv.octets)
						buf.write_i32(lv.characters)
						buf.write_i32(lv.chunk_size)
						continue
					}

					write_string_value(mut buf, v, limit)!
				}
				.is_date, .is_time_with_time_zone, .is_time_without_time_zone,
				.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
					buf.write_u8s(v.time_value().bytes())
				}
				.is_numeric, .is_decimal {
					bytes := v.numeric_in_place().bytes()
					buf.write_i16(i16(bytes.len))
					buf.write_u8s(bytes)
				}
				.is_decfloat {
					buf.write_u8s(v.decfloat_value().bytes())
				}
				.is_interval_year_month, .is_interval_day_time {
					buf.write_i64(v.int_value())
				}
			}
		}
	}

	return buf.bytes()
}

fn new_row_from_bytes(t Table, data []u8, tid u64) Row {
	return new_row_from_bytes_with_ids(t, t.column_keys(), data, tid)
}

// column_keys is the id of each column of the table, in sequence.
fn (t Table) column_keys() &RowKeys {
	mut k := empty_row_keys
	for i in 0 .. t.columns.len {
		id := t.columns[i].name.id()
		k = k.with(id)
	}

	return k
}

// new_row_from_bytes_with_ids is new_row_from_bytes with the ids of the columns
// of the table (see column_ids), so vsql does not make them again for each
// row.
fn new_row_from_bytes_with_ids(t Table, ids &RowKeys, data []u8, tid u64) Row {
	return new_row_from_bytes_needed(t, ids, [], data, tid)
}

// skip_value moves buf past a value of typ that is not NULL (see Row.bytes).
fn skip_value(mut buf Bytes, typ SQLType) {
	buf.at += match typ {
		.is_boolean { 1 }
		.is_smallint { 2 }
		.is_integer, .is_real { 4 }
		.is_bigint, .is_double_precision, .is_date, .is_time_without_time_zone,
		.is_timestamp_without_time_zone {
			8
		}
		.is_time_with_time_zone, .is_timestamp_with_time_zone { 10 }
		.is_varchar, .is_character, .is_clob, .is_binary, .is_varbinary, .is_blob, .is_json {
			// A large value is a reference of 20 more bytes (see
			// large_value_marker).
			length := buf.read_i32()
			if length == large_value_marker { 20 } else { length }
		}
		.is_numeric, .is_decimal { int(buf.read_i16()) }
		.is_interval_year_month, .is_interval_day_time { 8 }
		.is_decfloat {
			buf.at += 2
			int(buf.read_u8())
		}
	}
}

// new_row_from_bytes_needed is new_row_from_bytes_with_ids, but if needed is
// not empty, it reads only the columns that needed has.
fn new_row_from_bytes_needed(t Table, ids &RowKeys, needed []bool, data []u8, tid u64) Row {
	// The values are copies, so data does not need a copy first (see
	// new_bytes).
	mut buf := Bytes{
		data: data
	}
	mut values := []Value{cap: t.columns.len}

	row_id := buf.read_u8s(buf.read_u16())
	column_count := int(buf.read_u16())

	for i, col in t.columns {
		// A column that did not exist when vsql wrote the row is NULL. vsql
		// ignores the values after the last column.
		if i >= column_count {
			values << Value{
				typ:     col.typ
				is_null: true
			}
			continue
		}

		mut is_null := false
		mut is_large := false
		mut iv := InternalValue{}

		// If the column can be NULL, read the NULL flag before the value. A
		// BOOLEAN does not have this flag, because one of its values is NULL.
		if !col.not_null {
			match col.typ.typ {
				.is_varchar, .is_character, .is_date, .is_time_with_time_zone,
				.is_time_without_time_zone, .is_timestamp_with_time_zone,
				.is_timestamp_without_time_zone, .is_bigint, .is_double_precision, .is_integer,
				.is_real, .is_smallint, .is_numeric, .is_decimal, .is_clob, .is_binary,
				.is_varbinary, .is_blob, .is_decfloat, .is_interval_year_month,
				.is_interval_day_time, .is_json {
					is_null = buf.read_bool()
				}
				.is_boolean {
					// BOOLEAN: NULL is encoded as one of the values.
				}
			}
		}

		// A column that is not needed still has a position in values, so each
		// value stays at the position of its key.
		if needed.len > 0 && !needed[i] {
			if !is_null || col.typ.typ == .is_boolean {
				skip_value(mut buf, col.typ.typ)
			}
			values << Value{
				typ:     col.typ
				is_null: true
			}
			continue
		}

		// The row has the value only if it is not NULL (or if NULL is one of
		// the values).
		if !is_null || col.typ.typ == .is_boolean {
			match col.typ.typ {
				.is_boolean {
					unsafe {
						b := buf.read_u8()
						if b == 0 {
							is_null = true
						} else {
							iv.bool_value = b
						}
					}
				}
				.is_bigint {
					iv.int_value = buf.read_i64()
				}
				.is_double_precision {
					iv.f64_value = buf.read_f64()
				}
				.is_integer {
					iv.int_value = buf.read_i32()
				}
				.is_real {
					iv.f64_value = buf.read_f32()
				}
				.is_smallint {
					iv.int_value = buf.read_i16()
				}
				.is_varchar, .is_character, .is_clob, .is_binary, .is_varbinary, .is_blob,
				.is_json {
					// A large value is a reference (see large_value_marker).
					// vsql reads it when it resolves the row (see
					// Storage.resolve_row).
					length := buf.read_i32()
					if length == large_value_marker {
						is_large = true
						iv.large_value = voidptr(&LargeValue{
							table_id:   t.id
							value_id:   buf.read_u64()
							octets:     buf.read_i32()
							characters: buf.read_i32()
							chunk_size: buf.read_i32()
						})
					} else {
						// bytestr copies the bytes, so read_u8s does not have to
						// copy them.
						buf.at += length
						iv.string_value = buf.data[buf.at - length..buf.at].bytestr()
					}
				}
				.is_decfloat {
					d := read_decfloat(mut buf)
					iv.decfloat_value = box_decfloat(d)
				}
				.is_interval_year_month, .is_interval_day_time {
					iv.int_value = buf.read_i64()
				}
				.is_date {
					typ := Type{ typ: .is_date, size: col.typ.size, scale: col.typ.scale, not_null: col.not_null }
					iv.time_value = box_time(new_time_from_bytes(typ, buf.read_u8s(8)))
				}
				.is_time_with_time_zone {
					typ := Type{ typ: .is_time_with_time_zone, size: col.typ.size, scale: col.typ.scale, not_null: col.not_null }
					iv.time_value = box_time(new_time_from_bytes(typ, buf.read_u8s(10)))
				}
				.is_time_without_time_zone {
					typ :=
						Type{ typ: .is_time_without_time_zone, size: col.typ.size, scale: col.typ.scale, not_null: col.not_null }
					iv.time_value = box_time(new_time_from_bytes(typ, buf.read_u8s(8)))
				}
				.is_timestamp_with_time_zone {
					typ :=
						Type{ typ: .is_timestamp_with_time_zone, size: col.typ.size, scale: col.typ.scale, not_null: col.not_null }
					iv.time_value = box_time(new_time_from_bytes(typ, buf.read_u8s(10)))
				}
				.is_timestamp_without_time_zone {
					typ :=
						Type{ typ: .is_timestamp_without_time_zone, size: col.typ.size, scale: col.typ.scale, not_null: col.not_null }
					iv.time_value = box_time(new_time_from_bytes(typ, buf.read_u8s(8)))
				}
				.is_numeric, .is_decimal {
					typ := Type{ typ: col.typ.typ, size: col.typ.size, scale: col.typ.scale, not_null: col.not_null }
					len := buf.read_i16()
					n := new_numeric_from_bytes(typ, buf.read_u8s(len))
					iv.numeric_value = box_numeric(n)
				}
			}
		}

		values << Value{
			typ:      col.typ
			is_null:  is_null
			is_large: is_large
			v:        iv
		}
	}

	return Row{row_id, tid, RowData{ids, values}}
}

// write_key_integer writes an integer in a PRIMARY KEY as size bytes:
// big-endian, with the sign bit inverted. Thus the keys sort in the same order
// as the values. See "Primary Key" in the "File Format" docs.
fn write_key_integer(mut buf Bytes, value i64, size int) {
	flipped := u64(value) ^ (u64(1) << (size * 8 - 1))
	for i := size - 1; i >= 0; i-- {
		buf.write_u8(u8(flipped >> (i * 8)))
	}
}

// write_key_float writes a REAL (size 4) or DOUBLE PRECISION (size 8) in a
// PRIMARY KEY. For a positive number, it inverts the sign bit. For a negative
// number, it inverts all of the bits. Thus the keys sort in the same order as
// the values. -0 has the same key as 0, because they are equal.
fn write_key_float(mut buf Bytes, value f64, size int) {
	x := if value == 0 { f64(0) } else { value }
	bits := if size == 4 { u64(math.f32_bits(f32(x))) } else { math.f64_bits(x) }
	sign := u64(1) << (size * 8 - 1)
	flipped := if bits & sign != 0 { ~bits } else { bits | sign }
	for i := size - 1; i >= 0; i-- {
		buf.write_u8(u8(flipped >> (i * 8)))
	}
}

// write_key_numeric writes a NUMERIC or DECIMAL in a PRIMARY KEY. Values that
// are equal (such as 1.5 and 1.50) have the same key. The key is:
//
// - One byte for the sign: 0 is negative, 1 is zero and 2 is positive.
// - If the value is not zero, the position of the first significant digit, as
//   an i16 (like write_key_integer).
// - Each significant digit plus 1, and then a 0.
//
// For a negative number, each byte after the sign is inverted, so a larger
// magnitude sorts first.
fn write_key_numeric(mut buf Bytes, value &Numeric) {
	if value.is_zero() {
		buf.write_u8(1)
		return
	}

	// Before #223, a DECIMAL could have more digits than its scale, such as
	// 123/500 in a DECIMAL(3, 2). vsql showed it as 0.24, but it was not equal
	// to 0.24. Older files can still have these keys.
	//
	// Their denominator was always less than 10^(scale + 1), so two values that
	// are not equal have a difference of more than 10^-(2 * scale + 2). vsql
	// truncates the digits to one more place than that. This keeps these values
	// different, and keeps equal values (such as 1/2 and 5/10) the same. A
	// value with exactly the digits of its scale (all values now, see
	// normalize_denominator) has the same key as it has with "places" equal to
	// the scale.
	places := 2 * int(value.typ.scale) + 3
	magnitude := value.numerator.abs() * pow10(places) / value.denominator
	mut s := magnitude.str()
	if s.len <= places {
		s = '0'.repeat(places + 1 - s.len) + s
	}
	is_negative := value.is_negative()
	integer_digits := s[..s.len - places].trim_left('0')
	fraction_digits := s[s.len - places..]
	digits := (integer_digits + fraction_digits).trim_left('0').trim_right('0')

	// For a number less than 1, the exponent is zero or negative: 0 for 0.5,
	// and -1 for 0.05. Each zero after the decimal point decreases it by one.
	significant := fraction_digits.trim_left('0')
	exponent := if integer_digits != '' {
		integer_digits.len
	} else {
		significant.len - fraction_digits.len
	}

	write_key_digits(mut buf, is_negative, digits, exponent)
}

// write_key_digits writes a number that is not zero in a PRIMARY KEY. It uses
// the significant digits (without zeros at the start or end) and the position
// of the decimal point (the exponent, see write_key_numeric).
fn write_key_digits(mut buf Bytes, is_negative bool, digits string, exponent int) {
	mut key := new_empty_bytes()
	write_key_integer(mut key, exponent, 2)
	for digit in digits {
		key.write_u8(digit - `0` + 1)
	}
	key.write_u8(0)

	buf.write_u8(if is_negative { 0 } else { 2 })
	for b in key.bytes() {
		buf.write_u8(if is_negative { ~b } else { b })
	}
}

// write_key_decfloat writes a DECFLOAT in a PRIMARY KEY, the same way as a
// NUMERIC (see write_key_numeric), so that values that are equal (such as 1.5
// and 1.50) have the same key.
fn write_key_decfloat(mut buf Bytes, value &DecFloat) {
	coefficient := value.coefficient.abs().str()
	digits := coefficient.trim_right('0')
	if digits == '' {
		buf.write_u8(1)
		return
	}

	write_key_digits(mut buf, value.coefficient.signum < 0, digits, value.exponent +
		coefficient.len)
}

// write_key_binary writes a binary string in a PRIMARY KEY. vsql compares
// binary strings one octet at a time. A string that is the start of a longer
// string is less than the longer string. Each X'00' becomes 00 FF, and the
// string ends with 00 00. Thus the keys sort in the same order, and vsql can
// find the end.
//
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 4
fn write_key_binary(mut buf Bytes, value string) {
	for b in value.bytes() {
		buf.write_u8(b)
		if b == 0 {
			buf.write_u8(0xff)
		}
	}
	buf.write_u8(0)
	buf.write_u8(0)
}

// write_key_string writes a CHARACTER or CHARACTER VARYING in a PRIMARY KEY.
// vsql compares strings as if the shorter string has more spaces at the end
// (the PAD SPACE characteristic of the default collation). The keys must also
// sort in this order. For example, 'a' is equal to 'a ', and greater than 'a'
// and then a tab, but less than 'a b'.
//
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 3.b
// ISO/IEC 9075-2:2023, 9.12, Grouping operations, Syntax Rules, 4
//
// write_key_string removes the trailing spaces. It writes each other space as
// a space and a byte. The byte is 2 if the next character that is not a space
// sorts after a space, or 0 if it sorts before a space. The string ends with a
// space and 1, which sorts like spaces that do not end. This pair does not
// occur at a different position, so it also shows where the string ends when
// the key has more columns.
fn write_key_string(mut buf Bytes, value string) {
	bytes := value.trim_right(' ').bytes()
	for i, b in bytes {
		buf.write_u8(b)
		if b == ` ` {
			mut next := i + 1
			for bytes[next] == ` ` {
				next++
			}
			buf.write_u8(if bytes[next] > ` ` { 2 } else { 0 })
		}
	}
	buf.write_u8(` `)
	buf.write_u8(1)
}

// write_key_json writes the JSON node in a key. Two JSON values have the same
// key if they are equivalent, and the keys sort in the order of the values
// (see compare_json). The key starts with one byte for the kind of the value:
//
// - 1 is the SQL/JSON null.
// - 2 is a string, then the octets of the string (like write_key_binary).
// - 3 is a number, then the number (like write_key_numeric).
// - 3 is also a datetime, then 3 (which is greater than the sign of each
//   number). Then 1 for a TIME or 2 for a DATE or TIMESTAMP. Then the
//   microseconds since 1970-01-01 00:00:00 UTC, as 8 bytes (like
//   write_key_integer). A TIME is only the time of day.
// - 4 is false, and 5 is true.
// - 6 is an array, then the key of each element, then a 0.
// - 7 is an object, then the key of each member, then a 0. A member is its
//   key (like write_key_binary), then the key of its value. The members are
//   sorted by their keys.
//
// Each key has an end that it shows, and a 0 is less than the first byte of
// each key. Thus, an array or object that has the first elements or members
// of a longer one is less than the longer one.
//
// The kinds are in the order of 8.2. The SQL/JSON null is less than a scalar,
// a scalar is less than an array, and an array is less than an object. The
// order of scalars of different types is implementation-defined. vsql puts
// strings before numbers, numbers before datetimes, and datetimes before
// Booleans. A datetime has the kind of a number, because the kinds of the
// other values were already in files before vsql had datetimes. The sign of a
// number is never 3, thus a datetime is greater than each number.
//
// A DATE is compared as a TIMESTAMP at the start of the day. A datetime with a
// time zone is compared in UTC. A datetime without a time zone is compared as
// if it is in UTC, because a key cannot use the time zone of the session.
// Whether a TIME is less than a DATE or TIMESTAMP is implementation-defined.
// vsql puts each TIME first.
//
// Strings use the Unicode code point collation (UCS_BASIC), which has no
// padding. UTF-8 sorts in the order of its code points, so vsql uses the
// octets.
//
// Two objects are equivalent if a bijection maps each member to an
// equivalent member of the other. Thus, they are equivalent if their sorted
// members have the same keys. The order of objects that are not equivalent
// is implementation-defined.
//
// Numbers are compared by their value, so 1.50 is equal to 1.5. vsql uses the
// shortest decimal number that has the same approximate value (such as 0.1 for
// 1e-1), as for a CAST to an exact number. Thus, 1e-1 is equal to 0.1.
//
// ISO/IEC 9075-2:2023, 4.8.2, Comparison and assignment of JSON values
// ISO/IEC 9075-2:2023, 4.48.3, SQL/JSON data model
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 10
fn write_key_json(mut buf Bytes, node []u8) {
	match node[0] {
		jsonb_null {
			buf.write_u8(1)
		}
		jsonb_empty_string, jsonb_string {
			buf.write_u8(2)
			// A local, because -autofree does not free a call result that is an
			// argument.
			s := jsonb_scalar_string(node)
			write_key_binary(mut buf, s)
		}
		jsonb_false, jsonb_true {
			buf.write_u8(node[0] - jsonb_false + 4)
		}
		jsonb_empty_array, jsonb_array {
			buf.write_u8(6)
			for element in jsonb_elements(node) {
				write_key_json(mut buf, element)
			}
			buf.write_u8(0)
		}
		jsonb_empty_object, jsonb_object {
			buf.write_u8(7)
			mut members := []string{}
			for member in jsonb_members(node) {
				mut key := new_empty_bytes()
				write_key_binary(mut key, member.key)
				write_key_json(mut key, member.value)
				// The buffer, not a copy from bytes(), because -autofree does
				// not free a call result that is a receiver.
				members << key.data.bytestr()
			}
			members.sort()
			for member in members {
				buf.write_u8s(member.bytes())
			}
			buf.write_u8(0)
		}
		jsonb_approximate {
			buf.write_u8(3)
			write_key_numeric(mut buf, new_numeric_from_f64(jsonb_scalar_value(node).f64_value()))
		}
		jsonb_datetime {
			t := jsonb_scalar_time(node)
			is_time := t.typ.typ in [.is_time_with_time_zone, .is_time_without_time_zone]
			has_time_zone := t.typ.typ in [.is_time_with_time_zone, .is_timestamp_with_time_zone]
			buf.write_u8(3)
			buf.write_u8(3)
			buf.write_u8(if is_time { 1 } else { 2 })
			write_key_integer(mut buf, t.utc_micros(if has_time_zone { t.time_zone } else { 0 }),
				8)
		}
		else {
			buf.write_u8(3)
			// A local, because -autofree does not free a call result that is only the
			// receiver of a method that reads it through a pointer
			// (https://github.com/vlang/v/issues/35802).
			scalar := jsonb_scalar_value(node)
			numeric := scalar.numeric_value()
			write_key_numeric(mut buf, numeric)
		}
	}
}

// write_key_collated writes a character string in a key, as its collation
// compares it. A case-insensitive collation writes the folded string (see
// fold_case). A NO PAD collation writes it like a binary string, so trailing
// spaces are different values.
fn write_key_collated(mut buf Bytes, value string, collation Collation) {
	folded := if collation & collation_case_insensitive != 0 { fold_case(value) } else { value }
	if collation & collation_no_pad != 0 {
		write_key_binary(mut buf, folded)
	} else {
		write_key_string(mut buf, folded)
	}
}

// key_prefix_bytes is the start of the key of each string that starts with
// prefix, for a column of type typ (a character string or a binary string). It
// is the key of prefix (see write_key_collated and write_key_binary) without
// the two bytes that show the end of the string.
//
// If trailing spaces are not important for the collation, the key of prefix
// does not have its trailing spaces. Then the result is also the start of the
// keys of other strings. If it is empty, each key starts with it.
fn key_prefix_bytes(prefix Value, typ Type) []u8 {
	mut buf := new_empty_bytes()
	write_key_value(mut buf, prefix, typ)
	// A copy, because -autofree does not free the result of a function that
	// returns a slice.
	key := buf.bytes()

	return key[..key.len - 2].clone()
}

// write_key_value writes one value of a PRIMARY KEY column of type typ. See
// "Primary Key" in the "File Format" docs.
fn write_key_value(mut buf Bytes, value Value, typ Type) {
	match typ.typ {
		.is_boolean {
			buf.write_u8(u8(value.bool_value()))
		}
		.is_smallint {
			write_key_integer(mut buf, value.int_value(), 2)
		}
		.is_integer {
			write_key_integer(mut buf, value.int_value(), 4)
		}
		.is_bigint {
			write_key_integer(mut buf, value.int_value(), 8)
		}
		.is_real {
			write_key_float(mut buf, value.f64_value(), 4)
		}
		.is_double_precision {
			write_key_float(mut buf, value.f64_value(), 8)
		}
		.is_numeric, .is_decimal {
			write_key_numeric(mut buf, value.numeric_in_place())
		}
		.is_character, .is_varchar, .is_clob {
			write_key_collated(mut buf, value.string_value(), typ.collation)
		}
		.is_binary, .is_varbinary, .is_blob {
			write_key_binary(mut buf, value.string_value())
		}
		.is_json {
			// Locals, because -autofree does not free a call result that is
			// an argument.
			json_text := value.string_value()
			json_root := jsonb_root(json_text)
			write_key_json(mut buf, json_root)
		}
		.is_decfloat {
			write_key_decfloat(mut buf, value.decfloat_in_place())
		}
		// An interval is a number of months or microseconds, so the values sort
		// in the same order as the integers.
		.is_interval_year_month, .is_interval_day_time {
			write_key_integer(mut buf, value.int_value(), 8)
		}
		// vsql compares datetimes with a time zone in UTC, so 12:00:00+05:00
		// has the same key as 07:00:00+00:00.
		.is_time_with_time_zone, .is_timestamp_with_time_zone {
			t := value.time_value()
			write_key_integer(mut buf, t.utc_micros(t.time_zone), 8)
		}
		.is_date, .is_time_without_time_zone, .is_timestamp_without_time_zone {
			write_key_integer(mut buf, value.time_value().i64(), 8)
		}
	}
}

fn (mut r Row) object_key(t Table) ![]u8 {
	// If there is a PRIMARY KEY, make the id from the key values.
	if t.has_key_columns() {
		mut pk := new_empty_bytes()

		// The key columns are the PRIMARY KEY (see has_key_columns), so vsql
		// does not copy them. The value and the column are locals, because
		// -autofree does not free a call result that is an argument.
		for col_name in t.primary_key {
			value := r.data.value(col_name)
			col := t.column(col_name)!
			write_key_value(mut pk, value, col.typ)
		}

		// -autofree does not free the id that an assignment through a
		// reference replaces.
		$if autofree {
			unsafe { r.id.free() }
		}
		r.id = pk.bytes()
	} else {
		if r.id.len == 0 {
			return sqlstate_xx000('row in ${t.name} has no row ID')
		}
	}

	// One buffer, because -autofree does not free the buffer of the prefix
	// when the key outgrows it.
	mut key := new_bytes_with_capacity(9 + r.id.len)
	key.write_u8(`R`)
	key.write_u64(t.id)
	key.write_u8s(r.id)

	return key.bytes()
}

// object_key_string is the object key of the row as a string, such as for the
// key of a map. The key is a local, because -autofree does not free a call
// result that is a receiver.
fn (mut r Row) object_key_string(t Table) !string {
	key := r.object_key(t)!
	s := key.bytestr()
	return s
}
