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
	// files are the files and directories that the file functions can use
	// (see ConnectionOptions.files and check_file_aliases).
	files []FileAlias
	// V never frees a closure itself, and each expression that vsql compiles
	// makes some closures (see BoundExpr). Thus, each statement runs in a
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
	kept         closure.Lifetime
	frame_work   fn () = unsafe { nil }
	frame_active bool
	frame_ran    bool
	frame_stmt   &PreparedStmt = unsafe { nil }
	// frame_describe is a reference, because -autofree does not free the old
	// value of an option field (a copy of the statement).
	frame_describe ?&Stmt
	frame_params   map[string]Value
	frame_result   Result
	frame_err      ?IError
	// statement_cache has the statements that the connection parsed, by their
	// text, see prepare.
	statement_cache StatementCache
	catalogs        map[string]&CatalogConnection
	// funcs are the functions that a statement can call, by name and argument
	// types (see register_func). open() adds the built-in functions. The
	// connection owns them, and frees them when it closes (see Func.free_heap).
	// Each is on the heap, so that a borrow of it stays valid when vsql
	// registers more functions.
	funcs []&Func
	// external_functions are the definitions of the functions that
	// create_function registered.
	external_functions []ExternalFunction
	// cast_rules are for CAST() (see cast.v).
	cast_rules map[string]CastFunc
	// current_schema is the schema of a table name that has no schema (the
	// CURRENT_SCHEMA). Its first value is 'PUBLIC'.
	current_schema string
	// current_catalog is the CURRENT_CATALOG (also known as the database). Its
	// first value is the catalog of the first database that the connection
	// opens.
	current_catalog string
	// session_collation is the SQL-session collation (see SET COLLATION), or 0
	// if there is none.
	session_collation Collation
	// names is the character set of the last SET NAMES, if CREATE CHARACTER SET
	// created it (see drop_character_set). It is none for a predefined
	// character set, such as UTF8 (the default).
	names ?Identifier
	// literal_character_set is the character set of SET NAMES, as
	// Type.character_set has it (an empty name is UTF8). It is the character
	// set of a <character string literal> without an introducer (see
	// tokenize_all).
	literal_character_set string
	// row_sequence_values are the values that NEXT VALUE FOR returned for the
	// row that vsql calculates now. All of the NEXT VALUE FOR expressions of
	// the same sequence must return the same value in a row. See begin_row().
	row_sequence_values map[string]i64
	// row_subquery_values is the row of the <row subquery> that vsql evaluates
	// now (see eval_row_subquery).
	row_subquery_values []Value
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
	// outer_results has the results of each correlated subquery (by its
	// OuterCache) that vsql calculated in the statement that executes now. vsql
	// clears them when each statement starts.
	outer_results map[voidptr]OuterResults
	// subquery_plans has the plans of the subqueries that the statement in the
	// frame (see lifetime) compiled. The closures of the statement use them
	// until the frame ends, and then vsql frees them (see own_subquery_plan).
	subquery_plans []&Plan
	// unframed_subquery_plans is true when subquery_plans also has the plans
	// that vsql makes outside of a frame (see own_unframed_subquery_plans).
	unframed_subquery_plans bool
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
	// skip_null_tested is set while vsql collects the columns that are not only
	// a column of an IS [NOT] NULL (see unloaded_columns).
	skip_null_tested bool
	// outer_columns are the collected columns that are outer references: a
	// column of a query that contains the query (see collect_column).
	outer_columns map[string]bool
	// subquery_columns are the collected columns of the tables of a subquery,
	// which are not columns of a query that contains it (see Subquery.plan).
	subquery_columns map[string]bool
	// recursive_queries are the RecursiveQuerys (by their address) whose own
	// query vsql plans or runs now, see RecursiveQueryState. Only
	// set_recursive_query sets it.
	recursive_queries map[voidptr]RecursiveQueryState
	// recursive_query is the RecursiveQuery of the next query expression that
	// vsql plans, see create_query_expression_plan.
	recursive_query &RecursiveQuery = unsafe { nil }
	// lateral_tables are the tables before a JSON_TABLE in FROM, which its
	// arguments can refer to, while vsql plans the JSON_TABLE (see
	// json_table_plan). lateral_hidden are the tables that it cannot refer to,
	// which are on the left of a RIGHT or FULL join that contains it.
	//
	// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 4
	lateral_tables map[string]&Table
	lateral_hidden []string
	// plan_tables are the tables (in a map of tables, such as Compiler.tables)
	// that the planner made for the plans that it makes now. A plan takes the
	// tables that were made while vsql made it (see take_plan_tables).
	plan_tables []&Table
	// plan_boxes are the nodes of statements that the planner made for the
	// plans that it makes now (see plan_ref). A plan takes them the same way
	// as plan_tables.
	plan_boxes []AstBox
	// lateral_rows are the rows of the tables before a JSON_TABLE, while vsql
	// reads the rows of the JSON_TABLE (see JoinOperation.lateral and
	// lateral_row).
	lateral_rows []Row
	// recursive_reads is the number of the reads of a RecursiveQuery (in its
	// own query) that vsql planned, see check_recursive_reads.
	recursive_reads int
	// keep_join_order is true while vsql plans a query expression with ORDER
	// BY, OFFSET or FETCH FIRST (or a query in it). Then Q305-02 does not
	// change the order of the sides of a join, because other optimizations
	// can use the order of the left side (such as Q306-01).
	keep_join_order bool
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
	// locators are the values that the valid locators of the current
	// SQL-transaction identify, by the locator (see new_locator).
	locators map[i64]Value
	// last_locator is the last locator that new_locator generated.
	last_locator i64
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
	// last_calibration are the rows of VSQL.LAST_CALIBRATION, from the last
	// SET COSTS ... TO CALIBRATED of this connection (see
	// CostCalibration.rows).
	last_calibration [][]Value
	// last_explain is the plan of the last statement that planned a query (or
	// of the last EXPLAIN statement or EXPLAIN() call), see set_last_explain.
	// Each statement clears it when it starts, and moves it to shown_explain,
	// which VSQL.LAST_EXPLAIN shows while the statement runs.
	last_explain  ?LastExplain
	shown_explain ?LastExplain
	// statement_clock times the outermost statement (see StatementClock). It
	// is none between statements.
	statement_clock ?StatementClock
	// step is the step of a plan that vsql adds work to (see StepWork). It is
	// idle_step when no step runs. pages_read, rows_read, allocated_bytes and
	// wait_ns are the totals of the storage, V and wait_times the last time
	// that vsql added them to a step (see add_storage_work).
	step      &StepStats = unsafe { nil }
	idle_step StepStats
	// subquery_depth is more than 0 while a subquery runs. Its steps are not
	// in the plan that EXPLAIN shows, so enter_step does not change step. Thus
	// the work of the subquery is added to the step that evaluates it.
	subquery_depth  int
	pages_read      u64
	rows_read       u64
	allocated_bytes u32
	wait_ns         u64
	// sleep_ns is the total time that SLEEP waited on this connection, in
	// nanoseconds (see wait_times).
	sleep_ns u64
	// explain_plans own the plans of set_last_explain (see
	// free_explain_plans).
	explain_plans []&Plan
	// diagnostics is the diagnostics area of the last statement of this
	// connection. vsql keeps statement_diagnostics while a statement runs,
	// until it replaces diagnostics (see begin_diagnostics).
	diagnostics           DiagnosticsArea
	statement_diagnostics StatementDiagnostics
	// cancel_state shows if a statement executes now (statement_running), and
	// if a cancel asked it to stop (statement_canceled), see cancel. Other
	// threads change it, so vsql uses only atomic operations on it.
	cancel_state &stdatomic.AtomicVal[u32] = stdatomic.new_atomic[u32](statement_idle)
	// warning_count is the number of warnings that the connection ever added.
	warning_count u64
	// statement_number increases for each statement that runs, see
	// DecorrelatedExists.
	statement_number u64
	// plan_cache keeps the plans of queries, see PlanCache.
	plan_cache PlanCache
	// disabled_optimizations are the codes of the query optimizations that are
	// off (see SET OPTIMIZATIONS).
	disabled_optimizations map[string]bool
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
	// total_dropped_warnings is the number of warnings that vsql dropped from
	// warnings since the connection opened (with -autofree, see
	// StatementDiagnostics).
	total_dropped_warnings int
	// more_conditions is true if vsql dropped a warning from warnings since the
	// last clear_warnings(), because there were more than the limit.
	//
	// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.b
	more_conditions bool
	// owned_mutex is the mutex that open made, or nil. No other connection has
	// it, so close frees it.
	owned_mutex &sync.RwMutex = unsafe { nil }
}

