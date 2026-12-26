module vsql

// ISO/IEC 9075-2:2023, 13.5, Data type correspondences
//
// This file contains the host language type for each SQL data type.
//
// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.10.3, Parameter passing and data type
// correspondences
// ISO/IEC 9075-1:2023, 4.10.3.1, General parameter passing and data type
// correspondence information
// ISO/IEC 9075-1:2023, 4.10.3.2, Data type correspondences
// ISO/IEC 9075-2:2023, 4.2.3, Host language data types

// max_utf8_octets is k, the maximum number of octets of a character in the
// character set of a host parameter (UTF8), which is implementation-defined.
//
// ISO/IEC 9075-2:2023, 13.5, Data type correspondences, Table 20
const max_utf8_octets = 4

// HostParameterType is the <data type> of a host parameter that has a C data
// type in Table 20, "Data type correspondences for C". The length is only for:
//
// - CHARACTER, CHARACTER VARYING and CHARACTER LARGE OBJECT (in characters).
// - BINARY, BINARY VARYING and BINARY LARGE OBJECT (in octets).
//
// national is true for NATIONAL CHARACTER, NATIONAL CHARACTER VARYING and
// NATIONAL CHARACTER LARGE OBJECT. Their other properties are the same as
// CHARACTER, CHARACTER VARYING and CHARACTER LARGE OBJECT, because the
// national character set is also UTF8.
struct HostParameterType {
	typ      SQLType
	length   int
	national bool
	// character_set is the <character set specification> of the declaration,
	// if it has one (F461). A <national character string type> does not have
	// one (6.1).
mut:
	character_set ?CharacterSetName
}

// host_parameter_type reads a <host parameter data type>. You cannot use the
// types that vsql has, but that are 'None' in Table 20 (for example NUMERIC,
// DECIMAL, FLOAT, DATE, TIME and TIMESTAMP). vsql does not support a
// <locator indication>. The <large object length> of a CHARACTER LARGE OBJECT
// or BINARY LARGE OBJECT must be a number of characters (or octets), without
// K, M or G.
//
// ISO/IEC 9075-2:2023, 13.3, <externally-invoked procedure>, Syntax Rules, 11.b.ii.1
fn (mut t ModuleTokens) host_parameter_type(name string) !HostParameterType {
	mut typ := t.host_parameter_type_body(name)!
	// A <character set specification> is only for a <character string type>,
	// not a <national character string type> (6.1).
	if typ.typ in [.is_character, .is_varchar, .is_clob] && !typ.national
		&& t.accept('CHARACTER') {
		t.expect('SET')!
		typ.character_set = t.character_set_specification()!
	}

	return typ
}

fn (mut t ModuleTokens) host_parameter_type_body(name string) !HostParameterType {
	word := t.next_word()
	match word {
		'CLOB', 'BLOB' {
			return t.large_object_type(name, word == 'CLOB')
		}
		'CHARACTER', 'CHAR', 'VARCHAR' {
			return t.character_type(name, word)
		}
		// NATIONAL CHARACTER is the same as CHARACTER (F421), but vsql keeps
		// it, so that the flagger can flag it.
		'NATIONAL', 'NCHAR', 'NCLOB' {
			if word == 'NCLOB' {
				return HostParameterType{
					...t.large_object_type(name, true)!
					national: true
				}
			}
			if word == 'NATIONAL' && !t.accept('CHARACTER') {
				t.expect('CHAR')!
				if t.accept('LARGE') {
					return sqlstate_42601('host parameter :${name}: NATIONAL CHAR LARGE OBJECT must be NATIONAL CHARACTER LARGE OBJECT')
				}
			}

			return HostParameterType{
				...t.character_type(name, 'CHARACTER')!
				national: true
			}
		}
		'BINARY', 'VARBINARY' {
			if word == 'BINARY' && t.accept('LARGE') {
				t.expect('OBJECT')!
				return t.large_object_type(name, false)
			}
			varying := word == 'VARBINARY' || t.accept('VARYING')
			mut length := 1
			if t.accept('(') {
				length = t.length()!
				t.expect(')')!
			} else if varying {
				return sqlstate_42601('host parameter :${name}: BINARY VARYING must have a length')
			}

			return HostParameterType{ typ: if varying { .is_varbinary } else { .is_binary }, length: length }
		}
		'SMALLINT' {
			return HostParameterType{ typ: .is_smallint }
		}
		'INTEGER', 'INT' {
			return HostParameterType{ typ: .is_integer }
		}
		'BIGINT' {
			return HostParameterType{ typ: .is_bigint }
		}
		'REAL' {
			return HostParameterType{ typ: .is_real }
		}
		'BOOLEAN' {
			return HostParameterType{ typ: .is_boolean }
		}
		'DOUBLE' {
			t.expect('PRECISION')!
			return HostParameterType{ typ: .is_double_precision }
		}
		else {
			return sqlstate_42601('host parameter :${name}: the data type must be CHARACTER, CHARACTER VARYING, CHARACTER LARGE OBJECT, NATIONAL CHARACTER, NATIONAL CHARACTER VARYING, NATIONAL CHARACTER LARGE OBJECT, BINARY, BINARY VARYING, BINARY LARGE OBJECT, SMALLINT, INTEGER, BIGINT, REAL, DOUBLE PRECISION or BOOLEAN')
		}
	}
}

