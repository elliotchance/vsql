module libvsql

import vsql

// ISO/IEC 9075-3:2003, 6.30, GetData
//
// This file contains GetData, which gets the value of one column of the current
// row.
//
// To get a character or binary string value in pieces, call GetData again for
// the same column. You can get the columns in any order. After you get all of
// a value, the next GetData for that column starts again from the start of
// the value (General Rules 13.b, 15.a and 15.b.ii.1, which are
// implementation-defined).
//
// COUNT cannot be negative (General Rules, 8). There are no ROW, ARRAY or
// MULTISET types or locators (General Rules 12, 25.b.iii, 25.b.v and
// 25.b.vi.1). A distinct type has the type code of its source type, so there is
// no transform group (General Rules 25.b.vi.3). There is no maximum length for
// CHARACTER VARYING (General Rules, 24.a.ii). A character string with a length
// of zero is not an exception condition (General Rules, 30.b.ii.1.A).

@[export: 'SQLGetData']
fn sql_get_data(statement_handle SQLInteger, column_number i16, target_type i16, target_value voidptr, buffer_length SQLInteger, str_len_or_ind &SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.i
	stmt.invoke(false) or { return stmt.diag.error(err) }

	rc := get_data(mut stmt, column_number, target_type, target_value, i64(buffer_length),
		str_len_or_ind) or { stmt.diag.error(err) }

	// The conditions apply to the column (see 4.3, "Diagnostics areas in
	// SQL/CLI").
	if cursor := stmt.cursor {
		if column_number >= 1 && column_number <= cursor.columns.len {
			for mut record in stmt.diag.records {
				record.column_number = column_number
			}
		}
	}

	return rc
}

fn get_data(mut stmt Stmt, column_number i16, target_type i16, target_value voidptr, buffer_length i64, str_len_or_ind &SQLInteger) !i16 {
	// - 2.a. S must have a fetched rowset (HY010, CLI-specific condition —
	// function sequence error).
	cursor := stmt.cursor or { return cli_error('HY010', 'function sequence error') }
	if !stmt.fetched {
		return cli_error('HY010', 'function sequence error')
	}

	// - 2.b. If the fetched rowset of S is empty, return no data.
	if stmt.rowset_len == 0 {
		return no_data()
	}

	// - 4, 5, 6. The row is row P (the CURRENT OF POSITION) of the rowset.
	// GetData can read a rowset of more than one row only from a scrollable
	// cursor (HY109, CLI-specific condition — invalid cursor position).
	mut ard := cli_descs[stmt.ard] or { return cli_error('HY010', 'function sequence error') }
	array_size := ard.header_int(sql_desc_array_size)
	p := stmt.current_of_position
	if p > array_size || p > stmt.rowset_len
		|| (stmt.cursor_scrollable == sql_nonscrollable && array_size > 1) {
		return cli_error('HY109', 'invalid cursor position')
	}
	row := stmt.rows[stmt.rowset_start + int(p) - 1]

	// - 10. CN must be from 1 (one) to D (07009, dynamic SQL error — invalid
	// descriptor index).
	column := result_column(cursor, column_number)!
	cn := int(column_number)

	if target_value == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	// - 12, 13. The item descriptor area of the ARD for the column must not be
	// bound (have a DATA_POINTER). GetData can get all other columns, also the
	// columns before the highest bound column.
	if ard.record_int(cn, sql_desc_data_pointer) != 0 {
		return cli_error('07009', 'invalid descriptor index')
	}

	// - 18. If T is not DEFAULT or ARD TYPE, it must be an application data
	// type with a C data type (HY003, CLI-specific condition — invalid data
	// type in application descriptor).
	if target_type != sql_default && target_type != sql_ard_type && c_type(target_type) == none {
		return cli_error('HY003', 'invalid data type in application descriptor')
	}

	// - 19. If T is not ARD TYPE, it becomes the TYPE of the item descriptor
	// area of the ARD.
	mut tt := i64(target_type)
	if cn <= ard.count() {
		if target_type == sql_ard_type {
			tt = ard.record_int(cn, sql_desc_type)
		} else {
			ard.records[cn - 1][sql_desc_type] = i64(target_type)
		}
	} else if target_type == sql_ard_type {
		tt = sql_default
	}

	// - 21. If the TYPE is DEFAULT, use the type of the column (from the IRD).
	if tt == sql_default {
		ird := cli_descs[stmt.ird] or { return cli_error('HY010', 'function sequence error') }
		tt = ird.record_int(cn, sql_desc_type)
	}

	// - 22. The type must have a C data type (07002, dynamic SQL error —
	// using clause does not match target specifications).
	typ := c_type(i16(tt)) or {
		return cli_error('07002', 'using clause does not match target specifications')
	}

	return get_value(mut stmt, cn, row, column, typ, target_value, buffer_length, str_len_or_ind)
}

