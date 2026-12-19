// time.v contains Time, and the functions for dates and times.

module vsql

import strings
import time

// ISO/IEC 9075-1:2023, 4.6.3.5, Datetime types

const second_period = i64(1000000)
const minute_period = 60 * second_period
const hour_period = 60 * minute_period
const day_period = 24 * hour_period
const month_period = 31 * day_period
const year_period = 12 * month_period

// These are the default precisions of TIME and TIMESTAMP, when the type does
// not have a precision. The SQL standard gives these values.
const default_time_precision = 0
const default_timestamp_precision = 6

// The SQL standard has a strict format for date and time literals. The grammar
// gives this format, but the lexer reads all strings the same, because this is
// simpler and faster. Thus this function does the same as the grammar:
//
//   <unquoted timestamp string> ::=
//     <unquoted date string> <space> <unquoted time string>
//
//   <unquoted date string> ::= <date value>
//
//   <unquoted time string> ::= <time value> [ <time zone interval> ]
//
//   <date value> ::=
//     <years value> <minus sign> <months value> <minus sign> <days value>
//
//   <time value> ::=
//     <hours value> <colon> <minutes value> <colon> <seconds value>
//
//   <time zone interval> ::=
//     <sign> <hours value> <colon> <minutes value>
//
// The years value must have four digits. The other datetime fields must have
// two digits, but the fraction of the seconds can have a maximum of six
// digits. The period can have no digits after it (such as '12:34:56.'), which
// is the same as no fraction.
//
// with_time_zone must be true only when s ends with a time zone (see
// has_time_zone). This function does not check that again.
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 39
fn is_unquoted_timestamp_string(s string, with_time_zone bool) bool {
	timestamp := if with_time_zone { s[..s.len - 6] } else { s }

	if timestamp.len < 19 || !matches_datetime_pattern(timestamp[..19], '0000-00-00 00:00:00') {
		return false
	}

	fraction := timestamp[19..]

	return fraction.len == 0 || (fraction.len <= 7
		&& matches_datetime_pattern(fraction, '.000000'[..fraction.len]))
}

// matches_datetime_pattern compares each character of s with the pattern,
// which must have the same length. In the pattern, `0` is a digit, a space is
// a white space character and `+` is a sign. All other characters must be the
// same. Thus the fields cannot have an underscore between their digits (only a
// numeric literal can, T662).
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 44, 45 and 46
fn matches_datetime_pattern(s string, pattern string) bool {
	for i in 0 .. s.len {
		ok := match pattern[i] {
			`0` { s[i].is_digit() }
			` ` { s[i].is_space() }
			`+` { s[i] == `+` || s[i] == `-` }
			else { s[i] == pattern[i] }
		}
		if !ok {
			return false
		}
	}

	return true
}

// Time is the internal representation of time. It gives other conversions,
// such as to/from storage and to/from V's native ``time.Time``.
pub struct Time {
pub mut:
	// typ is the type, where ``typ.size`` is the precision (0 to 6).
	typ Type
	// time_zone is the offset from UTC in minutes (positive or negative).
	time_zone i16
	// t is the date and time as a V ``time.Time``.
	t time.Time
}

// The range of a time zone displacement is implementation-defined, but it must
// reach at least -12:00 and +14:00. vsql's is -14:00 to +14:00, in minutes.
//
// ISO/IEC 9075-2:2023, 6.1, <data type>, General Rules, 6
const min_time_zone_displacement = -840
const max_time_zone_displacement = 840

// has_time_zone reports whether the datetime string s ends with a time zone
// displacement ("+HH:MM" or "-HH:MM"), which may still be out of range.
fn has_time_zone(s string) bool {
	return s.len > 6 && matches_datetime_pattern(s[s.len - 6..], '+00:00')
}

