module libvsql

import vsql

// extension_loader_test.v tests the extensions of a program that opens its
// connections with vsql.open_database, such as the vsql command (see
// use_connection_hooks). The C tests cannot do this, because a C program
// connects with Connect (see extension_loader_test.c).

struct LoaderExtension {
mut:
	calls    int
	disabled int
	result   int
	// sql is what the extension executes.
	sql []string
}

@[unsafe]
fn loader_extension() &LoaderExtension {
	mut static state := LoaderExtension{}
	return &state
}

fn loader_extension_enable(_ &Extension, connection SQLInteger, extension_state &voidptr) int {
	mut state := unsafe { loader_extension() }
	state.calls++
	unsafe {
		*extension_state = voidptr(state)
	}
	// The handle is an SQL-connection.
	dbc := cli_dbcs[i64(connection)] or { return 99 }
	mut conn := dbc.conn or { return 99 }
	for sql in state.sql {
		conn.query(sql) or { return 98 }
	}

	return state.result
}

fn loader_extension_disable(_ &Extension, extension_state voidptr) {
	mut state := unsafe { &LoaderExtension(extension_state) }
	state.disabled++
}

// enabled_states is IS_ENABLED and IS_ENABLED_ON_CONNECTION of each extension.
fn enabled_states(mut conn vsql.Connection) ![]string {
	mut states := []string{}
	for row in conn.query('SHOW EXTENSIONS')! {
		states << row.get_string('IS_ENABLED')! + ' ' +
			row.get_string('IS_ENABLED_ON_CONNECTION')!
	}

	return states
}

fn test_connection_hooks() ! {
	mut state := unsafe { loader_extension() }
	mut extension := &Extension{
		enabled_on_connection: 1
		enable:                loader_extension_enable
		disable:               loader_extension_disable
		next:                  unsafe { nil }
	}
	vsql_register_extension(mut extension)
	use_connection_hooks()

	// Each connection gets an SQL-connection, and the extensions run on it.
	// close removes the SQL-connection and its SQL-environment, and it disables
	// the extensions.
	envs := cli_envs.len
	dbcs := cli_dbcs.len
	mut conn := vsql.open(':memory:')!
	assert state.calls == 1
	// An extension with no name, version or description.
	mut extensions := []string{}
	for row in conn.query('SHOW EXTENSIONS')! {
		extensions << row.get_string('NAME')! + '/' + row.get_string('VERSION')!
	}
	assert extensions == ['/0.0.0']
	assert cli_envs.len == envs + 1
	assert cli_dbcs.len == dbcs + 1
	assert cli_attached.len == 1
	assert state.disabled == 0
	conn.close()
	assert state.disabled == 1
	assert cli_envs.len == envs
	assert cli_dbcs.len == dbcs
	assert cli_attached.len == 0

	// A connection that is not attached.
	detach_connection(mut conn)!

	// An extension that is not enabled does not run, but the connection has its
	// information.
	extension.enabled_on_connection = 0
	calls := state.calls
	conn = vsql.open(':memory:')!
	assert state.calls == calls
	assert enabled_states(mut conn)! == ['NO NO']

	// SET EXTENSIONS runs it, but only one time. The name is empty.
	conn.query("SET EXTENSIONS ENABLE ''")!
	conn.query("SET EXTENSIONS ENABLE ''")!
	assert state.calls == calls + 1
	assert enabled_states(mut conn)! == ['YES NO']
	conn.close()
	assert state.disabled == state.calls
	extension.enabled_on_connection = 1

	// If an extension fails, the connection is not established.
	state.result = 7
	if _ := vsql.open(':memory:') {
		assert false
	} else {
		assert err is CLIError
		assert err.msg() == 'an extension failed with the result code 7'
	}
	assert state.disabled == state.calls
	assert cli_dbcs.len == dbcs
	state.result = 0

	// Each connection loads the dynamic extensions of load_extensions_on_open
	// after the static extensions. If one does not load, the connection is
	// not established.
	load_extensions_on_open(['does-not-exist.so'])
	calls_before := state.calls
	if _ := vsql.open(':memory:') {
		assert false
	} else {
		assert err is CLIError
		assert err.msg().starts_with('cannot load the extension does-not-exist.so: ')
	}
	assert state.calls == calls_before + 1
	assert cli_dbcs.len == dbcs
	cli_extension_paths.clear()
}

// An SQL-transaction that an extension starts ends with the extension: with a
// commit, or with a rollback if the extension fails. An SQL-transaction that was
// active before continues.
fn test_extension_transaction() ! {
	mut state := unsafe { loader_extension() }
	mut extension := unsafe { cli_extensions }
	extension.enabled_on_connection = 0
	state.sql = ['START TRANSACTION', 'CREATE TABLE t (x INTEGER)']

	mut conn := vsql.open(':memory:')!
	conn.query("SET EXTENSIONS ENABLE ''")!
	assert !conn.in_transaction()
	conn.query('SELECT * FROM t')!
	conn.close()

	state.result = 7
	conn = vsql.open(':memory:')!
	if _ := conn.query("SET EXTENSIONS ENABLE ''") {
		assert false
	} else {
		assert err.msg() == 'the extension  failed with the result code 7'
	}
	assert !conn.in_transaction()
	if _ := conn.query('SELECT * FROM t') {
		assert false
	} else {
		assert err is vsql.SQLState42P01
	}
	conn.close()

	state.result = 0
	state.sql = ['CREATE TABLE t (x INTEGER)']
	conn = vsql.open(':memory:')!
	conn.query('START TRANSACTION')!
	conn.query("SET EXTENSIONS ENABLE ''")!
	assert conn.in_transaction()
	conn.query('ROLLBACK')!
	if _ := conn.query('SELECT * FROM t') {
		assert false
	} else {
		assert err is vsql.SQLState42P01
	}
	conn.close()
	state.sql = []
	extension.enabled_on_connection = 1
}
