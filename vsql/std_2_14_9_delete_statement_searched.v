module vsql

import time

// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>
//
// This file contains DELETE ... WHERE, which deletes the rows of a table.

struct DeleteStatementSearched {
	table_name Identifier
	// correlation_name is empty if there isn't one.
	correlation_name Identifier
	where            ?BooleanValueExpression
	// current_of is the cursor of a positioned DELETE, which only deletes its
	// current row (see DeleteStatementPositioned).
	current_of ?&Cursor
}

fn (stmt DeleteStatementSearched) explain(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut plan := create_plan(stmt, params, mut conn)!

	return plan.explain(elapsed_parse)
}

fn (stmt DeleteStatementSearched) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	// The rows of a view are deleted from its base table.
	//
	// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>, General Rules, 8.b
	// ISO/IEC 9075-2:2023, 15.10, Effect of deleting some rows from a viewed table
	target, is_view := conn.view_target(stmt.table_name, params)!
	mut table_name := if is_view {
		target.table
	} else {
		conn.resolve_table_identifier(stmt.table_name, false)!
	}
	mut catalog := conn.catalog_for(table_name)
	mut plan := create_plan(stmt, params, mut conn)!
	mut rows := current_rows(plan.execute([]Row{})!, stmt.current_of)
	if is_view {
		rows = conn.base_rows(target, rows)!
	}

	// The rows where the search condition is true are deleted. A positioned
	// DELETE only deletes the current row of its cursor.
	//
	// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>, General Rules, 5, 6.b and 8.a
	// ISO/IEC 9075-2:2023, 15.8, Effect of deleting rows from base tables, General Rules, 8
	// ISO/IEC 9075-2:2023, 15.6, Effect of a positioned delete, General Rules, 11.a
	// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 16.b
	mut deleted := []Row{}
	for row in rows {
		// for_storage() here is important because it will strip the qualified
		// identifiers down to just their names used in storage.
		mut before := row.for_storage()
		catalog.storage.delete_row(table_name.storage_id(), mut before)!
		deleted << before
	}

	// A FOREIGN KEY is checked once all of the rows have been deleted, so a
	// DELETE can include rows that reference each other.
	table := catalog.storage.table(table_name.storage_id())
	changes := deleted.map(RowChange{ old: it, is_delete: true })
	apply_referential_actions(mut conn, mut catalog.storage, table, changes)!
	conn.note_row_changes(table, rows, changes, stmt.current_of)!

	// A positioned DELETE of a row that has already been deleted isn't no data.
	//
	// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>, General Rules, 10
	if rows.len == 0 && stmt.current_of == none {
		conn.add_warning(sqlstate_02000())
	}

	return new_result_msg('DELETE ${rows.len}', elapsed_parse, t.elapsed())
}

// delete_statement_searched is a <delete statement: searched>, or a <delete
// statement: positioned> (V102-01) if its WHERE is CURRENT OF a cursor.
fn (mut p Parser) delete_statement_searched() !Stmt {
	p.expect(token_delete)!
	p.expect(token_from)!
	table_name := p.table_name()!
	correlation_name := p.target_correlation_name()!
	if !p.accept(token_where) {
		return Stmt(DeleteStatementSearched{table_name, correlation_name, none, none})
	}
	if p.accept(token_current) {
		p.expect(token_of)!
		p.flag(vsql_delete_positioned)
		return Stmt(DeleteStatementPositioned{table_name, correlation_name, p.cursor_name()!})
	}

	return Stmt(DeleteStatementSearched{table_name, correlation_name, p.search_condition()!, none})
}
