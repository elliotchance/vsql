module vsql

import time

// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>
//
// This file contains CREATE TYPE for a distinct type (S011).
//
// A distinct type is a data type with a name that is different from its source
// type, which is a predefined type. A value of the distinct type is not a value
// of the source type: it needs an explicit CAST (see check_assignable,
// check_cast and comparable). The type of the value has the name of the
// distinct type (see Type.distinct_name).
//
// ISO/IEC 9075-1:2023, 4.8.4.2, Distinct types

// distinct_types_file_format_version is the Read Version and Write Version
// that the first distinct type raises, because an older version of vsql cannot
// read a table that uses one (see "Compatibility" in the "File Format" docs).
const distinct_types_file_format_version = u16(15)

// distinct_type_functions are the aggregate functions that the standard
// defines for every data type, so a distinct type can use them (S011). MAX,
// MIN and ANY_VALUE return a value of their argument, so the result keeps the
// name of the distinct type.
const distinct_type_functions = ['ANY_VALUE', 'COUNT', 'MAX', 'MIN']

// A DISTINCT TYPE, which is a user-defined type. A distinct type is always
// instantiable and final, so its descriptor has only the name and the source
// type.
//
// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, General Rules, 1.a to 1.e
pub struct DistinctType {
mut:
	// The tid is the transaction ID that created this type.
	tid u64
pub mut:
	// name is the name of the type, with the schema.
	name Identifier
	// typ is the source type, which is a predefined type.
	typ Type
}

// str returns the CREATE TYPE definition (with the semicolon at the end)
// like::
//
//   CREATE TYPE "PUBLIC"."EUROS" AS NUMERIC(10, 2);
pub fn (t DistinctType) str() string {
	return t.definition_sql() + ';'
}

// definition_sql returns the CREATE TYPE definition without the semicolon,
// which is how the type is stored in the file.
fn (t DistinctType) definition_sql() string {
	return 'CREATE TYPE ${t.name.storage_sql()} AS ${t.typ}'
}

// definition_bytes is how the type is stored in the file: its CREATE TYPE
// statement (without the semicolon).
fn (t DistinctType) definition_bytes() []u8 {
	return t.definition_sql().bytes()
}

// find_distinct_type returns the distinct type with the SQL name (see
// Type.distinct_name), or none.
fn find_distinct_type(types []DistinctType, name string) ?DistinctType {
	for typ in types {
		if typ.name.storage_sql() == name {
			return typ
		}
	}

	return none
}

fn new_distinct_type_from_bytes(data []u8, tid u64) !DistinctType {
	stmt := parse_definition(data)!
	if stmt is UserDefinedTypeDefinition {
		mut typ := stmt.distinct_type(stmt.name)
		typ.tid = tid

		return typ
	}

	return sqlstate_xx001('not a user-defined type definition: ${data.bytestr()}')
}

// UserDefinedTypeDefinition is a <user-defined type definition> that defines a
// distinct type. A structured type (S023) is not supported.
struct UserDefinedTypeDefinition {
	name Identifier
	typ  Type
}

fn (stmt UserDefinedTypeDefinition) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	stmt.create(mut conn)!

	return new_result_msg('CREATE TYPE 1', elapsed_parse, t.elapsed())
}

// create creates the distinct type. The caller must have the write connection
// open.
fn (stmt UserDefinedTypeDefinition) create(mut conn Connection) ! {
	type_name := conn.resolve_schema_identifier(stmt.name)!
	check_writable_schema(type_name)!
	mut catalog := conn.catalog_for(type_name)

	// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, Syntax Rules, 3
	if _ := catalog.storage.distinct_type(type_name) {
		return sqlstate_42p07('type', type_name.str()) // duplicate type
	}
	// A domain is also a data type, so it has the same namespace.
	if _ := catalog.storage.domain(type_name) {
		return sqlstate_42p07('domain', type_name.str())
	}

	// The source type is SDT: vsql keeps the predefined type as it is, also
	// for an exact or approximate numeric (Syntax Rules 7.a.i to 7.a.iii).
	//
	// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, Syntax Rules, 7.a
	check_data_type(stmt.typ)!

	// The casts between the type and its source type, and the ordering of the
	// type, are implicit in vsql (see check_cast and comparable).
	//
	// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, General Rules, 2
	catalog.storage.create_distinct_type(stmt.distinct_type(type_name))!
}

// distinct_type returns the distinct type that the definition describes.
fn (stmt UserDefinedTypeDefinition) distinct_type(type_name Identifier) DistinctType {
	return DistinctType{
		name: type_name
		typ:  stmt.typ
	}
}

fn (stmt UserDefinedTypeDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE TYPE')
}

// user_defined_type_definition is a <user-defined type definition>, which is
// flagged with S011.
fn (mut p Parser) user_defined_type_definition() !UserDefinedTypeDefinition {
	p.expect(token_create)!
	p.expect(token_type)!
	name := p.distinct_type_name()!
	p.expect(token_as)!
	// The source type can be a domain or a distinct type here, but only so that
	// vsql can say that it must be a predefined type.
	typ := p.collated_data_type(true, true)!
	// The representation of a distinct type is a <predefined type>.
	//
	// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, Syntax Rules, 5.a
	// FINAL is implied for a distinct type, but it can be written.
	//
	// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, Syntax Rules, 7.c
	p.accept(token_final)
	if typ.is_distinct() || p.last_domain.entity_name != '' {
		return sqlstate_42601('the source type of a distinct type must be a predefined type')
	}
	p.flag('S011')

	return UserDefinedTypeDefinition{
		name: name
		typ:  typ
	}
}
