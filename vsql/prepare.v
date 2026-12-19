// prepare.v has the prepared statements: the parsed statements that you can
// execute again and again (see PreparedStmt).

module vsql

import builtin.closure
import time

// Stmt is one of the statements that vsql can prepare and execute.
type Stmt = AlterSequenceGeneratorStatement
	| AlterTableStatement
	| CharacterSetDefinition
	| CloseStatement
	| CollationDefinition
	| CommitStatement
	| ConnectStatement
	| CreateIndexStatement
	| DeclareCursor
	| DeleteStatementPositioned
	| DeleteStatementSearched
	| DisconnectStatement
	| DropCharacterSetStatement
	| DropCollationStatement
	| DropIndexStatement
	| DropRoutineStatement
	| DropSchemaStatement
	| DropSequenceGeneratorStatement
	| DropTableStatement
	| DropTransliterationStatement
	| DropViewStatement
	| FetchStatement
	| InsertStatement
	| OpenStatement
	| QueryExpression
	| RollbackStatement
	| SchemaDefinition
	| SchemaFunction
	| SequenceGeneratorDefinition
	| SetCatalogStatement
	| SetConnectionStatement
	| SetConstraintsModeStatement
	| SetSchemaStatement
	| SavepointStatement
	| ReleaseSavepointStatement
	| SetNamesStatement
	| SetSessionCollationStatement
	| SetCostsStatement
	| SetOptimizationsStatement
	| SetLocalTimeZoneStatement
	| SetSessionCharacteristicsStatement
	| SetTransactionStatement
	| ShowCreateStatement
	| ShowStorageStatement
	| StartTransactionStatement
	| TransliterationDefinition
	| TableDefinition
	| UpdateStatementPositioned
	| UpdateStatementSearched
	| VacuumStatement
	| ViewDefinition

// A prepared statement is compiled and validated, but not executed. You can
// then execute it with a value for each dynamic parameter ("?") in the
// statement, named by its position: "?1", "?2" and so on. Each execution needs
// all of them.
//
// A prepared statement is not deallocated when an SQL-transaction ends, so you
// can still execute it after a COMMIT or ROLLBACK.
pub struct PreparedStmt {
	// ISO/IEC 9075-2:2023, 17.7, <commit statement>, General Rules, 11
	// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 2.f
	stmt Stmt
	// plan_id is ParsedStmt.plan_id.
	plan_id u64
	// explain is true if EXPLAIN is in front of the statement. EXPLAIN is not
	// a key word of the SQL standard. It is a
	// <direct implementation-defined statement>.
	//
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, Syntax Rules, 2
	explain bool
	// writes is true if a query changes the database, although a query is
	// usually read only. This occurs only when it contains a NEXT VALUE FOR.
	writes bool
	// dynamic_parameters is the number of <dynamic parameter specification>s
	// ("?") in the statement.
	dynamic_parameters int
	// parameter_types are the data types of the dynamic parameters that get
	// their type from the place where the statement uses them (see
	// describe_parameters). When the statement executes, vsql casts the value
	// of each of them to its type.
	parameter_types map[string]Type
	// features are the features outside of Core SQL that the statement uses,
	// see features.
	features []string
	// character_sets are the names of the character sets that are not in the
	// INFORMATION_SCHEMA in the statement (see
	// Connection.check_character_sets).
	character_sets []CharacterSetName
mut:
	c             &Connection
	elapsed_parse time.Duration
	// ast_boxes are the nodes of stmt on the heap. The PreparedStmt is one of
	// their users until free (see AstBoxes).
	ast_boxes &AstBoxes = unsafe { nil }
	// freed is true after free, which can then be called again.
	freed bool
}

// free releases a statement that Connection.prepare returned. With -autofree,
// it frees what the statement owns. After free, you cannot execute the
// statement.
pub fn (mut p PreparedStmt) free() {
	$if autofree {
		if !p.freed {
			p.freed = true
			// owned is a copy that free owns, so -autofree frees each
			// of its fields at the end. A struct is necessary, because
			// V does not free a local copy of a sum type (see
			// PreparedStmtParts).
			owned := PreparedStmtParts{
				stmt:            unsafe { *(&p.stmt) }
				parameter_types: unsafe { *(&p.parameter_types) }
				features:        unsafe { *(&p.features) }
				character_sets:  unsafe { *(&p.character_sets) }
			}
			_ = owned
			release_ast_boxes(p.ast_boxes)
		}
	}
}

