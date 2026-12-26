module libvsql

import vsql

// extension_loader_test.v tests the extensions of a program that opens its
// connections with vsql.open_database, such as the vsql command (see
// use_connection_hooks). The C tests cannot do this, because a C program
// connects with Connect (see extension_loader_test.c).

struct LoaderExtension {
mut:
	calls  int
	result int
}

@[unsafe]
fn loader_extension() &LoaderExtension {
	mut static state := LoaderExtension{}
	return &state
}

fn loader_extension_init(connection SQLInteger) int {
	mut state := unsafe { loader_extension() }
	state.calls++
	// The handle is an SQL-connection.
	if i64(connection) !in cli_dbcs {
		return 99
	}

	return state.result
}

fn test_connection_hooks() ! {
	mut state := unsafe { loader_extension() }
	mut extension := &Extension{
		init: loader_extension_init
		next: unsafe { nil }
	}
	vsql_register_extension(mut extension)
	use_connection_hooks()

	// Each connection gets an SQL-connection, and the extensions run on it.
	// close removes the SQL-connection and its SQL-environment.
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
	conn.close()
	assert cli_envs.len == envs
	assert cli_dbcs.len == dbcs
	assert cli_attached.len == 0

	// A connection that is not attached.
	detach_connection(mut conn)!

	// If an extension fails, the connection is not established.
	state.result = 7
	if _ := vsql.open(':memory:') {
		assert false
	} else {
		assert err is CLIError
		assert err.msg() == 'an extension failed with the result code 7'
	}
	assert cli_dbcs.len == dbcs
	state.result = 0

	// Each connection loads the dynamic extensions of load_extensions_on_open
	// after the static extensions. If one does not load, the connection is
	// not established.
	load_extensions_on_open(['does-not-exist.so'])
	calls := state.calls
	if _ := vsql.open(':memory:') {
		assert false
	} else {
		assert err is CLIError
		assert err.msg().starts_with('cannot load the extension does-not-exist.so: ')
	}
	assert state.calls == calls + 1
	assert cli_dbcs.len == dbcs
	cli_extension_paths.clear()
}
