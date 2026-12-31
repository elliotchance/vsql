module libvsql

import sync
import vsql

// ISO/IEC 9075-3:2003, 4.4.1, Handles
//
// A handle is an integer that identifies an allocated SQL-environment,
// SQL-connection, SQL-statement or CLI descriptor area. A handle must be unique
// among the allocated resources, and must fit in an SQLINTEGER. Thus, vsql does
// not use a freed handle again until the handles wrap around (back to 1), and
// it skips a handle that is still allocated. The scope of a handle is
// implementation-defined: any thread of the process can use it. Memory is not
// limited (the V GC panics if it has no more memory), so there is no memory
// allocation error.

const sql_handle_env = i16(1)
const sql_handle_dbc = i16(2)
const sql_handle_stmt = i16(3)
const sql_handle_desc = i16(4)
const sql_null_handle = 0

// The allocated resources. These maps also keep the resources reachable for
// the GC, since the C program only has their handles.
__global cli_envs = map[i64]&Env{}
__global cli_dbcs = map[i64]&Dbc{}
__global cli_stmts = map[i64]&Stmt{}
__global cli_last_handle = i64(0)

// An allocated SQL-environment.
struct Env {
mut:
	diag Diagnostics
	// null_termination is the NULL TERMINATION attribute (see 4.4.2, "Null
	// terminated strings").
	null_termination bool = true
	// data_source is the next data source for DataSources.
	data_source int
	// current_connection is the handle of the current SQL-connection, or 0 if
	// there is no current SQL-connection (see 5.3, "Implicit set connection").
	current_connection i64
	// start_tran is the characteristics of the SQL-transaction that StartTran
	// started for the SQL-environment while none of its SQL-connections was
	// active. It is '' if there is no such SQL-transaction. The SQL-transaction
	// starts in the first connection that executes a statement (see 6.61,
	// "StartTran").
	start_tran string
	// A routine locks mutex while it runs with a handle of this
	// SQL-environment (see threads.v).
	mutex &sync.Mutex = sync.new_mutex()
	// running_type and running_handle are the handle of the routine that holds
	// mutex, or 0 when no routine holds it. Cancel uses them to find a routine
	// that runs on a statement (see cancel_running).
	running_type   i16
	running_handle i64
}

// An allocated SQL-connection. conn is the established SQL-connection, if any.
struct Dbc {
	handle i64
mut:
	diag Diagnostics
	env  i64
	conn ?&vsql.Connection
	// owns_env is true if VSQLConnect allocated env. Thus, FreeHandle also frees
	// it.
	owns_env bool
	// is_default is true when the connection was made to the 'DEFAULT' server.
	is_default bool
	// server_name is the ServerName of the last Connect, or 'DEFAULT'.
	server_name string
	// savepoint_name is the SAVEPOINT NAME attribute.
	savepoint_name string
	// autocommit is the AUTOCOMMIT attribute. autocommit_transaction is true if
	// a statement started the active SQL-transaction while AUTOCOMMIT was on
	// (see autocommit.v).
	autocommit             bool
	autocommit_transaction bool
	// options are the options that SQLConnect opens the connection with (see
	// connection_options.v).
	options vsql.ConnectionOptions = vsql.default_connection_options()
	// rolled_back is the exception condition (in class 40, transaction
	// rollback) that rolled back the SQL-transaction of the connection. It
	// stays until EndTran ends the SQL-transaction or a different
	// SQL-transaction starts. Thus, a commit fails, and does not report success
	// when it committed nothing (see EndTran).
	rolled_back ?CLIError
	// enabled_extensions are the extensions that ran on the connection. They
	// stop when it closes (see disable_extensions).
	enabled_extensions []&EnabledExtension
}

