// file_identity_nix.c.v tells if a file that a connection keeps open is still
// the file at its path (see FileIdentity).

module vsql

import os

fn C.stat(&char, &C.stat) i32

// FileIdentity tells files apart. A connection keeps the database file open
// between statements. If another process replaced or deleted the file during
// that time (for example, when it restored a backup), the connection must open
// the file again.
struct FileIdentity {
	device u64
	inode  u64
}

// open_file_identity returns the identity of a file that is open. libc
// allocates and frees the stat buffer, thus the buffer is never in an arena
// (see arena_pause). This is because -autofree never frees a local variable
// when the code uses its address (https://github.com/vlang/v/issues/32980).
@[manualfree]
fn open_file_identity(file os.File) FileIdentity {
	st := unsafe { &C.stat(C.calloc(1, sizeof(C.stat))) }
	defer {
		unsafe { C.free(st) }
	}
	C.fstat(file.fd, st)

	return FileIdentity{u64(st.st_dev), u64(st.st_ino)}
}

// path_file_identity returns the identity of the file at path, or none if it
// does not exist. It does not use os.stat, because os.stat leaks with -autofree
// (see open_file_identity).
@[manualfree]
fn path_file_identity(path string) ?FileIdentity {
	st := unsafe { &C.stat(C.calloc(1, sizeof(C.stat))) }
	defer {
		unsafe { C.free(st) }
	}
	if unsafe { C.stat(&char(path.str), st) } != 0 {
		return none
	}

	return FileIdentity{u64(st.st_dev), u64(st.st_ino)}
}

// file_replaced returns true if the open file is not the file at path now.
// Windows does not need it, because on Windows a program cannot replace an
// open file.
fn (f Storage) file_replaced(path string) bool {
	identity := path_file_identity(path) or { return true }

	return identity != f.file_identity
}