// time_zone_displacement returns the time zone displacement (in minutes) at
// the end of the datetime string s, which must have one (see has_time_zone).
// The sign is for the hours and the minutes. Thus "-00:30" is 30 minutes before
// UTC, and the hours and minutes cannot have different signs. It is an error
// (22009) if the minutes are more than 59, or if the value is out of range.
//
// ISO/IEC 9075-2:2023, 6.1, <data type>, General Rules, 8
fn time_zone_displacement(s string) !i16 {
	hours := i16(s[s.len - 5..s.len - 3].int())
	minutes := i16(s[s.len - 2..s.len].int())
	mut time_zone := hours * 60 + minutes
	if s[s.len - 6] == `-` {
		time_zone = -time_zone
	}

	if minutes > 59 || time_zone < min_time_zone_displacement
		|| time_zone > max_time_zone_displacement {
		return sqlstate_22009()
	}

	return time_zone
}

// This is an internal constructor, you will want to use new_timestamp_value
// (or similar others) to return the Value instead.
fn new_timestamp_from_string(s string) !Time {
	expects_time_zone := has_time_zone(s)

	if !is_unquoted_timestamp_string(s, expects_time_zone) {
		return sqlstate_42601("TIMESTAMP '${s}' is not valid")
	}

	mut time_zone := i16(0)
	mut to_parse := s
	if expects_time_zone {
		// A <time zone interval> of a literal must be a valid time zone
		// displacement. Thus the error is a syntax error, not 22009.
		//
		// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 43
		time_zone = time_zone_displacement(s) or {
			return sqlstate_42601("TIMESTAMP '${s}' is not valid")
		}

		// Remove the time zone, because vsql reads it separately. If not, V
		// tries to read it.
		to_parse = s.substr(0, s.len - 6)
	}

	mut typ := Type{
		typ:  if expects_time_zone {
			.is_timestamp_with_time_zone
		} else {
			.is_timestamp_without_time_zone
		}
		size: if to_parse.contains('.') { u8(to_parse.len - to_parse.index_u8(`.`)) - 1 } else { 0 }
	}

	return Time{typ, time_zone, parse_timestamp_components(to_parse) or {
		return sqlstate_42601("TIMESTAMP '${s}' is not valid")
	}}
}

// parse_time_zone is the time zone (in minutes from UTC) of a time zone
// interval, such as "+05:30", or none if it is not valid. The sign is for the
// hours and the minutes. Thus "-00:30" is 30 minutes before UTC.
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 43
fn parse_time_zone(s string) ?i16 {
	if s.len != 6 || !matches_datetime_pattern(s, '+00:00') {
		return none
	}

	hours := i16(s[1..3].int())
	minutes := i16(s[4..6].int())
	time_zone := hours * 60 + minutes
	if minutes > 59 || time_zone > max_time_zone_displacement {
		return none
	}

	return if s[0] == `-` { -time_zone } else { time_zone }
}

// parse_timestamp_components parses a string that is_unquoted_timestamp_string
// already checked. Each field must be in the valid range for a Gregorian date
// and time.
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 40 (and Table 11)
fn parse_timestamp_components(s string) !time.Time {
	date_and_time := s.fields()
	if date_and_time.len != 2 {
		return error('invalid timestamp')
	}

	date_parts := date_and_time[0].split('-')
	time_parts := date_and_time[1].split(':')
	if date_parts.len != 3 || time_parts.len != 3 {
		return error('invalid timestamp')
	}

	year, month, day := date_parts[0].int(), date_parts[1].int(), date_parts[2].int()
	if year < 1 || year > 9999 || month < 1 || month > 12 || day < 1
		|| day > time.days_in_month(month, year)! {
		return error('invalid timestamp')
	}

	hour, minute := time_parts[0].int(), time_parts[1].int()

	seconds_and_fraction := time_parts[2].split('.')
	second := seconds_and_fraction[0].int()

	// The valid values of each field are in Table 11, "Valid values for
	// datetime fields" (ISO/IEC 9075-2:2023, 6.1, <data type>, General
	// Rules, 6). The seconds can be 60 or 61, for leap seconds. vsql cannot
	// keep these values, so they go into the next minute.
	if hour > 23 || minute > 59 || second > 61 {
		return error('invalid timestamp')
	}

	mut nanosecond := 0
	if seconds_and_fraction.len > 1 {
		nanosecond = (seconds_and_fraction[1] + '000000000'[seconds_and_fraction[1].len..]).int()
	}

	return new_lenient_time(year, month, day, hour, minute, second, nanosecond)
}