// open is the convenience function for open_database() with default options.
pub fn open(path string) !&Connection {
	options := default_connection_options()
	mut conn := open_database(path, options)!
	conn.owned_mutex = options.mutex

	return conn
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
	mut conn := open_database_named(path, catalog_name, options)!
	run_open_hook(mut conn)!

	return conn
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
	$if autofree {
		unsafe { log_path.free() }
	}
}

// open_database_named is open_database with a catalog name that does not come
// from the file name. The SQL tests use it for a file with the catalog
// ":memory:", because on Windows the name of a file cannot be ":memory:.vsql".
fn open_database_named(path string, catalog_name string, connection_options ConnectionOptions) !&Connection {
	// The files are checked before vsql creates a new file.
	mut options := connection_options
	options.files = check_file_aliases(options.files)!
	optimization_codes(options.disabled_optimizations)!

	// If the file does not exist, vsql makes a new file. A different
	// connection can make it at the same time. Thus the exclusive session lock
	// makes sure that only one connection makes it, and that no connection
	// opens it before it has the PUBLIC schema.
	if !os.exists(path) && path != ':memory:' {
		check_page_size(options.page_size)!
		mut session := SessionLock{
			path: session_path(path)
		}
		if lock_new_database(path, mut session)! {
			return create_database(path, catalog_name, options, session)
		}
	}

	return open_connection(path, catalog_name, options, none)
}

// lock_new_database returns true if this connection must create the database
// file at path. Then session has the exclusive session lock. It returns false
// if a different connection made the file, also if that occurred after this
// connection checked. Then session has no lock.
//
// The connection does not wait for the exclusive lock. The connection that
// creates the file changes its exclusive lock to a shared lock, and keeps the
// shared lock while it stays open. Thus a wait for the exclusive lock can be
// longer than the life of that connection, for example in a connection pool.
// Instead, if a different connection has a lock, this connection waits for a
// shared lock, which it gets after the PUBLIC schema is made. Then the file
// exists. If the file does not exist, the other lock was from a connection that
// also did not find the file, and this connection tries again.
fn lock_new_database(path string, mut session SessionLock) !bool {
	for {
		exclusive := session.try_lock_exclusive()!
		if !exclusive {
			session = session_lock(session.path)!
		}
		if os.exists(path) {
			session.close()
			return false
		}
		if exclusive {
			return true
		}
		session.close()
		time.sleep(time.millisecond)
	}
}

// create_database makes a new database file, and opens it. The connection
// has the exclusive session lock (session) while it creates the PUBLIC
// schema. Then the lock becomes shared, and the connections that wait for it
// can open the file.
fn create_database(path string, catalog_name string, options ConnectionOptions, session SessionLock) !&Connection {
	// The connection gets the session lock when it opens. Before that, an
	// error must release the lock.
	mut held := session
	mut kept := false
	defer {
		if !kept {
			held.close()
		}
	}

	// If a log of a deleted file stays, vsql must not copy it into this file.
	remove_wal_file(path)
	init_database_file(path, options.page_size)!

	kept = true
	mut conn := open_connection(path, catalog_name, options, session)!

	// The file is kept, but the connection must release its session lock.
	conn.init_catalog(catalog_name) or {
		conn.close()
		return err
	}
	for _, mut catalog in conn.catalogs {
		catalog.storage.session.shared()!
	}

	return conn
}