// An allocated SQL-statement.
struct Stmt {
	handle i64
mut:
	diag Diagnostics
	dbc  i64
	// executed is true after a statement executed, also if it did not return
	// a cursor.
	executed bool
	// is_call is true if the executed statement is a CALL (see GetParamData).
	is_call bool
	// output has the output parameters of the CALL (see CallOutput).
	output ?CallOutput
	// row_count is the number of rows that the executed statement changed (see
	// RowCount).
	row_count int
	// cursor is the open cursor, if any, and rows are its rows. The cursor is
	// positioned on the rowset of rowset_len rows from rowset_start, which is
	// -1 before the first row, and rows.len after the last row.
	cursor       ?vsql.Result
	rows         []vsql.Row
	rowset_start int = -1
	rowset_len   int
	// fetched is true after Fetch or FetchScroll put the cursor on a rowset
	// (which is empty after the last row).
	fetched bool
	// fetched_column is the fetched column number. It is negative while
	// GetData gets a character or binary string value in pieces.
	// fetched_length is the number of octets of fetched_value that GetData
	// returned before. GetParamData uses them the same way for a parameter
	// number (a CALL does not have a cursor). fetched_type is its C type (CHARACTER VARYING or BINARY
	// VARYING).
	fetched_column int
	fetched_length int
	fetched_value  string
	fetched_type   vsql.SQLType
	// cursor_name is the name of the cursor, or empty if it does not have a
	// name yet (see get_cursor_name). is_query is true if the executed
	// statement opened a cursor (that cursor is possibly closed now).
	// has_cursor is true from when the cursor first opens until destroy_cursor
	// destroys it. A closed cursor is still a cursor of the statement.
	cursor_name string
	is_query    bool
	has_cursor  bool
	// dynamic_cursor is the name of the cursor of the connection (see
	// PreparedStmt.open_cursor), from when the cursor of a query opens until
	// destroy_cursor destroys it. Thus, a positioned DELETE or UPDATE of a
	// different statement can change its current row. A closed cursor is still
	// declared. Thus, a positioned DELETE or UPDATE of it is an invalid cursor
	// state, and not an invalid cursor name.
	dynamic_cursor string
	// prepared is the statement that Prepare prepared, if any.
	// prepared_function and prepared_function_code are the DYNAMIC_FUNCTION
	// and DYNAMIC_FUNCTION_CODE that identify it.
	prepared               ?&vsql.PreparedStmt
	prepared_function      string
	prepared_function_code int
	// These fields are set while a statement waits for the values of its
	// deferred parameters (see ParamData and PutData):
	//
	// - deferred_parameters are the numbers of the parameters that are still
	//   deferred. The first number is the deferred parameter number.
	// - deferred_params are the values of the other parameters.
	// - deferred_stmt is the statement.
	// - deferred_data_pointer is true after ParamData returned the
	//   DATA_POINTER of the deferred parameter.
	// - deferred_value is the value that PutData gave until now.
	deferred_parameters   []int
	deferred_params       map[string]vsql.Value
	deferred_stmt         ?&vsql.PreparedStmt
	deferred_data_pointer bool
	deferred_value        ?vsql.Value
	// ard and apd are the current ARD and APD. They are the automatically
	// allocated auto_ard and auto_apd, but the application can set them to a
	// descriptor that it allocated.
	ard      i64
	apd      i64
	ird      i64
	ipd      i64
	auto_ard i64
	auto_apd i64
	// The statement attributes, see Table 17, "Codes used for statement
	// attributes", and their initial values (ISO/IEC 9075-3:2003, 4.4.6,
	// Statement attributes). CURSOR HOLDABLE is HOLDABLE because the CURSOR
	// COMMIT BEHAVIOR of GetInfo is PRESERVE.
	cursor_scrollable   i64 = sql_nonscrollable
	cursor_sensitivity  i64 = sql_asensitive
	cursor_holdable     i64 = sql_holdable
	metadata_id         i64 = sql_false
	nest_descriptor     i64 = sql_false
	current_of_position i64 = 1
}

// new_stmt allocates an SQL-statement for a connection, with its automatically
// allocated descriptors (see 6.3, "AllocHandle", General Rule 3.c.x).
fn new_stmt(dbc i64) i64 {
	h := new_handle()
	ard := new_desc(dbc, .ard, h)
	apd := new_desc(dbc, .apd, h)
	cli_stmts[h] = &Stmt{
		handle:   h
		dbc:      dbc
		ard:      ard
		apd:      apd
		ird:      new_desc(dbc, .ird, h)
		ipd:      new_desc(dbc, .ipd, h)
		auto_ard: ard
		auto_apd: apd
	}

	return h
}

