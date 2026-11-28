module main

import encoding.utf8
import math
import vsql

// ISO/IEC 9075-3:2003, 5.6, Implicit EXECUTE USING and OPEN USING clauses
//
// The values of the dynamic parameters ("?") of a statement come from the APD,
// which is the C value of each parameter, and the IPD, which is its SQL data
// type. The C value is cast to the SQL data type.
//
// COUNT can't be negative (see SetDescField), so General Rules 4.a and 4.b
// can't happen. Having more item descriptor areas in the IPD than there are
// dynamic parameters isn't an error, which is implementation-defined (General
// Rules, 4.d).
//
// The APD must be valid (ISO/IEC 9075-3:2003, 5.13, Description of CLI
// item descriptor areas, Syntax Rules, 8 to 12). NULL is true if the indicator
// is SQL NULL DATA (whether or not it's shared with the length), and DEFERRED
// is true if the length is DATA AT EXEC. The length of a character string must
// be greater than 0 (zero) or NULL TERMINATED (Syntax Rules, 12.c.i.3 and
// 12.c.i.4), so an empty string has to be null terminated. The same rule is
// for a binary string, as it is for BINARY LARGE OBJECT (SQL_BINARY and
// SQL_VARBINARY aren't in SQL/CLI 2003, so they follow SQL_BLOB): a length of 0
// (zero) is dynamic SQL error — using clause does not match dynamic parameter
// specifications (07001), and an empty binary string is NULL TERMINATED with
// the first octet X'00'.
//
// A binary string (SQL_BLOB, or SQL_BINARY or SQL_VARBINARY) is the octets at
// DATA_POINTER, and a CHARACTER LARGE OBJECT (SQL_CLOB) is a character string
// (see c_type), so the rule for the length is the same for all of them. A
// binary string's length is the value at OCTET_LENGTH_POINTER, or the
// OCTET_LENGTH (the BufferLength of BindParameter) if that's a null pointer.

// Codes from Table 10, "Codes associated with <parameter mode> in SQL/CLI".
const sql_param_mode_in = i16(1)
const sql_param_mode_inout = i16(2)
const sql_param_mode_out = i16(4)

// Codes from Table 26, "Miscellaneous codes used in CLI".
const sql_data_at_exec = -2

