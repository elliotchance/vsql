module vsql

// This file contains the properties of the objects of a catalog. A property is
// a value that is not part of the definition of an object (its SQL), such as
// when the object was created. The file has each property as a Property
// Object (see object_property_key and object_property_bytes).
//
// - VSQL.OBJECT_PROPERTIES (V606-01) has the properties, with one column for
//   each type of value (see object_property_value_types).
// - VSQL.OBJECT_PROPERTY_TYPES (V606-02) describes each property that vsql
//   knows (see object_property_types).
//
// An older version of vsql ignores a Property Object. Thus, a new property does
// not need a new object, or a new version of the file format.

const property_created = 'CREATED'
const property_last_altered = 'LAST_ALTERED'

// property_comment is the comment of the object (see CommentStatement).
const property_comment = 'COMMENT'

// An ObjectPropertyValueType is a type that the value of a property can have.
struct ObjectPropertyValueType {
	// tag is the first octet of the value in the file. It must never change,
	// so it is not the number of the SQLType.
	tag u8
	typ SQLType
	// sql is the data type, and column is the column of
	// VSQL.OBJECT_PROPERTIES that has the values of the type.
	sql    string
	column string
}

// object_property_value_types are the types in the order of their columns. A
// new type also needs its encoding in object_property_bytes and
// object_property_value.
const object_property_value_types = [
	ObjectPropertyValueType{1, .is_varchar, information_schema_character_data, 'CHARACTER_VALUE'},
	ObjectPropertyValueType{2, .is_timestamp_with_time_zone, 'TIMESTAMP(6) WITH TIME ZONE', 'TIMESTAMP_VALUE'},
]

// An ObjectPropertyType describes a property of a type of object.
struct ObjectPropertyType {
	object_type string
	name        string
	typ         SQLType
	// is_dumped is true if a dump has the property. Thus, the object has the
	// same value after the dump is loaded.
	is_dumped   bool
	description string
}

// object_property_types are the rows of VSQL.OBJECT_PROPERTY_TYPES. This is
// the documentation of the properties, so each new property must be here. The
// order of the types of objects is the same as in VSQL.OBJECT_PROPERTIES.
const object_property_types = [
	ObjectPropertyType{'TABLE', property_comment, .is_varchar, true, 'The comment of the table, which COMMENT sets.'},
	ObjectPropertyType{'COLUMN', property_comment, .is_varchar, true, 'The comment of the column, which COMMENT sets.'},
	ObjectPropertyType{'CHARACTER SET', property_comment, .is_varchar, true, 'The comment of the character set, which COMMENT sets.'},
	ObjectPropertyType{'COLLATION', property_comment, .is_varchar, true, 'The comment of the collation, which COMMENT sets.'},
	ObjectPropertyType{'FUNCTION', property_comment, .is_varchar, true, 'The comment of the function, which COMMENT sets.'},
	ObjectPropertyType{'FUNCTION', property_created, .is_timestamp_with_time_zone, false, 'The CURRENT_TIMESTAMP of the CREATE FUNCTION that created the function.'},
	ObjectPropertyType{'FUNCTION', property_last_altered, .is_timestamp_with_time_zone, false, 'The CURRENT_TIMESTAMP of the CREATE OR REPLACE FUNCTION that last changed the function, or CREATED if none did.'},
	ObjectPropertyType{'INDEX', property_comment, .is_varchar, true, 'The comment of the index, which COMMENT sets.'},
	ObjectPropertyType{'SCHEMA', property_comment, .is_varchar, true, 'The comment of the schema, which COMMENT sets.'},
	ObjectPropertyType{'SEQUENCE', property_comment, .is_varchar, true, 'The comment of the sequence, which COMMENT sets.'},
	ObjectPropertyType{'TRANSLATION', property_comment, .is_varchar, true, 'The comment of the translation, which COMMENT sets.'},
	ObjectPropertyType{'VIEW', property_comment, .is_varchar, true, 'The comment of the view, which COMMENT sets.'},
]

