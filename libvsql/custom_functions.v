module libvsql

import sync
import vsql

// Custom functions are not part of the SQL/CLI, so their routines start with
// VSQL instead of SQL. VSQLCreateFunction registers a C function as the body of
// a CREATE FUNCTION on an established connection (see
// vsql.Connection.create_function).
//
// Each time a statement calls the SQL function, libvsql calls the C function
// with a handle (a VSQLHFUNC) for the call. The C function uses the handle to:
//
// - Describe the arguments (VSQLDescribeArgument).
// - Get the arguments (VSQLGetArgument).
// - Set the result (VSQLSetResult).
// - Raise an exception condition (VSQLSetError).
//
// The handle is valid only until the C function returns.
//
// The routine that executes the statement calls the C function on the same
// thread. That routine still holds the mutex of the SQL-environment (see
// threads.v). Thus, the C function can use only the VSQL routines, which lock
// only cli_function_calls_mutex. A different routine with a handle of the same
// SQL-environment would wait for that mutex forever.

// CFunctionPtr is a VSQLFUNCTION.
type CFunctionPtr = fn (call SQLInteger, argument_count i16, user_data voidptr) i16

// A CFunction is a C function that VSQLCreateFunction registers. The closure
// that VSQLCreateFunction registers for it keeps it. Thus, it does not refer to
// the connection. A reference would stop the free of the connection, because
// vsql never frees a closure that is registered on a connection. return_type is
// the type of the result. vsql does not cast the result of a custom function,
// so set_result casts it to return_type.
//
// The C function gets an SQLINTEGER for a parameter that is AS LOCATOR, and
// returns one for RETURNS ... AS LOCATOR (see vsql.ExternalFunction). Thus,
// the type of such a parameter or result is INTEGER. locator_types has the
// locator type (SQL_BLOB_LOCATOR or SQL_CLOB_LOCATOR) of each parameter, or 0
// for a parameter that is not a locator. result_locator is the locator type of
// the result, or 0.
@[heap]
struct CFunction {
	dbc       i64
	func      CFunctionPtr = unsafe { nil }
	user_data voidptr
mut:
	param_types    []vsql.Type
	return_type    vsql.Type
	locator_types  []i16
	result_locator i16
}

// A FunctionCall is a call of a CFunction, while the C function runs. nts is
// the NULL TERMINATION of the SQL-environment. VSQLSetResult sets result. err
// is the exception condition that the call raises if the C function returns
// SQL_ERROR.
@[heap]
struct FunctionCall {
	args           []vsql.Value
	param_types    []vsql.Type
	return_type    vsql.Type
	locator_types  []i16
	result_locator i16
	nts            bool
mut:
	conn   &vsql.Connection = unsafe { nil }
	result ?vsql.Value
	err    IError = none
	diag   Diagnostics
}

// The calls that run now, by their handles. cli_function_calls_mutex protects them,
// not the cli_registry. The routine that executes the statement does not hold the
// cli_registry while the C function runs (see release).
__global cli_function_calls = map[i64]&FunctionCall{}
__global cli_function_calls_mutex = sync.new_mutex()
__global cli_last_function_call = i64(0)

@[export: 'VSQLCreateFunction']
fn vsql_create_function(connection_handle SQLInteger, statement &char, statement_length i16, func CFunctionPtr, user_data voidptr) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	mut dbc := cli_dbcs[i64(connection_handle)] or { return sql_invalid_handle }
	dbc.diag.clear()

	return create_function(mut dbc, statement, statement_length, func, user_data) or {
		dbc.diag.error(err)
	}
}

// create_function registers the C function as the body of the CREATE FUNCTION
// (see vsql.Connection.create_function).
fn create_function(mut dbc Dbc, statement &char, statement_length i16, func CFunctionPtr, user_data voidptr) !i16 {
	mut conn := dbc.conn or { return cli_error('08003', 'connection does not exist') }
	if statement == unsafe { nil } || func == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}
	text := input_string(statement, i64(statement_length))!

	mut f := &CFunction{
		dbc:       dbc.handle
		func:      func
		user_data: user_data
	}
	external := conn.create_function(text, fn [f] (_ vsql.FunctionContext, args []vsql.Value) !vsql.Value {
		return call_function(f, args)
	})!
	for i, typ in external.parameter_types {
		f.locator_types << locator_type(typ, external.parameter_locators[i])
		f.param_types << locator_or_type(typ, external.parameter_locators[i])
	}
	f.result_locator = locator_type(external.return_type, external.returns_locator)
	f.return_type = locator_or_type(external.return_type, external.returns_locator)

	return sql_success
}

// locator_type is the locator type of a large object type that is AS LOCATOR,
// or 0 if it is not a locator.
fn locator_type(typ vsql.Type, is_locator bool) i16 {
	if !is_locator {
		return 0
	}

	return if typ.typ == .is_blob { sql_blob_locator } else { sql_clob_locator }
}

