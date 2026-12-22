module libvsql

import encoding.utf8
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
// - Set the columns of a row (VSQLSetColumn).
// - Add the row (VSQLAddRow).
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

// A TableRead is a call of a CVirtualTable, while the C function runs. row is
// the row that the C function sets, and VSQLAddRow adds. A column that the C
// function does not set is NULL.
@[heap]
struct TableRead {
	column_types []vsql.Type
	nts          bool
mut:
	conn  &vsql.Connection   = unsafe { nil }
	table &vsql.VirtualTable = unsafe { nil }
	row   []vsql.Value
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
fn vsql_create_virtual_table(connection_handle SQLInteger, create_table &char, create_table_length i16, func CTableFunctionPtr, user_data voidptr) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	mut dbc := cli_dbcs[i64(connection_handle)] or { return sql_invalid_handle }
	dbc.diag.clear()

	return create_virtual_table(mut dbc, create_table, create_table_length, func, user_data) or {
		dbc.diag.error(err)
	}
}

fn create_virtual_table(mut dbc Dbc, create_table &char, create_table_length i16, func CTableFunctionPtr, user_data voidptr) !i16 {
	mut conn := dbc.conn or { return cli_error('08003', 'connection does not exist') }
	if create_table == unsafe { nil } || func == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}
	text := input_string(create_table, i64(create_table_length))!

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

	conn, nts := function_connection(t.dbc)!
	mut read := &TableRead{
		column_types: t.column_types
		nts:          nts
		conn:         conn
		table:        unsafe { &vt }
	}
	read.clear_row()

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

// clear_row starts a new row, where every column is NULL.
fn (mut read TableRead) clear_row() {
	read.row = read.column_types.map(vsql.new_null_value(it.typ))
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

@[export: 'VSQLSetColumn']
fn vsql_set_column(table_handle SQLInteger, column_number i16, value_type i16, value voidptr, str_len_or_ind SQLInteger) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}
	mut read := find_table_read(table_handle) or { return sql_invalid_handle }

	return set_column(mut read, column_number, value_type, value, i64(str_len_or_ind)) or {
		read.fail(err)
	}
}

// set_column sets a column of the row to the value of a host variable, which
// is CAST to the type of the column, like VSQLSetResult.
fn set_column(mut read TableRead, column_number i16, value_type i16, value voidptr, str_len_or_ind i64) !i16 {
	if column_number < 1 || column_number > read.column_types.len {
		return cli_error('07009', 'invalid descriptor index')
	}
	typ := read.column_types[column_number - 1]
	if str_len_or_ind == sql_null_data {
		read.row[column_number - 1] = vsql.new_null_value(typ.typ)
		return sql_success
	}

	read.row[column_number - 1] = host_value(mut read.conn, value_type, value, str_len_or_ind,
		typ)!

	return sql_success
}

// host_value is the value of a host variable (that is not NULL), CAST to typ in
// the same way as a dynamic parameter (see BindParameter).
fn host_value(mut conn vsql.Connection, value_type i16, value voidptr, str_len_or_ind i64, typ vsql.Type) !vsql.Value {
	if value == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}
	c := c_type(value_type) or {
		return cli_error('HY003', 'invalid data type in application descriptor')
	}
	if c in [.is_varchar, .is_varbinary] && str_len_or_ind < 0 && str_len_or_ind != sql_nts {
		return cli_error('HY090', 'invalid string length or buffer length')
	}

	sv := read_c_value(c, value, str_len_or_ind)!
	if c == .is_varchar && !utf8.validate_str(sv.string_value()) {
		return cli_error('22021', 'character not in repertoire')
	}

	return cast_host_value(mut conn, sv, typ)!
}

@[export: 'VSQLAddRow']
fn vsql_add_row(table_handle SQLInteger) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}
	mut read := find_table_read(table_handle) or { return sql_invalid_handle }

	read.table.next_values(read.row)
	read.clear_row()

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
