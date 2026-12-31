module vsql

// v021_show_extensions.v has the extensions of a connection, which SHOW
// EXTENSIONS (V021-01) and VSQL.EXTENSIONS (V605-01) show.
//
// An extension is code that a program enables on a connection, such as to
// register functions and virtual tables (see libvsql.h). vsql does not run
// the extension: the program does (libvsql does it for the extensions of a C
// program), and then it tells the connection with add_extension. To enable
// an extension later (see v022_set_extensions.v), vsql calls the function that
// add_extension gave.

// ExtensionInfo is the information of an extension of a connection.
pub struct ExtensionInfo {
pub:
	// name is the name of the extension.
	name string
	// version is the version of the extension, which is a semantic version
	// (such as "1.2.3"). It is "0.0.0" if the extension does not give one.
	version string = '0.0.0'
	// description says what the extension does. It can be empty.
	description string
pub mut:
	// is_enabled is true if the extension is enabled on the connection now, so
	// the connection has its functions and virtual tables.
	is_enabled bool
pub:
	// is_enabled_on_connection is true if the extension is enabled on each
	// connection when it starts.
	is_enabled_on_connection bool
	// enable registers the functions and virtual tables of the extension on
	// the connection. enable_extension and SET EXTENSIONS call it with the name
	// of the extension. It is nil if there is nothing to run.
	enable fn (mut conn Connection, name string) ! = unsafe { nil }
	// is_dynamic is true if the program loaded the code of the extension
	// while it ran, such as from a shared library. It is false if the
	// extension is part of the program.
	is_dynamic bool
}

// add_extension records an extension that the connection has, which can be
// enabled or not. SHOW EXTENSIONS and VSQL.EXTENSIONS show it until the
// connection closes.
pub fn (mut conn Connection) add_extension(extension ExtensionInfo) {
	conn.extensions << extension
}

// extensions_rows are the rows of VSQL.EXTENSIONS. The linkage is STATIC or
// DYNAMIC (see ExtensionInfo.is_dynamic).
fn (conn &Connection) extensions_rows() [][]Value {
	mut rows := [][]Value{}
	for extension in conn.extensions {
		linkage := if extension.is_dynamic { 'DYNAMIC' } else { 'STATIC' }
		rows << [new_varchar_value(extension.name), new_varchar_value(extension.version),
			new_varchar_value(extension.description), yes_or_no(extension.is_enabled),
			yes_or_no(extension.is_enabled_on_connection), new_varchar_value(linkage)]
	}

	return rows
}

// show_extensions_query is the query of SHOW EXTENSIONS (V021-01). It has no
// options.
const show_extensions_query = 'SELECT name, version, description, is_enabled, is_enabled_on_connection, linkage FROM vsql.extensions ORDER BY name'

fn (mut p Parser) show_extensions() !Stmt {
	p.flag(vsql_show_extensions)
	return show_fixed_query(show_extensions_query, p.ast_boxes)
}
