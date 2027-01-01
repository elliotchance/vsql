// fault.v lets the SQL tests make an operation fail (such as a write to the
// disk), to test the code that handles the error. A test uses the "fault"
// directive (see "Directive: fault" in docs/testing.rst).
//
// This is almost the same as crash_point() (see wal.v), but a fault returns an
// error, and a crash point stops the process.

module vsql

// fault_names are the faults that a test can arm. Each fault is a fault_point()
// or fault_reached() call with that name. When the fault occurs, the operation
// fails as follows:
//
// - accept: the server does not accept a client (see Server.accept).
// - calibration_size: SET COSTS ... TO CALIBRATED makes small tables and runs
//   each query once, so that it is fast enough for a test (see
//   calibrate_costs). This fault does not cause an error.
// - calibration_time: SET COSTS ... TO CALIBRATED finds no step that took
//   long enough to time.
// - checkpoint: vsql does not copy a committed statement from the write-ahead
//   log into the database file. This includes a statement that vsql recovers.
// - checkpoint_sync: vsql cannot sync the database file before it sets
//   the tail of a large statement to zero.
// - constraint_index: a new table does not get the indexes of its constraints,
//   like a table from before indexes (see build_constraint_indexes). This
//   fault does not cause an error.
// - create_file: vsql does not create a new database file.
// - empty_leaf: vsql keeps a leaf page without objects in the B-tree, like
//   vsql before v1.7.18 (see Btree.store_leaf). This fault does not cause an
//   error.
// - isolation_end: the isolation block of an operation on the file does not
//   end. The end removes the rows that a statement deleted outside of a
//   transaction (see Storage.isolation_end).
// - isolation_lock: vsql does not lock the isolation file, for a SERIALIZABLE
//   transaction or for a commit (see isolation.v).
// - isolation_start: the isolation block of an operation on the file does not
//   start (see Storage.isolation_start).
// - lazy_schema: vsql does not read a view or the indexes of a table when a
//   statement first needs them (see LazySchema).
// - lock: vsql does not lock the database file to write to it.
// - lock_shared: vsql does not lock the database file to read it.
// - open: vsql does not open the database file.
// - read_header: vsql does not read the header of the database file.
// - read_page: vsql does not read a page from the database file.
// - recover: vsql does not copy a statement that stayed in the write-ahead log
//   into the database file.
// - remove_log: vsql does not remove the write-ahead log when the last
//   connection to the file closes (see CatalogConnection.remove_log).
// - session_shared: vsql does not change the session lock back to shared,
//   after it recovers the transactions of a connection that stopped (see
//   Storage.recover).
// - vacuum_short_write: the file takes only part of a page or the header
//   of VACUUM INTO.
// - vacuum_timeout: the time of VACUUM INTO ends after it writes the
//   temporary file and before it gives it the final name.
// - wal_bad_header: the header of the write-ahead log has the wrong checksum.
// - wal_bad_magic: the write-ahead log does not start with its magic number.
// - wal_corrupt_frame: the commit frame in the write-ahead log has the wrong
//   checksum, like a write that did not get to the disk correctly.
// - wal_torn_frame: vsql writes only half of the commit frame to the
//   write-ahead log, like a process that stopped during the write.
// - wal_unknown_frame: the write-ahead log has a frame of an unknown kind.
// - wal_write: vsql does not write a statement to the write-ahead log, before
//   the commit.
// - write_version: the file needs a newer version of vsql to change it.
const fault_names = ['accept', 'calibration_size', 'calibration_time', 'checkpoint', 'checkpoint_sync',
	'constraint_index', 'create_file', 'empty_leaf', 'isolation_end', 'isolation_lock',
	'isolation_start', 'lazy_schema', 'lock', 'lock_shared', 'open', 'read_header', 'read_page',
	'recover', 'remove_log', 'session_shared', 'vacuum_short_write', 'vacuum_timeout', 'wal_bad_header',
	'wal_bad_magic', 'wal_corrupt_frame', 'wal_torn_frame', 'wal_unknown_frame', 'wal_write',
	'write_version']

struct FaultPoints {
mut:
	// armed is, for each fault, the number of times that vsql must get to the
	// fault before the fault occurs.
	armed map[string]int
}

const fault_points = &FaultPoints{}

// arm_fault makes a fault occur the nth time that vsql gets to it (1 is the
// next time).
fn arm_fault(name string, nth int) ! {
	if name !in fault_names {
		return error('unknown fault: ${name}')
	}

	if nth < 1 {
		return error('fault ${name} must be reached at least once, not ${nth}')
	}

	mut f := unsafe { &FaultPoints(fault_points) }
	f.armed[name] = nth
}

// c_arm_fault is arm_fault for the C tests of libvsql (see libvsql/test.h),
// which cannot use a fault directive. It returns 0, or 1 if it cannot arm the
// fault.
@[export: 'vsql_arm_fault']
fn c_arm_fault(name &char, nth int) int {
	arm_fault(unsafe { cstring_to_vstring(name) }, nth) or { return 1 }
	return 0
}

// disarm_faults removes all of the armed faults that did not occur.
fn disarm_faults() {
	mut f := unsafe { &FaultPoints(fault_points) }
	f.armed = map[string]int{}
}

// fault_reached returns true when vsql gets to an armed fault for the nth
// time. Then the fault is not armed.
fn fault_reached(name string) bool {
	mut f := unsafe { &FaultPoints(fault_points) }
	if f.armed.len == 0 || name !in f.armed {
		return false
	}

	f.armed[name]--
	if f.armed[name] > 0 {
		return false
	}

	f.armed.delete(name)
	return true
}

// fault_point returns an error when vsql gets to an armed fault for the nth
// time.
fn fault_point(name string) ! {
	if fault_reached(name) {
		return fault_error(name)
	}
}

fn fault_error(name string) IError {
	return sqlstate_58030('${name} failed (fault injected by test)')
}