// get_value gets the value of a column, or its next piece, for GetData. For
// GetParamData, the column is an output parameter, and cn is its parameter
// number. The rule numbers are the General Rules of GetData.
fn get_value(mut stmt Stmt, cn int, row vsql.Row, column vsql.Column, typ vsql.SQLType, target_value voidptr, buffer_length i64, str_len_or_ind &SQLInteger) !i16 {
	// - 15.b, 25.a. Get the next piece of a character (or binary string)
	// value, as the same type.
	if stmt.fetched_column < 0 {
		afcn := -stmt.fetched_column
		stmt.fetched_column = afcn
		if cn == afcn {
			if typ != stmt.fetched_type {
				return cli_error('07009', 'invalid descriptor index')
			}

			return retrieve_piece(mut stmt, cn, target_value, buffer_length, str_len_or_ind)
		}
	}

	// - 26. Remember CN, the column that GetData reads now.
	value := row.get_column(column)!
	stmt.fetched_column = cn

	// - 27. A null value gives SQL NULL DATA in StrLen_or_Ind, which must not
	// be a null pointer.
	if value.is_null {
		if str_len_or_ind == unsafe { nil } {
			return cli_error('22002', 'null value, no indicator parameter')
		}
		unsafe {
			*str_len_or_ind = sql_null_data
		}
		return sql_success
	}

	// - 25.b.vi.2. The value is the result of CAST ( SV AS TDT ).
	tv := cast_value(stmt, value, column, typ)!

	// - 30.b.ii. The General Rules of 5.9, "Character string retrieval", get a
	// character value. The General Rules of 5.10, "Binary large object string
	// retrieval", get a binary string.
	if typ in [.is_varchar, .is_varbinary] {
		stmt.fetched_value = tv.string_value()
		stmt.fetched_length = 0
		stmt.fetched_type = typ
		return retrieve_piece(mut stmt, cn, target_value, buffer_length, str_len_or_ind)
	}

	// - 30.a. A number gives 0 (zero) in StrLen_or_Ind.
	if str_len_or_ind != unsafe { nil } {
		unsafe {
			*str_len_or_ind = 0
		}
	}

	assign_number(tv, typ, target_value)

	return sql_success
}

// retrieve_piece gets the remaining part of the fetched value, which starts at
// the fetched length.
fn retrieve_piece(mut stmt Stmt, cn int, target_value voidptr, buffer_length i64, str_len_or_ind &SQLInteger) !i16 {
	nts := stmt.fetched_type == .is_varchar && stmt.null_termination()
	if stmt.fetched_type == .is_varbinary {
		retrieve_octets(mut stmt.diag, target_value, stmt.fetched_value[stmt.fetched_length..],
			buffer_length, str_len_or_ind)!
	} else {
		retrieve_string(mut stmt.diag, nts, target_value, stmt.fetched_value[stmt.fetched_length..],
			buffer_length, str_len_or_ind, 4)!
	}

	// - 30.b.ii.4, 5. Move past the octets that GetData returned. If a part
	// of the value remains, a negative column number (-CN) shows that the
	// next GetData continues the value.
	stmt.fetched_length += int(if nts {
		buffer_length - 1
	} else {
		buffer_length
	})
	stmt.fetched_column = if stmt.fetched_length < stmt.fetched_value.len { -cn } else { cn }

	return stmt.diag.result()
}
