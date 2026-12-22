module vsql

import encoding.utf8
import math

// C programs give values to vsql, and get values from vsql, in host variables
// of the C data types of SQL/CLI (ISO/IEC 9075-3:2003, 5.15, SQL/CLI data type
// correspondences). This file has the conversions between these host variables
// and the values of vsql. The C functions of c_routines.v use them, and libvsql
// uses them for the SQL/CLI routines (such as BindParameter and GetData).
//
// An error has the SQLSTATE of the SQL/CLI as its code (see c_error).

// The return codes of a routine (ISO/IEC 9075-3:2003, 5.1, <CLI routine>,
// Table 2).
const cli_success = i16(0)
const cli_success_with_info = i16(1)
const cli_error = i16(-1)
const cli_invalid_handle = i16(-2)

// The codes of the data types (see c_data_type_code and
// c_implementation_type_code).
// libvsql/std_3_5_15_sql_cli_data_type_correspondences.v explains the codes
// that are not in SQL/CLI 2003.
const cli_char = i16(1)
const cli_numeric = i16(2)
const cli_decimal = i16(3)
const cli_integer = i16(4)
const cli_smallint = i16(5)
const cli_real = i16(7)
const cli_double = i16(8)
const cli_datetime = i16(9)
const cli_interval = i16(10)
const cli_varchar = i16(12)
const cli_boolean = i16(16)
const cli_bigint = i16(25)
const cli_decfloat = i16(26)
const cli_blob = i16(30)
const cli_clob = i16(40)
const cli_binary = i16(60)
const cli_varbinary = i16(61)
const cli_json = i16(65)
const cli_type_date = i16(91)
const cli_type_time = i16(92)
const cli_type_timestamp = i16(93)
const cli_type_time_with_timezone = i16(94)
const cli_type_timestamp_with_timezone = i16(95)

// Codes from Table 26, "Miscellaneous codes used in CLI".
const cli_default = i16(99)
const cli_null_data = -1
const cli_nts = -3

// c_interval_codes is the code from Table 9, "Codes associated with <interval
// qualifier> in SQL/CLI", for the start field and end field of an interval (1
// to 6 for YEAR to SECOND, see IntervalField), as start * 10 + end.
const c_interval_codes = {
	11: i16(1)
	22: i16(2)
	33: i16(3)
	44: i16(4)
	55: i16(5)
	66: i16(6)
	12: i16(7)
	34: i16(8)
	35: i16(9)
	36: i16(10)
	45: i16(11)
	46: i16(12)
	56: i16(13)
}

// c_max_lob_length is the maximum length of a CHARACTER LARGE OBJECT (in
// characters) or BINARY LARGE OBJECT (in octets), the same as the
// INFORMATION_SCHEMA.
pub const c_max_lob_length = i64(max_i32)

// c_error is an exception condition with an SQLSTATE of the SQL/CLI, such as
// HY009.
pub fn c_error(sqlstate string, msg string) IError {
	return error_with_code(msg, sqlstate_to_int(sqlstate))
}

// c_input_string returns the first len octets of s. The length is in octets,
// or NULL TERMINATED (SQL_NTS) to use the length of the C string. A null
// pointer has a length of zero.
//
// ISO/IEC 9075-3:2003, 4.4.2, Null terminated strings
pub fn c_input_string(s &char, len i64) !string {
	if s == unsafe { nil } {
		return ''
	}

	if len >= 0 {
		return unsafe { tos(&u8(s), int(len)) }.clone()
	}

	if len == cli_nts {
		return unsafe { cstring_to_vstring(s) }
	}

	return c_error('HY090', 'invalid string length or buffer length')
}

// c_data_type_code is the code for a data type. For a datetime or an interval
// type, it is the concise code (Table 40 and Table 41). The concise code is the
// datetime interval code, plus 90 or 100.
pub fn c_data_type_code(typ Type) i16 {
	return match typ.typ {
		.is_bigint { cli_bigint }
		.is_boolean { cli_boolean }
		.is_character { cli_char }
		.is_double_precision { cli_double }
		.is_integer { cli_integer }
		.is_real { cli_real }
		.is_smallint { cli_smallint }
		.is_varchar { cli_varchar }
		.is_decimal { cli_decimal }
		.is_numeric { cli_numeric }
		.is_decfloat { cli_decfloat }
		.is_binary { cli_binary }
		.is_varbinary { cli_varbinary }
		.is_clob { cli_clob }
		.is_blob { cli_blob }
		.is_json { cli_json }
		.is_interval_year_month, .is_interval_day_time { 100 + c_interval_code(typ) }
		.is_date { cli_type_date }
		.is_time_without_time_zone { cli_type_time }
		.is_time_with_time_zone { cli_type_time_with_timezone }
		.is_timestamp_without_time_zone { cli_type_timestamp }
		.is_timestamp_with_time_zone { cli_type_timestamp_with_timezone }
	}
}