// PreparedStmtParts holds what a PreparedStmt owns, so that free can free it.
// With -autofree, V frees a local struct, but not a local copy of a sum type
// such as Stmt.
struct PreparedStmtParts {
	stmt            Stmt
	parameter_types map[string]Type
	features        []string
	character_sets  []CharacterSetName
}

// query executes the prepared statement, with a value in params for each
// dynamic parameter (see dynamic_parameter_count).
pub fn (mut p PreparedStmt) query(params map[string]Value) !Result {
	mut c := p.c
	// You can cancel the outermost statement (see Connection.cancel) until it
	// ends. A statement that a different statement runs is part of it.
	mut cancel_state := c.cancel_state
	outermost := cancel_state.compare_and_swap(statement_idle, statement_running)
	defer {
		if outermost {
			cancel_state.store(statement_idle)
		}
	}
	if outermost {
		c.shown_explain = unsafe { c.last_explain }
		c.last_explain = none
		// A statement that failed can leave a step that it ran.
		c.step = &c.idle_step
	}
	started_clock := outermost && c.start_statement_clock()
	defer {
		if outermost {
			free_explain_error(c.shown_explain)
			c.shown_explain = none
			c.free_explain_plans()
		}
	}

	// The statement replaces the diagnostics area when it finishes (see
	// begin_diagnostics).
	c.begin_diagnostics()
	c.set_command_function(p)
	mut result := p.query_frame(params) or {
		c.end_diagnostics(0, err)
		if outermost {
			c.set_explain_error(err)
		}
		c.end_statement_clock(started_clock)
		return err
	}
	c.end_diagnostics(result.row_count(), none)

	result.set_waits(c.end_statement_clock(started_clock))
	return result
}

// FrameParamsBox and SubqueryResultsBox hold a map of the connection that vsql
// replaces, so that -autofree frees it. V does not free the old value of a
// field that vsql assigns (and not a local copy of the map).
struct FrameParamsBox {
	params map[string]Value
}

struct SubqueryResultsBox {
	results map[voidptr]SubqueryResult
}

// set_frame_params replaces the parameters of the frame (see run_frame).
fn (mut conn Connection) set_frame_params(params map[string]Value) {
	$if autofree {
		old := FrameParamsBox{unsafe { *(&conn.frame_params) }}
		_ = old
	}
	conn.frame_params = params
}

// clear_subquery_results forgets the results of the subqueries of the
// previous statement.
fn (mut conn Connection) clear_subquery_results() {
	$if autofree {
		old := SubqueryResultsBox{unsafe { *(&conn.subquery_results) }}
		_ = old
	}
	conn.subquery_results = map[voidptr]SubqueryResult{}
}

// query_frame runs the statement in a frame of the lifetime when it can (see
// run_frame).
fn (mut p PreparedStmt) query_frame(params map[string]Value) !Result {
	mut c := p.c
	c.frame_stmt = unsafe { p }
	c.set_frame_params(params)
	ran := c.run_frame()
	c.frame_stmt = unsafe { nil }
	if !ran {
		return p.query_statement(params)
	}

	// A copy, because the frame keeps its error. V copies the error for the
	// return.
	if err := c.frame_err {
		c.frame_err = none
		defer {
			drop_error(err)
		}
		return err
	}

	// The result moves out of the connection. A return of the field would be
	// a copy, and the next statement would replace the result without a free.
	mut result := Result{}
	unsafe {
		C.memcpy(&result, &c.frame_result, sizeof(Result))
		C.memset(&c.frame_result, 0, sizeof(Result))
	}
	return result
}

