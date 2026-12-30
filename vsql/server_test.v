module vsql

// server_test.v tests the PostgreSQL server (see server.v) through its V API.

import encoding.hex
import net
import os
import time

// Without a connect function, each client opens db_file. A SELECT without a
// FROM runs without a change (V201-01).
fn test_server_db_file() ! {
	// test_all removes sql_test_dir() before this test, so this test uses its
	// own directory.
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-server-db-file-${os.getpid()}')
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}

	mut server := start_sql_test_server_with(ServerOptions{
		db_file: os.join_path(dir, 'test.vsql')
	})!
	defer {
		server.stop() or {}
	}

	mut client1 := new_pg_test_client(server.port()!, 'ignored')!
	defer {
		client1.close()
	}
	assert client1.query('SELECT 1 AS x')!.rows == ['X: 1']
	client1.query('CREATE TABLE t (x INT)')!
	client1.query('INSERT INTO t (x) VALUES (123)')!

	mut client2 := new_pg_test_client(server.port()!, 'ignored')!
	defer {
		client2.close()
	}
	assert client2.query('SELECT * FROM t')!.rows == ['X: 123']
}

// The server does not disconnect a client that waits between statements.
fn test_server_idle_client() ! {
	mut server := new_server(ServerOptions{
		connect: fn (database string) !&Connection {
			return open(':memory:')
		}
	})
	server.listen()!
	defer {
		server.stop() or {}
	}
	mut client := net.dial_tcp('127.0.0.1:${server.port()!}')!
	defer {
		client.close() or {}
	}
	mut conn := server.accept()!
	defer {
		conn.close() or {}
	}
	assert conn.read_timeout() == net.infinite_timeout
}

// By default, a server listens on 127.0.0.1. Thus, only clients on the same
// machine can connect. The host can be an IPv6 address without brackets. A
// server cannot listen on an address that is not local.
fn test_server_host() ! {
	connect := fn (database string) !&Connection {
		return open(':memory:')
	}

	// By default, only clients on the same machine can connect.
	mut local := new_server(ServerOptions{
		connect: connect
	})
	if _ := local.address() {
		assert false, 'has an address before listening'
	} else {
		assert err.msg() == 'server is not listening'
	}
	local.listen()!
	defer {
		local.stop() or {}
	}
	assert local.address()! == '127.0.0.1:${local.port()!}'

	mut ip6 := new_server(ServerOptions{
		connect: connect
		host:    '::1'
	})
	ip6.listen()!
	defer {
		ip6.stop() or {}
	}
	assert ip6.address()! == '[::1]:${ip6.port()!}'

	// 192.0.2.1 is only for documentation, so it cannot be a local address.
	mut remote := new_server(ServerOptions{
		connect: connect
		host:    '192.0.2.1'
	})
	if _ := remote.listen() {
		assert false, 'listened on an address that is not local'
	} else {
		assert err.msg().starts_with('cannot listen on 192.0.2.1:0: ')
	}
}

// The server gives an empty response to a query without a statement. For the
// library, it is an error (see tests/std_2_5_2_bracketed_comments.sql). A query
// that the lexer cannot tokenize is not empty.
fn test_server_empty_query() ! {
	mut server := start_sql_test_server_with(ServerOptions{
		connect: fn (database string) !&Connection {
			return open(':memory:')
		}
	})!
	defer {
		server.stop() or {}
	}
	mut client := new_pg_test_client(server.port()!, 'db')!

	for query in ['', ' ', ';', ' ; ; ', '/* x */;', '/* SELECT */', '-- x'] {
		output := client.query(query)!
		assert output.error == '', query
		assert output.msg == '', query
		assert output.rows.len == 0, query
	}

	assert client.query('/* x')!.error != ''
	assert client.query('EXPLAIN /* x */;')!.error == 'error 42601: syntax error: unexpected end of statement'
	assert client.query('VALUES 1;')!.rows == ['COL1: 1']
}

// The server reports its run-time parameters when a client connects. JDBC (used
// by DBeaver) needs server_version, and only accepts UTF8 for client_encoding.
fn test_server_parameter_status() ! {
	mut server := start_sql_test_server_with(ServerOptions{
		connect: fn (database string) !&Connection {
			return open(':memory:')
		}
	})!
	defer {
		server.stop() or {}
	}
	mut client := new_pg_test_client(server.port()!, 'db')!
	defer {
		client.close()
	}

	assert client.parameters == pg_parameters
	assert client.parameters['server_version'] == '9.3.10'
	assert client.parameters['client_encoding'] == 'UTF8'
	assert client.backend_key_data
	assert client.query('VALUES 1')!.rows == ['COL1: 1']
}

