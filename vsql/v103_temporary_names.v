module vsql

import os

// This file contains how a connection tells the other connections the names of
// its temporary objects (see v103_temporary_objects.v). The other connections
// need the names to know that:
//
// - They cannot create a permanent object or schema with one of the names.
// - They cannot drop a schema that has one of the objects.
//
// The objects are only in the memory of their connection. Thus, a connection
// with temporary objects writes a file next to the database file. The file has
// only the names. A second file has a lock that the connection holds while it is
// open. The operating system releases the lock when the process stops. Thus, if a
// connection can get the lock, the names are not in use, and it deletes the
// files.
//
// A connection writes the names while it has the exclusive lock of the database
// file (see Connection.finish_write). A connection that creates or drops an
// object has the same lock when it reads the names.
//
// A catalog in memory has only one connection, so it does not need the files.

// TemporaryNames are the names of the temporary objects of a connection, for one
// database file.
struct TemporaryNames {
mut:
	// database_path is empty for a catalog in memory.
	database_path string
	// path is the file with the names. It is empty before the first name.
	path    string
	session SessionLock
	// names are the lines of the file, see temporary_name_line.
	names []string
	// schema_loads is Storage.schema_loads of the temporary catalog when vsql
	// last compared the names.
	schema_loads u64
}

// temporary_name_line is the line of an object in the file. The kind is the same
// as in Storage.check_concurrent_name.
fn temporary_name_line(kind u8, name Identifier) string {
	return '${kind.ascii_str()} ${escape_line(delimit_identifier(name.schema_name))} ${escape_line(name.storage_id())}'
}

// line_escapes are the characters that escape_line replaces, each with what
// replaces it.
const line_escapes = ['%', '%25', '\n', '%0A', '\r', '%0D', ' ', '%20']

// escape_line makes sure that a name is on one line, and that a space only
// separates the parts of a line.
fn escape_line(name string) string {
	return name.replace_each(line_escapes)
}

// temporary_name_lines are the lines for all of the objects in the catalog.
fn (mut catalog CatalogConnection) temporary_name_lines() ![]string {
	mut lines := []string{}
	for _, schema in catalog.storage.schemas {
		if schema.is_temporary {
			lines << temporary_name_line(`S`, Identifier{
				schema_name: schema.name
			})
		}
	}
	for _, table in catalog.storage.tables {
		lines << temporary_name_line(`T`, table.name)
	}
	for _, view in catalog.storage.all_views()! {
		lines << temporary_name_line(`W`, view.name)
	}
	for _, index in catalog.storage.all_indexes()! {
		lines << temporary_name_line(`N`, Identifier{
			schema_name: index.table_name.schema_name
			entity_name: index.name.entity_name
		})
	}
	for sequence in catalog.storage.sequences()! {
		lines << temporary_name_line(`Q`, sequence.name)
	}
	for function in catalog.storage.all_sql_functions(catalog.catalog_name)! {
		lines << temporary_name_line(`K`, function.name)
	}
	for _, domain in catalog.storage.domains {
		lines << temporary_name_line(`D`, domain.name)
	}
	for _, collation in catalog.storage.collations {
		lines << temporary_name_line(`O`, collation.name)
	}
	for character_set in catalog.storage.character_sets()! {
		lines << temporary_name_line(`H`, character_set.name)
	}
	for translation in catalog.storage.translations()! {
		lines << temporary_name_line(`U`, translation.name)
	}
	for _, cast in catalog.storage.casts {
		lines << temporary_name_line(`Y`, Identifier{
			entity_name: cast_name(cast)
		})
	}
	lines.sort()

	return lines
}

// publish_temporary_names writes the names of the temporary objects, if they
// changed.
fn (mut conn Connection) publish_temporary_names() ! {
	for catalog_name, mut catalog in conn.catalogs {
		if catalog.temporary_names.database_path == '' {
			continue
		}
		mut temporary := conn.catalogs[temporary_catalog_name(catalog_name)] or { continue }
		if temporary.storage.schema_loads == catalog.temporary_names.schema_loads {
			continue
		}

		catalog.temporary_names.publish(temporary.temporary_name_lines()!)!
		catalog.temporary_names.schema_loads = temporary.storage.schema_loads
	}
}