// run_frame runs frame_work in a frame of the lifetime, so vsql releases the
// closures that it makes when it ends. It is false if frame_work did not run.
// The caller must then do the work itself. A statement that a different
// statement runs keeps its closures.
fn (mut c Connection) run_frame() bool {
	if c.frame_active || isnil(c.frame_work) {
		return false
	}

	c.frame_active = true
	c.frame_ran = false
	c.frame_err = none

	// The first time that a query runs, its frame is in the lifetime of the
	// plan cache, so that vsql can keep its plan (see PlanCache).
	c.start_plan_frame(c.frame_stmt, c.frame_params)
	if c.plan_cache.building {
		c.plan_cache.lifetime.frame(c.frame_work) or {
			// The frame also fails when a statement of a different connection
			// runs this one (such as SET COSTS TO CALIBRATED). Then the kept
			// plans stay.
			if !c.frame_ran && is_different_thread(err) {
				c.reset_plan_cache()
			}
		}
		c.frame_active = false
		c.end_plan_frame(c.frame_ran)
		if c.frame_ran {
			return true
		}
		c.frame_active = true
	}

	c.lifetime.frame(c.frame_work) or {
		// A lifetime belongs to the thread that made it. Thus, a connection
		// that a different thread uses needs a new lifetime.
		if !c.frame_ran && is_different_thread(err) {
			c.lifetime = closure.Lifetime{}
			c.lifetime.frame(c.frame_work) or {}
		}
	}
	c.frame_active = false
	c.plan_cache.clear_key()
	if c.frame_ran {
		c.lifetime.reclaim_all() or {}
		c.free_subquery_plans()
	}

	return c.frame_ran
}

// is_different_thread is true if err is the error of a closure.Lifetime that
// belongs to a different thread.
fn is_different_thread(err IError) bool {
	// A local, because -autofree does not free a call result that is only the
	// receiver of a call.
	message := err.msg()
	return message.contains('different thread')
}

fn (mut p PreparedStmt) query_statement(params map[string]Value) !Result {
	// A statement outside of a transaction is its own transaction, which ends
	// with the statement.
	defer {
		if !p.c.in_transaction() {
			p.c.end_transaction(true)
		}
	}

	result := p.query_internal(params) or { return p.fail(err) }

	// If vsql cannot end an isolation block, the statement also fails, see
	// Storage.end_isolation.
	p.c.take_isolation_error() or { return p.fail(err) }

	p.c.finish_write(true) or {
		p.c.unlock_transactions()
		return p.fail(err)
	}
	p.c.unlock_transactions()

	return result
}

// dynamic_parameter_count is the number of dynamic parameters ("?") in the
// statement. Their values are the params "?1", "?2" and so on.
pub fn (p PreparedStmt) dynamic_parameter_count() int {
	return p.dynamic_parameters
}

// dynamic_parameter_type is the data type of the dynamic parameter at a
// position (the first is 1). The place where the statement uses it sets its
// type, such as the type of the column in "x = ?". vsql casts the value that it
// is given to that type. It is none if the type is not known until it has a
// value, which is the type of that value.
pub fn (p PreparedStmt) dynamic_parameter_type(position int) ?Type {
	return p.parameter_types['?${position}'] or { return none }
}

// with_parameters returns a copy of the parameters. It casts each dynamic
// parameter to its type (see parameter_types).
//
// - If vsql cannot cast the type of a value to that type, the error is
//   restricted data type attribute violation.
// - If vsql cannot cast the value only, the error is the error of the CAST.
// - A REAL or DOUBLE PRECISION that is infinity or NaN is out of range (see
//   check_finite).
//
// ISO/IEC 9075-2:2023, 20.11, <input using clause>, General Rules, 6.a, 6.c.ii, 6.c.ii.2.A and 6.c.ii.2.B
fn (mut p PreparedStmt) with_parameters(params map[string]Value) !map[string]Value {
	for _, v in params {
		check_finite(v)!
	}

	mut all_params := params.clone()

	for name, typ in p.parameter_types {
		if value := all_params[name] {
			all_params[name] = cast_specification(mut p.c, value, typ) or {
				if err is SQLState42846 {
					// V never frees an error
					// (https://github.com/vlang/v/issues/33843).
					drop_error(err)
					return sqlstate_07006(value.typ, typ)
				}
				return err
			}
		}
	}

	return all_params
}