// timestamp_value is the TIMESTAMP(prec) value of the local time t, WITH TIME
// ZONE time_zone (in minutes from UTC) if there is a time zone. The fraction of
// a second has only prec digits (see Time.str_fractional_seconds). It is the
// same value as new_timestamp_value of its literal, but without the format and
// parse steps.
fn timestamp_value(t time.Time, prec int, time_zone ?i16) Value {
	typ := Type{
		typ:  if time_zone != none {
			.is_timestamp_with_time_zone
		} else {
			.is_timestamp_without_time_zone
		}
		size: prec
	}
	unit := [1000000000, 100000000, 10000000, 1000000, 100000, 10000, 1000][prec]

	return Value{
		typ: typ
		v:   InternalValue{
			time_value: box_time(Time{typ, time_zone or { 0 }, new_lenient_time(t.year,
				t.month, t.day, t.hour, t.minute, t.second, t.nanosecond / unit * unit)})
		}
	}
}

// new_lenient_time is like time.new, but a field outside of its usual range
// goes into the next unit (for example, 75 seconds becomes 1 minute and 15
// seconds). It does not cause a panic.
fn new_lenient_time(year int, month int, day int, hour int, minute int, second int, nanosecond int) time.Time {
	unix := i64(time.days_from_unix_epoch(year, month, day)) * 86400 + i64(hour) * 3600 +
		i64(minute) * 60 + second

	return time.unix_nanosecond(unix, nanosecond)
}

// This is an internal constructor, you will want to use new_time_value
// (or similar others) to return the Value instead.
fn new_time_from_string(s string) !Time {
	// vsql parses it as a usual timestamp with a temporary date. The date is
	// 1970-01-01, because the Time of V uses the unix timestamp. The
	// calculations ignore this date.
	mut t := new_timestamp_from_string('1970-01-01 ${s}') or {
		return sqlstate_42601("TIME '${s}' is not valid")
	}

	if t.typ.typ == .is_timestamp_with_time_zone {
		t.typ.typ = .is_time_with_time_zone
	} else {
		t.typ.typ = .is_time_without_time_zone
	}

	// A leap second (such as '23:59:60') goes into the next day of the
	// temporary date. A TIME has no date, so it goes back to the start of the
	// same day. If not, it compares (and sorts, groups, and so on) differently
	// from the value that it shows.
	return Time{t.typ, t.time_zone, new_lenient_time(1970, 1, 1, t.t.hour, t.t.minute,
		t.t.second, t.t.nanosecond)}
}

// This is an internal constructor, you will want to use new_date_value
// (or similar others) to return the Value instead.
fn new_date_from_string(s string) !Time {
	// The easiest way to parse it is as a normal timestamp with a dummy time
	// part.
	mut t := new_timestamp_from_string('${s} 00:00:00') or {
		return sqlstate_42601("DATE '${s}' is not valid")
	}

	t.typ.typ = .is_date

	return Time{t.typ, t.time_zone, t.t}
}

fn new_time_from_components(typ Type, year int, month int, day int, hour int, minute int, second int, microsecond int, time_zone i16) Time {
	return Time{typ, time_zone, new_lenient_time(year, month, day, hour, minute, second,
		microsecond * 1000)}
}

