// server.v has the server that accepts connections from clients that use the
// PostgreSQL protocol. See pg.v for the protocol.

module vsql

import encoding.binary
import math
import net
import sync
import time

// ConnectFn opens the database for a client of a Server. database is the
// database name that the client connected with, which may be empty.
pub type ConnectFn = fn (database string) !&Connection

// ServerOptions are the options for new_server.
pub struct ServerOptions {
pub:
	// db_file is opened for every client, unless connect is set.
	db_file string
	// host is the address to listen on. If it is empty, the server uses
	// ``127.0.0.1``, which only accepts clients on the same machine. Use
	// ``0.0.0.0`` (every IPv4 interface) or ``::`` (every interface) to accept
	// clients from other machines. An IPv6 address does not need brackets.
	host string
	// port to listen on. If it is 0, the server uses any free port, see
	// Server.port().
	port int
	// verbose prints every message in and out of the server.
	verbose bool
	// connect opens the database for each client, instead of db_file. Use it to
	// configure the connection (such as with Connection.create_function), or to
	// choose the database from the name that the client connected with. The
	// server closes the connection when the client disconnects.
	connect ConnectFn = unsafe { nil }
	// ignore_pg_set replies "SET" to a PostgreSQL SET of a run-time parameter,
	// such as "SET LOCAL search_path TO public", but does not run it. These are
	// not valid SQL, but many PostgreSQL clients send them. A SET of
	// anything in the SQL standard (such as SET SCHEMA) still runs.
	ignore_pg_set bool
	// rewrite_pg_syntax changes the PostgreSQL syntax that clients use to read the
	// system catalog (such as ``pg_class``) into SQL before it runs.
	rewrite_pg_syntax bool
	// lower_case_names sends the name of a column in lower case if it has no
	// lower case letters (such as a name that was not quoted), like PostgreSQL
	// does. Clients find the columns of their catalog queries by these names.
	lower_case_names bool
}

// Server accepts connections from PostgreSQL clients, see new_server.
@[heap]
pub struct Server {
	options ServerOptions
mut:
	connect  ConnectFn        = unsafe { nil }
	listener &net.TcpListener = unsafe { nil }
	// mutex is the lock of stopping and serving. Thus, stop and serve agree
	// about which of them closes the listener.
	mutex    &sync.Mutex = sync.new_mutex()
	stopping bool
	serving  bool
	// clients is the number of clients that the server handles now (each client
	// has its own thread, see wait_for_clients). Change it only when you hold
	// the mutex.
	clients int
}

// new_server creates a server. Start it with start(), or with listen() and
// serve() to find its port before it accepts clients.
pub fn new_server(options ServerOptions) &Server {
	mut connect := options.connect
	if connect == unsafe { nil } {
		// Each client has its own connection (so they each have their own
		// transaction) in its own thread. They must share the same mutex, see
		// ConnectionOptions.
		mut connection_options := default_connection_options()
		connection_options.mutex = sync.new_rwmutex()
		db_file := options.db_file
		connect = fn [db_file, connection_options] (database string) !&Connection {
			return open_database(db_file, connection_options)
		}
	}

	return &Server{
		options: options
		connect: connect
	}
}

// start listens for clients and serves them until stop() is called.
pub fn (mut s Server) start() ! {
	s.listen()!
	s.serve()!
}

// listen starts to listen on the port, but the server does not accept clients
// until you call serve().
pub fn (mut s Server) listen() ! {
	host := if s.options.host == '' { '127.0.0.1' } else { s.options.host }
	mut family := net.AddrFamily.ip
	mut address := '${host}:${s.options.port}'
	if host.contains(':') {
		family = .ip6
		address = '[${host}]:${s.options.port}'
	}

	s.listener = net.listen_tcp(family, address) or {
		return error('cannot listen on ${address}: ${err}')
	}
}

// address is the address and port that the server listens on, such as
// "127.0.0.1:3210" or "[::]:3210".
pub fn (s &Server) address() !string {
	if s.listener == unsafe { nil } {
		return error('server is not listening')
	}

	return s.listener.addr()!.str()
}

// port is the port that the server listens on, which is only known after
// listen() when ServerOptions.port is 0.
pub fn (s &Server) port() !int {
	if s.listener == unsafe { nil } {
		return error('server is not listening')
	}

	return s.listener.addr()!.port()!
}

