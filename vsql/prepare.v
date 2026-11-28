// prepare.v is for prepared statements.

module vsql

import builtin.closure
import time

// All possible root statments.
type Stmt = AlterSequenceGeneratorStatement
	| AlterTableStatement
	| CloseStatement
	| CommitStatement
	| ConnectStatement
	| CreateIndexStatement
	| DeclareCursor
	| DeleteStatementPositioned
	| DeleteStatementSearched
	| DisconnectStatement
	| DropIndexStatement
	| DropSchemaStatement
	| DropSequenceGeneratorStatement
	| DropTableStatement
	| DropViewStatement
	| FetchStatement
	| InsertStatement
	| OpenStatement
	| QueryExpression
	| RollbackStatement
	| SchemaDefinition
	| SequenceGeneratorDefinition
	| SetCatalogStatement
	| SetConnectionStatement
	| SetConstraintsModeStatement
	| SetSchemaStatement
	| SavepointStatement
	| ReleaseSavepointStatement
	| SetNamesStatement
	| SetLocalTimeZoneStatement
	| SetSessionCharacteristicsStatement
	| SetTransactionStatement
	| StartTransactionStatement
	| TableDefinition
	| UpdateStatementPositioned
	| UpdateStatementSearched
	| VacuumStatement
	| ViewDefinition

// A prepared statement is compiled and validated, but not executed. It can then
// be executed with a value for each dynamic parameter ("?") in the statement,
// named by its position: "?1", "?2", etc. Each invocation requires all of them
// to be passed in.
//
// A prepared statement isn't deallocated when an SQL-transaction ends, so it
// can still be executed after a COMMIT or ROLLBACK.
pub struct PreparedStmt {
	// ISO/IEC 9075-2:2023, 17.7, <commit statement>, General Rules, 11
	// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 2.f
	stmt Stmt
	// params can be set on the statement and will be merged with the extra
	// params at execution time. If name collisions occur, the params provided
	// at execution time will take precedence.
	params map[string]Value
	// explain is true if the query was prefixed with EXPLAIN. The EXPLAIN is
	// removed from the query before parsing since this keyword is not part of
	// the SQL standard. It's a <direct implementation-defined statement>.
	//
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, Syntax Rules, 2
	explain bool
	// writes is true if a query modifies the database, even though it would
	// otherwise be read only. At the moment this is only when it contains a
	// NEXT VALUE FOR.
	writes bool
	// dynamic_parameters is the number of <dynamic parameter specification>s
	// ("?") in the statement.
	dynamic_parameters int
	// parameter_types is the data type of each dynamic parameter that's
	// determined by where it's used (see describe_parameters). The value of
	// each of them is cast to its type when the statement is executed.
	parameter_types map[string]Type
	// features are the features outside of Core SQL that the statement uses,
	// see features.
	features []string
mut:
	c             &Connection
	elapsed_parse time.Duration
	// arena has the statement that Connection.prepare parsed (-d vsql_arena),
	// or is nil.
	arena voidptr
	// sql is the text of the statement that was parsed, which a DECLARE CURSOR
	// parses again (see declare_cursor).
	sql string
}

// free releases a statement that Connection.prepare returned, with
// -d vsql_arena: it was parsed in an arena of its own, which is freed. It does
// nothing otherwise. The statement can't be executed after it's freed.
pub fn (mut p PreparedStmt) free() {
	arena_free_handle(p.arena)
	p.arena = unsafe { nil }
}

// Execute the prepared statement.
pub fn (mut p PreparedStmt) query(params map[string]Value) !Result {
	mut c := p.c
	if c.arena_begin() {
		return p.query_in_arena(params)
	}

	// The outermost statement can be canceled (see Connection.cancel) until it
	// ends. A statement that's run by another one is part of it.
	mut cancel_state := c.cancel_state
	outermost := cancel_state.compare_and_swap(statement_idle, statement_running)
	defer {
		if outermost {
			cancel_state.store(statement_idle)
		}
	}
	c.frame_stmt = unsafe { p }
	c.frame_params = params
	ran := c.run_frame()
	c.frame_stmt = unsafe { nil }
	if !ran {
		return p.query_statement(params)
	}

	if err := opt_copy(c.frame_err) {
		return err.ierror()
	}

	return c.frame_result
}

