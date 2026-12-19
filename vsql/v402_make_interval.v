module vsql

import math.big

// MAKE_INTERVAL(years, months, weeks, days, hours, mins, secs) (V402-21) builds
// an interval from numbers, like PostgreSQL's make_interval. An argument that
// you do not give is 0, so you can leave out any number of arguments at the
// end. The arguments are BIGINTs (vsql casts each integer to one), but secs
// can have a fraction. Thus, secs is a NUMERIC (an exact number) or a
// DOUBLE PRECISION. vsql truncates a fraction after the microseconds.
//
// PostgreSQL has one interval type that holds months, days and microseconds
// together. The SQL standard (and vsql) has a year-month interval and a
// day-time interval, and you cannot mix them. vsql knows the type of the
// result when it compiles the statement (see make_interval_type):
//
// - INTERVAL YEAR(8) TO MONTH when you give only years or months.
// - INTERVAL DAY(8) to the smallest unit that you give. For weeks or days, it
//   is INTERVAL DAY(8) (so that you can add it to a DATE). For hours, mins or
//   secs, it is INTERVAL DAY(8) TO HOUR, TO MINUTE or TO SECOND(6).
// - INTERVAL DAY(8) TO SECOND(6) when you give no units (MAKE_INTERVAL()).
//
// An argument that is a constant 0 (or NULL) does not count as a unit that you
// give, so MAKE_INTERVAL(0, 0, 0, 3) is an INTERVAL DAY(8). A year-month unit
// and a day-time unit together is an error. The leading field can have up to
// 8 digits. If it has more, the error is 22015 (interval field overflow).

// make_interval_names are the parameters of MAKE_INTERVAL. They are the same
// as the parameters of PostgreSQL, so that named arguments work the same way.
const make_interval_names = ['YEARS', 'MONTHS', 'WEEKS', 'DAYS', 'HOURS', 'MINS', 'SECS']

const make_interval_year_month = new_interval_type(IntervalQualifier{.year, .month, max_interval_leading_precision, 0})

const make_interval_day_time = new_interval_type(IntervalQualifier{.day, .second, max_interval_leading_precision, default_interval_fractional_precision})

fn register_make_interval_funcs(mut conn Connection) ! {
	bigint := Type{SQLType.is_bigint, 0, 0, false, false}
	numeric := Type{SQLType.is_numeric, 0, 0, false, false}
	double_precision := Type{SQLType.is_double_precision, 0, 0, false, false}
	for n in 0 .. make_interval_names.len {
		conn.register_func(Func{'MAKE_INTERVAL', []Type{len: n, init: bigint}, false, func_make_interval, make_interval_day_time, false, true, [
			vsql_make_interval,
		], [], false})!
	}
	for secs in [numeric, double_precision] {
		// The capacity has room for secs, because -autofree does not free the
		// memory that an array outgrows: https://github.com/vlang/v/issues/32977
		mut arg_types := []Type{len: make_interval_names.len - 1, cap: make_interval_names.len, init: bigint}
		arg_types << secs
		conn.register_func(Func{'MAKE_INTERVAL', arg_types, false, func_make_interval, make_interval_day_time, false, true, [
			vsql_make_interval,
		], [], false})!
	}
}

// make_interval_type is the type of MAKE_INTERVAL. It is a year-month
// interval if the arguments give only years or months. If not, it is a
// day-time interval to the smallest unit that the arguments give. An argument
// that is a constant 0 or NULL does not give a unit.
fn make_interval_type(mut c Compiler, args []BoundExpr) !Type {
	mut year_month, mut day_time := false, false
	mut end := IntervalField.second
	for i, arg in args {
		if arg.constant {
			value := arg.eval(mut c.conn, Row{}, c.params)!
			if value.is_null || value.as_numeric()!.is_zero() {
				continue
			}
		}

		if i < 2 {
			year_month = true
		} else {
			day_time = true
			// The weeks (2) and days (3) are DAY, the hours (4) are HOUR, the
			// mins (5) are MINUTE and the secs (6) are SECOND.
			end = unsafe { IntervalField(int(IntervalField.day) + if i < 3 { 0 } else { i - 3 }) }
		}
	}

	if year_month && day_time {
		return sqlstate_42601("MAKE_INTERVAL can't have both years or months and a smaller unit, add two intervals instead")
	}

	if year_month {
		return make_interval_year_month
	}
	if !day_time {
		return make_interval_day_time
	}

	fractional_precision := if end == .second { default_interval_fractional_precision } else { 0 }
	return new_interval_type(IntervalQualifier{.day, end, max_interval_leading_precision, fractional_precision})
}

// func_make_interval is a year-month interval if the years or months are not
// 0. If not, it is a day-time interval. make_interval_type sets the type of
// the result, and makes sure that the other arguments are 0 (so the value is
// always a whole number of the end field).
fn func_make_interval(_ FunctionContext, args []Value) !Value {
	// Each step of the arithmetic is a local, because -autofree does not free
	// a call result that is an operand. The array has space for all of the
	// fields, because -autofree does not free the old memory of an array that
	// grows (https://github.com/vlang/v/issues/32977).
	mut fields := []big.Integer{cap: make_interval_names.len}
	for i, arg in args {
		if i == 6 {
			// The seconds, in microseconds.
			n := make_interval_seconds(arg)
			million := big.integer_from_int(1000000)
			scaled := n.numerator * million
			fields << scaled / n.denominator
		} else {
			fields << big.integer_from_i64(arg.int_value())
		}
	}
	for fields.len < make_interval_names.len {
		fields << big.zero_int
	}

	if fields[0].signum != 0 || fields[1].signum != 0 {
		twelve := big.integer_from_int(12)
		years := fields[0] * twelve
		months := years + fields[1]
		return make_interval_value(make_interval_year_month, months)
	}

	seven := big.integer_from_int(7)
	weeks := fields[2] * seven
	days := weeks + fields[3]
	twenty_four := big.integer_from_int(24)
	day_hours := days * twenty_four
	hours := day_hours + fields[4]
	sixty := big.integer_from_int(60)
	hour_minutes := hours * sixty
	minutes := hour_minutes + fields[5]
	minute_micros := big.integer_from_i64(60000000)
	micros := minutes * minute_micros
	total := micros + fields[6]
	return make_interval_value(make_interval_day_time, total)
}

// make_interval_seconds is the seconds argument of MAKE_INTERVAL as a
// number. It is a function, because -autofree does not free the result of an
// if expression.
fn make_interval_seconds(arg Value) Numeric {
	if arg.typ.typ == .is_double_precision {
		return new_numeric_from_f64(arg.f64_value())
	}

	return arg.numeric_value()
}

// make_interval_value is the interval x (in months or microseconds). The
// error is 22015 (interval field overflow) if x is too large for the type.
fn make_interval_value(typ Type, x big.Integer) !Value {
	q := typ.interval_qualifier()
	n := interval_from_big(x, q)!
	q.check_leading(n)!

	return new_interval_value(typ, n)
}

// make_interval_arg_names are the names of the parameters of the functions in
// this file (see builtin_arg_names).
const make_interval_arg_names = {
	'MAKE_INTERVAL': make_interval_names
}
