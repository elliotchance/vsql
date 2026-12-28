module libvsql

// The routines of the "Testing" section of libvsql.h. Each one executes a
// statement and returns the result as text. They do not compare anything. The
// macros of the same names in libvsql.h compare the text, so they work with any
// test suite.
//
// The SQL-connection keeps the text until the next routine (see
// Dbc.test_text). Thus, the caller does not free it, also when a failed
// assertion returns from the test early.

const invalid_test_connection = 'invalid connection handle'

// VSQLTestValue returns the value of a query with one row and one column.
@[export: 'VSQLTestValue']
fn vsql_test_value(connection_handle SQLInteger, statement_text &char) &char {
	return test_text(connection_handle, statement_text, test_value)
}

// VSQLTestRow returns the row of a query with one row.
@[export: 'VSQLTestRow']
fn vsql_test_row(connection_handle SQLInteger, statement_text &char) &char {
	return test_text(connection_handle, statement_text, test_row)
}

// VSQLTestRows returns the rows of a query, with a line for each row.
@[export: 'VSQLTestRows']
fn vsql_test_rows(connection_handle SQLInteger, statement_text &char) &char {
	return test_text(connection_handle, statement_text, test_rows)
}

// VSQLTestError returns the SQLSTATE of a statement that fails, or 00000
// (successful completion) if it does not fail.
@[export: 'VSQLTestError']
fn vsql_test_error(connection_handle SQLInteger, statement_text &char) &char {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	mut dbc := cli_dbcs[i64(connection_handle)] or { return &char(invalid_test_connection.str) }
	rc := vsql_exec_direct(connection_handle, statement_text, unsafe { nil })
	dbc.test_text = if rc == sql_error { dbc.diag.records[0].sqlstate } else { '00000' }

	return &char(dbc.test_text.str)
}

// test_text executes a statement, and returns the text that format makes from
// its result. If the statement fails, it is the error, in the format of the SQL
// tests (see vsql/sql_test.v).
fn test_text(connection_handle SQLInteger, statement_text &char, format fn (&Stmt) !string) &char {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	mut dbc := cli_dbcs[i64(connection_handle)] or { return &char(invalid_test_connection.str) }
	sh := SQLInteger(0)
	rc := vsql_exec_direct(connection_handle, statement_text, &sh)
	dbc.test_text = if stmt := cli_stmts[i64(sh)] {
		format(stmt) or { err.msg() }
	} else {
		'error ${dbc.diag.records[0].sqlstate}: ${dbc.diag.records[0].msg}'
	}
	if rc != sql_error {
		sql_free_handle(sql_handle_stmt, sh)
	}

	return &char(dbc.test_text.str)
}

fn test_value(stmt &Stmt) !string {
	columns := if cursor := stmt.cursor { cursor.columns } else { [] }
	if stmt.rows.len != 1 || columns.len != 1 {
		return error('expected 1 row and 1 column, but there are ${stmt.rows.len} rows and ${columns.len} columns')
	}

	return stmt.rows[0].get_column(columns[0])!.str()
}

fn test_row(stmt &Stmt) !string {
	if stmt.rows.len != 1 {
		return error('expected 1 row, but there are ${stmt.rows.len} rows')
	}

	return test_rows(stmt)!
}

// test_rows has the same format as the rows of the SQL tests, such as
// "COL1: hello COL2: 5".
fn test_rows(stmt &Stmt) !string {
	columns := if cursor := stmt.cursor { cursor.columns } else { [] }
	mut lines := []string{}
	for row in stmt.rows {
		mut values := []string{}
		for column in columns {
			values << '${column.name.sub_entity_name}: ${row.get_column(column)!.str()}'
		}
		lines << values.join(' ').trim_space()
	}

	return lines.join('\n')
}
