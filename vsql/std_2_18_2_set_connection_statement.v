module vsql

import time

// ISO/IEC 9075-2:2023, 18.2, <set connection statement>
//
// This file contains SET CONNECTION, which selects the current SQL-connection.

struct SetConnectionStatement {
	// connection_name is none for DEFAULT.
	connection_name ?ValueSpecification
}

fn (stmt SetConnectionStatement) execute(mut a Agent, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// An SQL-transaction can have a branch on each SQL-connection (T262). Thus
	// SET CONNECTION can change the connection while the SQL-transaction is
	// active.
	//
	// ISO/IEC 9075-2:2023, 18.2, <set connection statement>, General Rules, 1

	// ISO/IEC 9075-2:2023, 18.2, <set connection statement>, General Rules, 2, 4 and 5
	a.current = a.connection(stmt.connection_name)!

	return new_result_msg('SET CONNECTION', elapsed_parse, t.elapsed())
}

// connection is the SQL-connection of a <connection object>, which is a
// <connection name>, or none for DEFAULT.
//
// ISO/IEC 9075-2:2023, 18.2, <set connection statement>, General Rules, 2.a and 2.b
// ISO/IEC 9075-2:2023, 18.3, <disconnect statement>, General Rules, 1 and 2
fn (a Agent) connection(object ?ValueSpecification) !&Connection {
	name := object or {
		if a.default_connection == unsafe { nil } {
			return sqlstate_08003('DEFAULT')
		}

		return a.default_connection
	}

	cn := connection_name(name)!

	return a.connections[cn] or { return sqlstate_08003(cn) }
}

// set_connection_statement is a <set connection statement>.
fn (mut p Parser) set_connection_statement() !Stmt {
	p.expect(token_set)!
	p.expect(token_connection)!
	if p.accept(token_default) {
		return Stmt(SetConnectionStatement{})
	}

	return Stmt(SetConnectionStatement{p.simple_value_specification()!})
}
