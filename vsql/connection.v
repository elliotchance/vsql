// connection.v has the Connection, which is the entry point of the library:
// it opens a database and executes statements on it.

module vsql

import builtin.closure
import os
import sync
import sync.stdatomic
import time

// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.4.3, SQL-implementations
// ISO/IEC 9075-1:2023, 4.4.3.3, SQL-servers

// default_schema_name is the schema that a connection starts with (its
// CURRENT_SCHEMA), which every catalog has.
pub const default_schema_name = 'PUBLIC'

// A CatalogConnection is a catalog of a Connection: a database file, or
// ``:memory:``. The current one is Connection.catalog.
@[heap]
pub struct CatalogConnection {
	// path is the file name of the database. It can be the special name
	// ':memory:'.
	path         string
	catalog_name string
mut:
	// storage reads and writes the pages of the catalog. For a file, it opens
	// the file when a statement uses it (see lock_file).
	storage Storage
	// options are the options that the catalog was added with. vsql uses their
	// mutex each time that it locks the file.
	options ConnectionOptions
	// virtual_tables are the tables that get their rows from a V function, not
	// from the file, by their storage ID. They are the tables of
	// Connection.create_virtual_table and the views of the INFORMATION_SCHEMA
	// and VSQL schemas.
	virtual_tables map[string]VirtualTable
	// write_pending is true when a statement released its write connection,
	// but finish_write did not decide yet if it keeps the changes.
	write_pending bool
	// cancel_state is Connection.cancel_state. Thus, when the statement is
	// canceled, vsql stops the wait for a lock (see
	// IsolationLock.acquire_cancelable).
	cancel_state &stdatomic.AtomicVal[u32] = unsafe { nil }
}

