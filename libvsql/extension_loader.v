module libvsql

import vsql

// An extension is native code that adds functions and virtual tables to the
// connections of a program (see libvsql.h). It is compiled into the program,
// the library or the vsql command, so the program loads it when it starts. A
// constructor in the extension registers its entry point
// (VSQLRegisterExtension), and vsql calls the entry points
// for each connection. Thus, the program does not call anything, and vsql does
// not know which extension provided an object.
//
// The code of an extension stays loaded until the process ends, because the
// functions that it registered point into it. Thus, there is nothing to
// unload.

// Extension has the layout of struct VSQLExtension in libvsql.h.
struct Extension {
	name        &char = unsafe { nil }
	version     &char = unsafe { nil }
	description &char = unsafe { nil }
	init        fn (connection SQLInteger) int = unsafe { nil }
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

// init_extensions calls the entry point of each extension for a connection
// that just opened. The connection of the extension is the one of the handle,
// so the extension registers its objects with the SQL/CLI routines. It stops
// at the first extension that fails. The connection gets the information of
// each extension that did not fail (see SHOW EXTENSIONS).
fn init_extensions(connection_handle i64, mut conn vsql.Connection) ! {
	mut extension := unsafe { cli_extensions }
	for extension != unsafe { nil } {
		rc := extension.init(SQLInteger(connection_handle))
		if rc != 0 {
			return cli_error('08004', 'an extension failed with the result code ${rc}')
		}
		conn.add_extension(vsql.ExtensionInfo{
			name:        extension_string(extension.name, '')
			version:     extension_string(extension.version, '0.0.0')
			description: extension_string(extension.description, '')
		})
		extension = extension.next
	}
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

	init_extensions(dbc_handle, mut conn)!
}

pub fn detach_connection(mut conn vsql.Connection) ! {
	entry := enter(0, 0)
	defer {
		entry.leave()
	}
	h := cli_attached[voidptr(conn)] or { return }
	cli_attached.delete(voidptr(conn))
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