// c_implementation_type_code is the code for a data type from Table 6, "Codes
// used for implementation data types in SQL/CLI". Unlike c_data_type_code, each
// datetime type is DATETIME and each interval type is INTERVAL.
pub fn c_implementation_type_code(typ Type) i16 {
	if typ.typ in [.is_interval_year_month, .is_interval_day_time] {
		return cli_interval
	}

	return if c_datetime_code(typ) > 0 { cli_datetime } else { c_data_type_code(typ) }
}

// c_concise_type_code converts a TYPE (and DATETIME_INTERVAL_CODE) to the code
// that DescribeCol and ColAttribute use. In these codes, each datetime type has
// its own code from Table 40, "Concise codes used with datetime data types in
// SQL/CLI". Each interval type has its own code from Table 41, "Concise codes
// used with interval data types in SQL/CLI".
pub fn c_concise_type_code(typ i64, datetime_interval_code i64) i64 {
	return if typ == cli_datetime {
		90 + datetime_interval_code
	} else if typ == cli_interval {
		100 + datetime_interval_code
	} else {
		typ
	}
}

// c_interval_fields is the start field and end field of an interval type,
// which are part of its size (see new_interval_type).
pub fn c_interval_fields(typ Type) (int, int) {
	return typ.size / 1000, typ.size / 100 % 10
}

// c_interval_code is the code from Table 9 for an interval type.
pub fn c_interval_code(typ Type) i16 {
	start, end := c_interval_fields(typ)

	return c_interval_codes[start * 10 + end] or { 0 }
}

// c_datetime_code is the code from Table 8, "Codes associated with datetime
// data types in SQL/CLI", or 0 (zero) if the type is not a datetime.
pub fn c_datetime_code(typ Type) i16 {
	return match typ.typ {
		.is_date { 1 }
		.is_time_without_time_zone { 2 }
		.is_timestamp_without_time_zone { 3 }
		.is_time_with_time_zone { 4 }
		.is_timestamp_with_time_zone { 5 }
		else { 0 }
	}
}

// CTypeDescription has the fields of an item descriptor area of the SQL/CLI
// that depend on the data type (ISO/IEC 9075-3:2003, 5.13, Description of CLI
// item descriptor areas). A field that is not applicable to the data type is
// 0 (zero).
pub struct CTypeDescription {
pub:
	// typ is the TYPE (see c_implementation_type_code).
	typ i64
	// length is the LENGTH: in characters for a character string, in octets
	// for a binary string, and in positions for a datetime or interval.
	length i64
	// octet_length is the OCTET_LENGTH of a character string or binary string.
	octet_length i64
	// datetime_interval_code is the DATETIME_INTERVAL_CODE, from Table 8 or
	// Table 9.
	datetime_interval_code i64
	// datetime_interval_precision is the leading field precision of an
	// interval.
	datetime_interval_precision i64
	// precision is the PRECISION of a number, or the fractional seconds
	// precision of a datetime or interval.
	precision i64
	// scale is the SCALE of a number.
	scale i64
}

