module main

import vsql

// Custom functions are not part of the SQL/CLI, so their routines start with
// VSQL instead of SQL. VSQLCreateFunction registers a C function as the body of
// a CREATE FUNCTION on an established connection (see
// vsql.Connection.create_function).
//
// Each time a statement calls the SQL function, vsql calls the C function with
// a handle (a VSQLHFUNC) for the call. The C function uses the handle to:
//
// - Describe the arguments (VSQLDescribeArgument).
// - Get the arguments (VSQLGetArgument).
// - Set the result (VSQLSetResult).
// - Raise an exception condition (VSQLSetError).
//
// The handle is valid only until the C function returns.
//
// vsql has these routines (see c_routines.v in vsql). This file exports them
// from the library. The handle of a connection is the handle of its
// SQL-connection (see Connect).
//
// The routine that executes the statement calls the C function on the same
// thread. That routine still holds the mutex of the SQL-environment (see
// threads.v). Thus, the C function can use only the VSQL routines, which do
// not lock it. A different routine with a handle of the same SQL-environment
// would wait for that mutex forever.

@[export: 'VSQLCreateFunction']
fn vsql_create_function(connection_handle i32, statement &char, statement_length i16, func vsql.CFunctionPtr, user_data voidptr) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	mut dbc := dbcs[i64(connection_handle)] or { return sql_invalid_handle }
	dbc.diag.clear()

	vsql.c_create_function(dbc.handle, statement, statement_length, func, user_data) or {
		return dbc.diag.error(err)
	}

	return sql_success
}

@[export: 'VSQLGetArgument']
fn vsql_get_argument(call_handle i32, argument_number i16, target_type i16, target_value voidptr, buffer_length i32, str_len_or_ind &i32) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}

	return vsql.c_get_argument(call_handle, argument_number, target_type, target_value,
		buffer_length, str_len_or_ind)
}

@[export: 'VSQLDescribeArgument']
fn vsql_describe_argument(call_handle i32, argument_number i16, data_type &i16, argument_size &i32, decimal_digits &i16) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}

	return vsql.c_describe_argument(call_handle, argument_number, data_type, argument_size,
		decimal_digits)
}

@[export: 'VSQLSetResult']
fn vsql_set_result(call_handle i32, value_type i16, value voidptr, str_len_or_ind i32) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}

	return vsql.c_set_result(call_handle, value_type, value, str_len_or_ind)
}

// VSQLSetError also takes the handle of a table read (see virtual_tables.v).
@[export: 'VSQLSetError']
fn vsql_set_error(handle i32, sqlstate &char, message &char, message_length i16) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}

	return vsql.c_set_error(handle, sqlstate, message, message_length)
}
