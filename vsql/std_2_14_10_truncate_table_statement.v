module vsql

import time

// ISO/IEC 9075-2:2023, 14.10, <truncate table statement>
//
// This file contains TRUNCATE TABLE.

// TruncateTableStatement is a <truncate table statement>. It deletes all of the
// rows of a table, but it keeps the table, its definition and its indexes
// (which are empty). It is a data change, so a transaction can roll it back.
//
// CONTINUE IDENTITY is the default: the sequence of an identity column
// continues after the rows are deleted. RESTART IDENTITY restarts it with the
// START WITH value of the column.
struct TruncateTableStatement {
	table_name       Identifier
	restart_identity bool
}

fn (stmt TruncateTableStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	// The table must exist, and be a base table. A view is not a table, and a
	// table of the INFORMATION_SCHEMA is read-only.
	table_name := conn.resolve_table_identifier(stmt.table_name, false)!
	mut catalog := conn.catalog_for(table_name)
	table := catalog.storage.table(table_name.storage_id())

	// A table that a FOREIGN KEY references cannot be truncated, because the
	// FOREIGN KEY would reference a row that does not exist. That includes a
	// FOREIGN KEY of the table itself: SR 4 makes no exception for it, so the
	// error is 42601 (a Syntax Rule is a class 42 error).
	//
	// ISO/IEC 9075-2:2023, 14.10, <truncate table statement>, Syntax Rules, 4
	if catalog.storage.referencing_tables(table).len > 0 {
		return sqlstate_2bp01(table_name.str())
	}
	if table.foreign_keys.any(it.referenced_table.storage_id() == table.name.storage_id()) {
		return sqlstate_42601('FOREIGN KEY of ${table_name.str()} references the table itself')
	}

	rows := catalog.storage.read_existing_rows(table)!
	mut deleted := []Row{cap: rows.len}
	for row in rows {
		// Deleting a row also deletes its index entries and large values, so
		// each index is empty and correct after the TRUNCATE.
		mut before := row.for_storage()
		catalog.storage.delete_row(table_name.storage_id(), mut before)!
		deleted << before
	}

	if stmt.restart_identity {
		catalog.storage.restart_identity(table)!
	}

	conn.note_row_changes(table, rows, deleted.map(RowChange{ old: it, is_delete: true }),
		none)!

	// ISO/IEC 9075-2:2023, 14.10, <truncate table statement>, General Rules, 7
	if rows.len == 0 {
		conn.add_warning(sqlstate_02000())
	}

	return new_result_msg('TRUNCATE TABLE ${rows.len}', elapsed_parse, t.elapsed())
}

// restart_identity restarts the sequence of the identity column of t with its
// START WITH value, like ALTER SEQUENCE ... RESTART. It does not change the
// definition of the column.
//
// ISO/IEC 9075-2:2023, 14.10, <truncate table statement>
fn (mut f Storage) restart_identity(t Table) ! {
	if _ := t.identity_column() {
		mut sequence := f.identity_sequence(t)!
		// This is the current value of a restarted sequence, which wraps around
		// like add_i64: the next value is START WITH (see Sequence.next).
		sequence.current_value = i64(u64(sequence.start_value) - u64(sequence.increment_by))
		sequence.exhausted = false
		sequence.unused = true
		f.update_identity(t.id, sequence)!
	}
}

fn (stmt TruncateTableStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN TRUNCATE TABLE')
}

// truncate_table_statement is a <truncate table statement>. RESTART IDENTITY
// is flagged with F202.
fn (mut p Parser) truncate_table_statement() !Stmt {
	p.expect(token_truncate)!
	p.expect(token_table)!
	table_name := p.table_name()!
	mut restart_identity := false
	if p.accept(token_continue) {
		p.expect(token_identity)!
	} else if p.accept(token_restart) {
		p.expect(token_identity)!
		restart_identity = true
		p.flag('F202')
	}
	p.flag('F200')

	return Stmt(TruncateTableStatement{
		table_name:       table_name
		restart_identity: restart_identity
	})
}