// c_describe_type is the description of a data type for an item descriptor
// area.
//
// ISO/IEC 9075-3:2003, 5.5, Implicit DESCRIBE USING clause, General Rules, 5.c.iv
pub fn c_describe_type(typ Type) CTypeDescription {
	code := i64(c_implementation_type_code(typ))

	return match typ.typ {
		.is_character, .is_varchar {
			// Character strings are UTF-8, which uses up to 4 octets for each
			// character (the same as the INFORMATION_SCHEMA).
			CTypeDescription{
				typ:          code
				length:       i64(typ.size)
				octet_length: i64(typ.size) * 4
			}
		}
		.is_clob {
			// A CHARACTER LARGE OBJECT without a length has the maximum length.
			length := c_lob_length(typ)
			CTypeDescription{
				typ:          code
				length:       length
				octet_length: if length > c_max_lob_length / 4 {
					c_max_lob_length
				} else {
					length * 4
				}
			}
		}
		.is_binary, .is_varbinary {
			// The length of a binary string is in octets.
			CTypeDescription{
				typ:          code
				length:       i64(typ.size)
				octet_length: i64(typ.size)
			}
		}
		.is_blob {
			// - 5.c.iv.2. The length of a BINARY LARGE OBJECT is in octets.
			CTypeDescription{
				typ:          code
				length:       c_lob_length(typ)
				octet_length: c_lob_length(typ)
			}
		}
		.is_interval_year_month, .is_interval_day_time {
			// - 5.c.iv.6. The length in positions, the code from Table 9, the
			// leading field precision and the fractional seconds precision.
			CTypeDescription{
				typ:                         code
				length:                      i64(c_interval_length(typ))
				datetime_interval_code:      i64(c_interval_code(typ))
				datetime_interval_precision: i64(typ.size % 100)
				precision:                   i64(typ.scale)
			}
		}
		.is_smallint, .is_integer, .is_bigint, .is_decimal, .is_numeric, .is_real,
		.is_double_precision {
			CTypeDescription{
				typ:       code
				precision: i64(c_numeric_precision(typ))
				scale:     i64(typ.scale)
			}
		}
		.is_date, .is_time_without_time_zone, .is_time_with_time_zone,
		.is_timestamp_without_time_zone, .is_timestamp_with_time_zone {
			CTypeDescription{
				typ:                    code
				length:                 i64(c_datetime_length(typ))
				datetime_interval_code: i64(c_datetime_code(typ))
				precision:              i64(typ.size)
			}
		}
		.is_decfloat {
			// The precision is in decimal digits (16 or 34).
			CTypeDescription{
				typ:       code
				precision: i64(typ.size)
			}
		}
		.is_boolean, .is_json {
			CTypeDescription{
				typ: code
			}
		}
	}
}

// column_size is the maximum length in octets of a character string or binary
// string, the maximum length in decimal digits of a number, or the length in
// positions of a datetime or interval. For a BOOLEAN, it is the length of
// FALSE.
//
// ISO/IEC 9075-3:2003, 6.15, DescribeCol, General Rules, 9.b
pub fn (d CTypeDescription) column_size() i64 {
	return match d.typ {
		cli_char, cli_varchar, cli_binary, cli_varbinary, cli_clob, cli_blob { d.octet_length }
		cli_smallint { 5 }
		cli_integer { 10 }
		cli_bigint { 19 }
		cli_real { 7 }
		cli_double { 15 }
		cli_numeric, cli_decimal, cli_decfloat { d.precision }
		cli_datetime, cli_interval { d.length }
		else { 5 }
	}
}

// decimal_digits is the scale of an exact number, the fractional seconds
// precision of a datetime or interval, or 0 (zero) for the other types.
pub fn (d CTypeDescription) decimal_digits() i64 {
	return match d.typ {
		cli_numeric, cli_decimal { d.scale }
		cli_datetime, cli_interval { d.precision }
		else { 0 }
	}
}

// c_lob_length is the length of a large object type. If the type does not
// specify a length, it is the maximum length.
pub fn c_lob_length(typ Type) i64 {
	return if typ.size == 0 { c_max_lob_length } else { i64(typ.size) }
}

// c_interval_length is the length of an interval in positions:
//
// - 1 for the sign.
// - The leading field precision.
// - 3 for each other field (2 digits and a separator).
// - The fractional seconds and the period before them, if any.
//
// ISO/IEC 9075-2:2023, 10.1, <interval qualifier>, General Rules, 4
pub fn c_interval_length(typ Type) int {
	start, end := c_interval_fields(typ)
	mut length := 1 + typ.size % 100 + 3 * (end - start)
	if end == 6 && typ.scale > 0 {
		length += int(typ.scale) + 1
	}

	return length
}

// c_datetime_length is the length in positions of a datetime type, with the
// fractional seconds (and the period before them).
pub fn c_datetime_length(typ Type) int {
	fraction := if typ.size > 0 { typ.size + 1 } else { 0 }

	return match typ.typ {
		.is_date { 10 }
		.is_time_without_time_zone { 8 + fraction }
		.is_time_with_time_zone { 14 + fraction }
		.is_timestamp_without_time_zone { 19 + fraction }
		.is_timestamp_with_time_zone { 25 + fraction }
		else { 0 }
	}
}

// c_numeric_precision is the precision of a numeric type, which is in bits for
// SMALLINT, INTEGER, BIGINT, REAL and DOUBLE PRECISION (the same as the
// INFORMATION_SCHEMA).
pub fn c_numeric_precision(typ Type) int {
	return match typ.typ {
		.is_smallint {
			16
		}
		.is_integer {
			32
		}
		.is_bigint {
			64
		}
		.is_real {
			24
		}
		.is_double_precision {
			53
		}
		else {
			if typ.size == 0 { 1000 } else { typ.size }
		}
	}
}

