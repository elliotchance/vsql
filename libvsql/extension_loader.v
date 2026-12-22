module libvsql

import sync

// An extension is native code that adds functions and virtual tables to the
// connections of a program (see libvsql.h). It is compiled into the program
// or the library, so the program loads it when it starts. A constructor in the
// extension registers its entry point (VSQLRegisterExtension), and vsql calls
// the entry points for each connection. Thus, the program does not call
// anything, and vsql does not know which extension provided an object.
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
			return cli_error('08004', 'an extension failed with the result code ${rc}')
		}
	}
	dbc.extensions = total
}
