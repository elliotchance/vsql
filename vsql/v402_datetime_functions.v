module vsql

import math.big
import time

// The date and time functions that the SQL standard does not have, but other
// databases have (V402-09 to V402-12). MAKE_DATE, MAKE_TIME, MAKE_TIMESTAMP
// and MAKE_TIMESTAMPTZ make a datetime from its fields. Each field must be in
// the range of a datetime literal (see parse_timestamp_components). A field
// never rolls over into the next unit, but a leap second does, as in a literal.
// A field out of its range is a 22007, like a CAST of a string that is not a
// valid datetime. The result is NULL when an argument is NULL.

fn register_datetime_funcs(mut conn Connection) ! {
	// NOW() is a vsql extension (V402-01) that reads the wall clock each time
	// that vsql calls it. Thus, it is NOT DETERMINISTIC, unlike
	// CURRENT_TIMESTAMP (which does not change during the statement). For this
	// reason, it cannot be in a CHECK. Also, it is a function, so it cannot be
	// where only a datetime value function can be, such as a DEFAULT.
	conn.register_func(Func{'NOW', [], false, func_now, new_type('TIMESTAMP WITH TIME ZONE',
		6, 0), false, false, [vsql_now], [], false})!

	double_precision := Type{SQLType.is_double_precision, 0, 0, false, false}
	numeric := Type{SQLType.is_numeric, 0, 0, false, false}
	bigint := Type{SQLType.is_bigint, 0, 0, false, false}
	varchar := Type{SQLType.is_varchar, 0, 0, false, false}
	date := Type{SQLType.is_date, 0, 0, false, false}
	time6 := Type{SQLType.is_time_without_time_zone, 6, 0, false, false}
	timestamp6 := Type{SQLType.is_timestamp_without_time_zone, 6, 0, false, false}
	timestamptz6 := Type{SQLType.is_timestamp_with_time_zone, 6, 0, false, false}

	// vsql casts each integer to a BIGINT. The seconds can have a fraction, so
	// they are a NUMERIC (an exact number) or a DOUBLE PRECISION.
	conn.register_func(Func{'MAKE_DATE', [bigint, bigint, bigint], false, func_make_date, date, false, true, [
		vsql_make_date,
	], [], false})!
	for second in [numeric, double_precision] {
		conn.register_func(Func{'MAKE_TIME', [bigint, bigint, second], false, func_make_time, time6, false, true, [
			vsql_make_time,
		], [], false})!
		conn.register_func(Func{'MAKE_TIMESTAMP', [bigint, bigint, bigint, bigint, bigint, second], false, func_make_timestamp, timestamp6, false, true, [
			vsql_make_timestamp,
		], [], false})!

		// Without a time zone, the result is in the time zone of the session,
		// which can change. Thus, it is NOT DETERMINISTIC and cannot be in a
		// CHECK.
		conn.register_func(Func{'MAKE_TIMESTAMPTZ', [bigint, bigint, bigint, bigint, bigint, second], false, func_make_timestamptz, timestamptz6, false, false, [
			vsql_make_timestamptz,
		], [], false})!
		conn.register_func(Func{'MAKE_TIMESTAMPTZ', [bigint, bigint, bigint, bigint, bigint, second,
			varchar], false, func_make_timestamptz, timestamptz6, false, true, [
			vsql_make_timestamptz,
		], [], false})!
	}

	// LAST_DAY (V402-22) takes a DATE or TIMESTAMP. vsql casts a TIMESTAMP with
	// a lower precision to 6.
	for source in [date, timestamp6, timestamptz6] {
		conn.register_func(Func{'LAST_DAY', [source], false, func_last_day, date, false, true, [
			vsql_last_day,
		], [], false})!
	}

	// TO_TIMESTAMP (V402-24) takes the seconds as an exact number (vsql casts
	// each integer to a NUMERIC) or a DOUBLE PRECISION. The result is always at
	// UTC, so it is DETERMINISTIC.
	for epoch in [numeric, double_precision] {
		conn.register_func(Func{'TO_TIMESTAMP', [epoch], false, func_to_timestamp, timestamptz6, false, true, [
			vsql_to_timestamp,
		], [], false})!
	}

	// AGE (V402-23) is the whole years and months between two timestamps, or
	// from a timestamp to midnight today. vsql casts a DATE to a TIMESTAMP.
	// AGE(a) changes with the current date, so it is NOT DETERMINISTIC.
	for source in [timestamp6, timestamptz6] {
		conn.register_func(Func{'AGE', [source, source], false, func_age, age_type, false, true, [
			vsql_age,
		], [], false})!
		conn.register_func(Func{'AGE', [source], false, func_age, age_type, false, false, [
			vsql_age,
		], [], false})!
	}
}

// The range of TO_TIMESTAMP, in microseconds since 1970-01-01 00:00:00 UTC.
// It is from 0001-01-01 00:00:00 to 9999-12-31 23:59:59.999999, the same as a
// TIMESTAMP.
const to_timestamp_min_micros = i64(-62135596800) * 1_000_000
const to_timestamp_max_micros = i64(253402300800) * 1_000_000 - 1

