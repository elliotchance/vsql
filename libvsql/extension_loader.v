module libvsql

import dl
import os
import vsql

// An extension is native code that adds functions and virtual tables to the
// connections of a program (see libvsql.h). A constructor in the extension sets
// its options (VSQLSetExtensionOption) and registers it
// (VSQLRegisterExtension) when its code loads. There are two types:
//
// - A static extension is compiled into the program, the library or the vsql
//   command, so the program loads it when it starts. vsql enables it on a
//   connection when the connection starts, or when SET EXTENSIONS does.
//   Thus, the program does not call anything.
// - A dynamic extension is a shared library that the program loads on a
//   connection while it runs (VSQLLoadExtension). This also enables it, on
//   that connection only. The library loads one time for the process (see
//   load_library).
//
// vsql does not know which extension provided an object. The code of an
// extension stays loaded until the process ends, because the functions that
// it registered point into it. Thus, there is nothing to unload.

// Extension has the layout of struct VSQLExtension in libvsql.h.
struct Extension {
	name &char = unsafe { nil }
mut:
	version               &char = unsafe { nil }
	description           &char = unsafe { nil }
	enabled_on_connection SQLInteger
	enable                fn (extension &Extension, connection SQLInteger, state &voidptr) int = unsafe { nil }
	disable               fn (extension &Extension, state voidptr) = unsafe { nil }
	next                  &Extension
}

// EnabledExtension is an extension that ran on a connection, with the State
// that its VSQL_EXTENSION_ENABLE set for that connection.
struct EnabledExtension {
	extension &Extension
mut:
	state voidptr
}

// The options of VSQLSetExtensionOption, which have the same names in
// libvsql.h.
const vsql_extension_version = 1
const vsql_extension_description = 2
const vsql_extension_enabled_on_connection = 3

// cli_extensions is the first extension that registered. It has no value in
// V, so it is zero in static memory. Thus, V does not set it when V initializes
// its runtime. This is necessary because the constructor of an extension can
// run before that, such as in the vsql command.
__global cli_extensions &Extension

// cli_loading is true while load_library loads a shared library. Then
// VSQLRegisterExtension adds the extensions to cli_loading_extensions, and
// not to cli_extensions. They have no value in V for the same reason as
// cli_extensions.
__global cli_loading bool
__global cli_loading_extensions &Extension

// cli_loaded has the first extension of each shared library that load_library
// loaded, by the real path of the library.
__global cli_loaded = map[string]&Extension{}

// cli_extension_paths are the shared libraries that attach_connection loads
// on each connection (see load_extensions_on_open).
__global cli_extension_paths = []string{}

// cli_attached are the SQL-connections that attach_connection made, by the
// address of the connection.
__global cli_attached = map[voidptr]i64{}

