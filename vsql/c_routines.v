module vsql

import sync

// A C program registers a C function as the body of a custom function
// (Connection.create_function) or as the rows of a virtual table
// (Connection.create_virtual_table). This file is the C side of both. The
// VSQL routines of libvsql.h (such as VSQLCreateFunction and VSQLGetArgument)
// are these functions: libvsql exports them.
//
// A C function does not get a connection. It gets handles, which are numbers:
//
// - The handle of a connection, to register a function or a virtual table. In
//   libvsql, it is the handle of the SQL-connection (an SQLHDBC). See
//   c_attach.
// - The handle of a call (a VSQLHFUNC), each time that a statement calls the
//   function. The C function uses it to describe and get the arguments, set
//   the result, or raise an exception condition.
// - The handle of a read (a VSQLHTABLE), each time that vsql calls the C
//   function for the next rows of a virtual table. The C function uses it to
//   set the columns of a row, add the row, end the table, or raise an
//   exception condition.
//
// The handle of a call or a read is valid only until the C function returns.
// The C function runs during the statement, on the same thread, so it can use
// only these routines.

// CFunctionPtr is a VSQLFUNCTION.
pub type CFunctionPtr = fn (call i32, argument_count i16, user_data voidptr) i16

// CTableFunctionPtr is a VSQLTABLEFUNCTION.
pub type CTableFunctionPtr = fn (table i32, batch i32, user_data voidptr) i16

// A CConnection is a connection that has a handle. nts is the NULL
// TERMINATION of its SQL-environment, which cannot change while the
// SQL-environment has an SQL-connection (SetEnvAttr).
struct CConnection {
mut:
	conn &Connection = unsafe { nil }
	nts  bool
}

// A CFunction is a C function that c_create_function registers. The closure
// that it registers keeps it. Thus, it does not refer to the connection (it
// keeps the handle). A reference would stop the free of the connection,
// because vsql never frees a closure that is registered on a connection.
// return_type is the type of the result. vsql does not cast the result of a
// custom function, so c_set_result casts it to return_type.
@[heap]
struct CFunction {
	connection i64
	func       CFunctionPtr = unsafe { nil }
	user_data  voidptr
mut:
	param_types []Type
	return_type Type
}

// A CFunctionCall is a call of a CFunction, while the C function runs.
// c_set_result sets result. err is the exception condition that the call
// raises if the C function returns SQL_ERROR.
@[heap]
struct CFunctionCall {
	args        []Value
	param_types []Type
	return_type Type
	nts         bool
mut:
	conn   &Connection = unsafe { nil }
	result ?Value
	err    IError = none
}

// A CVirtualTable is a C function that c_create_virtual_table registers. Like
// a CFunction, it does not refer to the connection. column_types are the types
// of the columns, which c_read_table sets the first time that a statement
// reads the table.
@[heap]
struct CVirtualTable {
	connection i64
	func       CTableFunctionPtr = unsafe { nil }
	user_data  voidptr
mut:
	column_types []Type
}

// A CTableRead is a call of a CVirtualTable, while the C function runs. row is
// the row that the C function sets, and c_add_row adds. A column that the C
// function does not set is NULL.
@[heap]
struct CTableRead {
	column_types []Type
mut:
	conn  &Connection   = unsafe { nil }
	table &VirtualTable = unsafe { nil }
	row   []Value
	done  bool
	err   IError = none
}

// CRoutines are the handles of the program. mutex protects them. A call and a
// read never have the same handle (see new_routine_handle), so c_set_error can
// find which one it is. batches is the batch number of each read of a virtual
// table that is not complete, by the VirtualTable that vsql reads into (which
// is the same for each call of a read).
@[heap]
struct CRoutines {
mut:
	mutex        &sync.Mutex = sync.new_mutex()
	connections  map[i64]CConnection
	calls        map[i64]&CFunctionCall
	reads        map[i64]&CTableRead
	batches      map[voidptr]int
	last_routine i64
}

// c_routines_state is not a global, so that a program does not need
// -enable-globals.
const c_routines_state = &CRoutines{}

fn c_routines() &CRoutines {
	return unsafe { c_routines_state }
}

// c_attach gives the connection a handle. nts is the NULL TERMINATION of the
// SQL-environment. Connection.close removes the handle.
pub fn (mut conn Connection) c_attach(handle i64, nts bool) {
	// A connection has one handle.
	conn.c_detach()
	mut state := c_routines()
	state.mutex.lock()
	state.connections[handle] = CConnection{
		conn: conn
		nts:  nts
	}
	state.mutex.unlock()
	conn.c_handle = handle
}

