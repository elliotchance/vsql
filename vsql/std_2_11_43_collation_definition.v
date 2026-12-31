module vsql

import time

// ISO/IEC 9075-2:2023, 11.43, <collation definition>
//
// This file contains CREATE COLLATION, which makes a copy of a collation with a
// new name. The copy can have a different <pad characteristic>.

// The file format version of the first file with a collation (see
// create_collation). An older version would not drop the collation with its
// schema.
const collation_file_format_version = u16(9)

struct CollationDefinition {
	name Identifier
	// from is the <existing collation name>.
	from Collation
	// pad is "NO PAD", "PAD SPACE" or empty when the collation has the
	// <pad characteristic> of from.
	pad string
	// is_temporary is a CREATE TEMPORARY COLLATION (V125-01), see
	// v103_temporary_objects.v.
	is_temporary bool
}

// A CollationObject is a collation of a schema. collation has its number and
// its behavior (NO PAD and case-insensitive), with the implicit derivation.
struct CollationObject {
	tid       u64
	name      Identifier
	collation Collation
}

// bytes is how the collation is stored in the file: its CREATE COLLATION
// statement. The <existing collation name> is always a collation of
// INFORMATION_SCHEMA, so the collation does not depend on a different
// collation.
fn (c CollationObject) bytes() []u8 {
	from := if c.collation & collation_case_insensitive != 0 {
		'UCS_BASIC_CI'
	} else {
		'UCS_BASIC'
	}
	pad := if c.collation & collation_no_pad != 0 { 'NO PAD' } else { 'PAD SPACE' }

	return 'CREATE COLLATION ${c.name.storage_sql()} FOR "UTF8" FROM "INFORMATION_SCHEMA".${delimit_identifier(from)} ${pad}'.bytes()
}

fn new_collation_from_bytes(data []u8, tid u64) !CollationObject {
	parsed := parse_definition(data)!
	stmt := parsed.stmt as CollationDefinition

	return CollationObject{
		tid:       tid
		name:      stmt.name
		collation: stmt.collation(stmt.from)
	}
}

// collation is the new collation, with the behavior of from (a collation that
// vsql found, see resolve_collation) and the <pad characteristic>.
//
// ISO/IEC 9075-2:2023, 11.43, <collation definition>, Syntax Rules, 6 and 7
// ISO/IEC 9075-2:2023, 11.43, <collation definition>, General Rules, 5
fn (stmt CollationDefinition) collation(from Collation) Collation {
	mut behavior := from & collation_behavior
	if stmt.pad == 'NO PAD' {
		behavior |= collation_no_pad
	} else if stmt.pad == 'PAD SPACE' {
		behavior &= ~collation_no_pad
	}

	return new_collation(stmt.name, behavior)
}

fn (stmt CollationDefinition) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}
	stmt.create(mut conn)!

	return new_result_msg('CREATE COLLATION 1', elapsed_parse, t.elapsed())
}

// create adds the collation to its schema, which is the current schema when
// the name has no schema (such as in a CREATE SCHEMA, see create_elements).
fn (stmt CollationDefinition) create(mut conn Connection) ! {
	// ISO/IEC 9075-2:2023, 11.43, <collation definition>, Syntax Rules, 3
	name := conn.new_object_name(stmt.name, stmt.is_temporary)!
	mut catalog := conn.catalog_for(name)
	if conn.has_object(`O`, name)! {
		return duplicate_object(`O`, name.str())
	}
	conn.check_name_of_other_connections([`O`], name)!

	// ISO/IEC 9075-2:2023, 11.43, <collation definition>, Syntax Rules, 4
	from := if stmt.is_temporary {
		conn.resolve_collation(stmt.from)!
	} else {
		catalog.storage.resolve_collation(stmt.from)!
	}
	catalog.storage.create_collation(CollationObject{
		name:      Identifier{
			schema_name: name.schema_name
			entity_name: name.entity_name
		}
		collation: CollationDefinition{
			...stmt
			name: name
		}.collation(from)
	})!
}

fn (stmt CollationDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE COLLATION')
}

// collation_definition is a <collation definition>, which is flagged with
// F690. The <existing collation name> is a collation of INFORMATION_SCHEMA
// unless it has a schema (see collation_name).
fn (mut p Parser) collation_definition() !CollationDefinition {
	p.expect(token_create)!
	is_temporary := p.accept(token_temporary)
	if is_temporary {
		p.flag(vsql_create_temporary_collation)
	}
	p.expect(token_collation)!
	name := new_table_identifier(p.local_or_schema_qualified_name()!.identifier)!
	p.expect(token_for)!
	p.collation_character_set()!
	p.expect(token_from)!
	from := p.collation_name()!
	pad := if p.accept(token_no) {
		p.expect(token_pad)!
		'NO PAD'
	} else if p.accept(token_pad) {
		p.expect(token_space)!
		'PAD SPACE'
	} else {
		''
	}
	p.flag('F690')

	return CollationDefinition{
		name:         name
		from:         if from.schema_name == 'INFORMATION_SCHEMA' {
			builtin_collation(from)!
		} else {
			new_collation(from, collation_unresolved)
		}
		pad:          pad
		is_temporary: is_temporary
	}
}

// collation_character_set is the <character set specification> of a
// collation. It is a character set of vsql (see character_set_names), which
// can have the schema INFORMATION_SCHEMA. A different character set, including
// one that CREATE CHARACTER SET created, is a 2C000 error. Each collation is a
// collation of every character set of vsql, so the new collation is too, and it
// is stored as FOR "UTF8".
//
// ISO/IEC 9075-2:2023, 11.43, <collation definition>, Syntax Rules, 5
fn (mut p Parser) collation_character_set() ! {
	// Each part is folded to upper case, unless it is delimited.
	mut parts := []string{}
	parts << new_column_identifier(p.identifier()!.identifier)!.sub_entity_name
	for parts.len < 2 && p.accept(token_operator_period) {
		parts << new_column_identifier(p.identifier()!.identifier)!.sub_entity_name
	}
	// A character set that CREATE CHARACTER SET created is in a different
	// schema. It cannot be used here, so its name is an error, as is a name
	// that is not a character set of vsql.
	if parts.len == 2 && parts[0] != information_schema_name {
		return sqlstate_2c000('${parts[0]}.${parts[1]}')
	}
	if parts.len == 1 {
		check_character_set_name('', parts[0])!
	} else {
		check_character_set_name(parts[0], parts[1])!
	}
}

// create_collation adds a collation to its schema. It raises the Write
// Version (see collation_file_format_version).
fn (mut f Storage) create_collation(collation CollationObject) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := 'O${collation.name.storage_id()}'.bytes()
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on collation ${collation.name}')
	}

	stored := CollationObject{
		...collation
		tid: f.transaction_id
	}
	f.btree.add(new_page_object(key, f.transaction_id, 0, stored.bytes()))!
	if f.header.write_version < collation_file_format_version {
		f.header.write_version = collation_file_format_version
	}

	f.save_schema()
	f.collations[collation.name.storage_id()] = stored
	f.schema_changed()!
}

// delete_collation removes a collation from its schema.
fn (mut f Storage) delete_collation(collation CollationObject) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := collation_object_key(collation.name)
	f.btree.expire(key, collation.tid, f.transaction_id)!
	f.expire_object_properties(key, collation.tid)!

	f.save_schema()
	f.collations.delete(collation.name.storage_id())
	f.schema_changed()!
}
