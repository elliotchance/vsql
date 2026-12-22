module libvsql

// ISO/IEC 9075-3:2003, 6.46, MoreResults
//
// This file contains MoreResults, which moves a statement to its next result
// set, if there is one.
//
// A statement has only one result set, because there is no CALL that can
// return more. Thus, after MoreResults closes the cursor, there are no more
// result sets.

@[export: 'SQLMoreResults']
fn sql_more_results(statement_handle SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()
	stmt.invoke(false) or { return stmt.diag.error(err) }

	// ISO/IEC 9075-3:2003, 6.46, MoreResults, General Rules, 1 and 2: an
	// unexecuted statement has no more result sets.
	if !stmt.executed {
		return no_more_results(mut stmt.diag)
	}

	// ISO/IEC 9075-3:2003, 6.46, MoreResults, General Rules, 3: a statement
	// without a cursor is a function sequence error (vsql has no
	// implementation-defined rules for it).
	if !stmt.is_query {
		return stmt.diag.error(cli_error('HY010', 'function sequence error'))
	}

	// ISO/IEC 9075-3:2003, 6.46, MoreResults, General Rules, 4: close the
	// cursor. This also discards the fetched row.
	stmt.close_cursor()
	autocommit(mut stmt.diag, stmt.dbc, true) or { return stmt.diag.error(err) }

	// ISO/IEC 9075-3:2003, 6.46, MoreResults, General Rules, 5.b: there is
	// no other result set.
	return no_more_results(mut stmt.diag)
}

// no_more_results returns the completion condition 02001 (no data — no
// additional dynamic result sets returned).
fn no_more_results(mut diag Diagnostics) i16 {
	diag.add(DiagnosticRecord{
		sqlstate: '02001'
		msg:      'no additional dynamic result sets returned'
	})

	return diag.no_data()
}
