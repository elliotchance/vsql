// v020_extension.v contains CREATE EXTENSION, DROP EXTENSION and ALTER
// EXTENSION, which are not part of the standard (V020). They install, remove
// and upgrade the extensions that a program registers (see extensions.v).
//
// An installed extension is an Extension Object in the file, which is the
// CREATE EXTENSION that installed it (see "Extension Object" in the "File
// Format" docs). The objects that the install function makes are the usual
// objects of the catalog.

module vsql

import time

// extension_file_format_version is the version of the file format that an
// Extension Object needs. Older versions of vsql ignore an object that they
// do not know, so they can still read the file (see "Compatibility" in the
// "File Format" docs).
const extension_file_format_version = u16(9)

// ExtensionDefinition is a CREATE EXTENSION. schema_name is empty if the
// statement did not have SCHEMA (then it is the current schema), and version
// is empty if it did not have VERSION (then it is the version of the
// extension).
struct ExtensionDefinition {
	name          string
	schema_name   string
	version       string
	if_not_exists bool
}

fn (stmt ExtensionDefinition) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	name := extension_name(stmt.name)!
	ext := conn.extensions[name] or { return sqlstate_42704('extension', name) }
	mut catalog := conn.catalog()
	if name in catalog.storage.extensions {
		if stmt.if_not_exists {
			return new_result_msg('CREATE EXTENSION 0', elapsed_parse, t.elapsed())
		}

		return sqlstate_42710('extension', name)
	}

	version := if stmt.version == '' { ext.version } else { stmt.version }
	if version != ext.version {
		return sqlstate_0a000('extension ${name} has no version ${version}, only ${ext.version}')
	}

	// The extension's objects are in its schema, which is the current schema
	// until the end of the install function. The schema must exist, and it
	// cannot be one that you cannot change.
	schema_name := if stmt.schema_name == '' { conn.current_schema } else { stmt.schema_name }
	if schema_name !in catalog.storage.schemas && schema_name !in system_schema_names {
		return sqlstate_3f000(schema_name)
	}
	check_writable_schema(Identifier{
		schema_name: schema_name
	})!

	// Each extension that it requires must be installed first. (The version of
	// the extension that is installed has it, since it is the same name in
	// this catalog.)
	for required in ext.requires {
		if required !in catalog.storage.extensions {
			return sqlstate_42704('extension', required)
		}
	}

	current_schema := conn.current_schema
	conn.current_schema = schema_name
	defer {
		conn.current_schema = current_schema
	}
	if ext.install != unsafe { nil } {
		mut ctx := ExtensionContext{
			conn:        conn
			schema_name: schema_name
			new_version: version
		}
		ext.install(mut ctx)!
	}

	catalog.storage.create_extension(ExtensionObject{
		name:        name
		version:     version
		schema_name: schema_name
	})!
	conn.plan_cache.epoch++

	return new_result_msg('CREATE EXTENSION 1', elapsed_parse, t.elapsed())
}

fn (stmt ExtensionDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE EXTENSION')
}

// extension_statement is CREATE EXTENSION. IF NOT EXISTS and the SCHEMA and
// VERSION clauses are not in the standard (V020-01 and V020-02).
fn (mut p Parser) extension_statement() !Stmt {
	p.flag(vsql_create_extension)
	p.expect(token_create)!
	p.expect(token_extension)!
	if_not_exists := p.if_not_exists()!
	if if_not_exists {
		p.flag(vsql_create_extension_if_not_exists)
	}
	name := new_function_identifier(p.identifier()!.identifier)!.entity_name
	p.accept(token_with)
	mut schema_name := ''
	mut version := ''
	for {
		if p.accept(token_schema) {
			schema_name = new_schema_identifier(p.identifier()!.identifier)!.schema_name
		} else if p.pos < p.tokens.len && p.tokens[p.pos].is_word(p.text, 'VERSION') {
			p.pos++
			version = p.extension_version()!
		} else {
			break
		}
	}

	return Stmt(ExtensionDefinition{
		name:          name
		schema_name:   schema_name
		version:       version
		if_not_exists: if_not_exists
	})
}

// extension_version is the version of an extension in a CREATE EXTENSION or
// ALTER EXTENSION statement: a character string literal or a regular
// identifier.
fn (mut p Parser) extension_version() !string {
	if p.peek() == token_literal_string {
		return p.character_string_literal()!.string_value()
	}
	if p.at_identifier() {
		return p.identifier()!.identifier
	}

	return unhandled()
}

