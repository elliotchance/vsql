module vsql

import crypto.rand
import time

// The UUID functions (V407-01 to V407-04) make a UUID (RFC 9562). Also, they
// convert a UUID between its text and a BINARY(16). The SQL standard does not
// have a UUID type. Thus, a UUID is the usual text: 32 lower case hexadecimal
// digits in groups of 8, 4, 4, 4 and 12. Dashes separate the groups.
//
// The random bits come from the cryptographically secure generator of the
// operating system (crypto.rand, not the rand that RANDOM() uses). Thus, you
// cannot predict a UUID from the UUIDs before it (see docs/functions.rst).

fn register_uuid_funcs(mut conn Connection) ! {
	uuid_text := Type{ typ: SQLType.is_varchar, size: 36 }
	varchar := Type{ typ: SQLType.is_varchar }
	varbinary := Type{ typ: SQLType.is_varbinary }
	uuid_binary := Type{ typ: SQLType.is_binary, size: 16 }

	// The generators return a different value each time that vsql calls them,
	// so they are NOT DETERMINISTIC, like RANDOM().
	conn.register_func(Func{'GENERATE_UUID_V4', [], false, fn (_ FunctionContext, _ []Value) !Value {
		// Locals, because -autofree does not free a call result that is an argument.
		random := rand.bytes(16)!
		octets := uuid_octets(4, random)
		text := uuid_str(octets)
		return new_varchar_value(text)
	}, uuid_text, false, false, [vsql_generate_uuid_v4], [], false})!
	conn.register_func(Func{'GENERATE_UUID_V7', [], false, fn (ctx FunctionContext, _ []Value) !Value {
		// Locals, because -autofree does not free a call result that is an argument.
		random := rand.bytes(16)!
		octets := uuid_v7(ctx, random)
		text := uuid_str(octets)
		return new_varchar_value(text)
	}, uuid_text, false, false, [vsql_generate_uuid_v7], [], false})!
	conn.register_func(Func{'UUID_TO_BINARY', [varchar], false, fn (_ FunctionContext, args []Value) !Value {
		return new_binary_value(uuid_parse(args[0].string_value())!)
	}, uuid_binary, false, true, [vsql_uuid_to_binary], [], false})!
	conn.register_func(Func{'BINARY_TO_UUID', [varbinary], false, fn (_ FunctionContext, args []Value) !Value {
		octets := args[0].string_value().bytes()
		if octets.len != 16 {
			return sqlstate_22018()
		}

		text := uuid_str(octets)
		return new_varchar_value(text)
	}, uuid_text, false, true, [vsql_binary_to_uuid], [], false})!
}

// uuid_octets sets the version (the high 4 bits of octet 6) and the variant
// (the high 2 bits of octet 8 are 10) of the random octets.
//
// RFC 9562, 4.1 Variant Field and 4.2 Version Field
fn uuid_octets(version u8, random []u8) []u8 {
	mut octets := random.clone()
	octets[6] = (octets[6] & 0x0f) | (version << 4)
	octets[8] = (octets[8] & 0x3f) | 0x80
	return octets
}

// uuid_v7 starts with the Unix time in milliseconds (48 bits). Then it has the
// version and 12 bits of the fraction of the millisecond. The remaining bits
// are random.
//
// The time of each UUID that a connection makes is at least one more (1/4096
// of a millisecond) than the time of the UUID before it. Thus, the UUIDs are
// in the order that the connection made them, also when the clock is not
// accurate or goes back.
//
// RFC 9562, 5.7 UUID Version 7 and 6.2 Monotonicity and Counters, Method 3
fn uuid_v7(ctx FunctionContext, random []u8) []u8 {
	nanos := u64(time.now().unix_nano())
	now := (nanos / 1_000_000) << 12 | (nanos % 1_000_000) * 4096 / 1_000_000
	mut conn := unsafe { ctx.conn }
	timestamp := if now > conn.uuid_v7_timestamp { now } else { conn.uuid_v7_timestamp + 1 }
	conn.uuid_v7_timestamp = timestamp

	mut octets := uuid_octets(7, random)
	millis := timestamp >> 12
	for i in 0 .. 6 {
		octets[i] = u8(millis >> (40 - 8 * i))
	}
	octets[6] = 0x70 | u8(timestamp >> 8 & 0x0f)
	octets[7] = u8(timestamp)
	return octets
}

// uuid_str is the text of a UUID: lower case hexadecimal digits with dashes.
//
// RFC 9562, 4 UUID Format
fn uuid_str(octets []u8) string {
	digits := octets.hex()
	// Locals, because -autofree does not free a slice in an interpolation.
	a := digits[..8]
	b := digits[8..12]
	c := digits[12..16]
	d := digits[16..20]
	e := digits[20..]
	text := '${a}-${b}-${c}-${d}-${e}'
	return text
}

// uuid_parse is the octets of the text of a UUID, with the digits in upper or
// lower case. Anything else is a 22018 error.
fn uuid_parse(text string) ![]u8 {
	if text.len != 36 || text[8] != `-` || text[13] != `-` || text[18] != `-`
		|| text[23] != `-` {
		return sqlstate_22018()
	}

	// Locals, because -autofree does not free a slice in an expression, or a
	// receiver.
	digits := text.replace('-', '')
	if digits.len != 32 {
		return sqlstate_22018()
	}
	octets := unhex_digits(digits)!
	return octets.bytes()
}

// uuid_arg_names are the names of the parameters of the functions in this
// file (see builtin_arg_names).
const uuid_arg_names = {
	'BINARY_TO_UUID': ['OCTETS']
	'UUID_TO_BINARY': ['STRING']
}