// If a client disconnects in the middle of a transaction, the server rolls back
// the transaction. If the rollback fails, the server only logs the error.
fn test_server_disconnect_rollback_fails() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-sql-test-server-rollback-${os.getpid()}')
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}

	mut server := start_sql_test_server_with(ServerOptions{
		db_file: os.join_path(dir, 'test.vsql')
	})!
	defer {
		server.stop() or {}
	}

	mut client := new_pg_test_client(server.port()!, 'db')!
	client.query('CREATE TABLE t (x INT)')!
	client.query('START TRANSACTION')!
	client.query('INSERT INTO t (x) VALUES (1)')!

	// The rollback locks the file. After the client disconnects, the lock
	// fails.
	arm_fault('lock', 1)!
	defer {
		disarm_faults()
	}
	client.close()
	mut faults := unsafe { &FaultPoints(fault_points) }
	for _ in 0 .. 500 {
		if 'lock' !in faults.armed {
			break
		}
		time.sleep(10 * time.millisecond)
	}
	assert 'lock' !in faults.armed
}

// A client gets an error, or the server disconnects it, in these conditions:
//
// - The server cannot open its database.
// - The server fails to accept it (the "accept" fault).
//
// A client can also disconnect before its startup message, or without a
// Terminate message. In all of these conditions, the server continues to run
// for the other clients.
fn test_server_client_errors() ! {
	mut server := start_sql_test_server_with(ServerOptions{
		connect: fn (database string) !&Connection {
			if database == 'missing' {
				return error('no such database: ${database}')
			}

			return open(':memory:')
		}
	})!
	defer {
		server.stop() or {}
	}
	port := server.port()!

	if _ := new_pg_test_client(port, 'missing') {
		assert false, 'connected to a missing database'
	} else {
		assert err.msg() == 'no such database: missing'
	}

	mut early := net.dial_tcp('127.0.0.1:${port}')!
	early.close()!

	mut abrupt := new_pg_test_client(port, 'db')!
	abrupt.conn.close()!

	// The server keeps accepting clients after it fails to accept one.
	arm_fault('accept', 1)!
	defer {
		disarm_faults()
	}
	if _ := new_pg_test_client(port, 'db') {
		assert false, 'connected while accept is failing'
	}

	mut client := new_pg_test_client(port, 'db')!
	defer {
		client.close()
	}
	assert client.query('VALUES 1')!.rows == ['COL1: 1']
}

// Before its StartupMessage, a client can send an SSLRequest or a
// GSSENCRequest. The server replies N, because it does not accept encryption,
// and then the client sends its StartupMessage. A CancelRequest is not followed
// by a StartupMessage. The server cannot cancel a query, so it closes the
// connection without a reply.
fn test_server_startup_requests() ! {
	mut server := start_sql_test_server_with(ServerOptions{
		connect: fn (database string) !&Connection {
			return open(':memory:')
		}
	})!
	defer {
		server.stop() or {}
	}
	port := server.port()!

	// SSLRequest and GSSENCRequest.
	for code in [80877103, 80877104] {
		mut client := &PGTestClient{
			conn: net.dial_tcp('127.0.0.1:${port}')!
		}
		defer {
			client.close()
		}
		mut request := pg_test_int32(8)
		request << pg_test_int32(code)
		client.conn.write(request)!
		assert client.read_exactly(1)! == [u8(`N`)]
		client.startup('db')!
		assert client.query('VALUES 1')!.rows == ['COL1: 1']
	}

	// CancelRequest, with a process ID and a secret key.
	mut cancel := net.dial_tcp('127.0.0.1:${port}')!
	defer {
		cancel.close() or {}
	}
	mut request := pg_test_int32(16)
	request << pg_test_int32(80877102)
	request << pg_test_int32(0)
	request << pg_test_int32(0)
	cancel.write(request)!
	mut buf := []u8{len: 1}
	read := cancel.read(mut buf) or { 0 }
	assert read == 0
}