// locator_or_type is INTEGER for a type that is AS LOCATOR (a locator is an
// SQLINTEGER), otherwise it is the type.
fn locator_or_type(typ vsql.Type, is_locator bool) vsql.Type {
	return if is_locator {
		vsql.Type{
			typ: .is_integer
		}
	} else {
		typ
	}
}

// call_function calls the C function with the arguments, and returns its
// result.
fn call_function(f &CFunction, args []vsql.Value) !vsql.Value {
	conn, nts := function_connection(f.dbc)!
	mut call := &FunctionCall{
		args:           args
		param_types:    f.param_types
		return_type:    f.return_type
		locator_types:  f.locator_types
		result_locator: f.result_locator
		nts:            nts
		conn:           conn
	}

	cli_function_calls_mutex.lock()
	h := new_routine_handle()
	cli_function_calls[h] = call
	cli_function_calls_mutex.unlock()

	rc := f.func(SQLInteger(h), i16(args.len), f.user_data)

	cli_function_calls_mutex.lock()
	cli_function_calls.delete(h)
	cli_function_calls_mutex.unlock()

	if rc == sql_success || rc == sql_success_with_info {
		return call.result or { vsql.new_null_value(f.return_type.typ) }
	}

	return routine_error(call.err)
}

// new_routine_handle is a handle for a function call or a table read that no
// other call or read uses. The caller must lock cli_function_calls_mutex.
fn new_routine_handle() i64 {
	for {
		cli_last_function_call = if cli_last_function_call >= max_i32 {
			1
		} else {
			cli_last_function_call + 1
		}
		if cli_last_function_call !in cli_function_calls && cli_last_function_call !in cli_table_reads {
			break
		}
	}

	return cli_last_function_call
}

// routine_error is the error that the statement fails with when a C function
// returns SQL_ERROR, which is the exception condition it raised. If the C
// function did not raise one with VSQLSetError (or a VSQL routine that failed),
// it is an external routine exception.
fn routine_error(err IError) IError {
	if err is none {
		return error_with_code('external routine exception', vsql.sqlstate_to_int('38000'))
	}

	// The statement raises the error, and gets the SQLSTATE from its code (see
	// Diagnostics.error).
	if err is CLIError {
		return error_with_code(err.message, vsql.sqlstate_to_int(err.sqlstate))
	}

	return err
}

// function_connection is the connection of the SQL-connection, and the NULL
// TERMINATION of its SQL-environment.
fn function_connection(h i64) !(&vsql.Connection, bool) {
	entry := enter(0, 0)
	defer {
		entry.leave()
	}
	dbc := cli_dbcs[h] or { return cli_error('08003', 'connection does not exist') }
	conn := dbc.conn or { return cli_error('08003', 'connection does not exist') }

	return conn, null_termination(dbc.env)
}

// find_call is the call that runs now with the handle, or none.
fn find_call(h SQLInteger) ?&FunctionCall {
	cli_function_calls_mutex.lock()
	defer {
		cli_function_calls_mutex.unlock()
	}

	return cli_function_calls[i64(h)] or { return none }
}

// fail makes the call raise the exception condition if the C function returns
// SQL_ERROR.
fn (mut call FunctionCall) fail(err IError) i16 {
	call.err = err

	return sql_error
}

@[export: 'VSQLGetArgument']
fn vsql_get_argument(call_handle SQLInteger, argument_number i16, target_type i16, target_value voidptr, buffer_length SQLInteger, str_len_or_ind &SQLInteger) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}
	mut call := find_call(call_handle) or { return sql_invalid_handle }
	call.diag.clear()

	return get_argument(mut call, argument_number, target_type, target_value, i64(buffer_length),
		str_len_or_ind) or { call.fail(err) }
}

// get_argument is GetData for an argument, which is converted to the target
// type in the same way. The target type of a locator can also be its locator
// type, which is an SQLINTEGER.
fn get_argument(mut call FunctionCall, argument_number i16, target_type_or_locator i16, target_value voidptr, buffer_length i64, str_len_or_ind &SQLInteger) !i16 {
	if argument_number < 1 || argument_number > call.args.len {
		return cli_error('07009', 'invalid descriptor index')
	}
	if target_value == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}
	target_type := locator_c_type(target_type_or_locator, call.locator_types[argument_number - 1])
	if target_type != sql_default && c_type(target_type) == none {
		return cli_error('HY003', 'invalid data type in application descriptor')
	}

	// SQL_DEFAULT is the type of the parameter, which must have a C data type.
	value := call.args[argument_number - 1]
	tt := if target_type == sql_default {
		data_type_code(call.param_types[argument_number - 1])
	} else {
		target_type
	}
	typ := c_type(tt) or {
		return cli_error('07002', 'using clause does not match target specifications')
	}

	if value.is_null {
		if str_len_or_ind == unsafe { nil } {
			return cli_error('22002', 'null value, no indicator parameter')
		}
		unsafe {
			*str_len_or_ind = sql_null_data
		}
		return sql_success
	}

	tv := cast_to_host_type(mut call.conn, value, value.typ.typ, typ)!

	// A string that does not fit is truncated with a warning. Its length is set
	// to the whole length, so you can retrieve it again with a larger buffer.
	if typ == .is_varchar {
		retrieve_string(mut call.diag, call.nts, unsafe { &char(target_value) }, tv.string_value(),
			buffer_length, str_len_or_ind, int(sizeof(SQLInteger)))!
		return call.diag.result()
	}
	if typ == .is_varbinary {
		retrieve_octets(mut call.diag, unsafe { &char(target_value) }, tv.string_value(), buffer_length,
			str_len_or_ind)!
		return call.diag.result()
	}

	if str_len_or_ind != unsafe { nil } {
		unsafe {
			*str_len_or_ind = 0
		}
	}
	assign_number(tv, typ, target_value)

	return sql_success
}

