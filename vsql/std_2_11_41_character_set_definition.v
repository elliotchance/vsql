module vsql

import time

// ISO/IEC 9075-2:2023, 11.41, <character set definition>
//
// This file contains CREATE CHARACTER SET, and the character sets in the file.
//
// The optional <collate clause> is not here yet. It comes with collations
// (F690).

// character_set_file_format_version is the Write Version of a file with a
// character set. Older versions of vsql ignore character sets, so a DROP
// SCHEMA would leave them without their schema. It is also the Read Version of
// a file with a table or view that uses one, because an older version cannot
// parse its definition (see use_character_sets).
const character_set_file_format_version = u16(10)

// character_sets_in returns the names of the character sets that are not in
// the INFORMATION_SCHEMA in the SQL of a definition. A name can be after
// CHARACTER SET or in an introducer (such as _PUBLIC.LATIN'a'). The SQL is the
// definition of an object in the file, so it can be parsed.
fn character_sets_in(text string) ![]CharacterSetName {
	tokens, _, mut names := tokenize_all(text, '')!
	// The nodes are on the heap, so that the function can free them (see
	// AstBoxes).
	parsed := parse_statement_boxes(tokens, text, '', true)!
	defer {
		free_ast_boxes(parsed.ast_boxes)
	}
	names << parsed.character_sets

	return names
}

// use_character_sets raises the Read Version and the Write Version when the
// definition of a table or view uses a character set that CREATE CHARACTER SET
// created. vsql never decreases them, also when the object is dropped.
fn (mut f Storage) use_character_sets(definition string) ! {
	if f.header.read_version >= character_set_file_format_version {
		return
	}

	if character_sets_in(definition)!.len > 0 {
		f.header.read_version = character_set_file_format_version
		f.header.write_version = character_set_file_format_version
	}
}

// schema_character_set_file_format_version is the Write Version of a file
// with a schema that has a DEFAULT CHARACTER SET other than UTF8. Version 10
// can parse the CREATE SCHEMA of the schema, so the Read Version is only
// character_set_file_format_version. But versions 10 and 11 ignore the
// default, so they would create a column of the schema without its character
// set.
const schema_character_set_file_format_version = u16(12)

// use_schema_character_set raises the Read Version and the Write Version for a
// schema with a DEFAULT CHARACTER SET (see
// schema_character_set_file_format_version).
fn (mut f Storage) use_schema_character_set() {
	if f.header.read_version < character_set_file_format_version {
		f.header.read_version = character_set_file_format_version
	}
	if f.header.write_version < schema_character_set_file_format_version {
		f.header.write_version = schema_character_set_file_format_version
	}
}

// CharacterSet is a character set that CREATE CHARACTER SET created. source is
// the name of the predefined character set that it is a copy of (UTF8,
// SQL_TEXT or SQL_IDENTIFIER). Its descriptor is the same as the source, except
// for the name (General Rule 3). Thus a copy of a copy has the same source,
// and does not depend on the character set that it was copied from.
struct CharacterSet {
	tid    u64
	name   Identifier
	source string
}

// bytes is how the character set is stored in the file: its CREATE CHARACTER
// SET statement, such as:
//
//   CREATE CHARACTER SET "PUBLIC".LATIN GET INFORMATION_SCHEMA.UTF8
fn (c CharacterSet) bytes() []u8 {
	return 'CREATE CHARACTER SET ${delimit_identifier(c.name.schema_name)}.${c.name.entity_name} GET ${information_schema_name}.${c.source}'.bytes()
}

fn new_character_set_from_bytes(data []u8, tid u64) !CharacterSet {
	stmt := parse_definition(data)!
	if stmt is CharacterSetDefinition {
		return CharacterSet{
			tid:    tid
			name:   stmt.name
			source: stmt.source.name
		}
	}

	return sqlstate_xx001('not a character set definition: ${data.bytestr()}')
}

fn character_set_key(name Identifier) []u8 {
	return 'H${name.storage_id()}'.bytes()
}

fn (mut f Storage) create_character_set(name Identifier, source string) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := character_set_key(name)
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on character set ${name}')
	}

	if f.header.write_version < character_set_file_format_version {
		f.header.write_version = character_set_file_format_version
	}

	character_set := CharacterSet{
		name:   Identifier{
			schema_name: name.schema_name
			entity_name: name.entity_name
		}
		source: source
	}
	f.btree.add(new_page_object(key, f.transaction_id, 0, character_set.bytes()))!
	f.schema_changed()!
}

