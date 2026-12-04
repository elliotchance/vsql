module vsql

import time

// ISO/IEC 9075-2:2023, 14.4, <open statement>
//
// This file contains OPEN, which opens a cursor.

// OpenStatement is an <open statement>.
struct OpenStatement {
	name string
}

fn (stmt OpenStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	mut cursor := conn.cursor(stmt.name)!

	// ISO/IEC 9075-2:2023, 15.1, Effect of opening a cursor, General Rules, 2
	if cursor.is_open {
		return sqlstate_24000(stmt.name, 'cursor ${stmt.name} is already open')
	}

	if cursor.writes {
		conn.open_write_connection()!
	} else {
		conn.open_read_connection()!
	}
	defer {
		if cursor.writes {
			conn.release_write_connection()
		} else {
			conn.release_read_connection()
		}
	}

	// vsql finds the result when it opens the cursor (with the values of the
	// parameters of the DECLARE CURSOR). Then the cursor is before the first
	// row. The rows are a copy, so later changes to the table are not visible
	// through the cursor.
	//
	// ISO/IEC 9075-2:2023, 15.1, Effect of opening a cursor, General Rules, 5.a, 5.g and 5.h
	//
	// With -d vsql_arena, the rows are kept in an arena of the cursor's own
	// until it is closed (see kept_arena_begin and Cursor.close).
	h, paused := kept_arena_begin()
	mut plan := create_plan(cursor.query, cursor.params, mut conn) or {
		return conn.kept_arena_fail(h, paused, err)
	}
	rows := plan.execute([]Row{}) or { return conn.kept_arena_fail(h, paused, err) }
	cursor.rows = rows
	cursor.row_states = []CursorRowState{len: cursor.rows.len}
	cursor.columns = plan.columns()
	kept_arena_end(h, paused)
	cursor.rows_arena = h
	cursor.is_open = true
	cursor.isolation_level = conn.isolation_level
	cursor.position = -1
	cursor.on_row = false

	return new_result_msg('OPEN', elapsed_parse, t.elapsed())
}

fn (stmt OpenStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN OPEN')
}

// open_statement compiles an <open statement> in a module, after OPEN. The
// query gets the host parameters of the procedure. The first OPEN of the cursor
// allocates the CLI statement of the cursor.
fn (mut t ModuleTokens) open_statement(p ExternallyInvokedProcedure, cursors []ModuleCursor) !ModuleStatement {
	cursor := t.module_cursor(p, cursors)!
	if cursor.statement != '' {
		return t.dynamic_open_statement(p, cursor)
	}
	t.end_of_statement(p)!

	text_sql, references := rewrite_host_parameters(cursor.query, p)!
	b := bind_parameters(['connection', 'exec', 'cursor', 'open'], references, p)!
	hold := if cursor.hold { 1 } else { 0 }

	return ModuleStatement{b.sections, b.used, cursor.begin('OPEN', 53) + b.c +
		'  vsql_m_open_cursor(SQLSTATE, ${cursor.index}, ${c_string(cursor.sql_name)}, ${hold}, ${c_string(text_sql.trim_space())}, ${b.args()});\n'}
}

// open_statement is an <open statement>. Outside of a module or embedded SQL,
// it is not in the standard (V109-01).
fn (mut p Parser) open_statement() !Stmt {
	p.expect(token_open)!
	name := p.cursor_name()!
	p.flag(vsql_open_cursor)

	return Stmt(OpenStatement{name})
}
