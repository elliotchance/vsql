module vsql

// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.4, SQL-environments and their components
// ISO/IEC 9075-1:2023, 4.4.1, SQL-environments
// ISO/IEC 9075-1:2023, 4.4.2, SQL-agents
// ISO/IEC 9075-1:2023, 4.4.3.2, SQL-clients

// AgentOptions are the options for new_agent.
@[params]
pub struct AgentOptions {
pub:
	// catalogs are the paths of more files that are attached as catalogs to the
	// default SQL-connection (see Connection.add_catalog).
	catalogs []string
	// files are the files and directories that the file functions can use on
	// each SQL-connection (see ConnectionOptions.files).
	files []FileAlias
}

// An Agent is an SQL-agent, which runs <direct SQL statement>s on its
// SQL-connections, and is how "vsql cli" runs statements. Unlike a Connection,
// it can run the connection statements: CONNECT TO, SET CONNECTION and
// DISCONNECT. The SQL-connections that are not current are dormant, and each
// keeps its own SQL-session context.
//
// Each SQL-connection is to a different SQL-server (a database file, or a new
// in-memory database). An SQL-transaction can affect more than one SQL-server
// (T262). The part of it on each SQL-connection is a branch, which starts with
// the same characteristics (unless SET LOCAL TRANSACTION changes them). A
// COMMIT or ROLLBACK on any of them ends every branch.
//
// ISO/IEC 9075-2:2023, 4.43.7.2, Encompassing transaction belonging to the SQL-agent
pub struct Agent {
	// ISO/IEC 9075-2:2023, 4.44, SQL-connections
	// ISO/IEC 9075-2:2023, 18.1, <connect statement>, General Rules, 9.a
	// ISO/IEC 9075-2:2023, 18.2, <set connection statement>, General Rules, 4
	default_server string
	options        AgentOptions
mut:
	// default_connection is the default SQL-connection, if it is established.
	default_connection &Connection = unsafe { nil }
	// connections are the other SQL-connections, by name.
	connections map[string]&Connection
	// current is the current SQL-connection, if there is one.
	current &Connection = unsafe { nil }
	// connected is true after the agent ran a connection statement.
	connected bool
pub mut:
	// warnings are the warnings of the last statement.
	warnings []IError
}

// new_agent creates an SQL-agent that does not have any SQL-connections yet.
// default_server is the path of the default SQL-server, which is a database
// file or ":memory:". The default SQL-connection is established when a
// statement is run, or with CONNECT TO DEFAULT.
pub fn new_agent(default_server string, options AgentOptions) Agent {
	return Agent{
		default_server: default_server
		options:        options
	}
}

// direct executes a <direct SQL statement> (see Connection.direct) on the
// current SQL-connection, or a connection statement.
pub fn (mut a Agent) direct(sql_stmt string, options DirectOptions) !Result {
	a.free_warnings()
	a.warnings = []IError{}

	// The agent runs a connection statement itself, not on an
	// SQL-connection. It gives all other text (also a syntax error) to
	// Connection.direct. It empties the warnings first, and after the
	// statement they are the diagnostics of this statement.
	//
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 6.b; ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 7 and 22
	t := start_timer()
	if stmt := parse_connection_statement(sql_stmt) {
		a.connected = true
		elapsed_parse := t.elapsed()
		if stmt is ConnectStatement {
			return stmt.execute(mut a, elapsed_parse)
		}
		if stmt is SetConnectionStatement {
			return stmt.execute(mut a, elapsed_parse)
		}

		return (stmt as DisconnectStatement).execute(mut a, elapsed_parse)
	}

	// A statement after a connection statement does not connect to the
	// default SQL-server again, because the connection statement made that
	// connection dormant or disconnected it.
	//
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 6.b.ii
	if a.current == unsafe { nil } {
		if a.connected {
			return sqlstate_08003('there is no current SQL-connection')
		}
		a.connect_default()!
	}

	mut conn := a.current
	conn.clear_warnings()
	conn.branch_of = a.active_transaction(conn)

	// A COMMIT or ROLLBACK ends every branch of the SQL-transaction.
	if conn.branch_of != none || conn.is_active() {
		if stmt := parse_transaction_end(sql_stmt) {
			if a.active_branches(conn).len > 0 {
				result := a.end_transaction(stmt, sql_stmt, options)!
				a.copy_warnings(conn)
				return result
			}
		}
	}

	// When the SQL-transaction is active on a different SQL-connection, the
	// statement starts a branch of it, also with autocommit. Thus, autocommit
	// does not commit the statement by itself.
	mut conn_options := options
	if conn.branch_of != none {
		conn_options = DirectOptions{
			...options
			autocommit: false
		}
	}

	was_active := conn.is_active()
	result := conn.direct(sql_stmt, conn_options) or {
		a.copy_warnings(conn)
		// An error that rolled back the branch (such as a serialization
		// failure) rolls back the whole SQL-transaction.
		if was_active && !conn.is_active() {
			a.rollback_branches(conn)
		}
		return err
	}
	a.copy_warnings(conn)

	return result
}