// character_type reads the rest of a CHARACTER, CHARACTER VARYING or CHARACTER
// LARGE OBJECT after its first word (CHARACTER, CHAR or VARCHAR).
fn (mut t ModuleTokens) character_type(name string, word string) !HostParameterType {
	if word != 'VARCHAR' && t.accept('LARGE') {
		t.expect('OBJECT')!
		return t.large_object_type(name, true)
	}
	varying := word == 'VARCHAR' || t.accept('VARYING')
	mut length := 1
	if t.accept('(') {
		length = t.length()!
		t.expect(')')!
	} else if varying {
		return sqlstate_42601('host parameter :${name}: CHARACTER VARYING must have a length')
	}

	return HostParameterType{ typ: if varying { .is_varchar } else { .is_character }, length: length }
}

// large_object_type reads the length of a CHARACTER LARGE OBJECT (if is_clob
// is true) or BINARY LARGE OBJECT. The length is necessary, because it is the
// size of the data portion of the C struct.
fn (mut t ModuleTokens) large_object_type(name string, is_clob bool) !HostParameterType {
	typ := if is_clob { SQLType.is_clob } else { SQLType.is_blob }
	if !t.accept('(') {
		return sqlstate_42601('host parameter :${name}: ${typ} must have a length')
	}
	length := t.length()!
	t.expect(')')!

	return HostParameterType{ typ: typ, length: length }
}

// c_declaration returns the C data type of a host parameter, such as "long *x":
//
// - A character string is a char array, and a BINARY(L) is a char array of L
//   octets.
// - A BINARY VARYING(L) is a struct with a length and the data (see
//   vsql_m_varbinary in the C runtime). Each program declares this struct, and
//   two struct types without a tag are not compatible in C. Thus, the C
//   function gets it as a void pointer.
// - A CHARACTER LARGE OBJECT(L) and a BINARY LARGE OBJECT(L) are the same type
//   of struct (with L*k and L octets), and also a void pointer.
// - All other types are a pointer to a number.
//
// ISO/IEC 9075-2:2023, 9.3, Passing a value from a host language to the SQL-server, General Rules, 3 and 4.b
// ISO/IEC 9075-2:2023, 9.4, Passing a value from the SQL-server to a host language, General Rules, 2 and 3.b
// ISO/IEC 9075-2:2023, 13.5, Data type correspondences, Table 22
fn (t HostParameterType) c_declaration(name string) string {
	return match t.typ {
		.is_character, .is_varchar { 'char ${name}[${t.size()}]' }
		.is_binary { 'char ${name}[${t.length}]' }
		.is_varbinary, .is_clob, .is_blob { 'void *${name}' }
		.is_smallint { 'short *${name}' }
		.is_integer, .is_boolean { 'long *${name}' }
		.is_bigint { 'long long *${name}' }
		.is_real { 'float *${name}' }
		else { 'double *${name}' }
	}
}

// c_parameter returns the struct vsql_m_param (see the C runtime) that binds a
// host parameter to a dynamic parameter:
//
// - A BOOLEAN goes to libvsql as 'TRUE' or 'FALSE', because libvsql cannot cast
//   a number to a BOOLEAN.
// - An INTEGER goes to libvsql as a VSQL_M_LONG.
// - A BINARY(L) goes to libvsql as its L octets.
// - A BINARY VARYING(L) or BINARY LARGE OBJECT(L) goes to libvsql as the octets
//   of its data portion, with the length of its length portion.
// - The length portion of a CHARACTER LARGE OBJECT(L) is in characters. Thus,
//   the C runtime calculates the octets of that number of characters (see
//   vsql_m_clob_octets).
// - All other values go to libvsql with no change.
//
// ISO/IEC 9075-2:2023, 9.3, Passing a value from a host language to the SQL-server, General Rules, 5.e.ii and 5.j
// ISO/IEC 9075-2:2023, 9.3, Passing a value from a host language to the SQL-server, General Rules, 5.h.i and 5.h.ii
// ISO/IEC 9075-2:2023, 9.3, Passing a value from a host language to the SQL-server, General Rules, 5.f, 5.f.i, 5.f.i.1 and 5.f.ii
fn (t HostParameterType) c_parameter(name string) string {
	return match t.typ {
		.is_blob {
			'{SQL_BLOB, SQL_BLOB, ${t.length}, ((struct vsql_m_varbinary *)${name})->data, (SQLINTEGER)((struct vsql_m_varbinary *)${name})->length}'
		}
		.is_clob {
			'{SQL_CLOB, SQL_CLOB, ${t.length}, vsql_m_clob_data(${name}), vsql_m_clob_octets(${name}, ${t.length * max_utf8_octets})}'
		}
		.is_binary {
			'{SQL_BINARY, SQL_BINARY, ${t.length}, ${name}, ${t.length}}'
		}
		.is_varbinary {
			'{SQL_VARBINARY, SQL_VARBINARY, ${t.length}, ((struct vsql_m_varbinary *)${name})->data, (SQLINTEGER)((struct vsql_m_varbinary *)${name})->length}'
		}
		.is_character { '{SQL_CHAR, SQL_CHAR, ${t.length}, ${name}, SQL_NTS}' }
		.is_varchar { '{SQL_CHAR, SQL_VARCHAR, ${t.length}, ${name}, SQL_NTS}' }
		.is_smallint { '{SQL_SMALLINT, SQL_SMALLINT, 0, ${name}, 0}' }
		.is_integer { '{VSQL_M_LONG, SQL_INTEGER, 0, ${name}, 0}' }
		.is_bigint { '{SQL_BIGINT, SQL_BIGINT, 0, ${name}, 0}' }
		.is_real { '{SQL_REAL, SQL_REAL, 0, ${name}, 0}' }
		.is_boolean {
			'{SQL_CHAR, SQL_BOOLEAN, 0, (SQLPOINTER)(*${name} ? "TRUE" : "FALSE"), SQL_NTS}'
		}
		else { '{SQL_DOUBLE, SQL_DOUBLE, 0, ${name}, 0}' }
	}
}

