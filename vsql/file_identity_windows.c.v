// file_identity_windows.c.v tells if a file that a connection keeps open is
// still the file at its path (see FileIdentity).

module vsql

import os

// FileIdentity tells files apart. A connection keeps the database file open
// between statements. If another process replaced or deleted the file during
// that time (for example, when it restored a backup), the connection must open
// the file again.
//
// On Windows, a program cannot replace or delete an open file, because vsql
// does not open it with FILE_SHARE_DELETE. Thus each file that exists is the
// same file, and FileIdentity is empty.
struct FileIdentity {}

fn open_file_identity(_ os.File) FileIdentity {
	return FileIdentity{}
}

fn path_file_identity(path string) ?FileIdentity {
	return if os.exists(path) { FileIdentity{} } else { none }
}
