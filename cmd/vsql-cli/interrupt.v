module main

import os
import sync.stdatomic
import vsql

// Interrupt is the state that the ctrl+c handler (on_interrupt) uses.
struct Interrupt {
mut:
	// agent is the SQL-agent of the shell, after handle_interrupt.
	agent &vsql.Agent = unsafe { nil }
	// running is 1 while the agent runs a statement, and 0 at other times.
	running &stdatomic.AtomicVal[u32] = stdatomic.new_atomic[u32](0)
}

const interrupt = &Interrupt{}

// handle_interrupt makes ctrl+c (SIGINT) cancel the statement that runs on
// agent. When no statement runs, ctrl+c stops vsql.
fn handle_interrupt(agent &vsql.Agent) {
	mut i := unsafe { &Interrupt(interrupt) }
	i.agent = agent
	os.signal_opt(.int, on_interrupt) or {}
}

// run_interruptible runs a statement on the agent. A ctrl+c while it runs
// cancels only the statement, which then fails with 57014 query canceled.
fn run_interruptible(mut agent vsql.Agent, stmt string, autocommit bool) !vsql.Result {
	mut running := interrupt.running
	running.store(1)
	defer {
		running.store(0)
	}

	return agent.direct(stmt, autocommit: autocommit)
}

// on_interrupt handles ctrl+c. If a statement runs, it only cancels the
// statement. Connection.cancel only changes an atomic value, so it is safe in a
// signal handler. If no statement runs, vsql stops, and an active transaction
// is rolled back. The terminal can be in raw mode, so on_interrupt puts back
// the usual settings of a terminal first.
fn on_interrupt(_ os.Signal) {
	// On Windows, the C library removes the handler before it calls it.
	os.signal_opt(.int, on_interrupt) or {}

	mut running := interrupt.running
	if running.load() == 1 {
		if interrupt.agent != unsafe { nil } {
			interrupt.agent.cancel()
		}
		return
	}

	restore_terminal()
	println('')
	exit(130)
}