fn new_time_from_bytes(typ Type, bytes []u8) Time {
	mut buf := new_bytes(bytes)
	mut ts_i64 := buf.read_i64()

	year := int(ts_i64 / year_period)
	ts_i64 -= year * year_period

	month := int(ts_i64 / month_period)
	ts_i64 -= month * month_period

	day := int(ts_i64 / day_period)
	ts_i64 -= day * day_period

	hour := int(ts_i64 / hour_period)
	ts_i64 -= hour * hour_period

	minute := int(ts_i64 / minute_period)
	ts_i64 -= minute * minute_period

	second := int(ts_i64 / second_period)
	ts_i64 -= second * second_period

	mut time_zone := i16(0)
	if typ.typ == .is_time_with_time_zone || typ.typ == .is_timestamp_with_time_zone {
		time_zone = buf.read_i16()
	}

	return new_time_from_components(typ, year, month, day, hour, minute, second, int(ts_i64),
		time_zone)
}

// time_bytes_len is the number of bytes of a Time of the datetime type t (see
// Time.bytes).
fn (t Type) time_bytes_len() int {
	if t.typ in [.is_time_with_time_zone, .is_timestamp_with_time_zone] {
		return 10
	}

	return 8
}

// bytes returns the Time as vsql stores it: the 8 bytes of i64, and then 2
// bytes for the time zone (only for a type WITH TIME ZONE).
//
// The i64 has each field at a fixed position (not a continuous value such as
// epoch seconds), so it is fast to store and read. But vsql cannot use it
// directly in calculations.
//
// The SQL standard does not permit a time zone with a fraction of a minute.
// Some old time zones (before 1972) had seconds, but they are not in use now.
// Seconds in a time zone cause a syntax error, because the standard gives a
// timestamp as grammar. Round these time zones to whole minutes.
fn (t Time) bytes() []u8 {
	mut buf := new_empty_bytes()
	buf.write_i64(t.i64())

	if t.typ.typ == .is_time_with_time_zone || t.typ.typ == .is_timestamp_with_time_zone {
		buf.write_i16(t.time_zone)
	}

	return buf.bytes()
}

// utc_micros is the number of microseconds since 1970-01-01 00:00:00 UTC, for a
// time in the time zone (in minutes). A TIME has no date, so it is the time of
// day in UTC, which can go past midnight to the start of the day.
fn (t Time) utc_micros(time_zone i16) i64 {
	micros := t.t.unix() * 1_000_000 + i64(t.t.nanosecond / 1000) - i64(time_zone) * 60_000_000
	if t.typ.typ == .is_time_with_time_zone || t.typ.typ == .is_time_without_time_zone {
		day := i64(86_400_000_000)
		return ((micros % day) + day) % day
	}

	return micros
}

// i64 is the date and time as one integer of microseconds, where each month
// has 31 days (see year_period). The time zone is not part of it.
//
// The maximum precision of seconds in the SQL standard is 6 (microseconds).
// Thus an i64 has space for all timestamps:
//
//   2^63 / (1e6 * 60 * 60 * 24 * 31 * 12) ~= 286967 years
//
// But there is not sufficient space for the time zone also (the years must
// then be approximately 400 or less). Thus vsql stores the time zone
// separately.
fn (t Time) i64() i64 {
	return t.date_i64() + t.time_i64()
}

// See i64() for details.
fn (t Time) time_i64() i64 {
	return t.t.hour * hour_period + t.t.minute * minute_period + t.t.second * second_period +
		int(t.t.nanosecond / 1000)
}

// See i64() for details.
fn (t Time) date_i64() i64 {
	return t.t.year * year_period + t.t.month * month_period + t.t.day * day_period
}

// Returns the Time formatted based on its type.
fn (t Time) str() string {
	return match t.typ.typ {
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
			t.str_full_timestamp(t.typ.size, true, false)
		}
		.is_time_with_time_zone, .is_time_without_time_zone {
			t.str_full_time(t.typ.size, true, false)
		}
		.is_date {
			t.str_date()
		}
		else {
			// Not possible.
			''
		}
	}
}

