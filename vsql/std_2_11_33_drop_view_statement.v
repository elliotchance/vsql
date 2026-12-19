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

	name := conn.resolve_schema_identifier(stmt.table_name)!
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)

	// ISO/IEC 9075-2:2023, 11.33, <drop view statement>, Syntax Rules, 1 and 2
	// A local, because -autofree does not free a call result that is a map
	// key or an element of an array literal.
	view_id := name.storage_id()
	view := catalog.storage.views[view_id] or {
		if view_id in catalog.storage.tables {
			return sqlstate_42601('${name} is a table, not a view')
		}

		return sqlstate_42p01('view', name.str()) // view does not exist
	}

	dependents := conn.dependent_views(catalog, [view_id], [])
	if dependents.len > 0 && stmt.behavior == 'RESTRICT' {
		return sqlstate_2bp01(name.str())
	}
	for dependent in dependents {
		catalog.storage.delete_view(dependent)!
	}

	// ISO/IEC 9075-2:2023, 11.33, <drop view statement>, General Rules, 5
	catalog.storage.delete_view(view)!

	return new_result_msg('DROP VIEW 1', elapsed_parse, t.elapsed())
}

// dependent_views returns the views of a catalog that use one of the tables or
// views in tables, or one of the columns in columns (each by its storage_id,
// see ViewUsage). It also returns the views that use those views, and so on. A
// view that vsql cannot read does not use anything. vsql finds the views before
// it drops anything, because it cannot read a view after the objects that it
// uses are gone.
//
// A view that uses a different view depends on it (ISO/IEC 9075-1:2023, 6.3.4,
// Descriptors), so a DROP of the used view also drops it. A DROP of a table or
// of a column of a table does the same, because it revokes the privileges that
// the view needs (ISO/IEC 9075-2:2023, 12.7, <revoke statement>).
fn (mut conn Connection) dependent_views(catalog &CatalogConnection, tables []string, columns []string) []View {
	views := catalog.sorted_views()
	mut usages := map[string]ViewUsage{}
	for view in views {
		if usage := conn.view_usage_of(catalog.catalog_name, view) {
			usages[view.name.storage_id()] = usage
		}
	}

	mut used := tables.clone()
	mut dependents := []View{}
	mut found := true
	for found {
		found = false
		for view in views {
			id := view.name.storage_id()
			usage := usages[id] or { continue }
			if id !in used && (has_storage_id_in(usage.tables, used)
				|| has_storage_id_in(usage.columns, columns)) {
				used << id
				dependents << view
				found = true
			}
		}
	}

	return dependents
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

// has_storage_id_in is true if the storage_id of one of names is in ids. It is
// manualfree, because -autofree does not free a call result in the condition
// of any().
@[manualfree]
fn has_storage_id_in(names []Identifier, ids []string) bool {
	for i in 0 .. names.len {
		id := names[i].storage_id()
		found := id in ids
		$if autofree {
			$if !vsql_arena ? {
				unsafe { id.free() }
			}
		}
		if found {
			return true
		}
	}
	return false
}
