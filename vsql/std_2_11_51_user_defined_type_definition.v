module vsql

import sync
import time

// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>
//
// This file contains CREATE TYPE for a distinct type (S011).
//
// A distinct type has a source type, which is a predefined type. vsql stores a
// value of the distinct type the same as a value of the source type, but the
// two types are different:
//
// - A comparison, an operator or a function cannot use one in place of the
//   other (see comparable, arithmetic_type and function_cost).
// - A CAST can convert between the two types, but not between the distinct type
//   and any other type. A store assignment does the same cast (see
//   check_distinct_cast).
//
// vsql does not find a distinct type when it parses the SQL. It finds the type
// by its name when it runs a statement or reads a definition from the file. This
// is the same as for a domain (see Connection.domain). After that, only
// Type.distinct makes the type different from its source type.
//
// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.8.4.1, Introduction to user-defined types
// ISO/IEC 9075-1:2023, 4.8.4.2, Distinct types
// ISO/IEC 9075-2:2023, 4.9.1, Introduction to user-defined types

// distinct_types_file_format_version is the Read Version and Write Version
// that the first distinct type raises. An older version of vsql finds a domain,
// not a distinct type, for the name in the definition of a column. Thus it
// would read the wrong values from the table.
const distinct_types_file_format_version = u16(17)

// distinct_type_functions are the aggregate functions that a distinct type can
// use, because they are for all types. MAX, MIN and ANY_VALUE return a value of
// their argument, so the result has the distinct type.
const distinct_type_functions = ['ANY_VALUE', 'COUNT', 'MAX', 'MIN']

// A DistinctType is a distinct type, which is a user-defined type that is always
// instantiable and final.
//
// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, General Rules, 1.a to 1.e
pub struct DistinctType {
	// The tid is the transaction ID that created this type.
	tid u64
pub:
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
	return t.bytes().bytestr() + ';'
}

// bytes is how the file has the type, which is the CREATE TYPE statement
// without the semicolon.
fn (t DistinctType) bytes() []u8 {
	return 'CREATE TYPE ${t.name.storage_sql()} AS ${t.typ}'.bytes()
}

// data_type is the type of a value of the distinct type. The name must have its
// catalog, because two catalogs can have a type with the same name.
fn (t DistinctType) data_type() Type {
	return Type{
		...t.typ
		distinct: distinct_type_number(t.name)
	}
}

fn new_distinct_type_from_bytes(data []u8, tid u64) !DistinctType {
	stmt := parse_definition(data)! as UserDefinedTypeDefinition

	return DistinctType{
		tid:  tid
		name: stmt.name
		typ:  stmt.typ
	}
}

// DistinctNames has the name of each Type.distinct. The numbers are only for
// this process: a file has the names. A number is smaller than a name, and there
// is a Type in each Value.
struct DistinctNames {
mut:
	mutex   &sync.Mutex  = sync.new_mutex()
	names   []Identifier = [Identifier{}]
	numbers map[string]u32
}

const distinct_names = &DistinctNames{}

// distinct_type_number is the Type.distinct for a name with its catalog, which is
// the same each time.
fn distinct_type_number(name Identifier) u32 {
	mut names := unsafe { &DistinctNames(distinct_names) }
	id := name.id()
	names.mutex.lock()
	defer {
		names.mutex.unlock()
	}
	if number := names.numbers[id] {
		return number
	}
	number := u32(names.names.len)
	names.names << name
	names.numbers[id] = number

	return number
}

// is_distinct is true for a distinct type.
fn (t Type) is_distinct() bool {
	return t.distinct != 0
}

// distinct_name is the full name of the distinct type, or an empty name for a
// predefined type.
fn (t Type) distinct_name() Identifier {
	mut names := unsafe { &DistinctNames(distinct_names) }
	names.mutex.lock()
	defer {
		names.mutex.unlock()
	}

	return names.names[t.distinct]
}

// source_type is the source type of a distinct type. A predefined type does not
// change.
fn (t Type) source_type() Type {
	return Type{
		...t
		distinct: 0
	}
}

// distinct_type returns the distinct type with the name, which can be without a
// schema. It is none if there is no such type. The name can then be a domain
// (see domain).
fn (mut conn Connection) distinct_type(name Identifier) ?DistinctType {
	ident := conn.resolve_schema_identifier(name) or { return none }
	typ := conn.catalog_for(ident).storage.distinct_types[ident.storage_id()] or { return none }

	return DistinctType{
		...typ
		name: ident
	}
}

// cast_distinct_type is Connection.distinct_type for the target of a CAST (see
// cast_domain).
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, Syntax Rules, 12
fn (mut c Compiler) cast_distinct_type(name Identifier) ?DistinctType {
	scope := c.enter_definition_schema()
	defer {
		c.leave_definition_schema(scope)
	}

	return c.conn.distinct_type(name)
}

