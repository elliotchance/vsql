module main

// A TimePart is a part of the time of a statement, such as the time that it
// waited for locks. ms is in milliseconds.
struct TimePart {
	name string
	ms   i64
}

// min_time_part_ms is the smallest part (in milliseconds) that format_time
// shows.
const min_time_part_ms = 10

// format_time returns the time of a statement in seconds, such as "8.25s".
// total_ms is the whole time, in milliseconds. Each part of at least
// min_time_part_ms is also shown, after the execution time. The execution time
// is the time that is not in a part that is shown:
//
//   8.25s = 0.15s execution + 8.1s lock wait
//
// Thus the parts always add up to the total.
fn format_time(total_ms i64, parts []TimePart) string {
	mut shown := []string{}
	mut execution_ms := total_ms
	for part in parts {
		if part.ms >= min_time_part_ms {
			shown << '${format_seconds(part.ms)} ${part.name}'
			execution_ms -= part.ms
		}
	}
	if shown.len == 0 {
		return format_seconds(total_ms)
	}

	return '${format_seconds(total_ms)} = ${format_seconds(execution_ms)} execution + ${shown.join(' + ')}'
}

// format_seconds returns milliseconds as seconds, with no more than 3 decimal
// places and without trailing zeros. For example, 8100 is "8.1s" and 53 is
// "0.053s".
fn format_seconds(ms i64) string {
	mut sign := ''
	mut n := ms
	if n < 0 {
		sign = '-'
		n = -n
	}
	fraction := '${n % 1000:03}'.trim_right('0')
	if fraction == '' {
		return '${sign}${n / 1000}s'
	}

	return '${sign}${n / 1000}.${fraction}s'
}
