module vsql

import time

// ISO/IEC 9075-2:2023, 14.6, <close statement>
//
// This file contains CLOSE, which closes a cursor.

// CloseStatement is a <close statement>.
struct CloseStatement {
	name string
}

fn (stmt CloseStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	mut cursor := conn.open_cursor(stmt.name)!
	cursor.close(mut conn)

	return new_result_msg('CLOSE', elapsed_parse, t.elapsed())
}

fn (stmt CloseStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CLOSE')
}

// close_statement compiles a <close statement> in a module, after CLOSE.
fn (mut t ModuleTokens) close_statement(p ExternallyInvokedProcedure, cursors []ModuleCursor) !ModuleStatement {
	cursor := t.module_cursor(p, cursors)!
	t.end_of_statement(p)!

	// A <dynamic close statement> closes a dynamic cursor.
	//
	// ISO/IEC 9075-2:2023, 20.22, <dynamic close statement>, Syntax Rules, 1
	// ISO/IEC 9075-2:2023, 20.22, <dynamic close statement>, General Rules, 1 to 3
	command := if cursor.statement == '' {
		cursor.begin('CLOSE CURSOR', 9)
	} else {
		cursor.begin('DYNAMIC CLOSE', 37)
	}

	return ModuleStatement{['connection', 'cursor', 'close'], [], command +
		'  vsql_m_close_cursor(SQLSTATE, ${cursor.index});\n'}
}

// close_statement is a <close statement>. Outside of a module or embedded SQL,
// it is not in the standard (V111-01).
fn (mut p Parser) close_statement() !Stmt {
	p.expect(token_close)!
	name := p.cursor_name()!
	p.flag(vsql_close_cursor)

	return Stmt(CloseStatement{name})
}
