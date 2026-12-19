module vsql

import time

// ISO/IEC 9075-2:2023, 17.8, <rollback statement>
//
// This file contains ROLLBACK, which ends the current SQL-transaction and
// undoes its changes. ROLLBACK TO SAVEPOINT undoes only the changes after a
// savepoint.
//
// Like COMMIT, a ROLLBACK when there is no active SQL-transaction does nothing,
// also with AND CHAIN. Then TO SAVEPOINT is a savepoint exception, because
// there are no savepoints.

struct RollbackStatement {
	// chain is true for AND CHAIN. Without it, or with AND NO CHAIN, it is
	// false.
	//
	// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, Syntax Rules, 2
	chain bool
	// savepoint is the name of the TO SAVEPOINT, which is empty without it.
	savepoint string
}

fn (stmt RollbackStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	if stmt.savepoint != '' {
		// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, Syntax Rules, 1
		if stmt.chain {
			return sqlstate_42601('AND CHAIN cannot be used with TO SAVEPOINT')
		}

		conn.rollback_to_savepoint(stmt.savepoint)!

		return new_result_msg('ROLLBACK', elapsed_parse, t.elapsed())
	}

	// Like for COMMIT, there is nothing to roll back outside of a
	// transaction.
	if !conn.in_transaction() {
		return new_result_msg('ROLLBACK', elapsed_parse, t.elapsed())
	}

	characteristics := conn.current_characteristics()
	constraint_modes := conn.constraint_modes()

	// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 2.b and 2.g
	for _, mut catalog in conn.catalogs {
		catalog.rollback_transaction()!
	}
	conn.end_transaction(false)

	// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 2.h.i
	if stmt.chain {
		conn.chain_transaction(characteristics, constraint_modes)!
	}

	return new_result_msg('ROLLBACK', elapsed_parse, t.elapsed())
}

fn (mut catalog CatalogConnection) rollback_transaction() ! {
	// Like commit_transaction, the functions that this calls pause the arena
	// (see arena_pause) around the changes that outlive the statement. Thus,
	// vsql frees the header, pages and objects that it reads when the
	// statement ends.
	// There is nothing to undo for an SQL-transaction that did not change
	// data, so vsql does not lock the file.
	if catalog.storage.transaction_state == .reading {
		catalog.storage.transaction_state = .not_active
		catalog.storage.end_constraint_modes()
		return
	}

	catalog.open_write_connection()!
	defer {
		catalog.release_write_connection()
	}

	// The file has none of the changes of the transaction (see
	// Storage.prepare_commit), so vsql discards them and does not undo them.
	// The schema that the transaction changed (if any) was only in memory, so
	// vsql reads it from the file again.
	dropped := catalog.storage.deferred && !catalog.storage.rollback_needs_pages
	if dropped {
		catalog.storage.drop_kept_pages()!
	}

	mut schema_changed := false
	page_numbers := if dropped { []int{} } else { catalog.storage.transaction_page_numbers()! }
	for page_number in page_numbers {
		mut page := catalog.storage.btree.pager.fetch_page(page_number)!
		// A local, because -autofree does not free a call result that is a
		// loop container.
		page_objects := page.objects()
		for obj in page_objects {
			if (obj.tid == catalog.storage.transaction_id
				|| obj.xid == catalog.storage.transaction_id) && obj.key[0] in [`T`, `S`, `N`,
				`W`] {
				schema_changed = true
			}

			// Only remove the objects created in this transaction.
			if obj.tid == catalog.storage.transaction_id {
				page.delete(obj.key, catalog.storage.transaction_id)
			} else if obj.xid == catalog.storage.transaction_id {
				// Objects expired (deleted or updated) in this transaction are
				// made visible again.
				page.expire(obj.key, obj.tid, 0)!
			}
		}

		catalog.storage.btree.pager.store_page(page_number, page)!
	}

	reload := catalog.storage.end_snapshot()!

	// This is the opposite of begin_transaction: the transaction is not
	// active before isolation_end.
	catalog.storage.transaction_state = .not_active
	catalog.storage.rollback_needs_pages = false
	catalog.storage.isolation_end()!

	// We can erase these now.
	catalog.storage.save_transaction_pages()
	catalog.storage.transaction_pages.clear()
	catalog.storage.transaction_keys.clear()
	catalog.storage.end_constraint_modes()
	catalog.storage.end_savepoints()

	// This connection and other connections must load the tables, schemas,
	// indexes and views that this transaction created or dropped again. A
	// REPEATABLE READ transaction also possibly loaded the schema that it could
	// see, which is possibly not the newest schema.
	if schema_changed {
		catalog.storage.schema_changed()!
	}
	if schema_changed || reload || dropped {
		catalog.storage.load_schema(catalog.catalog_name)!
	}
}

fn (stmt RollbackStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN ROLLBACK')
}

// rollback_statement is a <rollback statement>. ROLLBACK TRANSACTION and ABORT
// (with TRANSACTION or WORK) are not part of the standard (see the V114 feature
// in the SQL Flagger).
fn (mut p Parser) rollback_statement() !Stmt {
	if p.accept(token_abort) {
		p.flag(vsql_abort)
		if !p.accept(token_transaction) {
			p.accept(token_work)
		}
		return Stmt(RollbackStatement{})
	}

	p.expect(token_rollback)!
	if p.accept(token_transaction) {
		p.flag(vsql_rollback_transaction)
		return Stmt(RollbackStatement{})
	}
	p.accept(token_work)
	chain := if p.peek() == token_and { p.and_chain()! } else { false }
	savepoint := if p.peek() == token_to { p.savepoint_clause()! } else { '' }

	return Stmt(RollbackStatement{
		chain:     chain
		savepoint: savepoint
	})
}

// savepoint_clause is the name of the savepoint of a TO SAVEPOINT.
//
// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, Conformance Rules, 1
fn (mut p Parser) savepoint_clause() !string {
	p.expect(token_to)!
	p.expect(token_savepoint)!
	name := p.savepoint_name()!
	p.flag('T271')

	return name
}