// serve accepts clients until stop() is called. Each client is handled in its
// own thread.
pub fn (mut s Server) serve() ! {
	if s.listener == unsafe { nil } {
		return error('server is not listening')
	}

	s.mutex.lock()
	if s.stopping {
		s.mutex.unlock()
		return
	}
	s.serving = true
	s.mutex.unlock()

	for {
		mut conn := s.accept() or {
			if s.options.verbose { s.log('${err}') }
			continue
		}

		// stop holds the mutex while it connects to wake up this loop. Thus,
		// the loop does not close the listener (below) before stop connects.
		s.mutex.lock()
		stopping := s.stopping
		s.mutex.unlock()
		if stopping {
			conn.close() or {}
			unsafe { free(conn) }
			break
		}

		s.mutex.lock()
		s.clients++
		s.mutex.unlock()
		spawn s.handle_client(mut conn)
	}

	// serve closes the listener, not stop. If stop closes it, a new listener
	// can get the same file descriptor while serve is about to wait for a
	// client. Then serve accepts the clients of the new listener.
	s.listener.close()!
}

// accept waits for the next client. A test can make it fail with the "accept"
// fault, which disconnects the client, see fault.v.
fn (mut s Server) accept() !&net.TcpConn {
	mut conn := s.listener.accept()!

	// Like with PostgreSQL, a client can wait for as long as it wants between
	// statements. If there is no change to the timeout, V disconnects the
	// client after 30 seconds.
	conn.set_read_timeout(net.infinite_timeout)

	fault_point('accept') or {
		conn.close() or {}
		unsafe { free(conn) }
		return err
	}

	return conn
}

// stop stops accepting new clients. Clients that are already connected are not
// disconnected.
pub fn (mut s Server) stop() ! {
	if s.listener == unsafe { nil } {
		return
	}
	address := s.address()!

	s.mutex.lock()
	defer {
		s.mutex.unlock()
	}
	if s.stopping {
		return
	}
	s.stopping = true

	if !s.serving {
		s.listener.close()!
		return
	}

	// A connection wakes up serve, which closes the listener. stop holds the
	// mutex until it connects. If not, serve can wake up for a different
	// client, find that the server stops, and close the listener first. On
	// Windows, a connection to a closed port fails only after about 2 seconds.
	// Locals, because -autofree does not free a call result that is the
	// receiver of a call, or a local that is only an argument.
	ipv4 := address.replace('0.0.0.0:', '127.0.0.1:')
	target := ipv4.replace('[::]:', '[::1]:')
	defer {
		$if autofree {
			unsafe { target.free() }
		}
	}
	mut wake := net.dial_tcp(target)!
	wake.close()!
	unsafe { free(wake) }
}

// handle_client runs in its own thread for each client. An error only
// disconnects that client.
fn (s &Server) handle_client(mut c net.TcpConn) {
	s.serve_client(mut c)
	// accept made the connection.
	unsafe { free(&c) }
	// After this, the thread does not use the server (see wait_for_clients).
	mut server := unsafe { s }
	server.mutex.lock()
	server.clients--
	server.mutex.unlock()
}

// wait_for_clients waits until all of the clients that the server accepted
// disconnect, and their threads stop using the server. Then, after the server
// stops, it is safe to free the server (see stop).
fn (mut s Server) wait_for_clients() {
	for {
		s.mutex.lock()
		clients := s.clients
		s.mutex.unlock()
		if clients == 0 {
			return
		}
		time.sleep(time.millisecond)
	}
}

@[manualfree]
fn (s &Server) serve_client(mut c net.TcpConn) {
	mut conn := new_pg_conn(c)
	defer {
		conn.release()
		unsafe { free(conn) }
	}
	conn.lower_case_names = s.options.lower_case_names
	// The server reads the startup message in an arena (with -d vsql_arena).
	// The arena stays until the client disconnects, because the startup
	// message has the name of the database.
	h, paused := kept_arena_begin()
	defer {
		arena_free_handle(h)
	}
	database := conn.accept() or {
		kept_arena_end(h, paused)
		if s.options.verbose { s.log('error: ${err}') }
		c.close() or {}
		return
	}
	kept_arena_end(h, paused)
	// The function is manualfree, so it frees the name. With -d vsql_arena,
	// the arena frees it.
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { database.free() }
			}
		}
	}

	mut db := s.connect(database) or {
		if s.options.verbose { s.log('cannot open database: ${err}') }
		conn.write_error_result(err) or {}
		conn.flush() or {}
		c.close() or {}
		return
	}

	s.handle_conn(mut db, mut conn, database) or {
		if s.options.verbose {
			s.log('error: ${err}')
		}
		unsafe { free_error(err) }
	}

	// If a client disconnects in the middle of a transaction, the server rolls
	// back the transaction.
	db.rollback_after_error() or {
		if s.options.verbose {
			s.log('error: ${err}')
		}
		unsafe { free_error(err) }
	}
	db.close()

	c.close() or {}
	if s.options.verbose { s.log('disconnected') }
}