// copy_warnings replaces the warnings of the agent with copies of the warnings
// of conn. The copies are the agent's own, because the next statement on conn
// frees the warnings of conn (see Connection.free_warnings).
fn (mut a Agent) copy_warnings(conn &Connection) {
	a.free_warnings()
	a.warnings = conn.warnings.clone()
}

// active_transaction is the characteristics of the SQL-transaction when it
// is active on an SQL-connection other than conn. A transaction of conn is
// then a branch of it.
fn (a Agent) active_transaction(conn &Connection) ?TransactionCharacteristics {
	others := a.active_branches(conn)
	if others.len == 0 {
		return none
	}

	return others[0].current_characteristics()
}

// active_branches are the SQL-connections other than conn that have an active
// branch of the SQL-transaction.
fn (a Agent) active_branches(conn &Connection) []&Connection {
	return a.all_connections().filter(voidptr(it) != voidptr(conn) && it.is_active())
}

// parse_transaction_end returns the statement if sql_stmt is one COMMIT, or
// one ROLLBACK that is not TO SAVEPOINT.
fn parse_transaction_end(sql_stmt string) ?Stmt {
	statements, rest := split_terminated_statements(sql_stmt)
	if statements.len != 1 || rest != '' {
		return none
	}

	stmt := parse_tokens(tokenize(statements[0]) or { return none }, statements[0]) or { return no_value[Stmt](err) }
	if stmt is CommitStatement || (stmt is RollbackStatement && stmt.savepoint == '') {
		return stmt
	}

	return none
}

// end_transaction ends all of the branches of the SQL-transaction with a
// COMMIT or ROLLBACK (with or without AND CHAIN) on the current SQL-connection.
//
// For a COMMIT, it first checks the deferred constraints of the other
// branches. If one of them is not satisfied, it rolls back all of the
// branches, like the COMMIT of one SQL-connection. Then it commits the current
// branch, and then the other branches.
//
// A commit of more than one SQL-server is not atomic. The commit of one of the
// other branches can fail only because of the SQL-server, such as a disk
// error. If it fails, the branches before it stay committed.
//
// ISO/IEC 9075-2:2023, 17.7, <commit statement>, General Rules, 10.a
// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 2.h.i
fn (mut a Agent) end_transaction(stmt Stmt, sql_stmt string, options DirectOptions) !Result {
	mut current := a.current
	mut others := a.active_branches(current)
	chain := if stmt is CommitStatement { stmt.chain } else { (stmt as RollbackStatement).chain }
	end := if stmt is CommitStatement { 'COMMIT' } else { 'ROLLBACK' } + if chain {
		' AND CHAIN'
	} else {
		''
	}

	if stmt is CommitStatement {
		for mut other in others {
			other.query('SET CONSTRAINTS ALL IMMEDIATE') or {
				a.rollback_branches(unsafe { nil })
				return err
			}
		}
	}

	result := current.direct(sql_stmt, options) or {
		a.rollback_branches(current)
		return err
	}
	for mut other in others {
		other.query(end)!
	}

	return result
}