// free_params frees the copy of the parameters that with_parameters returns.
// -autofree does not free a map that a function gets from a call with "!".
// free_map does not free the values (and does not make a new empty map, like
// map.free() does), so free_params frees them.
@[unsafe]
fn free_params(mut params map[string]Value) {
	for _, mut v in params {
		$if autofree {
			unsafe { v.free() }
		}
	}
	unsafe { free_map(&params) }
}

// command_function returns the identifier and code of the statement, from
// Table 39, "SQL-statement codes" in ISO/IEC 9075-2 (the COMMAND_FUNCTION and
// DYNAMIC_FUNCTION of a diagnostics area). A query is a
// <dynamic select statement> ("SELECT CURSOR"). EXPLAIN, DECLARE CURSOR,
// CREATE INDEX, DROP INDEX, VACUUM, SHOW CREATE, SHOW STORAGE, SET COSTS and
// SET OPTIMIZATIONS are not standard statements, so their codes are negative.
pub fn (p PreparedStmt) command_function() (string, int) {
	// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.c to 2.e
	if p.explain {
		return 'EXPLAIN', -1
	}

	return match p.stmt {
		AlterSequenceGeneratorStatement { 'ALTER SEQUENCE', 134 }
		AlterTableStatement { 'ALTER TABLE', 4 }
		CharacterSetDefinition { 'CREATE CHARACTER SET', 8 }
		CloseStatement { 'CLOSE CURSOR', 9 }
		CollationDefinition { 'CREATE COLLATION', 10 }
		CommitStatement { 'COMMIT WORK', 11 }
		ConnectStatement { 'CONNECT', 13 }
		CreateIndexStatement { 'CREATE INDEX', -3 }
		DeclareCursor { 'DECLARE CURSOR', -2 }
		DeleteStatementPositioned { 'DELETE CURSOR', 18 }
		DeleteStatementSearched { 'DELETE WHERE', 19 }
		DisconnectStatement { 'DISCONNECT', 22 }
		DropCharacterSetStatement { 'DROP CHARACTER SET', 25 }
		DropCollationStatement { 'DROP COLLATION', 26 }
		DropIndexStatement { 'DROP INDEX', -4 }
		DropRoutineStatement { 'DROP ROUTINE', 30 }
		DropSchemaStatement { 'DROP SCHEMA', 31 }
		DropSequenceGeneratorStatement { 'DROP SEQUENCE', 135 }
		DropTableStatement { 'DROP TABLE', 32 }
		DropTransliterationStatement { 'DROP TRANSLATION', 33 }
		DropViewStatement { 'DROP VIEW', 36 }
		FetchStatement { 'FETCH', 45 }
		InsertStatement { 'INSERT', 50 }
		OpenStatement { 'OPEN', 53 }
		QueryExpression { 'SELECT CURSOR', 85 }
		RollbackStatement { 'ROLLBACK WORK', 62 }
		SchemaDefinition { 'CREATE SCHEMA', 64 }
		SchemaFunction { 'CREATE ROUTINE', 14 }
		SequenceGeneratorDefinition { 'CREATE SEQUENCE', 133 }
		SetCatalogStatement { 'SET CATALOG', 66 }
		SetConnectionStatement { 'SET CONNECTION', 67 }
		SetConstraintsModeStatement { 'SET CONSTRAINT', 68 }
		SetSchemaStatement { 'SET SCHEMA', 74 }
		SavepointStatement { 'SAVEPOINT', 63 }
		ReleaseSavepointStatement { 'RELEASE SAVEPOINT', 57 }
		SetNamesStatement { 'SET NAMES', 72 }
		SetSessionCollationStatement { 'SET COLLATION', 136 }
		SetCostsStatement { 'SET COSTS', -9 }
		SetOptimizationsStatement { 'SET OPTIMIZATIONS', -8 }
		SetLocalTimeZoneStatement { 'SET TIME ZONE', 71 }
		SetSessionCharacteristicsStatement { 'SET SESSION CHARACTERISTICS', 109 }
		SetTransactionStatement { 'SET TRANSACTION', 75 }
		ShowCreateStatement { 'SHOW CREATE', -6 }
		ShowStorageStatement { 'SHOW STORAGE', -7 }
		StartTransactionStatement { 'START TRANSACTION', 111 }
		TransliterationDefinition { 'CREATE TRANSLATION', 79 }
		TableDefinition { 'CREATE TABLE', 77 }
		UpdateStatementPositioned { 'UPDATE CURSOR', 81 }
		UpdateStatementSearched { 'UPDATE WHERE', 82 }
		VacuumStatement { 'VACUUM', -5 }
		ViewDefinition { 'CREATE VIEW', 84 }
	}
}