fn (s &Server) log(message string) {
	if s.options.verbose {
		println(message)
	}
}

// is_empty_query is true if a query has only white space, comments and
// semicolons. A query that the lexer cannot tokenize is not empty, so the
// client gets its error.
fn is_empty_query(query string) bool {
	tokens := tokenize(query) or {
		unsafe { free_error(err) }
		return false
	}

	return tokens.all(it.token == token_operator_semicolon)
}

// is_pg_set is true if a query is a PostgreSQL SET of a run-time parameter:
// SET [ SESSION | LOCAL ] <name> { TO | = } ... The name is an identifier and
// not a key word, so the query is never a SET statement of the SQL standard.
fn is_pg_set(query string) bool {
	tokens := tokenize(query) or {
		unsafe { free_error(err) }
		return false
	}
	mut i := 0
	if tokens.len == 0 || tokens[i].token != token_set {
		return false
	}
	i++
	if i < tokens.len && tokens[i].token in [token_session, token_local] {
		i++
	}

	return i + 1 < tokens.len && tokens[i].token == token_literal_identifier
		&& tokens[i + 1].token in [token_to, token_operator_equals]
}

// rewrite_pg_syntax changes the PostgreSQL syntax of a query into SQL:
//
// - The PostgreSQL type of a cast ("x::int8") becomes an SQL type
//   ("x::BIGINT", see pg_type_name). The "::" itself is a cast in vsql
//   (V303-01).
// - It removes "pg_catalog." before a name, because the system catalog is in
//   the default schema.
// - The function current_schema() becomes the value CURRENT_SCHEMA.
// - A NULL column without a type gets a type (see pg_is_untyped_null).
//
// It does not change text in quotes or comments.
fn rewrite_pg_syntax(query string) string {
	mut out := []u8{}
	mut i := 0
	for i < query.len {
		ch := query[i]

		// Copy strings, delimited identifiers and comments as they are.
		mut end := i
		if ch == `'` || ch == `"` {
			end = i + 1
			for end < query.len {
				if query[end] == ch {
					if end + 1 < query.len && query[end + 1] == ch {
						end += 2
						continue
					}
					break
				}
				end++
			}
			end = if end < query.len { end + 1 } else { end }
		} else if query[i..].starts_with('--') {
			end = query.index_after('\n', i) or { query.len }
		} else if query[i..].starts_with('/*') {
			end = query.index_after('*/', i) or { query.len - 2 } + 2
		}
		if end > i {
			out << query[i..end].bytes()
			i = end
			continue
		}

		if i + pg_catalog_prefix.len <= query.len
			&& query[i..i + pg_catalog_prefix.len].to_lower() == pg_catalog_prefix
			&& (i == 0 || !is_pg_name_byte(query[i - 1])) {
			i += pg_catalog_prefix.len
			continue
		}

		// current_schema() is a function in PostgreSQL, but CURRENT_SCHEMA is a
		// value without parentheses in SQL.
		if query[i..].to_lower().starts_with('current_schema()')
			&& (i == 0 || !is_pg_name_byte(query[i - 1])) {
			out << 'CURRENT_SCHEMA'.bytes()
			i += 'current_schema()'.len
			continue
		}

		if pg_is_untyped_null(query, i, out) {
			out << 'CAST(NULL AS BIGINT)'.bytes()
			i += 4
			continue
		}

		if query[i..].starts_with('::') {
			mut type_start := i + 2
			for type_start < query.len && query[type_start] == ` ` {
				type_start++
			}
			mut type_end := type_start
			for type_end < query.len && is_pg_name_byte(query[type_end]) {
				type_end++
			}
			out << '::${pg_type_name(query[type_start..type_end])}'.bytes()
			i = type_end
			continue
		}

		out << ch
		i++
	}

	return out.bytestr()
}

const pg_catalog_prefix = 'pg_catalog.'

