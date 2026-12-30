module libvsql

import encoding.utf8
import vsql

// SQL values are not part of the SQL/CLI, which has only host variables. A
// VSQLValue is one value with its SQL type, and the VSQL routines use it for the
// arguments and results of custom functions (see custom_functions.v). A VSQLRow is
// the values of a row of a virtual table (see virtual_tables.v).
//
// There is a constructor for each SQL type, the same as the constructors in V
// (such as vsql.new_integer_value). A constructor only fills in the struct, so it
// cannot fail. The routine that gets the value makes the V value from it (see
// sql_value), and returns the error if the value is not valid.
//
// A VSQLValue does not have a copy of a string. It has a pointer to the string of
// the C program, which must stay valid until the routine returns.

// CValueData has the layout of As in a VSQLValue.
union CValueData {
	integer i64
	double  f64
	pointer voidptr
}

// CValue has the layout of a VSQLValue in libvsql.h. typ is the type code of the
// SQL type. str_len_or_ind is the length of a string in octets (or SQL_NTS), or
// SQL_NULL_DATA for a NULL.
struct CValue {
	typ            i16
	str_len_or_ind SQLInteger
	data           CValueData
}

// CRow has the layout of a VSQLRow in libvsql.h.
struct CRow {
	value_count i16
	values      &CValue = unsafe { nil }
}

fn integer_value(typ i16, x i64) CValue {
	return CValue{
		typ:  typ
		data: CValueData{
			integer: x
		}
	}
}

fn double_value(typ i16, x f64) CValue {
	return CValue{
		typ:  typ
		data: CValueData{
			double: x
		}
	}
}

fn pointer_value(typ i16, x voidptr, length SQLInteger) CValue {
	return CValue{
		typ:            typ
		str_len_or_ind: length
		data:           CValueData{
			pointer: x
		}
	}
}

@[export: 'VSQLNull']
fn vsql_null() CValue {
	return CValue{
		typ:            sql_default
		str_len_or_ind: sql_null_data
	}
}

@[export: 'VSQLBoolean']
fn vsql_boolean(value int) CValue {
	return integer_value(sql_boolean, if value != 0 { 1 } else { 0 })
}

@[export: 'VSQLSmallint']
fn vsql_smallint(value i16) CValue {
	return integer_value(sql_smallint, value)
}

@[export: 'VSQLInteger']
fn vsql_integer(value SQLInteger) CValue {
	return integer_value(sql_integer, i64(value))
}

@[export: 'VSQLBigint']
fn vsql_bigint(value i64) CValue {
	return integer_value(sql_bigint, value)
}

@[export: 'VSQLReal']
fn vsql_real(value f32) CValue {
	return double_value(sql_real, value)
}

@[export: 'VSQLDoublePrecision']
fn vsql_double_precision(value f64) CValue {
	return double_value(sql_double, value)
}

@[export: 'VSQLDecimal']
fn vsql_decimal(value voidptr) CValue {
	return pointer_value(sql_decimal, value, sql_nts)
}

@[export: 'VSQLNumeric']
fn vsql_numeric(value voidptr) CValue {
	return pointer_value(sql_numeric, value, sql_nts)
}

@[export: 'VSQLDecfloat']
fn vsql_decfloat(value voidptr) CValue {
	return pointer_value(sql_decfloat, value, sql_nts)
}

@[export: 'VSQLCharacter']
fn vsql_character(value voidptr) CValue {
	return pointer_value(sql_char, value, sql_nts)
}

@[export: 'VSQLVarchar']
fn vsql_varchar(value voidptr) CValue {
	return pointer_value(sql_varchar, value, sql_nts)
}

@[export: 'VSQLClob']
fn vsql_clob(value voidptr) CValue {
	return pointer_value(sql_clob, value, sql_nts)
}

@[export: 'VSQLDate']
fn vsql_date(value voidptr) CValue {
	return pointer_value(sql_type_date, value, sql_nts)
}

@[export: 'VSQLTime']
fn vsql_time(value voidptr) CValue {
	return pointer_value(sql_type_time, value, sql_nts)
}

@[export: 'VSQLTimeWithTimeZone']
fn vsql_time_with_time_zone(value voidptr) CValue {
	return pointer_value(sql_type_time_with_timezone, value, sql_nts)
}

@[export: 'VSQLTimestamp']
fn vsql_timestamp(value voidptr) CValue {
	return pointer_value(sql_type_timestamp, value, sql_nts)
}

@[export: 'VSQLTimestampWithTimeZone']
fn vsql_timestamp_with_time_zone(value voidptr) CValue {
	return pointer_value(sql_type_timestamp_with_timezone, value, sql_nts)
}