// init_catalog creates the PUBLIC schema of a new catalog, and stores its
// default weights of costs (see v018_set_costs.v). This is a step of the open
// operation, not statements of the connection. Thus, it is
// always READ WRITE, also when the next SQL-transaction is READ ONLY (for
// example, READ UNCOMMITTED). The characteristics of a SET TRANSACTION stay for
// the next statement. In an active SQL-transaction, the statement does not
// start an SQL-transaction, and vsql does not use these characteristics.
// The characteristics of the current SQL-transaction (such as the isolation
// level that transaction_isolation_level returns) also stay the same.
//
// Each statement is on the catalog, which is the current catalog while they
// run. The current catalog is then the same as before.
fn (mut conn Connection) init_catalog(catalog_name string) ! {
	current_catalog := conn.current_catalog
	next := conn.next_transaction
	read_only := conn.read_only
	isolation_level := conn.isolation_level
	condition_area_limit := conn.condition_area_limit
	defer {
		conn.current_catalog = current_catalog
		conn.next_transaction = next
		conn.read_only = read_only
		conn.isolation_level = isolation_level
		conn.condition_area_limit = condition_area_limit
	}

	conn.current_catalog = catalog_name
	for sql in ['CREATE SCHEMA PUBLIC', 'SET COSTS ALL TO DEFAULT'] {
		// Each statement uses these characteristics, not the enduring ones.
		conn.next_transaction = TransactionCharacteristics{
			isolation_level: .serializable
		}
		// A local, because -autofree does not free a result that is not used.
		// It frees the local at the end of each iteration.
		result := conn.query(sql)!
		_ = result
	}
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
	base := os.base(path)
	return base.all_before('.')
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
//
// session is the session lock of a new file, see create_database. If it is
// none, the connection gets a shared session lock.
fn open_connection(path string, catalog_name string, options ConnectionOptions, session ?SessionLock) !&Connection {
	mut conn := &Connection{
		files:                   options.files
		current_catalog:         catalog_name.clone()
		current_schema:          default_schema_name
		now:                     default_now
		isolation_level:         options.isolation_level
		default_isolation_level: options.isolation_level
		enduring_transaction:    TransactionCharacteristics{
			isolation_level: options.isolation_level
		}
	}
	conn.set_optimizations(optimization_codes(options.disabled_optimizations)!, false)
	conn.step = unsafe { &conn.idle_step }
	// The three lifetimes (lifetime, kept and plan_cache.lifetime) are empty.
	// Each one starts in its first frame. Thus, it belongs to the thread that
	// uses the connection, and an open that fails has nothing to dispose.
	mut work := &KeptWork{
		open:         true
		catalog_name: catalog_name
		path:         path
		options:      options
		session:      session
	}
	defer {
		$if autofree {
			unsafe {
				work.catalog_name.free()
				work.path.free()
				work.options.files.free()
				free(work)
			}
		}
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
	// session is the session lock of a new file, see open_connection.
	session ?SessionLock
	// rows_table makes a virtual table with the rows, for a "virtual_table"
	// directive of the SQL tests (see register_test_virtual_table).
	rows_table string
	rows       [][]Value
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
		work.run() or {
			// The work keeps a copy, and vsql frees err, because V never frees
			// an error (https://github.com/vlang/v/issues/33843).
			work.err = copy_error(err)
			drop_error(err)
		}
	}
	conn.kept.frame(run) or {
		if !work.ran {
			run()
		}
	}

	work.conn = unsafe { nil }
	// -autofree copies an option local, and an error that is returned from
	// an if-unwrap, and the error in the field then leaks. A plain local is
	// returned without a copy, so the field is freed after its copy.
	if err := work.err {
		work.err = none
		e := copy_error(err)
		drop_error(err)
		return e
	}
}

fn (mut work KeptWork) run() ! {
	mut conn := work.conn
	if work.postgresql {
		register_pg_functions(mut conn, work.pg_database)!
		register_pg_virtual_tables(mut conn, work.pg_database)!
		return
	}
	if work.rows_table != '' {
		conn.create_virtual_table(work.rows_table, rows_provider(work.rows))!
		return
	}
	if work.open {
		conn.make_frame_work()
		register_builtin_funcs(mut conn)!
	}

	conn.add_catalog_now(work.catalog_name, work.path, work.options, work.session)!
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
			conn.describe_statement(*stmt, conn.frame_params) or {
				// The frame keeps a copy (see query_frame).
				conn.frame_err = copy_error(err)
				drop_error(err)
			}
			return
		}
		mut p := conn.frame_stmt
		// The frame keeps a copy of the error, and vsql frees the error,
		// because V never frees an error
		// (https://github.com/vlang/v/issues/33843).
		conn.frame_result = p.query_statement(conn.frame_params) or {
			conn.frame_err = copy_error(err)
			drop_error(err)
			Result{}
		}
	}
}

