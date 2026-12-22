module libvsql

// ISO/IEC 9075-3:2003, 6.28, GetConnectAttr
//
// This file contains GetConnectAttr, which reads an attribute of an
// SQL-connection.

// Codes from Table 16, "Codes used for connection attributes".
const sql_attr_auto_ipd = 10001
const sql_attr_savepoint_name = 10027

@[export: 'SQLGetConnectAttr']
fn sql_get_connect_attr(connection_handle SQLInteger, attribute SQLInteger, value voidptr, buffer_length SQLInteger, string_length &SQLInteger) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	// ISO/IEC 9075-3:2003, 6.28, GetConnectAttr, General Rules, 1
	mut dbc := cli_dbcs[i64(connection_handle)] or { return sql_invalid_handle }
	dbc.diag.clear()

	return get_connect_attr(mut dbc, attribute, value, buffer_length, string_length) or {
		dbc.diag.error(err)
	}
}

fn get_connect_attr(mut dbc Dbc, attribute SQLInteger, value voidptr, buffer_length SQLInteger, string_length &SQLInteger) !i16 {
	// ISO/IEC 9075-3:2003, 6.28, GetConnectAttr, General Rules, 2 and 3: the
	// attribute must be one of the codes in Table 16 (or AUTOCOMMIT, or one of
	// the options in connection_options.v).
	if attribute !in [sql_attr_auto_ipd, sql_attr_savepoint_name, sql_attr_autocommit]
		&& !is_connection_option(attribute) {
		return cli_error('HY092', 'invalid attribute identifier')
	}

	// ISO/IEC 9075-3:2003, 4.4.3, Null pointers
	if value == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	// ISO/IEC 9075-3:2003, 6.28, GetConnectAttr, General Rules, 4: for
	// POPULATE IPD, the connection must be an established connection. Prepare
	// always populates the IPD with the data type of each dynamic parameter
	// (see describe_parameters).
	if attribute == sql_attr_auto_ipd {
		if dbc.conn == none {
			return cli_error('08003', 'connection does not exist')
		}
		unsafe {
			*&SQLInteger(value) = sql_true
		}
		return sql_success
	}

	// AUTOCOMMIT is an implementation-defined INTEGER attribute, see
	// autocommit.v (ISO/IEC 9075-3:2003, 6.28, GetConnectAttr, General
	// Rules, 6.a).
	if attribute == sql_attr_autocommit {
		unsafe {
			*&SQLInteger(value) = if dbc.autocommit {
				sql_autocommit_on
			} else {
				sql_autocommit_off
			}
		}
		return sql_success
	}

	if is_connection_option(attribute) {
		unsafe {
			*&SQLInteger(value) = SQLInteger(connection_option(dbc, attribute))
		}
		return sql_success
	}

	// ISO/IEC 9075-3:2003, 6.28, GetConnectAttr, General Rules, 5
	retrieve_string(mut dbc.diag, null_termination(dbc.env), value, dbc.savepoint_name,
		buffer_length, string_length, 4)!

	return dbc.diag.result()
}
