module vsql

import time

// ISO/IEC 9075-2:2023, 11.1, <schema definition>
//
// This file contains CREATE SCHEMA.

struct SchemaDefinition {
	schema_name   Identifier
	elements      []SchemaElement
	if_not_exists bool // V101-01, a schema that already exists is not an error
	// character_set is the DEFAULT CHARACTER SET, as Type.character_set has
	// it. An empty name is UTF8.
	character_set string
	// character_sets are the names of the character sets that are not in the
	// INFORMATION_SCHEMA in the elements. They are checked after the elements
	// create their character sets (see create_elements).
	character_sets []CharacterSetName
}

type SchemaElement = CharacterSetDefinition
	| CollationDefinition
	| SequenceGeneratorDefinition
	| TableDefinition
	| TransliterationDefinition
	| ViewDefinition

fn (stmt SchemaDefinition) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	identifier := conn.resolve_catalog_identifier(stmt.schema_name)!
	mut catalog := conn.catalog_for(identifier)
	schema_name := stmt.schema_name.schema_name

	// The name cannot be the same as a different schema. The
	// INFORMATION_SCHEMA and VSQL schemas are also not permitted, although the
	// file does not have them.
	//
	// ISO/IEC 9075-2:2023, 11.1, <schema definition>, Syntax Rules, 3
	if schema_name in catalog.storage.schemas || schema_name in system_schema_names {
		if stmt.if_not_exists {
			return new_result_msg('CREATE SCHEMA 0', elapsed_parse, t.elapsed())
		}

		return sqlstate_42p06(schema_name) // duplicate schema
	}

	// ISO/IEC 9075-2:2023, 11.1, <schema definition>, General Rules, 1.a and 1.c
	catalog.storage.create_schema(schema_name, stmt.character_set)!

	// ISO/IEC 9075-2:2023, 11.1, <schema definition>, General Rules, 1.e
	stmt.create_elements(mut conn, identifier)!

	return new_result_msg('CREATE SCHEMA 1', elapsed_parse, t.elapsed())
}

// create_elements creates each schema element, in the order of the SQL. The new
// schema (and its catalog) is the implicit qualifier of each name in an
// element. Thus, it is the default schema of the SQL-session until
// create_elements creates all of the elements.
//
// In the standard, the elements are not in an order: the schema has the
// descriptor that each element creates. Thus, vsql creates the character sets
// first, and then the translations, so that a column can use one that comes
// after it. vsql creates the tables without their foreign keys, and adds the
// foreign keys after all of the elements. A FOREIGN KEY can then reference a
// table that comes after it, and two tables can reference each other.
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Syntax Rules, 4.b, 13.d.ii and 14.c
// ISO/IEC 9075-2:2023, 11.1, <schema definition>, General Rules, 1.e
// Like enter_view, vsql saves the names of the connection and puts them back
// byte for byte.
fn (stmt SchemaDefinition) create_elements(mut conn Connection, schema Identifier) ! {
	mut saved_catalog := ''
	mut saved_schema := ''
	unsafe {
		vmemcpy(&saved_catalog, &conn.current_catalog, int(sizeof(string)))
		vmemcpy(&saved_schema, &conn.current_schema, int(sizeof(string)))
	}
	// Not assignments, because an assignment frees the old names, which were
	// saved.
	unsafe {
		replace_name(&conn.current_catalog, schema.catalog_name)
		replace_name(&conn.current_schema, schema.schema_name)
	}
	defer {
		unsafe {
			// The names that create_elements set are copies, which V does not
			// free when vsql puts the saved names back.
			$if autofree {
				conn.current_catalog.free()
				conn.current_schema.free()
			}
			vmemcpy(&conn.current_catalog, &saved_catalog, int(sizeof(string)))
			vmemcpy(&conn.current_schema, &saved_schema, int(sizeof(string)))
		}
	}

	return stmt.create_elements_in_schema(mut conn)
}

