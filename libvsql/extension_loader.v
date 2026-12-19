module main

import dl
import sync

// An extension is native code that adds functions and virtual tables to the
// connections of a program (see libvsql.h). It is compiled into the program,
// or it is a shared library that the program links or loads. A constructor in
// the extension registers its entry point (VSQLRegisterExtension), and vsql
// calls the entry points for each connection. Thus, a program that compiles or
// links the extension does not call anything, and vsql does not know which
// extension provided an object.
//
// The library of an extension stays loaded until the process ends, because
// the functions that it registered point into it. Thus, there is nothing to
// unload.

// ExtensionEntry is the entry point of an extension.
type ExtensionEntry = fn (connection SQLInteger) int

// extension_entries are the entry points of the extensions that the process
// loaded, in the order that they registered.
__global extension_entries = []voidptr{}
__global extension_entries_mutex = sync.new_mutex()

// extension_libraries are the shared libraries that VSQLLoadExtension loaded,
// by path. A library is loaded once.
__global extension_libraries = map[string]voidptr{}
__global extension_libraries_mutex = sync.new_mutex()

// vsql_register_extension adds the entry point of an extension (see
// VSQL_EXTENSION in libvsql.h). A constructor of the extension calls it while
// the program loads the extension, so it registers the thread (like enter)
// before it allocates the entry.
@[export: 'VSQLRegisterExtension']
fn vsql_register_extension(entry voidptr) {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}
	extension_entries_mutex.lock()
	defer {
		extension_entries_mutex.unlock()
	}
	extension_entries << entry
}

// init_extensions calls the entry point of each extension that did not run for
// the connection yet, for the connection. The connection of the extension is
// the one of the handle, so the extension registers its objects with the
// SQL/CLI routines.
fn init_extensions(mut dbc Dbc, connection_handle i64) ! {
	extension_entries_mutex.lock()
	start := dbc.extensions
	total := extension_entries.len
	mut entries := []voidptr{}
	if start < total {
		entries = extension_entries[start..].clone()
	}
	extension_entries_mutex.unlock()

	for entry in entries {
		f := ExtensionEntry(entry)
		rc := f(SQLInteger(connection_handle))
		if rc != 0 {
			return cli_error('01000', 'an extension failed with the result code ${rc}')
		}
	}
	dbc.extensions = total
}

// VSQLLoadExtension is not part of the SQL/CLI, like the other routines of an
// extension. It loads the shared library at Path on the connection. Then it
// calls the entry points of the extensions in it that did not run for the
// connection yet. A program that links the library does not need it.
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
	extension_library(text)!
	init_extensions(mut dbc, i64(connection_handle))!

	return sql_success
}

// extension_library loads the shared library at path, or returns the handle
// that the process loaded before.
fn extension_library(path string) !voidptr {
	extension_libraries_mutex.lock()
	loaded := extension_libraries[path] or { unsafe { nil } }
	extension_libraries_mutex.unlock()
	if loaded != unsafe { nil } {
		return loaded
	}
	handle := dl.open_opt(path, dl.rtld_now) or {
		return cli_error('01000', 'cannot load ${path}: ${err.msg()}')
	}
	extension_libraries_mutex.lock()
	extension_libraries[path] = handle
	extension_libraries_mutex.unlock()

	return handle
}
