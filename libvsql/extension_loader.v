module libvsql

import dl
import sync
import vsql

// An extension is native code that adds functions and virtual tables to the
// connections of a program (see libvsql.h). It is compiled into the program,
// the library or the vsql command, or it is a shared library that the program
// loads with VSQLLoadExtension. A constructor in the extension registers its
// entry point (VSQLRegisterExtension), and vsql calls the entry points
// for each connection. Thus, the program does not call anything, and vsql does
// not know which extension provided an object.
//
// The code of an extension stays loaded until the process ends, because the
// functions that it registered point into it. Thus, there is nothing to
// unload.

// Extension has the layout of struct VSQLExtension in libvsql.h.
struct Extension {
	init fn (connection SQLInteger) int = unsafe { nil }
mut:
	next &Extension
}

// cli_extensions is the first extension that registered. It has no value in
// V, so it is zero in static memory. Thus, V does not set it when V initializes
// its runtime. This is necessary because the constructor of an extension can
// run before that, such as in the vsql command.
__global cli_extensions &Extension

// cli_attached are the SQL-connections that attach_connection made, by the
// address of the connection.
__global cli_attached = map[voidptr]i64{}

// extension_cursors are the last extensions that ran for a connection, by its
// handle. VSQLLoadExtension runs only the extensions that registered after
// that point, on the connection that loads the library.
__global extension_cursors = map[i64]&Extension{}

// extension_libraries are the shared libraries that VSQLLoadExtension loaded,
// by path. A library is loaded one time.
__global extension_libraries = map[string]voidptr{}
__global extension_libraries_mutex = sync.new_mutex()

// VSQLRegisterExtension adds the extension to the end of the list, so that
// vsql calls the extensions in the order that they registered. Each extension
// has its node in static memory, so it does not allocate, and it does not use
// V's runtime.
@[export: 'VSQLRegisterExtension']
@[markused]
fn vsql_register_extension(mut extension Extension) {
	unsafe {
		if cli_extensions == nil {
			extension.next = nil
			cli_extensions = extension
			return
		}
		mut last := cli_extensions
		for {
			if last == extension {
				return
			}
			if last.next == nil {
				break
			}
			last = last.next
		}
		extension.next = nil
		last.next = extension
	}
}

// init_extensions calls the entry point of each extension that did not run for
// the connection yet. The connection of the extension is the one of the handle,
// so the extension registers its objects with the SQL/CLI routines. It stops
// at the first extension that fails.
fn init_extensions(connection_handle i64) ! {
	previous := extension_cursors[connection_handle] or { unsafe { nil } }
	mut extension := if previous == unsafe { nil } {
		unsafe { cli_extensions }
	} else {
		previous.next
	}
	mut last := previous
	for extension != unsafe { nil } {
		rc := extension.init(SQLInteger(connection_handle))
		if rc != 0 {
			return cli_error('08004', 'an extension failed with the result code ${rc}')
		}
		last = extension
		extension = extension.next
	}
	extension_cursors[connection_handle] = last
}

// VSQLLoadExtension is not part of the SQL/CLI, like the other routines of an
// extension. It loads the shared library at Path on the connection, then calls
// the entry points of its extensions for the connection. A program that links
// the library does not need it.
@[export: 'VSQLLoadExtension']
fn vsql_load_extension(connection_handle SQLInteger, path &char, path_length i16) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	mut dbc := cli_dbcs[i64(connection_handle)] or { return sql_invalid_handle }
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
	init_extensions(i64(connection_handle))!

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

// attach_connection runs the extensions on a connection that the program
// opened with vsql.open_database, and not with Connect (see
// use_connection_hooks). It makes an SQL-environment and an SQL-connection
// for the connection, which the extensions get as their handle.
// detach_connection frees them when the connection closes.
pub fn attach_connection(mut conn vsql.Connection) ! {
	entry := enter(0, 0)
	env_handle := new_handle()
	cli_envs[env_handle] = &Env{}
	dbc_handle := new_handle()
	cli_dbcs[dbc_handle] = &Dbc{
		handle: dbc_handle
		env:    env_handle
		conn:   conn
	}
	cli_attached[voidptr(conn)] = dbc_handle
	entry.leave()

	init_extensions(dbc_handle)!
}

pub fn detach_connection(mut conn vsql.Connection) ! {
	entry := enter(0, 0)
	defer {
		entry.leave()
	}
	h := cli_attached[voidptr(conn)] or { return }
	cli_attached.delete(voidptr(conn))
	extension_cursors.delete(h)
	if dbc := cli_dbcs[h] {
		cli_envs.delete(dbc.env)
	}
	cli_dbcs.delete(h)
}

// use_connection_hooks makes vsql run the extensions on each connection that
// the program opens with vsql.open_database. A program that has vsql and
// libvsql in it, such as the vsql command, calls it one time when it starts.
// A program that uses the library does not need it, because Connect runs the
// extensions.
pub fn use_connection_hooks() {
	vsql.set_connection_hooks(attach_connection, detach_connection)
}
