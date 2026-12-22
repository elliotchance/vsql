module libvsql

// ISO/IEC 9075-3:2003, 6.48, NumResultCols
//
// This file contains NumResultCols, which returns the number of result columns
// of a statement.

@[export: 'SQLNumResultCols']
fn sql_num_result_cols(statement_handle SQLInteger, column_count &i16) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.i
	stmt.invoke(false) or { return stmt.diag.error(err) }

	// ISO/IEC 9075-3:2003, 6.48, NumResultCols, General Rules, 1 and 2.a: the
	// statement must be a prepared statement or an executed statement.
	if !stmt.executed && stmt.prepared == none {
		return stmt.diag.error(cli_error('HY010', 'function sequence error'))
	}

	// ISO/IEC 9075-3:2003, 4.4.3, Null pointers: ColumnCount cannot be a
	// null pointer.
	if column_count == unsafe { nil } {
		return stmt.diag.error(cli_error('HY009', 'invalid use of null pointer'))
	}

	// ISO/IEC 9075-3:2003, 6.48, NumResultCols, General Rules, 2.b and 3:
	// ColumnCount is the TOP_LEVEL_COUNT of the IRD. It is zero for a
	// statement that is not a cursor specification.
	ird := cli_descs[stmt.ird] or { return sql_invalid_handle }
	unsafe {
		*column_count = i16(ird.header_int(sql_desc_top_level_count))
	}

	return sql_success
}
