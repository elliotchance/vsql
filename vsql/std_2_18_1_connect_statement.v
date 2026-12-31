module vsql

import time

// ISO/IEC 9075-2:2023, 18.1, <connect statement>
//
// This file contains CONNECT, which starts an SQL-session.
//
// The <SQL-server name> is the path of a database file, or ":memory:". DEFAULT
// is the default SQL-server of the Agent. vsql checks the
// <connection user name>, but does not use it, so there is no implicit user
// name.
//
// ISO/IEC 9075-2:2023, 18.1, <connect statement>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 18.1, <connect statement>, General Rules, 8.a and 8.b
//
// The concepts are in:
//
// ISO/IEC 9075-2:2023, 4.44, SQL-connections
// ISO/IEC 9075-2:2023, 4.45, SQL-sessions

struct ConnectStatement {
	// target is none for DEFAULT.
	target ?ConnectionTarget
}

struct ConnectionTarget {
	server_name          ValueSpecification
	connection_name      ?ValueSpecification
	connection_user_name ?ValueSpecification
}

fn (stmt ConnectStatement) execute(mut a Agent, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// Each SQL-connection is to a different SQL-server, and an SQL-transaction
	// can have a branch on each of them (T262). Thus a CONNECT can occur while
	// the SQL-transaction is active.
	//
	// ISO/IEC 9075-2:2023, 18.1, <connect statement>, General Rules, 1

	target := stmt.target or {
		// ISO/IEC 9075-2:2023, 18.1, <connect statement>, General Rules, 7 and 8.a
		if a.default_connection != unsafe { nil } {
			return sqlstate_08002('DEFAULT')
		}
		a.default_connection = a.open_default() or { return sqlstate_08001(err.msg()) }
		a.current = a.default_connection

		return new_result_msg('CONNECT', elapsed_parse, t.elapsed())
	}

	// There are no other limits on the user name.
	//
	// ISO/IEC 9075-2:2023, 18.1, <connect statement>, General Rules, 2 to 5
	if user_name := target.connection_user_name {
		v := connection_string(user_name)!.trim(' ')
		normalize_identifier(v) or { return sqlstate_28000(v) }
	}

	// ISO/IEC 9075-2:2023, 18.1, <connect statement>, General Rules, 6 and 7
	name := target.connection_name or { target.server_name }
	cn := connection_name(name)!
	if cn in a.connections {
		return sqlstate_08002(cn)
	}

	// If the CONNECT fails, the current SQL-connection does not change (NOTE
	// 719).
	//
	// ISO/IEC 9075-2:2023, 18.1, <connect statement>, General Rules, 8.b, 9.b and 10
	conn := open_database(connection_string(target.server_name)!, a.connection_options()) or {
		return sqlstate_08001(err.msg())
	}
	a.connections[cn] = conn
	a.current = conn

	return new_result_msg('CONNECT', elapsed_parse, t.elapsed())
}

// connection_string is the value of a <simple value specification> in a
// connection statement. In direct SQL, it can only be a literal.
//
// vsql does not make sure that the value is a character string of a maximum of
// 128 octets (ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Syntax Rules,
// 23). Thus an <SQL-server name> can be a longer path.
fn connection_string(spec ValueSpecification) !string {
	if spec is Value {
		return spec.str()
	}

	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, Syntax Rules, 1
	return sqlstate_42601('a direct SQL statement cannot contain a parameter')
}

// connection_name is the name of an SQL-connection, the same as an identifier,
// without the spaces at the start and end (ISO/IEC 9075-2:2023, 4.44).
fn connection_name(spec ValueSpecification) !string {
	cn := connection_string(spec)!.trim(' ')

	return normalize_identifier(cn) or { return sqlstate_2e000(cn) }
}

// normalize_identifier returns the name of an <identifier>, which is upper case
// for a regular identifier. It returns an error if s is not one identifier.
fn normalize_identifier(s string) !string {
	tokens := tokenize(s)!
	if tokens.len != 1 || s.contains(';') {
		return error('not an identifier')
	}

	if tokens[0].token == token_literal_identifier {
		identifier := tokens[0].identifier(s)
		if identifier.starts_with('"') {
			return identifier[1..identifier.len - 1].replace('""', '"')
		}

		return upper_case_identifier(identifier)
	}

	// A non-reserved word is a regular identifier, but a reserved word is not
	// (5.2, Syntax Rule 26).
	if tokens[0].token >= token_a && tokens[0].token <= token_zone {
		return tokens[0].string_value()
	}

	return error('not an identifier')
}

// connect_statement is a <connect statement>.
fn (mut p Parser) connect_statement() !Stmt {
	p.expect(token_connect)!
	p.expect(token_to)!
	if p.accept(token_default) {
		return Stmt(ConnectStatement{})
	}
	server_name := p.simple_value_specification()!
	mut connection_name := ?ValueSpecification(none)
	if p.accept(token_as) {
		connection_name = p.simple_value_specification()!
	}
	mut user_name := ?ValueSpecification(none)
	if p.accept(token_user) {
		user_name = p.simple_value_specification()!
	}

	return Stmt(ConnectStatement{ConnectionTarget{
		server_name:          server_name
		connection_name:      connection_name
		connection_user_name: user_name
	}})
}