// verbose prints every message in and out of the server.
fn test_server_verbose() ! {
	// On Windows, the test cannot capture stdout in the same way, so the test
	// only prints the messages there.
	$if windows {
		mut server := start_sql_test_server_with(ServerOptions{
			connect: fn (database string) !&Connection {
				return open(':memory:')
			}
			verbose: true
		})!
		defer {
			server.stop() or {}
		}
		mut client := new_pg_test_client(server.port()!, 'db')!
		assert client.query('VALUES 1')!.rows == ['COL1: 1']
		client.close()
		return
	}

	stdout_path := os.join_path(os.temp_dir(), 'vsql-sql-test-stdout-${os.getpid()}.txt')
	stdout_file := os.create(stdout_path)!
	saved_stdout := C.dup(1)
	C.dup2(stdout_file.fd, 1)
	defer {
		C.dup2(saved_stdout, 1)
		os.rm(stdout_path) or {}
	}

	mut server := start_sql_test_server_with(ServerOptions{
		connect: fn (database string) !&Connection {
			return open(':memory:')
		}
		verbose: true
	})!
	defer {
		server.stop() or {}
	}

	mut client := new_pg_test_client(server.port()!, 'db')!
	assert client.query('VALUES 1')!.rows == ['COL1: 1']
	client.close()

	// The server logs the disconnect after the client disconnects. The server
	// can write the message and its newline separately, so the test waits for
	// the whole line.
	mut stdout := ''
	for _ in 0 .. 500 {
		stdout = os.read_file(stdout_path)!
		if stdout.contains('disconnected\n') {
			break
		}
		time.sleep(10 * time.millisecond)
	}

	lines := stdout.split('\n')
	assert 'connected' in lines
	assert 'query: VALUES 1' in lines
	assert 'disconnected' in lines
}

// A server that stops when it is about to wait for a client must not accept
// a client of a new server. The new listener gets the file descriptor of the
// old listener.
fn test_server_stop_then_listen() ! {
	for _ in 0 .. 200 {
		mut old := start_sql_test_server_with(ServerOptions{
			connect: fn (database string) !&Connection {
				return error('connected to the old server')
			}
		})!
		mut early := net.dial_tcp('127.0.0.1:${old.port()!}')!
		early.close()!
		old.stop()!

		mut new := start_sql_test_server_with(ServerOptions{
			connect: fn (database string) !&Connection {
				return open(':memory:')
			}
		})!
		mut client := new_pg_test_client(new.port()!, 'db')!
		assert client.query('VALUES 1')!.rows == ['COL1: 1']
		client.close()
		new.stop()!
	}

	// A server stops before it listens, or before it starts to serve.
	mut unserved := new_server(ServerOptions{
		connect: fn (database string) !&Connection {
			return open(':memory:')
		}
	})
	unserved.stop()!
	unserved = new_server(ServerOptions{
		connect: fn (database string) !&Connection {
			return open(':memory:')
		}
	})
	unserved.listen()!
	unserved.stop()!
	// A second stop does nothing.
	unserved.stop()!
	unserved.serve()!

	// stop wakes up a server on all interfaces through its loopback address.
	for host in ['0.0.0.0', '::'] {
		mut every := start_sql_test_server_with(ServerOptions{
			host:    host
			connect: fn (database string) !&Connection {
				return open(':memory:')
			}
		})!
		time.sleep(10 * time.millisecond)
		every.stop()!
	}
}

// A PostgreSQL SET of a run-time parameter is ignored with ignore_pg_set, but a
// SET in the SQL standard still runs.
fn test_server_ignore_pg_set() ! {
	connect := fn (database string) !&Connection {
		return open(':memory:')
	}
	mut server := start_sql_test_server_with(ServerOptions{
		ignore_pg_set: true
		connect:       connect
	})!
	defer {
		server.stop() or {}
	}
	mut client := new_pg_test_client(server.port()!, 'db')!
	defer {
		client.close()
	}

	for query in ['SET LOCAL search_path TO public', 'SET SESSION datestyle = ISO',
		"set application_name = 'x';"] {
		output := client.query(query)!
		assert output.error == '', query
		assert output.msg == 'SET', query
	}
	assert client.query("SET SCHEMA 'NOPE'")!.error.starts_with('error 3F000: ')
	assert client.query('SET search_path')!.error.starts_with('error 42601: ')

	// Anything else still runs.
	assert client.query('VALUES 1')!.error == ''

	// Without the option, it is a syntax error.
	mut plain := start_sql_test_server_with(ServerOptions{
		connect: connect
	})!
	defer {
		plain.stop() or {}
	}
	mut plain_client := new_pg_test_client(plain.port()!, 'db')!
	defer {
		plain_client.close()
	}
	assert plain_client.query('SET LOCAL search_path TO public')!.error.starts_with('error 42601: ')
}

