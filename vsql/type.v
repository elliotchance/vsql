// type.v contains internal definitions and utilities for SQL data types.

module vsql

import math

// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.6, SQL data types
// ISO/IEC 9075-1:2023, 4.6.1, General data type information
// ISO/IEC 9075-1:2023, 4.6.3, Predefined types
// ISO/IEC 9075-2:2023, 4.8, JSON types
// ISO/IEC 9075-2:2023, 4.8.1, Introduction to JSON types

// Type is a fully-qualified SQL type, such as the type of a column or a value.
pub struct Type {
pub mut:
	// typ is the base SQL type.
	typ SQLType
	// size is the size of the type, such as the length of a string or the
	// precision of a number.
	size int
	// scale is the scale of a numeric type.
	scale i16
	// not_null is true for a NOT NULL type.
	not_null bool
	// octets is true when the size of a character string type is in octets
	// (such as CHARACTER VARYING(10 OCTETS)) rather than characters.
	octets bool
	// collation is the collation of a character string type, and its collation
	// derivation (see Collation). It is 0 for the default collation of the
	// character set.
	collation Collation
	// character_set is the name of the character set of a character string
	// type (see CharacterSetName.type_name). It is a name in the
	// INFORMATION_SCHEMA (see character_set_names), or the name and schema of
	// a character set that CREATE CHARACTER SET created. It is empty if the
	// type has no CHARACTER SET, which is UTF8.
	character_set string
	// distinct_name is the name of the distinct type (S011) as SQL, such as
	// "PUBLIC"."EUROS", and empty for a predefined type. typ, size and scale
	// are then the source type, which is how the value is stored. It is a
	// string, not an Identifier, because a Type is copied with each value.
	distinct_name string
}

// is_distinct is true for a distinct type (S011).
fn (t Type) is_distinct() bool {
	return t.distinct_name != ''
}

// named returns t as the distinct type with the name.
fn (t Type) named(name Identifier) Type {
	return Type{
		...t
		distinct_name: name.storage_sql()
	}
}

// without_distinct returns t as its source type.
fn (t Type) without_distinct() Type {
	return Type{
		...t
		distinct_name: ''
	}
}

// SQLType is the fundamental SQL type, without its size or precision.
pub enum SQLType {
	is_bigint                      // BIGINT
	is_boolean                     // BOOLEAN
	is_character                   // CHARACTER(n), CHAR(n), CHARACTER and CHAR
	is_double_precision            // DOUBLE PRECISION, FLOAT and FLOAT(n)
	is_integer                     // INTEGER and INT
	is_real                        // REAL
	is_smallint                    // SMALLINT
	is_varchar                     // CHARACTER VARYING, CHAR VARYING and VARCHAR
	is_date                        // DATE
	is_time_without_time_zone      // TIME, TIME WITHOUT TIME ZONE
	is_time_with_time_zone         // TIME WITH TIME ZONE
	is_timestamp_without_time_zone // TIMESTAMP, TIMESTAMP WITHOUT TIME ZONE
	is_timestamp_with_time_zone    // TIMESTAMP WITH TIME ZONE
	is_decimal                     // DECIMAL
	is_numeric                     // NUMERIC
	is_clob                        // CHARACTER LARGE OBJECT, CHAR LARGE OBJECT and CLOB
	is_binary                      // BINARY(n) and BINARY
	is_varbinary                   // BINARY VARYING(n) and VARBINARY(n)
	is_blob                        // BINARY LARGE OBJECT and BLOB
	is_decfloat                    // DECFLOAT(p) and DECFLOAT
	is_interval_year_month         // INTERVAL YEAR, MONTH or YEAR TO MONTH
	is_interval_day_time           // INTERVAL DAY, HOUR, MINUTE, SECOND or a range of them
	is_json                        // JSON
}