// str_literal returns the Time as the shortest SQL <literal> that represents
// it, such as "TIMESTAMP '2022-06-30 12:34:56+05:00'".
fn (t Time) str_literal() string {
	return match t.typ.typ {
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone {
			"TIMESTAMP '${t.str_full_timestamp(t.typ.size, true, true)}'"
		}
		.is_time_with_time_zone, .is_time_without_time_zone {
			"TIME '${t.str_full_time(t.typ.size, true, true)}'"
		}
		.is_date {
			"DATE '${t.str_date()}'"
		}
		else {
			// Not possible.
			''
		}
	}
}

// str_date returns the date part, such as '2022-06-30'. It does not use
// strftime, because on Linux, the C library does not add zeros to the years
// before 1000.
fn (t Time) str_date() string {
	return '${t.t.year:04}-${t.t.month:02}-${t.t.day:02}'
}

// str_time returns the time part, such as '12:34:56', without the fraction of
// the seconds or the time zone. It does not use strftime, because on Windows,
// the C library returns an empty string for years before 1900.
fn (t Time) str_time() string {
	return '${t.t.hour:02}:${t.t.minute:02}:${t.t.second:02}'
}

// str_full_time returns the time, the fraction of the seconds (rounded to prec)
// and the time zone (if there is one).
//
// If allow_time_zone is false, the result never has the time zone. If it is
// true, the result has the time zone only if the type has a time zone.
//
// See str_time_zone for details about sql_formatting.
fn (t Time) str_full_time(prec int, allow_time_zone bool, sql_formatting bool) string {
	// Locals, because -autofree does not free a call result that is a part
	// of an expression.
	clock := t.str_time()
	fraction := t.str_fractional_seconds(prec)
	zone := t.str_time_zone(allow_time_zone, sql_formatting)
	return '${clock}${fraction}${zone}'
}

// str_full_timestamp works the same way as str_full_time but also includes the
// date portion.
//
// See str_time_zone for details about sql_formatting.
fn (t Time) str_full_timestamp(prec int, allow_time_zone bool, sql_formatting bool) string {
	// Locals, because -autofree does not free a call result that is a part
	// of an expression.
	date := t.str_date()
	separator := if sql_formatting { ' ' } else { 'T' }
	full_time := t.str_full_time(prec, allow_time_zone, sql_formatting)
	return '${date}${separator}${full_time}'
}

// str_fractional_seconds returns the fraction of the seconds. It is empty for a
// prec of 0. If not, it is a period and prec digits, with zeros at the end if
// necessary, such as '.123000'.
//
// The caller gives prec, so it can use a different precision. Usually, it is
// the precision of the type.
fn (t Time) str_fractional_seconds(prec int) string {
	if prec == 0 {
		return ''
	}

	// The microseconds are padded so that leading zeros are kept (6
	// microseconds is ".000006"), then rounded down to the precision.
	//
	// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 16.b
	// Locals, because -autofree does not free a slice of a temporary. (It
	// does not free the result of int.str() either.)
	micros := int(t.t.nanosecond / 1000)
	s := '${micros:06}'
	fraction := s.substr(0, prec)

	return '.' + fraction
}

// str_time_zone returns the time zone, such as '+0500'. It returns an empty
// string if the type has no time zone (WITHOUT TIME ZONE), or if
// allow_time_zone is false.
//
// If sql_formatting is true, there is a ':' between the hours and minutes (such
// as '+05:00'). A time zone in a datetime literal must have the ':', but other
// output uses '+0500'. vsql also uses this function to make text that it reads
// again, so it must do both.
fn (t Time) str_time_zone(allow_time_zone bool, sql_formatting bool) string {
	if !allow_time_zone {
		return ''
	}

	if t.typ.typ != .is_time_with_time_zone && t.typ.typ != .is_timestamp_with_time_zone {
		return ''
	}

	// One interpolation, and not "s +=", because -autofree does not free the
	// old string of += (https://github.com/vlang/v/issues/33541).
	sign := if t.time_zone < 0 { '-' } else { '+' }
	time_zone := if t.time_zone < 0 { -int(t.time_zone) } else { int(t.time_zone) }
	separator := if sql_formatting { ':' } else { '' }

	return '${sign}${time_zone / 60:02}${separator}${time_zone % 60:02}'
}