// rewrite_pg_syntax removes "pg_catalog." before a name. It also gives a type to a NULL column
// without a type, and changes current_schema() into CURRENT_SCHEMA. It does not
// change text in quotes or comments.
fn test_rewrite_pg_syntax() {
	for query, expected in {
		'SELECT reltuples::int8 FROM pg_class':                           'SELECT reltuples::int8 FROM pg_class'
		'SELECT c.x :: pg_catalog.int2, 1::int, 2::int4, 3::oid':         'SELECT c.x :: int2, 1::int, 2::int4, 3::oid'
		"x = 'pg_catalog.trigger'::pg_catalog.regtype":                   "x = 'pg_catalog.trigger'::regtype"
		'SELECT "a::b"::int8, "x""y"::int8 FROM PG_CATALOG.pg_class':     'SELECT "a::b"::int8, "x""y"::int8 FROM pg_class'
		'SELECT pg_catalog.f(x), my_pg_catalog.t, "pg_catalog.x"':        'SELECT f(x), my_pg_catalog.t, "pg_catalog.x"'
		"SELECT 'unterminated::int":                                      "SELECT 'unterminated::int"
		'SELECT 1 -- pg_catalog.x::int\nFROM pg_catalog.t':               'SELECT 1 -- pg_catalog.x::int\nFROM t'
		'SELECT 1 -- x::int':                                             'SELECT 1 -- x::int'
		'SELECT /* pg_catalog.x::int */ 1::int8':                         'SELECT /* pg_catalog.x::int */ 1::int8'
		'SELECT /* x::int':                                               'SELECT /* x::int'
		'SELECT NULL AS a, 1, null as b UNION SELECT 1,NULL\tAS c':       'SELECT CAST(NULL AS BIGINT) AS a, 1, CAST(NULL AS BIGINT) as b UNION SELECT 1,CAST(NULL AS BIGINT)\tAS c'
		'SELECT x IS NULL AS a, NULLS AS b, NULL ASC, NULL AS':           'SELECT x IS NULL AS a, NULLS AS b, NULL ASC, CAST(NULL AS BIGINT) AS'
		'NULL AS a, NULL':                                                'NULL AS a, NULL'
		'XSELECT NULL AS a':                                              'XSELECT NULL AS a'
		'SELECT current_schema(), my_current_schema(), CURRENT_SCHEMA()': 'SELECT CURRENT_SCHEMA, my_current_schema(), CURRENT_SCHEMA'
		'current_schema()':                                               'CURRENT_SCHEMA'
	} {
		assert rewrite_pg_syntax(query) == expected, query
	}
}

// With rewrite_pg_syntax, the server changes a query before it runs it.
fn test_server_rewrite_pg_syntax() ! {
	connect := fn (database string) !&Connection {
		mut conn := open(':memory:')!
		add_pg_extension(mut conn)!
		return conn
	}
	mut server := start_sql_test_server_with(ServerOptions{
		rewrite_pg_syntax: true
		connect:           connect
	})!
	defer {
		server.stop() or {}
	}
	mut client := new_pg_test_client(server.port()!, 'db')!
	defer {
		client.close()
	}
	assert client.query("SELECT pg_catalog.pg_get_userbyid(10) AS owner, reltuples::int8 AS n FROM pg_catalog.pg_class WHERE relname = 'X'")!.rows == []
	assert client.query('VALUES 1.5::float8')!.rows == ['COL1: 1.5e0']
	assert client.query('SELECT NULL AS x FROM pg_database UNION SELECT 1 FROM pg_database')!.rows == [
		'X: NULL',
		'X: 1',
	]

	// Without the option, it is an error. The types are in the extension, so they
	// do not need the option.
	mut plain := start_sql_test_server_with(ServerOptions{
		connect: connect
	})!
	defer {
		plain.stop() or {}
	}
	mut plain_client := new_pg_test_client(plain.port()!, 'db')!
	defer {
		plain_client.close()
	}
	assert plain_client.query('VALUES 1::pg_catalog.int8')!.error != ''
	assert plain_client.query('VALUES 1::int8')!.rows == ['COL1: 1']
}

// With lower_case_names, the server sends a column name without lower case
// letters in lower case, like a name that is not quoted in PostgreSQL.
fn test_server_lower_case_names() ! {
	mut server := start_sql_test_server_with(ServerOptions{
		lower_case_names: true
		connect:          fn (database string) !&Connection {
			return open(':memory:')
		}
	})!
	defer {
		server.stop() or {}
	}
	mut client := new_pg_test_client(server.port()!, 'db')!
	defer {
		client.close()
	}
	assert client.query('SELECT * FROM (VALUES ROW(1, 2, 3)) AS t (a, "Bc", "d e")')!.rows == [
		'a: 1 Bc: 2 d e: 3',
	]
}

