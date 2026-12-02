module vsql

import time

// ISO/IEC 9075-2:2023, 18.3, <disconnect statement>
//
// This file contains DISCONNECT, which ends an SQL-connection.
//
// When vsql closes an SQL-connection, it does not report errors. Thus
// DISCONNECT never returns 01002 (disconnect error).
//
// ISO/IEC 9075-2:2023, 18.3, <disconnect statement>, General Rules, 8

struct DisconnectStatement {
	// connection_name is none for DEFAULT. It is not used for ALL or
	// CURRENT.
	connection_name ?ValueSpecification
	all             bool
	current         bool
}

fn (stmt DisconnectStatement) execute(mut a Agent, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// ISO/IEC 9075-2:2023, 18.3, <disconnect statement>, General Rules, 1 to 3 and 5
	mut l := []&Connection{}
	if stmt.all {
		l = a.all_connections()
	} else if stmt.current {
		if a.current == unsafe { nil } {
			return sqlstate_08003('CURRENT')
		}
		l << a.current
	} else {
		l << a.connection(stmt.connection_name)!
	}

	// ISO/IEC 9075-2:2023, 18.3, <disconnect statement>, General Rules, 6
	for conn in l {
		if conn.is_active() {
			return sqlstate_25001()
		}
	}

	// ISO/IEC 9075-2:2023, 18.3, <disconnect statement>, General Rules, 7 and 9
	for conn in l {
		a.disconnect(conn)
	}

	return new_result_msg('DISCONNECT', elapsed_parse, t.elapsed())
}

// disconnect_statement is a <disconnect statement>.
fn (mut p Parser) disconnect_statement() !Stmt {
	p.expect(token_disconnect)!
	if p.accept(token_default) {
		return Stmt(DisconnectStatement{})
	}
	if p.accept(token_all) {
		return Stmt(DisconnectStatement{
			all: true
		})
	}
	if p.accept(token_current) {
		return Stmt(DisconnectStatement{
			current: true
		})
	}

	return Stmt(DisconnectStatement{
		connection_name: p.simple_value_specification()!
	})
}
