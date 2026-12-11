// extensions.v has the extensions that a program registers on a connection,
// which adds SQL objects and functions to the database. They are like the
// extensions of PostgreSQL, but the program provides them: vsql has no shared
// libraries, so the functions of an extension are the V functions that the
// program registers (see Connection.create_function).

module vsql

// An Extension is a bundle of SQL objects and functions that a program
// registers on a connection, and installs in its catalog (see
// Connection.register_extension and CREATE EXTENSION).
//
// It is like an extension of PostgreSQL: the SQL objects are in the database,
// but the native functions come from the program that opens it (as PostgreSQL
// needs the library of the extension on the server).
pub struct Extension {
pub:
	// name is the name of the extension, such as "uuid". It is a regular
	// identifier, and it is uppercase, like every other name in the catalog.
	name string
	// version is the version of the extension, such as "1.2.0", which a later
	// version of the extension can upgrade.
	version string
	// requires are the names of the extensions that must be installed before
	// this one, in order.
	requires []string
	// upgrade are the scripts that upgrade an installed extension from an
	// older version to a newer one (see ALTER EXTENSION ... UPDATE). The
	// version of the extension is the newest one.
	upgrade []ExtensionUpgrade
	// install adds the objects of the extension to the current catalog (such
	// as its functions and virtual tables) and registers its functions. It
	// gets an ExtensionContext, which does not refer to the connection (a
	// closure that refers to the connection would stop it from being freed).
	// It runs one time, when CREATE EXTENSION installs the extension, and can
	// be nil.
	install ExtensionInstallFn = unsafe { nil }
	// register adds the native functions of the extension to the connection.
	// It runs each time the program registers the extension (see
	// register_extension), because the functions are not in the file (like the
	// library of a PostgreSQL extension, the program must provide them when it
	// opens the database). It can be nil.
	register ExtensionInstallFn = unsafe { nil }
}

// An ExtensionUpgrade upgrades an installed extension from version from to
// version to (see Extension.upgrade).
pub struct ExtensionUpgrade {
pub:
	from string
	to   string
	// run makes the change. It gets an ExtensionContext, like
	// Extension.install.
	run ExtensionInstallFn = unsafe { nil }
}

// ExtensionInstallFn is the function that installs or upgrades an extension
// (see Extension.install and ExtensionUpgrade.run). It gets an
// ExtensionContext, which has the methods that an extension can use.
pub type ExtensionInstallFn = fn (mut ctx ExtensionContext) !

// An ExtensionContext is the argument of an ExtensionInstallFn. It adds
// objects and functions to the connection that installs the extension.
//
// It has no method that runs a statement (such as query), because a statement
// cannot run a different statement: it would lock the file again.
pub struct ExtensionContext {
pub:
	// schema_name is the schema that the extension is installed in.
	schema_name string
	// old_version is empty for an install, and the installed version for an
	// upgrade.
	old_version string
	// new_version is the version that the function makes.
	new_version string
mut:
	conn &Connection
}

// create_function registers a function, like Connection.create_function.
pub fn (mut ctx ExtensionContext) create_function(statement string, func fn (FunctionContext, []Value) !Value) !ExternalFunction {
	return ctx.conn.create_function(statement, func)
}

// create_virtual_table registers a virtual table, like
// Connection.create_virtual_table. Its name can use ctx.schema_name.
pub fn (mut ctx ExtensionContext) create_virtual_table(create_table string, data VirtualTableProviderFn) ! {
	return ctx.conn.create_virtual_table(create_table, data)
}

// extension_name checks the name of an extension, and returns it in uppercase,
// like every other name in the catalog. A name that is not a regular
// identifier, or that is too long, is an error 42602.
fn extension_name(name string) !string {
	if name == '' || name.runes().len > max_identifier_length || !is_regular_identifier(name) {
		return sqlstate_42602('invalid extension name: "${name}"')
	}

	return name.to_upper()
}

// register_extension adds an extension that the connection can install with
// CREATE EXTENSION (see v020_extension.v). The name is a regular identifier,
// which is uppercased:
//
// - A name that is not a regular identifier, or that is too long, is an error
//   42602.
// - A name that is registered already is an error 42710.
// - A version that is empty is an error 22023.
// - A name in requires that is not registered is an error 42704.
pub fn (mut conn Connection) register_extension(ext Extension) ! {
	name := extension_name(ext.name)!
	if name in conn.extensions {
		return sqlstate_42710('extension', name)
	}
	if ext.version == '' {
		return sqlstate_22023('the version of an extension cannot be empty')
	}
	mut requires := []string{}
	for required in ext.requires {
		r := extension_name(required)!
		if r !in conn.extensions {
			return sqlstate_42704('extension', r)
		}
		requires << r
	}

	conn.extensions[name] = Extension{
		...ext
		name:     name
		requires: requires
	}
	if ext.register != unsafe { nil } {
		mut ctx := ExtensionContext{
			conn:        conn
			new_version: ext.version
		}
		ext.register(mut ctx) or {
			conn.extensions.delete(name)
			return err
		}
	}
	conn.plan_cache.epoch++
}

// registered_extensions returns the extensions that register_extension added,
// sorted by name.
fn (conn &Connection) registered_extensions() []Extension {
	mut extensions := conn.extensions.values()
	extensions.sort(a.name < b.name)

	return extensions
}

// register_extensions_view adds VSQL.EXTENSIONS to a catalog. It has a row for
// each registered extension and each installed one, with its version, the
// version that is installed (NULL if it is not installed) and the extensions
// that it requires. A version without the extension (which a different
// program installed) is in the row too.
fn register_extensions_view(mut catalog CatalogConnection) ! {
	cd := information_schema_character_data
	register_vsql_view(mut catalog, 'CREATE TABLE EXTENSIONS (
		NAME ${information_schema_sql_identifier} NOT NULL,
		VERSION ${cd} NOT NULL,
		INSTALLED_VERSION ${cd},
		SCHEMA ${information_schema_sql_identifier},
		REQUIRES ${cd} NOT NULL
	)', vsql_extensions_view, fn (mut t VirtualTable) ! {
		catalog_connection := t.conn.catalog_for(t.create_table_stmt.table_name)
		mut names := t.conn.extensions.keys()
		for name, _ in catalog_connection.storage.extensions {
			if name !in names {
				names << name
			}
		}
		names.sort()
		for name in names {
			registered := t.conn.extensions[name] or { Extension{} }
			installed := catalog_connection.storage.extension(name) or { ExtensionObject{} }
			version := if registered.name != '' { registered.version } else { installed.version }
			installed_version := if installed.name != '' {
				new_varchar_value(installed.version)
			} else {
				new_null_value(.is_varchar)
			}
			schema_name := if installed.name != '' {
				new_varchar_value(installed.schema_name)
			} else {
				new_null_value(.is_varchar)
			}
			t.next_values([new_varchar_value(name), new_varchar_value(version), installed_version,
				schema_name, new_varchar_value(registered.requires.join(', '))])
		}
		t.done()
	})!
}
