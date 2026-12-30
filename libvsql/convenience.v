module libvsql

// VSQLConnect, VSQLDisconnect, VSQLExecDirect, VSQLExecute and VSQLGetData are
// short forms of the SQL/CLI routines, and are not part of the SQL/CLI. Each one
// calls the SQL/CLI routines that its description in libvsql.h shows. It
// allocates and frees the handles, and selects the defaults that most programs
// need.
//
// The caller possibly does not have a handle of the SQL-statement. Thus, a
// routine puts the conditions in the diagnostics area of the SQL-connection.

@[export: 'VSQLConnect']
fn vsql_connect(connection_handle &SQLInteger, server_name &char) i16 {
	entry := enter(0, 0)
	defer {
		entry.leave()
	}
	if connection_handle == unsafe { nil } {
		return sql_error
	}

	env := SQLInteger(0)
	sql_alloc_handle(sql_handle_env, 0, &env)
	sql_alloc_handle(sql_handle_dbc, env, connection_handle)
	h := unsafe { *connection_handle }
	mut dbc := cli_dbcs[i64(h)] or { return sql_error }
	dbc.owns_env = true
	dbc.autocommit = true

	return sql_connect(h, server_name, sql_nts, unsafe { nil }, 0, unsafe { nil }, 0)
}

// VSQLDisconnect also frees an SQL-connection that is not established, such as
// after VSQLConnect failed.
@[export: 'VSQLDisconnect']
fn vsql_disconnect(connection_handle SQLInteger) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	dbc := cli_dbcs[i64(connection_handle)] or { return sql_invalid_handle }
	if dbc.conn != none && sql_disconnect(connection_handle) == sql_error {
		return sql_error
	}

	return sql_free_handle(sql_handle_dbc, connection_handle)
}

@[export: 'VSQLExecDirect']
fn vsql_exec_direct(connection_handle SQLInteger, statement_text &char, statement_handle &SQLInteger) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	set_zero(statement_handle, sql_success)
	sh := SQLInteger(0)
	mut rc := sql_alloc_handle(sql_handle_stmt, connection_handle, &sh)
	if rc != sql_success {
		return rc
	}
	rc = sql_exec_direct(sh, statement_text, sql_nts)

	return finish_stmt(sh, rc, statement_handle)
}

@[export: 'VSQLExecute']
fn vsql_execute(connection_handle SQLInteger, statement_text &char, parameter_count SQLInteger, parameters &&char, statement_handle &SQLInteger) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	set_zero(statement_handle, sql_success)
	sh := SQLInteger(0)
	mut rc := sql_alloc_handle(sql_handle_stmt, connection_handle, &sh)
	if rc != sql_success {
		return rc
	}

	rc = sql_prepare(sh, statement_text, sql_nts)
	null_data := SQLInteger(sql_null_data)
	count := if parameters == unsafe { nil } { 0 } else { int(parameter_count) }
	for i := 0; i < count && rc != sql_error; i++ {
		// A null pointer is NULL. The data pointer of a bound parameter cannot be
		// a null pointer (see parameter_values).
		s := unsafe { parameters[i] }
		is_null := s == unsafe { nil }
		value := if is_null { &char(c'') } else { s }
		rc = sql_bind_parameter(sh, i16(i + 1), sql_param_mode_in, sql_char, sql_varchar,
			SQLInteger(int_max(unsafe { vstrlen_char(value) }, 1)), 0, value, 0, if is_null {
				&null_data
			} else {
				unsafe { nil }
			})
	}
	if rc != sql_error {
		rc = sql_execute(sh)
	}
	rc = finish_stmt(sh, rc, statement_handle)

	// The caller can free the strings now. If finish_stmt freed the
	// SQL-statement, this does nothing.
	sql_free_stmt(sh, sql_unbind_parameters)

	return rc
}

@[export: 'VSQLGetData']
fn vsql_get_data(connection_handle SQLInteger, statement_text &char, target_type i16, target_value voidptr, buffer_length SQLInteger, str_len_or_ind &SQLInteger) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	sh := SQLInteger(0)
	mut rc := sql_alloc_handle(sql_handle_stmt, connection_handle, &sh)
	if rc != sql_success {
		return rc
	}
	rc = sql_exec_direct(sh, statement_text, sql_nts)
	if rc != sql_error {
		rc = sql_fetch(sh)
	}
	if rc != sql_error && rc != sql_no_data {
		rc = sql_get_data(sh, 1, target_type, target_value, buffer_length, str_len_or_ind)
	}

	return finish_stmt(sh, rc, unsafe { nil })
}

// finish_stmt ends a routine that allocated an SQL-statement, and returns its
// return code. The caller gets the SQL-statement if there was no error and it has
// a variable for the handle. If not, finish_stmt frees the SQL-statement, as
// FreeHandle does. The free can end the SQL-transaction, which can fail. Thus,
// finish_stmt copies the conditions to the SQL-connection after that.
fn finish_stmt(sh SQLInteger, return_code i16, statement_handle &SQLInteger) i16 {
	mut rc := return_code
	mut stmt := cli_stmts[i64(sh)] or { return sql_invalid_handle }
	mut dbc := cli_dbcs[stmt.dbc] or { return sql_invalid_handle }
	if rc != sql_error && statement_handle != unsafe { nil } {
		unsafe {
			*statement_handle = sh
		}
	} else {
		stmt.destroy_cursor()
		autocommit(mut stmt.diag, stmt.dbc, true) or { rc = stmt.diag.error(err) }
		free_stmt(stmt.handle)
	}
	dbc.diag = Diagnostics{
		...stmt.diag
		records: stmt.diag.records.clone()
	}

	return rc
}