// func_to_timestamp is the TIMESTAMP(6) WITH TIME ZONE at UTC that is a number
// of seconds since 1970-01-01 00:00:00 UTC (a Unix epoch), like PostgreSQL. A
// negative number is before 1970. vsql rounds down a fraction after 6 digits,
// so the result is always the microsecond that the number is in. A number out
// of the range (or a NaN or infinity) is a 22008.
fn func_to_timestamp(_ FunctionContext, args []Value) !Value {
	mut n := Numeric{}
	if args[0].typ.typ == .is_double_precision {
		x := args[0].f64_value()

		// The exact range is checked below. This only keeps out a NaN, the
		// infinities and huge numbers.
		if !(x > -1e12 && x < 1e12) {
			return sqlstate_22008()
		}
		n = new_numeric_from_f64(x)
	} else {
		n = args[0].numeric_value()
	}

	// Locals and add_integer, because -autofree does not free the operands
	// of an operator or the old value of an assignment.
	mut micros := big.integer_from_int(0)
	if !n.is_zero() {
		million := big.integer_from_int(1000000)
		scaled := n.numerator * million
		micros = scaled / n.denominator
		product := micros * n.denominator
		remainder := scaled - product
		if remainder.signum < 0 {
			// A local, because -autofree does not free a call result that is
			// an argument.
			minus_one := big.integer_from_int(-1)
			add_integer(mut micros, minus_one)
		}
	}

	min_micros := big.integer_from_i64(to_timestamp_min_micros)
	max_micros := big.integer_from_i64(to_timestamp_max_micros)
	if micros < min_micros || micros > max_micros {
		return sqlstate_22008()
	}

	typ := Type{SQLType.is_timestamp_with_time_zone, 6, 0, false, false}
	return Value{
		typ: typ
		v:   InternalValue{
			time_value: box_time(time_from_micros(typ, 0, big_integer_to_i64(micros)))
		}
	}
}

// age_type is the type of AGE. The age of PostgreSQL is one interval of
// years, months and days. An interval of vsql (and of the SQL standard) cannot
// have both months and days, so AGE does not have the days.
const age_type = new_interval_type(IntervalQualifier{.year, .month, max_interval_leading_precision, 0})

// func_age is the number of whole months from b to a (or from a to midnight
// today) as an INTERVAL YEAR TO MONTH. It is the difference of the years and
// months, minus one when the remaining part of a (its day and time) is before
// the remaining part of b. This is the same as the years and months of the age
// of PostgreSQL. When a is before b, it is negative, the same as -AGE(b, a).
// vsql compares values WITH TIME ZONE in the time zone of the session, like
// PostgreSQL.
fn func_age(ctx FunctionContext, args []Value) !Value {
	_, session_time_zone := ctx.statement_timestamp()
	mut times := []time.Time{}
	if args.len == 1 {
		today := ctx.current_timestamp()!.time_value().t
		times << new_lenient_time(today.year, today.month, today.day, 0, 0, 0, 0)
	}
	for arg in args {
		v := arg.time_value()
		times << if v.typ.typ == .is_timestamp_with_time_zone {
			v.t.add(time.minute * i64(session_time_zone - v.time_zone))
		} else {
			v.t
		}
	}

	a, b := times[0], times[1]
	months := if a.unix_nano() < b.unix_nano() { -age_months(b, a) } else { age_months(a, b) }

	// Locals, because -autofree does not free a call result that is an
	// argument.
	total := big.integer_from_i64(months)
	qualifier := age_type.interval_qualifier()
	interval := interval_from_big(total, qualifier)!
	return new_interval_value(age_type, interval)
}

// age_months is the number of whole months from b to a, where a is not before
// b.
fn age_months(a time.Time, b time.Time) i64 {
	mut months := i64(a.year - b.year) * 12 + a.month - b.month
	a_rest := ((i64(a.day) * 24 + a.hour) * 60 + a.minute) * 60 + a.second
	b_rest := ((i64(b.day) * 24 + b.hour) * 60 + b.minute) * 60 + b.second
	if a_rest < b_rest || (a_rest == b_rest && a.nanosecond < b.nanosecond) {
		months--
	}

	return months
}

// func_last_day is the last day of the month of a DATE or TIMESTAMP, as a DATE.
// A value WITH TIME ZONE uses the date in its own time zone, the same as a CAST
// to DATE.
fn func_last_day(_ FunctionContext, args []Value) !Value {
	t := args[0].time_value().t
	date := Type{SQLType.is_date, 0, 0, false, false}
	return Value{
		typ: date
		v:   InternalValue{
			time_value: box_time(Time{date, 0, new_lenient_time(t.year, t.month, days_in_month(t.month,
				t.year), 0, 0, 0, 0)})
		}
	}
}

