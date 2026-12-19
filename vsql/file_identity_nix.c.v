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

// open_file_identity returns the identity of a file that is open.
fn open_file_identity(file os.File) FileIdentity {
	mut st := C.stat{}
	C.fstat(file.fd, &st)

	return FileIdentity{u64(st.st_dev), u64(st.st_ino)}
}

// path_file_identity returns the identity of the file at path, or none if it
// does not exist.
fn path_file_identity(path string) ?FileIdentity {
	st := os.stat(path) or { return none }

	return FileIdentity{st.dev, st.inode}
}

// file_replaced returns true if the open file is not the file at path now.
// Windows does not need it, because on Windows a program cannot replace an
// open file.
fn (f Storage) file_replaced(path string) bool {
	identity := path_file_identity(path) or { return true }

	return identity != f.file_identity
}