// close releases the session lock of each file catalog, closes its files, and
// releases the closures it kept (see ``keep``). The last connection to a file
// also removes its write-ahead log and lock files, see ``remove_log`` and
// ``remove_lock_files``. Do not use the connection after you close it.
pub fn (mut conn Connection) close() {
	run_close_hook(mut conn)
	conn.kept.dispose() or {}
	conn.dispose_plan_cache()
	conn.free_cursors()
	conn.free_subquery_plans()
	free_explain_error(conn.last_explain)
	conn.last_explain = none
	conn.free_explain_plans()
	// Nodes that vsql made while it ran a plan (and not while it made one) have
	// no plan that owns them (see plan_ref).
	conn.free_plan_boxes(0)
	// The definitions of the functions of create_function. -autofree never
	// frees a field of the connection, which is on the heap.
	$if autofree {
		// The field is then empty, because drop_connection drops the
		// fields of the connection again.
		drop_external_functions(&conn.external_functions)
		unsafe {
			C.memset(&conn.external_functions, 0, sizeof([]ExternalFunction))
			free_map(&conn.lateral_tables)
		}
	}
	// It fails if a statement of the connection runs now (a statement closes
	// the connection). That statement keeps its closures until it ends.
	conn.lifetime.dispose() or {}
	for _, mut catalog in conn.catalogs {
		if catalog.path != ':memory:' {
			catalog.storage.isolation.close()
			catalog.storage.deferral.close()

			// It is the last connection if it can get an exclusive session
			// lock.
			last := catalog.storage.session.try_exclusive() or { ignored(err, false) }
			if last {
				// If vsql cannot remove the log, the log stays, and the next
				// connection recovers it as usual. V never frees an error
				// (https://github.com/vlang/v/issues/33843).
				catalog.remove_log() or { drop_error(err) }
			}
			catalog.storage.close_files()
			catalog.storage.free_schema()
			if last {
				catalog.remove_lock_files()
			}
			catalog.storage.session.close()
		} else {
			// A catalog in memory has its definitions too.
			catalog.storage.free_schema()
		}
	}
	// The statement cache is a user of the nodes of each statement that it has.
	for slot in conn.statement_cache.slots {
		release_ast_boxes(slot.parsed.ast_boxes)
	}
	conn.free_funcs()
	// The tables of each catalog share the nodes of their definitions (see
	// Storage.definition_boxes), so they are freed after everything else.
	mut definition_boxes := []&AstBoxes{cap: conn.catalogs.len}
	for _, catalog in conn.catalogs {
		definition_boxes << catalog.storage.definition_boxes
	}
	conn.free_catalogs()
	for boxes in definition_boxes {
		free_ast_boxes(boxes)
	}
	$if autofree {
		unsafe { definition_boxes.free() }
	}
	$if autofree {
		// The catalogs share cancel_state, and they are closed now.
		unsafe { free(conn.cancel_state) }
		if !isnil(conn.owned_mutex) {
			conn.owned_mutex.destroy()
			unsafe { free(conn.owned_mutex) }
		}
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

fn (mut conn Connection) add_catalog_now(catalog_name string, path string, options ConnectionOptions, session ?SessionLock) ! {
	conn.plan_cache.epoch++
	if catalog_name in conn.catalogs {
		return sqlstate_42p04(catalog_name)
	}

	// A file uses the page size it was created with.
	if path == ':memory:' {
		check_page_size(options.page_size)!
	}

	// A file has no pager until Storage.open reads its header (see
	// Storage.reset_btree). V must have a value here, so it is a nil
	// FilePager, which vsql does not use. A MemoryPager would not be freed,
	// because copies of the storage share it.
	pager := if path == ':memory:' {
		Pager(new_memory_pager())
	} else {
		Pager(unsafe { &FilePager(nil) })
	}
	mut catalog := &CatalogConnection{
		catalog_name: catalog_name
		path:         path
		storage:      new_storage(pager, options.page_size)
		options:      options
		cancel_state: conn.cancel_state
	}
	catalog.storage.catalog = catalog

	if path != ':memory:' {
		// Locals, because -autofree does not free a call result that is an
		// argument.
		if s := session {
			catalog.storage.session = s
		} else {
			lock_path := session_path(path)
			new_session := session_lock(lock_path)!
			catalog.storage.session = new_session
		}
		catalog.storage.cache_size = options.cache_size
		catalog.storage.isolation = IsolationLock{
			path: isolation_path(path)
		}
		catalog.storage.deferral = IsolationLock{
			path: deferral_path(path)
		}
		// -autofree does not free the maps of the log that the new log
		// replaces.
		$if autofree {
			unsafe {
				free_map(&catalog.storage.log.synced_pages)
				free_map(&catalog.storage.log.unsynced_pages)
			}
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

	// A new catalog in memory needs its PUBLIC schema and its weights.
	if path == ':memory:' {
		conn.init_catalog(catalog_name)!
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
			savepoint.catalogs[catalog_name.clone()] = catalog.storage.savepoint_state()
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
	conn.lock_mutex()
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
	// os.rm does not free the message of its error when it fails (such as
	// when the log is already gone).
	if os.exists(conn.storage.log.path) {
		os.rm(conn.storage.log.path)!
	}
}

// replay_log copies the log into the database file, see recover_log.
fn (mut conn CatalogConnection) replay_log() ! {
	conn.lock_mutex()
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
		start := time.sys_mono_now()
		if exclusive {
			flock_lock_exclusive(mut conn.storage.data_lock, conn.storage.file, conn.path)!
		} else {
			flock_lock_shared(mut conn.storage.data_lock, conn.storage.file, conn.path)!
		}
		conn.storage.lock_wait_ns += time.sys_mono_now() - start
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

// lock_mutex locks the mutex of the file for a change (see
// ConnectionOptions.mutex). It adds the time that it waited to
// Storage.lock_wait_ns.
fn (mut conn CatalogConnection) lock_mutex() {
	start := time.sys_mono_now()
	conn.options.mutex.@lock()
	conn.storage.lock_wait_ns += time.sys_mono_now() - start
}

// rlock_mutex is lock_mutex for a read.
fn (mut conn CatalogConnection) rlock_mutex() {
	start := time.sys_mono_now()
	conn.options.mutex.@rlock()
	conn.storage.lock_wait_ns += time.sys_mono_now() - start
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

// open_read_connection locks the file for a read. A read connection can be in a
// connection that already has a lock on the file (for example, a function that
// reads the indexes, in a statement). Then the connection keeps the lock that
// it has, and only counts the new read connection (see file_locks). A second
// lock on the same file is not safe:
//
// - On Windows, the second lock replaces the first one, and the first one then
//   stays locked until the process stops.
// - flock() has only one lock for each open file. Thus, when the second read
//   connection releases its lock, the first one has no lock.
fn (mut conn CatalogConnection) open_read_connection() ! {
	if conn.path == ':memory:' {
		return
	}
	if conn.storage.file_locks > 0 {
		conn.storage.file_locks++
		return
	}

	conn.rlock_mutex()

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

	conn.lock_mutex()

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
	// -autofree does not free an array that is a mut argument.
	defer {
		$if autofree {
			unsafe {
				catalogs.free()
				memory_catalogs.free()
			}
		}
	}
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

	// The errors are returned from the "or" blocks, and not kept in a ?IError,
	// because -autofree does not free the copy of an error in an option.
	if success {
		commit_catalogs(mut catalogs) or {
			unlock_catalogs(mut catalogs)
			return err
		}
	} else {
		discard_statements(mut catalogs) or {
			unlock_catalogs(mut catalogs)
			return err
		}
	}
	unlock_catalogs(mut catalogs)
}

// unlock_catalogs unlocks each catalog after a statement (see unlock_write).
fn unlock_catalogs(mut catalogs []&CatalogConnection) {
	for mut catalog in catalogs {
		catalog.unlock_write()
	}
}

// discard_statements discards the changes of the statement in each catalog.
// It returns the first error, after it discards the other catalogs.
fn discard_statements(mut catalogs []&CatalogConnection) ! {
	for i in 0 .. catalogs.len {
		catalogs[i].storage.discard_statement(catalogs[i].path) or {
			discard_catalogs(mut catalogs, i + 1)
			return err
		}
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
//
// The errors are returned from the "or" blocks, and not kept in a ?IError,
// because -autofree does not free the copy of an error in an option.
fn commit_catalogs(mut catalogs []&CatalogConnection) ! {
	for mut catalog in catalogs {
		catalog.storage.prepare_commit(catalog.path) or {
			discard_catalogs(mut catalogs, 0)
			return err
		}
	}
	for i in 0 .. catalogs.len {
		catalogs[i].storage.finish_commit(catalogs[i].path) or {
			discard_catalogs(mut catalogs, i)
			return err
		}
	}
}

// discard_catalogs discards the changes of the statement in each catalog from
// index from, after a commit failed. Their errors are not used, because the
// error of the commit is returned.
fn discard_catalogs(mut catalogs []&CatalogConnection, from int) {
	for i in from .. catalogs.len {
		catalogs[i].storage.discard_statement(catalogs[i].path) or {}
	}
}

// take_isolation_error returns the first error from the end of an isolation
// block in any catalog, see Storage.end_isolation.
//
// The error is returned from the "or" block, and not kept in a ?IError,
// because -autofree does not free the copy of an error in an option.
fn (mut conn Connection) take_isolation_error() ! {
	for _, mut catalog in conn.catalogs {
		catalog.storage.take_isolation_error() or {
			conn.clear_isolation_errors()
			return err
		}
	}
}

// clear_isolation_errors takes the error of each catalog that has one, after
// take_isolation_error found the first error. They are not used.
fn (mut conn Connection) clear_isolation_errors() {
	for _, mut catalog in conn.catalogs {
		catalog.storage.take_isolation_error() or {}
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
	// A read connection in a different read or write connection only counted
	// itself (see open_read_connection).
	if conn.storage.file_locks > 1 {
		conn.storage.file_locks--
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
pub fn (mut conn Connection) prepare(sql_stmt string) !PreparedStmt {
	mut prepared := conn.parse(sql_stmt) or {
		return move_error(err)
	}
	prepared.resolve_names() or { return move_error(err) }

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
		// A local, because -autofree does not always free a map literal that
		// is an argument (as_table_elements leaked it).
		conn.describe_parameters(&parsed.stmt, no_params) or {
			release_unused_ast_boxes(parsed.ast_boxes)
			return err
		}
	} else {
		map[string]Type{}
	}

	// The PreparedStmt is a user of the nodes of the statement, until free.
	acquire_ast_boxes(parsed.ast_boxes)

	return PreparedStmt{
		plan_id:            parsed.plan_id
		ast_boxes:          parsed.ast_boxes
		stmt:               parsed.stmt
		explain:            parsed.explain
		writes:             parsed.writes
		dynamic_parameters: parsed.dynamic_parameters
		parameter_types:    parameter_types
		features:           parsed.features.clone()
		character_sets:     parsed.character_sets
		c:                  &conn
		elapsed_parse:      elapsed_parse
	}
}

// parse_cached parses a statement, unless the connection already parsed the
// same text, see StatementCache. The cache does not keep a statement with a
// syntax error. A statement in the cache can be from before a SET NAMES, so
// vsql checks its literals again for a different character set than UTF8 (see
// tokenize_all).
fn (mut conn Connection) parse_cached(sql_stmt string) !ParsedStmt {
	if parsed := conn.statement_cache.find(sql_stmt) {
		if conn.literal_character_set != '' {
			_, _, _ := tokenize_all(sql_stmt, conn.literal_character_set)!
		}

		return parsed
	}

	parsed_sql := parse_sql_boxes(sql_stmt, conn.literal_character_set, true) or {
		e := copy_error(err)
		// vsql frees err after the copy, because V never frees an error
		// (https://github.com/vlang/v/issues/33843).
		drop_error(err)
		return e
	}
	if sql_stmt.len <= statement_cache_max_length {
		conn.plan_cache.next_id++
	}
	parsed := ParsedStmt{
		plan_id:            if sql_stmt.len <= statement_cache_max_length {
			conn.plan_cache.next_id
		} else {
			0
		}
		stmt:               parsed_sql.stmt
		explain:            parsed_sql.explain
		writes:             has_next_value(parsed_sql.tokens)
		dynamic_parameters: count_dynamic_parameters(parsed_sql.tokens)
		features:           parsed_sql.features
		ast_boxes:          parsed_sql.ast_boxes
		character_sets:     parsed_sql.character_sets
	}
	conn.statement_cache.add(sql_stmt, &parsed)

	return parsed
}

// ParsedSQL is a statement that the parser read. It has the statement, if it
// has EXPLAIN, its tokens (without the EXPLAIN) and the features that it uses.
// It also has the nodes of the statement on the heap (see AstBoxes). It is one
// value, because -autofree does not free the values that a function returns
// with other values (https://github.com/vlang/v/issues/33544).
struct ParsedSQL {
	stmt      Stmt
	explain   bool
	tokens    []Token
	features  []string
	ast_boxes &AstBoxes = unsafe { nil }
	// character_sets are the names of the character sets that are not in the
	// INFORMATION_SCHEMA (see Connection.check_character_sets).
	character_sets []CharacterSetName
}

// parse_sql parses a statement. Nothing frees the nodes of the statement on
// the heap (see parse_sql_boxes).
fn parse_sql(sql_stmt string) !ParsedSQL {
	return parse_sql_boxes(sql_stmt, '', false)!
}

// parse_sql_boxes is parse_sql. If keep_boxes is true, it also returns the
// nodes of the statement on the heap (see AstBoxes). literal_character_set is
// the character set of a <character string literal> without an introducer (see
// tokenize_all).
fn parse_sql_boxes(sql_stmt string, literal_character_set string, keep_boxes bool) !ParsedSQL {
	mut tokens, lexical_features, mut character_sets := tokenize_all(sql_stmt,
		literal_character_set)!

	// EXPLAIN is not part of the SQL standard. Thus, the parser does not read
	// it: vsql removes it from the front of the tokens. A statement that has
	// only white space and comments has no tokens, which is a syntax error.
	mut explain := false
	if tokens.len > 0 && tokens[0].is_word(sql_stmt, 'EXPLAIN') {
		explain = true
		// The token is removed in place, because -autofree does not free the
		// old tokens when tokens is replaced.
		tokens.delete(0)
	}

	parsed := parse_statement_boxes(tokens, sql_stmt, sql_stmt, keep_boxes)!
	mut features := parsed.features.clone()
	features << lexical_features
	character_sets << parsed.character_sets
	// EXPLAIN is possible only for a query, searched DELETE or searched
	// UPDATE. EXPLAIN of all other statements is an error when it executes, so
	// vsql does not flag it.
	// "is", because -autofree copies the statement for a match, and does not
	// free the copy.
	if explain {
		if parsed.stmt is QueryExpression {
			features << vsql_explain_query
		} else if parsed.stmt is DeleteStatementSearched {
			features << vsql_explain_delete
		} else if parsed.stmt is UpdateStatementSearched {
			features << vsql_explain_update
		}
	}

	return ParsedSQL{
		stmt:           parsed.stmt
		explain:        explain
		tokens:         tokens
		features:       features
		ast_boxes:      parsed.ast_boxes
		character_sets: character_sets
	}
}

// parse_tokens parses the tokens of text. A syntax error does not say where
// the error is. It does not make the features (see parse_statement), because
// -autofree does not free them when only the statement is returned.
fn parse_tokens(tokens []Token, text string) !Stmt {
	return parse_tokens_boxes(tokens, text, unsafe { nil })
}

// parse_tokens_boxes is parse_tokens. The nodes of the statement on the heap
// go into boxes, if it is not nil. The caller owns boxes.
fn parse_tokens_boxes(tokens []Token, text string, boxes &AstBoxes) !Stmt {
	mut p := Parser{
		tokens:    tokens
		text:      text
		ast_boxes: unsafe { boxes }
	}
	stmt := p.start() or {
		if err is ParseUnhandled {
			return p.syntax_error('')
		}
		return err
	}

	return stmt
}

// parse_statement parses a statement, and also returns the features outside
// of Core SQL that it uses (see flag). text is the text of the tokens. source
// is also the text if a syntax error must say where it is (see
// describe_syntax_error).
fn parse_statement(tokens []Token, text string, source string) !ParsedSQL {
	return parse_statement_boxes(tokens, text, source, false)!
}

// parse_statement_boxes is parse_statement. If keep_boxes is true, it also
// returns the nodes of the statement on the heap (see AstBoxes). Otherwise,
// nothing frees the nodes.
fn parse_statement_boxes(tokens []Token, text string, source string, keep_boxes bool) !ParsedSQL {
	mut p := Parser{
		tokens:    tokens
		text:      text
		ast_boxes: if keep_boxes { unsafe { new_ast_boxes() } } else { unsafe { nil } }
	}
	stmt := p.start() or {
		free_ast_boxes(p.ast_boxes)
		if err is ParseUnhandled {
			return p.syntax_error(source)
		}
		return err
	}
	mut features := p.features.clone()
	// A local, because -autofree does not free a call result on the right of
	// <<.
	more_features := token_features(tokens)
	features << more_features

	return ParsedSQL{
		stmt:           stmt
		features:       features
		ast_boxes:      p.ast_boxes
		character_sets: p.character_sets
	}
}

// query executes a statement, and returns its result set if it has one.
pub fn (mut conn Connection) query(sql_stmt string) !Result {
	mut prepared := conn.parse(sql_stmt)!
	// A local, because -autofree does not free a map literal that is an
	// argument of PreparedStmt.query (it stores a copy of the parameters).

	return prepared.query(no_params)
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

	conn.rollback_now()!
}

fn (mut conn Connection) rollback_now() ! {
	RollbackStatement{}.execute(mut conn, no_params, time.Duration(0))!
	conn.finish_write(true)!
}

// register_func adds a function, unless a function with the same name and
// argument types already exists. Only the arguments choose which function a
// call uses, so the return type is not important (ISO/IEC 9075-2:2023, 11.60,
// <SQL-invoked routine>, Syntax Rules, 20). CHARACTER arguments are CHARACTER
// VARYING, see function_arg_type.
fn (mut conn Connection) register_func(func Func) ! {
	conn.plan_cache.epoch++
	// func and its arrays are never given by value to a function, and the
	// copies are made with loops, not map. If not, -autofree treats func as
	// kept by the connection, and does not free a Func literal argument
	// (https://github.com/vlang/v/issues/35301).
	for i in 0 .. conn.funcs.len {
		other := conn.funcs[i]
		if other.name != func.name || other.arg_types.len != func.arg_types.len {
			continue
		}
		mut same := true
		for j in 0 .. func.arg_types.len {
			if function_arg_type(other.arg_types[j]) != function_arg_type(func.arg_types[j]) {
				same = false
				break
			}
		}
		if same {
			mut types := []string{cap: func.arg_types.len}
			for j in 0 .. func.arg_types.len {
				types << func.arg_types[j].str()
			}
			types_text := types.join(', ')
			return sqlstate_42723('${func.name}(${types_text})')
		}
	}

	// The connection gets its own copy, because the caller can use the same
	// arrays for more than one function (and keeps them).
	mut arg_types := []Type{cap: func.arg_types.len}
	for j in 0 .. func.arg_types.len {
		arg_types << func.arg_types[j]
	}
	mut features := []string{cap: func.features.len}
	for j in 0 .. func.features.len {
		features << func.features[j].clone()
	}
	mut arg_names := []string{cap: func.arg_types.len}
	if func.arg_names.len == 0 && !func.called_on_null_input {
		name := func.name
		if names := builtin_arg_names(name) {
			for j in 0 .. func.arg_types.len {
				arg_names << names[j].clone()
			}
		}
	} else {
		for j in 0 .. func.arg_names.len {
			arg_names << func.arg_names[j].clone()
		}
	}
	conn.funcs << &Func{
		name:                 func.name.clone()
		arg_types:            arg_types
		is_agg:               func.is_agg
		func:                 func.func
		return_type:          func.return_type
		called_on_null_input: func.called_on_null_input
		is_deterministic:     func.is_deterministic
		features:             features
		arg_names:            arg_names
		is_variadic:          func.is_variadic
	}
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

// no_function is the function of a call that uses an SQL function (see
// find_function_in).
const no_function = Func{}

// find_function_in finds the function that a call with a name and arguments
// uses. A name without a schema (schema_name is empty) finds a standard
// function first. Then it finds a function of the current schema, and then a
// routine of the VSQL schema. Thus, the SQL-path is the current schema and
// then VSQL, and VSQL is always the last schema of the SQL-path.
//
// vsql uses only the first schema of the path that has a function with that
// name and arguments. A name with a schema finds only the functions of that
// schema. When it finds an SQL function, it returns no_function, the SQL
// function and true.
//
// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, Syntax Rules, 9.c and 9.e
//
// The function is a borrow of a function of the connection (see Func.free_heap).
fn (mut conn Connection) find_function_in(schema_name string, func_name string, arg_types []Type) !(&Func, SqlFunction, bool) {
	if schema_name == '' {
		if f := conn.best_function(func_name, arg_types, false) {
			return f, SqlFunction{}, false
		}
	}
	if schema_name != vsql_schema_name {
		function, found := conn.find_sql_function_call(schema_name, func_name, arg_types)!
		if found {
			return &no_function, function, true
		}
	}
	if schema_name in ['', vsql_schema_name] {
		if f := conn.best_function(func_name, arg_types, true) {
			return f, SqlFunction{}, false
		}
	}

	name := if schema_name == '' { func_name } else { '${schema_name}.${func_name}' }
	return sqlstate_42883('function does not exist: ${name}(${types_str(arg_types, ', ')})')
}

// best_function is the function (a routine of the VSQL schema if vsql_routine
// is true, or not if it is false) that is the best match for the arguments, if
// there is one.
fn (conn Connection) best_function(func_name string, arg_types []Type, vsql_routine bool) ?&Func {
	// An exact match of the argument types always wins. If there is none, vsql
	// can implicitly cast a numeric argument to a parameter with a wider
	// numeric type. The standard defines the numeric functions for all
	// <numeric value expression>s (6.30). Thus, ABS(-3) or LN(10) can use the
	// NUMERIC or DOUBLE PRECISION version. If more than one function matches,
	// the function with the lowest cost wins. Thus, vsql uses NUMERIC, not
	// DOUBLE PRECISION, for an exact numeric.
	mut best := ?&Func(none)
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

		cost := function_cost(f, arg_types) or { continue }
		if cost == 0 {
			return f
		}

		if best_cost < 0 || cost < best_cost {
			best = f
			best_cost = cost
		}
	}

	return best
}

// function_cost is the cost of the implicit casts of the arguments to the
// parameters of the function (see implicit_cast_cost). It is 0 when no
// argument needs a cast, and none when an argument cannot be cast.
fn function_cost(f Func, arg_types []Type) ?int {
	if arg_types.len != f.arg_types.len {
		return none
	}

	mut cost := 0
	for i, t in arg_types {
		// All CHARACTER types are CHARACTER VARYING, and BINARY types are
		// BINARY VARYING, for the argument and the parameter (so that a call
		// can use a function with a CHARACTER parameter). vsql compares only
		// the SQLType, so that the precision, scale and nullability are not
		// part of the comparison.
		c := implicit_cast_cost(function_arg_type(t), function_arg_type(f.arg_types[i]))?

		// vsql does not (yet) implicitly cast the arguments of aggregate
		// functions, but it does for the binary set functions (see
		// register_builtin_funcs).
		if c > 0 && f.is_agg && f.name !in binary_set_functions {
			return none
		}

		cost += c
	}

	return cost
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
	// Locals, because -autofree does not free a call result that is an argument
	// or part of an expression.
	date := local_now(ctx.conn).strftime('%Y-%m-%d ')
	time_text := time_value(ctx.conn, 6, true)
	text := date + time_text
	return new_timestamp_value(text)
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
	p := parse_prototype(prototype)!
	function_name := new_function_identifier(p.name)!
	// register_func keeps a copy. The Func is a local, so
	// -autofree frees it. A Func that is an argument is never freed
	// (https://github.com/vlang/v/issues/33491).
	func_def := Func{
		name:                 function_name.entity_name.clone()
		arg_types:            p.arg_types.clone()
		func:                 func
		return_type:          p.return_type
		called_on_null_input: true
		features:             features.clone()
		arg_names:            if p.arg_names.any(it != '') {
			p.arg_names.clone()
		} else {
			[]string{}
		}
	}
	conn.register_func(func_def)!
}

// Prototype is a function prototype, "name(type, ...) type" (see
// parse_prototype). Each parameter can have a name before its type. The name
// of a parameter is upper case, and it is empty when there is no name.
struct Prototype {
mut:
	name        string
	arg_names   []string
	arg_types   []Type
	return_type Type
}

// parse_prototype reads a function prototype. The types of the PostgreSQL
// functions do not have a size, so they do not have parentheses.
//
// With -autofree, V does not free a value that a function returns with other
// values, or the temporary value of a chain of calls. Thus, each value has
// its own local here.
fn parse_prototype(prototype string) !Prototype {
	open_paren := prototype.index_u8(`(`)
	close_paren := prototype.index_u8(`)`)
	if open_paren < 1 || close_paren < open_paren {
		return sqlstate_42601('invalid function prototype: ${prototype}')
	}
	return_name := prototype[close_paren + 1..].trim_space()
	if return_name == '' {
		return sqlstate_42601('invalid function prototype: ${prototype}')
	}
	name := prototype[..open_paren].trim_space()
	return_type := prototype_type(return_name)!
	mut p := Prototype{
		name:        name
		return_type: return_type
	}
	// A local, because -autofree does not free a substring that is the receiver
	// of a call.
	params_text := prototype[open_paren + 1..close_paren]
	params := params_text.split(',')
	for arg in params {
		param := arg.trim_space()
		if param == '' {
			continue
		}
		if param.contains(' ') {
			param_name := param.all_before(' ')
			type_name := param.all_after(' ')
			p.arg_names << param_name.to_upper()
			p.arg_types << prototype_type(type_name)!
		} else {
			p.arg_names << ''
			p.arg_types << prototype_type(param)!
		}
	}

	return p
}

// prototype_type is a type in a function prototype, such as "integer".
fn prototype_type(name string) !Type {
	trimmed := name.trim_space()
	upper := trimmed.to_upper()
	typ := type_from_name(upper, 0, 0)!

	return typ
}

// create_virtual_table registers a function that gives data at runtime to a
// virtual table. create_table is a CREATE VIRTUAL TABLE, which has only the
// name and type of each column, such as
// "CREATE VIRTUAL TABLE produce (name VARCHAR(50), price NUMERIC(5, 2))".
pub fn (mut conn Connection) create_virtual_table(create_table string, data VirtualTableProviderFn) ! {
	conn.plan_cache.epoch++
	conn.create_flagged_virtual_table(create_table, data, [])!
}

// create_flagged_virtual_table is create_virtual_table for a table that the
// SQL Flagger flags with features when a statement reads it, such as the
// PostgreSQL system catalog (see pg.v).
// The table keeps copies, because vsql frees the parsed statement.
fn (mut conn Connection) create_flagged_virtual_table(create_table string, data VirtualTableProviderFn, features []string) ! {
	// vsql keeps the table until the connection closes.
	parsed := parse_virtual_table(create_table)!
	defer {
		free_ast_boxes(parsed.ast_boxes)
	}
	stmt := parsed.stmt as TableDefinition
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
		create_table_stmt: virtual_table_copy(stmt, table_name)
		data:              data
		features:          features
	}
}

// virtual_table_copy is a copy of stmt with table_name. The struct update is of
// a copy of stmt. -autofree frees the fields of a struct update of a parameter,
// but these fields belong to the caller.
fn virtual_table_copy(stmt TableDefinition, table_name Identifier) TableDefinition {
	copy := stmt
	def := TableDefinition{
		...copy
		table_name: table_name
	}

	return def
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
	// A local, because -autofree does not free a call result that a loop or an
	// index reads.
	all_indexes := conn.storage.all_indexes()!
	for _, index in all_indexes {
		if index.name.schema_name == schema {
			indexes << index
		}
	}
	indexes.sort_with_compare(compare_sort_keys)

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

// identity_position is the next value of the identity column of a table, and
// true if a new table has a different next value. A sequence at its limit
// (without CYCLE) has no next value, so it is its last value.
fn (mut conn CatalogConnection) identity_position(table Table) !(i64, bool) {
	sequence := conn.identity_sequence(table)!
	// An if-unwrap, because -autofree does not free a local that an or-block
	// returns.
	mut next_value := sequence.current_value
	if next_sequence := sequence.next() {
		next_value = next_sequence.current_value
	} else {
		drop_error(err)
	}
	return next_value, !sequence.unused || next_value != sequence.start_value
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
	if catalog.storage.is_view(id)! {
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
	// files, a file always uses the page size it was created with. The default
	// is 16384 (16 KiB). Before v1.11, the default was 4096 (4 KiB).
	//
	// A larger page has more keys, so the B-tree has fewer levels and a search
	// reads fewer pages. A scan also reads fewer pages. On a disk that must
	// seek, a read of 16 KiB takes approximately the same time as a read of 4
	// KiB.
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
	// is 500 (8 MiB with the default page_size). 0 does not keep any. vsql
	// keeps the pages for the next statement, unless another connection changed
	// the file in between.
	//
	// A file from before v1.11 can have pages of 4 KiB. Then 500 pages are only
	// 2 MiB, and a cache_size of 2000 keeps 8 MiB.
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
	// files are the only files and directories that the file functions (such
	// as READ_FILE and WRITE_FILE) can use, and the absolute path of each in
	// SQL (see FileAlias). There are none by default, so the file functions
	// cannot use any file. The "vsql" command sets them with -fs-read-only,
	// -fs-write-only and -fs-read-write (see parse_file_alias).
	files []FileAlias
	// disabled_optimizations are the query optimizations that are off when
	// the connection opens, such as 'Q301-01, Q401'. It is the same as SET
	// OPTIMIZATIONS DISABLE with that value. Use it to stop vsql from using an
	// optimization that has a bug until a new version fixes it. See the "Query
	// Optimizations" page of the docs. It is empty by default, so all of them
	// are on.
	disabled_optimizations string
}

// default_connection_options returns the sensible defaults that open() uses,
// and the correct base for your own options. See ConnectionOptions.
pub fn default_connection_options() ConnectionOptions {
	return ConnectionOptions{
		page_size:            16384
		mutex:                sync.new_rwmutex()
		create_index_timeout: 60 * time.second
		cache_size:           500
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
		conn.free_warnings(0, conn.warnings.len)
		conn.shorten_warnings(0)
	} $else {
		conn.warnings = []IError{}
	}
	conn.more_conditions = false
}

// clear_collected_columns empties collected_columns and correlated_columns,
// which live longer than the statement. The function clears them and does not
// replace them. It also frees the lists of correlated columns, because
// -autofree does not free a field that vsql replaces.
@[manualfree]
fn (mut conn Connection) clear_collected_columns() {
	conn.collected_columns.clear()
	$if autofree {
		// free() also frees each name.
		for _, mut sources in conn.correlated_columns {
			unsafe { sources.free() }
		}
	}
	conn.correlated_columns.clear()
}

// The function frees the rows that it replaces.
fn (mut conn Connection) set_last_vacuum(rows [][]Value, analyze bool) {
	mut copy := [][]Value{cap: rows.len}
	for row in rows {
		mut values := []Value{cap: row.len}
		for value in row {
			values << value.clone()
		}
		copy << values
	}
	// The free of a typed array also frees each element.
	$if autofree {
		unsafe {
			if analyze {
				conn.last_vacuum_analyze.free()
			} else {
				conn.last_vacuum.free()
			}
		}
	}
	if analyze {
		conn.last_vacuum_analyze = copy
	} else {
		conn.last_vacuum = copy
	}
}

// set_current_names sets the current catalog and schema (SET CATALOG and SET
// SCHEMA). They live longer than the statement, so the function copies them to
// the heap. With -autofree, it frees the names that it replaces, because
// -autofree does not free a struct field that vsql replaces.
@[manualfree]
fn (mut conn Connection) set_current_names(catalog string, schema string) {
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
		// The map lives longer than the statement. vsql clears the map and does
		// not replace it, because -autofree does not free the old map of a
		// field.
		conn.row_sequence_values.clear()
	}
}

fn (mut conn Connection) add_warning(warning IError) {
	conn.warning_count++
	$if autofree {
		// Each caller gives a new error, so vsql keeps it and does not copy it.
		// V never frees an error (https://github.com/vlang/v/issues/33843).
		conn.push_warning(warning)
	} $else {
		conn.warnings << copy_error(warning)
		if conn.warnings.len > conn.condition_area_limit {
			conn.warnings = conn.warnings[conn.warnings.len - conn.condition_area_limit..].clone()
			conn.more_conditions = true
		}
	}
}

// save_warnings saves the warnings, and restore_warnings puts them back. With
// -autofree, save_warnings saves them as bytes.
// Then restore_warnings frees the warnings that vsql added, and moves the saved
// warnings back. Thus, vsql cannot free a saved condition while it is saved.
fn (mut conn Connection) save_warnings() SavedWarnings {
	$if autofree {
		if conn.warnings.len == 0 {
			return SavedWarnings{}
		}
		size := conn.warnings.len * int(sizeof(IError))
		data := unsafe { C.malloc(size) }
		unsafe { C.memcpy(data, conn.warnings.data, size) }
		saved := SavedWarnings{
			data: data
			len:  conn.warnings.len
		}
		conn.shorten_warnings(0)
		return saved
	} $else {
		saved := SavedWarnings{
			list: conn.warnings
		}
		conn.warnings = []IError{}
		return saved
	}
}

@[manualfree]
fn (mut conn Connection) restore_warnings(saved SavedWarnings) {
	$if autofree {
		conn.free_warnings(0, conn.warnings.len)
		conn.shorten_warnings(0)
		if saved.len == 0 {
			return
		}
		unsafe {
			conn.warnings.flags |= .noslices
			conn.warnings.push_many(saved.data, saved.len)
			C.free(saved.data)
		}
	} $else {
		conn.warnings = saved.list
	}
}

// SavedWarnings are the warnings of a connection. vsql uses them to remove the
// warnings that it adds while it compiles a statement (see save_warnings).
struct SavedWarnings {
	data voidptr
	len  int
	list []IError
}

// lateral_row is the row of the tables before a JSON_TABLE in FROM (see
// lateral_rows).
fn (conn &Connection) lateral_row() Row {
	mut row := Row{}
	for i in 0 .. conn.lateral_rows.len {
		row.merge_data(conn.lateral_rows[i].data)
	}

	return row
}

// flag adds a feature that a statement uses to flagged_features.
//
// It has one feature, and not variadic arguments, because -autofree does not
// free the array of variadic arguments (see flag_all).
fn (mut conn Connection) flag(feature string) {
	if conn.flagging {
		// A copy, because resolved_features frees them (see
		// free_string_list).
		conn.flagged_features << feature.clone()
	}
}

// flag_all flags each of the features, see flag.
fn (mut conn Connection) flag_all(features []string) {
	if conn.flagging {
		// One at a time, because -autofree does not free an array on the
		// right of <<.
		for i in 0 .. features.len {
			conn.flagged_features << features[i].clone()
		}
	}
}
