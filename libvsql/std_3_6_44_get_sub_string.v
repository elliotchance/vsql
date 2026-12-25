module libvsql

// ISO/IEC 9075-3:2003, 6.44, GetSubString
//
// This file contains GetSubString, which gets a part of the value of a large
// object locator.
//
// The SQL/CLI has no large object locators. Only the C function of a custom
// function can get a locator, and it cannot call this routine (see
// custom_functions.v). Thus, a locator is never valid (General Rules, 5), and the rules after General Rule 5 never apply (see 8.2,
// "Additional conformance requirements for SQL/CLI", Note 72). GetFunctions
// reports that vsql does not support this routine.

@[export: 'SQLGetSubString']
fn sql_get_sub_string(statement_handle SQLInteger, locator_type i16, source_locator SQLInteger, from_position SQLInteger, for_length SQLInteger, target_type i16, target_value voidptr, buffer_length SQLInteger, string_length &SQLInteger, indicator_value &SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()
	stmt.invoke(false) or { return stmt.diag.error(err) }

	return stmt.diag.error(invalid_locator(stmt, locator_type, cli_error('HY024', 'invalid attribute value')))
}