// pg_is_untyped_null is true for a NULL at i that is a column of a select list
// (after a comma or SELECT, and before AS). PostgreSQL lets this NULL have no
// type. Clients use it for a size in a UNION, so its type becomes BIGINT.
fn pg_is_untyped_null(query string, i int, out []u8) bool {
	if i + 4 > query.len || query[i..i + 4].to_upper() != 'NULL'
		|| (i + 4 < query.len && is_pg_name_byte(query[i + 4])) {
		return false
	}
	before := out.bytestr().trim_right(' \t\n').to_upper()
	if !before.ends_with(',') && !(before.ends_with('SELECT')
		&& (before.len == 6 || !is_pg_name_byte(before[before.len - 7]))) {
		return false
	}
	after := query[i + 4..].trim_left(' \t\n').to_upper()

	return after.starts_with('AS') && (after.len == 2 || !is_pg_name_byte(after[2]))
}

fn is_pg_name_byte(ch u8) bool {
	return ch.is_letter() || ch.is_digit() || ch == `_` || ch == `.`
}

// pg_type_name is the SQL type for a PostgreSQL type of a cast. A text type,
// and a type that names an object (such as regtype), is a VARCHAR(255). The
// SQL type of any other name is the name in upper case.
fn pg_type_name(name string) string {
	lower := name.to_lower().trim_string_left(pg_catalog_prefix)
	return match lower {
		'int2' { 'SMALLINT' }
		'int', 'int4', 'oid' { 'INTEGER' }
		'int8' { 'BIGINT' }
		'float4' { 'REAL' }
		'float8' { 'DOUBLE PRECISION' }
		'bool' { 'BOOLEAN' }
		'text', 'name', 'regtype', 'regclass', 'regproc', 'regnamespace' { 'VARCHAR(255)' }
		else { lower.to_upper() }
	}
}

// PGQueryKind is what the server does with a query from a client, see
// Server.rewrite_query.
enum PGQueryKind {
	// statement is run.
	statement
	// empty is a query without a statement. The reply is an
	// EmptyQueryResponse.
	empty
	// ignored_set is a PostgreSQL SET (see ServerOptions.ignore_pg_set). The
	// server does not run it, and the reply is "SET".
	ignored_set
}

// PGQuery is the result of rewrite_query. It is a struct, because -autofree
// does not free the values of a multiple return. text is a copy.
struct PGQuery {
	kind PGQueryKind
	text string
}

// rewrite_query returns what to do with a query from a client, and the
// statement to run, with the changes that the ServerOptions make. It is the
// same for the simple and the extended query protocol.
fn (s &Server) rewrite_query(query string) PGQuery {
	// Only the reply of the server is different. The standard has no empty
	// statement, so it is still an error for Connection.query.
	if is_empty_query(query) {
		return PGQuery{.empty, query.clone()}
	}

	if s.options.ignore_pg_set && is_pg_set(query) {
		return PGQuery{.ignored_set, query.clone()}
	}

	if s.options.rewrite_pg_syntax {
		return PGQuery{.statement, rewrite_pg_syntax(query)}
	}

	return PGQuery{.statement, query.clone()}
}

// is_pg_begin returns true if the result of the query needs the tag BEGIN, like
// PostgreSQL. vsql runs BEGIN as START TRANSACTION (V114-01). JDBC starts a
// transaction with BEGIN, and fails if the tag is not BEGIN.
//
// The caller makes the BEGIN result. A function that returns either a new
// result or its parameter makes -autofree free the result twice.
fn is_pg_begin(query string, result Result) bool {
	return result.msg == 'START TRANSACTION'
		&& query.trim_left(' \t\r\n').to_upper().starts_with('BEGIN')
}

fn (s &Server) handle_conn(mut db Connection, mut conn PGConn, database string) ! {
	// Register the functions and tables that PostgreSQL clients use when they
	// connect (see Connection.register_postgresql).
	db.register_postgresql(database)!

	h, paused := kept_arena_begin()
	conn.write_ready()!
	kept_arena_end(h, paused)
	arena_free_handle(h)
	if s.options.verbose { s.log('connected') }

	// The server handles each message in an arena of its own (with
	// -d vsql_arena), and frees the arena after the message. The data that
	// stays for later messages is not in that arena. This data is the buffers
	// of conn, and the prepared statements and portals of the extended query
	// protocol. A statement runs in an arena of its own.
	mut extended := &PGExtendedState{}
	defer {
		extended.release()
		unsafe { free(extended) }
	}
	for {
		mh, mpaused := kept_arena_begin()
		more := s.handle_message(mut db, mut conn, mut extended) or {
			if s.options.verbose { s.log('error: ${err}') }
			false
		}
		kept_arena_end(mh, mpaused)
		arena_free_handle(mh)
		if !more {
			break
		}
	}
}

