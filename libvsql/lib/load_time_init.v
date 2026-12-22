module main

import libvsql

// V initializes its runtime and the GC in the first exported routine that the
// program calls. The guard of this initialization is not thread safe. Thus, if
// two threads make their first call at the same time, they can initialize it
// two times, or use it before it is ready. The GC then aborts ("Threads
// explicit registering is not previously enabled").
//
// Thus, the library initializes itself when the program loads it. A program
// cannot call a routine before that, and the later routines see that the
// initialization is done. V's _vinit_caller is the constructor on all
// platforms except Windows, where V makes it but does not run it. It is safe
// to call it more than one time.
//
// On Windows, this function runs while the thread holds the loader lock. The
// runtime does not wait for a different thread to start while it initializes
// (the GC does not use parallel marking on Windows). But the initialization of
// V's net module calls WSAStartup, which Microsoft tells you not to call in
// DllMain. The constructor needs GCC or Clang. The Makefile and
// scripts/amalgamation.sh use these compilers on Windows.
//
// The GC registers the thread that initializes it. This is the thread that
// loads the library, which can be any thread of the program (such as a Java
// thread). When a thread that the GC did not start stops, the GC does not
// unregister it. Thus, the GC continues to stop and scan it:
//
// - On macOS, the next collection aborts ("thread_suspend failed").
// - A new thread that gets the same thread ID becomes the old thread for the
//   GC (with the stack of the old thread). Thus, the GC can free memory on the
//   stack of the new thread while the new thread uses it.
//
// Thus, this function unregisters the thread after it initializes the
// library. Like all other threads, the thread is registered only while it runs
// a routine (see enter). The GC must also know the thread that calls fork()
// while it handles the fork (see set_fork_handlers).
fn C._vinit_caller()

@[_constructor; markused]
fn load_time_init() {
	C._vinit_caller()
	libvsql.set_fork_handlers()
	libvsql.unregister_thread(true)
}
