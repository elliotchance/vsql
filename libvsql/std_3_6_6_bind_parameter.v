module main

import vsql

// ISO/IEC 9075-3:2003, 6.6, BindParameter
//
// This file contains BindParameter, which binds a dynamic parameter to a
// variable of the application and sets its data type.
//
// BindParameter sets two item descriptor areas for a dynamic parameter ("?",
// numbered from 1):
//
// - The item descriptor area of the IPD gets its SQL data type (ParameterType,
//   ColumnSize and DecimalDigits).
// - The item descriptor area of the APD gets its value (ParameterValue, of
//   ValueType).
//
// StrLen_or_Ind is one of these:
//
// - The length of a string (or SQL_NTS).
// - SQL_NULL_DATA for a NULL.
// - SQL_DATA_AT_EXEC for a value that ParamData and PutData give when the
//   statement executes.
//
// There are no nested descriptor areas, so the TOP_LEVEL_COUNT of the IPD and
// APD is the same as their COUNT (General Rules, 14.b and 15.b). Memory is not
// limited (General Rules, 14.a and 15.a).
//
// The value of an interval parameter is a character string. BindParameter
// calculates the leading field precision when it binds the parameter. If the
// first character of the value at that time is a sign, the sign uses one
// position of the length (General Rules, 18.b.v and 28).
//
// BindParameter checks all of the values before it sets a field, so an
// exception condition does not change the descriptors (General Rules, 20). The
// parameter mode is set in the IPD (General Rules, 21 says IDA2, the APD, but
// 5.6 and 5.13 use the PARAMETER_MODE of the IPD). The restrictions between the
// APD and IPD (General Rules, 29) are those of 5.6.

@[export: 'SQLBindParameter']
fn sql_bind_parameter(statement_handle SQLInteger, parameter_number i16, input_output_mode i16, value_type i16, parameter_type i16, column_size SQLInteger, decimal_digits i16, parameter_value voidptr, buffer_length SQLInteger, str_len_or_ind &SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()

	return bind_parameter(mut stmt, parameter_number, input_output_mode, value_type,
		parameter_type, i64(column_size), decimal_digits, parameter_value, i64(buffer_length),
		str_len_or_ind) or { stmt.diag.error(err) }
}

