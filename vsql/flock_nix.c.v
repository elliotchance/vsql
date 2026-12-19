// flock_nix.c.v contains the file locks for all systems other than Windows
// (see flock_windows.c.v). They use flock(), which locks an open file, not a
// process.

module vsql

import os

#include <fcntl.h>
#include <sys/file.h>

fn C.flock(int, int) int

// DataFileLock is empty, because only Windows needs it. flock() locks the open
// database file.
struct DataFileLock {}

fn flock_lock_exclusive(mut _ DataFileLock, file os.File, path string) ! {
	fault_point('lock')!
	if C.flock(file.fd, C.LOCK_EX) != 0 {
		return sqlstate_58030('cannot acquire lock on ${path}: ${os.posix_get_error_msg(C.errno)}')
	}
}

fn flock_lock_shared(mut _ DataFileLock, file os.File, path string) ! {
	fault_point('lock_shared')!
	if C.flock(file.fd, C.LOCK_SH) != 0 {
		return sqlstate_58030('cannot acquire lock on ${path}: ${os.posix_get_error_msg(C.errno)}')
	}
}

fn flock_unlock_exclusive(mut _ DataFileLock, file os.File, _ string) {
	C.flock(file.fd, C.LOCK_UN)
}

fn flock_unlock_shared(mut _ DataFileLock, file os.File, _ string) {
	C.flock(file.fd, C.LOCK_UN)
}

// SessionLock is a shared lock on the session file, which a connection holds
// while it is open. The operating system releases the lock when the process
// stops. Thus, if a connection can get an exclusive lock, it knows that it is
// the only connection to the database. The last connection deletes the file
// (see CatalogConnection.remove_lock_files), so each lock uses lock_path_file.
struct SessionLock {
	path string
mut:
	file os.File
}

fn session_lock(path string) !SessionLock {
	// A file on the heap that the defer frees, because -autofree copies a
	// local whose address is taken to the heap, and never frees the copy
	// (https://github.com/vlang/v/issues/33845). os.File has no fields that
	// it must free.
	mut file := &os.File{}
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { free(file) }
			}
		}
	}
	lock_path_file(mut file, path, C.LOCK_SH)!

	return SessionLock{
		path: path
		file: *file
	}
}

// try_lock_exclusive gets an exclusive lock on the session file, if no other
// connection has a lock on it. If a different connection has a lock, it
// returns false and does not wait. A connection uses it before it creates a new
// database file (see lock_new_database).
fn (mut l SessionLock) try_lock_exclusive() !bool {
	if lock_path_file(mut l.file, l.path, C.LOCK_EX | C.LOCK_NB)! {
		return true
	}
	l.file.close()

	return false
}

// try_exclusive returns true if it changed the lock to an exclusive lock. Use
// shared() to change it back.
fn (mut l SessionLock) try_exclusive() !bool {
	// flock() does not change a lock atomically. Thus the connection can lose
	// its shared lock for a short time, and during that time the last
	// connection can delete the file. The lock is the session lock only if the
	// file at the path is still the same file.
	if C.flock(l.file.fd, C.LOCK_EX | C.LOCK_NB) == 0 && lock_is_path_file(l.file, l.path) {
		return true
	}

	l.shared()!

	return false
}

fn (mut l SessionLock) shared() ! {
	fault_point('session_shared')!
	lock_path_file(mut l.file, l.path, C.LOCK_SH)!
}

// remove deletes the session file. The connection must have an exclusive lock
// on it (see CatalogConnection.remove_lock_files). The connection keeps the
// lock until close().
fn (mut l SessionLock) remove() {
	if lock_is_path_file(l.file, l.path) {
		os.rm(l.path) or {}
	}
}

// close releases the lock, because it closes the file.
fn (mut l SessionLock) close() {
	l.file.close()
}

// IsolationLock is a lock on the isolation file. REPEATABLE READ and
// SERIALIZABLE transactions hold it, and so does a statement that commits
// changes (see isolation.v). vsql opens the file the first time that it locks
// it, and keeps it open until close_file(). Thus each statement does not have
// to open the file again.
struct IsolationLock {
	path string
mut:
	file  os.File
	state IsolationLockState
	// queue is the lock that connections hold one at a time, to wait for this
	// lock (see acquire).
	queue &IsolationLock = unsafe { nil }
}

// try_lock gets the lock. The connection must not hold the lock yet. It
// returns false if another connection holds a lock that conflicts.
fn (mut l IsolationLock) try_lock(state IsolationLockState) !bool {
	fault_point('isolation_lock')!
	operation := if state == .shared { C.LOCK_SH } else { C.LOCK_EX }
	if !lock_path_file(mut l.file, l.path, operation | C.LOCK_NB)! {
		return false
	}
	l.state = state

	return true
}

// release unlocks the lock, if the connection holds it. The file stays open.
fn (mut l IsolationLock) release() {
	if l.state != .unlocked {
		C.flock(l.file.fd, C.LOCK_UN)
	}
	l.state = .unlocked
}

// close_file closes the file, if it is open. Release the lock first.
fn (mut l IsolationLock) close_file() {
	l.file.close()
}

