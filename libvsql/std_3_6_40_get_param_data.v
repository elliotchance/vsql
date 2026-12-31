module libvsql

// ISO/IEC 9075-3:2003, 6.40, GetParamData
//
// This file contains GetParamData, which gets the value of an output parameter
// of a CALL that does not have a bound target. Thus, its DATA_POINTER is zero
// (see call_using for the others).
//
// To get a character or binary string value in pieces, call GetParamData again
// for the same parameter. You can get the parameters in any order, and also the
// parameters before the highest bound parameter (General Rules 13.b, 14.a and
// 14.b.ii.1, which are implementation-defined).
//
// COUNT cannot be negative (General Rules, 5). There are no ROW, ARRAY or
// MULTISET types, locators or user-defined types. A character string with a
// length of zero is not an exception condition.

@[export: 'SQLGetParamData']
fn sql_get_param_data(statement_handle SQLInteger, parameter_number i16, target_type i16, target_value voidptr, buffer_length SQLInteger, str_len_or_ind &SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()
	stmt.invoke(false) or { return stmt.diag.error(err) }

	return get_param_data(mut stmt, int(parameter_number), target_type, target_value,
		i64(buffer_length), str_len_or_ind) or { stmt.diag.error(err) }
}

fn get_param_data(mut stmt Stmt, pn int, target_type i16, target_value voidptr, buffer_length i64, str_len_or_ind &SQLInteger) !i16 {
	// - 2, 3. S must have an executed statement, which must be a
	// <call statement> (HY010, CLI-specific condition — function sequence
	// error).
	if !stmt.executed || !stmt.is_call {
		return cli_error('HY010', 'function sequence error')
	}
	output := stmt.output or { return cli_error('HY010', 'function sequence error') }

	// - 4 to 7. PN must be from 1 (one) to COUNT (07009, dynamic SQL error —
	// invalid descriptor index).
	mut apd := cli_descs[stmt.apd] or { return cli_error('HY010', 'function sequence error') }
	ipd := cli_descs[stmt.ipd] or { return cli_error('HY010', 'function sequence error') }
	if pn < 1 || pn > apd.count() {
		return cli_error('07009', 'invalid descriptor index')
	}

	// - 10 to 13. The parameter must be an output parameter that is not bound.
	column := output.column(pn) or { return cli_error('07009', 'invalid descriptor index') }
	if ipd.record_int(pn, sql_desc_parameter_mode) == sql_param_mode_in
		|| apd.record_int(pn, sql_desc_data_pointer) != 0 {
		return cli_error('07009', 'invalid descriptor index')
	}
	row := output.row() or { return cli_error('HY010', 'function sequence error') }

	if target_value == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	// - 17. If T is not DEFAULT or APD TYPE, it must be an application data
	// type with a C data type (HY003, CLI-specific condition — invalid data
	// type in application descriptor).
	if target_type != sql_default && target_type != sql_apd_type && c_type(target_type) == none {
		return cli_error('HY003', 'invalid data type in application descriptor')
	}

	// - 18, 20, 21. If T is not APD TYPE, it becomes the TYPE of the item
	// descriptor area of the APD. A TYPE of DEFAULT is the type from the IPD. The
	// type must have a C data type (07002, dynamic SQL error — using clause does
	// not match target specifications).
	if target_type != sql_apd_type {
		apd.records[pn - 1][sql_desc_type] = i64(target_type)
	}
	typ := application_type(apd, ipd, pn) or {
		return cli_error('07002', 'using clause does not match target specifications')
	}

	return get_value(mut stmt, pn, row, column, typ, target_value, buffer_length, str_len_or_ind)
}