// free_stmt frees an SQL-statement and its automatically allocated
// descriptors.
fn free_stmt(h i64) {
	stmt := cli_stmts[h] or { return }
	for dh in [stmt.auto_ard, stmt.auto_apd, stmt.ird, stmt.ipd] {
		cli_descs.delete(dh)
	}
	cli_stmts.delete(h)
}

fn new_handle() i64 {
	for {
		cli_last_handle = if cli_last_handle == max_i32 { 1 } else { cli_last_handle + 1 }
		if cli_last_handle !in cli_envs && cli_last_handle !in cli_dbcs && cli_last_handle !in cli_stmts
			&& cli_last_handle !in cli_descs {
			break
		}
	}
	return cli_last_handle
}

// close_cursor closes the cursor of a statement (if it is open). It also
// closes the cursor of the connection, but that cursor stays declared until
// destroy_cursor destroys it.
//
// ISO/IEC 9075-2:2023, 15.6, Effect of a positioned delete, General Rules, 6
// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 6
fn (mut stmt Stmt) close_cursor() {
	if stmt.dynamic_cursor != '' {
		if mut conn := stmt_connection(stmt) {
			conn.close_cursor(stmt.dynamic_cursor)
		}
	}
	stmt.cursor = none
	stmt.rows = []
	stmt.rowset_start = -1
	stmt.rowset_len = 0
	stmt.fetched = false
	stmt.fetched_column = 0
}

// destroy_cursor closes the cursor of a statement (if it is open), and then
// the cursor does not exist. It also destroys all prepared statements that
// refer to the cursor. If not, they would use the cursor that has the name
// later.
//
// ISO/IEC 9075-3:2003, 6.19, ExecDirect, General Rules, 10
// ISO/IEC 9075-3:2003, 6.50, Prepare, General Rules, 10
fn (mut stmt Stmt) destroy_cursor() {
	stmt.close_cursor()
	stmt.remove_dynamic_cursor()
	if !stmt.has_cursor {
		return
	}
	stmt.has_cursor = false

	name := normalize_cursor_name(stmt.cursor_name)
	for _, mut other in cli_stmts {
		if other.dbc == stmt.dbc {
			if prepared := other.prepared {
				if prepared.positioned_cursor() == name {
					other.prepared = none
				}
			}
		}
	}
}

// remove_dynamic_cursor removes the cursor of the connection (see
// dynamic_cursor), so that it does not exist after this.
fn (mut stmt Stmt) remove_dynamic_cursor() {
	if stmt.dynamic_cursor != '' {
		if mut conn := stmt_connection(stmt) {
			conn.remove_cursor(stmt.dynamic_cursor)
		}
		stmt.dynamic_cursor = ''
	}
}

// check_positioned_cursor raises an exception condition if name is not the
// name of a cursor of a different statement of the connection: invalid cursor
// name. A closed cursor still has a name.
//
// ISO/IEC 9075-3:2003, 6.19, ExecDirect, General Rules, 6
// ISO/IEC 9075-3:2003, 6.50, Prepare, General Rules, 6
fn (stmt &Stmt) check_positioned_cursor(name string) ! {
	for h, other in cli_stmts {
		if h != stmt.handle && other.dbc == stmt.dbc && other.has_cursor
			&& normalize_cursor_name(other.cursor_name) == name {
			return
		}
	}

	return cli_error('34000', 'invalid cursor name')
}

// open_cursor opens a cursor on the result of a query, positioned before the
// first row. The rows are copied, so the cursor is insensitive (ISO/IEC
// 9075-3:2003, 5.4, Implicit cursor, General Rules, 8.e).
fn (mut stmt Stmt) open_cursor(result vsql.Result) {
	mut r := result
	mut rows := []vsql.Row{}
	for row in r {
		rows << row
	}
	stmt.close_cursor()
	stmt.cursor = result
	stmt.rows = rows
}

