module libvsql

import vsql

// ISO/IEC 9075-3:2003, 6.53, RowCount
//
// This file contains RowCount, which returns the number of rows that a
// statement changed.
//
// The row count is the number of rows that the executed statement inserted,
// updated or deleted. For all other statements, it is 0 (zero), because ISO/IEC
// 9075-2 lets each implementation decide the value.

@[export: 'SQLRowCount']
fn sql_row_count(statement_handle SQLInteger, row_count &SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.i
	stmt.invoke(false) or { return stmt.diag.error(err) }

	// ISO/IEC 9075-3:2003, 6.53, RowCount, General Rules, 1 and 2: the
	// statement must be an executed statement.
	if !stmt.executed {
		return stmt.diag.error(cli_error('HY010', 'function sequence error'))
	}

	// ISO/IEC 9075-3:2003, 4.4.3, Null pointers: RowCount cannot be a null
	// pointer.
	if row_count == unsafe { nil } {
		return stmt.diag.error(cli_error('HY009', 'invalid use of null pointer'))
	}

	// ISO/IEC 9075-3:2003, 6.53, RowCount, General Rules, 3
	unsafe {
		*row_count = SQLInteger(stmt.row_count)
	}

	return sql_success
}

// row_count_of is the number of rows that an INSERT, UPDATE, DELETE or MERGE
// changed. This is the number at the end of its message (such as "INSERT 3").
// An INSERT, UPDATE or DELETE with a RETURNING (a vsql extension) has a row
// for each changed row in place of the message.
fn row_count_of(result vsql.Result, dynamic_function string) int {
	if result.msg == '' && dynamic_function in ['INSERT', 'UPDATE WHERE', 'DELETE WHERE'] {
		mut rows := result
		mut count := 0
		for _ in rows {
			count++
		}
		return count
	}

	for prefix in ['INSERT ', 'UPDATE ', 'DELETE ', 'MERGE '] {
		if result.msg.starts_with(prefix) {
			return result.msg.all_after(prefix).int()
		}
	}

	return 0
}
