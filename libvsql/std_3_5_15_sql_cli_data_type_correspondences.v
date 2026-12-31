module libvsql

import vsql

// ISO/IEC 9075-3:2003, 5.15, SQL/CLI data type correspondences
//
// The codes for SQL data types (Table 6 and Table 40) and application data
// types (Table 7), and the C type for each (Table 45).

// SQLInteger is SQLINTEGER in libvsql.h, the C type for an SQL INTEGER. Table
// 45 makes it a C long. But a C long has 64 bits on macOS and Linux, and 32
// bits on Windows. Thus, libvsql.h makes it 32 bits on all platforms.
type SQLInteger = i32

const sql_char = i16(1)
const sql_numeric = i16(2)
const sql_decimal = i16(3)
const sql_integer = i16(4)
const sql_smallint = i16(5)
const sql_float = i16(6)
const sql_real = i16(7)
const sql_double = i16(8)
const sql_datetime = i16(9)
const sql_interval = i16(10)
const sql_varchar = i16(12)
const sql_boolean = i16(16)
const sql_bigint = i16(25)
const sql_blob = i16(30)
const sql_clob = i16(40)

// DECFLOAT is not in SQL/CLI 2003. Thus, it has the code for DECFLOAT in
// dynamic SQL (ISO/IEC 9075-2:2023, 20.1, Description of SQL descriptor areas,
// Table 30). No other type in SQL/CLI uses this code.
const sql_decfloat = i16(26)

// BINARY and BINARY VARYING are also not in SQL/CLI 2003. Thus, they have
// their codes in dynamic SQL (the same Table 30). The C data type of each is an
// array of octets (unsigned char) with a length, as for a BINARY LARGE OBJECT
// in SQL/CLI (Table 45).
const sql_binary = i16(60)
const sql_varbinary = i16(61)
const sql_blob_locator = i16(31)

// JSON is also not in SQL/CLI 2003. Thus, it has its code in dynamic SQL (the
// same Table 30). It has no C data type, so it cannot be bound or fetched yet.
const sql_json = i16(65)
const sql_clob_locator = i16(41)
const sql_type_date = i16(91)
const sql_type_time = i16(92)
const sql_type_timestamp = i16(93)
const sql_type_time_with_timezone = i16(94)
const sql_type_timestamp_with_timezone = i16(95)

// Codes from Table 26, "Miscellaneous codes used in CLI".
const sql_default = i16(99)
const sql_ard_type = i16(-99)
const sql_apd_type = i16(-99)
const sql_null_data = -1
const sql_no_nulls = i16(0)
const sql_nullable = i16(1)

// data_type_code is the code for the data type of a column. For a datetime or
// an interval type, it is the concise code (Table 40 and Table 41). The concise
// code is the datetime interval code, plus 90 or 100.
fn data_type_code(typ vsql.Type) i16 {
	return match typ.typ {
		.is_bigint { sql_bigint }
		.is_boolean { sql_boolean }
		.is_character { sql_char }
		.is_double_precision { sql_double }
		.is_integer { sql_integer }
		.is_real { sql_real }
		.is_smallint { sql_smallint }
		.is_varchar { sql_varchar }
		.is_decimal { sql_decimal }
		.is_numeric { sql_numeric }
		.is_decfloat { sql_decfloat }
		.is_binary { sql_binary }
		.is_varbinary { sql_varbinary }
		.is_clob { sql_clob }
		.is_blob { sql_blob }
		.is_json { sql_json }
		.is_interval_year_month, .is_interval_day_time { 100 + interval_code(typ) }
		.is_date { sql_type_date }
		.is_time_without_time_zone { sql_type_time }
		.is_time_with_time_zone { sql_type_time_with_timezone }
		.is_timestamp_without_time_zone { sql_type_timestamp }
		.is_timestamp_with_time_zone { sql_type_timestamp_with_timezone }
	}
}

// c_type returns the SQL type for an application data type, or none if the
// type has no C data type in Table 45. A CHARACTER LARGE OBJECT becomes a
// CHARACTER VARYING, and all binary string types become BINARY VARYING,
// because their C data types are the same. An interval has no C data type.
// Thus, you can get (or bind) an interval only as a character string.
fn c_type(code i16) ?vsql.SQLType {
	return match code {
		sql_char, sql_clob { vsql.SQLType.is_varchar }
		sql_binary, sql_varbinary, sql_blob { vsql.SQLType.is_varbinary }
		sql_smallint { vsql.SQLType.is_smallint }
		sql_integer { vsql.SQLType.is_integer }
		sql_bigint { vsql.SQLType.is_bigint }
		sql_real { vsql.SQLType.is_real }
		sql_double { vsql.SQLType.is_double_precision }
		else { none }
	}
}

// cast_value is CAST ( SV AS TDT ), as a store assignment. For SQL_CHAR, TDT
// is a CHARACTER VARYING of the maximum length. There is no maximum length, so
// this function never truncates the value. The same is true for a binary
// string, which is a BINARY VARYING.
//
// A datetime, an interval or a BOOLEAN can become only a character string. A
// binary string can become only a binary string, and only a binary string can
// become a binary string. If not, the error is 07006 (dynamic SQL error —
// restricted data type attribute violation).
//
// ISO/IEC 9075-3:2003, 5.8, General Rules, 3.h.iii.1
// ISO/IEC 9075-3:2003, 6.30, General Rules, 24.a
fn cast_value(stmt &Stmt, value vsql.Value, column vsql.Column, typ vsql.SQLType) !vsql.Value {
	mut conn := cli_dbcs[stmt.dbc] or { return cli_error('08003', 'connection does not exist') }.conn or {
		return cli_error('08003', 'connection does not exist')
	}

	return cast_to_host_type(mut conn, value, column.typ.typ, typ)
}

// cast_to_host_type is cast_value for a value of the from type.
fn cast_to_host_type(mut conn vsql.Connection, value vsql.Value, from vsql.SQLType, typ vsql.SQLType) !vsql.Value {
	if (typ != .is_varchar && from in [.is_date, .is_time_without_time_zone, .is_time_with_time_zone,
		.is_timestamp_without_time_zone, .is_timestamp_with_time_zone, .is_boolean,
		.is_interval_year_month, .is_interval_day_time])
		|| (typ == .is_varbinary) != is_binary_string(from) {
		return cli_error('07006', 'restricted data type attribute violation')
	}

	return conn.store_assignment(value, vsql.Type{ typ: typ })!
}

// is_binary_string is true for BINARY, BINARY VARYING and BINARY LARGE OBJECT.
fn is_binary_string(typ vsql.SQLType) bool {
	return typ in [.is_binary, .is_varbinary, .is_blob]
}

// assign_number sets the host variable (of the C type for typ) at target to a
// number.
fn assign_number(value vsql.Value, typ vsql.SQLType, target voidptr) {
	unsafe {
		match typ {
			.is_smallint { *&i16(target) = i16(value.int_value()) }
			.is_integer { *&SQLInteger(target) = SQLInteger(value.int_value()) }
			.is_bigint { *&i64(target) = value.int_value() }
			.is_real { *&f32(target) = f32(value.f64_value()) }
			else { *&f64(target) = value.f64_value() }
		}
	}
}

// c_type_size is the size in octets of the C type for typ (from c_type). This
// is also the size of each element of an array of that C type.
fn c_type_size(typ vsql.SQLType) int {
	return match typ {
		.is_smallint { 2 }
		.is_integer { int(sizeof(SQLInteger)) }
		.is_real { 4 }
		else { 8 }
	}
}