// parameter_values returns the value of each dynamic parameter of a statement
// (named "?1", "?2", etc.), and the numbers of the deferred parameters (that
// have a length of DATA AT EXEC) that don't have a value yet.
fn parameter_values(mut stmt Stmt, prepared vsql.PreparedStmt) !(map[string]vsql.Value, []int) {
	apd := descs[stmt.apd] or { return cli_error('HY010', 'function sequence error') }
	ipd := descs[stmt.ipd] or { return cli_error('HY010', 'function sequence error') }
	d := prepared.dynamic_parameter_count()

	// - 4.c. If NIPD is less than D, then an exception condition is raised:
	// dynamic SQL error — using clause does not match dynamic parameter
	// specifications.
	if ipd.count() < d || apd.count() < d {
		return using_clause_error()
	}

	// - 4.d. If NIDAL is greater than D, it's implementation-defined whether
	// it's an exception condition. It is when one of the extra parameters is
	// still bound (its DATA_POINTER isn't zero), since binding more parameters
	// than there are "?" is almost always a mistake. FreeStmt with UNBIND
	// PARAMETERS doesn't change COUNT, so the extra item descriptor areas of
	// a handle that's reused for a statement with fewer "?" are fine.
	for i in d + 1 .. int_min(ipd.count(), apd.count()) + 1 {
		if apd.record_int(i, sql_desc_data_pointer) != 0 {
			return using_clause_error()
		}
	}

	mut params := map[string]vsql.Value{}
	mut deferred := []int{}
	for i in 1 .. d + 1 {
		// - 4.e. Each item descriptor area of the IPD must be valid. A
		// parameter with a mode of OUT can't be used, since there are no
		// output parameters.
		if !ipd.is_consistent(ipd.records[i - 1])
			|| ipd.record_int(i, sql_desc_parameter_mode) == sql_param_mode_out {
			return using_clause_error()
		}
		tdt := ipd_type(ipd, i)

		// - 4.g, 4.h. A TYPE of DEFAULT in the APD is the type from the IPD, and
		// it must have a C type.
		typ := application_type(apd, ipd, i) or { return using_clause_error() }

		// - 4.j. NULL and DEFERRED. General Rule 4.j.ii says a length of SQL
		// NULL DATA is DEFERRED, which can't be right (since NULL is false), so
		// it's DATA AT EXEC, the same as ODBC.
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

		// - 4.m. Otherwise, the value is the host variable addressed by
		// DATA_POINTER (5.13, Syntax Rule 12.d says it can't be zero).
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
		// The length of a character string or a binary string must be greater
		// than 0 (zero) or NULL TERMINATED (Syntax Rules, 12.c.i.3 and 12.c.i.4).
		if (typ in [.is_varchar, .is_varbinary]) && q <= 0 && q != sql_nts {
			return using_clause_error()
		}
		mut sv := read_c_value(typ, data, q)!

		// - 4.m.iii.2.A. A character string with a length of Q octets is the
		// characters wholly contained in them (II), so it doesn't end with part
		// of a character. The characters must be valid UTF-8 (5.13, Syntax
		// Rules, 12.d.iii.3).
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

// application_type is the C type of the i-th item descriptor area of an APD,
// where DEFAULT is the type of the IPD.
fn application_type(apd &Desc, ipd &Desc, i int) ?vsql.SQLType {
	mut code := apd.record_int(i, sql_desc_type)
	if code == sql_default {
		code = ipd.record_int(i, sql_desc_type)
	}

	return c_type(i16(code))
}

// ipd_type is the SQL data type of the i-th item descriptor area of an IPD.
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

// read_c_value is the value of a host variable of a C type. A string has a
// length in octets, or SQL_NTS. A binary string is the same, where SQL_NTS is
// the octets before the first X'00'. A REAL or DOUBLE PRECISION must be finite,
// since SQL has no NaN or infinity: data exception — numeric value out of range.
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

// character_value is a character string value without the part of a character
// that it ends with, if is_partial is true (the value was a number of octets).
// The rest must be valid UTF-8.
fn character_value(v vsql.Value, is_partial bool) !vsql.Value {
	s := if is_partial { whole_characters(v.string_value()) } else { v.string_value() }
	if !utf8.validate_str(s) {
		return error('not valid UTF-8')
	}

	return vsql.new_varchar_value(s)
}

// whole_characters is the first octets of s that aren't part of an incomplete
// UTF-8 character at the end of s.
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

// parameter_value is the value of the i-th dynamic parameter, which is CAST (
// SV AS TDT ). The statement casts it again to the data type of the dynamic
// parameter (UDT) when it's executed, if it's known (see
// vsql.PreparedStmt.dynamic_parameter_type). That cast must also be allowed:
// dynamic SQL error — restricted data type attribute violation.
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

// cast_parameter is CAST ( SV AS TDT ). A number can't be cast to a datetime,
// interval or BOOLEAN, and only a binary string can be cast to a binary string
// (and the other way around): dynamic SQL error — restricted data type
// attribute violation.
fn cast_parameter(stmt &Stmt, sv vsql.Value, tdt vsql.Type) !vsql.Value {
	mut conn := stmt_connection(stmt)!

	return cast_host_value(mut conn, sv, tdt)
}

// cast_host_value is CAST ( SV AS TDT ) for a value from a host variable, which
// can only be a character string for a datetime, interval or BOOLEAN, and a
// binary string for a binary string: dynamic SQL error — restricted data type
// attribute violation.
fn cast_host_value(mut conn vsql.Connection, sv vsql.Value, tdt vsql.Type) !vsql.Value {
	if !sv.is_null && ((sv.typ.typ != .is_varchar && tdt.typ in [.is_date, .is_time_without_time_zone,
		.is_time_with_time_zone, .is_timestamp_without_time_zone, .is_timestamp_with_time_zone,
		.is_boolean, .is_interval_year_month, .is_interval_day_time])
		|| is_binary_string(sv.typ.typ) != is_binary_string(tdt.typ)) {
		return cli_error('07006', 'restricted data type attribute violation')
	}

	return conn.cast(sv, tdt)!
}

// is_restricted_cast is true if a value of one type can't be CAST to the
// other (ISO/IEC 9075-2:2023, 6.13, <cast specification>, Syntax Rules, 6):
// a number, datetime or BOOLEAN can only be cast to the same kind of type (or
// a character string), and a DATE and a TIME can't be cast to each other. A
// binary string can only be cast to a binary string. A year-month interval and
// a day-time interval are different kinds of type.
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
