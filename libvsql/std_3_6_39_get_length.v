module libvsql

// ISO/IEC 9075-3:2003, 6.39, GetLength
//
// This file contains GetLength, which gets the length of the value of a large
// object locator.
//
// The SQL/CLI has no large object locators. Only the C function of a custom
// function can get a locator, and it cannot call this routine (see
// custom_functions.v). Thus, a locator is never valid (General Rules, 5), and the rules after General Rule 5 never apply (see 8.2,
// "Additional conformance requirements for SQL/CLI", Note 72). GetFunctions
// reports that vsql does not support this routine.

@[export: 'SQLGetLength']
fn sql_get_length(statement_handle SQLInteger, locator_type i16, locator SQLInteger, string_length &SQLInteger, indicator_value &SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()
	stmt.invoke(false) or { return stmt.diag.error(err) }

	return stmt.diag.error(invalid_locator(stmt, locator_type, cli_error('HY024', 'invalid attribute value')))
}

// invalid_locator is the exception condition that GetLength, GetPosition and
// GetSubString return:
//
// ISO/IEC 9075-3:2003, 6.39, GetLength, General Rules, 2, 3 and 5
// ISO/IEC 9075-3:2003, 6.41, GetPosition, General Rules, 2, 3 and 5
// ISO/IEC 9075-3:2003, 6.44, GetSubString, General Rules, 2, 3 and 5
//
// type_error is the exception condition for a LocatorType that is not a
// locator type. Each routine has a different exception condition for it.
fn invalid_locator(stmt &Stmt, locator_type i16, type_error IError) IError {
	// - 2. S must not have a prepared statement (HY010, CLI-specific
	// condition — function sequence error). A statement that ExecDirect
	// executed is also a prepared statement here, as it is for the NEST
	// DESCRIPTOR attribute of SetStmtAttr.
	if stmt.executed || stmt.prepared != none {
		return cli_error('HY010', 'function sequence error')
	}

	// - 3. LocatorType must be a locator type (SQL_CLOB_LOCATOR or
	// SQL_BLOB_LOCATOR).
	if locator_type != sql_clob_locator && locator_type != sql_blob_locator {
		return type_error
	}

	// - 5. The Large Object locator must be valid (0F001, locator exception —
	// invalid specification). There are no valid locators.
	return cli_error('0F001', 'invalid specification')
}
