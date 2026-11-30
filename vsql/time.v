// time.v contains functions for dealing with dates and times.

module vsql

import time

// The concept is described by ISO/IEC 9075-1:2023, 4.6.3.5, Datetime types.

const second_period = i64(1000000)
const minute_period = 60 * second_period
const hour_period = 60 * minute_period
const day_period = 24 * hour_period
const month_period = 31 * day_period
const year_period = 12 * month_period

// When a precision is not specified by TIME or TIMESTAMP types we should use
// these defaults. These are layed out specifically in the SQL standard.
const default_time_precision = 0
const default_timestamp_precision = 6

// The SQL standard is pretty strict about the format for date and time
// literals. They express this through the grammar itself, but for simplicity
// and performance the lexer treats all strings the same.
//
// We need to emulate the grammar, which is expressed as:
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
// The years value must be four digits, and the other datetime components must
// be two digits (with the exception of the seconds fraction, which may have up
// to six digits). The period may be given without any fraction digits after it
// (such as '12:34:56.'), which is the same as no fraction.
//
// with_time_zone must only be true when s ends with a time zone (see
// has_time_zone), which isn't checked again.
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

// matches_datetime_pattern checks each character of s against the pattern,
// which must be the same length, where `0` is a digit, a space is any
// whitespace and `+` is a sign. Any other character must be the same. So the
// fields can't have an underscore between their digits, which only a numeric
// literal can (T662).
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

// Time is the internal way that time is represented and provides other
// conversions such as to/from storage and to/from V's native ``time.Time``.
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
// the end of the datetime string s, which must have one (see has_time_zone). The
// sign applies to both the hours and minutes, so "-00:30" is 30 minutes behind
// UTC, and the hours and minutes can't have opposite signs. It's an error
// (22009) if the minutes are more than 59 or it's out of range.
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
		// displacement, so it's a syntax error rather than 22009.
		//
		// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 43
		time_zone = time_zone_displacement(s) or {
			return sqlstate_42601("TIMESTAMP '${s}' is not valid")
		}

		// If we don't trim off the time zone, V will try and interpret it but
		// we don't want that because we handle the time zone separately.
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
// interval, such as "+05:30", or none if it's not valid. The sign applies to
// both the hours and minutes, so "-00:30" is 30 minutes behind UTC.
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

// parse_timestamp_components parses a string that has already been validated
// by is_unquoted_timestamp_string. Each component must be within the valid
// range for a Gregorian date and time.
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
	// Rules, 6). Seconds may be 60 or 61 to allow for leap seconds. These cannot
	// be represented so they will roll over into the next minute.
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
// ZONE time_zone (in minutes from UTC) if there is one. The fraction of a second
// is cut to prec digits (see Time.str_fractional_seconds). It's the same value
// as new_timestamp_value of its literal, without formatting and parsing it.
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

// new_lenient_time works like time.new except that components outside of their
// usual range overflow into the next unit (ie. 75 seconds becomes 1 minute and
// 15 seconds) rather than causing a panic.
fn new_lenient_time(year int, month int, day int, hour int, minute int, second int, nanosecond int) time.Time {
	unix := i64(time.days_from_unix_epoch(year, month, day)) * 86400 + i64(hour) * 3600 +
		i64(minute) * 60 + second

	return time.unix_nanosecond(unix, nanosecond)
}

