module libvsql

import sync

// The GC sets handlers for fork() (pthread_atfork) when it initializes. They
// lock the GC before the fork. In the child, they remove all threads from the
// GC, except the thread that called fork(). Thus, a child that continues (and
// does not call exec) can still use the GC. But the handler of the child must
// find the thread that called fork() in the GC. If that thread is not
// registered (see load_time_init), the handler uses a null pointer, and the
// child crashes.
//
// Thus, the library sets its own handlers after the GC sets its handlers:
//
// - fork_prepare registers the thread that calls fork(), if it is not
//   registered. The prepare handlers run in the opposite order, thus it runs
//   before the GC locks itself.
// - fork_parent and fork_child unregister the thread again, if fork_prepare
//   registered it. These handlers run in the same order, thus they run after
//   the handlers of the GC.
//
// The thread that calls fork() is possibly registered already, such as when a
// custom function calls fork() while a routine runs. Then the handlers do not
// change it.
//
// Two threads can call fork() at the same time. Thus, cli_fork_mutex keeps
// cli_fork_registered correct until the end of the fork. In the child, only the
// thread that called fork() continues, and it holds cli_fork_mutex. Thus, the
// child can unlock it.
//
// Windows does not have fork().

__global cli_fork_mutex = sync.new_mutex()

// cli_fork_registered is true if fork_prepare registered the thread.
__global cli_fork_registered = false

fn C.pthread_atfork(prepare fn (), parent fn (), child fn ()) i32

pub fn set_fork_handlers() {
	$if gcboehm ? {
		$if !windows {
			C.pthread_atfork(fork_prepare, fork_done, fork_done)
		}
	}
}

fn fork_prepare() {
	cli_fork_mutex.lock()
	cli_fork_registered = register_thread()
}

// fork_done is the same in the parent and the child (after fork).
fn fork_done() {
	unregister_thread(cli_fork_registered)
	cli_fork_registered = false
	cli_fork_mutex.unlock()
}