// time_zone_value is the current time zone of the session, such as "+05:00".
fn time_zone_value(conn &Connection) string {
	_, offset := conn.session_now()

	return time_zone_str(offset)
}

// time_zone_str formats a time zone (in minutes), such as "+05:00".
fn time_zone_str(time_zone i16) string {
	// A builder, because -autofree does not free the old value of "s += x",
	// or a call result in a "+".
	mut offset := i64(time_zone)
	mut sb := strings.new_builder(6)
	if offset < 0 {
		sb.write_u8(`-`)
		offset *= -1
	} else {
		sb.write_u8(`+`)
	}
	write_zpad(mut sb, offset / 60, 2)
	sb.write_u8(`:`)
	write_zpad(mut sb, offset % 60, 2)

	return sb.str()
}

// set_statement_timestamp reads the clock for a statement that starts. The
// statement timestamp is "not set" when each statement starts. vsql sets it one
// time (here, not when a function first needs it), so each <datetime value
// function> in the statement returns the same time. There are no triggers or
// SQL-invoked routines that use the timestamp of the statement that calls
// them. The OPEN statement of a cursor in the SQL/CLI calculates all of its
// rows, so they also have the same time.
//
// ISO/IEC 9075-2:2023, 6.43, <datetime value function>, General Rules, 1
// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 5
// ISO/IEC 9075-3:2003, 5.4, Implicit cursor, General Rules, 8.a.iii
// ISO/IEC 9075-3:2003, 6.49, ParamData, General Rules, 17.b.i.6.C
fn (mut conn Connection) set_statement_timestamp() {
	conn.statement_timestamp, conn.statement_time_zone = conn.session_now()
}

// session_now is the time from conn.now() (in UTC), and the current default
// time zone displacement of the SQL-session (in minutes). The SQL-session
// starts in the time zone of conn.now(), which is its original time zone
// displacement. Only SET TIME ZONE changes it.
//
// ISO/IEC 9075-2:2023, 4.45.3, SQL-session properties
fn (conn &Connection) session_now() (time.Time, i16) {
	now, original := conn.now()

	return now, conn.session_time_zone or { original }
}

// local_now is the statement timestamp in the time zone of the session (the UTC
// time from conn.now() plus the offset). CURRENT_DATE, CURRENT_TIME and the
// other datetime functions use it.
//
// ISO/IEC 9075-2:2023, 6.43, <datetime value function>, General Rules, 2
fn local_now(conn &Connection) time.Time {
	return conn.statement_timestamp.add_seconds(int(conn.statement_time_zone) * 60)
}

// timestamp_with_time_zone_str formats a time (in UTC) in a time zone (in
// minutes from UTC) as a TIMESTAMP(prec) WITH TIME ZONE literal, such as
// "2022-07-04 14:05:03.120056+05:00".
fn timestamp_with_time_zone_str(utc time.Time, time_zone i16, prec int) string {
	local := utc.add_seconds(int(time_zone) * 60)
	// Locals, and append_string to free the old value, because -autofree
	// does not free the old value of "+=", or a call result that is an
	// argument or a receiver.
	mut s := local.strftime('%Y-%m-%d %H:%M:%S')
	if prec > 0 {
		micros := int(local.nanosecond / 1000)
		padded := '${micros:06}'
		fraction := padded.substr(0, prec)
		s = append_string(s, '.', fraction)
	}
	zone := time_zone_str(time_zone)
	s = append_string(s, zone, '')

	return s
}

fn default_now() (time.Time, i16) {
	return time.utc(), i16(time.offset() / 60)
}