@[export: 'VSQLDescribeArgument']
fn vsql_describe_argument(call_handle SQLInteger, argument_number i16, data_type &i16, argument_size &SQLInteger, decimal_digits &i16) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}
	mut call := find_call(call_handle) or { return sql_invalid_handle }
	call.diag.clear()

	return describe_argument(call, argument_number, data_type, argument_size, decimal_digits) or {
		call.fail(err)
	}
}

// describe_argument is DescribeCol (without the name and nullability) for the
// type of a parameter of the function.
fn describe_argument(call &FunctionCall, argument_number i16, data_type &i16, argument_size &SQLInteger, decimal_digits &i16) !i16 {
	if argument_number < 1 || argument_number > call.param_types.len {
		return cli_error('07009', 'invalid descriptor index')
	}
	if data_type == unsafe { nil } || argument_size == unsafe { nil }
		|| decimal_digits == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	ird := Desc{
		records: [describe_type(call.param_types[argument_number - 1], '')]
	}
	typ := ird.record_int(1, sql_desc_type)
	locator := call.locator_types[argument_number - 1]
	unsafe {
		*data_type = if locator != 0 {
			locator
		} else {
			i16(concise_type_code(typ, ird.record_int(1, sql_desc_datetime_interval_code)))
		}
		*argument_size = SQLInteger(describe_column_size(&ird, 1))
		*decimal_digits = i16(if typ in [i64(sql_numeric), sql_decimal, sql_datetime, sql_interval] {
			ird.record_int(1, if typ in [i64(sql_datetime), sql_interval] {
				sql_desc_precision
			} else {
				sql_desc_scale
			})
		} else {
			0
		})
	}

	return sql_success
}

@[export: 'VSQLSetResult']
fn vsql_set_result(call_handle SQLInteger, value_type i16, value voidptr, str_len_or_ind SQLInteger) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}
	mut call := find_call(call_handle) or { return sql_invalid_handle }
	call.diag.clear()

	return set_result(mut call, value_type, value, i64(str_len_or_ind)) or { call.fail(err) }
}

// set_result sets the result to the value of a host variable. It casts the
// value to the return type, in the same way as a dynamic parameter (see
// BindParameter).
fn set_result(mut call FunctionCall, value_type i16, value voidptr, str_len_or_ind i64) !i16 {
	if str_len_or_ind == sql_null_data {
		call.result = vsql.new_null_value(call.return_type.typ)
		return sql_success
	}
	call.result = host_value(mut call.conn, locator_c_type(value_type, call.result_locator),
		value, str_len_or_ind, call.return_type)!

	return sql_success
}

// VSQLSetError also takes the handle of a table read (see virtual_tables.v).
// locator_c_type is SQL_INTEGER (the C type of a locator) if the type is the
// locator type of the argument or result, otherwise it is the type. locator is
// 0 when the argument or result is not a locator.
fn locator_c_type(typ i16, locator i16) i16 {
	return if locator != 0 && typ == locator { sql_integer } else { typ }
}

@[export: 'VSQLSetError']
fn vsql_set_error(handle SQLInteger, sqlstate &char, message &char, message_length i16) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}
	if mut read := find_table_read(handle) {
		state, text := routine_exception(sqlstate, message, i64(message_length)) or {
			return read.fail(err)
		}
		read.err = cli_error(state, text)
		return sql_success
	}
	mut call := find_call(handle) or { return sql_invalid_handle }
	call.diag.clear()

	state, text := routine_exception(sqlstate, message, i64(message_length)) or {
		return call.fail(err)
	}
	call.err = cli_error(state, text)

	return sql_success
}

// routine_exception is the SQLSTATE and message of an exception condition that
// a C function raises. The SQLSTATE cannot be in the classes of successful
// completion (00), warning (01) or no data (02).
fn routine_exception(sqlstate &char, message &char, message_length i64) !(string, string) {
	if sqlstate == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}
	state := unsafe { cstring_to_vstring(sqlstate) }
	if state.len != 5 || !state.bytes().all(it.is_digit() || (it >= `A` && it <= `Z`))
		|| state[..2] in ['00', '01', '02'] {
		return cli_error('HY024', 'invalid attribute value')
	}

	return state, input_string(message, message_length)!
}
