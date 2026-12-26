module vsql

import time

// ISO/IEC 9075-2:2023, 19.10, <set session collation statement>
//
// This file contains SET COLLATION and SET NO COLLATION, which set the
// SQL-session collation. It is the collation of a comparison of character
// strings without an explicit collation (see session_compare_collation).

// SetSessionCollationStatement is SET COLLATION (value is set) or SET NO
// COLLATION (value is none). Each collation is a collation of every character
// set (see collation_character_set), so a FOR clause does not change it.
struct SetSessionCollationStatement {
	value ?ValueSpecification
}

fn (stmt SetSessionCollationStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// Each collation is for every character set, so FOR does not change it.
	//
	// ISO/IEC 9075-2:2023, 19.10, <set session collation statement>, General Rules, 1.b.i.2 and 1.b.ii
	// ISO/IEC 9075-2:2023, 19.10, <set session collation statement>, General Rules, 2, 2.a and 2.b
	mut collation := Collation(0)
	if value := stmt.value {
		// A collation of a schema is in the catalog, so vsql reads the file.
		conn.open_read_connection()!
		defer {
			conn.release_read_connection()
		}

		mut c := Compiler{
			conn:   conn
			params: params
		}

		// ISO/IEC 9075-2:2023, 19.10, <set session collation statement>, Syntax Rules, 1
		// ISO/IEC 9075-2:2023, 19.10, <set session collation statement>, General Rules, 1
		name := session_name_value(mut conn, mut c, value, 'SET COLLATION')!
		collation = conn.session_collation_named(name)!
	}

	// A kept plan can use a key that has a different collation (see
	// key_condition), so vsql makes new plans.
	conn.session_collation = collation
	conn.plan_cache.epoch++

	return new_result_msg('SET COLLATION', elapsed_parse, t.elapsed())
}

// session_collation_named is the collation with the name in a SET COLLATION.
// The name is a <collation name>, so 'ucs_basic_ci' is UCS_BASIC_CI of
// INFORMATION_SCHEMA. A name that is not a collation is a 2H000 error.
//
// ISO/IEC 9075-2:2023, 19.10, <set session collation statement>, General Rules, 1.a
// ISO/IEC 9075-2:2023, 19.10, <set session collation statement>, General Rules, 1.b
fn (mut conn Connection) session_collation_named(value string) !Collation {
	parts := split_name_parts(value)
	if parts.len == 0 || parts.len > 2 {
		return sqlstate_2h000(value)
	}
	mut names := []string{}
	for part in parts {
		names << normalize_identifier(part) or {
			drop_error(err)
			return sqlstate_2h000(value)
		}
	}
	name := Identifier{
		schema_name: if names.len == 2 { names[0] } else { 'INFORMATION_SCHEMA' }
		entity_name: names.last()
	}
	if name.schema_name == 'INFORMATION_SCHEMA' {
		return builtin_collation(name) or {
			drop_error(err)
			return sqlstate_2h000(value)
		}
	}

	return conn.catalog().storage.resolve_collation(new_collation(name, collation_unresolved)) or {
		drop_error(err)
		return sqlstate_2h000(value)
	}
}

// session_compare_collation is the collation of a comparison that has the
// collation c from its operands (see runtime_collation). An explicit collation
// is used before the SQL-session collation, if there is one.
//
// ISO/IEC 9075-2:2023, 9.15, Collation determination, Syntax Rules, 4.c
fn session_compare_collation(c Collation, session Collation) Collation {
	if c.is_explicit() || session == 0 {
		return c
	}

	return session
}

fn (stmt SetSessionCollationStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN SET COLLATION')
}

// set_session_collation_statement is a <set session collation statement>,
// which is flagged with F693.
//
// ISO/IEC 9075-2:2023, 19.10, <set session collation statement>, Conformance Rules, 1
fn (mut p Parser) set_session_collation_statement() !Stmt {
	p.expect(token_set)!
	no := p.accept(token_no)
	p.expect(token_collation)!
	p.flag('F693')
	// Not an if expression, because -autofree does not free the value of one.
	mut value := ?ValueSpecification(none)
	if !no {
		specification := p.value_specification()!
		value = specification
	}

	// ISO/IEC 9075-2:2023, 19.10, <set session collation statement>, General Rules, 1.b.i
	if p.accept(token_for) {
		p.collation_character_set()!
		for p.accept(token_operator_comma) {
			p.collation_character_set()!
		}
	}

	return Stmt(SetSessionCollationStatement{value})
}