// handle_message handles the next message from the client. It returns false
// when the client disconnects.
fn (s &Server) handle_message(mut db Connection, mut conn PGConn, mut extended PGExtendedState) !bool {
	msg_type := conn.read_byte()!
	match msg_type {
		`Q` { // Query
			text := conn.read_query()!
			rewritten := s.rewrite_query(text)
			kind := rewritten.kind
			query := rewritten.text
			match kind {
				.empty {
					if s.options.verbose { s.log('query: ${query}') }
					conn.write_empty_query_response()!
				}
				.ignored_set {
					if s.options.verbose { s.log('ignored: ${query}') }
					conn.write_command_complete('SET')!
				}
				.statement {
					if s.options.verbose { s.log('query: ${query}') }

					if result := pg_query(mut db, query) {
						for warning in db.warnings {
							conn.write_notice(warning)!
						}

						if s.options.verbose { s.log('response: ${result}') }
						if is_pg_begin(query, result) {
							begin := Result{
								msg: 'BEGIN'
							}
							conn.write_result(begin)!
						} else {
							conn.write_result(result)!
						}
					} else {
						if s.options.verbose { s.log('error: ${err}') }
						conn.write_error_result(err)!
					}
				}
			}

			conn.write_ready_for_query()!
		}
		`P`, `B`, `D`, `E`, `C`, `H`, `S` {
			mut msg := conn.read_message()!
			s.handle_extended(mut db, mut conn, mut extended, msg_type, mut msg)!
		}
		`X` { // Terminate
			// Do not read the rest of the message, because the server
			// disconnects.
			return false
		}
		else {
			return error('unknown message: ${msg_type.str()}')
		}
	}

	return true
}

// pg_query runs a statement for the client. It pauses the arena of the
// message, because the statement runs in an arena of its own. The result is in
// an arena of its own, and you must free it (see Result.free).
fn pg_query(mut db Connection, query string) !Result {
	paused := arena_pause()
	defer {
		arena_resume(paused)
	}
	db.clear_warnings()
	return db.query(query)
}

// PGExtendedState is the state of a client that uses the extended query
// protocol. In this protocol, a query is a Parse, Bind, Describe and Execute
// message, and then a Sync.
struct PGExtendedState {
mut:
	// statements are the prepared statements that Parse made, by name. The
	// unnamed statement has an empty name.
	statements map[string]&PGStatement
	// portals are the prepared statements that Bind gave values to, by name.
	// The unnamed portal has an empty name.
	portals map[string]&PGPortal
	// failed is true after an error, until the next Sync. Like PostgreSQL, the
	// server ignores all of the other messages until then, because they can
	// depend on the message that failed.
	failed bool
}

// release frees the prepared statements and portals, after the client
// disconnects.
fn (mut state PGExtendedState) release() {
	paused := arena_pause()
	defer {
		arena_resume(paused)
	}
	state.clear_portals()
	for _, mut statement in state.statements {
		statement.unref()
	}
	// Do not use map.free(), because it makes a new map (with -autofree).
	unsafe {
		free_map(&state.statements)
		free_map(&state.portals)
	}
}

// clear_portals frees all of the portals.
fn (mut state PGExtendedState) clear_portals() {
	for _, mut portal in state.portals {
		portal.release()
	}
	state.portals.clear()
}

// PGStatement is a prepared statement of the extended query protocol. Its
// memory is not in the arena of a message (see Server.handle_conn), because it
// stays for later messages. It stays until the client closes (or replaces) it
// and no portal uses it.
@[heap]
struct PGStatement {
	// query is the statement after the changes of Server.rewrite_query.
	query string
	kind  PGQueryKind
	// stmt is set only when kind is statement.
	stmt ?PreparedStmt
	// parameter_oids are the types of the parameters that the client gave in
	// the Parse message, where 0 is no type. There can be fewer of them than
	// there are parameters.
	parameter_oids []int
mut:
	// refs is the number of portals that use the statement, plus one while
	// PGExtendedState.statements contains it.
	refs int
}

// unref removes a reference to the statement. After it removes the last
// reference, it frees the statement.
@[manualfree]
fn (mut s PGStatement) unref() {
	s.refs--
	if s.refs > 0 {
		return
	}
	if stmt := s.stmt {
		mut prepared := stmt
		prepared.free()
	}
	unsafe {
		s.query.free()
		s.parameter_oids.free()
		free(s)
	}
}