// lock_path_file locks the file at path with operation (an operation of
// flock()). If file is not open, lock_path_file opens it first, and creates it
// if it does not exist. It returns false if operation has LOCK_NB and it
// cannot lock the file immediately.
//
// The last connection to the database deletes a lock file, while it has an
// exclusive lock on it (see CatalogConnection.remove_lock_files). Then a
// connection can get a lock on the deleted file. This occurs if it waited for
// the lock, or if it opened the file before the delete. No other connection
// uses that lock. Thus the lock counts only if the file is still the file at
// path. If not, lock_path_file closes the deleted file, and locks the new file
// at path.
// open_lock_file opens (or makes) the file at path to append. Before
// os.open_file, it opens the file with C.open, which returns an error that
// -autofree frees. -autofree does not free the error that os.open_file returns
// (https://github.com/vlang/v/issues/33843).
fn open_lock_file(path string) !os.File {
	fd := C.open(&char(path.str), C.O_WRONLY | C.O_CREAT | C.O_APPEND | C.O_CLOEXEC,
		0o666)
	if fd == -1 {
		reason := os.posix_get_error_msg(C.errno)
		return sqlstate_58030('unable to open ${path}: ${reason}')
	}
	C.close(fd)

	return os.open_file(path, 'a')
}

fn lock_path_file(mut file os.File, path string, operation int) !bool {
	for {
		if !file.is_opened {
			file = open_lock_file(path)!
		}

		if C.flock(file.fd, operation) != 0 {
			if operation & C.LOCK_NB != 0 {
				return false
			}
			return sqlstate_58030('cannot acquire lock on ${path}: ${os.posix_get_error_msg(C.errno)}')
		}

		if lock_is_path_file(file, path) {
			break
		}

		C.flock(file.fd, C.LOCK_UN)
		file.close()
	}

	return true
}

// remove_lock_files deletes the lock files of the database file when the last
// connection to it closes (see Connection.close). Thus only the database file
// stays. It has an exclusive lock on each file when it deletes it. Thus, if a
// connection gets a lock on a file after the delete, it knows that it must use
// the new file (see lock_path_file). It deletes the session file last.
fn (mut conn CatalogConnection) remove_lock_files() {
	isolation := isolation_path(conn.path)
	deferral := deferral_path(conn.path)
	// Locals and no array literal, because -autofree does not free a call
	// result in an array literal.
	isolation_queue := isolation_queue_path(isolation)
	deferral_queue := isolation_queue_path(deferral)
	remove_lock_file(isolation)
	remove_lock_file(isolation_queue)
	remove_lock_file(deferral)
	remove_lock_file(deferral_queue)
	conn.storage.session.remove()
}

// remove_lock_file deletes a lock file, if it exists and no other connection
// has a lock on it. It has an exclusive lock on the file when it deletes it
// (see lock_path_file).
fn remove_lock_file(path string) {
	mut file := os.open_file(path, 'r') or { return }
	defer {
		file.close()
	}

	if C.flock(file.fd, C.LOCK_EX | C.LOCK_NB) == 0 && lock_is_path_file(file, path) {
		os.rm(path) or {}
	}
}

// lock_is_path_file returns true if the open file is still the file at path,
// see lock_path_file.
fn lock_is_path_file(file os.File, path string) bool {
	identity := path_file_identity(path) or { return false }

	return identity == open_file_identity(file)
}

fn C.fsync(int) int

// fsync waits until the file is on the disk. Flush the file first.
//
// On macOS, fsync() only gives the data to the drive. The drive can keep the
// data in its cache for some time, and if the power fails, the drive loses it.
// If full is true, F_FULLFSYNC also tells the drive to write its cache to
// permanent storage (see ConnectionOptions.full_fsync). On other systems,
// fsync() already does that, so full has no effect.
fn fsync(file os.File, path string, full bool) ! {
	$if macos {
		if full {
			if C.fcntl(file.fd, C.F_FULLFSYNC) == -1 {
				return sqlstate_58030('cannot fsync ${path}: ${os.posix_get_error_msg(C.errno)}')
			}
			return
		}
	}

	if C.fsync(file.fd) != 0 {
		return sqlstate_58030('cannot fsync ${path}: ${os.posix_get_error_msg(C.errno)}')
	}
}

// fsync_dir waits until a change to the entries of a directory (such as a new
// file) is on the disk. It does not use F_FULLFSYNC (see fsync), because vsql
// always syncs the log after it, and that also writes the cache of the drive.
fn fsync_dir(path string) ! {
	fd := C.open(&char(path.str), C.O_RDONLY)
	if fd < 0 {
		return sqlstate_58030('cannot open ${path}: ${os.posix_get_error_msg(C.errno)}')
	}
	defer {
		C.close(fd)
	}

	if C.fsync(fd) != 0 {
		return sqlstate_58030('cannot fsync ${path}: ${os.posix_get_error_msg(C.errno)}')
	}
}

// truncate_file changes the size of an open file. Flush the file first.
fn truncate_file(file os.File, path string, len u64) ! {
	if C.ftruncate(file.fd, len) != 0 {
		return sqlstate_58030('cannot truncate ${path}: ${os.posix_get_error_msg(C.errno)}')
	}
}

// begin_precise_sleep and end_precise_sleep do nothing here. Only Windows needs
// them, because time.sleep() on Windows is not precise to a millisecond.
fn begin_precise_sleep() {}

fn end_precise_sleep() {}
