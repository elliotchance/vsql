module libvsql

import encoding.utf8
import math
import vsql

// ISO/IEC 9075-3:2003, 5.6, Implicit EXECUTE USING and OPEN USING clauses
//
// This file contains parameter_values, which gets the values of the dynamic
// parameters ("?") of a statement. The APD gives the C value of each
// parameter, and the IPD gives its SQL data type. vsql casts the C value to
// the SQL data type.
//
// COUNT cannot be negative (see SetDescField), so General Rules 4.a and 4.b
// cannot occur. More item descriptor areas in the IPD than there are dynamic
// parameters is not always an error (see parameter_values, for General Rules,
// 4.d, which is implementation-defined).
//
// The APD must be valid (ISO/IEC 9075-3:2003, 5.13, Description of CLI item
// descriptor areas, Syntax Rules, 8 to 12). NULL is true if the indicator is
// SQL NULL DATA (also when the indicator and the length are the same host
// variable). DEFERRED is true if the length is DATA AT EXEC. The length of a
// character string must be more than 0 (zero) or NULL TERMINATED (Syntax Rules,
// 12.c.i.3 and 12.c.i.4). Thus, an empty string must end with a null character.
//
// The same rule applies to a binary string, because it applies to BINARY LARGE
// OBJECT. SQL_BINARY and SQL_VARBINARY are not in SQL/CLI 2003, so they follow
// SQL_BLOB. A length of 0 (zero) gives the error 07001 (dynamic SQL error —
// using clause does not match dynamic parameter specifications). An empty
// binary string is NULL TERMINATED, and its first octet is X'00'.
//
// A binary string (SQL_BLOB, SQL_BINARY or SQL_VARBINARY) is the octets at
// DATA_POINTER. A CHARACTER LARGE OBJECT (SQL_CLOB) is a character string (see
// c_type). Thus, the rule for the length is the same for all of them. The
// length of a binary string is the value at OCTET_LENGTH_POINTER. If
// OCTET_LENGTH_POINTER is a null pointer, the length is OCTET_LENGTH (the
// BufferLength of BindParameter).

// Codes from Table 10, "Codes associated with <parameter mode> in SQL/CLI".
const sql_param_mode_in = i16(1)
const sql_param_mode_inout = i16(2)
const sql_param_mode_out = i16(4)

// Codes from Table 26, "Miscellaneous codes used in CLI".
const sql_data_at_exec = -2