// The SQL representation, such as ``TIME WITHOUT TIME ZONE``.
fn (t SQLType) str() string {
	return match t {
		.is_bigint { 'BIGINT' }
		.is_boolean { 'BOOLEAN' }
		.is_character { 'CHARACTER' }
		.is_double_precision { 'DOUBLE PRECISION' }
		.is_integer { 'INTEGER' }
		.is_real { 'REAL' }
		.is_smallint { 'SMALLINT' }
		.is_varchar { 'CHARACTER VARYING' }
		.is_date { 'DATE' }
		.is_time_without_time_zone { 'TIME WITHOUT TIME ZONE' }
		.is_time_with_time_zone { 'TIME WITH TIME ZONE' }
		.is_timestamp_without_time_zone { 'TIMESTAMP WITHOUT TIME ZONE' }
		.is_timestamp_with_time_zone { 'TIMESTAMP WITH TIME ZONE' }
		.is_numeric { 'NUMERIC' }
		.is_decimal { 'DECIMAL' }
		.is_clob { 'CHARACTER LARGE OBJECT' }
		.is_binary { 'BINARY' }
		.is_varbinary { 'BINARY VARYING' }
		.is_blob { 'BINARY LARGE OBJECT' }
		.is_decfloat { 'DECFLOAT' }
		.is_interval_year_month, .is_interval_day_time { 'INTERVAL' }
		.is_json { 'JSON' }
	}
}

fn (t SQLType) is_number() bool {
	return match t {
		.is_bigint, .is_double_precision, .is_integer, .is_real, .is_smallint, .is_decimal,
		.is_numeric, .is_decfloat {
			true
		}
		else {
			false
		}
	}
}

fn (t SQLType) is_string() bool {
	return match t {
		.is_character, .is_varchar, .is_clob { true }
		else { false }
	}
}

// is_binary_string is true for BINARY, BINARY VARYING and BINARY LARGE OBJECT.
//
// ISO/IEC 9075-2:2023, 4.4, Binary strings
// ISO/IEC 9075-2:2023, 4.4.1, Introduction to binary strings
fn (t SQLType) is_binary_string() bool {
	return t in [.is_binary, .is_varbinary, .is_blob]
}

// is_lob is true for a CHARACTER LARGE OBJECT or BINARY LARGE OBJECT, which
// are LOB-ordered.
//
// ISO/IEC 9075-2:2023, 9.11, Equality operations, Conformance Rules, 2
fn (t SQLType) is_lob() bool {
	return t in [.is_clob, .is_blob]
}

// is_interval is true for a year-month or day-time interval.
fn (t SQLType) is_interval() bool {
	return t in [.is_interval_year_month, .is_interval_day_time]
}

fn (t SQLType) is_datetime() bool {
	return match t {
		.is_date, .is_time_without_time_zone, .is_time_with_time_zone,
		.is_timestamp_without_time_zone, .is_timestamp_with_time_zone {
			true
		}
		else {
			false
		}
	}
}

// supertype returns the category of a type, and its position in the category.
// vsql can cast a literal value to a type with a greater position in the same
// category. vsql cannot cast between different categories. Two types with the
// same category and position are not always the same type. They can still
// need a cast.
fn (t SQLType) supertype() (i16, i16) {
	return match t {
		// Booleans are on their own.
		.is_boolean {
			0, 0
		}
		// All character types have the same position, but their sizes can
		// limit a cast.
		.is_character, .is_varchar, .is_clob {
			1, 0
		}
		// Exact numeric types.
		.is_smallint {
			2, 0
		}
		.is_integer {
			2, 1
		}
		.is_bigint {
			2, 2
		}
		.is_numeric {
			2, 3
		}
		.is_decimal {
			2, 4
		}
		// Approximate numeric types.
		.is_real {
			3, 0
		}
		.is_double_precision {
			3, 1
		}
		// Dates and times cannot be implicitly cast.
		.is_date, .is_time_without_time_zone, .is_time_with_time_zone,
		.is_timestamp_without_time_zone, .is_timestamp_with_time_zone {
			4, 0
		}
		// Binary strings, decimal floating-point numbers and the two classes of
		// intervals each have their own category. This stays until vsql has
		// operators that combine them with other types.
		.is_binary, .is_varbinary, .is_blob {
			5, 0
		}
		.is_decfloat {
			6, 0
		}
		.is_interval_year_month {
			7, 0
		}
		.is_interval_day_time {
			8, 0
		}
		// A JSON can be cast or assigned only from a JSON.
		.is_json {
			9, 0
		}
	}
}

