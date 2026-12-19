module vsql

import time

// ISO/IEC 9075-2:2023, 11.31, <drop table statement>
//
// This file contains DROP TABLE.

// The standard requires CASCADE or RESTRICT. Without it, the behavior is
// RESTRICT. With RESTRICT, you cannot drop a table that a FOREIGN KEY of a
// different table references, or that a view uses. CASCADE drops those
// FOREIGN KEYs and views (see dependent_views). A REVOKE of the privileges on
// the table has the same effect.
//
// ISO/IEC 9075-2:2023, 11.31, <drop table statement>, Syntax Rules, 7.a and 7.d
// ISO/IEC 9075-2:2023, 11.31, <drop table statement>, General Rules, 3
struct DropTableStatement {
	table_name Identifier
	behavior   string // CASCADE or RESTRICT
	if_exists  bool   // V104-02, a table that does not exist is not an error
}

fn (stmt DropTableStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	// The table must exist, and be a base table (not a table of the
	// INFORMATION_SCHEMA).
	//
	// ISO/IEC 9075-2:2023, 11.31, <drop table statement>, Syntax Rules, 2 and 3
	table_name := conn.resolve_table_identifier(stmt.table_name, false) or {
		// A table cannot be in a schema that does not exist. Other errors (such
		// as a read-only table, or a catalog that does not exist) are the same
		// as without IF EXISTS.
		if stmt.if_exists && (err is SQLState42P01 || err is SQLState3F000) {
			unsafe { free_error(err) }
			return new_result_msg('DROP TABLE 0', elapsed_parse, t.elapsed())
		}

		return err
	}
	mut catalog := conn.catalog_for(table_name)
	// Locals, because -autofree does not free a call result that is an
	// argument or an element of an array literal.
	table_id := table_name.storage_id()
	ids := [table_id]
	table := catalog.storage.table(table_id)
	dependents := conn.dependent_views(catalog, ids, [])
	if stmt.behavior == 'RESTRICT'
		&& (catalog.storage.referencing_tables(table).len > 0 || dependents.len > 0) {
		return sqlstate_2bp01(table_name.str())
	}
	catalog.storage.drop_foreign_keys_referencing(ids)!
	for dependent in dependents {
		catalog.storage.delete_view(dependent)!
	}

	// ISO/IEC 9075-2:2023, 11.31, <drop table statement>, General Rules, 6
	//
	// The table is read again, because dropping a foreign key of the table
	// itself changes it.
	dropped := catalog.storage.table(table_id)
	catalog.storage.delete_table(table_id, dropped.tid)!

	return new_result_msg('DROP TABLE 1', elapsed_parse, t.elapsed())
}

fn (stmt DropTableStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP TABLE')
}

// drop_table_statement is a <drop table statement>. CASCADE is flagged with
// F032. Without a <drop behavior>, the behavior is RESTRICT (V104-01). IF
// EXISTS is not in the standard (V104-02).
fn (mut p Parser) drop_table_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_table)!
	if_exists := p.if_exists()
	if if_exists {
		p.flag(vsql_drop_table_if_exists)
	}
	table_name := p.table_name()!
	behavior := p.optional_drop_behavior() or {
		p.flag(vsql_drop_table_behavior)
		'RESTRICT'
	}
	if behavior == 'CASCADE' {
		p.flag('F032')
	}

	return Stmt(DropTableStatement{
		table_name: table_name
		behavior:   behavior
		if_exists:  if_exists
	})
}