// positioned_cursor returns the name of the cursor that a positioned DELETE or
// UPDATE references (as the name of the cursor, not as it was written), or an
// empty string for any other statement.
pub fn (p PreparedStmt) positioned_cursor() string {
	return match p.stmt {
		DeleteStatementPositioned { p.stmt.cursor_name }
		UpdateStatementPositioned { p.stmt.cursor_name }
		else { '' }
	}
}

// rollback_savepoint returns the name of the savepoint of a ROLLBACK TO
// SAVEPOINT, or an empty string for any other statement (and for a ROLLBACK
// without TO SAVEPOINT).
pub fn (p PreparedStmt) rollback_savepoint() string {
	return match p.stmt {
		RollbackStatement { p.stmt.savepoint }
		else { '' }
	}
}

// columns returns the columns of the result of a query (it does not execute
// it), or none for a statement that does not return rows. Like query, params
// must have a value for each parameter, which gives it a data type.
pub fn (mut p PreparedStmt) columns(params map[string]Value) ![]Column {
	stmt := p.stmt
	if stmt is ShowCreateStatement {
		return [show_create_column()]
	}
	if stmt is ShowStorageStatement {
		return show_storage_columns()
	}
	if stmt !is QueryExpression {
		return []Column{}
	}

	p.c.set_statement_timestamp()
	mut all_params := p.with_parameters(params)!
	defer {
		unsafe { free_params(mut all_params) }
	}

	if p.explain {
		return stmt.explain(mut p.c, all_params, p.elapsed_parse)!.columns
	}

	p.c.open_read_connection()!
	defer {
		p.c.release_read_connection()
	}

	mut plan := create_plan(stmt, all_params, mut p.c)!
	// -autofree does not free this plan, so the statement frees it (see
	// Plan.free).
	defer {
		plan.free()
	}

	return plan_columns(plan.operations)
}

// name_resolution_errors are the SQLSTATEs of a catalog, schema, table or
// column that does not exist, or of an ambiguous column reference.
const name_resolution_errors = ['3D000', '3F000', '42P01', '42702', '42703']

// is_name_resolution_error is true for the error of a name that vsql cannot
// resolve.
fn is_name_resolution_error(err IError) bool {
	sqlstate := sqlstate_from_int(err.code())

	return sqlstate in name_resolution_errors
}

