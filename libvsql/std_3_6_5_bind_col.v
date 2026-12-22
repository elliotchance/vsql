module main

import vsql

// ISO/IEC 9075-3:2003, 6.5, BindCol
//
// This file contains BindCol, which binds a column of a result to a variable
// (or an array) of the application.
//
// BindCol sets the item descriptor area of the ARD for a column, so that Fetch
// and FetchScroll assign the value of the column to TargetValue (and
// StrLen_or_Ind). A null TargetValue unbinds the column.
//
// There are no nested descriptor areas, so COUNT is the TOP_LEVEL_COUNT (CN)
// when the ARD becomes larger (General Rules, 6.b), and memory is not limited
// (General Rules, 6.a). When an exception condition is raised, the ARD does not
// change, because BindCol checks TT and BL first (General Rules, 13). A bound
// target's type must have a C data type (see 5.8, "Implicit FETCH USING
// clause"), which are the only restrictions between the ARD and IRD (General
// Rules, 20).

@[export: 'SQLBindCol']
fn sql_bind_col(statement_handle SQLInteger, column_number i16, target_type i16, target_value voidptr, buffer_length SQLInteger, str_len_or_ind &SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.i
	stmt.invoke(false) or { return stmt.diag.error(err) }

	return bind_col(mut stmt, column_number, target_type, target_value, i64(buffer_length),
		str_len_or_ind) or { stmt.diag.error(err) }
}

fn bind_col(mut stmt Stmt, column_number i16, target_type i16, target_value voidptr, buffer_length i64, str_len_or_ind &SQLInteger) !i16 {
	mut ard := descs[stmt.ard] or { return cli_error('HY010', 'function sequence error') }

	// - 5. The column number must be at least 1 (one) (07009, dynamic SQL
	// error — invalid descriptor index).
	cn := int(column_number)
	if cn < 1 {
		return cli_error('07009', 'invalid descriptor index')
	}

	// - 9. TargetType must be DEFAULT or an application data type that has a
	// C data type (HY003, CLI-specific condition — invalid data type in
	// application descriptor).
	typ := vsql.c_type(target_type)
	if target_type != sql_default && typ == none {
		return cli_error('HY003', 'invalid data type in application descriptor')
	}

	// - 11. BufferLength must be more than zero (HY090, CLI-specific
	// condition — invalid string length or buffer length).
	if buffer_length <= 0 {
		return cli_error('HY090', 'invalid string length or buffer length')
	}

	// - 6. A column number after the last item descriptor area makes the ARD
	// larger, up to the column number.
	if cn > ard.count() {
		ard.set_count(cn)
	}

	// - 14 to 19. The TYPE, OCTET_LENGTH (BL), LENGTH (the maximum length of a
	// string, in octets), DATA_POINTER, INDICATOR_POINTER and
	// OCTET_LENGTH_POINTER are set. The indicator and the length share
	// StrLen_or_Ind.
	mut record := ard.records[cn - 1].clone()
	record[sql_desc_type] = i64(target_type)
	record[sql_desc_octet_length] = buffer_length
	record[sql_desc_length] = if target_type == sql_char { buffer_length } else { i64(0) }
	record[sql_desc_data_pointer] = i64(target_value)
	record[sql_desc_indicator_pointer] = i64(voidptr(str_len_or_ind))
	record[sql_desc_octet_length_pointer] = i64(voidptr(str_len_or_ind))
	ard.records[cn - 1] = record

	return sql_success
}