@[export: 'VSQLInterval']
fn vsql_interval(value voidptr) CValue {
	return pointer_value(sql_interval, value, sql_nts)
}

@[export: 'VSQLJson']
fn vsql_json(value voidptr) CValue {
	return pointer_value(sql_json, value, sql_nts)
}

@[export: 'VSQLCharacterN']
fn vsql_character_n(value voidptr, length SQLInteger) CValue {
	return pointer_value(sql_char, value, length)
}

@[export: 'VSQLVarcharN']
fn vsql_varchar_n(value voidptr, length SQLInteger) CValue {
	return pointer_value(sql_varchar, value, length)
}

@[export: 'VSQLClobN']
fn vsql_clob_n(value voidptr, length SQLInteger) CValue {
	return pointer_value(sql_clob, value, length)
}

@[export: 'VSQLBinary']
fn vsql_binary(value voidptr, length SQLInteger) CValue {
	return pointer_value(sql_binary, value, length)
}

@[export: 'VSQLVarbinary']
fn vsql_varbinary(value voidptr, length SQLInteger) CValue {
	return pointer_value(sql_varbinary, value, length)
}

@[export: 'VSQLBlob']
fn vsql_blob(value voidptr, length SQLInteger) CValue {
	return pointer_value(sql_blob, value, length)
}

@[export: 'VSQLIsNull']
fn vsql_is_null(value CValue) int {
	return if value.str_len_or_ind == sql_null_data { 1 } else { 0 }
}

// vsql_as_integer truncates a number that is not an integer. A number that is too
// big for an SQLBIGINT is the largest (or smallest) SQLBIGINT.
@[export: 'VSQLAsInteger']
fn vsql_as_integer(value CValue) i64 {
	if value.is_integer() {
		return unsafe { value.data.integer }
	}
	number := value.exact_number()
	if number != '' && !number.contains_any('eE') {
		return number.i64()
	}
	x := vsql_as_double(value)

	// The largest SQLBIGINT is not exact as an f64, which is 2^63.
	return if x >= 9223372036854775808.0 {
		max_i64
	} else if x <= -9223372036854775808.0 {
		min_i64
	} else {
		i64(x)
	}
}

@[export: 'VSQLAsDouble']
fn vsql_as_double(value CValue) f64 {
	if value.is_integer() {
		return f64(unsafe { value.data.integer })
	}
	if value.str_len_or_ind != sql_null_data && value.typ in [sql_real, sql_double] {
		return unsafe { value.data.double }
	}

	return value.exact_number().f64()
}

@[export: 'VSQLAsString']
fn vsql_as_string(value CValue) voidptr {
	return if value.is_string() { unsafe { value.data.pointer } } else { unsafe { nil } }
}

@[export: 'VSQLLength']
fn vsql_length(value CValue) SQLInteger {
	return if value.is_string() { SQLInteger((value.octets() or { '' }).len) } else { 0 }
}

// is_integer is true if data.integer is the value.
fn (v CValue) is_integer() bool {
	return v.str_len_or_ind != sql_null_data
		&& v.typ in [sql_boolean, sql_smallint, sql_integer, sql_bigint]
}

// is_string is true if data.pointer is the value.
fn (v CValue) is_string() bool {
	return v.str_len_or_ind != sql_null_data
		&& v.typ !in [sql_boolean, sql_smallint, sql_integer, sql_bigint, sql_real, sql_double]
}

// exact_number is the text of a DECIMAL, NUMERIC or DECFLOAT. It is empty for
// other types and for a NULL.
fn (v CValue) exact_number() string {
	if !v.is_string() || v.typ !in [sql_decimal, sql_numeric, sql_decfloat] {
		return ''
	}

	return v.octets() or { '' }
}