// resolve_names raises an error for a table or column that does not exist, but
// that a query, DECLARE CURSOR, INSERT, UPDATE or DELETE uses. Such a statement
// does not conform to the Syntax Rules. resolve_names does not execute the
// statement, and it keeps nothing that it finds. Each execution resolves the
// names again, so the statement is still valid if a table is dropped and
// created again (or it raises the same error, if the table is gone).
//
// Each dynamic parameter is a NULL here, of its type if vsql knows it (see
// ``describe_parameters``), or otherwise CHARACTER VARYING. Any other error
// (such as for a type) can depend on the values of the dynamic parameters, so
// it is left for when the statement executes. vsql checks a schema statement
// (such as CREATE TABLE or DROP TABLE) only when it executes. A positioned
// UPDATE or DELETE also uses a cursor, which may not be open yet.
//
// prepare does this, but not parse.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 6.c
pub fn (mut p PreparedStmt) resolve_names() ! {
	// EXPLAIN is possible only for a query, searched DELETE or searched
	// UPDATE. EXPLAIN of all other statements is a syntax error when it
	// executes. An error for a name that the statement uses must not hide
	// that syntax error.
	if p.explain && p.stmt !is QueryExpression && p.stmt !is DeleteStatementSearched
		&& p.stmt !is UpdateStatementSearched {
		return
	}

	mut params := map[string]Value{}
	for i in 1 .. p.dynamic_parameters + 1 {
		// The whole type is kept, since the type of an interval (its fields)
		// is in its size.
		typ := p.dynamic_parameter_type(i) or { untyped_parameter_type }
		params['?${i}'] = Value{
			typ:     Type{ typ: typ.typ, size: typ.size, scale: typ.scale }
			is_null: true
		}
	}

	mut c := p.c
	c.open_read_connection()!
	// vsql removes the warnings that it adds when it resolves the names.
	warnings := c.save_warnings()
	defer {
		c.release_read_connection()
		c.restore_warnings(warnings)
	}
	// The plans are only checked, so the plans of their subqueries are freed
	// at the end (see own_unframed_subquery_plans).
	plans_mark := c.own_unframed_subquery_plans()
	defer {
		c.free_unframed_subquery_plans(plans_mark)
	}

	resolve_statement_names(p.stmt, params, mut c) or {
		if is_name_resolution_error(err) {
			return err
		}
		// The statement reports the other errors when it runs.
		drop_error(err)
	}
}

// It is manualfree, because -autofree did not free the plans that it makes
// only to find the errors.
@[manualfree]
fn resolve_statement_names(stmt Stmt, params map[string]Value, mut conn Connection) ! {
	match stmt {
		DeclareCursor {
			mut plan := create_query_expression_plan(stmt.query, params, mut conn,
				Correlation{})!
			plan.free()
		}
		DeleteStatementSearched, QueryExpression {
			mut plan := create_plan(stmt, params, mut conn)!
			plan.free()
		}
		InsertStatement {
			resolve_insert_names(stmt, params, mut conn)!
		}
		UpdateStatementPositioned {
			resolve_set_columns(stmt.table_name, stmt.set, mut conn)!
		}
		UpdateStatementSearched {
			resolve_update_names(stmt, params, mut conn)!
		}
		else {}
	}
}

// resolve_insert_names checks the table, columns and query of an INSERT. It is
// separate from resolve_statement_names, so that -autofree frees only its own
// variables.
// It is manualfree because -autofree frees the query (there is no small repro
// yet), and for the same reason as the planner (see planner.v).
fn resolve_insert_names(stmt InsertStatement, params map[string]Value, mut conn Connection) ! {
	table := conn.resolved_table(stmt.table_name)!
	// column_ref, because it does not copy the Column (this function is
	// manualfree).
	for column in stmt.columns {
		table.column_ref(column.sub_entity_name)!
	}
	if query := stmt.query {
		// A local, because -autofree does not free an unused call result (it
		// frees the local plan).
		plan := create_plan(query, params, mut conn)!
		_ = plan
	}
}

// resolve_update_names checks the table and columns of an UPDATE, and compiles
// the value of each <set clause>.
// resolve_update_names is manualfree for the same reason as the planner (see
// planner.v).
fn resolve_update_names(stmt UpdateStatementSearched, params map[string]Value, mut conn Connection) ! {
	table := conn.resolved_table(stmt.table_name)!
	// column_ref, because it does not copy the Column (this function is
	// manualfree).
	for clause in stmt.set {
		table.column_ref(clause.column_name)!
	}
	mut plan := create_plan(stmt, params, mut conn)!

	// The value of each <set clause> is compiled like it is for each row
	// (see UpdateStatementSearched.execute), which might not have any.
	has_correlation := stmt.correlation_name.sub_entity_name != ''
	mut tables := map[string]&Table{}
	mut row_table := &Table(unsafe { nil })
	if has_correlation {
		row_table = &Table{
			name:    stmt.correlation_name
			columns: plan.columns()
		}
		row_table_id := stmt.correlation_name.id()
		tables[row_table_id] = row_table
	}
	// A map does not free the tables that it has pointers to.
	defer {
		if !isnil(row_table) {
			free_compiler_table(row_table)
		}
	}
	mut c := Compiler{
		conn:    conn
		params:  params
		tables:  tables
		context: if has_correlation { Identifier{} } else { table.name }
	}
	for clause in stmt.set {
		if clause.source is ValueExpression {
			// A local, because -autofree does not free the result of a ! call
			// that is a statement.
			compiled := clause.source.compile(mut c)!
			_ = compiled
		}
	}
}