// PGPortal is a prepared statement that has values for its parameters. An
// Execute runs it. Its params and formats are in an arena of its own (with
// -d vsql_arena), and its result is in the arena of the result.
@[heap]
struct PGPortal {
	statement &PGStatement
	params    map[string]Value
	// formats are the format codes of the columns of its result, see pg_format.
	formats []int
	arena   voidptr
mut:
	// executed is true after the statement runs, and result is its result. An
	// Execute with a maximum number of rows sends up to that many rows, from
	// next. The next Execute of the portal sends the rows that are left.
	executed bool
	result   Result
	next     int
}

// release frees the portal, and removes its reference to the statement.
@[manualfree]
fn (mut p PGPortal) release() {
	p.result.free()
	mut statement := p.statement
	statement.unref()
	arena_free_handle(p.arena)
	unsafe { free(p) }
}

// handle_extended handles a message of the extended query protocol. An error
// is sent to the client, after which every message is ignored until a Sync.
fn (s &Server) handle_extended(mut db Connection, mut conn PGConn, mut state PGExtendedState, msg_type u8, mut msg PGMessage) ! {
	// If there is no transaction that a statement started, a Sync ends the
	// implicit transaction of the statements since the last Sync. Like
	// PostgreSQL, the portals of that transaction are then gone.
	if msg_type == `S` {
		if s.options.verbose { s.log('sync') }
		state.failed = false
		if !db.in_transaction() {
			paused := arena_pause()
			state.clear_portals()
			arena_resume(paused)
		}
		conn.write_ready_for_query()!
		return
	}

	if state.failed {
		if s.options.verbose { s.log('ignored: ${msg_type.ascii_str()}') }
		return
	}

	s.handle_extended_message(mut db, mut conn, mut state, msg_type, mut msg) or {
		if s.options.verbose { s.log('error: ${err}') }
		conn.write_error_result(err)!
		state.failed = true
	}
}

fn (s &Server) handle_extended_message(mut db Connection, mut conn PGConn, mut state PGExtendedState, msg_type u8, mut msg PGMessage) ! {
	match msg_type {
		`P` { // Parse
			name := msg.read_string()!
			text := msg.read_string()!
			rewritten := s.rewrite_query(text)
			kind := rewritten.kind
			query := rewritten.text
			mut oids := []int{}
			for _ in 0 .. msg.read_int16()! {
				oids << msg.read_int32()!
			}
			if name != '' && name in state.statements {
				return pg_error('42P05', 'prepared statement "${name}" already exists')
			}

			if s.options.verbose { s.log('parse ${pg_name(name)}: ${query}') }
			stmt := if kind == .statement {
				?PreparedStmt(pg_prepare(mut db, query, oids)!)
			} else {
				?PreparedStmt(none)
			}
			paused := arena_pause()
			if mut old := state.statements[name] {
				old.unref()
			}
			state.statements[name] = &PGStatement{
				query:          query.clone()
				kind:           kind
				stmt:           stmt
				parameter_oids: oids.clone()
				refs:           1
			}
			arena_resume(paused)
			conn.write_empty_message(`1`)! // ParseComplete
		}
		`B` { // Bind
			portal_name := msg.read_string()!
			statement_name := msg.read_string()!
			mut statement := state.find_statement(statement_name)!
			h, paused := kept_arena_begin()
			params, formats := pg_bind(mut msg, statement) or {
				kept_arena_end(h, paused)
				e := db.error_copy(err)
				arena_free_handle(h)
				return e
			}
			kept_arena_end(h, paused)

			if s.options.verbose {
				name := pg_name(portal_name)
				values := pg_params_str(params)
				s.log('bind ${name}: ${values}')
			}
			heap := arena_pause()
			if mut old := state.portals[portal_name] {
				old.release()
			}
			statement.refs++
			state.portals[portal_name] = &PGPortal{
				statement: statement
				params:    params
				formats:   formats
				arena:     h
			}
			arena_resume(heap)
			conn.write_empty_message(`2`)! // BindComplete
		}
		`D` { // Describe
			if msg.read_byte()! == `S` {
				statement_name := msg.read_string()!
				statement := state.find_statement(statement_name)!
				oids := statement.parameter_types()
				conn.write_parameter_description(oids)!

				// The values of the parameters are not known yet, but each one
				// needs a value to find the columns.
				mut params := map[string]Value{}
				for i in 1 .. oids.len + 1 {
					params['?${i}'] = new_null_value(.is_varchar)
				}
				conn.write_columns(statement.columns(params)!, [])!
			} else {
				portal_name := msg.read_string()!
				portal := state.find_portal(portal_name)!
				conn.write_columns(portal.statement.columns(portal.params)!, portal.formats)!
			}
		}
		`E` { // Execute
			name := msg.read_string()!
			max_rows := msg.read_int32()!
			mut portal := state.find_portal(name)!
			s.execute_portal(mut db, mut conn, mut portal, max_rows)!
		}
		`C` { // Close
			is_statement := msg.read_byte()! == `S`
			name := msg.read_string()!
			paused := arena_pause()
			if is_statement {
				if mut statement := state.statements[name] {
					statement.unref()
					state.statements.delete(name)
				}
			} else {
				if mut portal := state.portals[name] {
					portal.release()
					state.portals.delete(name)
				}
			}
			arena_resume(paused)
			conn.write_empty_message(`3`)! // CloseComplete
		}
		else { // Flush
			conn.flush()!
		}
	}
}