// A Connection lets you query a database file, and get information about it.
// Use open() or open_database() to create a Connection.
@[heap]
pub struct Connection {
mut:
	// V never frees a closure itself, and each expression that vsql compiles
	// makes some closures (see CompileResult). Thus, each statement runs in a
	// frame of lifetime, and vsql releases the closures that it made when it
	// ends, see PreparedStmt.query. frame_work runs frame_stmt (or describes
	// frame_describe, see describe_parameters). vsql makes it only one time,
	// so that it is not a closure that vsql loses for each statement.
	lifetime closure.Lifetime
	// kept has the closures that stay for the life of the connection. vsql
	// makes them when the connection opens and when it adds a catalog (such as
	// frame_work and the views of the INFORMATION_SCHEMA). vsql releases them
	// when the connection closes, see keep. Some of them refer to the
	// connection, so if vsql did not release them, it could never free the
	// connection.
	kept           closure.Lifetime
	frame_work     fn () = unsafe { nil }
	frame_active   bool
	frame_ran      bool
	frame_stmt     &PreparedStmt = unsafe { nil }
	frame_describe ?Stmt
	frame_params   map[string]Value
	frame_result   Result
	frame_err      ?IError
	// arena is the arena of the statement that runs now. arena_kept is the
	// arena that each statement uses again (-d vsql_arena, see arena_begin).
	arena      voidptr
	arena_kept voidptr
	// setup_arena has the memory that the connection allocates when it opens
	// (and when it adds a catalog or the PostgreSQL functions). vsql keeps it
	// until the connection closes (see setup_arena_begin).
	setup_arena voidptr
	// scratch_arenas are arenas that vsql uses again while a statement arena
	// runs, one for each level of nesting. scratch_depth is the number of
	// scratch arenas in use (see scratch_arena_begin).
	scratch_arenas []voidptr
	scratch_depth  int
	// scratch_closures is the number of closures that the lifetime had when
	// each scratch arena in use started. deferred_arenas are the scratch arenas
	// that vsql keeps until the statement ends, because vsql made closures
	// while they were pushed (see scratch_arena_release).
	scratch_closures []int
	deferred_arenas  []voidptr
	// statement_cache has the statements that the connection parsed, by their
	// text, see prepare.
	statement_cache StatementCache
	catalogs        map[string]&CatalogConnection
	// funcs are the functions that a statement can call, by name and argument
	// types (see register_func). open() adds the built-in functions.
	funcs []Func
	// external_functions are the definitions of the functions that
	// create_function registered.
	external_functions []ExternalFunction
	// cast_rules are for CAST() (see cast.v).
	cast_rules map[string]CastFunc
	// unary_operators and binary_operators are for operators (see
	// operators.v).
	unary_operators  map[string]UnaryOperatorFunc
	binary_operators map[string]BinaryOperatorFunc
	// current_schema is the schema of a table name that has no schema (the
	// CURRENT_SCHEMA). Its first value is 'PUBLIC'.
	current_schema string
	// current_catalog is the CURRENT_CATALOG (also known as the database). Its
	// first value is the catalog of the first database that the connection
	// opens.
	current_catalog string
	// row_sequence_values are the values that NEXT VALUE FOR returned for the
	// row that vsql calculates now. All of the NEXT VALUE FOR expressions of
	// the same sequence must return the same value in a row. See begin_row().
	row_sequence_values map[string]i64
	// sequence_currvals has the value that NEXT VALUE FOR last returned in this
	// session for each sequence (by Identifier.id()), for CURRVAL. lastval is
	// the last value that a sequence or identity column gave, for LASTVAL.
	// Like the sequences, a rollback does not change them.
	sequence_currvals map[string]i64
	lastval           ?i64
	// uuid_v7_timestamp is the timestamp of the last UUID that
	// GENERATE_UUID_V7() made, in 1/4096 of a millisecond. Each new UUID gets
	// a greater timestamp (see uuid_v7_timestamp).
	uuid_v7_timestamp u64
	// dry_run is set when vsql calculates expressions only to find errors (such
	// as for an UPDATE that matched no rows). The expressions must then have no
	// side effects, such as a new value of a sequence.
	dry_run bool
	// describing is set while vsql compiles a prepared statement to find the
	// data type of each dynamic parameter. parameter_types gets these types
	// (see describe_parameters). compiled_parameters are the dynamic
	// parameters that vsql compiled, also if it did not find their type.
	describing          bool
	parameter_types     map[string]Type
	compiled_parameters map[string]bool
	// subquery_scopes has one scope for each subquery (in an expression, such
	// as EXISTS) that vsql plans or calculates now, the innermost last. A
	// subquery can refer to the columns of the queries that contain it, see
	// SubqueryScope.
	subquery_scopes []SubqueryScope
	// subquery_results has the result of each subquery that vsql calculated in
	// the statement that executes now, by its query (see run_subquery). vsql
	// clears them when each statement starts.
	subquery_results map[voidptr]SubqueryResult
	// with_results has a WithResult for each <with list element> (by its key)
	// of the <query expression>s that vsql plans now.
	with_results map[voidptr]&WithResult
	// subquery_tables has the id of each table that a subquery reads, when
	// vsql plans the subquery while collect_subquery_tables is set (see
	// tables_of_subqueries).
	collect_subquery_tables bool
	subquery_tables         []string
	// view_usage records what the query of a view uses while vsql plans it
	// (see Connection.view_usage_of), when it is not nil.
	view_usage &ViewUsage = unsafe { nil }
	// flagging is true while PreparedStmt.features resolves the names of a
	// statement, see Connection.resolved_features.
	flagging bool
	// flagged_features and flagged_tables are what vsql found while flagging
	// is true. flagged_tables has the tables that a subquery reads, or that a
	// part of the query reads when flag_query_tables is set (for an INSERT).
	flagged_features  []string
	flagged_tables    []string
	flag_query_tables bool
	// next_value_not_allowed is set (to a name such as "UNION" or "a derived
	// table") while vsql plans a query that cannot contain a NEXT VALUE FOR,
	// see Compiler.
	next_value_not_allowed string
	// collect_columns is set while vsql compiles the sort keys of a cursor (see
	// DeclareCursor.sort_columns). collected_columns then has the id of each
	// column that a column reference identifies. correlated_columns has the
	// ids of the columns that each column of a correlation name comes from.
	collect_columns    bool
	collected_columns  map[string]bool
	correlated_columns map[string][]string
	// collected_subquery is set if vsql plans a subquery while collect_columns
	// is set. vsql knows all of the columns that a subquery uses only when it
	// runs.
	collected_subquery bool
	// recursive_queries are the RecursiveQuerys (by their address) whose own
	// query vsql plans or runs now, see RecursiveQueryState. Only
	// set_recursive_query sets it.
	recursive_queries map[voidptr]RecursiveQueryState
	// recursive_query is the RecursiveQuery of the next query expression that
	// vsql plans, see create_query_expression_plan.
	recursive_query &RecursiveQuery = unsafe { nil }
	// recursive_reads is the number of the reads of a RecursiveQuery (in its
	// own query) that vsql planned, see check_recursive_reads.
	recursive_reads int
	// without_view_where is set while vsql checks a view with LOCAL CHECK
	// OPTION. vsql then does not use the WHERE of each view that it reads, see
	// check_view_option.
	without_view_where bool
	// nondeterministic_not_allowed is the object that vsql creates (a view
	// with CHECK OPTION) while it plans its query, when the query cannot
	// contain a potential source of non-determinism, see check_deterministic.
	nondeterministic_not_allowed string
	// nondeterministic_leaf_allowed is set for a view with LOCAL CHECK OPTION,
	// whose leaf underlying table (the view in its FROM) can be not
	// deterministic, see check_view_deterministic.
	nondeterministic_leaf_allowed bool
	// in_derived_table is set while vsql plans a derived table, but not a
	// subquery in it, see values_aggregation_query.
	in_derived_table bool
	// direct_query_transaction is true when a query in direct (see
	// Connection.direct) started an SQL-transaction that did not change
	// anything.
	direct_query_transaction bool
	// direct_query_headers has the header of each catalog (by name) that the
	// first query of that SQL-transaction read, see check_direct_query.
	direct_query_headers map[string]Header
	// cursors are the standing cursors that the connection declared, by name
	// (see DeclareCursor).
	cursors map[string]&Cursor
	// statement_timestamp is the time (in UTC) of the statement that executes
	// now, and statement_time_zone is its time zone (in minutes). Each
	// <datetime value function> in the statement returns this time, see
	// set_statement_timestamp.
	statement_timestamp time.Time
	statement_time_zone i16
	// session_time_zone is the current default time zone displacement of the
	// SQL-session (in minutes), when SET TIME ZONE changed it. If not, it is
	// none, and the time zone comes from now (see session_now).
	session_time_zone ?i16
	// next_transaction is the characteristics that SET TRANSACTION gives to
	// the next SQL-transaction, if START TRANSACTION or a statement
	// (implicitly) starts it.
	next_transaction ?TransactionCharacteristics
	// branch_of is the characteristics of the SQL-transaction of the Agent when
	// it is active on a different SQL-connection (T262). A transaction of this
	// SQL-connection is then a branch of it (see Agent.direct).
	branch_of ?TransactionCharacteristics
	// enduring_transaction is the characteristics that SET SESSION
	// CHARACTERISTICS gives. See enduring_characteristics.
	enduring_transaction TransactionCharacteristics
	// savepoints are the savepoints of the current SQL-transaction, oldest
	// first.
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
	// diagnostics is the diagnostics area of the last statement of this
	// connection. vsql keeps statement_diagnostics while a statement runs,
	// until it replaces diagnostics (see begin_diagnostics).
	diagnostics           DiagnosticsArea
	statement_diagnostics StatementDiagnostics
	// last_vacuum_arena and last_vacuum_analyze_arena have the rows of
	// last_vacuum and last_vacuum_analyze (-d vsql_arena, see set_last_vacuum).
	last_vacuum_arena         voidptr
	last_vacuum_analyze_arena voidptr
	// error_arena has the last error that a statement returned (-d vsql_arena,
	// see error_copy).
	error_arena voidptr
	// cancel_state shows if a statement executes now (statement_running), and
	// if a cancel asked it to stop (statement_canceled), see cancel. Other
	// threads change it, so vsql uses only atomic operations on it.
	cancel_state &stdatomic.AtomicVal[u32] = stdatomic.new_atomic[u32](statement_idle)
pub mut:
	// condition_area_limit is the most warnings that the current
	// SQL-transaction keeps. DIAGNOSTICS SIZE sets it (see
	// ``initiate_transaction``).
	condition_area_limit int = max_conditions
	// now lets you override the wall clock that vsql uses. The Time must be in
	// UTC, with a separate offset for the current local timezone (in positive
	// or negative minutes).
	now fn () (time.Time, i16) @[required]
	// warnings are SQLSTATE errors that do not stop the execution, such as when
	// a runtime CAST must truncate a value.
	//
	// vsql never resets the warnings, but it keeps only the 100 most recent
	// warnings (or the DIAGNOSTICS SIZE of the SQL-transaction). This lets the
	// application collect all warnings during a process that it defines. To get
	// only the warnings of a block of work, call clear_warnings() before it.
	warnings []IError
	// warnings_arena has the data of the conditions of warnings (-d vsql_arena,
	// see add_warning). dropped_warnings is the number of conditions that vsql
	// dropped from warnings after it made the arena.
	warnings_arena   voidptr
	dropped_warnings int
	// total_dropped_warnings is the number of warnings that vsql dropped from
	// warnings since the connection opened (with -autofree, see
	// StatementDiagnostics).
	total_dropped_warnings int
	// diagnostics_arena has the data of diagnostics (with -autofree, see
	// end_diagnostics).
	diagnostics_arena voidptr
	// more_conditions is true if vsql dropped a warning from warnings since the
	// last clear_warnings(), because there were more than the limit.
	//
	// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.b
	more_conditions bool
}