// resolved_table is the table that a statement changes.
fn (mut conn Connection) resolved_table(name Identifier) !Table {
	table_name := conn.resolve_table_identifier(name, false)!

	return conn.catalog_for(table_name).storage.table_named(table_name)
}

// fail ends a statement that failed with err. The caller gives err to fail.
// failure is a copy of err (or a new error), so fail frees err at the end,
// because V never frees an error (https://github.com/vlang/v/issues/33843).
fn (mut p PreparedStmt) fail(err IError) IError {
	// A statement that fails must not change anything. But its transaction
	// continues, unless the exception condition is a transaction rollback.
	//
	// ISO/IEC 9075-2:2023, 4.41.5, SQL-statement atomicity and statement execution contexts
	// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 20.b.i
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 8.b
	// The errors of the cleanup are not used, because err is the error of
	// the statement.
	p.c.take_isolation_error() or {}
	p.c.finish_write(false) or { drop_error(err) }

	// The transaction is not active for a COMMIT that had nothing to commit.
	failure := if p.stmt is CommitStatement && !p.explain && p.c.in_transaction() {
		commit_error(err)
	} else {
		err
	}
	if sqlstate_from_int(failure.code()).starts_with('40') {
		// The exception condition says that vsql rolled back the transaction.
		// If the rollback fails, the error tells the client that the
		// transaction is still active.
		// Locals, and not a return in the "or" block, because there "err"
		// hides the parameter err (https://github.com/vlang/v/issues/35469).
		mut rollback_failed := false
		mut rollback_msg := ''
		mut rollback_code := 0
		p.c.rollback_after_error() or {
			rollback_failed = true
			rollback_msg = err.msg()
			rollback_code = err.code()
			drop_error(err)
		}
		if rollback_failed {
			failure_msg := failure.msg()
			// A local, because -autofree frees an interpolation that is an
			// argument of error_with_code
			// (https://github.com/vlang/v/issues/35468).
			msg := '${failure_msg}, but the transaction is still active because it could not be rolled back: ${rollback_msg}'
			drop_error(err)
			return error_with_code(msg, rollback_code)
		}
	}
	p.c.unlock_transactions()

	drop_error(err)
	return failure
}

