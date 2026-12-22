module libvsql

import os
import sync
import vsql

// A program can call libvsql from any thread, also from threads that V did not
// make (such as the threads of a Go program).
//
// Each SQL-environment is an SQL-agent (see 5.3, "Implicit set connection"),
// which runs one routine at a time: a routine locks the mutex of the
// SQL-environment of its handle. All of the SQL-environments share the handles
// (cli_envs, cli_dbcs, cli_stmts and cli_descs). Thus, the cli_registry mutex protects them. A
// routine also holds the cli_registry mutex, but not while it waits for the
// database (see release). Thus, a routine of one SQL-environment can wait for a
// lock that a transaction of a different SQL-environment holds, and that
// transaction can still commit.
//
// When a routine calls a different routine (such as SQLAllocEnv calls
// SQLAllocHandle), the called routine already holds the mutexes. Thus, it does
// not lock them again.
//
// Cancel must stop a routine that runs on the statement on a different
// thread (see cancel_running). Thus, in that case, it does not wait for the
// mutex of the SQL-environment. All other routines wait for it.
//
// The GC must know each thread that has V memory on its stack. Thus, if a
// thread is not registered with the GC, the routine registers it until the
// routine ends.

__global cli_registry = sync.new_mutex()

// cli_registry_owner is the thread that holds the cli_registry mutex, or 0. The code
// compares it only to the current thread, and only the current thread can set
// it to its own ID.
__global cli_registry_owner = u64(0)

// The database files that are open, and the mutex that every connection to the
// same file must share (see vsql.ConnectionOptions).
__global cli_file_mutexes = map[string]&sync.RwMutex{}

// Entry is a routine that started with enter. The routine must end with
// leave.
struct Entry {
	env        ?&Env
	outer      bool
	registered bool
}

// Each routine must call enter at its start (and defer leave), with the handle
// that identifies the SQL-environment. A handle that is not allocated does not
// lock an SQL-environment, but enter still locks the cli_registry. The routine must
// not allocate memory before enter, because the thread is possibly not
// registered with the GC yet.
fn enter(handle_type i16, h i64) Entry {
	registered := register_thread()
	if cli_registry_owner == sync.thread_id() {
		return Entry{
			registered: registered
		}
	}

	cli_registry.lock()
	mut env := cli_envs[handle_env(handle_type, h)] or { unsafe { nil } }
	cli_registry.unlock()
	if env != unsafe { nil } {
		env.mutex.lock()
	}
	cli_registry.lock()
	cli_registry_owner = sync.thread_id()
	if env != unsafe { nil } {
		env.running_type = handle_type
		env.running_handle = h
	}

	return Entry{
		env:        if env == unsafe { nil } { none } else { env }
		outer:      true
		registered: registered
	}
}

// alloc_input_type is the type of the InputHandle of AllocHandle, or 0 if
// AllocHandle does not use it.
fn alloc_input_type(handle_type i16) i16 {
	return match handle_type {
		sql_handle_dbc { sql_handle_env }
		sql_handle_stmt, sql_handle_desc { sql_handle_dbc }
		else { 0 }
	}
}

// error_handle_type and error_handle are the handle that Error uses.
fn error_handle_type(connection_handle SQLInteger, statement_handle SQLInteger) i16 {
	return if statement_handle != 0 {
		sql_handle_stmt
	} else if connection_handle != 0 {
		sql_handle_dbc
	} else {
		sql_handle_env
	}
}

fn error_handle(environment_handle SQLInteger, connection_handle SQLInteger, statement_handle SQLInteger) i64 {
	return i64(if statement_handle != 0 {
		statement_handle
	} else if connection_handle != 0 {
		connection_handle
	} else {
		environment_handle
	})
}

fn (e Entry) leave() {
	if e.outer {
		if mut env := e.env {
			env.running_type = 0
			env.running_handle = 0
		}
		cli_registry_owner = 0
		cli_registry.unlock()
		if env := e.env {
			env.mutex.unlock()
		}
	}
	unregister_thread(e.registered)
}