// c_type returns the SQL type for a C data type, or none if the type has no C
// data type in Table 45. A CHARACTER LARGE OBJECT becomes a CHARACTER VARYING,
// and all binary string types become BINARY VARYING, because their C data
// types are the same. An interval has no C data type. Thus, you can get (or
// bind) an interval only as a character string.
pub fn c_type(code i16) ?SQLType {
	return match code {
		cli_char, cli_clob { SQLType.is_varchar }
		cli_binary, cli_varbinary, cli_blob { SQLType.is_varbinary }
		cli_smallint { SQLType.is_smallint }
		cli_integer { SQLType.is_integer }
		cli_bigint { SQLType.is_bigint }
		cli_real { SQLType.is_real }
		cli_double { SQLType.is_double_precision }
		else { none }
	}
}

// c_is_binary_string is true for BINARY, BINARY VARYING and BINARY LARGE
// OBJECT.
pub fn c_is_binary_string(typ SQLType) bool {
	return typ in [.is_binary, .is_varbinary, .is_blob]
}

// c_read_value is the value of a host variable of a C type (from c_type). The
// length of a string is in octets, or SQL_NTS. The length of a binary string is
// the same, and SQL_NTS gives the octets before the first X'00'. A REAL or
// DOUBLE PRECISION must be finite, because SQL has no NaN or infinity. If not,
// the error is 22003 (data exception — numeric value out of range).
pub fn c_read_value(typ SQLType, data voidptr, length i64) !Value {
	if (typ == .is_real && !c_is_finite(f64(unsafe { *&f32(data) })))
		|| (typ == .is_double_precision && !c_is_finite(unsafe { *&f64(data) })) {
		return c_error('22003', 'numeric value out of range')
	}

	return unsafe {
		match typ {
			.is_varbinary {
				n := if length == cli_nts { vstrlen(&u8(data)) } else { int(length) }
				new_binary_value((&u8(data)).vbytes(n))
			}
			.is_smallint {
				new_smallint_value(*&i16(data))
			}
			.is_integer {
				new_bigint_value(i64(*&i32(data)))
			}
			.is_bigint {
				new_bigint_value(*&i64(data))
			}
			.is_real {
				new_real_value(*&f32(data))
			}
			.is_double_precision {
				new_double_precision_value(*&f64(data))
			}
			else {
				new_varchar_value(c_input_string(&char(data), length)!)
			}
		}
	}
}

fn c_is_finite(f f64) bool {
	return !math.is_nan(f) && !math.is_inf(f, 0)
}

// c_cast_host_value is CAST ( SV AS TDT ) for a value from a host variable.
// Only a character string can become a datetime, an interval or a BOOLEAN. Only
// a binary string can become a binary string, and a binary string can become
// only a binary string. If not, the error is 07006 (dynamic SQL error —
// restricted data type attribute violation).
pub fn c_cast_host_value(mut conn Connection, sv Value, tdt Type) !Value {
	if !sv.is_null && ((sv.typ.typ != .is_varchar && tdt.typ in [.is_date, .is_time_without_time_zone,
		.is_time_with_time_zone, .is_timestamp_without_time_zone, .is_timestamp_with_time_zone,
		.is_boolean, .is_interval_year_month, .is_interval_day_time])
		|| c_is_binary_string(sv.typ.typ) != c_is_binary_string(tdt.typ)) {
		return c_error('07006', 'restricted data type attribute violation')
	}

	return conn.cast(sv, tdt)!
}

// c_host_value is the value of a host variable (that is not NULL), CAST to typ
// in the same way as a dynamic parameter (see BindParameter in libvsql).
pub fn c_host_value(mut conn Connection, value_type i16, value voidptr, str_len_or_ind i64, typ Type) !Value {
	if value == unsafe { nil } {
		return c_error('HY009', 'invalid use of null pointer')
	}
	c := c_type(value_type) or {
		return c_error('HY003', 'invalid data type in application descriptor')
	}
	if c in [.is_varchar, .is_varbinary] && str_len_or_ind < 0 && str_len_or_ind != cli_nts {
		return c_error('HY090', 'invalid string length or buffer length')
	}

	sv := c_read_value(c, value, str_len_or_ind)!
	if c == .is_varchar && !utf8.validate_str(sv.string_value()) {
		return c_error('22021', 'character not in repertoire')
	}

	return c_cast_host_value(mut conn, sv, typ)!
}