// open is the convenience function for open_database() with default options.
pub fn open(path string) !&Connection {
	return open_database(path, default_connection_options())
}

// open_database opens an existing database file, or creates a new file if the
// path does not exist.
//
// If the file exists, open_database assumes that the file is a valid database
// file (not corrupt). If it is not, the behavior is not known, and a crash can
// occur.
//
// Use the special file name ":memory:" to create a database that is only in
// memory. This is faster, but all its data is gone after the connection closes.
//
// More than one connection can use open_database() to read and write the same
// file at the same time, with these default protections:
//
// - Fine: Multiple processes open_database() the same file.
//
// - Fine: Multiple goroutines share an open_database() on the same file.
//
// - Bad: Multiple goroutines open_database() the same file.
//
// See ConnectionOptions and default_connection_options().
pub fn open_database(path string, options ConnectionOptions) !&Connection {
	// The name is a local variable, because -autofree does not free a string
	// that goes directly to a function
	// (https://github.com/vlang/v/issues/32980).
	catalog_name := catalog_name_from_path(path)
	return open_database_named(path, catalog_name, options)
}

// remove_wal_file removes the log of the database at path, if the log exists.
// The function frees the path of the log, because -autofree does not free a
// string that goes directly to a function
// (https://github.com/vlang/v/issues/32980).
@[manualfree]
fn remove_wal_file(path string) {
	log_path := wal_path(path)
	// It removes the log only if it exists, because -autofree also does not
	// free the error for a file that does not exist.
	if os.exists(log_path) {
		os.rm(log_path) or {}
	}
	unsafe { log_path.free() }
}

// open_database_named is open_database with a catalog name that does not come
// from the file name. The SQL tests use it for a file with the catalog
// ":memory:", because on Windows the name of a file cannot be ":memory:.vsql".
fn open_database_named(path string, catalog_name string, options ConnectionOptions) !&Connection {
	mut init_schema := false

	// If the file does not exist, vsql makes a new file, and then opens it.
	if !os.exists(path) && path != ':memory:' {
		check_page_size(options.page_size)!
		// If a log of a deleted file stays, vsql must not copy it into this
		// file.
		remove_wal_file(path)
		init_database_file(path, options.page_size)!
		init_schema = true
	}

	mut conn := open_connection(path, catalog_name, options)!
	if init_schema {
		// The file is kept, but the connection must release its session lock.
		conn.query('CREATE SCHEMA public') or {
			// The error is in the error arena of the connection, and close frees
			// that arena. Thus, vsql copies the error to the heap.
			h := arena_pause()
			e := copy_error(err)
			arena_resume(h)
			conn.close()
			return e
		}
	}

	return conn
}

// session_path is the file that each connection to the database at path has
// a shared lock on. See Storage.recover().
fn session_path(path string) string {
	return '${path}.session'
}

