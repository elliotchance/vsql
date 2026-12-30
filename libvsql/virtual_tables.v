module libvsql

import vsql

// Virtual tables are not part of the SQL/CLI, like custom functions (see
// custom_functions.v). VSQLCreateVirtualTable registers a C function that
// gives the rows of a virtual table (see vsql.Connection.create_virtual_table).
// Each time that a statement reads the table, vsql calls the C function (with
// a batch number from 0) until the C function calls VSQLEndTable.
//
// Each call gets a handle (a VSQLHTABLE) for the read. The C function uses the
// handle to:
//
// - Add a row (VSQLAddRow).
// - End the table (VSQLEndTable).
// - Raise an exception condition (VSQLSetError).
//
// The handle is valid only until the C function returns. Like a custom
// function, the C function runs during the statement that reads the table, so
// it can use only the VSQL routines.

// CTableFunctionPtr is a VSQLTABLEFUNCTION.
type CTableFunctionPtr = fn (table SQLInteger, batch SQLInteger, user_data voidptr) i16

// A CVirtualTable is a C function that VSQLCreateVirtualTable registers. Like
// a CFunction, it does not refer to the connection (it keeps the handle).
// column_types are the types of the columns, which read_table sets the first
// time that a statement reads the table.
@[heap]
struct CVirtualTable {
	dbc       i64
	func      CTableFunctionPtr = unsafe { nil }
	user_data voidptr
mut:
	column_types []vsql.Type
}

// A TableRead is a call of a CVirtualTable, while the C function runs.
@[heap]
struct TableRead {
	column_types []vsql.Type
mut:
	conn  &vsql.Connection   = unsafe { nil }
	table &vsql.VirtualTable = unsafe { nil }
	done  bool
	err   IError = none
}

// cli_table_reads are the reads that run now, by their handles.
// cli_function_calls_mutex protects them. A table read and a function call never
// have the same handle (see new_routine_handle), so VSQLSetError can find
// which one it is.
__global cli_table_reads = map[i64]&TableRead{}

// cli_table_batches is the batch number of each read of a virtual table that is not
// complete, by the VirtualTable that vsql reads into (which is the same for
// each call of a read). cli_function_calls_mutex also protects it.
__global cli_table_batches = map[voidptr]int{}

@[export: 'VSQLCreateVirtualTable']
fn vsql_create_virtual_table(connection_handle SQLInteger, create_table &char, func CTableFunctionPtr, user_data voidptr) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	mut dbc := cli_dbcs[i64(connection_handle)] or { return sql_invalid_handle }
	dbc.diag.clear()

	return create_virtual_table(mut dbc, create_table, func, user_data) or {
		dbc.diag.error(err)
	}
}

fn create_virtual_table(mut dbc Dbc, create_table &char, func CTableFunctionPtr, user_data voidptr) !i16 {
	mut conn := dbc.conn or { return cli_error('08003', 'connection does not exist') }
	if create_table == unsafe { nil } || func == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}
	text := input_string(create_table, sql_nts)!

	mut t := &CVirtualTable{
		dbc:       dbc.handle
		func:      func
		user_data: user_data
	}
	conn.create_virtual_table(text, fn [mut t] (mut vt vsql.VirtualTable) ! {
		read_table(mut t, mut vt)!
	})!

	return sql_success
}

// read_table calls the C function for the next batch of rows.
fn read_table(mut t CVirtualTable, mut vt vsql.VirtualTable) ! {
	if t.column_types.len == 0 {
		for column in vt.table().columns {
			t.column_types << column.typ
		}
	}

	conn := function_connection(t.dbc)!
	mut read := &TableRead{
		column_types: t.column_types
		conn:         conn
		table:        unsafe { &vt }
	}

	cli_function_calls_mutex.lock()
	key := voidptr(&vt)
	batch := cli_table_batches[key] or { 0 }
	cli_table_batches[key] = batch + 1
	h := new_routine_handle()
	cli_table_reads[h] = read
	cli_function_calls_mutex.unlock()

	rc := t.func(SQLInteger(h), SQLInteger(batch), t.user_data)

	cli_function_calls_mutex.lock()
	cli_table_reads.delete(h)
	failed := rc != sql_success && rc != sql_success_with_info
	// The read is finished, so the next read starts from batch 0 again.
	if failed || read.done {
		cli_table_batches.delete(key)
	}
	cli_function_calls_mutex.unlock()

	if failed {
		return routine_error(read.err)
	}
}

// find_table_read is the read that runs now with the handle, or none.
fn find_table_read(h SQLInteger) ?&TableRead {
	cli_function_calls_mutex.lock()
	defer {
		cli_function_calls_mutex.unlock()
	}

	return cli_table_reads[i64(h)] or { return none }
}

// fail makes the read raise the exception condition if the C function returns
// SQL_ERROR.
fn (mut read TableRead) fail(err IError) i16 {
	read.err = err

	return sql_error
}

@[export: 'VSQLAddRow']
fn vsql_add_row(table_handle SQLInteger, row CRow) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}
	mut read := find_table_read(table_handle) or { return sql_invalid_handle }

	return add_row(mut read, row) or { read.fail(err) }
}

// add_row adds a row to the table. It casts each value to the type of its column.
fn add_row(mut read TableRead, row CRow) !i16 {
	if row.value_count != read.column_types.len {
		return cli_error('07008', 'invalid descriptor count')
	}
	if row.values == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	mut values := []vsql.Value{cap: read.column_types.len}
	for i, typ in read.column_types {
		values << sql_value(mut read.conn, unsafe { row.values[i] }, typ)!
	}
	read.table.next_values(values)

	return sql_success
}

@[export: 'VSQLEndTable']
fn vsql_end_table(table_handle SQLInteger) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}
	mut read := find_table_read(table_handle) or { return sql_invalid_handle }

	read.table.done()
	read.done = true

	return sql_success
}
