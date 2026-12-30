module libvsql

import vsql

// ISO/IEC 9075-3:2003, 6.50, Prepare
//
// This file contains Prepare, which prepares a statement to execute later.
//
// Prepare parses the statement and finds the tables and columns that it uses
// (see vsql.PreparedStmt.resolve_names). Thus, Prepare returns a syntax error,
// or the error for a table that does not exist. Only Execute returns the other
// errors. ExecDirect returns all of the errors, because it also executes the
// statement.
//
// The position of each dynamic parameter in the statement gives its data type.
// If vsql cannot find the data type (such as in "? + ?"), it is a syntax error
// (General Rules 7.c and 8). The IPD describes each dynamic parameter. The IRD
// describes the result columns of a query, if vsql can know them before the
// query executes.
//
// vsql makes the cursor name of a query when it is first necessary (General
// Rules 12.b, see Stmt.get_cursor_name). A prepared statement stays valid in
// later SQL-transactions (General Rules 14, which is
// implementation-dependent).

@[export: 'SQLPrepare']
fn sql_prepare(statement_handle SQLInteger, statement_text &char, text_length SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()

	return prepare(mut stmt, statement_text, text_length) or { stmt.diag.error(err) }
}

fn prepare(mut stmt Stmt, statement_text &char, text_length SQLInteger) !i16 {
	stmt.invoke(false)!

	// - 2 to 7. The same as ExecDirect. An error here does not change the
	// prepared statement or the cursor of S.
	p := preparable_statement(mut stmt, statement_text, text_length)!
	mut prepared := prepare_statement(mut stmt, p)!
	db_resolve_names(mut prepared)!

	// - 10. Remove the prepared statement, the cursor, the select source and
	// the executed statement of S, if there are any.
	stmt.prepared = none
	stmt.executed = false
	stmt.destroy_cursor()

	// - 11. P becomes the prepared statement of S.
	stmt.prepared = prepared
	stmt.prepared_function = stmt.diag.dynamic_function
	stmt.prepared_function_code = stmt.diag.dynamic_function_code

	// - 13. Describe the statement (see 5.5, "Implicit DESCRIBE USING
	// clause"), with a NULL for each dynamic parameter. Some dynamic
	// parameters do not have a known type until they have a value (see
	// describe_parameters). For such a parameter, use the type of the IPD, if
	// the IPD has a type for it.
	mut conn := stmt_connection(stmt)!
	parameters := prepared.call_parameters() or { []vsql.CallParameter{} }
	describe_parameters(stmt, prepared, parameters, conn.current_catalog_name())
	ipd := cli_descs[stmt.ipd] or { return cli_error('HY010', 'function sequence error') }
	mut params := map[string]vsql.Value{}
	for i in 1 .. prepared.dynamic_parameter_count() + 1 {
		typ := if i <= ipd.count() && ipd.is_consistent(ipd.records[i - 1]) {
			ipd_type(ipd, i)
		} else {
			vsql.Type{
				typ: .is_varchar
			}
		}
		params['?${i}'] = vsql.new_null_value(typ.typ)
	}
	// The columns of a CALL are its output parameters, which are not result
	// columns.
	columns := if stmt.diag.dynamic_function == 'CALL' {
		[]vsql.Column{}
	} else {
		prepared.columns(params) or { []vsql.Column{} }
	}
	describe(stmt, mut conn, columns)

	return sql_success
}