// Only the clients of the server get the functions and tables of PostgreSQL
// clients. A different connection does not get them.
fn test_pg_objects_only_for_server() ! {
	mut db := open(':memory:')!
	defer {
		db.close()
	}
	if _ := db.query('SELECT * FROM pg_class') {
		assert false, 'pg_class is registered'
	} else {
		assert err is SQLState42P01
	}
	if _ := db.query('VALUES version()') {
		assert false, 'version() exists'
	} else {
		assert err is SQLState42883
	}

	mut server := start_sql_test_server_with(ServerOptions{
		connect: fn (database string) !&Connection {
			mut conn := open(':memory:')!
			// The functions are in the extension pg.
			if database == 'db' {
				add_pg_extension(mut conn)!
			}
			return conn
		}
	})!
	defer {
		server.stop() or {}
	}
	mut client := new_pg_test_client(server.port()!, 'db')!
	defer {
		client.close()
	}
	assert client.query('SELECT COUNT(*) FROM pg_class')!.rows.len == 1
	assert client.query('VALUES version()')!.rows.len == 1
	assert client.query('VALUES current_database()')!.rows == ['COL1: db']
	assert client.query('SELECT datname FROM pg_database')!.rows == ['DATNAME: db']

	// Without the extension, a client has none of them.
	mut without := new_pg_test_client(server.port()!, 'other')!
	defer {
		without.close()
	}
	assert without.query('SELECT datname FROM pg_database')!.error == 'error 42P01: no such table: ":memory:".PUBLIC.PG_DATABASE'
	assert without.query('VALUES version()')!.error == 'error 42883: function does not exist: VERSION()'
}

// A connection that is not a client of the server can enable the extension. If
// the schema already has a table with the name of a table of the extension, the
// connection uses that table.
fn test_enable_pg_extension() ! {
	mut db := open(':memory:')!
	defer {
		db.close()
	}
	add_pg_extension(mut db)!
	db.query('CREATE TABLE pg_type (x INT)')!
	db.query('CREATE TABLE pg_attrdef (x INT)')!
	db.query("SET EXTENSIONS ENABLE 'pg'")!

	for row in db.query('SELECT datname FROM pg_database')! {
		assert row.get_string('DATNAME')! == ':memory:'
	}
	db.query('SELECT x FROM pg_type')!
	db.query('SELECT x FROM pg_attrdef')!
	db.query('SELECT oid FROM pg_class')!

	// pg_attribute uses the oid of pg_type.
	if _ := db.query('SELECT * FROM pg_attribute') {
		assert false, 'pg_attribute exists'
	} else {
		assert err is SQLState42P01
	}
}

// start_extended_query_test starts a server for a test of the extended query
// protocol. It connects a client to the server, and makes a table t that has 2
// rows.
fn start_extended_query_test() !(&Server, &PGTestClient) {
	server := start_sql_test_server_with(ServerOptions{
		connect:       fn (database string) !&Connection {
			return open(':memory:')
		}
		ignore_pg_set: true
	})!
	mut client := new_pg_test_client(server.port()!, 'db')!
	client.query('CREATE TABLE t (x INT, y VARCHAR(10))')!

	// Each parameter is text, which the statement casts to its type, or NULL.
	client.parse('', 'INSERT INTO t (x, y) VALUES ($1, $2)', [])!
	client.bind('', '', [], pg_test_text('1', 'a'), [])!
	client.execute('', 0)!
	client.bind('', '', [], pg_test_text('2', 'NULL'), [])!
	client.execute('', 0)!
	assert client.sync()! == ['ParseComplete', 'BindComplete', 'CommandComplete INSERT 0 1',
		'BindComplete', 'CommandComplete INSERT 0 1', 'ReadyForQuery']

	return server, client
}

