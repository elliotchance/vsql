// flock_windows.c.v contains the file locks for Windows (see flock_nix.c.v for
// the other systems).

module vsql

import os
import os.filelock

// DataFileLock is the lock that a connection holds while it reads or writes the
// database file. Windows locks are mandatory. Thus a lock on the database file
// also stops reads and writes through the other handle. Instead, the lock is on
// a different file next to it (the database file name with ".lock").
struct DataFileLock {
mut:
	lock filelock.FileLock
}

fn flock_lock_exclusive(mut l DataFileLock, _ os.File, path string) ! {
	fault_point('lock')!
	l.lock = lock_data_file(path, .exclusive)!
}

fn flock_lock_shared(mut l DataFileLock, _ os.File, path string) ! {
	fault_point('lock_shared')!
	l.lock = lock_data_file(path, .shared)!
}

fn flock_unlock_exclusive(mut l DataFileLock, _ os.File, _ string) {
	l.lock.release()
}

fn flock_unlock_shared(mut l DataFileLock, _ os.File, _ string) {
	l.lock.release()
}

fn lock_data_file(path string, mode filelock.LockMode) !filelock.FileLock {
	lock_path := '${path}.lock'

	// Make sure that the file exists, but do not truncate it.
	mut file := os.open_append(lock_path) or {
		return sqlstate_58030('unable to open ${lock_path}: ${err}')
	}
	file.close()

	mut l := filelock.new_file(lock_path, mode: mode)
	l.acquire() or { return sqlstate_58030('cannot acquire lock on ${lock_path}: ${err}') }

	return l
}

// SessionLock is a shared lock on the session file, which a connection holds
// while it is open. The operating system releases the lock when the process
// stops. Thus, if a connection can get an exclusive lock, it knows that it is
// the only connection to the database.
struct SessionLock {
	path string
mut:
	lock filelock.FileLock
}

fn session_lock(path string) !SessionLock {
	// Make sure that the file exists, but do not truncate it.
	mut file := os.open_append(path) or { return sqlstate_58030('unable to open ${path}: ${err}') }
	file.close()

	mut l := SessionLock{
		path: path
		lock: filelock.new_file(path, mode: .shared)
	}
	l.lock.acquire() or { return sqlstate_58030('cannot acquire lock on ${path}: ${err}') }

	return l
}

// try_lock_exclusive gets an exclusive lock on the session file, if no other
// connection has a lock on it. If a different connection has a lock, it
// returns false and does not wait. A connection uses it before it creates a new
// database file (see lock_new_database).
fn (mut l SessionLock) try_lock_exclusive() !bool {
	// Make sure that the file exists, but do not truncate it.
	mut file := os.open_append(l.path) or {
		return sqlstate_58030('unable to open ${l.path}: ${err}')
	}
	file.close()

	l.lock = filelock.new_file(l.path, mode: .exclusive)

	return l.lock.try_acquire()
}

// try_exclusive returns true if it changed the lock to an exclusive lock. Use
// shared() to change it back.
fn (mut l SessionLock) try_exclusive() !bool {
	l.lock.release()
	l.lock = filelock.new_file(l.path, mode: .exclusive)
	if l.lock.try_acquire() {
		return true
	}

	l.shared()!

	return false
}

fn (mut l SessionLock) shared() ! {
	fault_point('session_shared')!
	l.lock.release()
	l.lock = filelock.new_file(l.path, mode: .shared)
	l.lock.acquire() or { return sqlstate_58030('cannot acquire session lock: ${err}') }
}

// remove_lock_files does nothing on Windows, and the lock files stay. Windows
// lets a program delete a file that has a lock, and then a connection cannot
// know that its lock is on a deleted file.
fn (mut conn CatalogConnection) remove_lock_files() {
}

// close releases the lock.
fn (mut l SessionLock) close() {
	l.lock.release()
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
	// wait_ns is the total time that acquire waited for this lock, in
	// nanoseconds (see Connection.lock_wait_ns).
	wait_ns u64
}

@[typedef]
struct C.OVERLAPPED {}

fn C.LockFileEx(voidptr, u32, u32, u32, u32, &C.OVERLAPPED) bool
fn C.UnlockFileEx(voidptr, u32, u32, u32, &C.OVERLAPPED) bool

// try_lock gets the lock. The connection must not hold the lock yet. It
// returns false if another connection holds a lock that conflicts.
fn (mut l IsolationLock) try_lock(state IsolationLockState) !bool {
	fault_point('isolation_lock')!
	if !l.file.is_opened {
		l.file = os.open_file(l.path, 'a') or {
			return sqlstate_58030('unable to open ${l.path}: ${err}')
		}
	}

	// The lock starts at the start of the file, and its length is the maximum.
	// Thus it locks the full file, and also the bytes after the end.
	mut flags := u32(C.LOCKFILE_FAIL_IMMEDIATELY)
	if state == .exclusive {
		flags |= u32(C.LOCKFILE_EXCLUSIVE_LOCK)
	}
	mut overlapped := C.OVERLAPPED{}
	if !C.LockFileEx(voidptr(C._get_osfhandle(l.file.fd)), flags, 0, max_u32, max_u32,
		&overlapped) {
		return false
	}
	l.state = state

	return true
}

// release unlocks the lock, if the connection holds it. The file stays open.
fn (mut l IsolationLock) release() {
	if l.state != .unlocked {
		mut overlapped := C.OVERLAPPED{}
		C.UnlockFileEx(voidptr(C._get_osfhandle(l.file.fd)), 0, max_u32, max_u32, &overlapped)
	}
	l.state = .unlocked
}

// close_file closes the file, if it is open. Release the lock first.
fn (mut l IsolationLock) close_file() {
	l.file.close()
}

#include <io.h>

// On Windows, the C that V generates for clang (such as llvm-mingw, which is
// for ARM64) does not include stdio.h. It defines _IONBF and _IOLBF itself,
// with values that the Universal C Runtime does not accept. When V's runtime
// starts, it calls setvbuf with _IONBF, and this stops the program (or the
// program that loads libvsql.dll). These flags have the values from stdio.h.
// V's C uses its own values only if they are not defined.
#flag -D_IONBF=4 -D_IOLBF=64

fn C._commit(int) int

#include <mmsystem.h>
#flag -lwinmm

fn C.timeBeginPeriod(u32) u32
fn C.timeEndPeriod(u32) u32

// begin_precise_sleep makes time.sleep() precise to a millisecond, until
// end_precise_sleep(). If not, Windows wakes a thread only each 15.6ms. Thus a
// connection that waits for a lock, and tries again each millisecond, really
// tries again each 15.6ms.
fn begin_precise_sleep() {
	C.timeBeginPeriod(1)
}

fn end_precise_sleep() {
	C.timeEndPeriod(1)
}

// fsync waits until the file is on the disk. Flush the file first. _commit()
// already tells the drive to write its cache, so ConnectionOptions.full_fsync
// has no effect.
fn fsync(file os.File, path string, _ bool) ! {
	if C._commit(file.fd) != 0 {
		return sqlstate_58030('cannot fsync ${path}')
	}
}

// fsync_dir does nothing on Windows. On Windows, vsql does not have to sync a
// change to the entries of a directory.
fn fsync_dir(_ string) ! {
}

// truncate_file changes the size of an open file. Flush the file first.
fn truncate_file(file os.File, path string, len u64) ! {
	if C._chsize_s(file.fd, len) != 0 {
		return sqlstate_58030('cannot truncate ${path}')
	}
}
