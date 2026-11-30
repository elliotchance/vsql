module vsql

import time

// SLEEP(seconds) waits for a number of seconds and returns NULL (V414-02). It's
// like pg_sleep in PostgreSQL and SLEEP in MySQL. It's mostly for testing
// locks, timeouts and concurrent transactions.
//
// It does something other than return a value, so it's NOT DETERMINISTIC and
// can't be in a CHECK constraint or a generated column.

fn register_utility_funcs(mut conn Connection) ! {
	// Any number is implicitly cast to a DOUBLE PRECISION, so the seconds can
	// have a fraction.
	conn.register_func(Func{'SLEEP', [Type{SQLType.is_double_precision, 0, 0, false, false}], false, func_sleep, Type{SQLType.is_integer, 0, 0, false, false}, false, false, [
		vsql_sleep,
	], ['SECONDS'], false})!
}

// sleep_interval is the longest that SLEEP waits before it checks whether the
// statement has been canceled.
const sleep_interval = 10 * time.millisecond

// SLEEP(seconds)
//
// A negative (or NaN) number of seconds doesn't wait. The wait is in short
// steps, so that the statement stops soon after it's canceled (see
// Connection.cancel).
fn func_sleep(ctx FunctionContext, args []Value) !Value {
	seconds := args[0].f64_value()
	if seconds > 0 {
		// A Duration is nanoseconds in an i64, which is about 292 years, so a
		// longer wait (or an infinite one) only stops when it's canceled.
		total := if seconds < 9.2e9 { time.Duration(i64(seconds * 1e9)) } else { time.infinite }
		sw := time.new_stopwatch()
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