// A CALL sends a row with the OUT and INOUT parameters, the same as in
// PostgreSQL.
fn test_server_call_output_parameters() ! {
	mut server, mut client := start_extended_query_test()!
	defer {
		client.close()
		server.stop() or {}
	}

	client.query('CREATE PROCEDURE p(INOUT a INT, OUT b VARCHAR(10)) READS SQL DATA SELECT x + a, y INTO a, b FROM t WHERE x = 1')!
	client.parse('', 'CALL p($1, $2)', [])!
	client.bind('', '', [], pg_test_text('5', 'NULL'), [])!
	client.describe(`P`, '')!
	client.execute('', 0)!
	assert client.sync()! == ['ParseComplete', 'BindComplete', 'RowDescription A 23 0, B 1043 0',
		'DataRow 6, a', 'CommandComplete CALL', 'ReadyForQuery']
}

// A query of the extended query protocol is a Parse, Bind, Describe (which is
// optional) and Execute, then a Sync.
fn test_server_extended_query() ! {
	mut server, mut client := start_extended_query_test()!
	defer {
		client.close()
		server.stop() or {}
	}

	// The second Bind of the same statement returns no rows.
	client.parse('', 'SELECT x, y FROM t WHERE x >= $1 ORDER BY x', [])!
	client.bind('', '', [], pg_test_text('1'), [])!
	client.describe(`P`, '')!
	client.execute('', 0)!
	client.bind('', '', [], pg_test_text('3'), [])!
	client.execute('', 0)!
	assert client.sync()! == ['ParseComplete', 'BindComplete', 'RowDescription X 23 0, Y 1043 0',
		'DataRow 1, a', 'DataRow 2, NULL', 'CommandComplete SELECT 2', 'BindComplete',
		'CommandComplete SELECT 0', 'ReadyForQuery']

	// A named statement stays after a Sync, and can have many portals. The
	// ParameterDescription gives the types of its parameters.
	client.parse('s1', 'SELECT y FROM t WHERE x = $1', [])!
	client.describe(`S`, 's1')!
	client.bind('p1', 's1', [], pg_test_text('1'), [])!
	client.bind('p2', 's1', [], pg_test_text('2'), [])!
	client.execute('p2', 0)!
	client.execute('p1', 0)!
	assert client.sync()! == ['ParseComplete', 'ParameterDescription 23', 'RowDescription Y 1043 0',
		'BindComplete', 'BindComplete', 'DataRow NULL', 'CommandComplete SELECT 1', 'DataRow a',
		'CommandComplete SELECT 1', 'ReadyForQuery']
	client.bind('', 's1', [], pg_test_text('1'), [])!
	client.execute('', 0)!
	client.send(`C`, [u8(`S`)], pg_test_string('s1'))!
	client.send(`C`, [u8(`P`)], pg_test_string(''))!
	client.bind('', 's1', [], pg_test_text('1'), [])!
	assert client.sync()! == ['BindComplete', 'DataRow a', 'CommandComplete SELECT 1', 'CloseComplete',
		'CloseComplete', 'ErrorResponse 26000 prepared statement "s1" does not exist', 'ReadyForQuery']

	// A statement that does not return rows has no columns. A parameter has
	// the type that the client gave it, or else the type from its place in the
	// statement, or else text.
	client.parse('', 'INSERT INTO t (x, y) VALUES ($1, $2)', [0, 25])!
	client.describe(`S`, '')!
	client.parse('', 'SELECT x FROM t WHERE x = $2', [])!
	client.describe(`S`, '')!
	assert client.sync()! == ['ParseComplete', 'ParameterDescription 23 25', 'NoData', 'ParseComplete',
		'ParameterDescription 25 23', 'RowDescription X 23 0', 'ReadyForQuery']

	// If the place of a parameter does not give its type, the server casts it
	// to the type that the client gave it. If there is no type, it is an
	// error.
	client.parse('', 'SELECT $1 AS a, CAST($2 AS INT) AS b', [23])!
	client.bind('', '', [], pg_test_text('12', '34'), [])!
	client.execute('', 0)!
	client.parse('', 'SELECT $1 AS a', [])!
	assert client.sync()! == ['ParseComplete', 'BindComplete', 'DataRow 12, 34',
		'CommandComplete SELECT 1',
		'ErrorResponse 42601 syntax error: the data type of ?1 cannot be determined', 'ReadyForQuery']

	// An Execute with a maximum number of rows stops (PortalSuspended) until
	// the next Execute. In a transaction, a portal stays after a Sync.
	client.parse('', 'BEGIN', [])!
	client.bind('', '', [], [], [])!
	client.execute('', 0)!
	client.parse('', 'SELECT x FROM t ORDER BY x', [])!
	client.bind('', '', [], [], [])!
	client.execute('', 1)!
	assert client.sync()! == ['ParseComplete', 'BindComplete', 'CommandComplete BEGIN', 'ParseComplete',
		'BindComplete', 'DataRow 1', 'PortalSuspended', 'ReadyForQuery']
	client.execute('', 1)!
	assert client.sync()! == ['DataRow 2', 'CommandComplete SELECT 1', 'ReadyForQuery']
	client.send(`Q`, pg_test_string('COMMIT'))!
	assert client.replies(-1)! == ['CommandComplete COMMIT', 'ReadyForQuery']

	// Like PostgreSQL, the tag of BEGIN is BEGIN, also for the simple query
	// protocol.
	client.send(`Q`, pg_test_string('BEGIN'))!
	assert client.replies(-1)! == ['CommandComplete BEGIN', 'ReadyForQuery']
	assert client.query('ROLLBACK')!.msg == 'ROLLBACK'

	// Flush sends the replies so far, without a Sync.
	client.parse('', 'VALUES 1', [])!
	client.send(`H`)!
	assert client.replies(1)! == ['ParseComplete']
	assert client.sync()! == ['ReadyForQuery']
}

