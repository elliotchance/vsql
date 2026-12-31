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

	identifier := conn.resolve_catalog_identifier(stmt.schema_name)!
	mut catalog := conn.catalog_for(identifier)
	schema_name := stmt.schema_name.schema_name
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, Syntax Rules, 3
	check_writable_schema(stmt.schema_name)!

	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, Syntax Rules, 2
	is_permanent := schema_name in catalog.storage.schemas
	if !is_permanent && !conn.is_temporary_schema(identifier) {
		if stmt.if_exists {
			return new_result_msg('DROP SCHEMA 0', elapsed_parse, t.elapsed())
		}

		return sqlstate_3f000(schema_name) // schema does not exist
	}

	if is_permanent {
		catalog.temporary_names.check_schema(schema_name)!
	}

	// The connection can have temporary objects in the schema. Only they can
	// depend on the permanent objects, so they are first.
	mut parts := []SchemaObjects{}
	if mut temporary := conn.temporary_catalog(stmt.schema_name) {
		if schema_name in temporary.storage.schemas {
			parts << conn.schema_objects(mut temporary, schema_name)!
		}
	}
	if is_permanent {
		parts << conn.schema_objects(mut catalog, schema_name)!
	}

	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, Syntax Rules, 4.d, 4.g, 4.i, 4.l and 4.n
	if stmt.behavior == 'RESTRICT' && parts.any(!it.is_empty()) {
		return sqlstate_2bp01(schema_name)
	}
	for mut objects in parts {
		objects.drop(mut conn)!
	}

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

// SchemaObjects are the permanent objects of a schema, or its temporary objects,
// which are in different catalogs (see v103_temporary_objects.v).
struct SchemaObjects {
	schema_name    string
	table_names    []string
	sequences      []Sequence
	domains        []Domain
	distinct_types []DistinctType
	views          []View
	collations     []CollationObject
	character_sets []CharacterSet
	translations   []Translation
	functions      []SqlFunction
	procedures     []SqlProcedure
mut:
	catalog &CatalogConnection
}

fn (mut conn Connection) schema_objects(mut catalog CatalogConnection, schema_name string) !SchemaObjects {
	// Find all dependencies. A schema can only contain tables, views,
	// sequences, domains, distinct types, collations, character sets,
	// translations, functions and procedures.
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

	domains := catalog.storage.domains.values().filter(it.name.schema_name == schema_name)
	distinct_types := catalog.storage.distinct_types.values().filter(it.name.schema_name == schema_name)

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

	procedures := catalog.storage.all_sql_procedures(catalog.catalog_name)!.filter(it.name.schema_name == schema_name)

	return SchemaObjects{
		schema_name:    schema_name
		table_names:    table_names
		sequences:      sequences
		domains:        domains
		distinct_types: distinct_types
		views:          views
		collations:     collations
		character_sets: character_sets
		translations:   translations
		functions:      functions
		procedures:     procedures
		catalog:        catalog
	}
}

fn (o SchemaObjects) is_empty() bool {
	return o.table_names.len == 0 && o.sequences.len == 0 && o.domains.len == 0
		&& o.views.len == 0 && o.collations.len == 0 && o.character_sets.len == 0 && o.translations.len == 0
		&& o.functions.len == 0 && o.procedures.len == 0 && o.distinct_types.len == 0
}

// drop drops the objects, and then the schema.
fn (mut o SchemaObjects) drop(mut conn Connection) ! {
	mut catalog := o.catalog
	schema_name := o.schema_name
	table_names := o.table_names
	views := o.views
	functions := o.functions
	if functions.len > 0 {
		mut routines := functions.map(it.routine_id())
		callers := conn.dependents(catalog, [], [], routines, [])!
		routines << callers.functions.map(it.routine_id())
		conn.check_no_table_calls(catalog, functions[0].name, routines, callers.cast_names(),
			table_names, schema_name)!
	}

	// Each table is dropped like a DROP TABLE CASCADE, so the FOREIGN KEYs of
	// the tables in other schemas that reference the tables are dropped. Then
	// each sequence and the schema itself are dropped.
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, General Rules, 1.b, 12.b and 13
	catalog.storage.drop_foreign_keys_referencing(table_names)!

	// A view, function or procedure in another schema that uses an object of the
	// schema is dropped too, like DROP VIEW CASCADE and DROP FUNCTION CASCADE. So
	// is a user-defined cast that uses a function.
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, General Rules, 2, 2.a, 2.b and 10
	mut used := table_names.clone()
	used << views.map(it.name.storage_id())
	mut used_routines := functions.map(it.routine_id())
	used_routines << o.procedures.map(it.routine_id())
	dependents := conn.dependents(catalog, used, [], used_routines, [])!
	for dependent in dependents.views {
		catalog.storage.delete_view(dependent)!
	}
	for dependent in dependents.functions {
		if dependent.name.schema_name != schema_name {
			catalog.storage.delete_sql_function(dependent)!
		}
	}
	for dependent in dependents.procedures {
		if dependent.name.schema_name != schema_name {
			catalog.storage.delete_sql_procedure(dependent)!
		}
	}
	for cast in dependents.casts {
		catalog.storage.delete_user_defined_cast(cast)!
	}

	for table_name in table_names {
		table := catalog.storage.table(table_name)
		catalog.storage.delete_table(table_name, table.tid)!
	}

	for view in views {
		catalog.storage.delete_view(view)!
	}

	for sequence in o.sequences {
		catalog.storage.delete_sequence(sequence.name, sequence.tid)!
	}

	for function in functions {
		catalog.storage.delete_sql_function(function)!
	}

	for procedure in o.procedures {
		catalog.storage.delete_sql_procedure(procedure)!
	}

	// A domain is dropped like a DROP DOMAIN CASCADE, which fails if a CAST in
	// another schema uses it.
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, General Rules, 3
	check_no_domain_uses(catalog, o.domains)!
	for domain in o.domains {
		drop_domain(mut catalog, domain, 'CASCADE')!
	}

	// A distinct type is dropped like a DROP TYPE CASCADE, which drops the
	// objects in other schemas that use it.
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, General Rules, 8
	for typ in o.distinct_types {
		conn.drop_distinct_type(mut catalog, typ, 'CASCADE')!
	}

	// A collation is dropped like a DROP COLLATION CASCADE. Thus, the columns
	// of the collation in other schemas get the default collation.
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, General Rules, 5
	for collation in o.collations {
		drop_collation(mut conn, mut catalog, collation, 'CASCADE')!
	}

	// Each translation, and then each character set, is dropped like a DROP
	// TRANSLATION and a DROP CHARACTER SET, which fail if an object in another
	// schema uses it.
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, General Rules, 6, 6.a and 6.b
	for translation in o.translations {
		drop_translation(mut catalog, translation)!
	}
	//
	// ISO/IEC 9075-2:2023, 11.2, <drop schema statement>, General Rules, 7, 7.a and 7.b
	for character_set in o.character_sets {
		conn.drop_character_set(mut catalog, character_set, schema_name)!
	}

	catalog.storage.delete_schema(schema_name, catalog.storage.schemas[schema_name].tid)!
}
