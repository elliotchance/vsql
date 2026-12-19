module vsql

// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>
//
// This file contains direct SQL, which executes the SQL text of a statement
// immediately.
//
// The concepts are in:
//
// ISO/IEC 9075-2:2023, 4.33, Direct invocation of SQL
// ISO/IEC 9075-2:2023, 4.41, SQL-statements

// DirectOptions are the options for Connection.direct.
@[params]
pub struct DirectOptions {
pub:
	// autocommit runs a statement that is not inside a START TRANSACTION in a
	// transaction of its own, which is committed when the statement finishes,
	// like query. The standard does not have autocommit, which is the same as
	// false.
	autocommit bool
}

// direct executes a <direct SQL statement>, which is one statement that ends
// with a semicolon. This is how "vsql cli" runs statements.
//
// Without autocommit, a statement that is not inside a START TRANSACTION does
// not run in a transaction of its own, unlike query. Instead, a
// transaction-initiating statement starts an SQL-transaction that stays active
// until a COMMIT or ROLLBACK. All statements are transaction-initiating, but
// not START TRANSACTION, the SQL-session statements, the connection
// statements, SET CONSTRAINTS, SET TRANSACTION, RELEASE SAVEPOINT and ROLLBACK
// TO SAVEPOINT. A schema statement and a data statement can be in the same
// SQL-transaction.
// EXPLAIN is transaction-initiating, like the statement that it explains. But
// with autocommit, it does not consume a SET TRANSACTION.
//
// An empty result of a query also has the warning 02000 (no data). A query
// cannot have an <updatability clause> (see ``check_direct_query``).
//
// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 2, 6.b.i and 8.a; ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 13.a and 22
pub fn (mut conn Connection) direct(sql_stmt string, options DirectOptions) !Result {
	// The statement replaces the diagnostics area when it finishes, also when
	// vsql cannot parse it (see begin_diagnostics).
	conn.begin_diagnostics()
	result := conn.direct_statement(sql_stmt, options) or {
		conn.end_diagnostics(0, err)
		return err
	}
	conn.end_diagnostics(result.row_count(), none)

	return result
}