// The server does not run an empty query or a PostgreSQL SET (see
// ServerOptions.ignore_pg_set), the same as with the simple query protocol.
fn test_server_extended_query_not_executed() ! {
	mut server, mut client := start_extended_query_test()!
	defer {
		client.close()
		server.stop() or {}
	}

	client.parse('', ' ; ', [])!
	client.bind('', '', [], [], [])!
	client.describe(`P`, '')!
	client.execute('', 0)!
	client.parse('', 'SET search_path TO public', [])!
	client.describe(`S`, '')!
	client.bind('', '', [], [], [])!
	client.execute('', 0)!
	assert client.sync()! == ['ParseComplete', 'BindComplete', 'NoData', 'EmptyQueryResponse',
		'ParseComplete', 'ParameterDescription', 'NoData', 'BindComplete', 'CommandComplete SET',
		'ReadyForQuery']
}

// After an error, the server ignores all of the messages until the Sync. Then
// the client can continue.
fn test_server_extended_query_errors() ! {
	mut server, mut client := start_extended_query_test()!
	defer {
		client.close()
		server.stop() or {}
	}

	client.parse('', 'SELECT * FROM nope', [])!
	client.bind('', '', [], [], [])!
	client.execute('', 0)!
	assert client.sync()! == [
		'ErrorResponse 42P01 no such table: ":memory:".PUBLIC.NOPE',
		'ReadyForQuery',
	]

	client.parse('s', 'SELECT x FROM t WHERE x = $1', [])!
	client.bind('', 's', [], pg_test_text('abc'), [])!
	client.execute('', 0)!
	client.execute('', 0)!
	assert client.sync()! == ['ParseComplete', 'BindComplete',
		'ErrorResponse 22018 invalid character value for cast', 'ReadyForQuery']

	client.parse('s', 'VALUES 1', [])!
	assert client.sync()! == [
		'ErrorResponse 42P05 prepared statement "s" already exists',
		'ReadyForQuery',
	]

	client.execute('nope', 0)!
	assert client.sync()! == ['ErrorResponse 34000 portal "nope" does not exist', 'ReadyForQuery']

	client.describe(`P`, 'nope')!
	assert client.sync()! == ['ErrorResponse 34000 portal "nope" does not exist', 'ReadyForQuery']

	// A message that ends too soon.
	client.send(`B`, [u8(`x`)])!
	assert client.sync()! == ['ErrorResponse XX000 message is too short', 'ReadyForQuery']

	client.bind('', 's', [], pg_test_text('1'), [])!
	client.execute('', 0)!
	assert client.sync()! == ['BindComplete', 'DataRow 1', 'CommandComplete SELECT 1', 'ReadyForQuery']
}