// flag_type_name flags the name of a domain (F251) or a distinct type (S011)
// that is a data type in the statement. A CREATE SCHEMA can use a type that it
// also creates.
fn (mut conn Connection) flag_type_name(stmt Stmt, name Identifier) {
	mut is_distinct := conn.distinct_type(name) != none
	if stmt is SchemaDefinition {
		for element in stmt.elements {
			if element is UserDefinedTypeDefinition {
				is_distinct = is_distinct || element.name.entity_name == name.entity_name
			}
		}
	}
	conn.flag(if is_distinct { 'S011' } else { 'F251' })
}

// routine_type is the type of a parameter or the result of a new routine. A name
// must be a distinct type, because a <data type> cannot be a domain.
fn (mut conn Connection) routine_type(typ Type, name Identifier) !Type {
	if name.entity_name == '' {
		return typ
	}
	distinct := conn.distinct_type(name) or {
		domain := conn.domain(name)!
		return sqlstate_42601('a parameter or result of a routine cannot be the domain ${domain.name}')
	}

	return distinct.data_type()
}

// data_type_in is data_type for a type of the catalog,
// for a definition from the file. The file does not have the name of the
// catalog.
fn (t DistinctType) data_type_in(catalog_name string) Type {
	return DistinctType{
		...t
		name: Identifier{
			...t.name
			catalog_name: catalog_name
		}
	}.data_type()
}

// routine_type is Connection.routine_type for a routine from the file. DROP TYPE
// does not leave a routine without its type, so the type exists.
fn (f &Storage) routine_type(typ Type, name Identifier, catalog_name string) Type {
	distinct := f.distinct_types[name.storage_id()] or { return typ }

	return distinct.data_type_in(catalog_name)
}

// check_distinct_cast returns an error if vsql cannot cast from to the type to.
// One of them is a distinct type, or they are two different distinct types.
// CREATE TYPE creates two casts, which are also for an assignment:
//
// - From the source type to the distinct type. A value of a type that has the
//   source type in its type precedence list is also possible, such as a
//   SMALLINT for an INTEGER.
// - From the distinct type to exactly the source type.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, Syntax Rules, 12
// ISO/IEC 9075-2:2023, 9.2, Store assignment, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, General Rules, 2.b
fn check_distinct_cast(from Type, to Type) ! {
	is_valid := if from.is_distinct() && to.is_distinct() {
		false
	} else if to.is_distinct() {
		is_in_precedence_list(to.typ, from.typ)
	} else {
		from.typ == to.typ && from.size == to.size && from.scale == to.scale
	}
	if !is_valid {
		return sqlstate_42846(from, to)
	}
}

// is_in_precedence_list is true if t is in the type precedence list of the
// predefined type of.
//
// ISO/IEC 9075-2:2023, 9.7, Type precedence list determination, Syntax Rules, 5 to 16
fn is_in_precedence_list(t SQLType, of SQLType) bool {
	if t == of {
		return true
	}

	return match of {
		.is_character { t in [.is_varchar, .is_clob] }
		.is_varchar { t == .is_clob }
		.is_binary { t in [.is_varbinary, .is_blob] }
		.is_varbinary { t == .is_blob }
		.is_date, .is_timestamp_without_time_zone, .is_timestamp_with_time_zone {
			t in [
				.is_timestamp_without_time_zone,
				.is_timestamp_with_time_zone,
			]
		}
		.is_time_without_time_zone, .is_time_with_time_zone {
			t in [
				.is_time_without_time_zone,
				.is_time_with_time_zone,
			]
		}
		.is_decfloat { false }
		else { implicit_numeric_cast_cost(of, t) != none }
	}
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
	name := conn.new_object_name(stmt.name, false)!
	mut catalog := conn.catalog_for(name)

	conn.check_type_name(name)!

	// vsql keeps the source type as it is, also for a numeric type.
	//
	// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, Syntax Rules, 7.a
	check_data_type(stmt.typ)!

	// The casts between the type and its source type, and the ordering of the
	// type, are implicit (see check_distinct_cast and comparable).
	//
	// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, General Rules, 2
	catalog.storage.create_distinct_type(DistinctType{
		name: name
		typ:  stmt.typ
	})!
}

// check_type_name is an error if the schema already has a domain or a distinct
// type with the name. The two kinds of types have the same names, because a
// data type can be one or the other.
//
// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, Syntax Rules, 3
fn (mut conn Connection) check_type_name(name Identifier) ! {
	for kind in [u8(`D`), `M`] {
		if conn.has_object(kind, name)! {
			return duplicate_object(kind, name.str())
		}
	}
	conn.check_name_of_other_connections([u8(`D`), `M`], name)!
}

fn (stmt UserDefinedTypeDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE TYPE')
}

// user_defined_type_definition is a <user-defined type definition>, which is
// flagged with S011. FINAL is implicit for a distinct type.
//
// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, Syntax Rules, 5.a and 7.c
fn (mut p Parser) user_defined_type_definition() !UserDefinedTypeDefinition {
	p.expect(token_create)!
	p.expect(token_type)!
	name := p.distinct_type_name()!
	p.expect(token_as)!
	typ := p.data_type()!
	p.accept(token_final)
	p.flag('S011')

	return UserDefinedTypeDefinition{
		name: name
		typ:  typ
	}
}
