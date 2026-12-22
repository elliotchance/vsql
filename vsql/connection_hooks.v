module vsql

// ConnectionHook is a function that vsql calls for each connection that
// open_database opens, or that close closes (see set_connection_hooks).
pub type ConnectionHook = fn (mut conn Connection) !

// ConnectionHooks are the hooks of the program. They are in a static variable,
// not a global, so that a program does not need -enable-globals.
struct ConnectionHooks {
mut:
	on_open  voidptr
	on_close voidptr
}

@[unsafe]
fn connection_hooks() &ConnectionHooks {
	mut static hooks := ConnectionHooks{}
	return &hooks
}

// set_connection_hooks sets the functions that vsql calls after open_database
// opens a connection (on_open), and before close closes it (on_close). If
// on_open fails, the connection closes, and open_database returns the error.
// The program sets them one time, before it opens a connection. The vsql
// command uses them to run the extensions on each connection (see
// libvsql.h).
pub fn set_connection_hooks(on_open ConnectionHook, on_close ConnectionHook) {
	mut hooks := unsafe { connection_hooks() }
	hooks.on_open = voidptr(on_open)
	hooks.on_close = voidptr(on_close)
}

// clear_connection_hooks removes the hooks (for the tests).
fn clear_connection_hooks() {
	mut hooks := unsafe { connection_hooks() }
	hooks.on_open = unsafe { nil }
	hooks.on_close = unsafe { nil }
}

fn run_open_hook(mut conn Connection) ! {
	hooks := unsafe { connection_hooks() }
	if hooks.on_open != unsafe { nil } {
		f := unsafe { ConnectionHook(hooks.on_open) }
		f(mut conn) or {
			conn.close()
			return err
		}
	}
}

fn run_close_hook(mut conn Connection) {
	hooks := unsafe { connection_hooks() }
	if hooks.on_close != unsafe { nil } {
		f := unsafe { ConnectionHook(hooks.on_close) }
		f(mut conn) or {}
	}
}
