module vsql

// This file contains what the temporary objects of a connection have in common
// (such as the table of CREATE TEMPORARY TABLE, V103-04).
//
// A schema has one set of permanent objects, and one set of temporary objects
// for each connection. A connection finds the objects of the permanent set and
// of its own temporary set. These rules follow:
//
// - A name finds a temporary object in the same way as a permanent object. A
//   name without a schema is in the current schema.
// - The two sets cannot have an object with the same name. Thus, a name never
//   hides a different object. Also, a connection cannot create a permanent
//   object while a different connection has a temporary object with that name
//   (see v103_temporary_names.v).
// - The definition of a permanent object (such as a view) does not find a
//   temporary object, because the other connections use that definition.
//
// The temporary sets of all of the schemas of a catalog are in a second catalog,
// which is always in memory. Only the connection knows it, and no name in SQL
// refers to it. The first CREATE TEMPORARY adds it. Each transaction includes it,
// the same as every other catalog. Thus, a ROLLBACK also undoes the changes to
// the temporary objects.
//
// A temporary schema (CREATE TEMPORARY SCHEMA, V101-02) is only in the catalog of
// the temporary objects. Thus, all of its objects are temporary.
//
// GLOBAL TEMPORARY and LOCAL TEMPORARY of the standard (F531) are different. The
// definition of the table is in the schema for all connections, and only the
// rows are temporary. vsql does not support them.

// temporary_catalog_prefix is the start of the name of a catalog of temporary
// objects. The name of the catalog of the permanent objects comes after it.
const temporary_catalog_prefix = ':temporary:'

// temporary_catalog_name is the catalog of the temporary objects of a catalog.
fn temporary_catalog_name(catalog_name string) string {
	return if is_temporary_catalog(catalog_name) {
		catalog_name
	} else {
		temporary_catalog_prefix + catalog_name
	}
}

fn is_temporary_catalog(catalog_name string) bool {
	return catalog_name.starts_with(temporary_catalog_prefix)
}

// permanent_catalog_name is the catalog that a catalog of temporary objects is
// for. It is the name that SQL uses.
fn permanent_catalog_name(catalog_name string) string {
	return catalog_name.trim_string_left(temporary_catalog_prefix)
}

// is_temporary is true for the full name of a temporary object.
fn (e Identifier) is_temporary() bool {
	return is_temporary_catalog(e.catalog_name)
}

// as_temporary is the full name of the temporary object that has the same name
// in SQL. The name must have its catalog.
fn (e Identifier) as_temporary() Identifier {
	return Identifier{
		...e
		catalog_name: temporary_catalog_name(e.catalog_name)
	}
}

// as_permanent is the full name of the permanent object that has the same name
// in SQL.
fn (e Identifier) as_permanent() Identifier {
	return Identifier{
		...e
		catalog_name: permanent_catalog_name(e.catalog_name)
	}
}

// add_temporary_catalog adds the catalog for a new temporary object with the
// name, if the connection does not have it. Call it before the statement starts,
// because it runs statements. If the catalog of the name does not exist, the
// statement gives the error.
fn (mut conn Connection) add_temporary_catalog(name Identifier) ! {
	catalog_name := permanent_catalog_name(conn.resolve_identifier(name).catalog_name)
	temporary := temporary_catalog_name(catalog_name)
	if catalog_name in conn.catalogs && temporary !in conn.catalogs {
		conn.add_catalog(temporary, ':memory:', default_connection_options())!
	}
}

// temporary_catalog is the catalog of the temporary objects that a name can
// find. It is none if the connection has no temporary objects, or in the
// definition of a permanent object.
fn (conn &Connection) temporary_catalog(name Identifier) ?&CatalogConnection {
	if conn.in_saved_definition {
		return none
	}
	catalog_name := conn.resolve_identifier(name).catalog_name

	return conn.catalogs[temporary_catalog_name(catalog_name)] or { return none }
}

// temporary_table is the full name of the temporary table that a name finds, if
// there is one.
fn (conn &Connection) temporary_table(name Identifier) ?Identifier {
	catalog := conn.temporary_catalog(name)?
	table_name := conn.resolve_identifier(name).as_temporary()
	if table_name.storage_id() !in catalog.storage.tables {
		return none
	}

	return table_name
}

// temporary_relation is the full name of the temporary table or view that a name
// finds, if there is one.
fn (conn &Connection) temporary_relation(name Identifier) ?Identifier {
	if table_name := conn.temporary_table(name) {
		return table_name
	}
	catalog := conn.temporary_catalog(name)?
	view_name := conn.resolve_identifier(name).as_temporary()
	if !(catalog.storage.is_view(view_name.storage_id()) or { false }) {
		return none
	}

	return view_name
}

