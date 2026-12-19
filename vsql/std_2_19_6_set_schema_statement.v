module vsql

import time

// ISO/IEC 9075-2:2023, 19.6, <set schema statement>
//
// This file contains SET SCHEMA, which sets the default schema of the
// SQL-session for a <schema qualified name> without a schema.

struct SetSchemaStatement {
	schema_name ValueSpecification
}

fn (stmt SetSchemaStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// This does not need a write connection to the file. But vsql knows the
	// schemas only after it reads the file.
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	mut c := Compiler{
		conn:   conn
		params: params
	}

	// ISO/IEC 9075-2:2023, 19.6, <set schema statement>, Syntax Rules, 1
	// ISO/IEC 9075-2:2023, 19.6, <set schema statement>, General Rules, 1
	value := session_name_value(mut conn, mut c, stmt.schema_name, 'SET SCHEMA')!

	// The value is a <schema name>, so 'foo' is the regular identifier FOO, and
	// '"foo"' is needed for a lower case name. It can have a catalog name.
	//
	// ISO/IEC 9075-2:2023, 19.6, <set schema statement>, General Rules, 2
	parts := split_name_parts(value)
	if parts.len > 2 {
		return sqlstate_3f000(value)
	}
	// A local, because -autofree copies the element for the argument, and
	// does not free the copy.
	last_part := parts.last()
	new_schema := normalize_identifier(last_part) or { return sqlstate_3f000(value) }
	new_catalog := if parts.len == 2 {
		conn.catalog_named(parts[0]) or { return sqlstate_3d000(parts[0]) }
	} else {
		conn.current_catalog
	}

	// The schema must exist in that catalog.
	//
	// ISO/IEC 9075-2:2023, 19.6, <set schema statement>, General Rules, 3.a
	catalog := conn.catalogs[new_catalog] or { return sqlstate_3d000(new_catalog) }
	if new_schema !in catalog.storage.schemas && new_schema !in system_schema_names {
		return sqlstate_3f000(new_schema) // schema does not exist
	}

	// ISO/IEC 9075-2:2023, 19.6, <set schema statement>, General Rules, 3.b
	conn.set_current_names(new_catalog, new_schema)

	return new_result_msg('SET SCHEMA 1', elapsed_parse, t.elapsed())
}

fn (stmt SetSchemaStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN SET SCHEMA')
}

// split_name_parts splits a name at each period that is not in a delimited
// identifier. It does not check or change the parts.
fn split_name_parts(s string) []string {
	mut parts := []string{}
	mut start := 0
	mut is_delimited := false
	for i, c in s {
		if c == `"` {
			is_delimited = !is_delimited
		} else if c == `.` && !is_delimited {
			// A copy, so that -autofree knows that the caller owns the parts
			// (https://github.com/vlang/v/issues/35119).
			parts << s[start..i].clone()
			start = i + 1
		}
	}
	parts << s[start..].clone()

	return parts
}

// set_schema_statement is a <set schema statement>, which is flagged with F761.
fn (mut p Parser) set_schema_statement() !Stmt {
	p.expect(token_set)!
	p.expect(token_schema)!
	p.flag('F761')

	return Stmt(SetSchemaStatement{p.value_specification()!})
}