fn (mut n TemporaryNames) publish(names []string) ! {
	if names == n.names {
		return
	}

	if n.path == '' {
		// The address is different for each connection of the process.
		id := u64(voidptr(&n)).hex()
		n.path = '${n.database_path}.temporary.${os.getpid()}.${id}'
		lock_path := '${n.path}.lock'
		n.session = new_session_lock(lock_path)
		n.session.acquire()!
	}

	// A different connection can read the file now, if a ROLLBACK does not have
	// the lock of the database file. Thus, the file must always be complete.
	new_path := '${n.path}.new'
	text := names.join('\n')
	os.write_file(new_path, text) or {
		return sqlstate_58030('unable to write ${new_path}: ${err}')
	}
	os.mv(new_path, n.path, overwrite: true) or {
		return sqlstate_58030('unable to write ${n.path}: ${err}')
	}
	n.names = names
}

// close deletes the files, when the connection closes.
fn (mut n TemporaryNames) close() {
	if n.path == '' {
		return
	}

	os.rm(n.path) or {}
	n.session.close()
	os.rm('${n.path}.lock') or {}
	n.path = ''
	n.names = []
}

// others are the lines of the files of the other connections that are open.
fn (n &TemporaryNames) others() ![]string {
	mut others := []string{}
	if n.database_path == '' {
		return others
	}

	directory := os.dir(n.database_path)
	database_name := os.base(n.database_path)
	prefix := '${database_name}.temporary.'
	files := os.ls(directory) or {
		return sqlstate_58030('unable to read ${directory}: ${err}')
	}
	for file in files {
		if !file.starts_with(prefix) || file.ends_with('.lock') || file.ends_with('.new') {
			continue
		}
		path := os.join_path_single(directory, file)
		if n.path != '' && os.base(n.path) == file {
			continue
		}

		mut held := new_session_lock('${path}.lock')
		if held.try_lock_exclusive()! {
			os.rm(path) or {}
			held.close()
			os.rm('${path}.lock') or {}
			continue
		}

		// The connection possibly closed after the check of its lock.
		text := os.read_file(path) or { continue }
		others << text.split('
')
	}

	return others
}

// check_name is an error if a different connection has a temporary object with
// the name.
fn (n &TemporaryNames) check_name(kinds []u8, name Identifier) ! {
	lines := kinds.map(temporary_name_line(it, name))
	if n.others()!.any(it in lines) {
		return duplicate_object(kinds[0], '${name} is a temporary object of another connection')
	}
}

// duplicate_object is the error for a new object if its schema already has an
// object with the name. The kind is the same as in Storage.check_concurrent_name.
fn duplicate_object(kind u8, message string) IError {
	return match kind {
		`N` { sqlstate_42p07('index', message) }
		`Q` { sqlstate_42p07('sequence', message) }
		`K` { sqlstate_42723(message) }
		`D` { sqlstate_42710('domain', message) }
		`M` { sqlstate_42710('type', message) }
		`O` { sqlstate_42710('collation', message) }
		`H` { sqlstate_42710('character set', message) }
		`U` { sqlstate_42710('translation', message) }
		`Y` { sqlstate_42710('cast', message) }
		else { sqlstate_42p07('table', message) }
	}
}

// check_new_schema is an error if a different connection has a temporary schema
// with the name.
fn (n &TemporaryNames) check_new_schema(schema_name string) ! {
	line := temporary_name_line(`S`, Identifier{
		schema_name: schema_name
	})
	if line in n.others()! {
		return sqlstate_42p06('${schema_name} is a temporary schema of another connection')
	}
}

// check_schema is an error if a different connection has a temporary object in
// the schema.
fn (n &TemporaryNames) check_schema(schema_name string) ! {
	schema := escape_line(delimit_identifier(schema_name))
	if n.others()!.any(it.all_after_first(' ').all_before(' ') == schema) {
		return sqlstate_2bp01('${schema_name}: another connection has temporary objects in the schema')
	}
}