// temporary_object is the full name of the temporary object that a name finds, if
// there is one. The kind is one that named_object_key has.
fn (conn &Connection) temporary_object(kind u8, name Identifier) ?Identifier {
	catalog := conn.temporary_catalog(name)?
	object_name := conn.resolve_identifier(name).as_temporary()
	key := named_object_key(kind, object_name)
	objects := catalog.storage.read_visible_objects(key, key) or { return none }

	return if objects.len > 0 { object_name } else { none }
}

// resolve_qualifier is the full name of the table that qualifies a column
// reference. The table can be one that the statement creates, such as for a
// CHECK. Thus, it must be in tables, but not in the catalog.
fn (conn &Connection) resolve_qualifier(e Identifier, tables map[string]&Table) Identifier {
	qualifier := conn.resolve_table_name(e)
	temporary := qualifier.as_temporary()

	return if temporary.id() in tables { temporary } else { qualifier }
}

// resolve_qualifier_of is resolve_qualifier when table is the only table.
fn (conn &Connection) resolve_qualifier_of(e Identifier, table Identifier) Identifier {
	qualifier := conn.resolve_table_name(e)
	temporary := qualifier.as_temporary()

	return if temporary.id() == table.id() { temporary } else { qualifier }
}

// resolve_table_name is the full name of the table that qualifies the column
// reference, without the name of the column.
fn (conn &Connection) resolve_table_name(e Identifier) Identifier {
	return conn.resolve_identifier(Identifier{
		catalog_name: e.catalog_name
		schema_name:  e.schema_name
		entity_name:  e.entity_name
	})
}

// new_object_name is the full name of an object that a CREATE makes. The schema
// must exist. The first temporary object of a schema adds the schema to the
// catalog of the temporary objects.
fn (mut conn Connection) new_object_name(name Identifier, is_temporary bool) !Identifier {
	resolved := conn.resolve_schema_identifier(name)!
	check_writable_schema(resolved)!
	if !is_temporary {
		if conn.is_temporary_schema(resolved) {
			return sqlstate_42601('an object in a temporary schema must be TEMPORARY: ${resolved}')
		}

		return resolved
	}

	new_name := resolved.as_temporary()
	mut catalog := conn.catalog_for(new_name)
	if new_name.schema_name !in catalog.storage.schemas {
		catalog.storage.create_schema(new_name.schema_name, '', false)!
	}

	return new_name
}

// is_temporary_schema is true if the schema of a name with a catalog is a
// temporary schema. The other schemas in the catalog of the temporary objects are
// only copies (see new_object_name). The definition of a permanent object does not
// find a temporary schema.
fn (conn &Connection) is_temporary_schema(name Identifier) bool {
	catalog := conn.temporary_catalog(name) or { return false }

	return catalog.storage.schemas[name.schema_name].is_temporary
}

// create_temporary_schema creates the schema of CREATE TEMPORARY SCHEMA. The
// caller already looked for a schema that this connection can see.
fn (mut conn Connection) create_temporary_schema(name Identifier, character_set string) ! {
	mut permanent := conn.catalog_for(name)
	key := schema_object_key(name.schema_name)
	if permanent.storage.has_concurrent_objects(key, key)! {
		return sqlstate_40001('avoiding concurrent write on schema ${name.schema_name}')
	}

	mut catalog := conn.catalog_for(name.as_temporary())
	catalog.storage.create_schema(name.schema_name, character_set, true)!
}

// schema_character_set is the character set of the schema of a table or domain,
// which can be temporary.
fn (mut conn Connection) schema_character_set(name Identifier) string {
	full_name := if conn.is_temporary_schema(name) { name } else { name.as_permanent() }

	return conn.catalog_for(full_name).storage.schemas[name.schema_name].character_set
}

// has_table is true if a schema has a table or view with the name, which can be
// permanent or temporary.
fn (mut conn Connection) has_table(name Identifier) !bool {
	id := name.storage_id()
	for full_name in [name.as_permanent(), name.as_temporary()] {
		mut catalog := conn.catalogs[full_name.catalog_name] or { continue }
		if id in catalog.storage.tables || id in catalog.virtual_tables
			|| catalog.storage.is_view(id)! {
			return true
		}
	}

	return false
}