// object_property_value_type returns the ObjectPropertyValueType of a type.
fn object_property_value_type(typ SQLType) ObjectPropertyValueType {
	return object_property_value_types.filter(it.typ == typ)[0]
}

// object_property_bytes is the value of a property in the file: the tag of its
// type, and then the value. A character string is its UTF-8. A timestamp is
// the same as in a row (see Time.bytes).
fn object_property_bytes(value Value) []u8 {
	mut buf := new_empty_bytes()
	buf.write_u8(object_property_value_type(value.typ.typ).tag)
	if value.typ.typ == .is_varchar {
		buf.write_u8s(value.string_value().bytes())
	} else {
		buf.write_u8s(value.time_value().bytes())
	}

	return buf.bytes()
}

// object_property_value is the opposite of object_property_bytes. It is none
// for the tag of a type that a newer version of vsql added.
fn object_property_value(bytes []u8) ?Value {
	return match bytes[0] {
		1 {
			new_varchar_value(bytes[1..].bytestr())
		}
		2 {
			t := new_time_from_bytes(Type{ typ: .is_timestamp_with_time_zone, size: 6 },
				bytes[1..])
			timestamp_value(t.t, 6, t.time_zone)
		}
		else {
			none
		}
	}
}

// column_property is the name of the property of a column. A column is not an
// object of its own in the file, so its properties are with the properties of
// its table. The name of the column is before the name of the property, such as
// "X".COMMENT. No property of the table itself starts with a double quote.
fn column_property(column_name string, property string) string {
	return '${delimit_identifier(column_name)}.${property}'
}

// schema_object_key, sequence_object_key and collation_object_key are the keys
// of the objects that have the definitions of a schema, a sequence and a
// collation.
fn schema_object_key(name string) []u8 {
	return 'S${name}'.bytes()
}

fn sequence_object_key(name Identifier) []u8 {
	return 'Q${name.storage_id()}'.bytes()
}

fn collation_object_key(name Identifier) []u8 {
	return 'O${name.storage_id()}'.bytes()
}

// object_property_prefix is the start of the key of each Property Object of
// the object with the key owner_key (such as a Function Object) and the TID.
// An older version of vsql does not expire the properties when it drops the
// object. The TID makes sure that vsql never finds them for a new object with
// the same name. The length of owner_key is in the key, so that the parts can
// be read from the key alone.
fn object_property_prefix(owner_key []u8, tid u64) []u8 {
	mut key := new_empty_bytes()
	key.write_u8(`E`)
	key.write_u16(u16(owner_key.len))
	key.write_u8s(owner_key)
	key.write_u64(tid)

	return key.bytes()
}

// object_property_key is the key of the Property Object with the name.
fn object_property_key(owner_key []u8, tid u64, name string) []u8 {
	mut key := object_property_prefix(owner_key, tid)
	key << name.bytes()

	return key
}

// object_property_range is the range of the keys of the properties of an
// object. The name of a property is UTF-8, which never has the octet 0xff.
fn object_property_range(owner_key []u8, tid u64) ([]u8, []u8) {
	start := object_property_prefix(owner_key, tid)
	mut end := start.clone()
	end << u8(0xff)

	return start, end
}

// object_properties returns the properties of the version of an object with
// the key and the TID, by name. It is empty if the file has none, such as for
// an object that an older version of vsql created. It does not have a
// property with a type that only a newer version has.
fn (f &Storage) object_properties(owner_key []u8, tid u64) !map[string]Value {
	start, end := object_property_range(owner_key, tid)
	mut properties := map[string]Value{}
	for object in f.read_visible_objects(start, end)! {
		if value := object_property_value(object.value) {
			properties[object.key[start.len..].bytestr()] = value
		}
	}

	return properties
}