// pg_params_str is the text of the parameters of a Bind message for the log.
// It is a function, because -autofree gives the wrong drops after the text of
// a map in a function (https://github.com/vlang/v/issues/35107).
fn pg_params_str(params map[string]Value) string {
	return params.str()
}

// pg_name is the name of a prepared statement or portal for the log, where an
// empty name is the unnamed one.
fn pg_name(name string) string {
	return if name == '' { '(unnamed)' } else { '"${name}"' }
}

// pg_error is an error that vsql itself does not raise, but that a client of
// the server can get.
fn pg_error(code string, msg string) IError {
	return SQLState{
		code: sqlstate_to_int(code)
		msg:  msg
	}
}

// pg_bind reads the values of the parameters of a Bind message, and the format
// codes of the columns of the result.
fn pg_bind(mut msg PGMessage, statement &PGStatement) !(map[string]Value, []int) {
	mut parameter_formats := []int{}
	for _ in 0 .. msg.read_int16()! {
		parameter_formats << msg.read_int16()!
	}
	mut params := map[string]Value{}
	for i in 0 .. msg.read_int16()! {
		len := msg.read_int32()!
		format := if parameter_formats.len == 1 {
			parameter_formats[0]
		} else {
			parameter_formats[i] or { 0 }
		}
		oid := statement.parameter_oids[i] or { 0 }
		params['?${i + 1}'] = if len < 0 {
			new_null_value(.is_varchar)
		} else {
			pg_parameter(msg.read_bytes(len)!, format, oid)!
		}
	}
	mut formats := []int{}
	for _ in 0 .. msg.read_int16()! {
		formats << msg.read_int16()!
	}

	return params, formats
}

fn (state PGExtendedState) find_statement(name string) !&PGStatement {
	return state.statements[name] or {
		return pg_error('26000', 'prepared statement ${pg_name(name)} does not exist')
	}
}

fn (state PGExtendedState) find_portal(name string) !&PGPortal {
	return state.portals[name] or { return pg_error('34000', 'portal ${pg_name(name)} does not exist') }
}

// pg_prepare prepares a statement of a Parse message. If the place of a
// parameter does not give its type (such as "SELECT $1"), it is a syntax error.
// But if the client gave the parameter a type, pg_prepare casts it to that type
// (see pg_cast_parameters).
fn pg_prepare(mut db Connection, query string, oids []int) !PreparedStmt {
	// The statement stays for later messages, thus it is not in the arena of
	// the message (see Server.handle_conn).
	paused := arena_pause()
	defer {
		arena_resume(paused)
	}
	if stmt := db.prepare(query) {
		return stmt
	} else {
		if err !is SQLState42601 || oids.all(it == 0) {
			return err
		}
	}

	return db.prepare(pg_cast_parameters(query, oids)!)
}

// pg_cast_parameters puts each parameter (such as "$1") that has a type in oids
// into a CAST to that type. A text type becomes CHARACTER VARYING, and a type
// that pg_format_type does not know stays without a CAST.
fn pg_cast_parameters(query string, oids []int) !string {
	mut out := ''
	mut at := 0
	for token in tokenize(query)! {
		if token.token != token_operator_question_mark {
			continue
		}
		oid := oids[token.str[1..].int() - 1] or { 0 }
		name := if oid in [25, 1042] { 'character varying' } else { pg_format_type(oid, -1) }
		if name == '???' {
			continue
		}
		out += query[at..token.start]
		out += 'CAST(${query[token.start..token.end]} AS ${name.to_upper()})'
		at = token.end
	}

	return out + query[at..]
}

