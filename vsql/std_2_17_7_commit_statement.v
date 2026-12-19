module vsql

import time

// ISO/IEC 9075-2:2023, 17.7, <commit statement>
//
// This file contains COMMIT, which ends the current SQL-transaction and keeps
// its changes.
//
// A COMMIT when there is no active SQL-transaction does nothing, also with AND
// CHAIN. This occurs only with query (or autocommit), where a statement outside
// of a START TRANSACTION is in an SQL-transaction that ends with the statement
// (see Connection.direct).

struct CommitStatement {
	// chain is true for AND CHAIN. Without it, or with AND NO CHAIN, it is
	// false.
	//
	// ISO/IEC 9075-2:2023, 17.7, <commit statement>, Syntax Rules, 1
	chain bool
}

fn (stmt CommitStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// Outside of a transaction there is nothing to commit, because each
	// statement commits when it ends. The standard uses 2D000 (invalid
	// transaction termination) only for transactions that a program outside of
	// the database controls (General Rules 1 and 2). Thus the COMMIT
	// succeeds.
	if !conn.in_transaction() {
		return new_result_msg('COMMIT', elapsed_parse, t.elapsed())
	}

	characteristics := conn.current_characteristics()
	constraint_modes := conn.commit_transaction()!

	// ISO/IEC 9075-2:2023, 17.7, <commit statement>, General Rules, 10.a
	if stmt.chain {
		conn.end_transaction(true)
		conn.chain_transaction(characteristics, constraint_modes)!
	}

	return new_result_msg('COMMIT', elapsed_parse, t.elapsed())
}

// commit_transaction commits the SQL-transaction in every catalog. It returns
// the constraint modes that it ended with, which every constraint is immediate.
fn (mut conn Connection) commit_transaction() !map[string]map[string]bool {
	// A catalog that the SQL-transaction did not change has nothing to commit,
	// so vsql does not lock it (and vsql can possibly only read it).
	for _, mut catalog in conn.catalogs {
		if catalog.storage.transaction_state == .active {
			catalog.open_write_connection()!
			catalog.release_write_connection()
		}
	}

	// First, vsql checks each deferred constraint, as if by SET CONSTRAINTS ALL
	// IMMEDIATE. Thus nothing commits if the data does not satisfy a
	// constraint. Then the transaction rolls back (see commit_error).
	//
	// ISO/IEC 9075-2:2023, 17.7, <commit statement>, General Rules, 5 and 6.a
	for _, mut catalog in conn.catalogs {
		catalog.storage.set_all_constraint_modes(false)
	}
	conn.check_deferred_constraints()!
	constraint_modes := conn.constraint_modes()

	// ISO/IEC 9075-2:2023, 17.7, <commit statement>, General Rules, 6.c and 9
	for _, mut catalog in conn.catalogs {
		catalog.commit_transaction()!
	}

	return constraint_modes
}

// commit_error is the error when a COMMIT cannot complete. This error is always
// a transaction rollback (see PreparedStmt.fail). A serialization failure (such
// as when a different connection has a SERIALIZABLE transaction, see
// isolation.v) is already a transaction rollback, so it stays as it is.
//
// ISO/IEC 9075-2:2023, 17.7, <commit statement>, General Rules, 6.a and 6.b
// ISO/IEC 9075-3:2003, 6.17, EndTran, General Rules, 12.d.i and 12.d.iii
//
// The caller frees err (see PreparedStmt.fail). The arguments are locals,
// because -autofree does not free a call result that is an argument.
fn commit_error(err IError) IError {
	sqlstate := sqlstate_from_int(err.code())
	if sqlstate.starts_with('40') {
		return err
	}
	msg := err.msg()
	// -autofree does not free msg, because it is an argument. The new error
	// has a copy of it.
	defer {
		unsafe { free_unfreed_string(msg) }
	}
	if sqlstate.starts_with('23') {
		constraint := violated_constraint(err) or { Identifier{} }
		table := condition_table(err) or { Identifier{} }
		return sqlstate_40002(msg, constraint, table)
	}
	return sqlstate_40v01(msg)
}

// commit_transaction commits the SQL-transaction in the catalog. Call it while
// the write connection is open, if the SQL-transaction changed data.
fn (mut catalog CatalogConnection) commit_transaction() ! {
	// The functions that this calls pause the arena (see arena_pause) around
	// the changes that outlive the statement. Thus the pages and objects that
	// it reads are freed with the statement.
	if catalog.storage.transaction_state == .reading {
		catalog.storage.transaction_state = .not_active
		catalog.storage.end_constraint_modes()
		return
	}

	// Only remove the now expired records.
	// A local, because -autofree does not free a call result that is an
	// argument of a ! call.
	page_numbers := catalog.storage.transaction_page_numbers()!
	schema_changed := catalog.storage.remove_expired(page_numbers, true)!
	reload := catalog.storage.end_snapshot()!

	// vsql can clear these now. It already read the pages, so isolation_end
	// does not need to read them (or the pages that changed after that)
	// again.
	catalog.storage.save_transaction_pages()
	catalog.storage.transaction_pages.clear()
	catalog.storage.transaction_keys.clear()
	catalog.storage.btree.written_pages.clear()

	// This is the opposite of begin_transaction: the transaction is not
	// active before isolation_end.
	catalog.storage.transaction_state = .not_active
	catalog.storage.rollback_needs_pages = false
	catalog.storage.isolation_end()!
	catalog.storage.end_constraint_modes()
	catalog.storage.end_savepoints()

	// Other connections possibly loaded the schema while this transaction was
	// active. Thus they could not see the tables, schemas and indexes that it
	// created or dropped. They must load it again, because the changes are now
	// committed.
	if schema_changed {
		catalog.storage.schema_changed()!
	}

	// A REPEATABLE READ transaction loaded the schema that it could see, which
	// is possibly not the newest schema.
	if reload {
		catalog.storage.load_schema(catalog.catalog_name)!
	}
}

fn (stmt CommitStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN COMMIT')
}

// commit_statement is a <commit statement>. COMMIT TRANSACTION and END (with
// TRANSACTION or WORK) are not part of the standard (see the V114 feature in
// the SQL Flagger).
fn (mut p Parser) commit_statement() !Stmt {
	if p.accept(token_end) {
		p.flag(vsql_end)
		if !p.accept(token_transaction) {
			p.accept(token_work)
		}
		return Stmt(CommitStatement{})
	}

	p.expect(token_commit)!
	if p.accept(token_transaction) {
		p.flag(vsql_commit_transaction)
		return Stmt(CommitStatement{})
	}
	p.accept(token_work)
	if p.peek() == token_and {
		return Stmt(CommitStatement{
			chain: p.and_chain()!
		})
	}

	return Stmt(CommitStatement{})
}

// and_chain is AND CHAIN (true) or AND NO CHAIN (false) of a <commit
// statement> or <rollback statement>.
//
// ISO/IEC 9075-2:2023, 17.7, <commit statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, Conformance Rules, 2
fn (mut p Parser) and_chain() !bool {
	p.expect(token_and)!
	chain := !p.accept(token_no)
	p.expect(token_chain)!
	p.flag('T261')

	return chain
}