// A parameter or column of a BOOLEAN, SMALLINT, INTEGER, BIGINT, REAL or DOUBLE
// PRECISION can be in the binary format of PostgreSQL. A text type is the same
// in binary. All other types are always text.
fn test_server_extended_query_binary() ! {
	mut server, mut client := start_extended_query_test()!
	defer {
		client.close()
		server.stop() or {}
	}

	mut params := []?[]u8{}
	for h in ['01', '0007', '00000008', '0000000000000009', '3f000000', '3fd0000000000000'] {
		params << hex.decode(h)!
	}
	params << 'hi'.bytes()
	client.parse('', 'VALUES ROW($1, $2, $3, $4, $5, $6, $7, CURRENT_DATE IS NOT NULL)', [
		16,
		21,
		23,
		20,
		700,
		701,
		25,
	])!
	client.bind('', '', [1], params, [1])!
	client.describe(`P`, '')!
	client.execute('', 0)!
	client.bind('', '', [0], pg_test_text('FALSE', '7', '8', '9', '0.5', '0.25', 'hi'), [])!
	client.execute('', 0)!
	assert client.sync()! == ['ParseComplete', 'BindComplete',
		'RowDescription COL1 16 1, COL2 21 1, COL3 23 1, COL4 20 1, COL5 700 1, COL6 701 1, COL7 1043 0, COL8 16 1',
		'DataRow 01, 0007, 00000008, 0000000000000009, 3f000000, 3fd0000000000000, hi, 01',
		'CommandComplete SELECT 1', 'BindComplete', 'DataRow f, 7, 8, 9, 0.5e0, 0.25e0, hi, t',
		'CommandComplete SELECT 1', 'ReadyForQuery']

	// Each column can have its own format.
	client.parse('', 'SELECT x, x, y FROM t WHERE x = 1', [])!
	client.bind('', '', [], [], [0, 1])!
	client.execute('', 0)!
	assert client.sync()! == ['ParseComplete', 'BindComplete', 'DataRow 1, 00000001, a',
		'CommandComplete SELECT 1', 'ReadyForQuery']

	// A binary value must be the right size, and only some types can be binary.
	client.parse('s', 'SELECT x FROM t WHERE x = $1', [23])!
	client.bind('', 's', [1], [?[]u8([u8(0), 1])], [])!
	assert client.sync()! == ['ParseComplete',
		'ErrorResponse 0A000 binary format of parameter type 23 is not supported', 'ReadyForQuery']
	client.parse('d', 'SELECT x FROM t WHERE CURRENT_DATE = $1', [1082])!
	client.bind('', 'd', [1], [?[]u8([u8(0), 0, 0, 0])], [])!
	assert client.sync()! == ['ParseComplete',
		'ErrorResponse 0A000 binary format of parameter type 1082 is not supported', 'ReadyForQuery']

	// Infinity and NaN are not SQL values, in binary or text. Text is a number
	// only if it is a numeric literal.
	client.parse('f', 'VALUES ROW($1, $2)', [700, 701])!
	assert client.sync()! == ['ParseComplete', 'ReadyForQuery']
	for h in [['7fc00000', '3ff0000000000000'], ['3f800000', '7ff0000000000000'],
		['ff800000', '3ff0000000000000']] {
		mut values := []?[]u8{}
		for value in h {
			values << hex.decode(value)!
		}
		client.bind('', 'f', [1], values, [])!
		client.execute('', 0)!
		assert client.sync()! == ['BindComplete', 'ErrorResponse 22003 numeric value out of range',
			'ReadyForQuery']
	}
	for text in [['NaN', '1'], ['1', 'Infinity']] {
		client.bind('', 'f', [0], pg_test_text(...text), [])!
		client.execute('', 0)!
		assert client.sync()! == ['BindComplete', 'ErrorResponse 22018 invalid character value for cast',
			'ReadyForQuery']
	}
}

// The server sends a TIME or TIMESTAMP in the text format of PostgreSQL (see
// pg_time_text).
fn test_server_time_format() ! {
	mut server, mut client := start_extended_query_test()!
	defer {
		client.close()
		server.stop() or {}
	}

	client.parse('', "VALUES ROW(TIMESTAMP '2024-01-02 03:04:05', CAST(TIMESTAMP '2024-01-02 03:04:05.12' AS TIMESTAMP(3)), TIMESTAMP '2024-01-02 03:04:05.000001+05:30', TIMESTAMP '2024-01-02 03:04:05-08:00', TIME '03:04:05.5', TIME '03:04:05-02:30', DATE '2024-01-02')",
		[])!
	client.bind('', '', [], [], [])!
	client.describe(`P`, '')!
	client.execute('', 0)!
	assert client.sync()! == ['ParseComplete', 'BindComplete',
		'RowDescription COL1 1114 0, COL2 1114 0, COL3 1184 0, COL4 1184 0, COL5 1083 0, COL6 1266 0, COL7 1082 0',
		'DataRow 2024-01-02 03:04:05, 2024-01-02 03:04:05.12, 2024-01-02 03:04:05.000001+05:30, 2024-01-02 03:04:05-08, 03:04:05.5, 03:04:05-02:30, 2024-01-02',
		'CommandComplete SELECT 1', 'ReadyForQuery']
}
