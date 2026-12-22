module libvsql

// ISO/IEC 9075-3:2003, 6.21, Fetch
//
// This file contains Fetch, which moves the cursor to the next rowset and puts
// its rows into the bound targets.
//
// Fetch puts the next rowset (of ARRAY_SIZE rows from the ARD) into the bound
// targets (see 5.8, "Implicit FETCH USING clause").

@[export: 'SQLFetch']
fn sql_fetch(statement_handle SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.i
	stmt.invoke(false) or { return stmt.diag.error(err) }

	return fetch(mut stmt, sql_fetch_next, 0) or { stmt.diag.error(err) }
}

// fetch puts the cursor on a rowset (for FetchScroll, or NEXT for Fetch), and
// puts the rows of the rowset into the bound targets.
fn fetch(mut stmt Stmt, orientation i16, offset i64) !i16 {
	// - 2. S must have an executed statement (HY010, CLI-specific condition —
	// function sequence error).
	if !stmt.executed {
		return cli_error('HY010', 'function sequence error')
	}

	// - 3. S must have an open cursor (24000, invalid cursor state).
	if stmt.cursor == none {
		return cli_error('24000', 'invalid cursor state')
	}

	ard := cli_descs[stmt.ard] or { return cli_error('HY010', 'function sequence error') }
	start, len, is_no_data := scroll(stmt.rows.len, int(ard.header_int(sql_desc_array_size)),
		stmt.rowset_start, stmt.rowset_len, orientation, offset)
	stmt.fetched = true
	stmt.fetched_column = 0
	if is_no_data {
		// A RELATIVE 0 that has no rowset does not change the position.
		if !(orientation == sql_fetch_relative && offset == 0) {
			stmt.rowset_start = start
			stmt.rowset_len = 0
		}
		stmt.position_cursor()
		return no_data()
	}
	stmt.rowset_start = start
	stmt.rowset_len = len

	// - 10, 13, 14. Put the cursor on the next rowset (see scroll), and put
	// its rows into the bound targets. The CURRENT OF POSITION becomes the
	// first row of the rowset again (see 4.4.6, "Statement attributes").
	stmt.current_of_position = 1
	stmt.position_cursor()

	// - 14.a.iv. 5.8, "Implicit FETCH USING clause", checks the bound
	// targets. If a bound target is not valid, the cursor stays on the new
	// rowset.
	targets := bound_targets(stmt)!

	return fetch_using(mut stmt, targets)
}