// sql_value is the value of a VSQLValue, CAST to typ. A NULL is a NULL of typ. The
// errors of the cast are the same as for a dynamic parameter (see BindParameter).
fn sql_value(mut conn vsql.Connection, v CValue, typ vsql.Type) !vsql.Value {
	if v.str_len_or_ind == sql_null_data {
		return vsql.new_null_value(typ.typ)
	}

	value := match v.typ {
		sql_boolean {
			vsql.new_boolean_value(unsafe { v.data.integer } != 0)
		}
		sql_smallint {
			vsql.new_smallint_value(i16(unsafe { v.data.integer }))
		}
		sql_integer {
			vsql.new_integer_value(int(unsafe { v.data.integer }))
		}
		sql_bigint {
			vsql.new_bigint_value(unsafe { v.data.integer })
		}
		sql_real, sql_double {
			x := unsafe { v.data.double }
			if !is_finite(x) {
				return cli_error('22003', 'numeric value out of range')
			}
			if v.typ == sql_real {
				vsql.new_real_value(f32(x))
			} else {
				vsql.new_double_precision_value(x)
			}
		}
		sql_binary {
			vsql.new_binary_value(v.octets()!.bytes())
		}
		sql_varbinary {
			vsql.new_varbinary_value(v.octets()!.bytes())
		}
		sql_blob {
			vsql.new_blob_value(v.octets()!.bytes())
		}
		else {
			text_value(v.typ, v.text()!, typ)!
		}
	}
	if is_restricted_cast(value.typ.typ, typ.typ) {
		return cli_error('07006', 'restricted data type attribute violation')
	}

	// The precision and scale of a number come from typ, and not from the string.
	// Also, the string of an interval can have only its fields (such as "1-2"), if
	// typ has the interval qualifier.
	if v.typ in [sql_decimal, sql_numeric] || value.typ.typ == typ.typ && is_interval_code(v.typ) {
		return conn.cast(vsql.new_varchar_value(v.text()!), typ)!
	}

	return conn.cast(value, typ)!
}

// text_value is the value of a type that C has no type for, or of a character
// string. s is its text. typ is the type that sql_value casts it to.
fn text_value(code i16, s string, typ vsql.Type) !vsql.Value {
	return match code {
		sql_char {
			vsql.new_character_value(s)
		}
		sql_varchar {
			vsql.new_varchar_value(s)
		}
		sql_clob {
			vsql.new_clob_value(s)
		}
		sql_decimal, sql_numeric, sql_decfloat {
			vsql.new_decfloat_value(s)!
		}
		sql_json {
			vsql.new_json_value(s)!
		}
		sql_type_date, sql_type_time, sql_type_time_with_timezone, sql_type_timestamp,
		sql_type_timestamp_with_timezone {
			datetime_value(code, s)!
		}
		else {
			if !is_interval_code(code) {
				return cli_error('HY003', 'invalid data type in application descriptor')
			}
			if typ.typ in [.is_interval_year_month, .is_interval_day_time]
				&& !s.trim_space().to_upper().starts_with('INTERVAL') {
				// sql_value casts the text to typ, which has the interval qualifier.
				vsql.Value{
					typ: typ
				}
			} else {
				vsql.new_interval_value(s)!
			}
		}
	}
}

// datetime_value is the datetime s. The error is 22007 if s is not valid, or if it
// has a time zone and the type does not (or the opposite).
fn datetime_value(code i16, s string) !vsql.Value {
	value := parse_datetime(code, s) or { vsql.new_unknown_value() }
	if data_type_code(value.typ) == code {
		return value
	}

	return cli_error('22007', 'invalid datetime format')
}

fn parse_datetime(code i16, s string) !vsql.Value {
	return match code {
		sql_type_date { vsql.new_date_value(s)! }
		sql_type_time, sql_type_time_with_timezone { vsql.new_time_value(s)! }
		else { vsql.new_timestamp_value(s)! }
	}
}

// is_interval_code is true for SQL_INTERVAL, and for the type code of each
// interval qualifier (such as SQL_INTERVAL_YEAR_TO_MONTH).
fn is_interval_code(code i16) bool {
	return code == sql_interval
		|| (code >= sql_interval_year && code <= sql_interval_minute_to_second)
}

// octets are the octets of a string.
fn (v CValue) octets() !string {
	pointer := unsafe { v.data.pointer }
	if pointer == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	return input_string(unsafe { &char(pointer) }, i64(v.str_len_or_ind))!
}

// text is the octets of a string, which must be UTF-8.
fn (v CValue) text() !string {
	s := v.octets()!
	if !utf8.validate_str(s) {
		return cli_error('22021', 'character not in repertoire')
	}

	return s
}

// new_c_value is the VSQLValue of a value that is not NULL. code is the type code
// of the value. text is the string for a type that is not a number or a BOOLEAN.
// It must stay valid while the C program uses the VSQLValue.
fn new_c_value(code i16, value vsql.Value, text string) CValue {
	return match code {
		sql_boolean { integer_value(code, if value.bool_value() == .is_true { 1 } else { 0 }) }
		sql_smallint, sql_integer, sql_bigint { integer_value(code, value.int_value()) }
		sql_real, sql_double { double_value(code, value.f64_value()) }
		else { pointer_value(code, text.str, SQLInteger(text.len)) }
	}
}

// without_literal is the text of a datetime without the literal around it, such as
// 2026-11-28 for DATE '2026-11-28'.
fn without_literal(s string) string {
	return s.all_after_first("'").all_before_last("'")
}
