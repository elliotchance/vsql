module main

import encoding.utf8
import vsql

// ISO/IEC 9075-3:2003, 6.55, SetCursorName
//
// This file contains SetCursorName, which sets the cursor name of a statement.
//
// A cursor name is an <identifier>. Thus, a regular identifier is the same as
// its upper case, and two statements of a connection cannot have the same
// name. The cursor of a query has the name. Thus, a different statement of the
// connection can change the current row of the cursor with a positioned DELETE
// or UPDATE (WHERE CURRENT OF).

@[export: 'SQLSetCursorName']
fn sql_set_cursor_name(statement_handle SQLInteger, cursor_name &char, name_length i16) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()
	stmt.invoke(false) or { return stmt.diag.error(err) }

	return set_cursor_name(mut stmt, cursor_name, name_length) or { stmt.diag.error(err) }
}

fn set_cursor_name(mut stmt Stmt, cursor_name &char, name_length i16) !i16 {
	// ISO/IEC 9075-3:2003, 6.55, SetCursorName, General Rules, 1 and 2: the
	// statement must not have an open cursor.
	if stmt.cursor != none {
		return cli_error('24000', 'invalid cursor state')
	}

	// ISO/IEC 9075-3:2003, 4.4.3, Null pointers
	if cursor_name == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	// ISO/IEC 9075-3:2003, 6.55, SetCursorName, General Rules, 3-5: the
	// name cannot be empty, and must have only full characters.
	cv := vsql.c_input_string(cursor_name, i64(name_length))!
	if cv.len == 0 {
		return cli_error('HY090', 'invalid string length or buffer length')
	}
	if !utf8.validate_str(cv) {
		return cli_error('34000', 'invalid cursor name')
	}

	// ISO/IEC 9075-3:2003, 6.55, SetCursorName, General Rules, 6 and 7: if
	// the name is longer than the maximum length of an identifier (128
	// characters), truncate it and add the warning 01004.
	mut cn := cv.trim(' ')
	if cn.runes().len > 128 {
		cn = cn.runes()[..128].string()
		stmt.diag.warning('01004', 'string data, right truncation')
	}

	// ISO/IEC 9075-3:2003, 6.55, SetCursorName, General Rules, 8 and 9: CN
	// must be an <identifier>. The text of CN must not start with SQL_CUR or
	// SQLCUR, which are the start of the generated names. This check is case
	// sensitive, and it uses the name as you write it. Thus, you can use
	// sql_curx or "SQL_CURX" (a generated name is never the same as them, see
	// Stmt.name_of_cursor).
	//
	// CN must not be the cursor name of a different statement of the
	// connection. The check compares the names as identifiers (thus, c1 is the
	// same as "C1"). If not, a positioned DELETE or UPDATE cannot know which
	// cursor to use.
	if !is_identifier(cn) || cn.starts_with('SQL_CUR') || cn.starts_with('SQLCUR')
		|| stmt.cursor_name_in_use(cn) {
		return cli_error('34000', 'invalid cursor name')
	}

	// ISO/IEC 9075-3:2003, 6.55, SetCursorName, General Rules, 10: a cursor
	// always has the name of its statement. Thus, if the name changes,
	// destroy_cursor removes the closed cursor with the old name.
	if normalize_cursor_name(cn) != normalize_cursor_name(stmt.cursor_name) {
		stmt.destroy_cursor()
	}
	stmt.cursor_name = cn

	return stmt.diag.result()
}

// cursor_name_in_use is true if a different statement of the connection has a
// cursor name that identifies the same cursor as name.
fn (stmt &Stmt) cursor_name_in_use(name string) bool {
	normalized := normalize_cursor_name(name)
	for h, other in stmts {
		if h != stmt.handle && other.dbc == stmt.dbc && other.cursor_name != ''
			&& normalize_cursor_name(other.cursor_name) == normalized {
			return true
		}
	}

	return false
}

// normalize_cursor_name is the name of the cursor that a cursor name
// identifies. This is a delimited identifier without its quotes, or a regular
// identifier in upper case.
fn normalize_cursor_name(name string) string {
	if name.len > 1 && name.starts_with('"') && name.ends_with('"') {
		return name[1..name.len - 1].replace('""', '"')
	}

	return name.to_upper()
}