// pg_parameter is the value of a parameter of a Bind message, in a format (0
// for text or 1 for binary). Its type is oid, from the Parse message, or 0 if
// the client did not give a type. Text is a CHARACTER VARYING, and then the
// statement casts it to the type of the parameter (see
// PreparedStmt.with_parameters). The binary format is possible only for a text
// type and the pg_binary_types.
fn pg_parameter(data []u8, format int, oid int) !Value {
	if format == 0 || oid in [25, 1042, 1043] {
		return new_varchar_value(data.bytestr())
	}

	// A loop, because -autofree does not free the result of filter() in a
	// variable (https://github.com/vlang/v/issues/33831).
	mut supported := false
	for i in 0 .. pg_types.len {
		if pg_types[i].oid == oid {
			supported = pg_types[i].len == data.len
			break
		}
	}
	if !supported {
		return sqlstate_0a000('binary format of parameter type ${oid} is not supported')
	}

	return match oid {
		16 { new_boolean_value(data[0] != 0) }
		20 { new_bigint_value(i64(binary.big_endian_u64(data))) }
		21 { new_smallint_value(i16(binary.big_endian_u16(data))) }
		23 { new_integer_value(int(i32(binary.big_endian_u32(data)))) }
		700 { new_real_value(math.f32_from_bits(binary.big_endian_u32(data))) }
		701 { new_double_precision_value(math.f64_from_bits(binary.big_endian_u64(data))) }
		else { sqlstate_0a000('binary format of parameter type ${oid} is not supported') }
	}
}

// parameter_types are the type of each parameter. It is the type that the
// client gave in the Parse message. If there is no type, it is the type from
// the place of the parameter in the statement, or else text.
fn (s PGStatement) parameter_types() []int {
	mut oids := s.parameter_oids.clone()
	if stmt := s.stmt {
		for oids.len < stmt.dynamic_parameter_count() {
			oids << 0
		}
		for i, oid in oids {
			if oid == 0 {
				oids[i] = if typ := stmt.dynamic_parameter_type(i + 1) {
					pg_type_of(typ.typ).oid
				} else {
					25
				}
			}
		}
	}

	return oids
}

// columns are the columns of the result of the statement, or no columns if
// the statement does not return rows.
fn (s PGStatement) columns(params map[string]Value) ![]Column {
	if stmt := s.stmt {
		mut prepared := stmt
		return prepared.columns(params)
	}

	return []Column{}
}

// execute_portal sends the result of a portal, and runs the portal the first
// time. If max_rows is not 0, it sends only up to that many rows. If more rows
// are left, it then sends a PortalSuspended.
fn (s &Server) execute_portal(mut db Connection, mut conn PGConn, mut portal PGPortal, max_rows int) ! {
	if portal.statement.kind == .empty {
		conn.write_empty_query_response()!
		return
	}

	if !portal.executed {
		portal.result = s.run_portal(mut db, mut conn, portal)!
		portal.executed = true
	}

	result := portal.result
	if result.msg != '' {
		conn.write_command_complete(pg_command_tag(result))!
		return
	}

	start := portal.next
	mut end := result.rows.len
	if max_rows > 0 && start + max_rows < end {
		end = start + max_rows
	}
	for portal.next < end {
		conn.write_data_row(result.columns, result.rows[portal.next], portal.formats)!
		portal.next++
	}

	if portal.next < result.rows.len {
		conn.write_empty_message(`s`)! // PortalSuspended
		return
	}

	conn.write_command_complete('SELECT ${end - start}')!
}

// pg_execute runs a prepared statement outside of the arena of the message,
// because the portal keeps its result. The statement runs in an arena of its
// own.
fn pg_execute(mut db Connection, mut prepared PreparedStmt, params map[string]Value) !Result {
	paused := arena_pause()
	defer {
		arena_resume(paused)
	}
	db.clear_warnings()
	return prepared.query(params)
}

// run_portal executes the statement of a portal with its values.
fn (s &Server) run_portal(mut db Connection, mut conn PGConn, portal PGPortal) !Result {
	if stmt := portal.statement.stmt {
		mut prepared := stmt
		if s.options.verbose { s.log('execute: ${portal.statement.query}') }
		result := pg_execute(mut db, mut prepared, portal.params)!
		for warning in db.warnings {
			conn.write_notice(warning)!
		}
		if s.options.verbose { s.log('response: ${result}') }

		if is_pg_begin(portal.statement.query, result) {
			return Result{
				msg: 'BEGIN'
			}
		}
		return result
	}

	// An ignored SET is the only other statement that an Execute can get.
	if s.options.verbose { s.log('ignored: ${portal.statement.query}') }

	return Result{
		msg: 'SET'
	}
}