fn (mut conn Connection) direct_statement(sql_stmt string, options DirectOptions) !Result {
	if !conn.arena_begin() {
		mut prepared := direct_prepare(mut conn, sql_stmt)!
		return conn.direct_prepared(mut prepared, options)
	}

	// Like query_in_arena, the statement runs in the statement arena, and vsql
	// copies its result (or error) out of the arena.
	mut prepared := direct_prepare(mut conn, sql_stmt) or {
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
	result := conn.direct_prepared(mut prepared, options) or {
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
	copy := result.detached()
	conn.arena_release()

	return copy
}

// direct_prepare parses a <direct SQL statement> for Connection.direct.
fn direct_prepare(mut conn Connection, sql_stmt string) !PreparedStmt {
	text := direct_statement_text(sql_stmt)!
	tokens := tokenize(text)!
	prepared := conn.parse(text)!
	conn.set_command_function(prepared)
	check_direct_parameters(tokens)!
	check_direct_query(prepared.stmt)!

	return prepared
}

// direct_prepared runs a <direct SQL statement> for Connection.direct, after
// vsql parses it.
fn (mut conn Connection) direct_prepared(mut prepared PreparedStmt, options DirectOptions) !Result {

	// The SQL-transaction has the characteristics of a SET TRANSACTION. Each
	// constraint has its initial constraint mode, rather than immediate.
	//
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 6.b.ii.1.A, 6.b.ii.1.B and 6.b.ii.2
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 6.b.ii.2.B to 5.c.iii.2.D
	if !options.autocommit && !conn.in_transaction() && prepared.is_transaction_initiating() {
		if !prepared.writes && prepared.stmt is QueryExpression {
			// The start of the transaction takes the isolation lock, which
			// needs the isolation file. vsql possibly cannot create this file
			// for a read-only database. The lock also stops other connections.
			// Thus, vsql does not start the transaction until a statement
			// changes something. Until then, check_direct_query isolates it,
			// not a lock.
			if !conn.direct_query_transaction {
				conn.initiate_transaction(conn.next_transaction or { conn.branch_of or { conn.enduring_characteristics() } })
				conn.clear_direct_query_headers()
			}
			conn.direct_query_transaction = true
		} else if conn.direct_query_transaction
			&& (prepared.stmt is CommitStatement || prepared.stmt is RollbackStatement) {
			// With AND CHAIN, the next SQL-transaction has the same
			// characteristics, and it also did not change anything.
			conn.direct_query_transaction = prepared.is_chain()
			msg := if prepared.stmt is CommitStatement { 'COMMIT' } else { 'ROLLBACK' }
			return new_result_msg(msg, prepared.elapsed_parse, 0)
		} else if prepared.stmt !is CommitStatement && prepared.stmt !is RollbackStatement {
			// Start it like a START TRANSACTION, which unlocks the file when it
			// finishes. But keep the characteristics of a SET TRANSACTION (or
			// of the SQL-transaction that a query started).
			characteristics := if conn.direct_query_transaction {
				conn.current_characteristics()
			} else {
				conn.next_transaction or { conn.branch_of or { conn.enduring_characteristics() } }
			}
			conn.start_implicit_transaction(characteristics)!
			if conn.direct_query_transaction {
				conn.check_direct_transaction() or {
					conn.query('ROLLBACK')!
					return err
				}
			}
			conn.direct_query_transaction = false
		}
	}

	if conn.direct_query_transaction && prepared.stmt is StartTransactionStatement {
		return sqlstate_25001()
	}

	// A local, because -autofree does not always free a map literal that
	// is an argument (as_table_elements leaked it).
	no_params := map[string]Value{}
	result := prepared.query(no_params)!

	if conn.direct_query_transaction && prepared.stmt is QueryExpression {
		conn.check_direct_query()!
	}

	// The rows of a query are the rows of the Result.
	//
	// ISO/IEC 9075-2:2023, 22.2, <direct select statement: multiple rows>, General Rules, 2.a and 2.b
	if prepared.stmt is QueryExpression && !prepared.explain && result.rows.len == 0 {
		conn.add_warning(sqlstate_02000())
	}

	return result
}

// direct_features returns the Feature IDs outside of Core SQL that a <direct
// SQL statement> of Connection.direct or Agent.direct uses (see the SQL Flagging
// docs), sorted and without duplicates. The statement is only parsed, not
// executed.
//
// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, Conformance Rules, 1
pub fn direct_features(sql_stmt string) ![]string {
	text := direct_statement_text(sql_stmt)!
	parsed := parse_sql_boxes(text, true)!
	defer {
		free_ast_boxes(parsed.ast_boxes)
	}
	check_direct_parameters(parsed.tokens)!
	check_direct_query(parsed.stmt)!

	return unique_features(parsed.features, 'B021')
}

// direct_statement_text returns the statement of a <direct SQL statement>. The
// <semicolon> is part of the <direct SQL statement>.
//
// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 6.a
fn direct_statement_text(sql_stmt string) !string {
	statements, rest := split_terminated_statements(sql_stmt)
	if statements.len != 1 || rest != '' {
		// A comment, string or delimited identifier that does not end can
		// hide the semicolon. The error from the lexer tells more.
		tokenize(rest.trim_space())!

		return sqlstate_42601('a direct SQL statement is one statement that ends with a semicolon')
	}

	return statements[0]
}

// check_direct_query returns an error for a query that has an
// <updatability clause>, which is only for a cursor (see
// PreparedStmt.open_cursor).
//
// ISO/IEC 9075-2:2023, 22.2, <direct select statement: multiple rows>, Syntax Rules, 1
fn check_direct_query(stmt Stmt) ! {
	if stmt is QueryExpression && stmt.updatability != none {
		return sqlstate_42601('FOR READ ONLY and FOR UPDATE can only be used for a cursor')
	}
}

// check_direct_parameters returns an error for a "?" or a host parameter,
// because nothing gives the value. A host parameter starts with a ":", but the
// ":" of a member of JSON_OBJECT is not a host parameter (see
// json_separator_colons).
//
// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, Syntax Rules, 1
fn check_direct_parameters(tokens []Token) ! {
	separators := json_separator_colons(tokens)
	for t in tokens {
		if t.token == token_operator_question_mark
			|| (t.token == token_operator_colon && t.start !in separators) {
			return sqlstate_42601('a direct SQL statement cannot contain a parameter')
		}
	}
}

// is_chain is true for a COMMIT or ROLLBACK with AND CHAIN.
fn (p PreparedStmt) is_chain() bool {
	stmt := p.stmt
	return match stmt {
		CommitStatement, RollbackStatement { stmt.chain }
		else { false }
	}
}

// is_transaction_initiating is true for a statement that starts an
// SQL-transaction when there is no SQL-transaction:
//
// - START TRANSACTION starts a transaction itself.
// - These statements do not start a transaction: the SQL-session statements,
//   the connection statements, SET CONSTRAINTS, SET TRANSACTION, RELEASE
//   SAVEPOINT and ROLLBACK TO SAVEPOINT.
// - A query is a <direct select statement: multiple rows>, which starts a
//   transaction.
//
// ISO/IEC 9075-2:2023, 4.41.4, SQL-statements and transaction states
// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 2.a and 2.b
fn (p PreparedStmt) is_transaction_initiating() bool {
	stmt := p.stmt
	if stmt is RollbackStatement && stmt.savepoint != '' {
		return false
	}

	return p.stmt !is ReleaseSavepointStatement && p.stmt !is StartTransactionStatement && p.stmt !is SetCatalogStatement
		&& p.stmt !is SetSchemaStatement && p.stmt !is SetConstraintsModeStatement
		&& p.stmt !is SetTransactionStatement && p.stmt !is SetSessionCharacteristicsStatement
		&& p.stmt !is SetNamesStatement && p.stmt !is SetLocalTimeZoneStatement
		&& p.stmt !is ConnectStatement
		&& p.stmt !is SetConnectionStatement && p.stmt !is DisconnectStatement
}

// is_active is true when the connection is an active SQL-connection
// (ISO/IEC 9075-2:2023, 4.44). This is when it has an SQL-transaction, also
// one that Connection.direct did not start in the storage yet.
fn (conn Connection) is_active() bool {
	return conn.in_transaction() || conn.direct_query_transaction
}

// start_implicit_transaction starts an SQL-transaction in the same way as a
// START TRANSACTION with the characteristics. It is a separate function, so
// that the statement does not borrow conn after it.
fn (mut conn Connection) start_implicit_transaction(characteristics TransactionCharacteristics) ! {
	mut start := PreparedStmt{
		stmt: Stmt(StartTransactionStatement{
			implicit: characteristics
		})
		c:    conn
	}
	// A local, because -autofree does not always free a map literal that
	// is an argument (as_table_elements leaked it).
	no_params := map[string]Value{}
	start.query(no_params)!
}