// DropExtensionStatement is a DROP EXTENSION. Without a behavior, it is
// RESTRICT (V021-03), and IF EXISTS is not in the standard (V021-02).
struct DropExtensionStatement {
	name      string
	behavior  string // CASCADE or RESTRICT
	if_exists bool
}

fn (stmt DropExtensionStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	name := extension_name(stmt.name)!
	mut catalog := conn.catalog()
	catalog.storage.extension(name) or {
		if stmt.if_exists {
			return new_result_msg('DROP EXTENSION 0', elapsed_parse, t.elapsed())
		}

		return sqlstate_42704('extension', name)
	}

	// An installed extension that requires this one is a dependent object.
	// RESTRICT does not drop it (2BP01), and CASCADE drops it first.
	mut names := []string{}
	collect_dependent_extensions(mut conn, name, stmt.behavior == 'CASCADE', mut names)!
	catalog = conn.catalog()
	for drop_name in names {
		// Each one is installed (see above and collect_dependent_extensions).
		if extension := catalog.storage.extension(drop_name) {
			catalog.storage.delete_extension(extension)!
		}
	}
	conn.plan_cache.epoch++

	return new_result_msg('DROP EXTENSION ${names.len}', elapsed_parse, t.elapsed())
}

// collect_dependent_extensions adds name to names, after each installed
// extension that requires it (which it adds first). A dependent extension
// without CASCADE is an error 2BP01, like a view that uses a table.
fn collect_dependent_extensions(mut conn Connection, name string, cascade bool, mut names []string) ! {
	if name in names {
		return
	}
	mut dependents := []string{}
	for other_name, _ in conn.catalog().storage.extensions {
		if ext := conn.extensions[other_name] {
			if name in ext.requires {
				dependents << other_name
			}
		}
	}
	dependents.sort()
	for dependent in dependents {
		if !cascade {
			return sqlstate_2bp01(name)
		}
		collect_dependent_extensions(mut conn, dependent, cascade, mut names)!
	}
	names << name
}

fn (stmt DropExtensionStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP EXTENSION')
}

// drop_extension_statement is DROP EXTENSION. CASCADE is flagged with F032,
// like any other DROP statement.
fn (mut p Parser) drop_extension_statement() !Stmt {
	p.flag(vsql_drop_extension)
	p.expect(token_drop)!
	p.expect(token_extension)!
	if_exists := p.if_exists()
	if if_exists {
		p.flag(vsql_drop_extension_if_exists)
	}
	name := new_function_identifier(p.identifier()!.identifier)!.entity_name
	behavior := p.optional_drop_behavior() or {
		p.flag(vsql_drop_extension_behavior)
		'RESTRICT'
	}
	if behavior == 'CASCADE' {
		p.flag('F032')
	}

	return Stmt(DropExtensionStatement{
		name:      name
		behavior:  behavior
		if_exists: if_exists
	})
}

// AlterExtensionStatement is ALTER EXTENSION ... UPDATE [ TO version ], which
// upgrades an installed extension (V022-01). Without TO, it is the version
// that the extension registered.
struct AlterExtensionStatement {
	name    string
	version string
}

fn (stmt AlterExtensionStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	name := extension_name(stmt.name)!
	mut catalog := conn.catalog()
	installed := catalog.storage.extension(name) or { return sqlstate_42704('extension', name) }
	registered := conn.extensions[name] or { return sqlstate_42704('extension', name) }
	target := if stmt.version == '' { registered.version } else { stmt.version }
	if target == installed.version {
		return new_result_msg('ALTER EXTENSION 0', elapsed_parse, t.elapsed())
	}

	path := extension_upgrade_path(registered.upgrade, installed.version, target, []) or {
		return sqlstate_0a000('extension ${name} has no upgrade path from ${installed.version} to ${target}')
	}
	mut old_version := installed.version
	for upgrade in path {
		if upgrade.run != unsafe { nil } {
			mut ctx := ExtensionContext{
				conn:        conn
				schema_name: installed.schema_name
				old_version: old_version
				new_version: upgrade.to
			}
			upgrade.run(mut ctx)!
		}
		old_version = upgrade.to
	}

	catalog.storage.update_extension(ExtensionObject{
		...installed
		version: target
	})!
	conn.plan_cache.epoch++

	return new_result_msg('ALTER EXTENSION 1', elapsed_parse, t.elapsed())
}