// character_set returns the character set, or an error if there is none
// (2C000). name must have its schema.
fn (mut f Storage) character_set(name Identifier) !CharacterSet {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := character_set_key(name)
	objects := f.read_objects(key, key)!
	object := objects[0] or {
		return sqlstate_2c000('${name.schema_name}.${name.entity_name}')
	}

	return new_character_set_from_bytes(object.value, object.tid)!
}

// character_sets are all of the character sets in the file, ordered by their
// schema and name.
fn (mut f Storage) character_sets() ![]CharacterSet {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	mut character_sets := []CharacterSet{}
	for object in f.read_objects('H'.bytes(), 'I'.bytes())! {
		character_sets << new_character_set_from_bytes(object.value, object.tid)!
	}

	return character_sets
}

fn (mut f Storage) delete_character_set(character_set CharacterSet) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.btree.expire(character_set_key(character_set.name), character_set.tid, f.transaction_id)!
	f.schema_changed()!
}

// CharacterSetDefinition is a CREATE CHARACTER SET. name does not have a
// schema if the statement does not have one. source is the <character set
// specification> after GET.
struct CharacterSetDefinition {
	name   Identifier
	source CharacterSetName
}

fn (stmt CharacterSetDefinition) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	stmt.create(mut conn)!

	return new_result_msg('CREATE CHARACTER SET 1', elapsed_parse, t.elapsed())
}

// create creates the character set. The caller must have the write connection
// open.
fn (stmt CharacterSetDefinition) create(mut conn Connection) ! {
	// A name without a schema is in the default schema, and it cannot be in the
	// INFORMATION_SCHEMA.
	//
	// ISO/IEC 9075-2:2023, 10.5, <character set specification>, Syntax Rules, 6
	name := conn.resolve_schema_identifier(stmt.name)!
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)

	// ISO/IEC 9075-2:2023, 11.41, <character set definition>, Syntax Rules, 2
	if existing := catalog.storage.character_set(name) {
		// A name that is used, because -autofree does not free the value that
		// "if _ :=" discards.
		_ = existing
		return sqlstate_42710('character set', name.str())
	} else {
		drop_error(err)
	}

	// The new character set is a copy of the source (General Rule 3). There
	// are no privileges (#732), so everyone has USAGE on the source.
	//
	// ISO/IEC 9075-2:2023, 11.41, <character set definition>, Syntax Rules, 3
	// ISO/IEC 9075-2:2023, 11.41, <character set definition>, Access Rules, 2
	source := if stmt.source.is_predefined() {
		stmt.source.name
	} else {
		conn.character_set(stmt.source)!.source
	}

	// A column, a CAST and a literal check the characters of SQL_CHARACTER by
	// its name, so a copy of it would not limit its characters.
	if source == sql_character_set_name {
		return sqlstate_0a000('a copy of ${information_schema_name}.${sql_character_set_name} is not supported')
	}

	// ISO/IEC 9075-2:2023, 11.41, <character set definition>, General Rules, 1, 2 and 3
	catalog.storage.create_character_set(name, source)!
}

fn (stmt CharacterSetDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE CHARACTER SET')
}

// character_set_definition is a <character set definition>, which is flagged
// with F451. It does not have a <collate clause> yet (F690).
//
// ISO/IEC 9075-2:2023, 11.41, <character set definition>, Conformance Rules, 1
fn (mut p Parser) character_set_definition() !CharacterSetDefinition {
	p.expect(token_create)!
	p.expect(token_character)!
	p.expect(token_set)!
	name := p.schema_character_set_name()!
	p.flag('F451')
	p.accept(token_as)
	p.expect(token_get)!

	// The source is a <character set specification>.
	//
	// ISO/IEC 9075-2:2023, 10.5, <character set specification>, Conformance Rules, 1
	p.flag('F461')

	// A local, because -autofree does not free the fields of a struct when a
	// later field fails.
	source := p.character_set_specification()!

	return CharacterSetDefinition{
		name:   name
		source: source
	}
}

// schema_character_set_name is the <character set name> of a CREATE or DROP
// CHARACTER SET. A name without a schema is in the default schema (the schema
// is empty), not in the INFORMATION_SCHEMA.
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Syntax Rules, 12.b
fn (mut p Parser) schema_character_set_name() !Identifier {
	mut parts := []string{}
	for {
		parts << p.identifier()!.identifier
		if parts.len == 3 || !p.accept(token_operator_period) {
			break
		}
	}
	names := character_set_name_parts(parts)!

	return match names.len {
		1 {
			Identifier{
				entity_name: names[0]
			}
		}
		2 {
			Identifier{
				schema_name: names[0]
				entity_name: names[1]
			}
		}
		else {
			Identifier{
				catalog_name: names[0]
				schema_name:  names[1]
				entity_name:  names[2]
			}
		}
	}
}