// This is an internal constructor, you will want to use new_time_value
// (or similar others) to return the Value instead.
fn new_time_from_string(s string) !Time {
	// The easiest way to parse it is as a normal timestamp with a dummy date
	// part. We use 1970-01-01 because internally we still need to rely on the
	// unix timestamp in V's Time object. This data part will be ignored in
	// actual calculations.
	mut t := new_timestamp_from_string('1970-01-01 ${s}') or {
		return sqlstate_42601("TIME '${s}' is not valid")
	}

	if t.typ.typ == .is_timestamp_with_time_zone {
		t.typ.typ = .is_time_with_time_zone
	} else {
		t.typ.typ = .is_time_without_time_zone
	}

	// A leap second (such as '23:59:60') rolls over into the next day of the
	// dummy date. A TIME has no date, so it wraps around to the start of the
	// same day, otherwise it would compare (and sort, group, etc) differently
	// to the value it prints as.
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

// bytes returns the storage representation of the Time. The number of bytes
// used depends on the type, where combinations produce the sum of:
//
//   date = 4 bytes
//   time = 4 bytes
//   time zone = 2 bytes
//
// A Time is stored as a modulo of the respective parts (rather than in
// continuous form such as epoch seconds). This makes it faster to store an
// retrieve but cannot be used in calculations directly.
//
// It's also worth nothing that the SQL standard does not permit for fractional
// minute time zones. These are not used anymore, but for historical reason
// (even as recent as 1972) some time zones had a seconds component. Trying to
// use seconds in the time zone will result in a syntax error since the standard
// treats a timestamp as grammar. It will be up to you how to decide to round
// the time zone to whole minutes in these cases.
fn (t Time) bytes() []u8 {
	mut buf := new_empty_bytes()
	buf.write_i64(t.i64())

	if t.typ.typ == .is_time_with_time_zone || t.typ.typ == .is_timestamp_with_time_zone {
		buf.write_i16(t.time_zone)
	}

	return buf.bytes()
}

// i64 returns the canonical integer representation of a specific millisecond
// in time.
//
// Considering that the highest precision for seconds the SQL standard permits
// is 6 (that's microseconds) we can store any timestamp in an i64 with plenty
// of room to spare:
//
//   2^63 / (1e6 * 60 * 60 * 24 * 31 * 12) ~= 286967 years
//
// Unfortunatly, even with this ridiculous range of years we do not have enough
// spare digits to also encode the time zone (without reducing the years to
// around 400, even ultilizing the full 64 bits). So we store the timezone
// separate.
// utc_micros is the number of microseconds since 1970-01-01 00:00:00 UTC, for a
// time in the time zone (in minutes). A TIME has no date, so it's the time of
// day in UTC, which may wrap around midnight.
fn (t Time) utc_micros(time_zone i16) i64 {
	micros := t.t.unix() * 1_000_000 + i64(t.t.nanosecond / 1000) - i64(time_zone) * 60_000_000
	if t.typ.typ == .is_time_with_time_zone || t.typ.typ == .is_time_without_time_zone {
		day := i64(86_400_000_000)
		return ((micros % day) + day) % day
	}

	return micros
}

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

// str_date returns the date portion, such as '2022-06-30'. It doesn't use
// strftime because the C library on Linux doesn't pad years before 1000 with
// zeros.
fn (t Time) str_date() string {
	return '${t.t.year:04}-${t.t.month:02}-${t.t.day:02}'
}

// str_time returns the time portion, such as '12:34:56'. This does not include
// fractional seconds or time zone information. It doesn't use strftime because
// the C library on Windows returns an empty string for years before 1900.
fn (t Time) str_time() string {
	return '${t.t.hour:02}:${t.t.minute:02}:${t.t.second:02}'
}

// str_full_time returns the time, fractional seconds (rounded to prec) and time
// zone information (if included).
//
// If allow_time_zone is false, the time zone information will never be included
// in the output. Otherwise the time zone will be optionally included depending
// on the type.
//
// See str_time_zone for details about sql_formatting.
fn (t Time) str_full_time(prec int, allow_time_zone bool, sql_formatting bool) string {
	return t.str_time() + t.str_fractional_seconds(prec) +
		t.str_time_zone(allow_time_zone, sql_formatting)
}

// str_full_timestamp works the same way as str_full_time but also includes the
// date portion.
//
// See str_time_zone for details about sql_formatting.
fn (t Time) str_full_timestamp(prec int, allow_time_zone bool, sql_formatting bool) string {
	return t.str_date() + if sql_formatting {
		' '
	} else {
		'T'
	} + t.str_full_time(prec, allow_time_zone, sql_formatting)
}

// str_fractional_seconds returns the fractional seconds which can either be
// empty for zero size or include the proceeding decimal and be zero padded to
// the size, such as '.123000'.
//
// This function takes a prec to allow for external rounding. For normal
// formatting you should pass in the current type precision.
fn (t Time) str_fractional_seconds(prec int) string {
	if prec == 0 {
		return ''
	}

	// The microseconds are padded so that leading zeros are kept (6
	// microseconds is ".000006"), then rounded down to the precision.
	//
	// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 16.b
	s := left_pad(int(t.t.nanosecond / 1000).str(), '0', 6)

	return '.' + s[..prec]
}

// str_time_zone returns an empty string when not part of the type (ie. WITHOUT
// TIME ZONE) or the encoded time zone, such as '+0500'.
//
// If allow_time_zone is false, the time zone information will never be included
// in the output. Otherwise the time zone will be optionally included depending
// on the type.
//
// If sql_formatting is true, a ':' will be placed between the hours and
// minutes. This is rather annoying thing (as I best understand it, I may be
// wrong) that *receiving* a time zone need to be like '+05:00' but *formatting*
// a time zone must be in '+0500'. Because this function is used to format a
// time zone that will do back into another value we need it to do both
// depending on the situation.
fn (t Time) str_time_zone(allow_time_zone bool, sql_formatting bool) string {
	if !allow_time_zone {
		return ''
	}

	if t.typ.typ != .is_time_with_time_zone && t.typ.typ != .is_timestamp_with_time_zone {
		return ''
	}

	mut s := ''
	negative := t.time_zone < 0
	mut time_zone := t.time_zone
	if negative {
		time_zone *= -1
	}

	if t.time_zone >= 0 {
		s += '+'
	} else {
		s += '-'
	}

	hours := time_zone / 60
	minutes := time_zone % 60

	if hours < 10 {
		s += '0${hours}'
	} else {
		s += '${hours}'
	}

	if sql_formatting {
		s += ':'
	}

	if minutes < 10 {
		s += '0${minutes}'
	} else {
		s += '${minutes}'
	}

	return s
}

// time_zone_value is the current time zone of the session, such as "+05:00".
fn time_zone_value(conn &Connection) string {
	_, offset := conn.session_now()

	return time_zone_str(offset)
}

// time_zone_str formats a time zone (in minutes), such as "+05:00".
fn time_zone_str(time_zone i16) string {
	mut offset := time_zone
	mut s := ''

	if offset < 0 {
		s += '-'
		offset *= -1
	} else {
		s += '+'
	}

	s += left_pad(int(offset / 60).str(), '0', 2) + ':' + left_pad(int(offset % 60).str(), '0', 2)

	return s
}

// set_statement_timestamp reads the clock for a statement that's starting. The
// statement timestamp is "not set" when each statement starts, and then it's
// set once (here, rather than when it's first needed) so that every <datetime
// value function> in the statement returns the same time. There are no
// triggers or SQL-invoked routines that could share the timestamp of the
// statement that invoked them. The rows of a cursor in the SQL/CLI are all
// evaluated by its OPEN statement, so they're at the same instant too.
//
// ISO/IEC 9075-2:2023, 6.43, <datetime value function>, General Rules, 1
// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 5
// ISO/IEC 9075-3:2003, 5.4, Implicit cursor, General Rules, 8.a.iii
// ISO/IEC 9075-3:2003, 6.49, ParamData, General Rules, 17.b.i.6.C
fn (mut conn Connection) set_statement_timestamp() {
	conn.statement_timestamp, conn.statement_time_zone = conn.session_now()
}

// session_now is the time from conn.now() (in UTC), and the current default
// time zone displacement of the SQL-session (in minutes). The SQL-session starts
// in the time zone of conn.now(), which is its original time zone displacement,
// and only SET TIME ZONE changes it.
//
// ISO/IEC 9075-2:2023, 4.45.3, SQL-session properties
fn (conn &Connection) session_now() (time.Time, i16) {
	now, original := conn.now()

	return now, conn.session_time_zone or { original }
}

// local_now is the statement timestamp in the session's time zone (the UTC
// time from conn.now() shifted by its offset), as used by CURRENT_DATE,
// CURRENT_TIME, etc.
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
	mut s := local.strftime('%Y-%m-%d %H:%M:%S')
	if prec > 0 {
		s += '.' + left_pad(int(local.nanosecond / 1000).str(), '0', 6).substr(0, prec)
	}

	return s + time_zone_str(time_zone)
}

fn default_now() (time.Time, i16) {
	return time.utc(), i16(time.offset() / 60)
}
