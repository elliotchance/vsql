module main

// ISO/IEC 9075-3:2003, 6.42, GetSessionInfo
//
// This file contains GetSessionInfo, which reads the value of a
// <general value specification>, such as CURRENT_USER.
//
// An implicit ExecDirect selects the value, so the value is available only for
// the <general value specification>s that vsql supports. vsql does not support
// these values yet, so GetSessionInfo always raises the syntax error from
// ExecDirect.

// Codes from Table 29, "Codes and data types for session implementation
// information".
const sql_current_user = 47
const sql_current_default_transform_group = 20004
const sql_current_path = 20005
const sql_current_role = 20006
const sql_session_user = 20007
const sql_system_user = 20008

const session_info = {
	sql_current_user:                    'CURRENT_USER'
	sql_current_default_transform_group: 'CURRENT_DEFAULT_TRANSFORM_GROUP'
	sql_current_path:                    'CURRENT_PATH'
	sql_current_role:                    'CURRENT_ROLE'
	sql_session_user:                    'SESSION_USER'
	sql_system_user:                     'SYSTEM_USER'
}

@[export: 'SQLGetSessionInfo']
fn sql_get_session_info(connection_handle SQLInteger, info_type i16, info_value voidptr, buffer_length i16, string_length &i16) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	// ISO/IEC 9075-3:2003, 6.42, GetSessionInfo, General Rules, 1
	mut dbc := dbcs[i64(connection_handle)] or { return sql_invalid_handle }
	dbc.diag.clear()

	return get_session_info(mut dbc, i64(connection_handle), info_type, info_value, buffer_length,
		string_length) or { dbc.diag.error(err) }
}

fn get_session_info(mut dbc Dbc, h i64, info_type i16, info_value voidptr, buffer_length i16, string_length &i16) !i16 {
	// ISO/IEC 9075-3:2003, 6.42, GetSessionInfo, General Rules, 2: the
	// connection must be an established connection.
	if dbc.conn == none {
		return cli_error('08003', 'connection does not exist')
	}

	// ISO/IEC 9075-3:2003, 6.42, GetSessionInfo, General Rules, 3: if it is not
	// the current SQL-connection, GetSessionInfo makes it the current
	// SQL-connection (5.3, "Implicit set connection").
	implicit_set_connection(h)!

	// ISO/IEC 9075-3:2003, 6.42, GetSessionInfo, General Rules, 4-6: the
	// InfoType must be one of the codes in Table 29.
	gvs := session_info[int(info_type)] or {
		return cli_error('HY096', 'invalid information type')
	}

	// ISO/IEC 9075-3:2003, 6.42, GetSessionInfo, General Rules, 7-10: an
	// implicit ExecDirect on a statement handle that GetSessionInfo allocates
	// selects the value V (DISTINCT is the same as UNIQUE in the query of the
	// standard). If it raises an exception condition, GetSessionInfo returns it
	// on the connection handle.
	row := implicit_first_row(mut dbc.diag, h, 'SELECT DISTINCT ${gvs} FROM INFORMATION_SCHEMA.TABLES WHERE 1 = 1')!
	if row.len == 0 {
		return cli_error('HY000', 'no value')
	}
	value := row[0]

	// ISO/IEC 9075-3:2003, 4.4.3, Null pointers
	if info_value == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	// ISO/IEC 9075-3:2003, 6.42, GetSessionInfo, General Rules, 11 and 12
	retrieve_string(mut dbc.diag, null_termination(dbc.env), info_value, value.str(),
		buffer_length, string_length, 2)!

	return dbc.diag.result()
}