// c_target is the struct vsql_m_target (see the C runtime) that a value of the
// row of a <select statement: single row> is assigned to. max_indicator is 0
// (zero) if it has no indicator parameter.
fn (t HostParameterType) c_target(name string, max_indicator int) string {
	length := if t.is_string() || t.is_binary() || t.is_large_object() { t.length } else { 0 }

	return '{${t.c_code()}, ${length}, ${name}, ${max_indicator}, 0}'
}

// max_indicator is the largest length of a string that an indicator parameter
// of this type can contain. The C runtime counts it in a SQLINTEGER, which fits
// in an INTEGER or BIGINT.
//
// ISO/IEC 9075-2:2023, 9.1, Retrieval assignment, General Rules, 5.a and 6.a
fn (t HostParameterType) max_indicator() int {
	return if t.typ == .is_smallint { 32767 } else { 2147483647 }
}

// c_code returns the C constant of the code of the SQL data type (Table 28,
// "Codes used for SQL data types in Dynamic SQL"), such as SQL_INTEGER.
fn (t HostParameterType) c_code() string {
	return match t.typ {
		.is_character { 'SQL_CHAR' }
		.is_varchar { 'SQL_VARCHAR' }
		.is_binary { 'SQL_BINARY' }
		.is_varbinary { 'SQL_VARBINARY' }
		.is_clob { 'SQL_CLOB' }
		.is_blob { 'SQL_BLOB' }
		.is_smallint { 'SQL_SMALLINT' }
		.is_integer { 'SQL_INTEGER' }
		.is_bigint { 'SQL_BIGINT' }
		.is_real { 'SQL_REAL' }
		.is_boolean { 'SQL_BOOLEAN' }
		else { 'SQL_DOUBLE' }
	}
}

// c_type is the C data type of an exact numeric, such as "long".
fn (t HostParameterType) c_type() string {
	return t.c_declaration('').all_before(' *')
}

// sql is the SQL data type, such as CHARACTER VARYING(10) or NATIONAL
// CHARACTER(3), with the <character set specification> if it has one.
fn (t HostParameterType) sql() string {
	mut s := if t.national {
		'NATIONAL ${t.typ}(${t.length})'
	} else if t.is_string() || t.is_binary() || t.is_large_object() {
		'${t.typ}(${t.length})'
	} else {
		t.typ.str()
	}
	if character_set := t.character_set {
		s += ' CHARACTER SET ${character_set}'
	}

	return s
}

// size is the size in bytes of the char array of a CHARACTER(L) or CHARACTER
// VARYING(L), which is (L+1)*k. The value is up to L*k bytes, then the null character.
//
// ISO/IEC 9075-2:2023, 9.4, Passing a value from the SQL-server to a host language, General Rules, 5.b
// ISO/IEC 9075-2:2023, 13.5, Data type correspondences, Table 20
fn (t HostParameterType) size() int {
	return (t.length + 1) * max_utf8_octets
}

fn (t HostParameterType) is_string() bool {
	return t.typ in [.is_character, .is_varchar]
}

// is_binary is true for BINARY and BINARY VARYING.
fn (t HostParameterType) is_binary() bool {
	return t.typ in [.is_binary, .is_varbinary]
}

// is_large_object is true for CHARACTER LARGE OBJECT and BINARY LARGE OBJECT.
fn (t HostParameterType) is_large_object() bool {
	return t.typ in [.is_clob, .is_blob]
}

fn (t HostParameterType) is_exact_numeric() bool {
	return t.typ in [.is_smallint, .is_integer, .is_bigint]
}
