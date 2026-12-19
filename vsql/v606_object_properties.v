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
// the documentation of the properties, so each new property must be here.
const object_property_types = [
	ObjectPropertyType{'FUNCTION', property_created, .is_timestamp_with_time_zone, false, 'The CURRENT_TIMESTAMP of the CREATE FUNCTION that created the function.'},
	ObjectPropertyType{'FUNCTION', property_last_altered, .is_timestamp_with_time_zone, false, 'The CURRENT_TIMESTAMP of the CREATE OR REPLACE FUNCTION that last changed the function, or CREATED if none did.'},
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
	// A local, because -autofree does not free a call result that is an
	// argument.
	bytes := if value.typ.typ == .is_varchar {
		value.string_value().bytes()
	} else {
		value.time_value().bytes()
	}
	buf.write_u8s(bytes)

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
// object. The name of a property is ASCII, so it is before the octet 0xff.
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

// created_properties are the properties of an object that the statement
// creates or replaces now. old are the properties of the object that it
// replaces (empty if there is none). A replace keeps the time that the object
// was created, if the file has it. Thus, only LAST_ALTERED changes.
//
// The time is the CURRENT_TIMESTAMP of the statement, in the time zone of the
// SQL-session.
fn (conn &Connection) created_properties(old map[string]Value) map[string]Value {
	zone := conn.statement_time_zone
	now := timestamp_value(conn.statement_timestamp.add_seconds(int(zone) * 60), 6, zone)

	// Each property has its own copy, because -autofree frees both.
	mut properties := map[string]Value{}
	if created := old[property_created] {
		properties[property_created] = created.clone()
	} else {
		properties[property_created] = now.clone()
	}
	properties[property_last_altered] = now.clone()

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
// - OBJECT_TYPE is the kind of object, such as FUNCTION.
// - OBJECT_NAME is the name of the object without the catalog, with each part
//   in double quotes, such as "PUBLIC"."ADD_TWO".
// - PROPERTY_NAME is the name of the property.
// - There is one column for each type (see object_property_value_types). Only
//   the column of the type of the property is not NULL.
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
			for function in c.storage.all_sql_functions(c.catalog_name)! {
				name := '${delimit_identifier(function.name.schema_name)}.${delimit_identifier(function.name.entity_name)}'
				mut properties := function.properties.keys()
				properties.sort()
				for property in properties {
					value := function.properties[property] or { continue }
					mut row := [new_varchar_value('FUNCTION'), new_varchar_value(name),
						new_varchar_value(property)]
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
				// A local, as in OBJECT_PROPERTIES.
				row := [new_varchar_value(property.object_type), new_varchar_value(property.name),
					new_varchar_value(value_type.sql), new_varchar_value(value_type.column),
					yes_or_no(property.is_dumped), new_varchar_value(property.description)]
				t.next_values(row)
			}
			t.done()
		})!
}