// catalog_name_from_path is the name of the catalog of a database file. It is
// the file name up to the first period, without the folder, such as ``foo`` for
// ``/data/foo.vsql``.
pub fn catalog_name_from_path(path string) string {
	// It is the same as os.base(path).split('.')[0], but it does not make the
	// strings and the array that -autofree does not free (vsql calls it before
	// the connection has an arena).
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

// open_connection starts an SQL-session. At the start, its SQL-session
// context has:
//
// - The catalog of the file (and the PUBLIC schema) as the defaults.
// - The time zone of the system.
// - No warnings, cursors or prepared statements.
// - No statement that executes.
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

// KeptWork is the work that Connection.keep runs: it opens a connection, adds
// a catalog, or registers the PostgreSQL functions and tables.
@[heap]
struct KeptWork {
	open bool
	// postgresql registers the functions and tables of PostgreSQL clients,
	// and does not add a catalog (see Connection.register_postgresql).
	postgresql   bool
	pg_database  string
	catalog_name string
	path         string
	options      ConnectionOptions
mut:
	conn &Connection = unsafe { nil }
	ran  bool
	err  ?IError
}

// keep runs work in a frame of kept, so that vsql releases the closures that
// it makes when the connection closes. vsql cannot release the closure that
// runs the work (it is not part of the frame). Thus, that closure refers only
// to work, which keep clears after. If a different lifetime already has a
// frame on this thread (a statement opens the connection), the work runs in
// that frame.
fn (mut conn Connection) keep(mut work KeptWork) ! {
	work.conn = conn
	run := fn [mut work] () {
		work.ran = true
		work.run() or { work.err = copy_error(err) }
	}
	conn.kept.frame(run) or {
		if !work.ran {
			run()
		}
	}

	err := work.err
	work.conn = unsafe { nil }
	work.err = none
	if e := err {
		return e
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
// clients use (see register_pg_functions and register_pg_virtual_tables). It
// registers them in a frame of kept, like the built-in functions, because
// their closures refer to the catalog. If not, vsql never releases those
// closures, and thus the full database, also after the connection closes.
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
		if stmt := conn.frame_describe {
			conn.describe_statement(stmt, conn.frame_params) or { conn.frame_err = copy_error(err) }
			return
		}
		mut p := conn.frame_stmt
		conn.frame_result = p.query_statement(conn.frame_params) or {
			conn.frame_err = copy_error(err)
			Result{}
		}
	}
}

// close releases the session lock of each file catalog, closes its files, and
// releases the closures it kept (see ``keep``). The last connection to a file
// also removes its write-ahead log and lock files, see ``remove_log`` and
// ``remove_lock_files``. Do not use the connection after you close it.
pub fn (mut conn Connection) close() {
	conn.kept.dispose() or {}
	// It fails if a statement of the connection runs now (a statement closes
	// the connection). That statement keeps its closures until it ends.
	conn.lifetime.dispose() or {}
	// vsql frees the values that it makes when it closes the files (for
	// example, the paths of the lock files) with the arena of the connection
	// (see setup_arena_begin).
	setup_h := conn.setup_arena_begin()
	for _, mut catalog in conn.catalogs {
		if catalog.path != ':memory:' {
			catalog.storage.isolation.close()
			catalog.storage.deferral.close()

			// It is the last connection if it can get an exclusive session
			// lock.
			last := catalog.storage.session.try_exclusive() or { false }
			if last {
				// If vsql cannot remove the log, the log stays, and the next
				// connection recovers it as usual.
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
		// the data of the connection.
		unsafe { free(conn) }
	}
}

// add_catalog adds another database file (path) to the connection, as the
// catalog catalog_name. The file must already exist (only open() creates a new
// file), or be ``:memory:``. Every catalog is in the same SQL-transaction. A
// table in another catalog is named with the catalog, or SET CATALOG selects
// the catalog. It is an error 42P04 if the connection already has a catalog
// with the name.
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

	// vsql uses this pager only when path == ':memory:', but V must have a
	// value here. For a file, Storage.open_file replaces the B-tree and its
	// pager.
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

	// A catalog that vsql adds during a transaction joins the transaction.
	// Thus, vsql must lock it first, see isolation.v.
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

	// A new catalog in memory needs its PUBLIC schema. The schema name has the
	// catalog, so the current catalog does not change. The catalog name is a
	// delimited identifier, because it is the exact name, which can be lower
	// case.
	if path == ':memory:' {
		conn.query('CREATE SCHEMA "${catalog_name.replace('"', '""')}".public')!
	}

	// The catalog joins the SQL-transaction, but this does not change
	// anything (unless it is REPEATABLE READ, see
	// CatalogConnection.start_transaction). It becomes active with the next
	// statement that changes the database.
	if in_transaction {
		catalog.start_transaction(conn.isolation_level)!
		conn.finish_write(true)!

		// A rollback to a savepoint from before the catalog joined the
		// transaction undoes all of the changes since it joined.
		for mut savepoint in conn.savepoints {
			h := kept_arena_push(savepoint.arena)
			savepoint.catalogs[catalog_name.clone()] = catalog.storage.savepoint_state()
			kept_arena_pop(savepoint.arena, h)
		}
	}
}

// recover_log copies the log into the database file when this is the first
// connection to the file. The power possibly failed after the last
// connection, and then the database file lost the changes that were not
// synced. If there is a different connection, the power did not fail after
// that connection opened.
fn (mut conn CatalogConnection) recover_log() ! {
	conn.storage.log.sync()
	if !wal_has_statements(mut conn.storage.log) || !conn.storage.session.try_exclusive()! {
		return
	}

	// The session lock must become shared again, also if the copy of the log
	// fails. If not, no other connection can open the database.
	conn.replay_log() or {
		conn.storage.session.shared() or {}
		return err
	}
	conn.storage.session.shared()!
}

// remove_log removes the log when the last connection to the file closes (see
// Connection.close), like SQLite removes its -wal file. A connection that is
// not the last one does not change the log, because a different connection
// uses it. vsql syncs the database file first, so the log has nothing that is
// not on the disk. If the process stops before vsql removes the log, the next
// connection copies it again, which does not change the file.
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

// lock_file opens the database file (unless it is already open, see
// Storage.file) and locks it. A different process can replace the file while
// it is not locked. If that occurred, lock_file opens and locks the file
// again. Windows does not let a process replace a file that is open (see
// FileIdentity), so on Windows lock_file never opens it again.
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

	// The write-ahead log can have a committed statement that vsql did not copy
	// into the database file (because the process stopped). vsql must copy it
	// before it can read the file. For this, vsql needs an exclusive lock on
	// the file.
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

	// A SERIALIZABLE transaction on a different connection can keep the pages
	// that it changed in memory until it ends (see Storage.prepare_commit).
	// Until then, no other connection can change the file. While it keeps the
	// pages, it has an exclusive deferral lock. Thus, this statement waits for
	// a shared lock (until the end of the statement), the same as for a
	// SERIALIZABLE transaction.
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

// begin_transaction starts in storage an SQL-transaction that did not change
// anything yet, because the statement that opened the write connection
// changes the database (#672). It is part of the statement. Thus, if the
// statement fails, the SQL-transaction again did not change anything.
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

// release_write_connection runs (usually deferred) at the end of a statement
// that changes the database. vsql does not know yet if the statement
// succeeded, so the file stays locked until finish_write.
fn (mut conn CatalogConnection) release_write_connection() {
	conn.write_pending = true
}

// finish_write must run after each statement. If the statement opened a write
// connection, finish_write keeps its changes if it succeeded, or discards them
// if it failed. Then it unlocks the file.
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

	if err := first_err {
		return err
	}
}

// unlock_write unlocks the file that open_write_connection locked, after vsql
// kept or discarded the changes of the statement.
fn (mut conn CatalogConnection) unlock_write() {
	if conn.path != ':memory:' {
		conn.unlock_file(true)
		conn.options.mutex.unlock()
	}
}

// commit_catalogs keeps the changes of a statement in all of the catalogs that
// it changed, or, if it can, in none of them. This is important for a COMMIT,
// which must cancel all of the changes of the SQL-transaction if it cannot
// complete (ISO/IEC 9075-2:2023, 17.7, <commit statement>, General Rules,
// 6.b).
//
// Each catalog in a file has its own write-ahead log, so vsql commits each
// catalog separately. To be almost one commit, vsql first does the work that
// can fail (it writes the pages to each log) for all of the catalogs, see
// wal_prepare. Only then does it commit each catalog: it adds its commit
// frame, which is a small write and a sync. A catalog in memory cannot fail
// to commit, so the catalogs in memory are last (catalogs must have the files
// first).
//
// A gap stays. Only a commit protocol across the logs (and a change to the
// file format) can close it. The addition of the commit frame to one log can
// fail, or the process can stop, after vsql committed a different catalog.
// That catalog then keeps its changes. vsql discards the changes of the other
// catalogs (or the next connection rolls them back, if the process stopped).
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

	if err := commit_err {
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

	if err := first_err {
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

	// A reader must not write anything (also not the header), because other
	// readers can read the file at the same time.
	conn.unlock_file(false)

	conn.options.mutex.runlock()
}

// has_next_value returns true if the tokens contain a NEXT VALUE FOR, which
// changes the sequence.
fn has_next_value(tokens []Token) bool {
	for i in 1 .. tokens.len {
		if tokens[i - 1].token == token_next && tokens[i].token == token_value {
			return true
		}
	}

	return false
}

// prepare returns a precompiled statement that you can execute many times, with
// different parameters. The tables and columns that it uses must exist (see
// PreparedStmt.resolve_names), but vsql finds them again each time that it
// executes.
//
// With -d vsql_arena, vsql parses it in a separate arena, and frees that arena
// with the statement (see PreparedStmt.free).
pub fn (mut conn Connection) prepare(sql_stmt string) !PreparedStmt {
	h := prepared_arena_begin()
	mut prepared := conn.parse(sql_stmt) or {
		return conn.prepared_arena_fail(h, err)
	}
	// A schema change keeps parts of the statement in the definitions that it
	// makes (for example, the search condition of a CHECK). These definitions
	// live longer than the statement. Thus, vsql parses the statement again in
	// the arena of the connection, as for a schema change that query runs (see
	// changes_schema).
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

// prepare_in_connection_arena prepares a statement in the arena of the
// connection. vsql keeps that arena until the connection closes (see prepare).
fn (mut conn Connection) prepare_in_connection_arena(sql_stmt string) !PreparedStmt {
	conn.connection_arena_push()
	defer {
		conn.connection_arena_pop()
	}
	mut prepared := conn.parse(sql_stmt)!
	prepared.resolve_names() or {
		conn.statement_failed(err)
		return err
	}

	return prepared
}

// parse returns a statement that is only parsed, like prepare, but it does not
// resolve the names that it uses. Execution resolves them, so a statement that
// executes immediately (such as with query) does not need to resolve them
// first.
pub fn (mut conn Connection) parse(sql_stmt string) !PreparedStmt {
	return conn.parse_statement(sql_stmt) or {
		conn.statement_failed(err)
		return err
	}
}

fn (mut conn Connection) parse_statement(sql_stmt string) !PreparedStmt {
	t := start_timer()
	parsed := conn.parse_cached(sql_stmt)!
	elapsed_parse := t.elapsed()
	// The data types of the dynamic parameters come from the tables that the
	// statement uses, so the cache does not keep them.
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

// parse_uncached parses a statement, as parse does, but it never uses the
// statement cache. It is for a statement that vsql keeps as long as a cursor
// (see PreparedStmt.declare_cursor).
fn (mut conn Connection) parse_uncached(sql_stmt string) !Stmt {
	stmt, _, _, _ := parse_sql(sql_stmt)!

	return stmt
}

// parse_cached parses a statement, unless the connection already parsed the
// same text, see StatementCache. The cache does not keep a statement with a
// syntax error.
fn (mut conn Connection) parse_cached(sql_stmt string) !ParsedStmt {
	if parsed := conn.statement_cache.find(sql_stmt) {
		return parsed
	}

	// vsql parses a statement for the cache in a separate arena (see
	// cache_arena_begin).
	cache_arena := if sql_stmt.len <= statement_cache_max_length {
		cache_arena_begin(conn.arena)
	} else {
		unsafe { nil }
	}
	stmt, explain, tokens, features := parse_sql(sql_stmt) or {
		cache_arena_end(cache_arena)
		e := copy_error(err)
		arena_free_handle(cache_arena)
		return e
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

// parse_sql parses a statement. It returns the statement, if it has EXPLAIN,
// its tokens (without the EXPLAIN) and the features that it uses.
fn parse_sql(sql_stmt string) !(Stmt, bool, []Token, []string) {
	mut tokens, lexical_features := tokenize_with_features(sql_stmt)!

	// EXPLAIN is not part of the SQL standard. Thus, the parser does not read
	// it: vsql removes it from the front of the tokens. A statement that has
	// only white space and comments has no tokens, which is a syntax error.
	mut explain := false
	if tokens.len > 0 && tokens[0].is_word(sql_stmt, 'EXPLAIN') {
		explain = true
		tokens = tokens[1..].clone()
	}

	stmt, mut features := parse_statement(tokens, sql_stmt, sql_stmt)!
	features << lexical_features
	// EXPLAIN is possible only for a query, searched DELETE or searched
	// UPDATE. EXPLAIN of all other statements is an error when it executes, so
	// vsql does not flag it.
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

// parse_tokens parses the tokens of text. A syntax error does not say where
// the error is.
fn parse_tokens(tokens []Token, text string) !Stmt {
	stmt, _ := parse_statement(tokens, text, '')!

	return stmt
}

// parse_statement parses a statement, and also returns the features outside
// of Core SQL that it uses (see flag). text is the text of the tokens. source
// is also the text if a syntax error must say where it is (see
// describe_syntax_error).
fn parse_statement(tokens []Token, text string, source string) !(Stmt, []string) {
	mut p := Parser{
		tokens: tokens
		text:   text
	}
	stmt := p.start() or {
		if err is ParseUnhandled {
			return p.syntax_error(source)
		}
		return err
	}
	mut features := p.features.clone()
	features << token_features(tokens)

	return stmt, features
}

// query executes a statement, and returns its result set if it has one.
pub fn (mut conn Connection) query(sql_stmt string) !Result {
	if conn.arena_begin() {
		return conn.query_in_arena(sql_stmt)
	}
	mut prepared := conn.parse(sql_stmt)!

	return prepared.query(map[string]Value{})
}

// query_in_arena runs a statement in the statement arena (see arena_begin).
// Then, it copies the result (or the error) out of the arena.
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
	// vsql parsed the statement in the statement arena. The result has the
	// names of that statement, also if the statement runs in the arena of the
	// connection.
	copy := result.detached()
	conn.arena_release()

	return copy
}

// changes_schema is true for a statement that creates, changes or drops a
// table, view, schema, sequence or index. All other statements run in the
// statement arena after vsql parses them. They pause the arena for the values
// that must live longer than the statement (see arena_pause).
//
// A statement that changes the schema runs in the arena of the connection (see
// connection_arena_push). vsql keeps the values that it makes until the
// connection closes, and does not free them one at a time. The reason is that
// many copies share the definitions (see Storage.definitions_begin).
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

// cancel asks the statement that runs on the connection (on another thread) to
// stop, and returns true if there was one. It is the only function that you can
// call while another thread uses the connection. The statement fails soon after
// with a 57014 query canceled, which (like any other error) leaves the database
// as it was before the statement. If no statement runs, nothing happens, so
// cancel does not stop a statement that starts after it returns.
pub fn (conn &Connection) cancel() bool {
	mut state := conn.cancel_state

	return state.compare_and_swap(statement_running, statement_canceled)
}

// check_canceled raises 57014 query canceled if a cancel stopped the statement
// that executes now. vsql checks it for each row (or batch of rows), so that
// a long statement stops soon after the cancel.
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

	// It runs in the statement arena (with -d vsql_arena), as a statement does.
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

// register_func adds a function, unless a function with the same name and
// argument types already exists. Only the arguments choose which function a
// call uses, so the return type is not important (ISO/IEC 9075-2:2023, 11.60,
// <SQL-invoked routine>, Syntax Rules, 20). CHARACTER arguments are CHARACTER
// VARYING, see function_arg_type.
fn (mut conn Connection) register_func(func Func) ! {
	for i in 0 .. conn.funcs.len {
		if conn.funcs[i].name == func.name
			&& same_function_arg_types(conn.funcs[i].arg_types, func.arg_types) {
			return sqlstate_42723('${func.name}(${func.arg_types.map(it.str()).join(', ')})')
		}
	}

	mut f := func
	if f.arg_names.len == 0 && !f.called_on_null_input {
		if names := builtin_arg_names(f.name) {
			f = Func{
				...f
				arg_names: names[..f.arg_types.len].clone()
			}
		}
	}

	conn.funcs << f
}

// same_function_arg_types is true if the same arguments find a function with
// the arguments a and a function with b, see function_arg_type. It does not
// make arrays, because vsql calls it for each function that it registers, with
// each function that it registered before.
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

// function_arg_type is the type of an argument that vsql uses to find a
// function: a CHARACTER is a CHARACTER VARYING, and a BINARY is a BINARY
// VARYING.
fn function_arg_type(t Type) SQLType {
	return match t.typ {
		.is_character { .is_varchar }
		.is_binary { .is_varbinary }
		else { t.typ }
	}
}

// catalog is the current catalog (see current_catalog_name), which SET CATALOG
// changes.
pub fn (mut conn Connection) catalog() &CatalogConnection {
	return conn.catalogs[conn.current_catalog] or {
		panic('unknown catalog: ${conn.current_catalog}')
	}
}

// catalog_for returns the catalog of a fully qualified identifier, such as an
// identifier from resolve_schema_identifier(), which checked that the catalog
// exists.
fn (mut conn Connection) catalog_for(ident Identifier) &CatalogConnection {
	return conn.catalogs[ident.catalog_name] or {
		panic('unknown catalog: ${ident.catalog_name}')
	}
}

fn (conn Connection) find_function(func_name string, arg_types []Type) !Func {
	return conn.find_function_in('', func_name, arg_types)
}

// find_function_in finds the function that a call with a name and arguments
// uses. A name without a schema (schema_name is empty) finds a standard
// function first, and only then a routine of the VSQL schema. VSQL is always
// the last schema of the SQL-path. This is because vsql uses only the first
// schema of the path that has a function with that name and arguments. A name
// with the schema VSQL finds only the routines of VSQL. No other schema has
// routines.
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

	name := if schema_name == '' { func_name } else { '${schema_name}.${func_name}' }
	return sqlstate_42883('function does not exist: ${name}(${arg_types.map(it.str()).join(', ')})')
}

// best_function is the function (a routine of the VSQL schema if vsql_routine
// is true, or not if it is false) that is the best match for the arguments, if
// there is one.
fn (conn Connection) best_function(func_name string, arg_types []Type, vsql_routine bool) ?Func {
	// An exact match of the argument types always wins. If there is none, vsql
	// can implicitly cast a numeric argument to a parameter with a wider
	// numeric type. The standard defines the numeric functions for all
	// <numeric value expression>s (6.30). Thus, ABS(-3) or LN(10) can use the
	// NUMERIC or DOUBLE PRECISION version. If more than one function matches,
	// the function with the lowest cost wins. Thus, vsql uses NUMERIC, not
	// DOUBLE PRECISION, for an exact numeric.
	mut best := ?Func(none)
	mut best_cost := -1
	for f in conn.funcs {
		if func_name != f.name || arg_types.len != f.arg_types.len
			|| f.is_vsql_routine() != vsql_routine {
			continue
		}
		// The value and key of ARG_MIN and ARG_MAX can be of all types. Thus,
		// vsql uses only the number of arguments to find them (V405-07 and
		// V405-08).
		if f.is_agg && f.name in arg_extreme_functions {
			return f
		}

		mut cost := 0
		for i, t in arg_types {
			// All CHARACTER types are CHARACTER VARYING, and BINARY types are
			// BINARY VARYING, for the argument and the parameter (so that a
			// call can use a function with a CHARACTER parameter). vsql
			// compares only the SQLType, so that the precision, scale and
			// nullability are not part of the comparison.
			c := implicit_cast_cost(function_arg_type(t), function_arg_type(f.arg_types[i])) or {
				cost = -1
				break
			}

			// vsql does not (yet) implicitly cast the arguments of aggregate
			// functions, but it does for the binary set functions (see
			// register_builtin_funcs).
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

// implicit_cast_cost returns 0 if the types are the same. If vsql can
// implicitly cast from to the type to, when it chooses a function, it returns
// a positive cost. TIMESTAMP is in the type precedence list of DATE (F054).
// Thus, a TIMESTAMP parameter can get a DATE argument, which vsql casts to
// TIMESTAMP (see RoutineInvocation).
//
// Also, a CHARACTER LARGE OBJECT parameter can get a CHARACTER VARYING (or
// CHARACTER, see function_arg_type), and a BINARY LARGE OBJECT parameter can
// get a BINARY VARYING. These casts have a cost, so vsql still prefers a
// function with a CHARACTER VARYING or BINARY VARYING version.
//
// ISO/IEC 9075-2:2023, 9.7, Type precedence list determination, Syntax Rules, 5-8
// ISO/IEC 9075-2:2023, 9.7, Type precedence list determination, Syntax Rules, 12
fn implicit_cast_cost(from SQLType, to SQLType) ?int {
	if from == .is_date && to in [.is_timestamp_without_time_zone, .is_timestamp_with_time_zone] {
		return 1
	}
	if (from == .is_varchar && to == .is_clob) || (from == .is_varbinary && to == .is_blob) {
		return 1
	}

	return implicit_numeric_cast_cost(from, to)
}

// implicit_numeric_cast_cost returns 0 if the types are the same. If vsql can
// implicitly cast from to the numeric type to, when it chooses a function, it
// returns a positive cost. A cast from an exact numeric to an approximate
// numeric costs more than a cast to a wider type of the same category.
fn implicit_numeric_cast_cost(from SQLType, to SQLType) ?int {
	if from == to {
		return 0
	}

	if !from.is_number() || !to.is_number() {
		return none
	}

	// All other numbers can be a DECFLOAT, but with a high cost. Thus, vsql
	// uses the DECFLOAT version only when an argument is a DECFLOAT (ISO/IEC
	// 9075-2:2023, 9.7, Type precedence list determination). A DECFLOAT is a
	// DOUBLE PRECISION, with a higher cost, only for a function that does not
	// have a DECFLOAT version, such as DEGREES.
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

// vsql gives a FunctionContext to every function (also one registered with
// Connection.create_function) when it calls the function. The FunctionContext
// has what the function can know other than its arguments: the current
// statement, its session and transaction, and the database itself.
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

// clock_timestamp is the time now, read from the wall clock each time it is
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

// in_transaction is true if the statement is in a transaction that START
// TRANSACTION started, and false if the statement is its own transaction.
pub fn (ctx FunctionContext) in_transaction() bool {
	return ctx.conn.in_transaction()
}

// register_flagged_function registers a function from a prototype,
// "name(type, ...) type" (each parameter can have a name before its type),
// that the SQL Flagger flags with features. It is only for the PostgreSQL
// functions (see pg.v). A program registers a function with create_function.
fn (mut conn Connection) register_flagged_function(prototype string, func fn (FunctionContext, []Value) !Value, features []string) ! {
	prototype_name, params, return_name := prototype_parts(prototype)!
	function_name := new_function_identifier(prototype_name)!.entity_name
	mut arg_types := []Type{}
	mut arg_names := []string{}
	for arg in params {
		if arg.trim_space() != '' {
			name, typ := prototype_parameter(arg.trim_space())!
			arg_names << name
			arg_types << typ
		}
	}

	return_type := prototype_type(return_name)!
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

// prototype_parts splits a function prototype, "name(type, ...) type", into
// the name, the parameters and the return type. The types of the PostgreSQL
// functions do not have a size, so they do not have parentheses.
fn prototype_parts(prototype string) !(string, []string, string) {
	open_paren := prototype.index('(') or { -1 }
	close_paren := prototype.index(')') or { -1 }
	if open_paren < 1 || close_paren < open_paren
		|| prototype[close_paren + 1..].trim_space() == '' {
		return sqlstate_42601('invalid function prototype: ${prototype}')
	}

	return prototype[..open_paren].trim_space(), prototype[open_paren + 1..close_paren].split(','), prototype[close_paren + 1..].trim_space()
}

// prototype_type is a type in a function prototype, such as "integer".
fn prototype_type(name string) !Type {
	return type_from_name(name.trim_space().to_upper(), 0, 0)
}

// prototype_parameter is the name and type of a parameter of a function
// prototype, which is a type (such as "INTEGER"), or a name then a type (such
// as "n INTEGER"). The name is upper case, and it is empty when there is no
// name.
fn prototype_parameter(param string) !(string, Type) {
	if !param.contains(' ') {
		return '', prototype_type(param)!
	}

	return param.all_before(' ').to_upper(), prototype_type(param.all_after(' '))!
}

// create_virtual_table registers a function that gives data at runtime to a
// virtual table. create_table is a CREATE VIRTUAL TABLE, which has only the
// name and type of each column, such as
// "CREATE VIRTUAL TABLE produce (name VARCHAR(50), price NUMERIC(5, 2))".
pub fn (mut conn Connection) create_virtual_table(create_table string, data VirtualTableProviderFn) ! {
	conn.create_flagged_virtual_table(create_table, data, [])!
}

// create_flagged_virtual_table is create_virtual_table for a table that the
// SQL Flagger flags with features when a statement reads it, such as the
// PostgreSQL system catalog (see pg.v).
// It is manualfree, and the table keeps copies, because -autofree frees
// create_table and the parsed statement.
@[manualfree]
fn (mut conn Connection) create_flagged_virtual_table(create_table string, data VirtualTableProviderFn, features []string) ! {
	// vsql keeps the table until the connection closes. Thus, vsql makes it in
	// the setup arena (see setup_arena_begin), if no other arena runs.
	h := conn.setup_arena_begin()
	defer {
		setup_arena_end(h)
	}
	stmt := parse_virtual_table(create_table)!
	stmt.check_limits(stmt.table_name)!

	// vsql loads the schemas only when the connection reads the file.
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
}

// schemas returns the schemas in this catalog (database). This includes the
// INFORMATION_SCHEMA and VSQL schemas (and the schema of any other virtual
// table), which have ``is_virtual`` set.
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

// sequences returns the sequences in the provided schema. If the schema does
// not exist, it returns an empty list.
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
// schema, sorted by table name and then index name. If the schema does not
// exist, it returns an empty list.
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
// Connection.create_virtual_table()), which have ``is_virtual`` set. If the
// schema does not exist, it returns an empty list.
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
	// With -autofree, vsql copies each string, because the caller owns the
	// result, and frees it when it replaces it (see own_string).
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

	// A table that a statement changes cannot be in the INFORMATION_SCHEMA.
	if !allow_virtual {
		check_writable_schema(ident)!
	}

	// A view is read as a derived table (see create_view_plan), and INSERT,
	// UPDATE and DELETE change its base table (see updatable_view).
	if id in catalog.storage.views {
		return sqlstate_42601('${ident} is a view, not a table')
	}

	return sqlstate_42p01_table(ident) // table does not exist
}

// ConnectionOptions can change the behavior of a connection when it is opened.
// Do not create the ConnectionOptions instance manually. Instead, use
// default_connection_options() as a starting point and change the attributes.
pub struct ConnectionOptions {
pub mut:
	// page_size is the size of each page in bytes, which must be more than 16
	// and at most 65535. It is only used for ``:memory:`` databases and new
	// files, a file always uses the page size it was created with.
	page_size int
	// mutex protects a file that more than one connection in the same process
	// opens. vsql (with the default options) gives these protections for
	// concurrent reads and writes of a file:
	//
	// - Fine: Multiple processes open() the same file.
	// - Fine: Multiple goroutines share an open() on the same file.
	// - Bad: Multiple goroutines open() the same file.
	//
	// The mutex option protects against the third (Bad) case if the same mutex is
	// given to every open_database() of the file::
	//
	//   mutex := sync.new_rwmutex() // only create one of these
	//
	//   mut options := default_connection_options()
	//   options.mutex = mutex
	//
	// A lock on every database is not ideal, so it can be a mutex for each file
	// instead, such as from a map.
	mutex &sync.RwMutex = unsafe { nil }
	// create_index_timeout is how long CREATE INDEX waits for other
	// transactions that changed the table to finish, before it fails with a
	// 55P03 lock not available. The index cannot include rows that it cannot
	// see yet. The default is 60 seconds.
	create_index_timeout time.Duration
	// cache_size is the number of pages of a file that vsql keeps in memory.
	// When vsql uses a page again (such as for a scan or a search of the
	// B-tree), it then does not read the page from the file again. The default
	// is 2000 (8 MiB with the default page_size). 0 does not keep any. vsql
	// keeps the pages for the next statement, unless another connection changed
	// the file in between.
	cache_size int
	// lock_timeout is how long a SERIALIZABLE transaction (and a statement that
	// changes the database outside of a transaction) waits for another
	// connection's SERIALIZABLE transaction to finish, before it fails with a
	// 40001 serialization failure. The default is 5 seconds.
	lock_timeout time.Duration
	// isolation_level is the isolation level of an SQL-transaction that does
	// not have one from START TRANSACTION or SET TRANSACTION, and of a
	// statement outside of a transaction. The default is SERIALIZABLE, like the
	// standard. A READ COMMITTED or REPEATABLE READ transaction lets other
	// connections commit while it runs (see ``isolation.v``). But it fails with
	// 40001 if it commits while another connection has a SERIALIZABLE
	// transaction. The connection uses only the options that it opens with, not
	// the ones given to add_catalog.
	isolation_level IsolationLevel = .serializable
	// full_fsync only makes a difference on macOS, where it is off by default.
	//
	// vsql syncs a file (with fsync) when a statement commits. But on macOS,
	// that only gives the changes to the drive. The drive can keep them in its
	// cache for some time, and can write them in a different order. If the
	// power fails (or the operating system stops), the database can lose
	// committed statements, and the file can become corrupt. It is always safe
	// to stop the process.
	//
	// full_fsync uses F_FULLFSYNC instead, which also waits for the drive to
	// write its cache. It is much slower (7 to 15 times slower for "vsql bench"
	// on a Mac). On Linux and Windows, a sync of a file already writes the
	// cache of the drive, so full_fsync has no effect there.
	full_fsync bool
}

// default_connection_options returns the sensible defaults that open() uses,
// and the correct base for your own options. See ConnectionOptions.
pub fn default_connection_options() ConnectionOptions {
	return ConnectionOptions{
		page_size:            4096
		mutex:                sync.new_rwmutex()
		create_index_timeout: 60 * time.second
		cache_size:           2000
		lock_timeout:         5 * time.second
	}
}

// clear_warnings removes all the warnings of this connection. vsql never resets
// the warnings, but it keeps only the 100 most recent warnings.
//
// This lets the application collect all warnings during a process that it
// defines. To get only the warnings of a block of work, call clear_warnings()
// before it.
pub fn (mut conn Connection) clear_warnings() {
	$if autofree {
		// vsql empties the list and does not replace it, because -autofree
		// does not free a field that vsql replaces.
		h := arena_pause()
		conn.shorten_warnings(0)
		arena_resume(h)
		conn.free_kept_arena(conn.warnings_arena)
		conn.warnings_arena = unsafe { nil }
		conn.dropped_warnings = 0
	} $else {
		conn.warnings = []IError{}
	}
	conn.more_conditions = false
}

// clear_collected_columns empties collected_columns and correlated_columns,
// which live longer than the statement (see arena_pause). The function clears
// them and does not replace them. It also frees the lists of correlated
// columns, because -autofree does not free a field that vsql replaces.
@[manualfree]
fn (mut conn Connection) clear_collected_columns() {
	h := arena_pause()
	defer {
		arena_resume(h)
	}
	conn.collected_columns.clear()
	$if autofree {
		// free() also frees each name.
		for _, mut sources in conn.correlated_columns {
			unsafe { sources.free() }
		}
	}
	conn.correlated_columns.clear()
}

// clear_direct_query_headers empties direct_query_headers (see
// Connection.direct), and frees the copy of reserved that each header has.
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

// set_last_vacuum sets last_vacuum (or last_vacuum_analyze if analyze) to a
// copy of rows in a separate arena (see kept_arena_begin), because the rows
// live longer than the statement. The function frees the rows that it
// replaces.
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
// SCHEMA). They live longer than the statement (see arena_pause), so the
// function copies them to the heap. With -autofree, it frees the names that it
// replaces, because -autofree does not free a struct field that vsql replaces.
// Each old name is a copy that this function made, a constant, or a value in
// the arena of the connection (from when the connection opened). free() does
// not change the last two.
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

// begin_row must run before vsql calculates the expressions for each new row,
// so that NEXT VALUE FOR returns a new value.
//
// ISO/IEC 9075-2:2023, 4.29, Sequence generators
//
// The rows of a subquery (in an expression) do not begin a new row, because
// they are part of the row that contains the subquery. Also, a subquery
// cannot contain a NEXT VALUE FOR.
fn (mut conn Connection) begin_row() {
	if conn.subquery_scopes.len == 0 {
		// The map lives longer than the statement (see arena_pause). vsql
		// clears the map and does not replace it, because -autofree does not
		// free the old map of a field.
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
		conn.warnings << copy_error(warning)
		if conn.warnings.len > conn.condition_area_limit {
			conn.warnings = conn.warnings[conn.warnings.len - conn.condition_area_limit..].clone()
			conn.more_conditions = true
		}
	}
}

// warning_copy copies a warning into the warnings arena (with -autofree). That
// arena lives longer than the statement, until clear_warnings. vsql does not
// copy the conditions to the heap, because -autofree does not free their data.
fn (mut conn Connection) warning_copy(warning IError) IError {
	mut paused := unsafe { nil }
	if isnil(conn.warnings_arena) {
		h, p := kept_arena_begin()
		conn.warnings_arena = h
		paused = p
	} else {
		paused = kept_arena_push(conn.warnings_arena)
	}
	cond := copy_error(warning)
	kept_arena_pop(conn.warnings_arena, paused)
	return cond
}

// push_warning adds a condition (that warning_copy made) to the warnings (with
// -autofree). The list is on the heap, and the function changes it in place.
// It copies the condition as bytes, because << copies the data of the
// condition. When vsql dropped more warnings than the limit, it copies the
// remaining warnings into a new arena. Thus, the arena does not grow without
// limit if vsql does not clear the warnings.
@[manualfree]
fn (mut conn Connection) push_warning(cond IError) {
	h := arena_pause()
	free_when_grown(mut conn.warnings)
	unsafe { conn.warnings.push_many(&cond, 1) }
	limit := conn.condition_area_limit
	if conn.warnings.len > limit {
		drop := conn.warnings.len - limit
		size := int(sizeof(IError))
		unsafe {
			C.memmove(conn.warnings.data, &u8(conn.warnings.data) + drop * size, limit * size)
		}
		conn.shorten_warnings(limit)
		conn.more_conditions = true
		conn.dropped_warnings += drop
		conn.total_dropped_warnings += drop
	}
	arena_resume(h)

	if conn.dropped_warnings > limit {
		old := conn.warnings_arena
		conn.warnings_arena = unsafe { nil }
		for i in 0 .. conn.warnings.len {
			copied := conn.warning_copy(conn.warnings[i])
			unsafe { C.memcpy(&conn.warnings[i], &copied, sizeof(IError)) }
		}
		conn.free_kept_arena(old)
		conn.dropped_warnings = 0
	}
}

// shorten_warnings drops the warnings after the first n, but does not free them
// (with -autofree). They are in the warnings arena (see warning_copy), or they
// are byte copies of warnings that vsql keeps (see push_warning). trim() frees
// each warning that it drops.
fn (mut conn Connection) shorten_warnings(n int) {
	unsafe {
		conn.warnings.len = n
	}
}

// SavedWarnings are the warnings of a connection. vsql uses them to remove the
// warnings that it adds while it compiles a statement (see save_warnings).
struct SavedWarnings {
	data voidptr
	len  int
	list []IError
}

// at is the ith saved warning (with -autofree). It copies the warning out as
// bytes, because &IError(data) is data as an error, not a pointer to an error.
fn (saved SavedWarnings) at(i int) IError {
	mut warning := IError(none)
	unsafe {
		C.memcpy(&warning, &u8(saved.data) + i * int(sizeof(IError)), sizeof(IError))
	}
	return warning
}

// save_warnings saves the warnings, and restore_warnings puts them back. With
// -autofree, save_warnings saves them as bytes. They are in the warnings arena,
// and vsql does not free that arena while they are saved. restore_warnings
// copies them again, because vsql can replace the arena (see push_warning).
@[manualfree]
fn (mut conn Connection) save_warnings() SavedWarnings {
	$if autofree {
		if conn.warnings.len == 0 {
			return SavedWarnings{}
		}
		size := conn.warnings.len * int(sizeof(IError))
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
		conn.shorten_warnings(0)
		arena_resume(h)
		if saved.len == 0 {
			return
		}
		for i in 0 .. saved.len {
			cond := conn.warning_copy(saved.at(i))
			conn.push_warning(cond)
		}
		unsafe { C.free(saved.data) }
	} $else {
		conn.warnings = saved.list
	}
}

// flag adds features that a statement uses to flagged_features, while vsql
// flags the statement (see PreparedStmt.features, which has its own arena).
fn (mut conn Connection) flag(features ...string) {
	if conn.flagging {
		conn.flagged_features << features
	}
}
