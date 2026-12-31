module vsql

import time

// ISO/IEC 9075-2:2023, 17.5, <savepoint statement>
//
// This file contains SAVEPOINT, which marks a point in the SQL-transaction.
// ROLLBACK TO SAVEPOINT can go back to that point.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.43.2, Savepoints
//
// There is only one savepoint level, because there are no SQL-invoked routines
// (T321) or atomic blocks. There is no maximum number of savepoints, so a 3B002
// error (too many) never occurs.
//
// A statement on its own is its own SQL-transaction. Thus a savepoint outside
// of an SQL-transaction ends immediately.

struct SavepointStatement {
	name string
}

// Savepoint is a point in the current SQL-transaction that a rollback can go
// back to, with the state of each catalog at that point.
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, General Rules, 26
struct Savepoint {
	name string
	// last_locator is the last locator that the SQL-transaction generated
	// before the savepoint. A rollback to the savepoint makes the locators
	// after it invalid.
	last_locator i64
mut:
	catalogs map[string]SavepointState
}

// SavepointState is where a catalog was when the savepoint was established.
struct SavepointState {
	undo_length     int
	deferred_checks map[string]string
}

// savepoint_state returns the state of the catalog, and starts the undo log.
// Call it after the transaction starts.
fn (mut f Storage) savepoint_state() SavepointState {
	f.btree.undo.recording = true

	return SavepointState{
		undo_length:     f.btree.undo.entries.len
		deferred_checks: f.deferred_checks.clone()
	}
}

fn (stmt SavepointStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	if conn.in_transaction() {
		// A savepoint that is destroyed does not destroy the savepoints after
		// it.
		//
		// ISO/IEC 9075-2:2023, 17.5, <savepoint statement>, General Rules, 1 and 2
		conn.savepoints = conn.savepoints.filter(it.name != stmt.name)

		// ISO/IEC 9075-2:2023, 17.5, <savepoint statement>, General Rules, 4
		mut savepoint := Savepoint{
			name:         stmt.name
			last_locator: conn.last_locator
		}
		for name, mut catalog in conn.catalogs {
			savepoint.catalogs[name] = catalog.storage.savepoint_state()
		}
		conn.savepoints << savepoint
	}

	return new_result_msg('SAVEPOINT', elapsed_parse, t.elapsed())
}

fn (stmt SavepointStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN SAVEPOINT')
}

// savepoint_index is the position in savepoints of a savepoint by its name.
//
// ISO/IEC 9075-2:2023, 17.6, <release savepoint statement>, General Rules, 2
// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 3.b
//
// Only 17.6 and 17.8 need it, so it is here with the code that they share.
fn (conn Connection) savepoint_index(name string) !int {
	for i, savepoint in conn.savepoints {
		if savepoint.name == name {
			return i
		}
	}

	return sqlstate_3b001(name)
}

// rollback_to_savepoint cancels the changes after a savepoint, which stays. It
// destroys the savepoints after it. It closes a cursor that is not holdable. A
// holdable cursor stays open (this is implementation-defined), and it has a
// copy of its rows, so it does not change. Nothing changes for other
// connections, because these changes did not commit. Thus they do not need to
// load the schema again.
//
// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 3, 3.d, 3.e, 3.g and 3.h
fn (mut conn Connection) rollback_to_savepoint(name string) ! {
	index := conn.savepoint_index(name)!

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	savepoint := conn.savepoints[index]
	for catalog_name, mut catalog in conn.catalogs {
		catalog.rollback_to(savepoint.catalogs[catalog_name] or { SavepointState{} })!
	}
	conn.savepoints.trim(index + 1)

	// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 3.f
	for locator in conn.locators.keys() {
		if locator > savepoint.last_locator {
			conn.locators.delete(locator)
		}
	}

	for _, mut cursor in conn.cursors {
		if !cursor.hold {
			cursor.close()
		}
	}
}

fn (mut catalog CatalogConnection) rollback_to(state SavepointState) ! {
	mut schema_changed := false
	mut names_changed := false
	for i in state.undo_length .. catalog.storage.btree.undo.entries.len {
		kind := catalog.storage.btree.undo.entries[i].obj.key[0]
		schema_changed = schema_changed || kind in schema_object_kinds
		names_changed = names_changed || kind in unloaded_name_kinds
	}

	catalog.storage.isolation_start()!
	catalog.storage.keep_undo_log()
	catalog.storage.btree.undo_to(state.undo_length)!
	catalog.storage.isolation_end()!
	catalog.storage.deferred_checks = state.deferred_checks.clone()

	if schema_changed {
		catalog.storage.load_schema(catalog.catalog_name)!
	} else if names_changed {
		catalog.storage.schema_loads++
	}
}

// savepoint_statement is a <savepoint statement>.
//
// ISO/IEC 9075-2:2023, 17.5, <savepoint statement>, Conformance Rules, 1
fn (mut p Parser) savepoint_statement() !Stmt {
	p.expect(token_savepoint)!
	name := p.savepoint_name()!
	p.flag('T271')

	return Stmt(SavepointStatement{name})
}

// savepoint_name is a <savepoint name>, as vsql stores it (in upper case, if it
// is not delimited).
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Conformance Rules, 2
fn (mut p Parser) savepoint_name() !string {
	identifier := p.identifier()!

	return new_column_identifier(identifier.identifier)!.sub_entity_name
}