// parameter_values returns the value of each dynamic parameter of a statement
// (with the names "?1", "?2" and so on). It also returns the numbers of the
// deferred parameters (which have a length of DATA AT EXEC) that do not have a
// value yet.
fn parameter_values(mut stmt Stmt, prepared vsql.PreparedStmt) !(map[string]vsql.Value, []int) {
	apd := cli_descs[stmt.apd] or { return cli_error('HY010', 'function sequence error') }
	ipd := cli_descs[stmt.ipd] or { return cli_error('HY010', 'function sequence error') }
	d := prepared.dynamic_parameter_count()
	parameters := prepared.call_parameters()!

	// - 4.c. The IPD (and the APD) must have an item descriptor area for each
	// dynamic parameter.
	if ipd.count() < d || apd.count() < d {
		return using_clause_error()
	}

	// - 4.d. Each implementation decides if more item descriptor areas than
	// dynamic parameters is an error. In vsql, it is an error only when an
	// extra parameter is still bound (its DATA_POINTER is not zero). A bound
	// parameter that has no "?" is almost always a mistake. FreeStmt with
	// UNBIND PARAMETERS does not change COUNT. Thus, a handle that you use
	// again for a statement with fewer "?" can keep its extra areas.
	for i in d + 1 .. int_min(ipd.count(), apd.count()) + 1 {
		if apd.record_int(i, sql_desc_data_pointer) != 0 {
			return using_clause_error()
		}
	}

	mut params := map[string]vsql.Value{}
	mut deferred := []int{}
	for i in 1 .. d + 1 {
		// - 4.e. Each item descriptor area of the IPD must be valid. The mode
		// can be OUT only for an OUT parameter of a CALL.
		if !ipd.is_consistent(ipd.records[i - 1]) {
			return using_clause_error()
		}

		// - 4.l. An output parameter does not have a value to pass.
		if ipd.record_int(i, sql_desc_parameter_mode) == sql_param_mode_out {
			if i > parameters.len || parameters[i - 1].mode != .output {
				return using_clause_error()
			}
			continue
		}
		tdt := ipd_type(ipd, i)

		// - 4.g, 4.h. A TYPE of DEFAULT in the APD is the type from the IPD, and
		// it must have a C type.
		typ := application_type(apd, ipd, i) or { return using_clause_error() }

		// - 4.j. NULL and DEFERRED. General Rule 4.j.ii makes a length of SQL
		// NULL DATA DEFERRED. That is not possible, because NULL is false
		// there. Thus, vsql uses DATA AT EXEC, as ODBC does (and 5.13, Syntax
		// Rule 11).
		indicator := voidptr(apd.record_int(i, sql_desc_indicator_pointer))
		length := voidptr(apd.record_int(i, sql_desc_octet_length_pointer))
		if indicator != unsafe { nil } && unsafe { *&SQLInteger(indicator) } == sql_null_data {
			params['?${i}'] = vsql.new_null_value(tdt.typ)
			continue
		}
		if length != unsafe { nil } && unsafe { *&SQLInteger(length) } == sql_data_at_exec {
			deferred << i
			continue
		}

		// - 4.m. If not, the value is the host variable at DATA_POINTER. 5.13,
		// Syntax Rule 12.d does not let DATA_POINTER be zero.
		data := voidptr(apd.record_int(i, sql_desc_data_pointer))
		if data == unsafe { nil } {
			return using_clause_error()
		}
		q := if length != unsafe { nil } {
			unsafe { *&SQLInteger(length) }
		} else if typ == .is_varbinary {
			SQLInteger(apd.record_int(i, sql_desc_octet_length))
		} else {
			sql_nts
		}
		// The length of a character string or a binary string must be more
		// than 0 (zero) or NULL TERMINATED (Syntax Rules, 12.c.i.3 and 12.c.i.4).
		if (typ in [.is_varchar, .is_varbinary]) && q <= 0 && q != sql_nts {
			return using_clause_error()
		}
		mut sv := read_c_value(typ, data, q)!

		// - 4.m.iii.2.A. A character string with a length of Q octets has only
		// the full characters in those octets (II). Thus, it does not end with
		// a part of a character. The characters must be valid UTF-8 (5.13,
		// Syntax Rules, 12.d.iii.3).
		if typ == .is_varchar {
			sv = character_value(sv, q != sql_nts) or { return using_clause_error() }
		}

		// - 4.p. The value of the parameter is CAST ( SV AS TDT ).
		params['?${i}'] = parameter_value(stmt, prepared, i, sv, tdt)!
	}

	return params, deferred
}

fn using_clause_error() IError {
	return cli_error('07001', 'using clause does not match dynamic parameter specifications')
}

// application_type is the C type of item descriptor area i of an APD. If its
// TYPE is DEFAULT, it is the TYPE of the IPD.
fn application_type(apd &Desc, ipd &Desc, i int) ?vsql.SQLType {
	mut code := apd.record_int(i, sql_desc_type)
	if code == sql_default {
		code = ipd.record_int(i, sql_desc_type)
	}

	return c_type(i16(code))
}

