module libvsql

// ISO/IEC 9075-3:2003, 6.41, GetPosition
//
// This file contains GetPosition, which finds a string in the value of a large
// object locator.
//
// The SQL/CLI has no large object locators. Only the C function of a custom
// function can get a locator, and it cannot call this routine (see
// custom_functions.v). Thus, a locator is never valid (General Rules, 5), and the rules after General Rule 5 never apply (see 8.2,
// "Additional conformance requirements for SQL/CLI", Note 72). GetFunctions
// reports that vsql does not support this routine.

@[export: 'SQLGetPosition']
fn sql_get_position(statement_handle SQLInteger, locator_type i16, source_locator SQLInteger, search_locator SQLInteger, search_literal &char, search_literal_length SQLInteger, from_position SQLInteger, located_at &SQLInteger, indicator_value &SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()
	stmt.invoke(false) or { return stmt.diag.error(err) }

	// - 3. A LocatorType that is not a locator type is an invalid attribute
	// identifier. For GetLength and GetSubString, it is an invalid attribute
	// value.
	return stmt.diag.error(invalid_locator(stmt, locator_type, cli_error('HY092', 'invalid attribute identifier')))
}
