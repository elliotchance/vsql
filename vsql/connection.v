// connection.v is the main file and library entry point allows the database to
// be opened.

module vsql

import builtin.closure
import os
import sync
import sync.stdatomic
import time

// The concepts are described by:
//
// ISO/IEC 9075-1:2023, 4.4.3, SQL-implementations
// ISO/IEC 9075-1:2023, 4.4.3.3, SQL-servers

pub const default_schema_name = 'PUBLIC'

// A Connection allows querying and other introspection for a database file. Use
// open() or open_database() to create a Connection.
@[heap]
pub struct CatalogConnection {
	// path is the file name of the database. It can be the special name
	// ':memory:'.
	path         string
	catalog_name string
mut:
	// storage will be replaced when the file is reopend for reading or writing.
	storage Storage
	// options are used when aquiring each file connection.
	options ConnectionOptions
	// virtual_tables can be created independent from the physical schema.
	virtual_tables map[string]VirtualTable
	// write_pending is true when a statement has released its write connection,
	// but finish_write hasn't decided whether to keep its changes yet.
	write_pending bool
	// cancel_state is Connection.cancel_state, so that waiting for a lock stops
	// when the statement is canceled (see IsolationLock.acquire_cancelable).
	cancel_state &stdatomic.AtomicVal[u32] = unsafe { nil }
}

// A Connection allows querying and other introspection for a database file. Use
// open() or open_database() to create a Connection.
@[heap]
pub struct Connection {
mut:
	// V never frees a closure on its own, and every expression that's compiled
	// makes some (see CompileResult). So each statement runs in a frame of
	// lifetime, and the closures it made are released when it ends, see
	// PreparedStmt.query. frame_work runs frame_stmt (or describes
	// frame_describe, see describe_parameters), it's made once so that it isn't
	// a closure that's leaked for each statement.
	lifetime closure.Lifetime
	// kept has the closures that last as long as the connection, which are made
	// when it's opened and when a catalog is added (such as frame_work and the
	// views of the INFORMATION_SCHEMA). They're released when it's closed, see
	// keep. Some of them refer to the connection, so it could never be freed
	// otherwise.
	kept           closure.Lifetime
	frame_work     fn () = unsafe { nil }
	frame_active   bool
	frame_ran      bool
	frame_stmt     &PreparedStmt = unsafe { nil }
	frame_describe ?Stmt
	frame_params   map[string]Value
	frame_result   Result
	frame_err      ?Condition
	// parser_stack is kept between statements, see parse_statement.
	parser_stack []YYSymType
	// arena is the arena of the statement that's running, and arena_kept the
	// one that's reused for each statement (-d vsql_arena, see arena_begin).
	arena      voidptr
	arena_kept voidptr
	// setup_arena is what opening the connection (and adding a catalog or
	// the PostgreSQL functions) allocates, which is kept until it's closed
	// (see setup_arena_begin).
	setup_arena voidptr
	// scratch_arenas are reused while a statement arena is running, one for
	// each level of nesting, and scratch_depth is how many are in use (see
	// scratch_arena_begin).
	scratch_arenas []voidptr
	scratch_depth  int
	// scratch_closures is how many closures the lifetime had when each scratch
	// arena in use started, and deferred_arenas the scratch arenas that are
	// kept until the statement ends, because closures were made while they were
	// pushed (see scratch_arena_release).
	scratch_closures []int
	deferred_arenas  []voidptr
	// statement_cache has the statements that have been parsed, by their text,
	// see prepare.
	statement_cache StatementCache
	catalogs        map[string]&CatalogConnection
	// funcs only needs to be initialized once on open()
	funcs []Func
	// cast_rules are use for CAST() (see cast.v)
	cast_rules map[string]CastFunc
	// unary_operators and binary_operators are for operators (see operators.v)
	unary_operators  map[string]UnaryOperatorFunc
	binary_operators map[string]BinaryOperatorFunc
	// current_schema is where to search for unqualified table names. It will
	// have an initial value of 'PUBLIC'.
	current_schema string
	// current_catalog (also known as the database). It will have an initial value
	// derived from the first database file loaded.
	current_catalog string
	// row_sequence_values holds the values returned by NEXT VALUE FOR for the row
	// currently being evaluated. All NEXT VALUE FOR expressions for the same
	// sequence must return the same value within a row. See begin_row().
	row_sequence_values map[string]i64
	// uuid_v7_timestamp is the timestamp of the last GENERATE_UUID_V7(), in
	// 1/4096 of a millisecond, so that each one is greater than the last (see
	// uuid_v7_timestamp).
	uuid_v7_timestamp u64
	// dry_run is set when expressions are only being evaluated to check for
	// errors (such as an UPDATE that matched no rows). Expressions must not have
	// side effects, like advancing a sequence.
	dry_run bool
	// describing is set while a prepared statement is compiled to find the data
	// type of each dynamic parameter, which are collected in parameter_types (see
	// describe_parameters). compiled_parameters are the dynamic parameters that
	// have been compiled, whether or not their type could be determined.
	describing          bool
	parameter_types     map[string]Type
	compiled_parameters map[string]bool
	// subquery_scopes has one scope for each subquery (in an expression, such as
	// EXISTS) that's being planned or evaluated, the innermost last. A subquery
	// can refer to the columns of the queries that contain it, see SubqueryScope.
	subquery_scopes []SubqueryScope
	// subquery_results has the result of each subquery that has been evaluated
	// in the statement that's executing, by its query (see run_subquery). They're
	// cleared when each statement starts.
	subquery_results map[voidptr]SubqueryResult
	// subquery_tables has the id of each table that's read by a subquery that's
	// planned while collect_subquery_tables is set (see tables_of_subqueries).
	collect_subquery_tables bool
	subquery_tables         []string
	// flagging is true while PreparedStmt.features resolves the names of a
	// statement, see Connection.resolved_features.
	flagging bool
	// flagged_features and flagged_tables are what's been found while flagging.
	// flagged_tables has the tables read by a subquery, or by any part of the
	// query when flag_query_tables is set (for an INSERT).
	flagged_features  []string
	flagged_tables    []string
	flag_query_tables bool
	// next_value_not_allowed is set (to "UNION", etc.) while a query that can't
	// contain a NEXT VALUE FOR is being planned, see Compiler.
	next_value_not_allowed string
	// collect_columns is set while the sort keys of a cursor are being compiled
	// (see DeclareCursor.sort_columns). collected_columns then has the id of each
	// column that a column reference identifies, and correlated_columns has the
	// ids of the columns that each column of a correlation name comes from.
	collect_columns    bool
	collected_columns  map[string]bool
	correlated_columns map[string][]string
	// collected_subquery is set if a subquery is planned while collect_columns
	// is set. The columns that a subquery uses aren't all known until it runs.
	collected_subquery bool
	// in_derived_table is set while a derived table is being planned, but not a
	// subquery in one, see values_aggregation_query.
	in_derived_table bool
	// direct_query_transaction is true when an SQL-transaction was started by
	// a query in direct (see Connection.direct) that hasn't changed anything.
	direct_query_transaction bool
	// direct_query_headers has the header of each catalog (by name) that was
	// read by the first query of that SQL-transaction, see check_direct_query.
	direct_query_headers map[string]Header
	// cursors are the standing cursors that have been declared, by name (see
	// DeclareCursor).
	cursors map[string]&Cursor
	// statement_timestamp is the time (in UTC) and statement_time_zone is the
	// time zone (in minutes) of the statement that's executing. Every <datetime
	// value function> in the statement returns this time, see
	// set_statement_timestamp.
	statement_timestamp time.Time
	statement_time_zone i16
	// session_time_zone is the current default time zone displacement of the
	// SQL-session (in minutes), when SET TIME ZONE has changed it. Otherwise it's
	// none, and the time zone comes from now (see session_now).
	session_time_zone ?i16
	// next_transaction is set by SET TRANSACTION for the next SQL-transaction,
	// whether it's started by START TRANSACTION or implicitly by a statement.
	next_transaction ?TransactionCharacteristics
	// branch_of is the characteristics of the SQL-transaction of the Agent when
	// it's active on another SQL-connection (T262), so that a transaction of
	// this SQL-connection is a branch of it (see Agent.direct).
	branch_of ?TransactionCharacteristics
	// enduring_transaction is set by SET SESSION CHARACTERISTICS. See
	// enduring_characteristics.
	enduring_transaction TransactionCharacteristics
	// savepoints are the savepoints of the current SQL-transaction, oldest first.
	savepoints []Savepoint
	// read_only is the access mode of the current SQL-transaction, see
	// begin_transaction.
	read_only bool
	// isolation_level is the isolation level of the current SQL-transaction.
	isolation_level IsolationLevel = .serializable
	// default_isolation_level is ConnectionOptions.isolation_level, see
	// enduring_characteristics.
	default_isolation_level IsolationLevel = .serializable
	// last_vacuum are the rows of VSQL.LAST_VACUUM, from the last VACUUM of
	// this connection (see VacuumStatement.execute).
	last_vacuum [][]Value
	// last_vacuum_analyze are the rows of VSQL.LAST_VACUUM_ANALYZE, from the
	// last VACUUM ANALYZE of this connection (see VacuumStatement.analyze).
	last_vacuum_analyze [][]Value
	// last_vacuum_arena and last_vacuum_analyze_arena have the rows of
	// last_vacuum and last_vacuum_analyze (-d vsql_arena, see set_last_vacuum).
	last_vacuum_arena         voidptr
	last_vacuum_analyze_arena voidptr
	// error_arena has the last error that a statement returned (-d vsql_arena,
	// see error_copy).
	error_arena voidptr
	// cancel_state is whether a statement is executing (statement_running) and
	// whether it's been asked to stop (statement_canceled), see cancel. It's
	// changed by other threads, so it's only used atomically.
	cancel_state &stdatomic.AtomicVal[u32] = stdatomic.new_atomic[u32](statement_idle)
pub mut:
	// condition_area_limit is the most warnings that are kept during the current
	// SQL-transaction, which is set by DIAGNOSTICS SIZE (see
	// initiate_transaction).
	condition_area_limit int = max_conditions
	// now allows you to override the wall clock that is used. The Time must be
	// in UTC with a separate offset for the current local timezone (in positive
	// or negative minutes).
	now fn () (time.Time, i16) @[required]
	// warnings are SQLSTATE errors that do not stop the execution. For example,
	// if a value must be truncated during a runtime CAST.
	//
	// Warnings are not ever reset, although only 100 of the most recent warnings
	// (or the DIAGNOSTICS SIZE of the SQL-transaction) are retained. This is to be able to collect all warnings during some
	// arbitrary process defined by the application. Instead, you should call
	// clear_warnings() before starting a block of work.
	warnings []Condition
	// warnings_arena has what the conditions of warnings have (-d vsql_arena,
	// see add_warning), and dropped_warnings is how many of them have been
	// dropped from warnings since the arena was made.
	warnings_arena   voidptr
	dropped_warnings int
	// more_conditions is true if a warning has been dropped from warnings since
	// the last clear_warnings(), because there were more than the limit.
	//
	// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.b
	more_conditions bool
}