fn func_make_date(_ FunctionContext, args []Value) !Value {
	return make_datetime(Type{SQLType.is_date, 0, 0, false, false}, args[0], args[1], args[2],
		none, 0)
}

fn func_make_time(_ FunctionContext, args []Value) !Value {
	return make_datetime(Type{SQLType.is_time_without_time_zone, 6, 0, false, false}, new_bigint_value(1970),
		new_bigint_value(1), new_bigint_value(1), [args[0], args[1], args[2]], 0)
}

fn func_make_timestamp(_ FunctionContext, args []Value) !Value {
	return make_datetime(Type{SQLType.is_timestamp_without_time_zone, 6, 0, false, false}, args[0],
		args[1], args[2], [args[3], args[4], args[5]], 0)
}

// func_make_timestamptz has the time zone of the session, if there is no time
// zone argument. A time zone argument is a time zone interval, as in a literal
// (such as "+05:30"). It cannot be the name of a time zone.
fn func_make_timestamptz(ctx FunctionContext, args []Value) !Value {
	mut time_zone := i16(0)
	if args.len == 7 {
		time_zone = parse_time_zone(args[6].string_value().trim(' ')) or {
			return sqlstate_22007()
		}
	} else {
		_, time_zone = ctx.conn.now()
	}

	return make_datetime(Type{SQLType.is_timestamp_with_time_zone, 6, 0, false, false}, args[0],
		args[1], args[2], [args[3], args[4], args[5]], time_zone)
}

// make_datetime is the datetime of type typ with the date fields, and the time
// fields (hour, minute and second) if there are any, at the time zone (in
// minutes from UTC). A TIME has the date 1970-01-01, like a TIME literal (see
// new_time_from_string).
fn make_datetime(typ Type, year_value Value, month_value Value, day_value Value, time_fields ?[]Value, time_zone i16) !Value {
	year, month, day := year_value.int_value(), month_value.int_value(), day_value.int_value()
	if year < 1 || year > 9999 || month < 1 || month > 12 || day < 1
		|| day > time.days_in_month(int(month), int(year))! {
		return sqlstate_22007()
	}

	mut hour, mut minute, mut micros := i64(0), i64(0), i64(0)
	if fields := time_fields {
		hour, minute = fields[0].int_value(), fields[1].int_value()
		micros = make_datetime_microseconds(fields[2])!
		if hour < 0 || hour > 23 || minute < 0 || minute > 59 {
			return sqlstate_22007()
		}
	}

	mut t := new_lenient_time(int(year), int(month), int(day), int(hour), int(minute),
		int(micros / 1000000), int(micros % 1000000) * 1000)

	// A leap second at 23:59 rolls over into the next day. A TIME wraps around
	// to the start of the same day, like a TIME literal (see
	// new_time_from_string).
	if typ.typ == .is_time_without_time_zone {
		t = new_lenient_time(1970, 1, 1, t.hour, t.minute, t.second, t.nanosecond)
	}

	// A leap second on the last day of 9999 would be in year 10000.
	if t.year > 9999 {
		return sqlstate_22007()
	}

	return Value{
		typ: typ
		v:   InternalValue{
			time_value: box_time(Time{typ, time_zone, t})
		}
	}
}

// make_datetime_microseconds is the seconds (a NUMERIC or DOUBLE PRECISION) in
// microseconds. A fraction past 6 digits is truncated, the same as a CAST to
// TIME(6). The seconds may be 60 or 61 for a leap second, the same as in a
// literal (see parse_timestamp_components).
fn make_datetime_microseconds(second Value) !i64 {
	n := if second.typ.typ == .is_double_precision {
		new_numeric_from_f64(second.f64_value())
	} else {
		second.numeric_value()
	}

	if n.is_zero() {
		return 0
	}

	// Locals, because -autofree does not free the operands of an operator.
	whole := n.integer()
	limit := big.integer_from_int(62)
	if n.is_negative() || whole >= limit {
		return sqlstate_22007()
	}
	million := big.integer_from_int(1000000)
	scaled := n.numerator * million
	micros := scaled / n.denominator

	return big_integer_to_i64(micros)
}

// datetime_arg_names are the names of the parameters of the functions in this
// file (see builtin_arg_names).
const datetime_arg_names = {
	'AGE':              ['A', 'B']
	'LAST_DAY':         ['SOURCE']
	'MAKE_DATE':        ['YEARS', 'MONTHS', 'DAYS']
	'MAKE_TIME':        ['HOURS', 'MINUTES', 'SECONDS']
	'MAKE_TIMESTAMP':   ['YEARS', 'MONTHS', 'DAYS', 'HOURS', 'MINUTES', 'SECONDS']
	'MAKE_TIMESTAMPTZ': ['YEARS', 'MONTHS', 'DAYS', 'HOURS', 'MINUTES', 'SECONDS', 'TIME_ZONE']
	'TO_TIMESTAMP':     ['EPOCH']
}

fn func_now(ctx FunctionContext, _ []Value) !Value {
	return ctx.clock_timestamp()
}
