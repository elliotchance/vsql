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
	// interrupted is 1 after a ctrl+c when no statement runs, until
	// take_interrupt.
	interrupted &stdatomic.AtomicVal[u32] = stdatomic.new_atomic[u32](0)
}

const interrupt = &Interrupt{}

fn C.clearerr(stream &C.FILE)

// handle_interrupt makes ctrl+c (SIGINT) cancel the statement that runs on
// agent. ctrl+c never stops vsql. When no statement runs, ctrl+c stops the
// output of a result, or discards the line at the prompt (see take_interrupt).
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
// signal handler. If no statement runs, it sets interrupted. A read of the
// terminal stops (see interrupt_reads), so the shell can show a new prompt.
fn on_interrupt(_ os.Signal) {
	$if windows {
		// On Windows, the C library removes the handler before it calls it.
		os.signal_opt(.int, on_interrupt) or {}
	}

	mut running := interrupt.running
	if running.load() == 1 {
		if interrupt.agent != unsafe { nil } {
			interrupt.agent.cancel()
		}
		return
	}

	mut interrupted := interrupt.interrupted
	interrupted.store(1)
}

// take_interrupt is true if there was a ctrl+c since the last call. It also
// clears the error of stdin, because a ctrl+c stops a read of stdin with an
// error.
fn take_interrupt() bool {
	mut interrupted := interrupt.interrupted
	if interrupted.swap(0) == 0 {
		return false
	}

	C.clearerr(C.stdin)
	return true
}

// check_interrupt is a 57014 query canceled error after a ctrl+c. The output of
// a result checks it for each row, so ctrl+c stops a long output.
fn check_interrupt() ! {
	if take_interrupt() {
		return error_with_code('query canceled', vsql.sqlstate_to_int('57014'))
	}
}
