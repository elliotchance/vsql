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

	name := conn.temporary_object(`O`, stmt.name) or {
		conn.resolve_schema_identifier(stmt.name)!
	}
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

// drop_collation drops a collation. A view, an SQL function, a procedure or a
// CHECK constraint that uses it is an error with RESTRICT. CASCADE drops them.
// Each column of the collation gets the default collation, so vsql writes its
// rows and indexes again (see replace_table_definition).
//
// A table or a domain that calls one of the functions is an error, also with
// CASCADE (see check_no_table_calls).
//
// ISO/IEC 9075-2:2023, 11.44, <drop collation statement>, Syntax Rules, 4.c, 4.d and 4.e
// ISO/IEC 9075-2:2023, 11.44, <drop collation statement>, General Rules, 2 to 4
fn drop_collation(mut conn Connection, mut catalog CatalogConnection, collation CollationObject, behavior string) ! {
	mut views := []View{}
	for view in catalog.sorted_views()! {
		if sql_uses_collation(view.query, collation.name)! {
			views << view
		}
	}
	mut functions := []SqlFunction{}
	for function in catalog.storage.all_sql_functions(catalog.catalog_name)! {
		if sql_uses_collation(function.bytes().bytestr(), collation.name)! {
			functions << function
		}
	}
	mut procedures := []SqlProcedure{}
	for procedure in catalog.storage.all_sql_procedures(catalog.catalog_name)! {
		if sql_uses_collation(procedure.bytes().bytestr(), collation.name)! {
			procedures << procedure
		}
	}
	mut tables := []Table{}
	mut old_tables := []Table{}
	mut uses_check := false
	for _, table in catalog.storage.tables {
		mut checks := []CheckConstraintDefinition{}
		for check in table.check_constraints {
			if !sql_uses_collation(check.search_condition.pstr(map[string]Value{}), collation.name)! {
				checks << check
			}
		}
		uses_check = uses_check || checks.len != table.check_constraints.len
		if checks.len != table.check_constraints.len
			|| table.columns.any(it.typ.collation.number() == collation.collation.number()) {
			old_tables << table
			tables << Table{
				...table
				check_constraints: checks
				columns:           table.columns.map(Column{
					...it
					typ: Type{
						...it.typ
						collation: if it.typ.collation.number() == collation.collation.number() {
							Collation(0)
						} else {
							it.typ.collation
						}
					}
				})
			}
		}
	}

	if behavior == 'RESTRICT'
		&& (views.len > 0 || functions.len > 0 || procedures.len > 0 || uses_check) {
		return sqlstate_2bp01(collation.name.str())
	}

	used := views.map(it.name.storage_id())
	mut used_routines := functions.map(it.routine_id())
	used_routines << procedures.map(it.routine_id())
	dependents := conn.dependents(catalog, used, [], used_routines, [])!
	views << dependents.views
	functions << dependents.functions
	if functions.len > 0 {
		conn.check_no_table_calls(catalog, functions[0].name, functions.map(it.routine_id()),
			dependents.cast_names(), [], '')!
	}
	procedures << dependents.procedures.filter(it.name !in procedures.map(it.name))
	for procedure in procedures {
		catalog.storage.delete_sql_procedure(procedure)!
	}
	for view in views {
		catalog.storage.delete_view(view)!
	}
	for function in functions {
		catalog.storage.delete_sql_function(function)!
	}
	for cast in dependents.casts {
		catalog.storage.delete_user_defined_cast(cast)!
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
