module vsql

import time

// ISO/IEC 9075-2:2023, 11.42, <drop character set statement>
//
// This file contains DROP CHARACTER SET.

struct DropCharacterSetStatement {
	name Identifier
}

fn (stmt DropCharacterSetStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	// ISO/IEC 9075-2:2023, 11.42, <drop character set statement>, Syntax Rules, 1, 2 and 3
	name := conn.temporary_object(`H`, stmt.name) or {
		conn.resolve_schema_identifier(stmt.name)!
	}
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)
	character_set := catalog.storage.character_set(name)!
	conn.drop_character_set(mut catalog, character_set, '')!

	return new_result_msg('DROP CHARACTER SET 1', elapsed_parse, t.elapsed())
}

// drop_character_set drops a character set that nothing uses. There are no
// privileges (#732), so there is no USAGE to revoke (General Rule 2).
// dropped_schema is the schema that DROP SCHEMA drops (or empty), which can be
// the schema of a character set that is its own default.
//
// ISO/IEC 9075-2:2023, 11.42, <drop character set statement>, General Rules, 2 and 3
fn (mut conn Connection) drop_character_set(mut catalog CatalogConnection, character_set CharacterSet, dropped_schema string) ! {
	name := Identifier{
		catalog_name: catalog.catalog_name
		schema_name:  character_set.name.schema_name
		entity_name:  character_set.name.entity_name
	}

	// The only SQL-session that vsql knows is this one.
	//
	// ISO/IEC 9075-2:2023, 11.42, <drop character set statement>, General Rules, 1
	if names := conn.names {
		if names == name {
			return sqlstate_2c000('${name} is the character set of SET NAMES')
		}
	}

	// The name of the character set can be the default character set of a
	// schema. It can also be in a column, a CHECK constraint (or a DEFAULT) of
	// a table, the query of a view, an SQL function and a procedure. So can a
	// translation, which has a source and a target character set, a domain, and
	// a distinct type.
	//
	// ISO/IEC 9075-2:2023, 11.42, <drop character set statement>, Syntax Rules, 4, 4.a, 4.e, 4.f, 4.h and 4.i
	type_name := CharacterSetName{name.schema_name, name.entity_name}.type_name()
	for _, schema in catalog.storage.schemas {
		if schema.name != dropped_schema && schema.character_set == type_name {
			return sqlstate_2bp01('character set ${name}: schema ${requote_identifier(schema.name)}')
		}
	}
	for _, table in catalog.storage.tables {
		if references_character_set(table.bytes().bytestr(), name)! {
			return sqlstate_2bp01('character set ${name}: table ${table.name}')
		}
	}
	for _, domain in catalog.storage.domains {
		if references_character_set(domain.bytes().bytestr(), name)! {
			return sqlstate_2bp01('character set ${name}: domain ${domain.name}')
		}
	}
	for _, typ in catalog.storage.distinct_types {
		if references_character_set(typ.bytes().bytestr(), name)! {
			return sqlstate_2bp01('character set ${name}: type ${typ.name}')
		}
	}
	for _, view in catalog.storage.all_views()! {
		if references_character_set(view.query, name)! {
			return sqlstate_2bp01('character set ${name}: view ${view.name}')
		}
	}
	for function in catalog.storage.all_sql_functions(catalog.catalog_name)! {
		if references_character_set(function.bytes().bytestr(), name)! {
			return sqlstate_2bp01('character set ${name}: function ${function.name}')
		}
	}
	for procedure in catalog.storage.all_sql_procedures(catalog.catalog_name)! {
		if references_character_set(procedure.bytes().bytestr(), name)! {
			return sqlstate_2bp01('character set ${name}: procedure ${procedure.name}')
		}
	}
	for translation in catalog.storage.translations()! {
		if [translation.source, translation.target].map(type_character_set(it)).any(it.schema == name.schema_name
			&& it.name == name.entity_name) {
			return sqlstate_2bp01('character set ${name}: translation ${Identifier{
				...translation.name
				catalog_name: catalog.catalog_name
			}}')
		}
	}

	catalog.storage.delete_character_set(character_set)!
}

// references_character_set is true if the SQL of a definition names the
// character set (see character_sets_in). Its names of character sets do not
// have a catalog.
fn references_character_set(text string, name Identifier) !bool {
	return character_sets_in(text)!.any(it.schema == name.schema_name
		&& it.name == name.entity_name)
}

fn (stmt DropCharacterSetStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP CHARACTER SET')
}

// drop_character_set_statement is a <drop character set statement>, which is
// flagged with F451.
//
// ISO/IEC 9075-2:2023, 11.42, <drop character set statement>, Conformance Rules, 1
fn (mut p Parser) drop_character_set_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_character)!
	p.expect(token_set)!
	name := p.schema_character_set_name()!
	p.flag('F451')

	return Stmt(DropCharacterSetStatement{
		name: name
	})
}
