module main

import vsql

// ISO/IEC 9075-3:2003, 6.9, ColAttribute
//
// This file contains ColAttribute, which returns the value of one field of the
// item descriptor area of a column of a result.

@[export: 'SQLColAttribute']
fn sql_col_attribute(statement_handle SQLInteger, column_number i16, field_identifier i16, character_attribute &char, buffer_length i16, string_length &i16, numeric_attribute &SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.i
	stmt.invoke(false) or { return stmt.diag.error(err) }

	return col_attribute(mut stmt, column_number, field_identifier, character_attribute,
		buffer_length, string_length, numeric_attribute) or { stmt.diag.error(err) }
}

fn col_attribute(mut stmt Stmt, column_number i16, fi i16, character_attribute &char, buffer_length i16, string_length &i16, numeric_attribute &SQLInteger) !i16 {
	// - 2. The application must prepare or execute the statement first
	// (HY010, CLI-specific condition — function sequence error).
	if !stmt.executed && stmt.prepared == none {
		return cli_error('HY010', 'function sequence error')
	}

	// - 3. N is the TOP_LEVEL_COUNT of the IRD.
	ird := descs[stmt.ird] or { return cli_error('HY010', 'function sequence error') }
	n := ird.header_int(sql_desc_top_level_count)

	// - 5. FieldIdentifier must be a code from Table 20 (HY091, CLI-specific
	// condition — invalid descriptor field identifier).
	info := desc_fields[fi] or { return cli_error('HY091', 'invalid descriptor field identifier') }

	// - 9, 10. For an item field, the statement must have result columns
	// (07005, dynamic SQL error — prepared statement not a cursor
	// specification). The column number must be at least 1 (one), also for a
	// header field (07009, dynamic SQL error — invalid descriptor index). A
	// column number after the last column gives no data.
	if !info.header && n == 0 {
		return cli_error('07005', 'prepared statement not a cursor specification')
	}
	if column_number < 1 {
		return cli_error('07009', 'invalid descriptor index')
	}
	if column_number > n {
		return no_data()
	}
	rn := if info.header { 0 } else { int(column_number) }

	// - 12. ColAttribute gets the information from the IRD with an implicit
	// GetDescField. A TYPE is the concise code (with a code for each datetime
	// and interval type).
	mut v := desc_field_value(ird, rn, fi)!
	if fi == sql_desc_type {
		v = DescValue(vsql.c_concise_type_code(ird.record_int(rn, sql_desc_type), ird.record_int(rn,
			sql_desc_datetime_interval_code)))
	}
	if info.kind == .string {
		write_desc_field(mut stmt.diag, stmt.null_termination(), fi, v, character_attribute,
			buffer_length, string_length, 2, false)!
	} else {
		write_desc_field(mut stmt.diag, stmt.null_termination(), fi, v, numeric_attribute,
			0, unsafe { nil }, 0, true)!
	}

	return stmt.diag.result()
}
