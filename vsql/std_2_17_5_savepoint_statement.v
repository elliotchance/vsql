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
	f.undo.recording = true

	return SavepointState{
		undo_length:     f.undo.entries.len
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
		conn.drop_savepoint(stmt.name)

		// ISO/IEC 9075-2:2023, 17.5, <savepoint statement>, General Rules, 4
		mut savepoint := Savepoint{
			name:         stmt.name.clone()
			last_locator: conn.last_locator
		}
		for name, mut catalog in conn.catalogs {
			savepoint.catalogs[name.clone()] = catalog.storage.savepoint_state()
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
	last_locator := conn.savepoints[index].last_locator
	conn.drop_savepoints(index + 1)

	// ISO/IEC 9075-2:2023, 17.8, <rollback statement>, General Rules, 3.f
	conn.drop_locators(last_locator)

	for _, mut cursor in conn.cursors {
		if !cursor.hold {
			cursor.close(mut conn)
		}
	}
}

fn (mut catalog CatalogConnection) rollback_to(state SavepointState) ! {
	// If a table (T), schema (S), index (N), view (W) or function (K) changed,
	// vsql must load the schema again. vsql reads the entries by index, because
	// -autofree does not free the entries after vsql takes a slice of them (see
	// array.free).
	mut schema_changed := false
	for i in state.undo_length .. catalog.storage.undo.entries.len {
		if catalog.storage.undo.entries[i].obj.key[0] in [`T`, `S`, `N`, `W`, `K`] {
			schema_changed = true
			break
		}
	}

	catalog.storage.isolation_start()!
	catalog.storage.keep_undo_log()
	catalog.storage.btree.undo_to(state.undo_length)!
	catalog.storage.isolation_end()!
	catalog.storage.set_deferred_checks(state.deferred_checks)

	if schema_changed {
		catalog.storage.load_schema(catalog.catalog_name)!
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

	// A local and a copy, because -autofree does not free a call result that
	// only a field is read from.
	name := new_column_identifier(identifier.identifier)!
	return name.sub_entity_name.clone()
}

// With -autofree, this frees the contents of the savepoint.
fn (mut conn Connection) drop_savepoint(name string) {
	for i in 0 .. conn.savepoints.len {
		if conn.savepoints[i].name == name {
			conn.savepoints.delete(i)
			return
		}
	}
}

// drop_savepoints destroys the savepoint at index and all of the savepoints
// after it (see drop_savepoint).
@[manualfree]
fn (mut conn Connection) drop_savepoints(index int) {
	conn.savepoints.trim(index)
}

// drop_locators makes each locator after last not valid, and frees the value
// that it identifies (see new_locator).
fn (mut conn Connection) drop_locators(last i64) {
	if conn.locators.len == 0 {
		return
	}
	ids := conn.locators.keys()
	for id in ids {
		if id > last {
			// The assignment frees the value, but delete does not.
			conn.locators[id] = Value{}
			conn.locators.delete(id)
		}
	}
}