// cancel_running tells the SQL-statement that a routine on statement_handle
// (on a different thread) executes to stop. It returns true if a routine runs
// on statement_handle. It locks only the cli_registry, which the routine does not
// hold while it waits for the database (see release). Thus, the routine did not
// start the statement yet, or it executes the statement now, or the statement
// is done. vsql.Connection.cancel cancels only a statement that it executes
// now.
fn cancel_running(statement_handle i64) bool {
	registered := register_thread()
	defer {
		unregister_thread(registered)
	}

	// The thread that holds the cli_registry cannot wait for it.
	return cli_registry_owner != sync.thread_id() && cancel_locked(statement_handle)
}

fn cancel_locked(statement_handle i64) bool {
	cli_registry.lock()
	defer {
		cli_registry.unlock()
	}
	stmt := cli_stmts[statement_handle] or { return false }
	dbc := cli_dbcs[stmt.dbc] or { return false }
	env := cli_envs[dbc.env] or { return false }
	if env.running_type != sql_handle_stmt || env.running_handle != statement_handle {
		return false
	}
	if conn := dbc.conn {
		conn.cancel()
	}

	return true
}

// register_thread registers the current thread with the GC, if it is not
// registered, and returns true if it registered it. GC_register_my_thread
// returns GC_SUCCESS (0) if it registered the thread, or GC_DUPLICATE if the
// thread was already registered.
//
// On Windows, the GC stops the world: it suspends the other registered threads
// at the point where they are. Then it marks with a temporary SIGSEGV handler
// that it sets with signal(). The first signal() for SIGSEGV on a thread
// allocates the copy of the table of handlers of the C runtime for that thread.
//
// Thus, if the thread that collects did not call signal() before, it waits for
// the heap lock. If a suspended thread holds that lock (such as in malloc), the
// process hangs (the collection never ends). Thus, each routine calls signal()
// first, before the thread registers and the GC can suspend it. A thread that
// is already registered (such as the thread that loaded the library) also needs
// it, because it possibly did not call signal() yet.
fn register_thread() bool {
	$if gcboehm ? {
		$if windows {
			unsafe {
				handler := C.signal(C.SIGSEGV, C.SIG_DFL)
				if handler != C.SIG_ERR {
					C.signal(C.SIGSEGV, handler)
				}
			}
		}
		sb := C.GC_stack_base{}
		return C.GC_get_stack_base(&sb) == 0 && C.GC_register_my_thread(&sb) == 0
	} $else {
		return false
	}
}

pub fn unregister_thread(registered bool) {
	$if gcboehm ? {
		if registered {
			C.GC_unregister_my_thread()
		}
	}
}

// release unlocks the cli_registry while the database is used, and returns true
// if it did. The routine must call reacquire with it before it uses a handle
// again.
fn release() bool {
	owned := cli_registry_owner == sync.thread_id()
	if owned {
		cli_registry_owner = 0
		cli_registry.unlock()
	}

	return owned
}

fn reacquire(released bool) {
	if released {
		cli_registry.lock()
		cli_registry_owner = sync.thread_id()
	}
}

// The database operations that can wait (such as for a lock). They unlock the
// cli_registry while they run.

fn db_open(path string, connection_options vsql.ConnectionOptions) !&vsql.Connection {
	mut options := connection_options
	if path != ':memory:' {
		// The same file may have different paths, such as through a symbolic
		// link. The file may not exist yet, but its folder should.
		abs := os.abs_path(path)
		key := os.join_path(os.real_path(os.dir(abs)), os.base(abs))
		options.mutex = cli_file_mutexes[key] or {
			mutex := sync.new_rwmutex()
			cli_file_mutexes[key] = mutex
			mutex
		}
	}
	released := release()
	defer {
		reacquire(released)
	}

	return vsql.open_database(path, options)
}

fn db_query(mut conn vsql.Connection, text string) !vsql.Result {
	released := release()
	defer {
		reacquire(released)
	}

	return conn.query(text)
}

fn db_resolve_names(mut prepared vsql.PreparedStmt) ! {
	released := release()
	defer {
		reacquire(released)
	}

	prepared.resolve_names()!
}

fn db_run(mut prepared vsql.PreparedStmt, params map[string]vsql.Value) !vsql.Result {
	released := release()
	defer {
		reacquire(released)
	}

	return prepared.query(params)
}

fn db_close(mut conn vsql.Connection) {
	released := release()
	defer {
		reacquire(released)
	}

	conn.close()
}