// add_object_properties adds the properties of an object that the current
// transaction creates. The caller has the isolation.
fn (mut f Storage) add_object_properties(owner_key []u8, properties map[string]Value) ! {
	mut names := properties.keys()
	names.sort()
	for name in names {
		value := properties[name] or { continue }
		f.btree.add(new_page_object(object_property_key(owner_key, f.transaction_id, name),
			f.transaction_id, 0, object_property_bytes(value)))!
	}
}

// expire_object_properties expires the properties of an object that the
// current transaction drops. The caller has the isolation.
fn (mut f Storage) expire_object_properties(owner_key []u8, tid u64) ! {
	start, end := object_property_range(owner_key, tid)
	for object in f.read_current_objects(start, end)! {
		f.btree.expire(object.key, object.tid, f.transaction_id)!
	}
}

// expire_column_properties expires the properties of a column that the current
// transaction drops from the table.
fn (mut f Storage) expire_column_properties(table Table, column_name string) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	start := object_property_key(table_object_key(table.id), table.tid, column_property(column_name,
		''))
	mut end := start.clone()
	end << u8(0xff)
	for object in f.read_current_objects(start, end)! {
		f.btree.expire(object.key, object.tid, f.transaction_id)!
	}
}

// move_object_properties keeps the properties of an object when the current
// transaction replaces the version of the object, such as with ALTER TABLE.
// old_tid is the TID of the old version. The key of a property has the TID of
// the object, so each property gets a new key. The value stays as it is in the
// file, because it can have a type that this version does not know. The caller
// has the isolation.
fn (mut f Storage) move_object_properties(owner_key []u8, old_tid u64) ! {
	if old_tid == f.transaction_id {
		return
	}

	start, end := object_property_range(owner_key, old_tid)
	if f.has_concurrent_objects(start, end)! {
		return sqlstate_40001('avoiding concurrent write on object property')
	}
	for object in f.read_current_objects(start, end)! {
		f.btree.expire(object.key, object.tid, f.transaction_id)!
		f.btree.add(new_page_object(object_property_key(owner_key, f.transaction_id,
			object.key[start.len..].bytestr()), f.transaction_id, 0, object.value))!
	}
}

// set_object_property replaces the value of one property of an object that
// already exists. The property is a character string. An empty value removes
// the property. Like a row, a ROLLBACK undoes the change.
fn (mut f Storage) set_object_property(owner_key []u8, tid u64, name string, value string) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	// Two transactions cannot change the same property at the same time. Also,
	// a different transaction cannot replace the object at the same time,
	// because the property would stay with the old version of the object.
	key := object_property_key(owner_key, tid, name)
	if f.has_concurrent_objects(key, key)! || f.has_concurrent_objects(owner_key, owner_key)! {
		return sqlstate_40001('avoiding concurrent write on object property')
	}

	for object in f.read_current_objects(key, key)! {
		f.btree.expire(object.key, object.tid, f.transaction_id)!
	}
	if value != '' {
		f.btree.add(new_page_object(key, f.transaction_id, 0, object_property_bytes(new_varchar_value(value))))!
	}
}

// PropertyOwner is an object that can have properties.
struct PropertyOwner {
	// object_type is the OBJECT_TYPE of VSQL.OBJECT_PROPERTIES.
	object_type string
	// name is the name of the object as SQL (see storage_sql).
	name string
	key  []u8
	tid  u64
}