// open is the convenience function for open_database() with default options.
pub fn open(path string) !&Connection {
	return open_database(path, default_connection_options())
}

// open_database will open an existing database file or create a new file if the
// path does not exist.
//
// If the file does exist, open_database will assume that the file is a valid
// database file (not corrupt). Otherwise unexpected behavior or even a crash
// may occur.
//
// The special file name ":memory:" can be used to create an entirely in-memory
// database. This will be faster but all data will be lost when the connection
// is closed.
//
// open_database can be used concurrently for reading and writing to the same
// file and provides the following default protections:
//
// - Fine: Multiple processes open_database() the same file.
//
// - Fine: Multiple goroutines sharing an open_database() on the same file.
//
// - Bad: Multiple goroutines open_database() the same file.
//
// See ConnectionOptions and default_connection_options().
pub fn open_database(path string, options ConnectionOptions) !&Connection {
	return open_database_named(path, catalog_name_from_path(path), options)
}

// remove_wal_file removes the log of the database at path, if there is one. The
// path of the log is freed, since -autofree doesn't free a string that's passed
// straight to a function (https://github.com/vlang/v/issues/32980).
@[manualfree]
fn remove_wal_file(path string) {
	log_path := wal_path(path)
	// It's only removed if it exists, because -autofree doesn't free the error
	// of a file that doesn't exist either.
	if os.exists(log_path) {
		os.rm(log_path) or {}
	}
	unsafe { log_path.free() }
}

// open_database_named is open_database with a catalog name that doesn't come
// from the file name. The SQL tests use it for a file whose catalog is called
// ":memory:", since a file can't be named ":memory:.vsql" on Windows.
fn open_database_named(path string, catalog_name string, options ConnectionOptions) !&Connection {
	mut init_schema := false

	// If the file doesn't exist we initialize it and reopen it.
	if !os.exists(path) && path != ':memory:' {
		check_page_size(options.page_size)!
		// A log left behind by a file that was deleted must not be copied into
		// this one.
		remove_wal_file(path)
		init_database_file(path, options.page_size)!
		init_schema = true
	}

	mut conn := open_connection(path, catalog_name, options)!
	if init_schema {
		// The file is kept, but the connection must release its session lock.
		conn.query('CREATE SCHEMA public') or {
			// The error is in the connection's error arena, which close frees,
			// so it's copied to the heap. The condition that it's copied
			// through isn't kept.
			h := arena_pause()
			c := condition_of(err)
			e := c.ierror()
			unsafe { free_condition_message(&c) }
			arena_resume(h)
			conn.close()
			return e
		}
	}

	return conn
}

// session_path is the file that every connection to the database at path holds
// a shared lock on. See Storage.recover().
fn session_path(path string) string {
	return '${path}.session'
}

pub fn catalog_name_from_path(path string) string {
	// It's the same as os.base(path).split('.')[0], without the strings and
	// the array that -autofree wouldn't free (it's called before the
	// connection has an arena).
	mut stop := path.len
	for stop > 1 && (path[stop - 1] == `/` || path[stop - 1] == `\\`) {
		stop--
	}
	mut start := 0
	for i in 0 .. stop {
		if path[i] == `/` || path[i] == `\\` {
			start = i + 1
		}
	}
	mut end := stop
	for i in start .. stop {
		if path[i] == `.` {
			end = i
			break
		}
	}

	return path[start..end]
}

// open_connection initiates an SQL-session. Its SQL-session context starts
// with the catalog of the file (and the PUBLIC schema) as the defaults, the
// time zone of the system, no warnings, cursors or prepared statements, and
// no statement that's being executed.
//
// ISO/IEC 9075-2:2023, 18.1, <connect statement>, General Rules, 13, 13.f, 13.g, 13.j, 13.k and 13.m
@[manualfree]
fn open_connection(path string, catalog_name string, options ConnectionOptions) !&Connection {
	h := connection_arena_new()
	mut made := &Connection{
		current_catalog:         catalog_name.clone()
		current_schema:          default_schema_name
		now:                     default_now
		isolation_level:         options.isolation_level
		default_isolation_level: options.isolation_level
		enduring_transaction:    TransactionCharacteristics{
			isolation_level: options.isolation_level
		}
	}
	mut conn := connection_to_heap(mut made, h)

	conn.lifetime = closure.new_lifetime()
	conn.kept = closure.new_lifetime()
	mut work := &KeptWork{
		open:         true
		catalog_name: catalog_name
		path:         path
		options:      options
	}
	conn.keep(mut work) or {
		conn.close()
		return err
	}

	return conn
}

// KeptWork is the work of opening a connection or adding a catalog, which is
// run by Connection.keep.
@[heap]
struct KeptWork {
	open bool
	// postgresql registers the functions and tables of PostgreSQL clients,
	// rather than adding a catalog (see Connection.register_postgresql).
	postgresql   bool
	pg_database  string
	catalog_name string
	path         string
	options      ConnectionOptions
mut:
	conn &Connection = unsafe { nil }
	ran  bool
	err  ?Condition
}

// keep runs work in a frame of kept, so that the closures it makes are released
// when the connection is closed. The closure that runs it can't be released
// (it isn't part of the frame), so it only refers to work, which is cleared
// afterwards. If another lifetime already has a frame on this thread (a
// connection that's opened by a statement), the work just runs in that frame.
fn (mut conn Connection) keep(mut work KeptWork) ! {
	work.conn = conn
	run := fn [mut work] () {
		work.ran = true
		work.run() or { work.err = condition_of(err) }
	}
	conn.kept.frame(run) or {
		if !work.ran {
			run()
		}
	}

	err := work.err
	work.conn = unsafe { nil }
	work.err = none
	if e := opt_copy(err) {
		return e.ierror()
	}
}

fn (mut work KeptWork) run() ! {
	mut conn := work.conn
	h := conn.setup_arena_begin()
	defer {
		setup_arena_end(h)
	}
	if work.postgresql {
		register_pg_functions(mut conn, work.pg_database)!
		register_pg_virtual_tables(mut conn, work.pg_database)!
		return
	}
	if work.open {
		conn.make_frame_work()
		register_builtin_funcs(mut conn)!
		register_operators(mut conn)
	}

	conn.add_catalog_now(work.catalog_name, work.path, work.options)!
}

// register_postgresql registers the functions and tables that PostgreSQL
// clients use (see register_pg_functions and register_pg_virtual_tables). They
// are registered in a frame of kept, like the built-in functions, because their
// closures refer to the catalog. Otherwise those closures, and so the whole
// database, would never be released, even after the connection is closed.
fn (mut conn Connection) register_postgresql(database string) ! {
	mut work := &KeptWork{
		postgresql:  true
		pg_database: database
	}
	conn.keep(mut work)!
}

// make_frame_work makes frame_work, see Connection.lifetime.
fn (mut conn Connection) make_frame_work() {
	conn.frame_work = fn [mut conn] () {
		conn.frame_ran = true
		if stmt := opt_copy(conn.frame_describe) {
			conn.describe_statement(stmt, conn.frame_params) or { conn.frame_err = condition_of(err) }
			return
		}
		mut p := conn.frame_stmt
		conn.frame_result = p.query_statement(conn.frame_params) or {
			conn.frame_err = condition_of(err)
			Result{}
		}
	}
}

// close releases the session lock of each file catalog, closes its files, and
// releases the closures it kept (see keep). The last connection to a file also
// removes its write-ahead log and lock files, see remove_log and
// remove_lock_files. The connection must not be used after it's closed.
pub fn (mut conn Connection) close() {
	conn.kept.dispose() or {}
	// It fails if a statement of the connection is running (the connection is
	// closed by a statement), which keeps its closures until it ends.
	conn.lifetime.dispose() or {}
	// What closing the files makes (such as the paths of the lock files) is
	// freed with the connection's arena (see setup_arena_begin).
	setup_h := conn.setup_arena_begin()
	for _, mut catalog in conn.catalogs {
		if catalog.path != ':memory:' {
			catalog.storage.isolation.close()
			catalog.storage.deferral.close()

			// It's the last connection if it can get the session lock exclusively.
			last := catalog.storage.session.try_exclusive() or { false }
			if last {
				// The log is kept if it can't be removed, and the next connection
				// recovers it as usual.
				catalog.remove_log() or {}
			}
			catalog.storage.close_files()
			if last {
				catalog.remove_lock_files()
			}
			catalog.storage.session.close()
		}
	}
	setup_arena_end(setup_h)
	conn.arena_close()
	$if autofree {
		// open_connection allocated the connection, and arena_close freed
		// what it has.
		unsafe { free(conn) }
	}
}