// rollback_branches rolls back every branch of the SQL-transaction other than
// except, which may be nil.
fn (mut a Agent) rollback_branches(except &Connection) {
	for mut other in a.active_branches(except) {
		other.query('ROLLBACK') or {}
	}
}

// connect_default makes the default SQL-connection the current SQL-connection,
// and establishes it if needed. This happens before the first statement that is
// not a connection statement, so call it only to connect sooner. It does
// nothing if there is already a current SQL-connection.
pub fn (mut a Agent) connect_default() ! {
	// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 8.a and 8.b
	if a.current != unsafe { nil } {
		return
	}
	if a.default_connection == unsafe { nil } {
		a.default_connection = a.open_default() or { return sqlstate_08001(err.msg()) }
	}
	a.current = a.default_connection
}

// cancel asks the statement that runs on the current SQL-connection to stop
// (see Connection.cancel), and returns true if there was one. You can call it
// from another thread, or from a signal handler, while direct runs.
pub fn (a &Agent) cancel() bool {
	if a.current == unsafe { nil } {
		return false
	}

	return a.current.cancel()
}

// parse_connection_statement returns the statement if sql_stmt is one
// connection statement that ends with a semicolon.
fn parse_connection_statement(sql_stmt string) ?Stmt {
	statements, rest := split_terminated_statements(sql_stmt)
	if statements.len != 1 || rest != '' {
		return none
	}

	stmt := parse_tokens(tokenize(statements[0]) or { return none }, statements[0]) or { return no_value[Stmt](err) }
	if stmt is ConnectStatement || stmt is SetConnectionStatement || stmt is DisconnectStatement {
		return stmt
	}

	return none
}

// in_transaction is true when any SQL-connection has an active branch of the
// SQL-transaction (see Connection.in_transaction).
pub fn (a Agent) in_transaction() bool {
	return a.all_connections().any(it.in_transaction())
}

// close ends every SQL-connection, which is the end of the SQL-session. If
// commit is true, it commits an active SQL-transaction first (and rolls it back
// if a deferred constraint is not satisfied). If not, it rolls it back.
pub fn (mut a Agent) close(commit bool) ! {
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 3.a and 3.c
	if commit && a.in_transaction() {
		if a.current == unsafe { nil } {
			a.connect_default()!
		}
		a.direct('COMMIT;')!
	}

	for conn in a.all_connections() {
		a.disconnect(conn)
	}
}

// all_connections are the default SQL-connection (if it is established) and
// all of the other SQL-connections.
fn (a Agent) all_connections() []&Connection {
	mut l := []&Connection{}
	if a.default_connection != unsafe { nil } {
		l << a.default_connection
	}
	for _, conn in a.connections {
		l << conn
	}

	return l
}

// open_default establishes an SQL-connection to the default SQL-server.
fn (a Agent) open_default() !&Connection {
	mut conn := open_database(a.default_server, a.connection_options())!
	for catalog in a.options.catalogs {
		conn.add_catalog(catalog_name_from_path(catalog), catalog, default_connection_options())!
	}

	return conn
}

// connection_options are the options of each SQL-connection.
fn (a Agent) connection_options() ConnectionOptions {
	mut options := default_connection_options()
	options.files = a.options.files
	return options
}

// disconnect ends an SQL-connection. If it is the current SQL-connection,
// there is no current SQL-connection after it.
//
// ISO/IEC 9075-2:2023, 18.3, <disconnect statement>, General Rules, 7 and 9
fn (mut a Agent) disconnect(conn &Connection) {
	mut c := unsafe { conn }
	c.close()

	if voidptr(a.default_connection) == voidptr(conn) {
		a.default_connection = unsafe { nil }
	}
	mut names := []string{}
	for name, other in a.connections {
		if voidptr(other) == voidptr(conn) {
			names << name
		}
	}
	for name in names {
		a.connections.delete(name)
	}
	if voidptr(a.current) == voidptr(conn) {
		a.current = unsafe { nil }
	}
}
