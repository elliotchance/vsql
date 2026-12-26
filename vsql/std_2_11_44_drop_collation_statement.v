module vsql

import time

// ISO/IEC 9075-2:2023, 11.44, <drop collation statement>
//
// This file contains DROP COLLATION.

struct DropCollationStatement {
	name     Identifier
	behavior string // CASCADE or RESTRICT
}

fn (stmt DropCollationStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	name := conn.resolve_schema_identifier(stmt.name)!
	// ISO/IEC 9075-2:2023, 11.44, <drop collation statement>, Syntax Rules, 3
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)
	// ISO/IEC 9075-2:2023, 11.44, <drop collation statement>, Syntax Rules, 2
	collation := catalog.storage.collations[name.storage_id()] or {
		return sqlstate_42704('collation', name.str())
	}
	drop_collation(mut conn, mut catalog, collation, stmt.behavior)!

	return new_result_msg('DROP COLLATION 1', elapsed_parse, t.elapsed())
}

// drop_collation drops a collation. A view or a CHECK constraint that uses it
// is an error with RESTRICT. CASCADE drops them. Each column of the collation
// gets the default collation, so vsql writes its rows and indexes again (see
// replace_table_definition).
//
// ISO/IEC 9075-2:2023, 11.44, <drop collation statement>, Syntax Rules, 4.c and 4.d
// ISO/IEC 9075-2:2023, 11.44, <drop collation statement>, General Rules, 2 to 4
fn drop_collation(mut conn Connection, mut catalog CatalogConnection, collation CollationObject, behavior string) ! {
	mut views := []View{}
	for view in catalog.sorted_views()! {
		if sql_uses_collation(view.query, collation.name)! {
			views << view
		}
	}
	mut tables := []Table{}
	mut old_tables := []Table{}
	mut uses_check := false
	for _, table in catalog.storage.tables {
		mut checks := []CheckConstraintDefinition{}
		for check in table.check_constraints {
			if !sql_uses_collation(check.search_condition.pstr(no_params), collation.name)! {
				checks << check
			}
		}
		uses_check = uses_check || checks.len != table.check_constraints.len
		if checks.len != table.check_constraints.len
			|| table.columns.any(it.typ.collation.number() == collation.collation.number()) {
			old_tables << table
			// Assignments to the fields of a clone, and not a struct update,
			// because -autofree does not free the lists that the update
			// replaces.
			mut new_table := table.clone()
			$if autofree {
				unsafe { new_table.check_constraints.free() }
			}
			new_table.check_constraints = checks.clone()
			mut columns := []Column{cap: table.columns.len}
			for column in table.columns {
				if column.typ.collation.number() == collation.collation.number() {
					columns << Column{
						...column
						typ: Type{
							...column.typ
							collation: Collation(0)
						}
					}
				} else {
					columns << column
				}
			}
			$if autofree {
				unsafe { new_table.columns.free() }
			}
			new_table.columns = columns
			tables << new_table
		}
	}

	if behavior == 'RESTRICT' && (views.len > 0 || uses_check) {
		return sqlstate_2bp01(collation.name.str())
	}

	used := views.map(it.name.storage_id())
	for view in conn.dependent_views(catalog, used, [])! {
		catalog.storage.delete_view(view)!
	}
	for view in views {
		catalog.storage.delete_view(view)!
	}
	for i, table in tables {
		replace_table_definition(mut conn, mut catalog, old_tables[i], table)!
	}
	catalog.storage.delete_collation(collation)!
}

// sql_uses_collation is true when the SQL has a COLLATE of the collation (such
// as in a CAST). A collation without a schema is in INFORMATION_SCHEMA (see
// collation_name).
fn sql_uses_collation(text string, name Identifier) !bool {
	mut p := Parser{
		tokens: tokenize(text)!
		text:   text
	}
	for i in 0 .. p.tokens.len {
		p.pos = i
		if p.accept(token_collate) {
			found := p.collation_name() or { continue }
			if found.storage_id() == name.storage_id() {
				return true
			}
		}
	}

	return false
}

fn (stmt DropCollationStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP COLLATION')
}

// drop_collation_statement is a <drop collation statement>, which is flagged
// with F690 (and CASCADE with F032).
fn (mut p Parser) drop_collation_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_collation)!
	name := new_table_identifier(p.local_or_schema_qualified_name()!.identifier)!
	behavior := p.drop_behavior()!
	p.flag('F690')
	if behavior == 'CASCADE' {
		p.flag('F032')
	}

	return Stmt(DropCollationStatement{
		name:     name
		behavior: behavior
	})
}