// extension_upgrade_path returns the upgrades that go from version from to
// version to, or none if there is no path. seen has the versions that it tried
// already, so a cycle of upgrades ends.
fn extension_upgrade_path(upgrades []ExtensionUpgrade, from string, to string, seen []string) ?[]ExtensionUpgrade {
	if from == to {
		return []ExtensionUpgrade{}
	}
	if from in seen {
		return none
	}
	for upgrade in upgrades {
		if upgrade.from != from {
			continue
		}
		mut next_seen := seen.clone()
		next_seen << from
		if next := extension_upgrade_path(upgrades, upgrade.to, to, next_seen) {
			mut path := []ExtensionUpgrade{cap: next.len + 1}
			path << upgrade
			path << next
			return path
		}
	}

	return none
}

fn (stmt AlterExtensionStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN ALTER EXTENSION')
}

// alter_extension_statement is ALTER EXTENSION ... UPDATE.
fn (mut p Parser) alter_extension_statement() !Stmt {
	p.flag(vsql_alter_extension)
	p.expect(token_alter)!
	p.expect(token_extension)!
	name := new_function_identifier(p.identifier()!.identifier)!.entity_name
	p.expect(token_update)!
	mut version := ''
	if p.accept(token_to) {
		version = p.extension_version()!
	}

	return Stmt(AlterExtensionStatement{
		name:    name
		version: version
	})
}

// An ExtensionObject is an installed extension in the file. It is the CREATE
// EXTENSION that installed it, with the schema that it installed into.
struct ExtensionObject {
	name        string
	version     string
	schema_name string
	// tid is the transaction that wrote it.
	tid u64
}

fn (e ExtensionObject) str() string {
	mut parts := ['CREATE EXTENSION ${requote_identifier(e.name)}']
	if e.schema_name != '' {
		parts << 'SCHEMA ${requote_identifier(e.schema_name)}'
	}
	parts << "VERSION '${e.version.replace("'", "''")}'"

	return parts.join(' ')
}

fn (e ExtensionObject) bytes() []u8 {
	return e.str().bytes()
}

// new_extension_from_bytes reads an Extension Object.
fn new_extension_from_bytes(data []u8, tid u64) !ExtensionObject {
	stmt := parse_definition(data)!
	if stmt is ExtensionDefinition {
		return ExtensionObject{
			name:        stmt.name
			version:     stmt.version
			schema_name: stmt.schema_name
			tid:         tid
		}
	}

	return sqlstate_xx001('not an extension definition: ${data.bytestr()}')
}

fn extension_object_key(name string) []u8 {
	return 'E${name}'.bytes()
}

// extension returns the installed extension with the name, or none.
fn (mut f Storage) extension(name string) ?ExtensionObject {
	return f.extensions[name] or { return none }
}

// extensions_list returns the installed extensions, sorted by name.
fn (mut f Storage) extensions_list() []ExtensionObject {
	mut extensions := f.extensions.values()
	extensions.sort(a.name < b.name)

	return extensions
}

// create_extension adds an installed extension to the file.
fn (mut f Storage) create_extension(extension ExtensionObject) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	key := extension_object_key(extension.name)
	if f.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on extension ${extension.name}')
	}
	if f.header.write_version < extension_file_format_version {
		f.header.write_version = extension_file_format_version
	}

	stored := ExtensionObject{
		...extension
		tid: f.transaction_id
	}
	f.btree.add(new_page_object(key, f.transaction_id, 0, stored.bytes()))!

	f.save_schema()
	f.extensions[stored.name] = stored
	f.schema_changed()!
}

// update_extension replaces an installed extension (such as after ALTER
// EXTENSION ... UPDATE).
fn (mut f Storage) update_extension(extension ExtensionObject) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	stored := ExtensionObject{
		...extension
		tid: f.transaction_id
	}
	f.btree.update(new_page_object(extension_object_key(stored.name), f.transaction_id, 0,
		stored.bytes()))!

	f.save_schema()
	f.extensions[stored.name] = stored
	f.schema_changed()!
}

// delete_extension removes an installed extension from the file.
fn (mut f Storage) delete_extension(extension ExtensionObject) ! {
	f.isolation_start()!
	defer {
		f.end_isolation()
	}

	f.btree.expire(extension_object_key(extension.name), extension.tid, f.transaction_id)!

	f.save_schema()
	f.extensions.delete(extension.name)
	f.schema_changed()!
}