// c_detach removes the handle of the connection, if it has one.
fn (mut conn Connection) c_detach() {
	if conn.c_handle == 0 {
		return
	}
	mut state := c_routines()
	state.mutex.lock()
	state.connections.delete(conn.c_handle)
	state.mutex.unlock()
	conn.c_handle = 0
}

// c_connection is the connection of a handle, and its NULL TERMINATION.
fn c_connection(handle i64) !(&Connection, bool) {
	mut state := c_routines()
	state.mutex.lock()
	defer {
		state.mutex.unlock()
	}
	c := state.connections[handle] or { return c_error('08003', 'connection does not exist') }

	return c.conn, c.nts
}

// new_routine_handle is a handle for a call or a read that no other call or
// read uses. The caller must lock the mutex.
fn (mut state CRoutines) new_routine_handle() i64 {
	for {
		state.last_routine = if state.last_routine >= max_i32 { 1 } else { state.last_routine + 1 }
		if state.last_routine !in state.calls && state.last_routine !in state.reads {
			break
		}
	}

	return state.last_routine
}

// c_routine_error is the error that the statement fails with when a C function
// returns SQL_ERROR, which is the exception condition it raised. If the C
// function did not raise one with c_set_error (or a routine that failed), it
// is an external routine exception.
fn c_routine_error(err IError) IError {
	if err is none {
		return c_error('38000', 'external routine exception')
	}

	return err
}

// c_create_function registers the C function as the body of the CREATE
// FUNCTION, on the connection of the handle (see Connection.create_function).
// Each time a statement calls the SQL function, vsql calls the C function
// with the handle of the call.
pub fn c_create_function(connection i64, statement &char, statement_length i16, func CFunctionPtr, user_data voidptr) ! {
	mut conn, _ := c_connection(connection)!
	if statement == unsafe { nil } || func == unsafe { nil } {
		return c_error('HY009', 'invalid use of null pointer')
	}
	text := c_input_string(statement, i64(statement_length))!

	mut f := &CFunction{
		connection: connection
		func:       func
		user_data:  user_data
	}
	external := conn.create_function(text, fn [f] (_ FunctionContext, args []Value) !Value {
		return c_call_function(f, args)
	})!
	f.param_types = external.parameter_types
	f.return_type = external.return_type
}

// c_call_function calls the C function with the arguments, and returns its
// result.
fn c_call_function(f &CFunction, args []Value) !Value {
	conn, nts := c_connection(f.connection)!
	mut call := &CFunctionCall{
		args:        args
		param_types: f.param_types
		return_type: f.return_type
		nts:         nts
		conn:        conn
	}

	mut state := c_routines()
	state.mutex.lock()
	h := state.new_routine_handle()
	state.calls[h] = call
	state.mutex.unlock()

	rc := f.func(i32(h), i16(args.len), f.user_data)

	state.mutex.lock()
	state.calls.delete(h)
	state.mutex.unlock()

	if rc == cli_success || rc == cli_success_with_info {
		return call.result or { new_null_value(f.return_type.typ) }
	}

	return c_routine_error(call.err)
}

// c_find_call is the call that runs now with the handle, or none.
fn c_find_call(h i32) ?&CFunctionCall {
	mut state := c_routines()
	state.mutex.lock()
	defer {
		state.mutex.unlock()
	}

	return state.calls[i64(h)] or { return none }
}

// fail makes the call raise the exception condition if the C function returns
// SQL_ERROR.
fn (mut call CFunctionCall) fail(err IError) i16 {
	call.err = err

	return cli_error
}

// c_get_argument is VSQLGetArgument. It is GetData for an argument, which is
// converted to the target type in the same way.
pub fn c_get_argument(call_handle i32, argument_number i16, target_type i16, target_value voidptr, buffer_length i32, str_len_or_ind &i32) i16 {
	mut call := c_find_call(call_handle) or { return cli_invalid_handle }

	return call.get_argument(argument_number, target_type, target_value, i64(buffer_length),
		str_len_or_ind) or { call.fail(err) }
}