// exact_arithmetic_type is the type of the result of +, -, * or / with two
// exact numeric operands:
//
// - The scale is max(S1, S2) for + and -, and S1 + S2 for *. The scale of / is
//   implementation-defined (see min_division_scale).
// - The precision is implementation-defined. Thus it is large enough for all
//   results, to a maximum of the maximum precision. It is 0 (the maximum) if
//   one of the precisions is not known.
//
// The scale has no limit here. When vsql prepares the expression,
// check_derived_scale rejects a scale that is more than the maximum.
//
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, Syntax Rules, 1.c
fn exact_arithmetic_type(t1 Type, t2 Type, op string) Type {
	typ := if t1.typ == .is_decimal || t2.typ == .is_decimal {
		SQLType.is_decimal
	} else {
		SQLType.is_numeric
	}
	p1, s1 := t1.exact_precision(), t1.scale
	p2, s2 := t2.exact_precision(), t2.scale

	if op == '*' {
		size := if p1 == 0 || p2 == 0 { 0 } else { p1 + p2 }
		return Type{ typ: typ, size: math.min(size, max_numeric_precision), scale: s1 + s2 }
	}

	if op == '/' {
		// The integer part of the quotient has at most P1 - S1 + S2 digits, when
		// the divisor is the smallest it can be (10^-S2).
		scale := division_scale(s1, s2)
		size := if p1 == 0 || p2 == 0 { 0 } else { p1 - s1 + s2 + scale }
		return Type{ typ: typ, size: math.min(size, max_numeric_precision), scale: scale }
	}

	scale := if s1 > s2 { s1 } else { s2 }
	integer_digits := if p1 - s1 > p2 - s2 { p1 - s1 } else { p2 - s2 }
	size := if p1 == 0 || p2 == 0 { 0 } else { integer_digits + scale + 1 }

	return Type{ typ: typ, size: math.min(size, max_numeric_precision), scale: scale }
}

// min_division_scale is the fewest digits that the result of an exact division
// or AVG keeps after the decimal point. PostgreSQL keeps at least 16
// significant digits, and this is the same for a result less than 10.
const min_division_scale = 16

// division_scale is the scale of the quotient of two exact numbers, where s1
// and s2 are their scales. It is the larger of s1 and s2, but not less than
// min_division_scale. It is implementation-defined.
//
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, Syntax Rules, 1.c.iv
fn division_scale(s1 int, s2 int) int {
	return math.max(min_division_scale, math.max(s1, s2))
}

// check_derived_scale returns t. It returns an error if t is a NUMERIC or
// DECIMAL that comes from other types (such as the result of an arithmetic
// operator), with a scale more than the maximum scale. The maximum scale is
// the same as the maximum precision. The precision of a derived type is
// implementation-defined, so vsql limits it to the maximum precision. But
// vsql cannot decrease the scale without a change to the result.
//
// ISO/IEC 9075-2:2023, 6.1, <data type>, Syntax Rules, 27.b
fn check_derived_scale(t Type) !Type {
	if t.scale > max_numeric_precision {
		return sqlstate_42601('${t.typ} scale ${t.scale} is greater than the maximum of ${max_numeric_precision}')
	}

	return t
}

// exact_precision is the number of decimal digits that an exact numeric type
// can hold.
fn (t Type) exact_precision() int {
	return match t.typ {
		.is_smallint { 5 }
		.is_integer { 10 }
		.is_bigint { 19 }
		else { t.size }
	}
}

// numeric_precision is the precision of a NUMERIC or DECIMAL. One without a
// precision (a size of 0) has the maximum precision.
fn (t Type) numeric_precision() int {
	if t.size == 0 {
		return max_numeric_precision
	}

	return t.size
}

// implicit_cast_type is the type for an implicit cast of v to the base type of
// t, such as for an operator or function argument. An exact numeric keeps its
// own precision and scale. This is because a NUMERIC or DECIMAL without a size
// has a scale of 0, which removes the fraction. An integer gets the precision
// of its digits, like a literal.
fn implicit_cast_type(v Value, t Type) Type {
	if t.typ == .is_numeric || t.typ == .is_decimal {
		if v.typ.typ == .is_numeric || v.typ.typ == .is_decimal {
			return Type{ typ: t.typ, size: v.typ.size, scale: v.typ.scale }
		}

		if v.typ.typ in [.is_smallint, .is_integer, .is_bigint] && !v.is_null {
			return Type{ typ: t.typ, size: v.str().trim_left('-').len }
		}
	}

	// A DECFLOAT keeps its precision, which is part of what it is.
	if t.typ == .is_decfloat {
		return Type{ typ: t.typ, size: t.size }
	}

	return Type{ typ: t.typ }
}

