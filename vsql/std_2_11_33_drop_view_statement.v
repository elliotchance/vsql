module vsql

import time

// ISO/IEC 9075-2:2023, 11.33, <drop view statement>
//
// This file contains DROP VIEW.

// The standard requires CASCADE or RESTRICT. Without it, the behavior is
// RESTRICT. With RESTRICT, you cannot drop a view that a different view uses.
// CASCADE also drops those views (see dependent_views).
//
// ISO/IEC 9075-2:2023, 11.33, <drop view statement>, Syntax Rules, 5 and 5.a
// ISO/IEC 9075-2:2023, 11.33, <drop view statement>, General Rules, 3.b and 3.b.i
struct DropViewStatement {
	table_name Identifier
	behavior   string // CASCADE or RESTRICT
}

fn (stmt DropViewStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	name := conn.temporary_relation(stmt.table_name) or {
		conn.resolve_schema_identifier(stmt.table_name)!
	}
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)

	// ISO/IEC 9075-2:2023, 11.33, <drop view statement>, Syntax Rules, 1 and 2
	view, found := catalog.storage.find_view(name.storage_id())!
	if !found {
		if name.storage_id() in catalog.storage.tables {
			return sqlstate_42601('${name} is a table, not a view')
		}

		return sqlstate_42p01('view', name.str()) // view does not exist
	}

	dependents, procedures := conn.dependent_views(catalog, [name.storage_id()], [])!
	if (dependents.len > 0 || procedures.len > 0) && stmt.behavior == 'RESTRICT' {
		return sqlstate_2bp01(name.str())
	}
	for dependent in dependents {
		catalog.storage.delete_view(dependent)!
	}
	for procedure in procedures {
		catalog.storage.delete_sql_procedure(procedure)!
	}

	// ISO/IEC 9075-2:2023, 11.33, <drop view statement>, General Rules, 5
	catalog.storage.delete_view(view)!

	return new_result_msg('DROP VIEW 1', elapsed_parse, t.elapsed())
}

// dependent_views returns the views and SQL procedures of a catalog that use
// a table or view in tables, or a column in columns. See dependents.
//
// A view that uses a different view depends on it (ISO/IEC 9075-1:2023, 6.3.4,
// Descriptors), so a DROP of the used view also drops it. A DROP of a table or
// of a column of a table does the same, because it revokes the privileges that
// the view needs (ISO/IEC 9075-2:2023, 12.7, <revoke statement>). A procedure
// that reads the table or view is dropped too.
fn (mut conn Connection) dependent_views(catalog &CatalogConnection, tables []string, columns []string) !([]View, []SqlProcedure) {
	dependents := conn.dependents(catalog, tables, columns, [], [])!

	return dependents.views, dependents.procedures
}

fn (stmt DropViewStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP VIEW')
}

// drop_view_statement is a <drop view statement>. CASCADE is flagged with F032.
// Without a <drop behavior>, the behavior is RESTRICT (V119-01).
fn (mut p Parser) drop_view_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_view)!
	table_name := p.table_name()!
	behavior := p.optional_drop_behavior() or {
		p.flag(vsql_drop_view_behavior)
		'RESTRICT'
	}
	if behavior == 'CASCADE' {
		p.flag('F032')
	}

	return Stmt(DropViewStatement{
		table_name: table_name
		behavior:   behavior
	})
}