// query_in_arena runs a statement in the statement arena (see arena_begin), or
// in the connection's arena if it changes the schema (see changes_schema), and
// copies its result (or error) out of it.
fn (mut p PreparedStmt) query_in_arena(params map[string]Value) !Result {
	mut c := p.c
	in_connection_arena := changes_schema(p.stmt)
	if in_connection_arena {
		c.arena_pop()
		c.connection_arena_push()
	}
	result := p.query(params) or {
		if in_connection_arena {
			c.connection_arena_pop()
		} else {
			c.arena_pop()
		}
		e := c.error_copy(err)
		c.arena_release()
		return e
	}
	if in_connection_arena {
		c.connection_arena_pop()
	} else {
		c.arena_pop()
	}
	copy := result.detached()
	c.arena_release()

	return copy
}

// run_frame runs frame_work in a frame of the lifetime, so the closures it
// makes are released when it ends. It's false if frame_work wasn't run, so the
// caller must do the work itself. A statement run by another statement (or
// from a thread the lifetime doesn't belong to) keeps its closures.
fn (mut c Connection) run_frame() bool {
	if c.frame_active || isnil(c.frame_work) {
		return false
	}

	c.frame_active = true
	c.frame_ran = false
	c.frame_err = none
	c.lifetime.frame(c.frame_work) or {
		// A lifetime belongs to the thread that made it, so a connection
		// that's used from another thread needs a new one.
		if !c.frame_ran && err.msg().contains('different thread') {
			c.lifetime = closure.new_lifetime()
			c.lifetime.frame(c.frame_work) or {}
		}
	}
	c.frame_active = false
	if c.frame_ran {
		c.lifetime.reclaim_all() or {}
	}

	return c.frame_ran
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

	// An isolation block that couldn't be ended also fails the statement, see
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
// statement. Their values are the params "?1", "?2", etc.
pub fn (p PreparedStmt) dynamic_parameter_count() int {
	return p.dynamic_parameters
}

// dynamic_parameter_type is the data type of the dynamic parameter at a
// position (starting at 1), which is determined by where it's used, such as
// the type of the column in "x = ?". The value it's given is cast to that type.
// It's none if the type isn't known until it has a value, which is the type of
// that value.
pub fn (p PreparedStmt) dynamic_parameter_type(position int) ?Type {
	return p.parameter_types['?${position}'] or { return none }
}

// with_parameters returns the parameters merged with the params of the
// statement, where each dynamic parameter is cast to its type (see
// parameter_types). A value whose type can't be cast to that type at all is a
// restricted data type attribute violation, otherwise a value that can't be
// cast has the error of the CAST.
//
// ISO/IEC 9075-2:2023, 20.11, <input using clause>, General Rules, 6.a, 6.c.ii, 6.c.ii.2.A and 6.c.ii.2.B
fn (mut p PreparedStmt) with_parameters(params map[string]Value) !map[string]Value {
	mut all_params := params.clone()
	for k, v in p.params {
		if k !in all_params {
			all_params[k] = v
		}
	}

	for name, typ in p.parameter_types {
		if value := all_params[name] {
			all_params[name] = cast_specification(mut p.c, value, typ) or {
				if err is SQLState42846 {
					return sqlstate_07006(value.typ, typ)
				}
				return err
			}
		}
	}

	return all_params
}

// command_function returns the identifier and code of the statement, from
// Table 39, "SQL-statement codes" in ISO/IEC 9075-2 (the COMMAND_FUNCTION and
// DYNAMIC_FUNCTION of a diagnostics area). A query is a <dynamic select
// statement> ("SELECT CURSOR"). EXPLAIN, DECLARE CURSOR, CREATE INDEX, DROP
// INDEX and VACUUM aren't standard statements, so their codes are negative.
pub fn (p PreparedStmt) command_function() (string, int) {
	// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.c to 2.e
	if p.explain {
		return 'EXPLAIN', -1
	}

	return match p.stmt {
		AlterSequenceGeneratorStatement { 'ALTER SEQUENCE', 134 }
		AlterTableStatement { 'ALTER TABLE', 4 }
		CloseStatement { 'CLOSE CURSOR', 9 }
		CommitStatement { 'COMMIT WORK', 11 }
		ConnectStatement { 'CONNECT', 13 }
		CreateIndexStatement { 'CREATE INDEX', -3 }
		DeclareCursor { 'DECLARE CURSOR', -2 }
		DeleteStatementPositioned { 'DELETE CURSOR', 18 }
		DeleteStatementSearched { 'DELETE WHERE', 19 }
		DisconnectStatement { 'DISCONNECT', 22 }
		DropIndexStatement { 'DROP INDEX', -4 }
		DropSchemaStatement { 'DROP SCHEMA', 31 }
		DropSequenceGeneratorStatement { 'DROP SEQUENCE', 135 }
		DropTableStatement { 'DROP TABLE', 32 }
		DropViewStatement { 'DROP VIEW', 36 }
		FetchStatement { 'FETCH', 45 }
		InsertStatement { 'INSERT', 50 }
		OpenStatement { 'OPEN', 53 }
		QueryExpression { 'SELECT CURSOR', 85 }
		RollbackStatement { 'ROLLBACK WORK', 62 }
		SchemaDefinition { 'CREATE SCHEMA', 64 }
		SequenceGeneratorDefinition { 'CREATE SEQUENCE', 133 }
		SetCatalogStatement { 'SET CATALOG', 66 }
		SetConnectionStatement { 'SET CONNECTION', 67 }
		SetConstraintsModeStatement { 'SET CONSTRAINT', 68 }
		SetSchemaStatement { 'SET SCHEMA', 74 }
		SavepointStatement { 'SAVEPOINT', 63 }
		ReleaseSavepointStatement { 'RELEASE SAVEPOINT', 57 }
		SetNamesStatement { 'SET NAMES', 72 }
		SetLocalTimeZoneStatement { 'SET TIME ZONE', 71 }
		SetSessionCharacteristicsStatement { 'SET SESSION CHARACTERISTICS', 109 }
		SetTransactionStatement { 'SET TRANSACTION', 75 }
		StartTransactionStatement { 'START TRANSACTION', 111 }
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
// SAVEPOINT, or an empty string for any other statement (including a ROLLBACK
// without TO SAVEPOINT).
pub fn (p PreparedStmt) rollback_savepoint() string {
	return match p.stmt {
		RollbackStatement { p.stmt.savepoint }
		else { '' }
	}
}

// columns returns the columns of the result of a query, without executing it,
// or none for a statement that doesn't return rows. Like query, params must
// have a value for each parameter, which gives it a data type.
pub fn (mut p PreparedStmt) columns(params map[string]Value) ![]Column {
	stmt := p.stmt
	if stmt !is QueryExpression {
		return []Column{}
	}

	p.c.set_statement_timestamp()
	all_params := p.with_parameters(params)!

	if p.explain {
		return stmt.explain(mut p.c, all_params, p.elapsed_parse)!.columns
	}

	p.c.open_read_connection()!
	defer {
		p.c.release_read_connection()
	}

	mut plan := create_plan(stmt, all_params, mut p.c)!

	return plan.columns()
}

// name_resolution_errors are the SQLSTATEs of a catalog, schema, table or
// column that doesn't exist, or a column reference that's ambiguous.
const name_resolution_errors = ['3D000', '3F000', '42P01', '42702', '42703']

// is_name_resolution_error is true for an error that's raised for a name that
// can't be resolved.
fn is_name_resolution_error(err IError) bool {
	sqlstate := sqlstate_from_int(err.code())

	return sqlstate in name_resolution_errors
}

// resolve_names raises an error for a table or column that a query, DECLARE
// CURSOR, INSERT, UPDATE or DELETE uses but doesn't exist, since it doesn't
// conform to the Syntax Rules. The statement isn't executed, and nothing that it
// finds is kept. Each time it's executed, its names are resolved again, so it's
// still valid if a table is dropped and created again (or raises the same
// error, if it's gone).
//
// Each dynamic parameter is a NULL here, of its type if that's been determined
// (see describe_parameters), or otherwise CHARACTER VARYING. Any other error
// (such as for a type) may depend on the values of the dynamic parameters, so
// it's left for when the statement is executed. A schema statement
// (such as CREATE TABLE or DROP TABLE) is only checked when it's executed. A
// positioned UPDATE or DELETE also uses a cursor, which may not be open yet.
//
// prepare does this, but not parse.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 6.c
pub fn (mut p PreparedStmt) resolve_names() ! {
	// Only a query, searched DELETE or searched UPDATE can be explained. Any
	// other statement is a syntax error when it's executed, which must not be
	// hidden by an error for a name that it uses.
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
			typ:     Type{typ.typ, typ.size, typ.scale, false, false}
			is_null: true
		}
	}

	mut c := p.c
	c.open_read_connection()!
	// The warnings are put back on the connection, which outlives the
	// statement (see arena_pause).
	h := arena_pause()
	warnings := c.warnings.clone()
	arena_resume(h)
	defer {
		c.release_read_connection()
		c.warnings = warnings
	}

	resolve_statement_names(p.stmt, params, mut c) or {
		if is_name_resolution_error(err) {
			return err
		}
	}
}

fn resolve_statement_names(stmt Stmt, params map[string]Value, mut conn Connection) ! {
	match stmt {
		DeclareCursor {
			create_query_expression_plan(stmt.query, params, mut conn, Correlation{})!
		}
		DeleteStatementSearched, QueryExpression {
			create_plan(stmt, params, mut conn)!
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

// resolve_insert_names checks the table, columns and query of an INSERT. It's
// separate from resolve_statement_names so that -autofree only cleans up its
// own variables.
// It's manualfree because -autofree frees the query (no small repro yet), and
// for the same reason as the planner (see planner.v).
@[manualfree]
fn resolve_insert_names(stmt InsertStatement, params map[string]Value, mut conn Connection) ! {
	table := conn.resolved_table(stmt.table_name)!
	for column in stmt.columns {
		table.column(column.sub_entity_name)!
	}
	if query := opt_copy(stmt.query) {
		create_plan(query, params, mut conn)!
	}
}

// resolve_update_names checks the table and columns of an UPDATE, and compiles
// the value of each <set clause>.
// resolve_update_names is manualfree for the same reason as the planner (see
// planner.v).
@[manualfree]
fn resolve_update_names(stmt UpdateStatementSearched, params map[string]Value, mut conn Connection) ! {
	table := conn.resolved_table(stmt.table_name)!
	for clause in stmt.set {
		table.column(clause.column_name)!
	}
	mut plan := create_plan(stmt, params, mut conn)!

	// The value of each <set clause> is compiled like it is for each row
	// (see UpdateStatementSearched.execute), which might not have any.
	has_correlation := stmt.correlation_name.sub_entity_name != ''
	mut tables := map[string]&Table{}
	if has_correlation {
		tables[stmt.correlation_name.id()] = &Table{
			name:    stmt.correlation_name
			columns: plan.columns()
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
			clause.source.compile(mut c)!
		}
	}
}

// resolved_table is the table that a statement changes.
fn (mut conn Connection) resolved_table(name Identifier) !Table {
	table_name := conn.resolve_table_identifier(name, false)!

	return conn.catalog_for(table_name).storage.table(table_name.storage_id())
}

// fail ends a statement that failed with err.
fn (mut p PreparedStmt) fail(err IError) IError {
	// A statement that fails must not change anything, but the transaction it's
	// in continues, unless the exception condition is a transaction rollback.
	//
	// ISO/IEC 9075-2:2023, 4.41.5, SQL-statement atomicity and statement execution contexts
	// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 20.b.i
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 8.b
	p.c.take_isolation_error() or {}
	p.c.finish_write(false) or {}

	// The transaction isn't active for a COMMIT that had nothing to commit.
	failure := if p.stmt is CommitStatement && !p.explain && p.c.in_transaction() {
		commit_error(err)
	} else {
		err
	}
	if sqlstate_from_int(failure.code()).starts_with('40') {
		// The exception condition says that the transaction was rolled back, so
		// if it wasn't, the client must be told that it's still active instead.
		p.c.rollback_after_error() or {
			return error_with_code('${failure.msg()}, but the transaction is still active because it could not be rolled back: ${err.msg()}',
				err.code())
		}
	}
	p.c.unlock_transactions()

	return failure
}

fn (mut p PreparedStmt) query_internal(params map[string]Value) !Result {
	p.c.begin_row()
	p.c.set_statement_timestamp()
	all_params := p.with_parameters(params)!
	p.c.subquery_results = map[voidptr]SubqueryResult{}

	// - 17.2 GR 7. A statement that isn't in an SQL-transaction is in one of its
	// own. EXPLAIN doesn't run the statement, so it doesn't use up a SET
	// TRANSACTION.
	if !p.explain && !p.c.is_active() && p.is_transaction_initiating() {
		// A branch of an SQL-transaction that's active on another SQL-connection
		// has the same characteristics, unless SET LOCAL TRANSACTION changed them.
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
	// statements (T670), so there's nothing to check for them. An open cursor
	// keeps the rows it had when it was opened, and a deferred constraint that's
	// dropped isn't checked when the transaction ends.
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

	stmt := p.stmt
	match stmt {
		ConnectStatement, SetConnectionStatement, DisconnectStatement {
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
		SequenceGeneratorDefinition {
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
		DeclareCursor {
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return p.declare_cursor(stmt, all_params)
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
		QueryExpression {
			// A query without a cursor is the same as a <direct select
			// statement: multiple rows>.
			check_direct_query(stmt)!
			if p.explain {
				return stmt.explain(mut p.c, all_params, p.elapsed_parse)
			}

			return stmt.execute(mut p.c, all_params, p.elapsed_parse, p.writes)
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

// resolve_set_columns checks that the table and each column that's set by an
// UPDATE exist.
fn resolve_set_columns(table_name Identifier, set []SetClause, mut conn Connection) ! {
	table := conn.resolved_table(table_name)!
	for clause in set {
		table.column(clause.column_name)!
	}
}
