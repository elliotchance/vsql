module vsql

import time

// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>
//
// This file contains DROP SCHEMA.

struct DropSchemaStatement {
	schema_name Identifier
	behavior    string // CASCADE or RESTRICT
	if_exists   bool   // V102-01, a schema that does not exist is not an error
}

fn (stmt DropSchemaStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut catalog := conn.catalog_for(conn.resolve_catalog_identifier(stmt.schema_name)!)
	schema_name := stmt.schema_name.schema_name
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, Syntax Rules, 3
	check_writable_schema(stmt.schema_name)!

	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, Syntax Rules, 2
	if schema_name !in catalog.storage.schemas {
		if stmt.if_exists {
			return new_result_msg('DROP SCHEMA 0', elapsed_parse, t.elapsed())
		}

		return sqlstate_3f000(schema_name) // schema does not exist
	}

	// Find all dependencies. A schema can only contain tables, views,
	// sequences, collations, character sets, translations and functions.
	// RESTRICT checks only for these objects.
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, Syntax Rules, 4.d, 4.g, 4.i, 4.l and 4.n
	mut table_names := []string{}
	for table_name, table in catalog.storage.tables {
		if table.name.schema_name == schema_name {
			table_names << table_name
		}
	}

	mut sequences := []Sequence{}
	for sequence in catalog.storage.sequences()! {
		if sequence.name.schema_name == schema_name {
			sequences << sequence
		}
	}

	mut domains := []Domain{}
	for domain in catalog.storage.all_domains() {
		if domain.name.schema_name == schema_name {
			domains << domain
		}
	}

	mut distinct_types := []DistinctType{}
	for typ in catalog.storage.all_distinct_types() {
		if typ.name.schema_name == schema_name {
			distinct_types << typ
		}
	}

	mut views := []View{}
	for _, view in catalog.storage.all_views()! {
		if view.name.schema_name == schema_name {
			views << view
		}
	}

	mut collations := []CollationObject{}
	for _, collation in catalog.storage.collations {
		if collation.name.schema_name == schema_name {
			collations << collation
		}
	}

	character_sets := catalog.storage.character_sets()!.filter(it.name.schema_name == schema_name)
	translations := catalog.storage.translations()!.filter(it.name.schema_name == schema_name)

	functions := catalog.storage.all_sql_functions(catalog.catalog_name)!.filter(it.name.schema_name == schema_name)

	if stmt.behavior == 'RESTRICT' && (table_names.len > 0 || sequences.len > 0
		|| domains.len > 0 || views.len > 0 || collations.len > 0 || character_sets.len > 0
		|| translations.len > 0 || functions.len > 0 || distinct_types.len > 0) {
		return sqlstate_2bp01(schema_name)
	}

	if functions.len > 0 {
		mut routines := functions.map(it.routine_id())
		_, callers := conn.dependents(catalog, [], [], routines)!
		routines << callers.map(it.routine_id())
		conn.check_no_table_calls(catalog, functions[0].name, routines, table_names)!
	}

	// Each table is dropped like a DROP TABLE CASCADE, so the FOREIGN KEYs of
	// the tables in other schemas that reference the tables are dropped. Then
	// each sequence and the schema itself are dropped.
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, General Rules, 1.b, 12.b and 13
	catalog.storage.drop_foreign_keys_referencing(table_names)!

	// A view or function in another schema that uses a table, view or function
	// of the schema is dropped too, like DROP VIEW CASCADE and DROP FUNCTION
	// CASCADE.
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, General Rules, 2, 2.a, 2.b and 10
	mut used := table_names.clone()
	used << views.map(it.name.storage_id())
	dependent_views, dependent_functions := conn.dependents(catalog, used, [], functions.map(it.routine_id()))!
	for dependent in dependent_views {
		catalog.storage.delete_view(dependent)!
	}
	for dependent in dependent_functions {
		if dependent.name.schema_name != schema_name {
			catalog.storage.delete_sql_function(dependent)!
		}
	}

	for table_name in table_names {
		catalog.storage.delete_table(table_name, catalog.storage.table(table_name).tid)!
	}

	for view in views {
		catalog.storage.delete_view(view)!
	}

	for sequence in sequences {
		catalog.storage.delete_sequence(sequence.name, sequence.tid)!
	}

	for function in functions {
		catalog.storage.delete_sql_function(function)!
	}

	// A collation is dropped like a DROP COLLATION CASCADE. Thus, the columns
	// of the collation in other schemas get the default collation.
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, General Rules, 5
	for collation in collations {
		drop_collation(mut conn, mut catalog, collation, 'CASCADE')!
	}

	// Each translation, and then each character set, is dropped like a DROP
	// TRANSLATION and a DROP CHARACTER SET, which fail if an object in another
	// schema uses it.
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, General Rules, 6, 6.a and 6.b
	for translation in translations {
		drop_translation(mut catalog, translation)!
	}
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, General Rules, 7, 7.a and 7.b
	for character_set in character_sets {
		conn.drop_character_set(mut catalog, character_set, schema_name)!
	}

	for domain in domains {
		drop_domain(mut catalog, domain.name, stmt.behavior)!
	}

	for typ in distinct_types {
		drop_distinct_type(mut conn, mut catalog, typ.name, stmt.behavior)!
	}

	catalog.storage.delete_schema(schema_name, catalog.storage.schemas[schema_name].tid)!

	return new_result_msg('DROP SCHEMA 1', elapsed_parse, t.elapsed())
}

fn (stmt DropSchemaStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP SCHEMA')
}

// drop_schema_statement is a <drop schema statement>, which is flagged with
// F381 (and CASCADE with F032). IF EXISTS is not in the standard (V102-01).
fn (mut p Parser) drop_schema_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_schema)!
	if_exists := p.if_exists()
	if if_exists {
		p.flag(vsql_drop_schema_if_exists)
	}
	schema_name := p.schema_name()!
	behavior := p.drop_behavior()!
	p.flag('F381')
	if behavior == 'CASCADE' {
		p.flag('F032')
	}

	return Stmt(DropSchemaStatement{
		schema_name: schema_name
		behavior:    behavior
		if_exists:   if_exists
	})
}

// drop_behavior is a <drop behavior>: CASCADE or RESTRICT.
fn (mut p Parser) drop_behavior() !string {
	behavior := p.optional_drop_behavior() or { return unhandled() }

	return behavior
}

// optional_drop_behavior is a <drop behavior>, or none if the SQL does not
// have one.
fn (mut p Parser) optional_drop_behavior() ?string {
	if p.accept(token_cascade) {
		return 'CASCADE'
	}
	if p.accept(token_restrict) {
		return 'RESTRICT'
	}

	return none
}