// has_index is has_table for an index.
fn (mut conn Connection) has_index(name Identifier) !bool {
	for full_name in [name.as_permanent(), name.as_temporary()] {
		mut catalog := conn.catalogs[full_name.catalog_name] or { continue }
		if name.storage_id() in catalog.storage.all_indexes()! {
			return true
		}
	}

	return false
}

// named_object_key is the key of an object in a file, for the kinds of objects
// that have the kind and the name in the key. The name of a cast is not an
// identifier (see cast_key).
fn named_object_key(kind u8, name Identifier) []u8 {
	mut key := [kind]
	if kind == `Y` {
		key << name.entity_name.bytes()
		return key
	}
	key << name.storage_id().bytes()

	return key
}

// has_object is has_table for a kind that named_object_key has.
fn (conn &Connection) has_object(kind u8, name Identifier) !bool {
	key := named_object_key(kind, name)
	for full_name in [name.as_permanent(), name.as_temporary()] {
		catalog := conn.catalogs[full_name.catalog_name] or { continue }
		if catalog.storage.read_visible_objects(key, key)!.len > 0 {
			return true
		}
	}

	return false
}

// schema_constraint_names are the names of the constraints of the other tables in
// the schema of a table. The tables can be permanent or temporary.
fn (conn &Connection) schema_constraint_names(table_name Identifier) []string {
	mut names := []string{}
	for full_name in [table_name.as_permanent(), table_name.as_temporary()] {
		catalog := conn.catalogs[full_name.catalog_name] or { continue }
		names << catalog.storage.schema_constraint_names(full_name)
	}

	return names
}

// schema_index_names is schema_constraint_names for the indexes.
fn (conn &Connection) schema_index_names(table_name Identifier) ![]string {
	mut names := []string{}
	for full_name in [table_name.as_permanent(), table_name.as_temporary()] {
		catalog := conn.catalogs[full_name.catalog_name] or { continue }
		names << catalog.storage.schema_index_names(full_name)!
	}

	return names
}

// check_name_of_other_connections is an error if a different connection has an
// object that prevents a new object with the name. The caller already looked in
// the sets that this connection can see. The object has one of the kinds, which
// are the same as in Storage.check_concurrent_name.
fn (mut conn Connection) check_name_of_other_connections(kinds []u8, name Identifier) ! {
	mut catalog := conn.catalog_for(name.as_permanent())
	if !name.is_temporary() {
		catalog.temporary_names.check_name(kinds, name)!
		return
	}

	// A different transaction possibly created a permanent object that this
	// connection cannot see yet.
	if catalog.storage.is_schema_snapshot_old() {
		return sqlstate_40001('avoiding concurrent change to the schema')
	}
	catalog.storage.isolation_start()!
	defer {
		catalog.storage.end_isolation()
	}
	for kind in kinds {
		catalog.storage.check_concurrent_name(kind, name)!
	}
}

// open_temporary_write_connection is open_write_connection for a statement that
// changes only temporary objects. It changes the catalogs in memory, and only
// reads the files. Thus, the statement does not wait for the transaction of a
// different connection to end.
//
// A connection that creates a permanent object has an exclusive lock on the file,
// so it cannot do so at the same time. But a SERIALIZABLE transaction can keep
// its changes in memory until it ends (see Storage.prepare_commit). The names of
// the objects that it created are then not visible here.
//
// The caller must call publish_temporary_names before it calls
// release_temporary_write_connection.
fn (mut conn Connection) open_temporary_write_connection() ! {
	conn.open_read_connection()!
	for _, mut catalog in conn.catalogs {
		if catalog.path == ':memory:' {
			catalog.open_write_connection()!
		}
	}
}

fn (mut conn Connection) release_temporary_write_connection() {
	for _, mut catalog in conn.catalogs {
		if catalog.path == ':memory:' {
			catalog.release_write_connection()
		}
	}
	conn.release_read_connection()
}

// temporary_view is the view of the temporary objects that adds rows to a view of
// the INFORMATION_SCHEMA, or to VSQL.OBJECT_PROPERTIES. Thus, these views have the
// temporary objects of the connection. SQL_IMPLEMENTATION_INFO does not need it,
// because it is about the database of the user, not about the catalog of the
// temporary objects.
fn (conn &Connection) temporary_view(name Identifier) ?VirtualTable {
	if (name.schema_name != information_schema_name || name.entity_name == 'SQL_IMPLEMENTATION_INFO')
		&& !(name.schema_name == vsql_schema_name && name.entity_name == 'OBJECT_PROPERTIES') {
		return none
	}
	catalog := conn.temporary_catalog(name)?

	return unsafe { catalog.virtual_tables[name.storage_id()] or { return none } }
}