fn (mut p PreparedStmt) query_internal(params map[string]Value) !Result {
	p.c.begin_row()
	p.c.set_statement_timestamp()
	mut all_params := p.with_parameters(params)!
	defer {
		unsafe { free_params(mut all_params) }
	}
	p.c.clear_subquery_results()
	p.c.clear_outer_results()
	p.c.statement_number++

	// A statement that is not in an SQL-transaction starts its own
	// SQL-transaction (17.2, General Rules, 7). EXPLAIN does not run the
	// statement, so it does not use the characteristics of a SET TRANSACTION.
	if !p.explain && !p.c.is_active() && p.is_transaction_initiating() {
		// A branch of an SQL-transaction that is active on a different
		// SQL-connection has the same characteristics, unless SET LOCAL
		// TRANSACTION changed them.
		//
		// ISO/IEC 9075-2:2023, 4.43.7.2, Encompassing transaction belonging to the SQL-agent
		p.c.initiate_transaction(p.c.next_transaction or {
			p.c.branch_of or { p.c.enduring_characteristics() }
		})
		if !p.c.read_only && p.changes_database() && p.c.isolation_level.locks_transaction() {
			p.c.lock_transaction(false)!
		}
	}

	// An SQL-transaction can have both SQL-schema statements and SQL-data
	// statements (T670), so there is nothing to check for them. An open cursor
	// keeps the rows that it had when it opened. vsql does not check a deferred
	// constraint that a statement dropped when the transaction ends.
	//
	// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 11 and 11.a

	// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 12
	// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>, General Rules, 1
	// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 1
	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 1
	// ISO/IEC 9075-2:2023, 15.6, Effect of a positioned delete, General Rules, 2
	// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 2
	if !p.explain && p.c.read_only && p.changes_database() {
		return sqlstate_25006('cannot execute ${p.changes_database_name()}')
	}

	// A CREATE SCHEMA checks the character sets after it creates its own (see
	// SchemaDefinition.create_elements).
	if p.character_sets.len > 0 && p.stmt !is SchemaDefinition {
		p.c.check_character_sets(p.character_sets)!
	}

	// Before the copy of the statement, because the function is manualfree.
	if p.stmt is ConnectStatement || p.stmt is SetConnectionStatement
		|| p.stmt is DisconnectStatement {
		return sqlstate_42601('a connection statement can only be used in direct SQL')
	}

	stmt := p.stmt
	match stmt {
		DeclareCursor {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return p.declare_cursor(stmt, all_params)
		}
		QueryExpression {
			// A query without a cursor is the same as a
			// <direct select statement: multiple rows>.
			check_direct_query(stmt)!
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse, p.writes)
		}
		else {
			return p.execute_statement(all_params)
		}
	}
}

// execute_statement executes (or explains) a statement that is not a query.
//
// This is a separate function to keep the stack frame of query_internal small
// for a query, which needs the most stack (see add_order_plan). In a build
// without optimization, the match reserves space for the result of each type of
// statement.
fn (mut p PreparedStmt) execute_statement(all_params map[string]Value) !Result {
	stmt := p.stmt
	match stmt {
		// query_internal executes DeclareCursor and QueryExpression, so they do
		// not get here.
		ConnectStatement, SetConnectionStatement, DisconnectStatement, DeclareCursor,
		QueryExpression {
			return sqlstate_42601('a connection statement can only be used in direct SQL')
		}
		AlterSequenceGeneratorStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		AlterTableStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		CommitStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		CreateIndexStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		DropIndexStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		VacuumStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		ShowCreateStatement {
			if p.explain {
				return sqlstate_42601('Cannot EXPLAIN SHOW CREATE')
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		ShowStorageStatement {
			if p.explain {
				return sqlstate_42601('Cannot EXPLAIN SHOW STORAGE')
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SetCostsStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		ViewDefinition {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		DropViewStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SchemaDefinition {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SchemaFunction {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SequenceGeneratorDefinition {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		CharacterSetDefinition {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		DropCharacterSetStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		DropTransliterationStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		TransliterationDefinition {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		TableDefinition {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		CloseStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		DeleteStatementPositioned {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		FetchStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		OpenStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		UpdateStatementPositioned {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		DeleteStatementSearched {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		DropRoutineStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		DropSchemaStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		DropSequenceGeneratorStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		CollationDefinition {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		DropCollationStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		DropTableStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		InsertStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		RollbackStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SetCatalogStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SetOptimizationsStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SetConstraintsModeStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SetSchemaStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SavepointStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		ReleaseSavepointStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SetNamesStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SetSessionCollationStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SetLocalTimeZoneStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SetSessionCharacteristicsStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		SetTransactionStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		StartTransactionStatement {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
		UpdateStatementSearched {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse)
		}
	}
}

// resolve_set_columns checks that the table of an UPDATE exists, and each
// column that it sets.
fn resolve_set_columns(table_name Identifier, set []SetClause, mut conn Connection) ! {
	table := conn.resolved_table(table_name)!
	for clause in set {
		// Not table.column, because -autofree does not free a result that is
		// not used.
		if !table.columns.any(it.name.sub_entity_name == clause.column_name) {
			return sqlstate_42703(table.name, clause.column_name)
		}
	}
}