fn (mut call CFunctionCall) get_argument(argument_number i16, target_type i16, target_value voidptr, buffer_length i64, str_len_or_ind &i32) !i16 {
	if argument_number < 1 || argument_number > call.args.len {
		return c_error('07009', 'invalid descriptor index')
	}
	if target_value == unsafe { nil } {
		return c_error('HY009', 'invalid use of null pointer')
	}
	if target_type != cli_default && c_type(target_type) == none {
		return c_error('HY003', 'invalid data type in application descriptor')
	}

	// SQL_DEFAULT is the type of the parameter, which must have a C data type.
	value := call.args[argument_number - 1]
	tt := if target_type == cli_default {
		c_data_type_code(call.param_types[argument_number - 1])
	} else {
		target_type
	}
	typ := c_type(tt) or {
		return c_error('07002', 'using clause does not match target specifications')
	}

	if value.is_null {
		if str_len_or_ind == unsafe { nil } {
			return c_error('22002', 'null value, no indicator parameter')
		}
		unsafe {
			*str_len_or_ind = cli_null_data
		}
		return cli_success
	}

	tv := c_cast_to_host_type(mut call.conn, value, value.typ.typ, typ)!

	// A string that does not fit is truncated with a warning. Its length is set
	// to the whole length, so you can retrieve it again with a larger buffer.
	if typ == .is_varchar {
		whole := c_retrieve_string(call.nts, unsafe { &char(target_value) }, tv.string_value(),
			buffer_length, str_len_or_ind, int(sizeof(i32)))!
		return if whole { cli_success } else { cli_success_with_info }
	}
	if typ == .is_varbinary {
		whole := c_retrieve_octets(unsafe { &char(target_value) }, tv.string_value(),
			buffer_length, str_len_or_ind)!
		return if whole { cli_success } else { cli_success_with_info }
	}

	if str_len_or_ind != unsafe { nil } {
		unsafe {
			*str_len_or_ind = 0
		}
	}
	c_assign_number(tv, typ, target_value)

	return cli_success
}

// c_describe_argument is VSQLDescribeArgument. It is DescribeCol (without the
// name and nullability) for the type of a parameter of the function.
pub fn c_describe_argument(call_handle i32, argument_number i16, data_type &i16, argument_size &i32, decimal_digits &i16) i16 {
	mut call := c_find_call(call_handle) or { return cli_invalid_handle }

	if argument_number < 1 || argument_number > call.param_types.len {
		return call.fail(c_error('07009', 'invalid descriptor index'))
	}
	if data_type == unsafe { nil } || argument_size == unsafe { nil }
		|| decimal_digits == unsafe { nil } {
		return call.fail(c_error('HY009', 'invalid use of null pointer'))
	}

	d := c_describe_type(call.param_types[argument_number - 1])
	unsafe {
		*data_type = i16(c_concise_type_code(d.typ, d.datetime_interval_code))
		*argument_size = i32(d.column_size())
		*decimal_digits = i16(d.decimal_digits())
	}

	return cli_success
}

// c_set_result is VSQLSetResult. It sets the result to the value of a host
// variable. It casts the value to the return type, in the same way as a
// dynamic parameter (see BindParameter in libvsql).
pub fn c_set_result(call_handle i32, value_type i16, value voidptr, str_len_or_ind i32) i16 {
	mut call := c_find_call(call_handle) or { return cli_invalid_handle }

	if str_len_or_ind == cli_null_data {
		call.result = new_null_value(call.return_type.typ)
		return cli_success
	}
	call.result = c_host_value(mut call.conn, value_type, value, i64(str_len_or_ind),
		call.return_type) or { return call.fail(err) }

	return cli_success
}

// c_set_error is VSQLSetError. It sets the exception condition that the call
// or the read raises if the C function returns SQL_ERROR.
pub fn c_set_error(handle i32, sqlstate &char, message &char, message_length i16) i16 {
	if mut read := c_find_table_read(handle) {
		state, text := c_routine_exception(sqlstate, message, i64(message_length)) or {
			return read.fail(err)
		}
		read.err = c_error(state, text)
		return cli_success
	}
	mut call := c_find_call(handle) or { return cli_invalid_handle }
	state, text := c_routine_exception(sqlstate, message, i64(message_length)) or {
		return call.fail(err)
	}
	call.err = c_error(state, text)

	return cli_success
}

