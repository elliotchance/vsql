// result.v has the Result of a statement: the rows of a query, or the status
// of another statement. You can iterate over the rows with a V for loop.

module vsql

import time

// A Result contains zero or more rows returned from a query.
//
// See next() for an example of how to iterate over the rows of a Result.
pub struct Result {
	// rows is not public because a later version can change it to a cursor.
	// Use a V for loop to read the rows.
	rows []Row
pub:
	// columns are the columns of each row (even if there are no rows).
	columns []Column
	// elapsed_parse is how long it took to parse (and compile) the statement
	// before it was run.
	elapsed_parse time.Duration
	// elapsed_exec is how long it took to execute the statement.
	elapsed_exec time.Duration
	// elapsed_lock is how long the statement waited for locks, such as for
	// the transaction of a different connection to end. It is part of the
	// time of the statement, but not always part of elapsed_exec. It is 0 for
	// a statement that a different statement runs.
	elapsed_lock time.Duration
	// elapsed_io is how long the statement waited for the database files.
	// That is the reads of pages that were not in memory, and the writes and
	// syncs of its commit. elapsed_sleep is how long SLEEP waited. Like
	// elapsed_lock, they are part of the time of the statement. They are 0
	// for a statement that a different statement runs.
	elapsed_io    time.Duration
	elapsed_sleep time.Duration
	// msg is the status of a statement that does not return rows, such as
	// "CREATE TABLE 1" or "INSERT 3". It is empty for a query, and a statement
	// with a msg has no columns or rows.
	msg string
mut:
	idx int
}

// With -autofree, it frees the rows, columns and message.
pub fn (mut r Result) free() {
	$if autofree {
		// The free of a typed array also frees each element. The fields are
		// then empty, so a second free does nothing.
		unsafe {
			r.rows.free()
			r.columns.free()
			r.msg.free()
			r.rows = []Row{}
			r.columns = []Column{}
			r.msg = ''
		}
	}
}

// new_result creates a Result with the columns and rows, and how long the
// statement took to parse and to execute.
pub fn new_result(columns Columns, rows []Row, elapsed_parse time.Duration, elapsed_exec time.Duration) Result {
	return Result{
		columns:       columns
		rows:          rows
		elapsed_parse: elapsed_parse
		elapsed_exec:  elapsed_exec
	}
}

fn new_result_msg(msg string, elapsed_parse time.Duration, elapsed_exec time.Duration) Result {
	return Result{
		msg:           msg
		elapsed_parse: elapsed_parse
		elapsed_exec:  elapsed_exec
	}
}

// row_count is the number of rows that an INSERT, UPDATE or DELETE inserted,
// updated or deleted. It is the number at the end of its msg (such as
// "INSERT 3"). For all other statements, it is 0 (zero), the same as
// SQLRowCount in libvsql.
fn (r Result) row_count() i64 {
	for prefix in ['INSERT ', 'UPDATE ', 'DELETE '] {
		if r.msg.starts_with(prefix) {
			return r.msg.all_after(prefix).i64()
		}
	}

	return 0
}

// next gives the iteration for V. Use it like::
//
//   for row in result { }
//
// A row is part of the result, so it can only be used until the result is
// freed (see free). It is not a copy: -autofree can copy each row, but it
// never frees the copies (https://github.com/vlang/v/issues/32980).
pub fn (mut r Result) next() ?Row {
	if r.idx >= r.rows.len {
		return none
	}
	defer {
		r.idx++
	}

	mut row := Row{}
	unsafe { vmemcpy(&row, &r.rows[r.idx], int(sizeof(Row))) }
	return row
}

// set_waits sets the times that the statement of r waited (see
// elapsed_lock).
//
// It changes r, and does not return a copy, because -autofree would free the
// fields of both.
fn (mut r Result) set_waits(waits WaitTimes) {
	// unsafe, because the fields are read-only outside of vsql.
	unsafe {
		r.elapsed_lock = time.Duration(i64(waits.lock_ns))
		r.elapsed_io = time.Duration(i64(waits.io_ns))
		r.elapsed_sleep = time.Duration(i64(waits.sleep_ns))
	}
}