fn most_specific_type(t1 Type, t2 Type) !Type {
	t1_category, t1_supertype := t1.typ.supertype()
	t2_category, t2_supertype := t2.typ.supertype()

	if t1_category == t2_category {
		// The result has no size, so a value that needs a cast (like an
		// integer) gets the correct size.

		if t1_supertype > t2_supertype {
			return Type{ typ: t1.typ }
		}

		return Type{ typ: t2.typ }
	}

	return sqlstate_42601('no supertype of both ${t1} and ${t2}')
}

// new_type is the type with a name that is known to exist, such as from the
// parser. See type_from_name.
fn new_type(name string, size int, scale i16) Type {
	return type_from_name(name, size, scale) or { panic(err) }
}

// type_from_name returns an error if there is no type with the name, such as
// for a prototype of a PostgreSQL function (see register_flagged_function).
fn type_from_name(name string, size int, scale i16) !Type {
	// The size may appear in the middle of the name, such as
	// "TIME(6) WITH TIME ZONE".
	name_without_size := if name.contains('(') {
		name.all_before('(') + name.all_after(')')
	} else {
		name
	}

	return match name_without_size {
		'BIGINT' {
			Type{ typ: .is_bigint, size: size, scale: scale }
		}
		'BOOLEAN' {
			Type{ typ: .is_boolean, size: size, scale: scale }
		}
		'CHARACTER VARYING', 'CHAR VARYING', 'VARCHAR' {
			Type{ typ: .is_varchar, size: size, scale: scale }
		}
		'CHARACTER', 'CHAR' {
			Type{ typ: .is_character, size: size, scale: scale }
		}
		'DOUBLE PRECISION', 'FLOAT' {
			Type{ typ: .is_double_precision, size: size, scale: scale }
		}
		'REAL' {
			Type{ typ: .is_real, size: size, scale: scale }
		}
		'INT', 'INTEGER' {
			Type{ typ: .is_integer, size: size, scale: scale }
		}
		'SMALLINT' {
			Type{ typ: .is_smallint, size: size, scale: scale }
		}
		'DATE' {
			Type{ typ: .is_date, size: size, scale: scale }
		}
		'TIME', 'TIME WITHOUT TIME ZONE' {
			Type{ typ: .is_time_without_time_zone, size: size, scale: scale }
		}
		'TIME WITH TIME ZONE' {
			Type{ typ: .is_time_with_time_zone, size: size, scale: scale }
		}
		'TIMESTAMP', 'TIMESTAMP WITHOUT TIME ZONE' {
			Type{ typ: .is_timestamp_without_time_zone, size: size, scale: scale }
		}
		'TIMESTAMP WITH TIME ZONE' {
			Type{ typ: .is_timestamp_with_time_zone, size: size, scale: scale }
		}
		'DECIMAL' {
			Type{ typ: .is_decimal, size: size, scale: scale }
		}
		'NUMERIC' {
			Type{ typ: .is_numeric, size: size, scale: scale }
		}
		'CHARACTER LARGE OBJECT', 'CHAR LARGE OBJECT', 'CLOB' {
			Type{ typ: .is_clob, size: size, scale: scale }
		}
		'BINARY' {
			Type{ typ: .is_binary, size: size, scale: scale }
		}
		'BINARY VARYING', 'VARBINARY' {
			Type{ typ: .is_varbinary, size: size, scale: scale }
		}
		'BINARY LARGE OBJECT', 'BLOB' {
			Type{ typ: .is_blob, size: size, scale: scale }
		}
		'DECFLOAT' {
			Type{ typ: .is_decfloat, size: size, scale: scale }
		}
		'JSON' {
			Type{ typ: .is_json, size: size, scale: scale }
		}
		else {
			return sqlstate_42601('unknown type: ${name_without_size}')
		}
	}
}

// size_str is the length of a character string type, with " OCTETS" when the
// length is in octets.
fn (t Type) size_str() string {
	return if t.octets { '${t.size} OCTETS' } else { '${t.size}' }
}