// ipd_type is the SQL data type of item descriptor area i of an IPD.
fn ipd_type(ipd &Desc, i int) vsql.Type {
	length := int(ipd.record_int(i, sql_desc_length))
	precision := int(ipd.record_int(i, sql_desc_precision))
	scale := i16(ipd.record_int(i, sql_desc_scale))

	return match ipd.record_int(i, sql_desc_type) {
		sql_char {
			vsql.Type{
				typ:  .is_character
				size: length
			}
		}
		sql_varchar {
			vsql.Type{
				typ:  .is_varchar
				size: length
			}
		}
		sql_clob {
			vsql.Type{
				typ:  .is_clob
				size: length
			}
		}
		sql_binary {
			vsql.Type{
				typ:  .is_binary
				size: length
			}
		}
		sql_blob {
			vsql.Type{
				typ:  .is_blob
				size: length
			}
		}
		sql_interval {
			new_interval_type(ipd.record_int(i, sql_desc_datetime_interval_code), int(ipd.record_int(i,
				sql_desc_datetime_interval_precision)), precision)
		}
		sql_varbinary {
			vsql.Type{
				typ:  .is_varbinary
				size: length
			}
		}
		sql_numeric, sql_decimal {
			vsql.Type{
				typ:   if ipd.record_int(i, sql_desc_type) == sql_numeric {
					.is_numeric
				} else {
					.is_decimal
				}
				size:  precision
				scale: scale
			}
		}
		sql_smallint {
			vsql.Type{
				typ: .is_smallint
			}
		}
		sql_integer {
			vsql.Type{
				typ: .is_integer
			}
		}
		sql_bigint {
			vsql.Type{
				typ: .is_bigint
			}
		}
		sql_real {
			vsql.Type{
				typ: .is_real
			}
		}
		sql_boolean {
			vsql.Type{
				typ: .is_boolean
			}
		}
		sql_decfloat {
			vsql.Type{
				typ:  .is_decfloat
				size: precision
			}
		}
		sql_datetime {
			vsql.Type{
				typ:  match ipd.record_int(i, sql_desc_datetime_interval_code) {
					sql_code_date { .is_date }
					sql_code_time { .is_time_without_time_zone }
					sql_code_time_zone { .is_time_with_time_zone }
					sql_code_timestamp_zone { .is_timestamp_with_time_zone }
					else { .is_timestamp_without_time_zone }
				}
				size: precision
			}
		}
		else {
			// FLOAT and DOUBLE PRECISION.
			vsql.Type{
				typ: .is_double_precision
			}
		}
	}
}

// read_c_value is the value of a host variable of a C type. The length of a
// string is in octets, or SQL_NTS. The length of a binary string is the same,
// and SQL_NTS gives the octets before the first X'00'. A REAL or DOUBLE
// PRECISION must be finite, because SQL has no NaN or infinity. If not, the
// error is 22003 (data exception — numeric value out of range).
fn read_c_value(typ vsql.SQLType, data voidptr, length i64) !vsql.Value {
	if (typ == .is_real && !is_finite(f64(unsafe { *&f32(data) })))
		|| (typ == .is_double_precision && !is_finite(unsafe { *&f64(data) })) {
		return cli_error('22003', 'numeric value out of range')
	}

	return unsafe {
		match typ {
			.is_varbinary {
				n := if length == sql_nts { vstrlen(&u8(data)) } else { int(length) }
				vsql.new_binary_value((&u8(data)).vbytes(n))
			}
			.is_smallint {
				vsql.new_smallint_value(*&i16(data))
			}
			.is_integer {
				vsql.new_bigint_value(i64(*&SQLInteger(data)))
			}
			.is_bigint {
				vsql.new_bigint_value(*&i64(data))
			}
			.is_real {
				vsql.new_real_value(*&f32(data))
			}
			.is_double_precision {
				vsql.new_double_precision_value(*&f64(data))
			}
			else {
				vsql.new_varchar_value(input_string(&char(data), length)!)
			}
		}
	}
}

fn is_finite(f f64) bool {
	return !math.is_nan(f) && !math.is_inf(f, 0)
}

// character_value is a character string value. If is_partial is true (the
// length was a number of octets), it removes the part of a character at the
// end. The remaining octets must be valid UTF-8.
fn character_value(v vsql.Value, is_partial bool) !vsql.Value {
	s := if is_partial { whole_characters(v.string_value()) } else { v.string_value() }
	if !utf8.validate_str(s) {
		return error('not valid UTF-8')
	}

	return vsql.new_varchar_value(s)
}

