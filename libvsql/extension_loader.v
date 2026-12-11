module main

import dl
import sync

// Extensions are not part of the SQL/CLI, so their routines start with VSQL
// instead of SQL (see libvsql.h).
//
// VSQLLoadExtension loads the extension in a shared library, and calls its
// entry point (vsql_extension_init) with the handle of the connection. The
// extension then registers its functions and virtual tables with the SQL/CLI
// routines of this library (VSQLCreateFunction and so on).
//
// The library stays loaded until the process ends, because the functions that
// it registered point into it. Thus, there is nothing to unload, and vsql does
// not know which extension provided an object.

// extension_libraries are the shared libraries that the process loaded, by
// path. A library is loaded once, and each connection calls its entry point.
__global extension_libraries = map[string]voidptr{}
__global extension_libraries_mutex = sync.new_mutex()

// ExtensionEntry is the entry point of an extension.
type ExtensionEntry = fn (connection SQLInteger) int

@[export: 'VSQLLoadExtension']
fn vsql_load_extension(connection_handle SQLInteger, path &char, path_length i16) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	mut dbc := dbcs[i64(connection_handle)] or { return sql_invalid_handle }
	dbc.diag.clear()

	return load_extension(mut dbc, connection_handle, path, path_length) or {
		dbc.diag.error(err)
	}
}

fn load_extension(mut dbc Dbc, connection_handle SQLInteger, path &char, path_length i16) !i16 {
	if path == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}
	text := input_string(path, i64(path_length))!
	handle := extension_library(text)!
	entry_symbol := dl.sym(handle, 'vsql_extension_init')
	if entry_symbol == unsafe { nil } {
		return cli_error('01000', '${text} is not a vsql extension: it has no vsql_extension_init')
	}
	entry := ExtensionEntry(entry_symbol)
	rc := entry(connection_handle)
	if rc != 0 {
		return cli_error('01000', 'the extension ${text} failed with the result code ${rc}')
	}

	return sql_success
}

// extension_library loads the shared library at path, or returns the handle
// that the process loaded before.
fn extension_library(path string) !voidptr {
	extension_libraries_mutex.lock()
	defer {
		extension_libraries_mutex.unlock()
	}
	if handle := extension_libraries[path] {
		return handle
	}
	handle := dl.open_opt(path, dl.rtld_now) or {
		return cli_error('01000', 'cannot load ${path}: ${err.msg()}')
	}
	extension_libraries[path] = handle

	return handle
}