// object_owners are the objects in the file that can have properties, except
// for the tables. They are ordered by the kind of object and then by name.
fn (f &Storage) object_owners(catalog_name string) ![]PropertyOwner {
	mut owners := []PropertyOwner{}
	for object in f.read_visible_objects('H'.bytes(), 'I'.bytes())! {
		name := new_character_set_from_bytes(object.value, object.tid)!.name
		owners << PropertyOwner{'CHARACTER SET', name.storage_sql(), object.key, object.tid}
	}
	for _, collation in f.collations {
		owners << PropertyOwner{'COLLATION', collation.name.storage_sql(), collation_object_key(collation.name), collation.tid}
	}
	for function in f.all_sql_functions(catalog_name)! {
		owners << PropertyOwner{'FUNCTION', function.name.storage_sql(), sql_function_object_key(function.name), function.tid}
	}
	for _, index in f.all_indexes()! {
		owners << PropertyOwner{'INDEX', index.name.storage_sql(), index_object_key(index.table_id,
			index.id), index.tid}
	}
	for _, schema in f.schemas {
		owners << PropertyOwner{'SCHEMA', delimit_identifier(schema.name), schema_object_key(schema.name), schema.tid}
	}
	for object in f.read_visible_objects('Q'.bytes(), 'R'.bytes())! {
		name := new_sequence_from_bytes(object.value, Sequence{}.value_bytes(), object.tid)!.name
		owners << PropertyOwner{'SEQUENCE', name.storage_sql(), object.key, object.tid}
	}
	for object in f.read_visible_objects('U'.bytes(), 'V'.bytes())! {
		name := new_translation_from_bytes(object.value, object.tid)!.name
		owners << PropertyOwner{'TRANSLATION', name.storage_sql(), object.key, object.tid}
	}
	for _, view in f.all_views()! {
		owners << PropertyOwner{'VIEW', view.name.storage_sql(), view_object_key(view.name), view.tid}
	}
	owners.sort_with_compare(fn (a &PropertyOwner, b &PropertyOwner) int {
		if a.object_type != b.object_type {
			return if a.object_type < b.object_type { -1 } else { 1 }
		}

		return if a.name < b.name { -1 } else { 1 }
	})

	return owners
}

// all_object_properties returns the properties of all of the objects, by the
// start of their keys (see object_property_prefix) and then by name.
fn (f &Storage) all_object_properties() !map[string]map[string]Value {
	mut all := map[string]map[string]Value{}
	for object in f.read_visible_objects('E'.bytes(), 'F'.bytes())! {
		mut key := new_bytes(object.key[1..])
		prefix_len := 1 + 2 + int(key.read_u16()) + 8
		if value := object_property_value(object.value) {
			// V needs unsafe to add to a map of a map when the values have
			// pointers.
			unsafe {
				all[object.key[..prefix_len].bytestr()][object.key[prefix_len..].bytestr()] = value
			}
		}
	}

	return all
}

// created_properties are the properties of an object that the statement
// creates or replaces now. old are the properties of the object that it
// replaces (empty if there is none). A replace keeps the time that the object
// was created, if the file has it, and the other properties, such as COMMENT.
// Thus, only LAST_ALTERED changes.
//
// The time is the CURRENT_TIMESTAMP of the statement, in the time zone of the
// SQL-session.
fn (conn &Connection) created_properties(old map[string]Value) map[string]Value {
	zone := conn.statement_time_zone
	now := timestamp_value(conn.statement_timestamp.add_seconds(int(zone) * 60), 6, zone)

	mut properties := old.clone()
	if property_created !in properties {
		properties[property_created] = now
	}
	properties[property_last_altered] = now

	return properties
}

// routine_time_value is the property (property_created or
// property_last_altered) as a TIME_STAMP of the INFORMATION_SCHEMA, which is a
// TIMESTAMP(2) WITH TIME ZONE. It is NULL when properties does not have it.
//
// ISO/IEC 9075-11:2006, 5.6, TIME_STAMP domain
// ISO/IEC 9075-11:2006, 6.40, ROUTINES base table, Description, 24 and 25
fn routine_time_value(properties map[string]Value, name string) Value {
	value := properties[name] or { return new_null_value(.is_timestamp_with_time_zone) }
	t := value.time_value()

	return timestamp_value(t.t, 2, t.time_zone)
}