// VSQLRegisterExtension adds the extension to the end of the list, so that
// vsql calls the extensions in the order that they registered. Each extension
// has its node in static memory, so it does not allocate, and it does not use
// V's runtime. The list is the one of the shared library that load_library
// loads now, or the list of the static extensions.
@[export: 'VSQLRegisterExtension']
@[markused]
fn vsql_register_extension(mut extension Extension) {
	unsafe {
		if cli_loading {
			if cli_loading_extensions == nil {
				extension.next = nil
				cli_loading_extensions = extension
				return
			}
		} else if cli_extensions == nil {
			extension.next = nil
			cli_extensions = extension
			return
		}
		mut last := if cli_loading { cli_loading_extensions } else { cli_extensions }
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

// VSQLSetExtensionOption sets an option of an extension before it registers. As
// with VSQLRegisterExtension, V's runtime can be missing, so it only keeps the
// value in the static memory of the extension.
@[export: 'VSQLSetExtensionOption']
@[markused]
fn vsql_set_extension_option(mut extension Extension, option SQLInteger, value voidptr) i16 {
	unsafe {
		if option == vsql_extension_version {
			extension.version = &char(value)
		} else if option == vsql_extension_description {
			extension.description = &char(value)
		} else if option == vsql_extension_enabled_on_connection {
			extension.enabled_on_connection = if value == nil { 0 } else { 1 }
		} else {
			return sql_error
		}
	}

	return sql_success
}

// VSQLGetExtensionOption puts the value of an option (or its default) into the
// variable of the extension: a pointer to a string, or an SQLINTEGER.
@[export: 'VSQLGetExtensionOption']
@[markused]
fn vsql_get_extension_option(extension &Extension, option SQLInteger, value voidptr) i16 {
	unsafe {
		if option == vsql_extension_version {
			*(&&char(value)) = if extension.version == nil { c'0.0.0' } else { extension.version }
		} else if option == vsql_extension_description {
			*(&&char(value)) = if extension.description == nil {
				c''
			} else {
				extension.description
			}
		} else if option == vsql_extension_enabled_on_connection {
			*(&SQLInteger(value)) = extension.enabled_on_connection
		} else {
			return sql_error
		}
	}

	return sql_success
}

// init_extensions adds the static extensions to a connection that just opened,
// and enables those that are enabled on a connection when it starts
// (VSQLExtensionEnabledOnConnection). If one fails, the connection is not
// established (08004).
fn init_extensions(connection_handle i64, mut conn vsql.Connection) ! {
	run_extensions(unsafe { cli_extensions }, connection_handle, mut conn, false, '08004')!
}

// enable_on runs the VSQL_EXTENSION_ENABLE of the extension on the connection. The
// connection keeps the State also if the extension fails, because the extension
// can have objects that use it (see Dbc.disable_extensions).
fn (extension &Extension) enable_on(connection_handle i64) int {
	mut enabled := &EnabledExtension{
		extension: unsafe { extension }
	}
	if mut dbc := cli_dbcs[connection_handle] {
		dbc.enabled_extensions << enabled
	}

	return extension.enable(extension, SQLInteger(connection_handle), &enabled.state)
}

// disable_extensions runs the VSQL_EXTENSION_DISABLE of each extension that ran
// on the connection, one time for each VSQL_EXTENSION_ENABLE. The last one that
// ran is the first. The connection is closed, so vsql does not call the objects
// of the extensions again.
fn (mut dbc Dbc) disable_extensions() {
	enabled := dbc.enabled_extensions.reverse()
	dbc.enabled_extensions = []
	for e in enabled {
		if e.extension.disable != unsafe { nil } {
			e.extension.disable(e.extension, e.state)
		}
	}
}

// run_extensions adds each extension of a list to a connection, and enables it
// if it is dynamic or enabled on each connection. The connection of the
// extension is the one of the handle, so the extension registers its objects
// with the SQL/CLI routines. It stops at the first extension that fails. The
// connection gets the information of each extension that did not fail, also of
// those that are not enabled (see SHOW EXTENSIONS).
fn run_extensions(first &Extension, connection_handle i64, mut conn vsql.Connection, is_dynamic bool, sqlstate string) ! {
	mut extension := unsafe { first }
	for extension != unsafe { nil } {
		enabled_on_connection := extension.enabled_on_connection != 0
		enabled := is_dynamic || enabled_on_connection
		if enabled {
			rc := run_extension(extension, connection_handle, mut conn)!
			if rc != 0 {
				return cli_error(sqlstate, 'an extension failed with the result code ${rc}')
			}
		}
		conn.add_extension(vsql.ExtensionInfo{
			name:                     extension_string(extension.name, '')
			version:                  extension_string(extension.version, '0.0.0')
			description:              extension_string(extension.description, '')
			is_enabled:               enabled
			is_enabled_on_connection: enabled_on_connection
			enable:                   enable_extension
			is_dynamic:               is_dynamic
		})
		extension = extension.next
	}
}

// run_extension runs the VSQL_EXTENSION_ENABLE of an extension, and returns its
// result. The first SQL-statement that the extension executes can start an
// SQL-transaction (see execute_statement). The program did not start it, so it
// ends here: with a commit, or with a rollback if the extension failed. An
// SQL-transaction that was already active continues.
fn run_extension(extension &Extension, connection_handle i64, mut conn vsql.Connection) !int {
	was_active := conn.in_transaction()
	rc := extension.enable_on(connection_handle)
	if !was_active && conn.in_transaction() {
		db_query(mut conn, if rc == 0 { 'COMMIT' } else { 'ROLLBACK' })!
	}

	return rc
}

// enable_extension enables the extension with the name on a connection that is
// open, for SET EXTENSIONS and vsql.Connection.enable_extension. It is a static
// extension, because a dynamic extension is enabled when it loads.
//
// The routine that executes a SET EXTENSIONS holds the mutex of the
// SQL-environment (see threads.v). Thus, this thread owns the cli_registry
// while the extension runs, the same as when Connect runs it. The routines that
// the extension calls then do not lock a mutex again.
fn enable_extension(mut conn vsql.Connection, name string) ! {
	entry := enter(0, 0)
	defer {
		entry.leave()
	}
	mut handle := i64(0)
	for h, dbc in cli_dbcs {
		if c := dbc.conn {
			if voidptr(c) == voidptr(conn) {
				handle = h
			}
		}
	}

	mut extension := unsafe { cli_extensions }
	for extension != unsafe { nil } {
		if extension_string(extension.name, '') == name {
			rc := run_extension(extension, handle, mut conn)!
			if rc != 0 {
				return cli_error('38000', 'the extension ${name} failed with the result code ${rc}')
			}
			return
		}
		extension = extension.next
	}
}

// load_library loads a shared library and returns the first of the
// extensions that its constructors registered. The library loads one time for
// the process, because its constructors run only when it loads. Thus, the next
// connection that loads the same file gets the same extensions. A library
// that the program loaded in a different way (such as a library that it
// links) has no extensions here: they are static.
fn load_library(path string) !&Extension {
	key := os.real_path(path)
	if first := cli_loaded[key] {
		return first
	}

	cli_loading_extensions = unsafe { nil }
	cli_loading = true
	handle := dl.open_opt(key, dl.rtld_now) or {
		cli_loading = false
		return cli_error('HY000', 'cannot load the extension ${path}: ${err.msg()}')
	}
	cli_loading = false
	first := cli_loading_extensions
	if first == unsafe { nil } {
		dl.close(handle)
		return cli_error('HY000', '${path} has no extension, or the program already loaded it')
	}
	cli_loaded[key] = first

	return first
}

// load_extension loads the dynamic extensions of a shared library on a
// connection. The objects that an extension registered before a later one
// failed stay on the connection.
fn load_extension(connection_handle i64, mut conn vsql.Connection, path string) ! {
	first := load_library(path)!
	run_extensions(first, connection_handle, mut conn, true, 'HY000')!
}

// VSQLLoadExtension loads the extensions of a shared library on an
// established connection (see libvsql.h).
@[export: 'VSQLLoadExtension']
fn vsql_load_extension(connection_handle SQLInteger, path &char, path_length i16) i16 {
	entry := enter(sql_handle_dbc, i64(connection_handle))
	defer {
		entry.leave()
	}
	mut dbc := cli_dbcs[i64(connection_handle)] or { return sql_invalid_handle }
	dbc.diag.clear()

	return load_extension_of_dbc(mut dbc, path, path_length) or { dbc.diag.error(err) }
}

fn load_extension_of_dbc(mut dbc Dbc, path &char, path_length i16) !i16 {
	mut conn := dbc.conn or { return cli_error('08003', 'connection does not exist') }
	if path == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}
	load_extension(dbc.handle, mut conn, input_string(path, i64(path_length))!)!

	return sql_success
}

// extension_string is a string of a struct VSQLExtension, or the default if
// the extension does not have it.
fn extension_string(s &char, default string) string {
	if s == unsafe { nil } {
		return default
	}

	return unsafe { cstring_to_vstring(s) }
}

// attach_connection runs the extensions on a connection that the program
// opened with vsql.open_database, and not with Connect (see
// use_connection_hooks). It makes an SQL-environment and an SQL-connection
// for the connection, which the extensions get as their handle. The static
// extensions run first, and then the dynamic extensions of
// load_extensions_on_open.
// detach_connection disables the extensions and frees the handles when the
// connection closes.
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

	init_extensions(dbc_handle, mut conn)!
	for path in cli_extension_paths {
		load_extension(dbc_handle, mut conn, path)!
	}
}

pub fn detach_connection(mut conn vsql.Connection) ! {
	entry := enter(0, 0)
	defer {
		entry.leave()
	}
	h := cli_attached[voidptr(conn)] or { return }
	cli_attached.delete(voidptr(conn))
	if mut dbc := cli_dbcs[h] {
		dbc.disable_extensions()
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

// load_extensions_on_open makes attach_connection load the dynamic extensions
// of these shared libraries on each connection that the program opens after
// this (see use_connection_hooks), in this order. The vsql command uses it for
// its -extension flags.
pub fn load_extensions_on_open(paths []string) {
	cli_extension_paths << paths
}
