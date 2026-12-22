module main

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
// it can use only the VSQL routines. vsql has these routines (see
// c_routines.v in vsql), and this file exports them from the library.

@[export: 'VSQLCreateVirtualTable']
fn vsql_create_virtual_table(connection_handle i32, create_table &char, create_table_length i16, func vsql.CTableFunctionPtr, user_data voidptr) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	mut dbc := dbcs[i64(connection_handle)] or { return sql_invalid_handle }
	dbc.diag.clear()

	vsql.c_create_virtual_table(dbc.handle, create_table, create_table_length, func, user_data) or {
		return dbc.diag.error(err)
	}

	return sql_success
}

@[export: 'VSQLSetColumn']
fn vsql_set_column(table_handle i32, column_number i16, value_type i16, value voidptr, str_len_or_ind i32) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}

	return vsql.c_set_column(table_handle, column_number, value_type, value, str_len_or_ind)
}

@[export: 'VSQLAddRow']
fn vsql_add_row(table_handle i32) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}

	return vsql.c_add_row(table_handle)
}

@[export: 'VSQLEndTable']
fn vsql_end_table(table_handle i32) i16 {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}

	return vsql.c_end_table(table_handle)
}