// register_object_properties_views registers VSQL.OBJECT_PROPERTIES and
// VSQL.OBJECT_PROPERTY_TYPES.
//
// OBJECT_PROPERTIES has each property of each object of the catalog:
//
// - OBJECT_TYPE is the kind of object, such as FUNCTION. It is COLUMN for a
//   property of a column (see column_property).
// - OBJECT_NAME is the name of the object without the catalog, with each part
//   in double quotes, such as "PUBLIC"."ADD_TWO".
// - PROPERTY_NAME is the name of the property.
// - There is one column for each type (see object_property_value_types). Only
//   the column of the type of the property is not NULL.
//
// The tables are first, ordered by name. Each table has the properties of the
// table, and then of its columns in the order of the columns. The other objects
// are after the tables (see object_owners).
//
// OBJECT_PROPERTY_TYPES has the DATA_TYPE of each property, and VALUE_COLUMN is
// the column of OBJECT_PROPERTIES that has its value. IS_DUMPED is whether a
// dump has it.
fn register_object_properties_views(mut catalog CatalogConnection) ! {
	c := &catalog
	value_columns := object_property_value_types.map('${it.column} ${it.sql}').join(', ')
	register_vsql_view(mut catalog, 'CREATE TABLE OBJECT_PROPERTIES (
		OBJECT_TYPE ${information_schema_character_data} NOT NULL,
		OBJECT_NAME ${information_schema_character_data} NOT NULL,
		PROPERTY_NAME ${information_schema_character_data} NOT NULL,
		${value_columns}
	)',
		vsql_object_properties, fn [c] (mut t VirtualTable) ! {
			all := c.storage.all_object_properties()!
			mut table_names := c.storage.tables.keys()
			table_names.sort()
			for table_name in table_names {
				table := c.storage.table(table_name)
				prefix := object_property_prefix(table_object_key(table.id), table.tid).bytestr()
				properties := (all[prefix] or { continue }).clone()
				name := table.name.storage_sql()
				next_object_properties(mut t, 'TABLE', name, properties, '')
				for column in table.columns {
					column_name := column.name.sub_entity_name
					next_object_properties(mut t, 'COLUMN', '${name}.${delimit_identifier(column_name)}',
						properties, column_property(column_name, ''))
				}
			}
			for owner in c.storage.object_owners(c.catalog_name)! {
				properties := (all[object_property_prefix(owner.key, owner.tid).bytestr()] or {
					continue
				}).clone()
				next_object_properties(mut t, owner.object_type, owner.name, properties, '')
			}
			t.done()
		})!

	register_vsql_view(mut catalog, 'CREATE TABLE OBJECT_PROPERTY_TYPES (
		OBJECT_TYPE ${information_schema_character_data} NOT NULL,
		PROPERTY_NAME ${information_schema_character_data} NOT NULL,
		DATA_TYPE ${information_schema_character_data} NOT NULL,
		VALUE_COLUMN ${information_schema_character_data} NOT NULL,
		IS_DUMPED ${information_schema_yes_or_no} NOT NULL,
		DESCRIPTION ${information_schema_character_data} NOT NULL
	)',
		vsql_object_property_types, fn (mut t VirtualTable) ! {
			for property in object_property_types {
				value_type := object_property_value_type(property.typ)
				row := [new_varchar_value(property.object_type), new_varchar_value(property.name),
					new_varchar_value(value_type.sql), new_varchar_value(value_type.column),
					yes_or_no(property.is_dumped), new_varchar_value(property.description)]
				t.next_values(row)
			}
			t.done()
		})!
}

// next_object_properties adds a row to VSQL.OBJECT_PROPERTIES for each of the
// properties with a name that starts with column (see column_property), by
// name. column is empty for the properties of the object itself.
fn next_object_properties(mut t VirtualTable, object_type string, name string, properties map[string]Value, column string) {
	mut keys := properties.keys().filter(if column == '' {
		!it.starts_with('"')
	} else {
		it.starts_with(column)
	})
	keys.sort()
	for key in keys {
		value := properties[key] or { continue }
		mut row := [new_varchar_value(object_type), new_varchar_value(name),
			new_varchar_value(key[column.len..])]
		for value_type in object_property_value_types {
			row << if value.typ.typ == value_type.typ {
				value
			} else {
				new_null_value(value_type.typ)
			}
		}
		t.next_values(row)
	}
}