fn bind_parameter(mut stmt Stmt, parameter_number i16, iom i16, value_type i16, parameter_type i16, column_size i64, decimal_digits i16, parameter_value voidptr, buffer_length i64, str_len_or_ind &SQLInteger) !i16 {
	stmt.invoke(false)!
	mut apd := descs[stmt.apd] or { return cli_error('HY010', 'function sequence error') }
	mut ipd := descs[stmt.ipd] or { return cli_error('HY010', 'function sequence error') }

	// - 5. The parameter number must be at least 1 (one) (07009, dynamic SQL
	// error — invalid descriptor index).
	pn := int(parameter_number)
	if pn < 1 {
		return cli_error('07009', 'invalid descriptor index')
	}

	// - 7. InputOutputMode must be a code from Table 10 (HY105, CLI-specific
	// condition — invalid parameter mode).
	if iom !in [sql_param_mode_in, sql_param_mode_inout, sql_param_mode_out] {
		return cli_error('HY105', 'invalid parameter mode')
	}

	// - 10. ValueType must be DEFAULT or an application data type that has a
	// C data type (HY003, CLI-specific condition — invalid data type in
	// application descriptor).
	if value_type != sql_default && vsql.c_type(value_type) == none {
		return cli_error('HY003', 'invalid data type in application descriptor')
	}

	// - 12. ParameterType must be a code from Table 37, "Codes used for
	// concise data types" (see check_concise_type).
	mut ipd_record := map[int]DescValue{}
	if parameter_type >= sql_type_date && parameter_type <= sql_type_timestamp_with_timezone {
		// - 18.a. A datetime is DATETIME with the DATETIME_INTERVAL_CODE of the
		// concise code. The precision of a DATE is zero.
		dic := parameter_type - 90
		ipd_record[sql_desc_type] = i64(sql_datetime)
		ipd_record[sql_desc_datetime_interval_code] = i64(dic)
		ipd_record[sql_desc_length] = column_size
		ipd_record[sql_desc_precision] = i64(if dic == sql_code_date { 0 } else { decimal_digits })
	} else if parameter_type >= sql_interval_year && parameter_type <= sql_interval_minute_to_second {
		// - 18.b. An interval is INTERVAL with the DATETIME_INTERVAL_CODE of the
		// concise code, and CS is its length in positions.
		dic := parameter_type - 100
		ipd_record[sql_desc_type] = i64(sql_interval)
		ipd_record[sql_desc_datetime_interval_code] = i64(dic)
		ipd_record[sql_desc_length] = column_size

		// - 18.b.iv, 18.b.v. LS is 1 (one) if the value has a sign.
		mut ls := 0
		if iom != sql_param_mode_out && parameter_value != unsafe { nil } && buffer_length > 0 {
			fc := unsafe { *&u8(parameter_value) }
			if fc in [`+`, `-`] {
				ls = 1
			}
		}

		// - 18.b.vi. The fractional seconds precision is DD for an interval
		// that ends with SECOND. DP is 1 (one) for its period.
		has_seconds := dic in [sql_code_second, sql_code_day_to_second, sql_code_hour_to_second,
			sql_code_minute_to_second]
		dd := if has_seconds { i64(decimal_digits) } else { 0 }
		dp := if dd > 0 { 1 } else { 0 }
		ipd_record[sql_desc_precision] = dd

		// - 18.b.vii. IL is the length of the fields after the leading field.
		il := match dic {
			sql_code_year_to_month, sql_code_day_to_hour, sql_code_hour_to_minute,
			sql_code_minute_to_second {
				3
			}
			sql_code_day_to_minute, sql_code_hour_to_second {
				6
			}
			sql_code_day_to_second {
				9
			}
			else {
				0
			}
		}

		// - 18.b.viii. The leading field precision is the remainder of CS.
		ipd_record[sql_desc_datetime_interval_precision] = if has_seconds {
			column_size - il - dd - dp - ls
		} else {
			column_size - il - ls
		}
	} else {
		check_concise_type(parameter_type)!

		// - 18.c. The length of a string (or a binary string) is CS, and the
		// precision and scale of a number are CS and DD.
		ipd_record[sql_desc_type] = i64(parameter_type)
		if parameter_type in [sql_char, sql_varchar, sql_clob, sql_binary, sql_varbinary, sql_blob] {
			ipd_record[sql_desc_length] = column_size
		} else if parameter_type != sql_boolean {
			ipd_record[sql_desc_precision] = column_size
			ipd_record[sql_desc_scale] = i64(decimal_digits)
		}
	}
	ipd_record[sql_desc_parameter_mode] = i64(iom)

	// - 26. For an output or input/output parameter, BufferLength must be
	// more than zero (HY090, CLI-specific condition — invalid string length or
	// buffer length).
	if iom != sql_param_mode_in && buffer_length <= 0 {
		return cli_error('HY090', 'invalid string length or buffer length')
	}

	// - 14, 15. The IPD and APD have an item descriptor area for each parameter
	// up to PN.
	if pn > ipd.count() {
		ipd.set_count(pn)
	}
	if pn > apd.count() {
		apd.set_count(pn)
	}
	for field, value in ipd_record {
		ipd.records[pn - 1][field] = value
	}

	// - 21 to 27. The TYPE, DATA_POINTER, INDICATOR_POINTER,
	// OCTET_LENGTH_POINTER and OCTET_LENGTH of the APD.
	mut record := apd.records[pn - 1].clone()
	record[sql_desc_type] = i64(value_type)
	record[sql_desc_data_pointer] = i64(parameter_value)
	record[sql_desc_indicator_pointer] = i64(voidptr(str_len_or_ind))
	record[sql_desc_octet_length_pointer] = i64(voidptr(str_len_or_ind))
	record[sql_desc_octet_length] = buffer_length
	apd.records[pn - 1] = record

	return sql_success
}

// check_concise_type raises an exception condition for a data type that is not
// a datetime:
//
// - CLI-specific condition — optional feature not implemented, if it is a code
//   from Table 37, "Codes used for concise data types", that vsql does not
//   support.
// - CLI-specific condition — invalid data type, if it is not in Table 37.
fn check_concise_type(code i16) ! {
	if code in unsupported_concise_types {
		return cli_error('HYC00', 'optional feature not implemented')
	}
	if code !in [sql_char, sql_numeric, sql_decimal, sql_integer, sql_smallint, sql_float, sql_real,
		sql_double, sql_varchar, sql_boolean, sql_bigint, sql_decfloat, sql_binary, sql_varbinary,
		sql_clob, sql_blob] {
		return cli_error('HY004', 'invalid data type')
	}
}