// whole_characters is s without an incomplete UTF-8 character at its end.
fn whole_characters(s string) string {
	// A character is at most 4 octets, so only one of the last 3 octets can
	// start an incomplete character. The first octet of a character of 2 to 4
	// octets is 0b110xxxxx to 0b11110xxx, and each other octet is 0b10xxxxxx.
	for i := s.len - 1; i >= 0 && i >= s.len - 3; i-- {
		if s[i] & 0xc0 != 0x80 {
			if s[i] >= 0xc0 && s[i] < 0xf8 && i + utf8_char_len(s[i]) > s.len {
				return s[..i]
			}
			break
		}
	}

	return s
}

// parameter_value is the value of dynamic parameter i, which is
// CAST ( SV AS TDT ). If vsql knows the data type of the dynamic parameter
// (UDT), the statement casts the value to UDT again when it runs (see
// vsql.PreparedStmt.dynamic_parameter_type). That cast must also be possible.
// If not, the error is 07006 (dynamic SQL error — restricted data type
// attribute violation).
//
// ISO/IEC 9075-3:2003, 5.6, Implicit EXECUTE USING and OPEN USING clauses, General Rules, 4.p.ii
fn parameter_value(stmt &Stmt, prepared vsql.PreparedStmt, i int, sv vsql.Value, tdt vsql.Type) !vsql.Value {
	tv := cast_parameter(stmt, sv, tdt)!
	if udt := prepared.dynamic_parameter_type(i) {
		if !tv.is_null && is_restricted_cast(tv.typ.typ, udt.typ) {
			return cli_error('07006', 'restricted data type attribute violation')
		}
	}

	return tv
}

// cast_parameter is CAST ( SV AS TDT ) on the connection of the statement (see
// cast_host_value).
fn cast_parameter(stmt &Stmt, sv vsql.Value, tdt vsql.Type) !vsql.Value {
	mut conn := stmt_connection(stmt)!

	return cast_host_value(mut conn, sv, tdt)
}

// cast_host_value is CAST ( SV AS TDT ) for a value from a host variable. Only
// a character string can become a datetime, an interval or a BOOLEAN. Only a
// binary string can become a binary string, and a binary string can become
// only a binary string. If not, the error is 07006 (dynamic SQL error —
// restricted data type attribute violation).
fn cast_host_value(mut conn vsql.Connection, sv vsql.Value, tdt vsql.Type) !vsql.Value {
	if !sv.is_null && ((sv.typ.typ != .is_varchar && tdt.typ in [.is_date, .is_time_without_time_zone,
		.is_time_with_time_zone, .is_timestamp_without_time_zone, .is_timestamp_with_time_zone,
		.is_boolean, .is_interval_year_month, .is_interval_day_time])
		|| is_binary_string(sv.typ.typ) != is_binary_string(tdt.typ)) {
		return cli_error('07006', 'restricted data type attribute violation')
	}

	return conn.cast(sv, tdt)!
}

// is_restricted_cast is true if a CAST cannot change a value of one type to
// the other (ISO/IEC 9075-2:2023, 6.13, <cast specification>, Syntax Rules, 6):
// - A number, a datetime or a BOOLEAN can become only the same kind of type,
//   or a character string. A TIMESTAMP can become a DATE or a TIME (and the
//   opposite), but a DATE cannot become a TIME (or the opposite).
// - A binary string can become only a binary string.
// - A year-month interval and a day-time interval are different kinds of
//   type.
fn is_restricted_cast(from vsql.SQLType, to vsql.SQLType) bool {
	if is_binary_string(from) != is_binary_string(to) {
		return true
	}
	kind := fn (t vsql.SQLType) int {
		return match t {
			.is_character, .is_varchar, .is_clob { 0 }
			.is_boolean { 1 }
			.is_interval_year_month { 6 }
			.is_interval_day_time { 7 }
			.is_date { 2 }
			.is_time_without_time_zone, .is_time_with_time_zone { 3 }
			.is_timestamp_without_time_zone, .is_timestamp_with_time_zone { 4 }
			else { 5 }
		}
	}
	f, t := kind(from), kind(to)
	if f == 0 || t == 0 || f == t {
		return false
	}

	// A TIMESTAMP can be cast to a DATE or TIME, and the other way around.
	return !((f == 4 && t in [2, 3]) || (t == 4 && f in [2, 3]))
}
