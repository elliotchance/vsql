module vsql

import time

// SLEEP(seconds) waits for a number of seconds and returns NULL (V414-02). It
// is like pg_sleep in PostgreSQL and SLEEP in MySQL. Its usual use is to test
// locks, timeouts and concurrent transactions.
//
// It does more than return a value, so it is NOT DETERMINISTIC, and cannot be
// in a CHECK constraint or a generated column.

fn register_utility_funcs(mut conn Connection) ! {
	// vsql casts each number to a DOUBLE PRECISION, so the seconds can have a
	// fraction.
	conn.register_func(Func{'SLEEP', [Type{SQLType.is_double_precision, 0, 0, false, false, 0}], false, func_sleep, Type{SQLType.is_integer, 0, 0, false, false, 0}, false, false, [
		vsql_sleep,
	], ['SECONDS'], false})!
}

// sleep_interval is the longest time that SLEEP waits before it checks if
// the statement was canceled.
const sleep_interval = 10 * time.millisecond

// SLEEP(seconds)
//
// A negative (or NaN) number of seconds does not wait. The wait is in short
// steps, so that the statement stops soon after you cancel it (see
// Connection.cancel).
fn func_sleep(ctx FunctionContext, args []Value) !Value {
	seconds := args[0].f64_value()
	if seconds > 0 {
		// A Duration is nanoseconds in an i64, which is approximately 292
		// years. Thus, a longer wait (or an infinite wait) stops only when you
		// cancel it.
		total := if seconds < 9.2e9 { time.Duration(i64(seconds * 1e9)) } else { time.infinite }
		sw := time.new_stopwatch()
		// The wait is part of the time that the statement waited (see
		// WaitTimes), also if it is canceled.
		defer {
			unsafe {
				ctx.conn.sleep_ns += u64(sw.elapsed().nanoseconds())
			}
		}
		for {
			ctx.conn.check_canceled()!
			left := total - sw.elapsed()
			if left <= 0 {
				break
			}
			time.sleep(if left < sleep_interval { left } else { sleep_interval })
		}
	}

	return new_null_value(.is_integer)
}