// position_cursor puts the cursor of the connection on the row of the rowset
// at the CURRENT OF POSITION (or on no row if that row does not exist). This
// row is the current row of a positioned DELETE or UPDATE (see 4.4.6,
// "Statement attributes").
fn (mut stmt Stmt) position_cursor() {
	if stmt.dynamic_cursor == '' {
		return
	}

	mut row := -1
	if stmt.current_of_position <= stmt.rowset_len {
		row = stmt.rowset_start + int(stmt.current_of_position) - 1
	}

	// If the transaction rolled back, the cursor of the connection is closed.
	// Then a positioned DELETE or UPDATE is an invalid cursor state.
	if mut conn := stmt_connection(stmt) {
		conn.position_cursor(stmt.dynamic_cursor, row) or {}
	}
}

// handle_env is the SQL-environment of a handle, or zero if the handle is not
// allocated.
fn handle_env(handle_type i16, h i64) i64 {
	return match handle_type {
		sql_handle_env { h }
		sql_handle_dbc { (cli_dbcs[h] or { return 0 }).env }
		sql_handle_stmt { (cli_dbcs[(cli_stmts[h] or { return 0 }).dbc] or { return 0 }).env }
		sql_handle_desc { (cli_dbcs[(cli_descs[h] or { return 0 }).dbc] or { return 0 }).env }
		else { 0 }
	}
}

// handle_dbc is the connection of a handle, or 0 (zero) for an
// SQL-environment.
fn handle_dbc(handle_type i16, h i64) i64 {
	if handle_type == sql_handle_stmt {
		stmt := cli_stmts[h] or { return 0 }
		return stmt.dbc
	}
	if handle_type == sql_handle_desc {
		desc := cli_descs[h] or { return 0 }
		return desc.dbc
	}
	return if handle_type == sql_handle_dbc { h } else { 0 }
}

// null_termination is the NULL TERMINATION attribute of an SQL-environment.
fn null_termination(env i64) bool {
	return (cli_envs[env] or { return true }).null_termination
}

fn (stmt &Stmt) null_termination() bool {
	return null_termination((cli_dbcs[stmt.dbc] or { return true }).env)
}

// deferred is the deferred parameter number, or 0 (zero) if there is none.
fn (stmt &Stmt) deferred() int {
	return if stmt.deferred_parameters.len > 0 { stmt.deferred_parameters[0] } else { 0 }
}

// cancel_deferred removes the deferred parameter number and the statement that
// waited for it.
fn (mut stmt Stmt) cancel_deferred() {
	stmt.deferred_parameters = []
	stmt.deferred_params = map[string]vsql.Value{}
	stmt.deferred_stmt = none
	stmt.deferred_data_pointer = false
	stmt.deferred_value = none
}

// check_deferred raises an exception condition if the statement waits for
// the values of its deferred parameters: CLI-specific condition —
// function sequence error (see 5.2, "<CLI routine> invocation", General Rule
// 3.b.i.6).
fn (stmt &Stmt) check_deferred() ! {
	if stmt.deferred() > 0 {
		return cli_error('HY010', 'function sequence error')
	}
}

// get_cursor_name is the name of the cursor of a statement. A statement that
// does not have a name gets a unique name that starts with "SQL_CUR".
fn (mut stmt Stmt) get_cursor_name() string {
	stmt.cursor_name = stmt.name_of_cursor()

	return stmt.cursor_name
}

// name_of_cursor is the name that get_cursor_name returns, but it does not
// give the generated name to a statement that does not have a name. A
// different statement can have a name that is the same identifier as a
// generated name (sql_cur5 or "SQL_CUR5"). Thus, the generated name gets more
// underscores until no statement uses it.
fn (stmt &Stmt) name_of_cursor() string {
	if stmt.cursor_name != '' {
		return stmt.cursor_name
	}

	mut name := 'SQL_CUR${stmt.handle}'
	for stmt.cursor_name_in_use(name) {
		name += '_'
	}

	return name
}