// c_routine_exception is the SQLSTATE and message of an exception condition
// that a C function raises. The SQLSTATE cannot be in the classes of
// successful completion (00), warning (01) or no data (02).
fn c_routine_exception(sqlstate &char, message &char, message_length i64) !(string, string) {
	if sqlstate == unsafe { nil } {
		return c_error('HY009', 'invalid use of null pointer')
	}
	state := unsafe { cstring_to_vstring(sqlstate) }
	if state.len != 5 || !state.bytes().all(it.is_digit() || (it >= `A` && it <= `Z`))
		|| state[..2] in ['00', '01', '02'] {
		return c_error('HY024', 'invalid attribute value')
	}

	return state, c_input_string(message, message_length)!
}

// c_create_virtual_table registers the C function as the rows of the CREATE
// VIRTUAL TABLE, on the connection of the handle (see
// Connection.create_virtual_table). Each time that a statement reads the
// table, vsql calls the C function (with a batch number from 0) until the C
// function calls c_end_table.
pub fn c_create_virtual_table(connection i64, create_table &char, create_table_length i16, func CTableFunctionPtr, user_data voidptr) ! {
	mut conn, _ := c_connection(connection)!
	if create_table == unsafe { nil } || func == unsafe { nil } {
		return c_error('HY009', 'invalid use of null pointer')
	}
	text := c_input_string(create_table, i64(create_table_length))!

	mut t := &CVirtualTable{
		connection: connection
		func:       func
		user_data:  user_data
	}
	conn.create_virtual_table(text, fn [mut t] (mut vt VirtualTable) ! {
		c_read_table(mut t, mut vt)!
	})!
}

// c_read_table calls the C function for the next batch of rows.
fn c_read_table(mut t CVirtualTable, mut vt VirtualTable) ! {
	if t.column_types.len == 0 {
		for column in vt.table().columns {
			t.column_types << column.typ
		}
	}

	conn, _ := c_connection(t.connection)!
	mut read := &CTableRead{
		column_types: t.column_types
		conn:         conn
		table:        unsafe { &vt }
	}
	read.clear_row()

	mut state := c_routines()
	state.mutex.lock()
	key := voidptr(&vt)
	batch := state.batches[key] or { 0 }
	state.batches[key] = batch + 1
	h := state.new_routine_handle()
	state.reads[h] = read
	state.mutex.unlock()

	rc := t.func(i32(h), i32(batch), t.user_data)

	state.mutex.lock()
	state.reads.delete(h)
	failed := rc != cli_success && rc != cli_success_with_info
	// The read is finished, so the next read starts from batch 0 again.
	if failed || read.done {
		state.batches.delete(key)
	}
	state.mutex.unlock()

	if failed {
		return c_routine_error(read.err)
	}
}

// clear_row starts a new row, where every column is NULL.
fn (mut read CTableRead) clear_row() {
	read.row = read.column_types.map(new_null_value(it.typ))
}

// c_find_table_read is the read that runs now with the handle, or none.
fn c_find_table_read(h i32) ?&CTableRead {
	mut state := c_routines()
	state.mutex.lock()
	defer {
		state.mutex.unlock()
	}

	return state.reads[i64(h)] or { return none }
}

// fail makes the read raise the exception condition if the C function returns
// SQL_ERROR.
fn (mut read CTableRead) fail(err IError) i16 {
	read.err = err

	return cli_error
}

// c_set_column is VSQLSetColumn. It sets a column of the row to the value of a
// host variable, which is CAST to the type of the column, like c_set_result.
pub fn c_set_column(table_handle i32, column_number i16, value_type i16, value voidptr, str_len_or_ind i32) i16 {
	mut read := c_find_table_read(table_handle) or { return cli_invalid_handle }

	if column_number < 1 || column_number > read.column_types.len {
		return read.fail(c_error('07009', 'invalid descriptor index'))
	}
	typ := read.column_types[column_number - 1]
	if str_len_or_ind == cli_null_data {
		read.row[column_number - 1] = new_null_value(typ.typ)
		return cli_success
	}

	read.row[column_number - 1] = c_host_value(mut read.conn, value_type, value, i64(str_len_or_ind),
		typ) or { return read.fail(err) }

	return cli_success
}

// c_add_row is VSQLAddRow. It adds the row to the table, and starts a new row.
pub fn c_add_row(table_handle i32) i16 {
	mut read := c_find_table_read(table_handle) or { return cli_invalid_handle }

	read.table.next_values(read.row)
	read.clear_row()

	return cli_success
}

// c_end_table is VSQLEndTable. vsql does not call the C function again for
// this read.
pub fn c_end_table(table_handle i32) i16 {
	mut read := c_find_table_read(table_handle) or { return cli_invalid_handle }

	read.table.done()
	read.done = true

	return cli_success
}