// c_cast_to_host_type is CAST ( SV AS TDT ) for a value of the from type, as a
// store assignment, where typ is the SQL type of the C data type (from c_type).
// For SQL_CHAR, TDT is a CHARACTER VARYING of the maximum length. There is no
// maximum length, so this function never truncates the value. The same is true
// for a binary string, which is a BINARY VARYING.
//
// A datetime, an interval or a BOOLEAN can become only a character string. A
// binary string can become only a binary string, and only a binary string can
// become a binary string. If not, the error is 07006 (dynamic SQL error —
// restricted data type attribute violation).
//
// ISO/IEC 9075-3:2003, 5.8, General Rules, 3.h.iii.1
// ISO/IEC 9075-3:2003, 6.30, General Rules, 24.a
pub fn c_cast_to_host_type(mut conn Connection, value Value, from SQLType, typ SQLType) !Value {
	if (typ != .is_varchar && from in [.is_date, .is_time_without_time_zone, .is_time_with_time_zone,
		.is_timestamp_without_time_zone, .is_timestamp_with_time_zone, .is_boolean,
		.is_interval_year_month, .is_interval_day_time])
		|| (typ == .is_varbinary) != c_is_binary_string(from) {
		return c_error('07006', 'restricted data type attribute violation')
	}

	return conn.store_assignment(value, Type{ typ: typ })!
}

// c_assign_number sets the host variable (of the C type for typ) at target to
// a number.
pub fn c_assign_number(value Value, typ SQLType, target voidptr) {
	unsafe {
		match typ {
			.is_smallint { *&i16(target) = i16(value.int_value()) }
			.is_integer { *&i32(target) = i32(value.int_value()) }
			.is_bigint { *&i64(target) = value.int_value() }
			.is_real { *&f32(target) = f32(value.f64_value()) }
			else { *&f64(target) = value.f64_value() }
		}
	}
}

// c_copy_string copies as much of value as fits into target. When nts is true,
// it also adds a null character at the end. It returns false if it truncated
// the value.
pub fn c_copy_string(target &char, value string, target_length i64, nts bool) bool {
	room := if nts { target_length - 1 } else { target_length }
	n := if value.len <= room { value.len } else { int(room) }
	unsafe {
		vmemcpy(target, value.str, n)
		if nts {
			target[n] = 0
		}
	}

	return n == value.len
}

// c_set_length sets a SMALLINT (size 2) or INTEGER output length, if ptr is
// not a null pointer.
pub fn c_set_length(ptr voidptr, size int, len int) {
	if ptr == unsafe { nil } {
		return
	}

	unsafe {
		if size == 2 {
			*&i16(ptr) = i16(len)
		} else {
			*&i32(ptr) = i32(len)
		}
	}
}

// c_retrieve_string copies value into target (which has space for
// target_length octets), and sets returned_length to the length of value (if
// it is not a null pointer). When nts is true, it adds a null character at the
// end, which must also fit. It returns false if it truncated the value, which
// is the warning 01004 (string data, right truncation).
//
// ISO/IEC 9075-3:2003, 5.9, Character string retrieval
pub fn c_retrieve_string(nts bool, target &char, value string, target_length i64, returned_length voidptr, returned_length_size int) !bool {
	// - 2. The target length must be more than zero.
	//
	// When null termination is False, a zero buffer size is the same as a null
	// pointer (ISO/IEC 9075-3:2003, 4.4.3, Null pointers), so nothing is
	// copied.
	if target_length < 0 || (target_length == 0 && nts) {
		return c_error('HY090', 'invalid string length or buffer length')
	}

	// - 3 and 4. The returned length is the length of the value in octets.
	c_set_length(returned_length, returned_length_size, value.len)

	// - 5. Copy the value. If it is too long, truncate it.
	return c_copy_string(target, value, target_length, nts)
}

// c_retrieve_octets copies value into target (which has space for
// target_length octets), and sets returned_length to the length of value. It
// does not add a null character at the end. It returns false if it truncated
// the value, which is the warning 01004 (string data, right truncation).
//
// ISO/IEC 9075-3:2003, 5.10, Binary large object string retrieval
pub fn c_retrieve_octets(target &char, value string, target_length i64, returned_length voidptr) !bool {
	// - 2.
	if target_length <= 0 {
		return c_error('HY090', 'invalid string length or buffer length')
	}

	// - 3 and 4.
	c_set_length(returned_length, 4, value.len)

	// - 5.
	return c_copy_string(target, value, target_length, false)
}