// create_elements_in_schema creates the elements of the schema. This schema is
// the current schema (see create_elements).
fn (stmt SchemaDefinition) create_elements_in_schema(mut conn Connection) ! {
	// The names of the foreign keys that vsql did not add yet are reserved,
	// so that a different table cannot use them.
	mut reserved_names := []string{}
	mut tables := []Table{}
	for element in stmt.elements {
		if element is CharacterSetDefinition {
			// ISO/IEC 9075-2:2023, 11.41, <character set definition>, Syntax Rules, 1
			check_schema_element_name(conn, element.name)!
			element.create(mut conn)!
		}
	}
	conn.check_character_sets(stmt.character_sets)!
	for element in stmt.elements {
		if element is TransliterationDefinition {
			// ISO/IEC 9075-2:2023, 11.45, <transliteration definition>, Syntax Rules, 1
			check_schema_element_name(conn, element.name)!
			element.create(mut conn)!
		}
	}
	for element in stmt.elements {
		match element {
			CharacterSetDefinition, TransliterationDefinition {}
			CollationDefinition {
				// ISO/IEC 9075-2:2023, 11.43, <collation definition>, Syntax Rules, 2
				check_schema_element_name(conn, element.name)!
				element.create(mut conn)!
			}
			SequenceGeneratorDefinition {
				// ISO/IEC 9075-2:2023, 11.72, <sequence generator definition>, Syntax Rules, 2
				check_schema_element_name(conn, element.name)!
				_ := element.create(mut conn)!
			}
			TableDefinition {
				// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 6
				check_schema_element_name(conn, element.table_name)!
				result := element.create_table(mut conn, true, reserved_names)!
				if result.created && result.table.foreign_keys.len > 0 {
					for i in 0 .. result.table.foreign_keys.len {
						reserved_names << result.table.foreign_keys[i].name.clone()
					}
					tables << result.table.clone()
				}
			}
			ViewDefinition {
				// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 3
				check_schema_element_name(conn, element.table_name)!
				element.create(mut conn)!
			}
		}
	}

	// An index, because -autofree frees the copy of a for-in loop. The table is
	// a copy (see Storage.table) with a copy of the keys, and not a struct
	// update of the call. -autofree frees the result of the call after a struct
	// update copies its fields.
	for i in 0 .. tables.len {
		table := unsafe { &tables[i] }
		mut catalog := conn.catalog_for(table.name)
		mut new_table := catalog.storage.table_named(table.name)
		unsafe {
			new_table.foreign_keys = table.foreign_keys.clone()
		}
		resolve_foreign_keys(mut conn, mut new_table)!
		catalog.storage.update_table(new_table)!
	}
}

// check_schema_element_name returns an error if the qualifier of the name of a
// schema element is not the new schema. The new schema is the current schema
// of the connection (see create_elements).
fn check_schema_element_name(conn Connection, name Identifier) ! {
	resolved := conn.resolve_identifier(name)
	if resolved.catalog_name != conn.current_catalog
		|| resolved.schema_name != conn.current_schema {
		return sqlstate_42601('${name} must be in schema ${conn.current_schema}')
	}
}

fn (stmt SchemaDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE SCHEMA')
}

// schema_definition is a <schema definition>, which is flagged with F171. IF
// NOT EXISTS is not in the standard (V101-01). Its elements are tables, views,
// sequences, collations, character sets and translations.
fn (mut p Parser) schema_definition() !Stmt {
	p.expect(token_create)!
	p.expect(token_schema)!
	if_not_exists := p.if_not_exists()!
	if if_not_exists {
		p.flag(vsql_create_schema_if_not_exists)
	}
	schema_name := p.schema_name()!
	p.flag('F171')

	// <schema character set or path>: only DEFAULT CHARACTER SET (F461), since
	// there is no <schema path specification> (S071). The default is UTF8. It
	// is the character set of a column that does not have one (see
	// with_schema_character_set). A character set that CREATE CHARACTER SET
	// created can be in an element of the schema.
	//
	// ISO/IEC 9075-2:2023, 11.1, <schema definition>, Syntax Rules, 5
	// ISO/IEC 9075-2:2023, 11.1, <schema definition>, General Rules, 1
	// ISO/IEC 9075-2:2023, 11.1, <schema definition>, General Rules, 3
	// ISO/IEC 9075-2:2023, 11.1, <schema definition>, Conformance Rules, 2
	mut character_set := ''
	if p.accept(token_default) {
		p.expect(token_character)!
		p.expect(token_set)!
		p.flag('F461')
		name := p.character_set_specification()!.type_name()
		if name != utf8_character_set_name {
			character_set = name
		}
	}
	mut elements := []SchemaElement{}
	for p.peek() == token_create {
		match p.peek_at(1) {
			token_table {
				elements << SchemaElement(p.table_definition()!)
			}
			token_view, token_recursive {
				elements << SchemaElement(p.view_definition()!)
			}
			token_sequence {
				elements << SchemaElement(p.sequence_generator_definition()!)
			}
			token_character {
				elements << SchemaElement(p.character_set_definition()!)
			}
			token_collation {
				elements << SchemaElement(p.collation_definition()!)
			}
			token_translation {
				elements << SchemaElement(p.transliteration_definition()!)
			}
			else {
				return unhandled()
			}
		}
	}

	return Stmt(SchemaDefinition{
		schema_name:    schema_name
		elements:       elements
		if_not_exists:  if_not_exists
		character_set:  character_set
		character_sets: p.character_sets.clone()
	})
}

// if_not_exists reads IF NOT EXISTS, and reports whether it was there. IF is a
// <non-reserved word>, but NOT cannot come after a name here.
fn (mut p Parser) if_not_exists() !bool {
	if p.peek() == token_if && p.peek_at(1) == token_not {
		p.pos += 2
		p.expect(token_exists)!
		return true
	}

	return false
}

// if_exists reads IF EXISTS, and reports whether it was there. IF is a
// <non-reserved word>, so it is IF EXISTS only when EXISTS comes after it.
fn (mut p Parser) if_exists() bool {
	if p.peek() == token_if && p.peek_at(1) == token_exists {
		p.pos += 2
		return true
	}

	return false
}