// str is the SQL representation, such as ``TIME(3) WITHOUT TIME ZONE``.
pub fn (t Type) str() string {
	if t.is_distinct() {
		return t.distinct_name + if t.not_null { ' NOT NULL' } else { '' }
	}
	mut s := match t.typ {
		.is_bigint {
			'BIGINT'
		}
		.is_boolean {
			'BOOLEAN'
		}
		.is_character {
			if t.size > 0 {
				'CHARACTER(${t.size_str()})'
			} else {
				'CHARACTER'
			}
		}
		.is_double_precision {
			'DOUBLE PRECISION'
		}
		.is_integer {
			'INTEGER'
		}
		.is_real {
			'REAL'
		}
		.is_smallint {
			'SMALLINT'
		}
		.is_varchar {
			if t.size > 0 {
				'CHARACTER VARYING(${t.size_str()})'
			} else {
				'CHARACTER VARYING'
			}
		}
		.is_date {
			'DATE'
		}
		.is_time_without_time_zone {
			'TIME(${t.size}) WITHOUT TIME ZONE'
		}
		.is_time_with_time_zone {
			'TIME(${t.size}) WITH TIME ZONE'
		}
		.is_timestamp_without_time_zone {
			'TIMESTAMP(${t.size}) WITHOUT TIME ZONE'
		}
		.is_timestamp_with_time_zone {
			'TIMESTAMP(${t.size}) WITH TIME ZONE'
		}
		.is_decimal {
			numeric_type_str('DECIMAL', t.size, t.scale)
		}
		.is_numeric {
			numeric_type_str('NUMERIC', t.size, t.scale)
		}
		.is_clob {
			if t.octets {
				'CHARACTER LARGE OBJECT(${t.size_str()})'
			} else {
				large_object_type_str('CHARACTER LARGE OBJECT', t.size)
			}
		}
		.is_binary {
			'BINARY(${t.size})'
		}
		.is_varbinary {
			'BINARY VARYING(${t.size})'
		}
		.is_blob {
			large_object_type_str('BINARY LARGE OBJECT', t.size)
		}
		.is_decfloat {
			'DECFLOAT(${t.size})'
		}
		.is_interval_year_month, .is_interval_day_time {
			'INTERVAL ${t.interval_qualifier()}'
		}
		.is_json {
			'JSON'
		}
	}

	if t.character_set != '' {
		s += ' CHARACTER SET ${t.character_set}'
	}
	if !t.collation.is_default() && !t.collation.same_collation(collation_indeterminate) {
		s += ' COLLATE ${t.collation}'
	}

	if t.not_null {
		s += ' NOT NULL'
	}

	return s
}

// collation_name is the schema and the name of the collation of a character
// string type, such as INFORMATION_SCHEMA and UCS_BASIC. A type without a
// collation has the default collation of its character set, which is
// UCS_BASIC.
pub fn (t Type) collation_name() (string, string) {
	name := t.collation.name()

	return name.schema_name, name.entity_name
}

// uses_new_encoding is true for a type that a row has in a format that file
// format versions before data_types_file_format_version cannot read.
fn (t Type) uses_new_encoding() bool {
	return t.typ in [.is_clob, .is_binary, .is_varbinary, .is_blob, .is_decfloat,
		.is_interval_year_month, .is_interval_day_time]
}

// has_time_zone is true for TIME WITH TIME ZONE and TIMESTAMP WITH TIME ZONE.
fn (t Type) has_time_zone() bool {
	return t.typ == .is_time_with_time_zone || t.typ == .is_timestamp_with_time_zone
}

// uses_int is true if the value is stored as an int, see Value.int_value().
pub fn (t Type) uses_int() bool {
	return match t.typ {
		.is_boolean, .is_bigint, .is_smallint, .is_integer {
			true
		}
		else {
			false
		}
	}
}

// uses_f64 is true if the value is stored as an f64, see Value.f64_value().
pub fn (t Type) uses_f64() bool {
	return match t.typ {
		.is_double_precision, .is_real {
			true
		}
		else {
			false
		}
	}
}

// uses_string is true if the value is stored as a string, see
// Value.string_value(). A JSON is stored as its encoding (see jsonb.v).
pub fn (t Type) uses_string() bool {
	return match t.typ {
		.is_varchar, .is_character, .is_clob, .is_binary, .is_varbinary, .is_blob, .is_json {
			true
		}
		else {
			false
		}
	}
}

fn (t Type) uses_time() bool {
	return match t.typ {
		.is_date, .is_time_with_time_zone, .is_time_without_time_zone,
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
			true
		}
		else {
			false
		}
	}
}

fn numeric_type_str(typ string, size int, scale i16) string {
	if size == 0 {
		return typ
	}

	if scale == 0 {
		return '${typ}(${size})'
	}

	return '${typ}(${size}, ${scale})'
}

// large_object_type_str is a CHARACTER LARGE OBJECT or BINARY LARGE OBJECT,
// with its length unless it has the maximum length (a size of 0).
fn large_object_type_str(typ string, size int) string {
	if size == 0 {
		return typ
	}

	return '${typ}(${size})'
}