pub fn (mut conn Connection) add_catalog(catalog_name string, path string, options ConnectionOptions) ! {
	mut work := &KeptWork{
		catalog_name: catalog_name
		path:         path
		options:      options
	}
	conn.keep(mut work)!
}

fn (mut conn Connection) add_catalog_now(catalog_name string, path string, options ConnectionOptions) ! {
	if catalog_name in conn.catalogs {
		return sqlstate_42p04(catalog_name)
	}

	// A file uses the page size it was created with.
	if path == ':memory:' {
		check_page_size(options.page_size)!
	}

	// This is really only used when path == ':memory:' but we must supply
	// something to satisfy V's checker. It will be replaced if it's using file
	// storage.
	mut pager := new_memory_pager()
	btree := new_btree(pager, options.page_size)

	mut catalog := &CatalogConnection{
		catalog_name: catalog_name
		path:         path
		storage:      new_storage(btree)
		options:      options
		cancel_state: conn.cancel_state
	}
	catalog.storage.catalog = catalog

	if path != ':memory:' {
		catalog.storage.session = session_lock(session_path(path))!
		catalog.storage.cache_size = options.cache_size
		catalog.storage.isolation = IsolationLock{
			path: isolation_path(path)
		}
		catalog.storage.deferral = IsolationLock{
			path: deferral_path(path)
		}
		catalog.storage.log = WalLog{
			path:       wal_path(path)
			full_fsync: options.full_fsync
		}
		catalog.recover_log() or {
			catalog.storage.session.close()
			catalog.storage.close_files()
			return err
		}
	}

	register_information_schema(mut catalog)!
	register_vsql_schema(mut catalog)!

	in_transaction := conn.in_transaction()

	// A catalog added during a transaction joins it, so it must be locked
	// first, see isolation.v.
	if in_transaction && conn.isolation_level.locks_transaction() {
		catalog.lock_transaction(conn.read_only) or {
			catalog.storage.session.close()
			catalog.storage.isolation.close()
			catalog.storage.deferral.close()
			catalog.storage.close_files()
			return err
		}
	}
	conn.catalogs[catalog_name] = catalog

	// A new catalog in memory needs its PUBLIC schema. The schema name includes
	// the catalog, so the current catalog doesn't change. The catalog name is
	// delimited because it's the exact name, which can be lower case.
	if path == ':memory:' {
		conn.query('CREATE SCHEMA "${catalog_name.replace('"', '""')}".public')!
	}

	// It joins the SQL-transaction without changing anything (unless it's
	// REPEATABLE READ, see CatalogConnection.start_transaction), and becomes
	// active with the next statement that changes the database.
	if in_transaction {
		catalog.start_transaction(conn.isolation_level)!
		conn.finish_write(true)!

		// Rolling back to a savepoint from before it joined the transaction undoes
		// everything since it joined.
		for mut savepoint in conn.savepoints {
			h := kept_arena_push(savepoint.arena)
			savepoint.catalogs[catalog_name.clone()] = catalog.storage.savepoint_state()
			kept_arena_pop(savepoint.arena, h)
		}
	}
}

// recover_log copies the log into the database file when it's the first
// connection to the file, because the power may have failed since the last
// connection, which loses changes to the database file that weren't synced. If
// there's another connection, then the power hasn't failed since it opened.
fn (mut conn CatalogConnection) recover_log() ! {
	conn.storage.log.sync()
	if !wal_has_statements(mut conn.storage.log) || !conn.storage.session.try_exclusive()! {
		return
	}

	// The session lock must go back to shared even if copying the log fails,
	// otherwise no other connection can open the database.
	conn.replay_log() or {
		conn.storage.session.shared() or {}
		return err
	}
	conn.storage.session.shared()!
}

// remove_log removes the log when the last connection to the file is closed
// (see Connection.close), like SQLite removes its -wal file. A connection that
// isn't the last one leaves it as it is, because another connection is using
// it. The database file is synced first, so the log has nothing that isn't on
// the disk. If the process stops before the log is removed, the next
// connection copies it again, which doesn't change the file.
fn (mut conn CatalogConnection) remove_log() ! {
	conn.options.mutex.@lock()
	defer {
		conn.options.mutex.unlock()
	}

	conn.lock_file(true)!
	defer {
		conn.unlock_file(true)
	}

	if !conn.storage.log.file.is_opened {
		return
	}

	if wal_has_statements(mut conn.storage.log) {
		wal_recover(mut conn.storage.file, conn.path, mut conn.storage.log)!
		fsync(conn.storage.file, conn.path, conn.storage.log.full_fsync)!
	}

	crash_point()
	fault_point('remove_log')!
	conn.storage.log.file.close()
	os.rm(conn.storage.log.path)!
}

// replay_log copies the log into the database file, see recover_log.
fn (mut conn CatalogConnection) replay_log() ! {
	conn.options.mutex.@lock()
	defer {
		conn.options.mutex.unlock()
	}

	conn.lock_file(true)!
	defer {
		conn.unlock_file(true)
	}

	wal_replay(mut conn.storage.file, conn.path, mut conn.storage.log) or { return io_error(err) }
}

// lock_file opens the database file (unless it's already open, see
// Storage.file) and locks it. Another process may have replaced the file while
// it wasn't locked, in which case it's opened and locked again. Windows doesn't
// let a file that's open be replaced (see FileIdentity), so it's never opened
// again there.
fn (mut conn CatalogConnection) lock_file(exclusive bool) ! {
	for {
		conn.storage.open_file(conn.path)!
		if exclusive {
			flock_lock_exclusive(mut conn.storage.data_lock, conn.storage.file, conn.path)!
		} else {
			flock_lock_shared(mut conn.storage.data_lock, conn.storage.file, conn.path)!
		}
		conn.storage.file_locks++

		$if !windows {
			if conn.storage.file_replaced(conn.path) {
				conn.unlock_file(exclusive)
				conn.storage.close_files()
				continue
			}
		}

		break
	}

	conn.storage.log.sync()
}

// unlock_file unlocks the database file, which stays open.
fn (mut conn CatalogConnection) unlock_file(exclusive bool) {
	conn.storage.file_locks--
	if exclusive {
		flock_unlock_exclusive(mut conn.storage.data_lock, conn.storage.file, conn.path)
	} else {
		flock_unlock_shared(mut conn.storage.data_lock, conn.storage.file, conn.path)
	}
}

fn (mut conn Connection) open_read_connection() ! {
	for _, mut catalog in conn.catalogs {
		catalog.open_read_connection()!
	}
}

fn (mut conn CatalogConnection) open_read_connection() ! {
	if conn.path == ':memory:' {
		return
	}

	conn.options.mutex.@rlock()

	conn.lock_file(false) or {
		conn.options.mutex.runlock()
		return err
	}

	// A statement that was committed to the write-ahead log but not copied
	// into the database file (because the process stopped) must be copied
	// before the file can be read. That needs the file to be locked
	// exclusively.
	if wal_needs_recovery(mut conn.storage.log) {
		conn.unlock_file(false)
		conn.lock_file(true) or {
			conn.options.mutex.runlock()
			return err
		}
		wal_recover(mut conn.storage.file, conn.path, mut conn.storage.log) or {
			conn.unlock_file(true)
			conn.options.mutex.runlock()
			return io_error(err)
		}
		conn.unlock_file(true)
		conn.lock_file(false) or {
			conn.options.mutex.runlock()
			return err
		}
	}
	conn.storage.open(conn.catalog_name, false) or {
		conn.unlock_file(false)
		conn.options.mutex.runlock()
		return err
	}
}

fn (mut conn Connection) open_write_connection() ! {
	for _, mut catalog in conn.catalogs {
		catalog.open_write_connection()!
	}
}

fn (mut conn CatalogConnection) open_write_connection() ! {
	if conn.path == ':memory:' {
		conn.storage.begin_statement()
		conn.begin_transaction()!
		return
	}

	// A SERIALIZABLE transaction on another connection may be keeping the pages
	// that it changed in memory until it ends (see Storage.prepare_commit), so
	// the file can't be changed until then. It holds the deferral lock
	// exclusively while it does, so this waits for a shared lock (until the end
	// of the statement), the same as for a SERIALIZABLE transaction.
	if conn.storage.deferral.state == .unlocked && conn.storage.isolation.state != .exclusive
		&& (conn.storage.deferral.file.is_opened || os.exists(conn.storage.deferral.path)) {
		timeout := conn.options.lock_timeout
		conn.storage.deferral.acquire_cancelable(.shared, timeout, if timeout > 0 {
			'timed out after ${timeout} waiting for another connection to finish its transaction'
		} else {
			'another connection has a transaction that must finish first'
		}, conn.cancel_state)!
		conn.storage.statement_deferral = true
	}

	conn.options.mutex.@lock()

	conn.lock_file(true) or {
		conn.options.mutex.unlock()
		return err
	}
	wal_recover(mut conn.storage.file, conn.path, mut conn.storage.log) or {
		conn.unlock_file(true)
		conn.options.mutex.unlock()
		return io_error(err)
	}
	conn.storage.open(conn.catalog_name, true) or {
		conn.unlock_file(true)
		conn.options.mutex.unlock()
		return err
	}
	if !conn.storage.header.is_writable() || fault_reached('write_version') {
		conn.unlock_file(true)
		conn.options.mutex.unlock()
		return sqlstate_25006('database needs file format ${conn.storage.header.write_version} to be changed, but this version of vsql only supports up to ${file_format_version}')
	}

	conn.storage.begin_statement()
	conn.begin_transaction()!
}

// begin_transaction starts an SQL-transaction that hasn't changed anything yet
// in storage, because the statement that opened the write connection changes
// the database (#672). It's part of the statement, so if the statement fails,
// the SQL-transaction hasn't changed anything again.
fn (mut conn CatalogConnection) begin_transaction() ! {
	if conn.storage.transaction_state != .reading {
		return
	}

	conn.storage.begin_transaction() or {
		conn.storage.discard_statement(conn.path) or {}
		conn.unlock_write()
		return err
	}
}

fn (mut conn Connection) release_write_connection() {
	for _, mut catalog in conn.catalogs {
		catalog.release_write_connection()
	}
}

// release_write_connection is called (usually deferred) at the end of a
// statement that changes the database. It's not known yet whether the statement
// succeeded, so the file stays locked until finish_write.
fn (mut conn CatalogConnection) release_write_connection() {
	conn.write_pending = true
}

// finish_write must be called once a statement has finished. If it opened a
// write connection, the changes it made are kept if it succeeded, or discarded
// if it failed, and the file is unlocked.
fn (mut conn Connection) finish_write(success bool) ! {
	// The catalogs in files come first, see commit_catalogs.
	mut catalogs := []&CatalogConnection{}
	mut memory_catalogs := []&CatalogConnection{}
	for _, mut catalog in conn.catalogs {
		if catalog.write_pending {
			catalog.write_pending = false
			if catalog.path == ':memory:' {
				memory_catalogs << catalog
			} else {
				catalogs << catalog
			}
		}
	}
	catalogs << memory_catalogs

	mut first_err := ?IError(none)
	if success {
		commit_catalogs(mut catalogs) or { first_err = err }
	} else {
		for mut catalog in catalogs {
			catalog.storage.discard_statement(catalog.path) or {
				if first_err == none {
					first_err = err
				}
			}
		}
	}

	for mut catalog in catalogs {
		catalog.unlock_write()
	}

	if err := opt_copy(first_err) {
		return err
	}
}

// unlock_write unlocks the file that open_write_connection locked, once the
// changes of the statement have been kept or discarded.
fn (mut conn CatalogConnection) unlock_write() {
	if conn.path != ':memory:' {
		conn.unlock_file(true)
		conn.options.mutex.unlock()
	}
}

// commit_catalogs keeps the changes of a statement in every catalog that it
// changed, or none of them if it can. This matters for a COMMIT, which must
// cancel every change of the SQL-transaction if it can't complete (ISO/IEC
// 9075-2:2023, 17.7, <commit statement>, General Rules, 6.b).
//
// Each catalog in a file has its own write-ahead log, so each is committed
// separately. To get as close as possible to one commit, everything that's
// likely to fail (writing the pages to each log) is done for every catalog
// first, see wal_prepare. Only then is each one committed by adding its commit
// frame, which is a small write and a sync. A catalog in memory can't fail to
// commit, so they're last (catalogs must have the files first).
//
// That still leaves a gap, which can only be closed by a commit protocol across
// the logs (and a change to the file format): if adding the commit frame to one
// log fails, or the process stops, after another catalog has been committed,
// then that catalog keeps its changes. The rest are discarded (or rolled back
// by the next connection, when the process stopped).
fn commit_catalogs(mut catalogs []&CatalogConnection) ! {
	mut commit_err := ?IError(none)
	for mut catalog in catalogs {
		catalog.storage.prepare_commit(catalog.path) or {
			commit_err = err
			break
		}
	}

	mut committed := 0
	if commit_err == none {
		for mut catalog in catalogs {
			catalog.storage.finish_commit(catalog.path) or {
				commit_err = err
				break
			}
			committed++
		}
	}

	if err := opt_copy(commit_err) {
		for mut catalog in catalogs[committed..] {
			catalog.storage.discard_statement(catalog.path) or {}
		}

		return err
	}
}

// take_isolation_error returns the first error from the end of an isolation
// block in any catalog, see Storage.end_isolation.
fn (mut conn Connection) take_isolation_error() ! {
	mut first_err := ?IError(none)
	for _, mut catalog in conn.catalogs {
		catalog.storage.take_isolation_error() or {
			if first_err == none {
				first_err = err
			}
		}
	}

	if err := opt_copy(first_err) {
		return err
	}
}

fn (mut conn Connection) release_read_connection() {
	for _, mut catalog in conn.catalogs {
		catalog.release_read_connection()
	}
}

fn (mut conn CatalogConnection) release_read_connection() {
	if conn.path == ':memory:' {
		return
	}

	// Readers must not write anything, including the header, since other
	// readers may be reading the file at the same time.
	conn.unlock_file(false)

	conn.options.mutex.runlock()
}

// has_next_value returns true if the tokens contain a NEXT VALUE FOR, which
// modifies the sequence.
fn has_next_value(tokens []Token) bool {
	for i in 1 .. tokens.len {
		if tokens[i - 1].token == token_next && tokens[i].token == token_value {
			return true
		}
	}

	return false
}

// prepare returns a precompiled statement that can be executed multiple times
// with different provided parameters. The tables and columns that it uses must
// exist (see PreparedStmt.resolve_names), but they're found again each time
// it's executed.
//
// With -d vsql_arena, it's parsed in an arena of its own, which is freed with
// the statement (see PreparedStmt.free).
pub fn (mut conn Connection) prepare(sql_stmt string) !PreparedStmt {
	h := prepared_arena_begin()
	mut prepared := conn.parse(sql_stmt) or {
		return conn.prepared_arena_fail(h, err)
	}
	// A schema change keeps parts of the statement in the definitions that it
	// makes (such as the search condition of a CHECK), which outlive the
	// statement, so it's parsed again in the connection's arena, like a schema
	// change that's run by query (see changes_schema).
	if !isnil(h) && changes_schema(prepared.stmt) {
		prepared_arena_end(h)
		arena_free_handle(h)
		return conn.prepare_in_connection_arena(sql_stmt)
	}
	prepared.resolve_names() or { return conn.prepared_arena_fail(h, err) }
	prepared_arena_end(h)
	prepared.arena = h

	return prepared
}

// prepare_in_connection_arena prepares a statement in the connection's arena,
// which is kept until the connection is closed (see prepare).
fn (mut conn Connection) prepare_in_connection_arena(sql_stmt string) !PreparedStmt {
	conn.connection_arena_push()
	defer {
		conn.connection_arena_pop()
	}
	mut prepared := conn.parse(sql_stmt)!
	prepared.resolve_names()!

	return prepared
}

// parse returns a statement that's only been parsed, like prepare, but without
// resolving the names that it uses. Executing it resolves them, so a statement
// that's executed straight away (such as by query) doesn't need to do it first.
pub fn (mut conn Connection) parse(sql_stmt string) !PreparedStmt {
	t := start_timer()
	parsed := conn.parse_cached(sql_stmt)!
	elapsed_parse := t.elapsed()
	// The data types of the dynamic parameters depend on the tables that the
	// statement uses, so they aren't cached.
	parameter_types := if parsed.dynamic_parameters > 0 {
		conn.describe_parameters(parsed.stmt, map[string]Value{})!
	} else {
		map[string]Type{}
	}

	return PreparedStmt{
		stmt:               parsed.stmt
		explain:            parsed.explain
		writes:             parsed.writes
		dynamic_parameters: parsed.dynamic_parameters
		parameter_types:    parameter_types
		features:           parsed.features.clone()
		c:                  &conn
		elapsed_parse:      elapsed_parse
		sql:                sql_stmt.clone()
	}
}

// parse_uncached parses a statement, like parse, but never from (or into) the
// statement cache, for a statement that's kept as long as a cursor (see
// PreparedStmt.declare_cursor).
fn (mut conn Connection) parse_uncached(sql_stmt string) !Stmt {
	mut stack := []YYSymType{}
	stmt, _, _, _ := parse_sql(sql_stmt, mut stack)!

	return stmt
}

// parse_cached parses a statement, unless the same text has already been
// parsed by the connection, see StatementCache. A statement with a syntax error
// isn't cached.
fn (mut conn Connection) parse_cached(sql_stmt string) !ParsedStmt {
	if parsed := conn.statement_cache.find(sql_stmt) {
		return parsed
	}

	// The parser's stack grows, so a statement in an arena has its own (see
	// arena_begin).
	mut arena_stack := []YYSymType{}
	mut stack := if isnil(conn.arena) { &conn.parser_stack } else { &arena_stack }
	// A statement that will be cached is parsed in an arena of its own (see
	// cache_arena_begin).
	cache_arena := if sql_stmt.len <= statement_cache_max_length {
		cache_arena_begin(conn.arena)
	} else {
		unsafe { nil }
	}
	stmt, explain, tokens, features := parse_sql(sql_stmt, mut stack) or {
		cache_arena_end(cache_arena)
		cond := condition_of(err)
		arena_free_handle(cache_arena)
		return cond.ierror()
	}
	cache_arena_end(cache_arena)
	parsed := ParsedStmt{
		stmt:               stmt
		explain:            explain
		writes:             has_next_value(tokens)
		dynamic_parameters: count_dynamic_parameters(tokens)
		features:           features
	}
	h := arena_pause()
	conn.statement_cache.add(sql_stmt, &parsed, cache_arena)
	arena_resume(h)

	return parsed
}

// parse_sql parses a statement. It returns the statement, whether it's
// EXPLAINed, its tokens (without the EXPLAIN) and the features that it uses.
fn parse_sql(sql_stmt string, mut stack []YYSymType) !(Stmt, bool, []Token, []string) {
	mut tokens, lexical_features := tokenize_with_features(sql_stmt)!

	// EXPLAIN is super helpful, but not part of the SQL standard so we only
	// treat it as a prefix that is trimmed off before parsing. A statement that
	// is only white space and comments has no tokens, which is a syntax error.
	mut explain := false
	if tokens.len > 0 && tokens[0].value is IdentifierChain {
		if tokens[0].value.identifier.to_upper() == 'EXPLAIN' {
			explain = true
			tokens = tokens[1..].clone()
		}
	}

	stmt, mut features := parse_statement(tokens, sql_stmt, sql_stmt, mut stack)!
	features << lexical_features
	// Only a query, searched DELETE or searched UPDATE can be explained, any
	// other statement is an error when it's executed (so isn't flagged).
	if explain {
		match stmt {
			QueryExpression { features << vsql_explain_query }
			DeleteStatementSearched { features << vsql_explain_delete }
			UpdateStatementSearched { features << vsql_explain_update }
			else {}
		}
	}

	return stmt, explain, tokens, features
}

// parse_tokens parses the tokens of text, without saying where a syntax error
// is.
fn parse_tokens(tokens []Token, text string) !Stmt {
	mut stack := []YYSymType{}
	stmt, _ := parse_statement(tokens, text, '', mut stack)!

	return stmt
}

// parse_statement parses a statement, and also returns the features outside of
// Core SQL that it uses (see flag). text is the text of the tokens, and source is
// also the text if a syntax error should say where it is (see
// describe_syntax_error).
//
// stack is the stack of the parser, which is kept by a connection so that it's
// only made once.
fn parse_statement(tokens []Token, text string, source string, mut stack []YYSymType) !(Stmt, []string) {
	$if autofree {
		return parse_statement_autofree(tokens, text, source)
	}
	mut lexer := Lexer{
		tokens: tokens
		source: source
		text:   text
	}
	mut parser := YYParserImpl{
		stack: stack
	}
	defer {
		stack = parser.stack
	}
	parser.parse(mut lexer)!
	lexer.features << token_features(tokens)

	return yy_stmt(parser.lval.v), lexer.features
}

// parse_statement_autofree is parse_statement with -autofree, which frees what
// the parser uses. -autofree doesn't free any of it: the lexer is copied to the
// heap (since the parser takes it as an interface), and the stack that a
// connection keeps is copied for the parser (and the old one is never freed),
// so it has its own stack instead. The tokens belong to the caller.
@[manualfree]
fn parse_statement_autofree(tokens []Token, text string, source string) !(Stmt, []string) {
	mut lexer := Lexer{
		tokens: tokens
		source: source
		text:   text
	}
	mut parser := YYParserImpl{}
	defer {
		unsafe {
			parser.stack.free()
			lexer.sort_key_parts.free()
			lexer.sort_key_starts.free()
			free(&lexer)
		}
	}
	parser.parse(mut lexer)!
	features := token_features(tokens)
	mut all_features := lexer.features.clone()
	for feature in features {
		all_features << feature
	}

	return yy_stmt(parser.lval.v), all_features
}

// query executes a statement. If there is a result set it will be returned.
pub fn (mut conn Connection) query(sql_stmt string) !Result {
	if conn.arena_begin() {
		return conn.query_in_arena(sql_stmt)
	}
	mut prepared := conn.parse(sql_stmt)!

	return prepared.query(map[string]Value{})
}

// query_in_arena runs a statement in the statement arena (see arena_begin),
// and copies its result (or error) out of it.
fn (mut conn Connection) query_in_arena(sql_stmt string) !Result {
	mut prepared := conn.parse(sql_stmt) or {
		conn.arena_pop()
		e := conn.error_copy(err)
		conn.arena_release()
		return e
	}
	in_connection_arena := changes_schema(prepared.stmt)
	in_arena := !in_connection_arena
	if !in_arena {
		conn.arena_pop()
	}
	if in_connection_arena {
		conn.connection_arena_push()
	}
	result := prepared.query(map[string]Value{}) or {
		if in_arena {
			conn.arena_pop()
		} else if in_connection_arena {
			conn.connection_arena_pop()
		}
		e := conn.error_copy(err)
		conn.arena_release()
		return e
	}
	if in_arena {
		conn.arena_pop()
	} else if in_connection_arena {
		conn.connection_arena_pop()
	}
	// Even a statement that runs in the connection's arena has a result with
	// the names of the statement that was parsed in the statement arena.
	copy := result.detached()
	conn.arena_release()

	return copy
}

// changes_schema is true for a statement that creates, changes or drops a
// table, view, schema, sequence or index. Every other statement runs in the
// statement arena once it's parsed, and pauses it for what must outlive the
// statement (see arena_pause). This one runs in the connection's arena
// (see connection_arena_push): what it makes is kept until the connection is
// closed, rather than freed one value at a time, since the definitions are
// shared by so many copies (see Storage.definitions_begin).
fn changes_schema(stmt Stmt) bool {
	return stmt is TableDefinition || stmt is ViewDefinition || stmt is SchemaDefinition
		|| stmt is SequenceGeneratorDefinition || stmt is CreateIndexStatement
		|| stmt is AlterTableStatement || stmt is AlterSequenceGeneratorStatement
		|| stmt is DropTableStatement || stmt is DropViewStatement
		|| stmt is DropSchemaStatement || stmt is DropSequenceGeneratorStatement
		|| stmt is DropIndexStatement
}

// The values of Connection.cancel_state.
const statement_idle = u32(0)
const statement_running = u32(1)
const statement_canceled = u32(2)

// cancel asks the statement that's executing on the connection (on another
// thread) to stop, and returns true if there was one. It's the only function
// that may be called while the connection is being used by another thread. The
// statement fails soon after with a 57014 query canceled, which (like any other
// error) leaves the database as it was before the statement. Nothing happens
// if a statement isn't executing, so a statement that starts after cancel
// returns isn't canceled.
pub fn (conn &Connection) cancel() bool {
	mut state := conn.cancel_state

	return state.compare_and_swap(statement_running, statement_canceled)
}

// check_canceled raises 57014 query canceled if the statement that's executing
// has been canceled. It's checked for each row (or batch of rows) that's
// processed, so that a long statement stops soon after it's canceled.
fn (conn &Connection) check_canceled() ! {
	mut state := conn.cancel_state
	if state.load() == statement_canceled {
		return sqlstate_57014()
	}
}

// in_transaction is true while START TRANSACTION is active. Every catalog is in
// the same SQL-transaction.
pub fn (conn Connection) in_transaction() bool {
	for _, catalog in conn.catalogs {
		if catalog.storage.transaction_state != .not_active {
			return true
		}
	}

	return false
}

// current_catalog_name is the CURRENT_CATALOG of the connection.
pub fn (conn Connection) current_catalog_name() string {
	return conn.current_catalog
}

// rollback_after_error rolls back the current transaction (if any) after a
// statement raised an exception condition in class 40 (transaction rollback),
// such as a serialization failure (ISO/IEC 9075-2:2023, 4.43.5, Implicit
// rollbacks). Any other exception only cancels the statement that raised it,
// see PreparedStmt.query. If the rollback fails, the
// transaction is still active.
fn (mut conn Connection) rollback_after_error() ! {
	if !conn.in_transaction() {
		return
	}

	// It runs in the statement arena (with -d vsql_arena), like a statement.
	if conn.arena_begin() {
		conn.rollback_now() or {
			conn.arena_pop()
			e := conn.error_copy(err)
			conn.arena_release()
			return e
		}
		conn.arena_pop()
		conn.arena_release()
		return
	}
	conn.rollback_now()!
}

fn (mut conn Connection) rollback_now() ! {
	RollbackStatement{}.execute(mut conn, map[string]Value{}, time.Duration(0))!
	conn.finish_write(true)!
}

// register_func adds a function, unless one with the same name and argument
// types already exists. Only the arguments choose which function is called, so
// the return type doesn't matter (ISO/IEC 9075-2:2023, 11.60, <SQL-invoked
// routine>, Syntax Rules, 20). CHARACTER arguments are CHARACTER VARYING, see
// find_function.
fn (mut conn Connection) register_func(func Func) ! {
	for i in 0 .. conn.funcs.len {
		if conn.funcs[i].name == func.name
			&& same_function_arg_types(conn.funcs[i].arg_types, func.arg_types) {
			return sqlstate_42723('${func.name}(${func.arg_types.map(it.str()).join(', ')})')
		}
	}

	mut arg_names := func.arg_names.clone()
	if arg_names.len == 0 && !func.called_on_null_input {
		if names := builtin_arg_names(func.name) {
			arg_names = names[..func.arg_types.len].clone()
		}
	}

	// The function is a copy, so that the caller still owns func. Otherwise,
	// -autofree frees the name (or features) of a function that's registered
	// in a loop: https://github.com/vlang/v/issues/32930
	conn.funcs << Func{
		name:                 func.name.clone()
		arg_types:            func.arg_types.clone()
		is_agg:               func.is_agg
		func:                 func.func
		return_type:          func.return_type
		called_on_null_input: func.called_on_null_input
		is_deterministic:     func.is_deterministic
		features:             func.features.clone()
		arg_names:            arg_names
		is_variadic:          func.is_variadic
	}
}

// same_function_arg_types is true if a function with the arguments a is found
// by the same arguments as one with b, see function_arg_type. It doesn't make
// any arrays, since it's called for each function that's registered, with each
// function that's already registered.
fn same_function_arg_types(a []Type, b []Type) bool {
	if a.len != b.len {
		return false
	}
	for i in 0 .. a.len {
		if function_arg_type(a[i]) != function_arg_type(b[i]) {
			return false
		}
	}

	return true
}

// function_arg_type is the type of an argument that's used to find a function:
// a CHARACTER is a CHARACTER VARYING, and a BINARY is a BINARY VARYING.
fn function_arg_type(t Type) SQLType {
	return match t.typ {
		.is_character { .is_varchar }
		.is_binary { .is_varbinary }
		else { t.typ }
	}
}

pub fn (mut conn Connection) catalog() &CatalogConnection {
	return conn.catalogs[conn.current_catalog] or {
		panic('unknown catalog: ${conn.current_catalog}')
	}
}

// catalog_for returns the catalog of a fully qualified identifier, such as one
// from resolve_schema_identifier(), which has already checked that it exists.
fn (mut conn Connection) catalog_for(ident Identifier) &CatalogConnection {
	return conn.catalogs[ident.catalog_name] or {
		panic('unknown catalog: ${ident.catalog_name}')
	}
}

fn (conn Connection) find_function(func_name string, arg_types []Type) !Func {
	return conn.find_function_in('', func_name, arg_types)
}

// find_function_in finds the function that's called by a name and arguments.
// A name that isn't qualified by a schema (schema_name is empty) finds a
// standard function first, and only then a routine of the VSQL schema, which is
// always the last schema of the SQL-path. That's because only the first schema
// of the path that has a function with that name and arguments is used. A name
// that's qualified by VSQL only finds its routines, and no other schema has
// any.
//
// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, Syntax Rules, 9.c and 9.e
fn (conn Connection) find_function_in(schema_name string, func_name string, arg_types []Type) !Func {
	if schema_name == '' {
		if f := conn.best_function(func_name, arg_types, false) {
			return f
		}
	}
	if schema_name in ['', vsql_schema_name] {
		if f := conn.best_function(func_name, arg_types, true) {
			return f
		}
	}

	// The clone works around https://github.com/vlang/v/issues/32932 (-autofree).
	name := if schema_name == '' { func_name.clone() } else { '${schema_name}.${func_name}' }
	return sqlstate_42883('function does not exist: ${name}(${arg_types.map(it.str()).join(', ')})')
}

// best_function is the function (that is or isn't a routine of the VSQL
// schema) that's the best match for the arguments, if any.
fn (conn Connection) best_function(func_name string, arg_types []Type, vsql_routine bool) ?Func {
	// An exact match on the argument types always wins. Otherwise, numeric
	// arguments may be implicitly cast to a wider numeric parameter type. The
	// standard defines the numeric functions for any <numeric value expression>
	// (6.30), so this lets ABS(-3) or LN(10) use the NUMERIC or DOUBLE PRECISION
	// implementation. If there are several candidates the cheapest one wins, so
	// an exact numeric prefers NUMERIC over DOUBLE PRECISION.
	mut best := ?Func(none)
	mut best_cost := -1
	for f in conn.funcs {
		if func_name != f.name || arg_types.len != f.arg_types.len
			|| f.is_vsql_routine() != vsql_routine {
			continue
		}

		mut cost := 0
		for i, t in arg_types {
			// All CHARACTER types are considered to be CHARACTER VARYING, and
			// BINARY types are BINARY VARYING. Only compare the SQLType so that
			// the precision/scale/null isn't part of the comparison.
			c := implicit_cast_cost(function_arg_type(t), f.arg_types[i].typ) or {
				cost = -1
				break
			}

			// Aggregate functions are not (yet) implicitly cast, except the binary
			// set functions (see register_builtin_funcs).
			if c > 0 && f.is_agg && f.name !in binary_set_functions {
				cost = -1
				break
			}

			cost += c
		}

		if cost == 0 {
			return f
		}

		if cost > 0 && (best_cost < 0 || cost < best_cost) {
			best = f
			best_cost = cost
		}
	}

	return best
}

// implicit_cast_cost returns 0 if the types are the same, or a positive cost
// if from can be implicitly cast to the type to when choosing a function. TIMESTAMP is
// in the type precedence list of DATE (F054), so a DATE argument can be passed
// to a TIMESTAMP parameter, which it's cast to (see RoutineInvocation).
//
// ISO/IEC 9075-2:2023, 9.7, Type precedence list determination, Syntax Rules, 12
fn implicit_cast_cost(from SQLType, to SQLType) ?int {
	if from == .is_date && to in [.is_timestamp_without_time_zone, .is_timestamp_with_time_zone] {
		return 1
	}

	return implicit_numeric_cast_cost(from, to)
}

// implicit_numeric_cast_cost returns 0 if the types are the same, or a
// positive cost if from can be implicitly cast to the numeric type to when
// choosing a function. Casting an exact numeric to an approximate numeric costs
// more than widening within the same category.
fn implicit_numeric_cast_cost(from SQLType, to SQLType) ?int {
	if from == to {
		return 0
	}

	if !from.is_number() || !to.is_number() {
		return none
	}

	// Any other number can be a DECFLOAT, which costs the most, so that it's
	// only used when an argument is a DECFLOAT (ISO/IEC 9075-2:2023, 9.7, Type
	// precedence list determination). A DECFLOAT is only a DOUBLE PRECISION for
	// a function that doesn't have a DECFLOAT version, such as DEGREES.
	if to == .is_decfloat {
		return 3
	}
	if from == .is_decfloat {
		return if to == .is_double_precision { 4 } else { none }
	}

	from_category, from_supertype := from.supertype()
	to_category, to_supertype := to.supertype()

	if from_category == to_category {
		if to in [.is_numeric, .is_decimal] || to_supertype > from_supertype {
			return 1
		}

		return none
	}

	// Exact numeric to approximate numeric.
	if to_category > from_category {
		return 2
	}

	return none
}

// A FunctionContext is passed to every function (including one registered
// with register_function) when it's called. It gives the function what it can
// know besides its arguments: the statement that's executing, the session and
// transaction it's in, and the database itself.
pub struct FunctionContext {
	conn &Connection
}

// current_timestamp is the same value as CURRENT_TIMESTAMP: the time that the
// statement started, as a TIMESTAMP(6) WITH TIME ZONE in the session's time
// zone. Every call in the same statement returns the same time.
pub fn (ctx FunctionContext) current_timestamp() !Value {
	return new_timestamp_value(local_now(ctx.conn).strftime('%Y-%m-%d ') +
		time_value(ctx.conn, 6, true))
}

// clock_timestamp is the time now, read from the wall clock each time it's
// called, as a TIMESTAMP(6) WITH TIME ZONE in the session's time zone. Unlike
// current_timestamp, two calls in the same statement can return different
// times. NOW() returns this.
pub fn (ctx FunctionContext) clock_timestamp() !Value {
	now, time_zone := ctx.conn.session_now()
	return new_timestamp_value(timestamp_with_time_zone_str(now, time_zone, 6))
}

// statement_timestamp is the time that the statement started (in UTC), and the
// time zone of the session (in minutes from UTC).
pub fn (ctx FunctionContext) statement_timestamp() (time.Time, i16) {
	return ctx.conn.statement_timestamp, ctx.conn.statement_time_zone
}

// current_catalog is the same as CURRENT_CATALOG.
pub fn (ctx FunctionContext) current_catalog() string {
	return ctx.conn.current_catalog
}

// current_schema is the same as CURRENT_SCHEMA.
pub fn (ctx FunctionContext) current_schema() string {
	return ctx.conn.current_schema
}

// version is the version of vsql, the same as build_version().
pub fn (ctx FunctionContext) version() string {
	return build_version()
}

// in_transaction is true if the statement is in a transaction that was started
// with START TRANSACTION, rather than being its own transaction.
pub fn (ctx FunctionContext) in_transaction() bool {
	return ctx.conn.in_transaction()
}

// register_function will register a function that can be used in SQL
// expressions. The prototype is "name(type, ...) type", and each parameter can
// have a name before its type, such as "no_pennies(amount float) float".
pub fn (mut conn Connection) register_function(prototype string, func fn (FunctionContext, []Value) !Value) ! {
	conn.register_flagged_function(prototype, func, [])!
}

// register_flagged_function is register_function for a function that the SQL
// Flagger flags with features, such as the PostgreSQL functions (see pg.v).
fn (mut conn Connection) register_flagged_function(prototype string, func fn (FunctionContext, []Value) !Value, features []string) ! {
	// The prototype is "name(type, ...) type".
	open_paren := prototype.index('(') or { -1 }
	close_paren := prototype.last_index(')') or { -1 }
	if open_paren < 1 || close_paren < open_paren || prototype[close_paren + 1..].trim_space() == '' {
		return sqlstate_42601('invalid function prototype: ${prototype}')
	}

	function_name := new_function_identifier(prototype[..open_paren].trim_space())!.entity_name
	mut arg_types := []Type{}
	mut arg_names := []string{}
	for arg in prototype[open_paren + 1..close_paren].split(',') {
		if arg.trim_space() != '' {
			name, typ := prototype_parameter(arg.trim_space())!
			arg_names << name
			arg_types << typ
		}
	}

	return_type := type_from_name(prototype[close_paren + 1..].trim_space().to_upper(), 0, 0)!
	conn.register_func(Func{
		name:                 function_name
		arg_types:            arg_types
		func:                 func
		return_type:          return_type
		called_on_null_input: true
		features:             features
		arg_names:            if arg_names.any(it != '') { arg_names } else { []string{} }
	})!
}

// prototype_parameter is the name and type of a parameter of a function
// prototype, which is a type (such as "INTEGER"), or a name then a type (such
// as "n INTEGER"). The name is an identifier, so it's upper case unless it's
// quoted. The name is empty when there isn't one.
fn prototype_parameter(param string) !(string, Type) {
	// A parameter without a name is only a type, and an unknown type is an
	// error.
	if !param.starts_with('"') && !param.contains(' ') {
		return '', type_from_name(param.to_upper(), 0, 0)!
	}
	if typ := type_from_name(param.to_upper(), 0, 0) {
		return '', typ
	}

	mut name := ''
	mut rest := ''
	if param.starts_with('"') {
		end := param.index_after('"', 1) or { -1 }
		if end < 0 {
			return sqlstate_42601('invalid function parameter: ${param}')
		}
		name = param[1..end]
		rest = param[end + 1..]
	} else {
		space := param.index(' ') or { 0 }
		name = param[..space].to_upper()
		rest = param[space..]
	}

	return name, type_from_name(rest.trim_space().to_upper(), 0, 0)!
}

// register_virtual_table will register a function that can provide data at
// runtime to a virtual table.
pub fn (mut conn Connection) register_virtual_table(create_table string, data VirtualTableProviderFn) ! {
	conn.register_flagged_virtual_table(create_table, data, [])!
}

// register_flagged_virtual_table is register_virtual_table for a table that the
// SQL Flagger flags with features when it's read, such as the PostgreSQL system
// catalog (see pg.v).
// It's manualfree, and the table keeps copies, because -autofree frees
// create_table and the parsed statement (https://github.com/vlang/v/issues/32943).
@[manualfree]
fn (mut conn Connection) register_flagged_virtual_table(create_table string, data VirtualTableProviderFn, features []string) ! {
	// The table is kept until the connection is closed, so (unless another
	// arena is running) it's made in the setup arena (see setup_arena_begin).
	h := conn.setup_arena_begin()
	defer {
		setup_arena_end(h)
	}
	// Registering virtual tables does not need use query cache.
	mut tokens := tokenize(create_table)!
	mut lexer := Lexer{
		tokens: tokens
		source: create_table
		text:   create_table
	}
	mut parser := yy_new_parser()
	parser.parse(mut lexer)!
	stmt := yy_stmt((parser as YYParserImpl).lval.v)

	if stmt is TableDefinition {
		stmt.check_limits(stmt.table_name)!

		// The schemas aren't loaded until the connection reads the file.
		conn.open_read_connection()!
		table_name := conn.resolve_schema_identifier(stmt.table_name) or {
			conn.release_read_connection()
			return err
		}
		check_writable_schema(table_name) or {
			conn.release_read_connection()
			return err
		}

		// A virtual table would hide a table with the same name.
		mut catalog := conn.catalog_for(table_name)
		id := table_name.storage_id()
		exists := id in catalog.storage.tables || id in catalog.virtual_tables
		conn.release_read_connection()
		if exists {
			return sqlstate_42p07_table(table_name) // duplicate table
		}

		catalog.virtual_tables[id] = VirtualTable{
			create_table_sql:  own_string(create_table)
			create_table_stmt: own_copy(&TableDefinition{
				...stmt
				table_name: table_name
			})
			data:              data
			features:          features
		}

		return
	}

	return sqlstate_42601('must provide a CREATE TABLE statement')
}

// schemas returns the schemas in this catalog (database). This includes the
// INFORMATION_SCHEMA and VSQL schemas (and the schema of any other virtual
// table), which have is_virtual set.
pub fn (mut conn CatalogConnection) schemas() ![]Schema {
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	mut schemas := []Schema{}
	for _, schema in conn.storage.schemas {
		schemas << schema
	}
	mut names := system_schema_names.clone()
	for _, virtual_table in conn.virtual_tables {
		names << virtual_table.create_table_stmt.table_name.schema_name
	}
	for name in names {
		if !schemas.any(it.name == name) {
			schemas << Schema{
				name:       name
				is_virtual: true
			}
		}
	}

	conn.storage.take_isolation_error()!

	return schemas
}

// schema_tables returns tables for the provided schema. If the schema does not
// exist and empty list will be returned.
pub fn (mut conn CatalogConnection) sequences(schema string) ![]Sequence {
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	mut sequences := []Sequence{}
	for _, sequence in conn.storage.sequences()! {
		if sequence.name.schema_name == schema {
			sequences << sequence
		}
	}

	conn.storage.take_isolation_error()!

	return sequences
}

// indexes returns the indexes (see CREATE INDEX) of the tables in the provided
// schema, sorted by table name and then index name. If the schema does not exist
// an empty list will be returned.
pub fn (mut conn CatalogConnection) indexes(schema string) ![]Index {
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	mut indexes := []Index{}
	for _, index in conn.storage.indexes {
		if index.name.schema_name == schema {
			indexes << index
		}
	}
	indexes.sort(a.sort_key() < b.sort_key())

	conn.storage.take_isolation_error()!

	return indexes
}

// identity_sequence returns the sequence of the identity column of a table, with
// its current value.
fn (mut conn CatalogConnection) identity_sequence(table Table) !Sequence {
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	sequence := conn.storage.identity_sequence(table)!
	conn.storage.take_isolation_error()!

	return sequence
}

// schema_tables returns tables for the provided schema. This includes virtual
// tables (such as the views of the INFORMATION_SCHEMA, or one registered with
// register_virtual_table()), which have is_virtual set. If the schema does not
// exist and empty list will be returned.
pub fn (mut conn CatalogConnection) schema_tables(schema string) ![]Table {
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	mut tables := []Table{}
	for _, table in conn.storage.tables {
		if table.name.schema_name == schema {
			tables << table
		}
	}
	for _, virtual_table in conn.virtual_tables {
		if virtual_table.create_table_stmt.table_name.schema_name == schema {
			tables << virtual_table.table()
		}
	}

	conn.storage.take_isolation_error()!

	return tables
}

// resolve_identifier returns a new identifier that would represent the
// canonical (fully qualified) form.
fn (conn Connection) resolve_identifier(identifier Identifier) Identifier {
	// Each string is copied with -autofree, because the caller frees the
	// result (see own_string).
	return Identifier{
		custom_id:       own_string(identifier.custom_id)
		custom_typ:      identifier.custom_typ
		catalog_name:    own_string(if identifier.catalog_name == ''
			&& !identifier.entity_name.starts_with('$') {
			conn.current_catalog
		} else {
			identifier.catalog_name
		})
		schema_name:     own_string(if identifier.schema_name == ''
			&& !identifier.entity_name.starts_with('$') {
			conn.current_schema
		} else {
			identifier.schema_name
		})
		entity_name:     own_string(identifier.entity_name)
		sub_entity_name: own_string(identifier.sub_entity_name)
	}
}

// resolve_catalog_identifier returns the fully qualified and validates it.
fn (conn Connection) resolve_catalog_identifier(identifier Identifier) !Identifier {
	ident := conn.resolve_identifier(identifier)

	if ident.catalog_name !in conn.catalogs {
		return sqlstate_3d000(ident.catalog_name) // catalog does not exist
	}

	return ident
}

// resolve_schema_identifier returns the fully qualified and validates it.
fn (mut conn Connection) resolve_schema_identifier(identifier Identifier) !Identifier {
	ident := conn.resolve_catalog_identifier(identifier)!

	if ident.schema_name !in conn.catalog_for(ident).storage.schemas
		&& ident.schema_name !in system_schema_names {
		return sqlstate_3f000(ident.schema_name) // schema does not exist
	}

	return ident
}

// resolve_table_identifier returns a new identifer that would represent the
// canonical (fully qualified) form of the provided identifier or an error.
fn (mut conn Connection) resolve_table_identifier(identifier Identifier, allow_virtual bool) !Identifier {
	ident := conn.resolve_schema_identifier(identifier)!
	id := ident.storage_id()
	mut catalog := conn.catalogs[ident.catalog_name] or {
		return sqlstate_3d000(ident.catalog_name)
	}

	if id in catalog.storage.tables {
		return ident
	}

	if allow_virtual && id in catalog.virtual_tables {
		return ident
	}

	// A table that's going to be changed can't be in the INFORMATION_SCHEMA.
	if !allow_virtual {
		check_writable_schema(ident)!
	}

	// A view can only be read (see create_view_plan), it can't be changed yet
	// (#1448).
	if id in catalog.storage.views {
		return sqlstate_42601('${ident} is a view, not a table')
	}

	return sqlstate_42p01_table(ident) // table does not exist
}

// ConnectionOptions can modify the behavior of a connection when it is opened.
// You should not create the ConnectionOptions instance manually. Instead, use
// default_connection_options() as a starting point and modify the attributes.
pub struct ConnectionOptions {
pub mut:
	// page_size is the size of each page in bytes, which must be more than 16
	// and at most 65535. It's only used for :memory: databases and new files, a
	// file always uses the page size it was created with.
	page_size int
	// In short, vsql (with default options) when dealing with concurrent
	// read/write access to single file provides the following protections:
	//
	// - Fine: Multiple processes open() the same file.
	//
	// - Fine: Multiple goroutines sharing an open() on the same file.
	//
	// - Bad: Multiple goroutines open() the same file.
	//
	// The mutex option will protect against the third Bad case if you
	// provide the same mutex instance to all open() calls:
	//
	//   mutex := sync.new_rwmutex() // only create one of these
	//
	//   mut options := default_connection_options()
	//   options.mutex = mutex
	//
	// Since locking all database isn't ideal. You could provide a consistent
	// RwMutex that belongs to each file - such as from a map.
	mutex &sync.RwMutex = unsafe { nil }
	// create_index_timeout is how long CREATE INDEX waits for other
	// transactions that have changed the table to finish (the index can't
	// include rows that it can't see yet), before it fails with a 55P03 lock
	// not available. The default is 60 seconds.
	create_index_timeout time.Duration
	// cache_size is the number of pages of a file that are kept in memory, so
	// that a page that's used again (such as by a scan or a search of the
	// B-tree) doesn't need to be read from the file again. The default is 2000
	// (8 MiB with the default page_size). 0 doesn't keep any. The pages are
	// kept for the next statement, unless another connection changed the file
	// in between.
	cache_size int
	// lock_timeout is how long a SERIALIZABLE transaction (including a statement
	// that changes the database outside of a transaction) waits for another
	// connection's SERIALIZABLE transaction to finish, before it fails with a
	// 40001 serialization failure. The default is 5 seconds.
	lock_timeout time.Duration
	// isolation_level is the isolation level of an SQL-transaction that doesn't
	// have one from START TRANSACTION or SET TRANSACTION, including a statement
	// outside of a transaction. The default is SERIALIZABLE, like the standard.
	// A READ COMMITTED or REPEATABLE READ transaction doesn't stop other
	// connections from committing while it runs (see isolation.v), but it fails
	// with 40001 if it commits while another connection has a SERIALIZABLE
	// transaction. Only the options that the connection is opened with are
	// used, not the ones given to add_catalog.
	isolation_level IsolationLevel = .serializable
	// full_fsync only makes a difference on macOS, where it's off by default.
	// A file is synced (with fsync) when a statement is committed, but on
	// macOS that only hands the changes to the drive, which may keep them in
	// its cache for a while, and may write it in a different order. If the
	// power fails (or the operating system stops), statements that were
	// committed may be lost, and the database file may even be left corrupt.
	// Stopping the process is always safe. full_fsync uses F_FULLFSYNC instead,
	// which also waits for the drive to write its cache. It is much slower
	// (7 to 15 times slower for "vsql bench" on a Mac). On Linux and
	// Windows, syncing a file already writes the cache of the drive, so
	// full_fsync is accepted but does nothing.
	full_fsync bool
}

// default_connection_options returns the sensible defaults used by open() and
// the correct base to provide your own option overrides. See ConnectionOptions.
pub fn default_connection_options() ConnectionOptions {
	return ConnectionOptions{
		page_size:            4096
		mutex:                sync.new_rwmutex()
		create_index_timeout: 60 * time.second
		cache_size:           2000
		lock_timeout:         5 * time.second
	}
}

// clear_warnings removes all the existing warnings associated with this
// connection. Warnings are not ever reset, although only 100 of the most recent
// warnings are retained.
//
// This is to be able to collect all warnings during some arbitrary process
// defined by the application. Instead, you should call clear_warnings() before
// starting a block of work.
pub fn (mut conn Connection) clear_warnings() {
	$if autofree {
		// The list is emptied rather than replaced, since -autofree doesn't
		// free a field that's replaced (https://github.com/vlang/v/issues/32943).
		h := arena_pause()
		conn.warnings.trim(0)
		arena_resume(h)
		conn.free_kept_arena(conn.warnings_arena)
		conn.warnings_arena = unsafe { nil }
		conn.dropped_warnings = 0
	} $else {
		conn.warnings = []Condition{}
	}
	conn.more_conditions = false
}

// clear_collected_columns empties collected_columns and correlated_columns,
// which outlive the statement (see arena_pause). They're cleared rather than
// replaced, and the lists of correlated columns are freed, since -autofree
// doesn't free a field that's replaced
// (https://github.com/vlang/v/issues/32943).
@[manualfree]
fn (mut conn Connection) clear_collected_columns() {
	h := arena_pause()
	defer {
		arena_resume(h)
	}
	conn.collected_columns.clear()
	$if autofree {
		// free() frees each name as well.
		for _, mut sources in conn.correlated_columns {
			unsafe { sources.free() }
		}
	}
	conn.correlated_columns.clear()
}

// clear_direct_query_headers empties direct_query_headers (see
// Connection.direct), freeing the copy of reserved that each header has.
@[manualfree]
fn (mut conn Connection) clear_direct_query_headers() {
	h := arena_pause()
	defer {
		arena_resume(h)
	}
	$if autofree {
		for _, mut header in conn.direct_query_headers {
			unsafe { header.reserved.free() }
		}
	}
	conn.direct_query_headers.clear()
}

// set_last_vacuum sets last_vacuum (or last_vacuum_analyze if analyze), which
// outlives the statement, to a copy of rows in an arena of its own (see
// kept_arena_begin). The rows it replaces are freed.
fn (mut conn Connection) set_last_vacuum(rows [][]Value, analyze bool) {
	h, paused := kept_arena_begin()
	mut copy := [][]Value{cap: rows.len}
	for row in rows {
		mut values := []Value{cap: row.len}
		for value in row {
			values << value.detached()
		}
		copy << values
	}
	kept_arena_end(h, paused)
	if analyze {
		arena_free_handle(conn.last_vacuum_analyze_arena)
		conn.last_vacuum_analyze = copy
		conn.last_vacuum_analyze_arena = h
	} else {
		arena_free_handle(conn.last_vacuum_arena)
		conn.last_vacuum = copy
		conn.last_vacuum_arena = h
	}
}

// set_current_names sets the current catalog and schema (SET CATALOG and SET
// SCHEMA), which outlive the statement (see arena_pause), so they're copied to
// the heap. The ones they replace are freed (with -autofree), since a struct
// field that's replaced isn't (https://github.com/vlang/v/issues/32943): each
// is a copy that's made here, a constant, or in the connection's arena (when
// it was opened), and free() leaves the last two alone.
@[manualfree]
fn (mut conn Connection) set_current_names(catalog string, schema string) {
	h := arena_pause()
	defer {
		arena_resume(h)
	}
	new_catalog := catalog.clone()
	new_schema := schema.clone()
	$if autofree {
		unsafe {
			conn.current_catalog.free()
			conn.current_schema.free()
		}
	}
	conn.current_catalog = new_catalog
	conn.current_schema = new_schema
}

// begin_row must be called before evaluating the expressions for each new row
// so that NEXT VALUE FOR returns a new value.
//
// ISO/IEC 9075-2:2023, 4.29, Sequence generators
//
// The rows of a subquery (in an expression) don't begin a new row because
// they're part of the row that contains the subquery, and NEXT VALUE FOR can't
// be used in a subquery.
fn (mut conn Connection) begin_row() {
	if conn.subquery_scopes.len == 0 {
		// The map outlives the statement (see arena_pause). It's cleared
		// rather than replaced, since -autofree doesn't free the map that a
		// field had.
		h := arena_pause()
		conn.row_sequence_values.clear()
		arena_resume(h)
	}
}

fn (mut conn Connection) add_warning(warning IError) {
	$if autofree {
		cond := conn.warning_copy(warning)
		conn.push_warning(cond)
	} $else {
		conn.warnings << condition_of(warning)
		if conn.warnings.len > conn.condition_area_limit {
			conn.warnings = conn.warnings[conn.warnings.len - conn.condition_area_limit..].clone()
			conn.more_conditions = true
		}
	}
}

// warning_copy copies a warning into the warnings arena (with -autofree),
// which outlives the statement, until clear_warnings. The conditions aren't
// copied to the heap, since -autofree wouldn't free what they have.
fn (mut conn Connection) warning_copy(warning IError) Condition {
	mut paused := unsafe { nil }
	if isnil(conn.warnings_arena) {
		h, p := kept_arena_begin()
		conn.warnings_arena = h
		paused = p
	} else {
		paused = kept_arena_push(conn.warnings_arena)
	}
	cond := condition_of(warning)
	kept_arena_pop(conn.warnings_arena, paused)
	return cond
}

// push_warning adds a condition (that warning_copy made) to the warnings
// (with -autofree). The list is on the heap, and changed in place: it's
// copied as bytes, since << would copy what the condition has. When more than
// the limit have been dropped, the rest are copied into a new arena, so that
// the arena doesn't grow forever if the warnings aren't cleared.
@[manualfree]
fn (mut conn Connection) push_warning(cond Condition) {
	h := arena_pause()
	free_when_grown(mut conn.warnings)
	unsafe { conn.warnings.push_many(&cond, 1) }
	limit := conn.condition_area_limit
	if conn.warnings.len > limit {
		drop := conn.warnings.len - limit
		size := int(sizeof(Condition))
		unsafe {
			C.memmove(conn.warnings.data, &u8(conn.warnings.data) + drop * size, limit * size)
		}
		conn.warnings.trim(limit)
		conn.more_conditions = true
		conn.dropped_warnings += drop
	}
	arena_resume(h)

	if conn.dropped_warnings > limit {
		old := conn.warnings_arena
		conn.warnings_arena = unsafe { nil }
		for i in 0 .. conn.warnings.len {
			copied := conn.warning_copy(conn.warnings[i].ierror())
			unsafe { C.memcpy(&conn.warnings[i], &copied, sizeof(Condition)) }
		}
		conn.free_kept_arena(old)
		conn.dropped_warnings = 0
	}
}

// SavedWarnings are the warnings of a connection, so that what's added while
// a statement is compiled can be undone (see save_warnings).
struct SavedWarnings {
	data voidptr
	len  int
	list []Condition
}

// save_warnings saves the warnings, and restore_warnings puts them back.
// With -autofree, they're saved as bytes (they're in the warnings arena, which
// isn't freed while they're saved), and copied again when they're put back,
// since the arena may have been replaced (see push_warning).
@[manualfree]
fn (mut conn Connection) save_warnings() SavedWarnings {
	$if autofree {
		if conn.warnings.len == 0 {
			return SavedWarnings{}
		}
		size := conn.warnings.len * int(sizeof(Condition))
		data := unsafe { C.malloc(size) }
		unsafe { C.memcpy(data, conn.warnings.data, size) }
		return SavedWarnings{
			data: data
			len:  conn.warnings.len
		}
	} $else {
		return SavedWarnings{
			list: conn.warnings.clone()
		}
	}
}

@[manualfree]
fn (mut conn Connection) restore_warnings(saved SavedWarnings) {
	$if autofree {
		h := arena_pause()
		conn.warnings.trim(0)
		arena_resume(h)
		if saved.len == 0 {
			return
		}
		conds := unsafe { &Condition(saved.data) }
		for i in 0 .. saved.len {
			cond := conn.warning_copy(unsafe { conds[i] }.ierror())
			conn.push_warning(cond)
		}
		unsafe { C.free(saved.data) }
	} $else {
		conn.warnings = saved.list
	}
}

// flag adds features that a statement uses to flagged_features, while it's
// flagged (see PreparedStmt.features, which has its own arena).
fn (mut conn Connection) flag(features ...string) {
	if conn.flagging {
		conn.flagged_features << features
	}
}
