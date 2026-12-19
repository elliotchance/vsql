module vsql

// The IP address functions (V417-01 to V417-05) convert an IPv4 or IPv6
// address between its text and a binary string. Also, they test if an address
// is in a CIDR range. The SQL standard does not have an IP address type. Thus, an
// address is a BINARY VARYING of 4 octets (IPv4) or 16 octets (IPv6).
//
// The text of an address is as follows:
//
// - IPv4 is 4 decimal octets with dots between them. An octet with a leading
//   zero (such as "010") is an error, because some parsers read it as octal.
// - IPv6 is the text of RFC 4291, 2.2. It can have "::" and an IPv4 address at
//   the end. A zone ID (such as "%eth0") is an error.
// - BINARY_TO_IP writes the canonical text of RFC 5952. An IPv4-mapped
//   address (::ffff:0:0/96) has an IPv4 address at the end.
//
// An IPv4-mapped address stays an IPv6 address of 16 octets. Thus, it is not
// in an IPv4 range.

fn register_ip_funcs(mut conn Connection) ! {
	varchar := Type{ typ: SQLType.is_varchar }
	varbinary := Type{ typ: SQLType.is_varbinary }
	ip_binary := Type{ typ: SQLType.is_varbinary, size: 16 }
	ip_text := Type{ typ: SQLType.is_varchar, size: 39 }
	boolean := Type{ typ: SQLType.is_boolean }

	conn.register_func(Func{'IP_TO_BINARY', [varchar], false, fn (_ FunctionContext, args []Value) !Value {
		octets := ip_parse(args[0].string_value()) or {
			drop_error(err)
			return sqlstate_22018()
		}
		return new_binary_string_value(.is_varbinary, octets.bytestr())
	}, ip_binary, false, true, [vsql_ip_to_binary], [], false})!
	conn.register_func(Func{'BINARY_TO_IP', [varbinary], false, fn (_ FunctionContext, args []Value) !Value {
		octets := ip_octets(args[0])!
		text := ip_str(octets)
		return new_varchar_value(text)
	}, ip_text, false, true, [vsql_binary_to_ip], [], false})!
	conn.register_func(Func{'IP_IN_RANGE', [varchar, varchar], false, fn (_ FunctionContext, args []Value) !Value {
		octets := ip_parse(args[0].string_value()) or {
			drop_error(err)
			return sqlstate_22018()
		}
		return new_boolean_value(ip_in_range(octets, args[1].string_value())!)
	}, boolean, false, true, [vsql_ip_in_range], [], false})!
	conn.register_func(Func{'IP_IN_RANGE', [varbinary, varchar], false, fn (_ FunctionContext, args []Value) !Value {
		octets := ip_octets(args[0])!
		cidr := args[1].string_value()
		return new_boolean_value(ip_in_range(octets, cidr)!)
	}, boolean, false, true, [vsql_ip_in_range], [], false})!
	conn.register_func(Func{'IS_IPV4', [varchar], false, fn (_ FunctionContext, args []Value) !Value {
		octets := ip_parse(args[0].string_value()) or {
			drop_error(err)
			[]u8{}
		}
		return new_boolean_value(octets.len == 4)
	}, boolean, false, true, [vsql_is_ipv4], [], false})!
	conn.register_func(Func{'IS_IPV6', [varchar], false, fn (_ FunctionContext, args []Value) !Value {
		octets := ip_parse(args[0].string_value()) or {
			drop_error(err)
			[]u8{}
		}
		return new_boolean_value(octets.len == 16)
	}, boolean, false, true, [vsql_is_ipv6], [], false})!
}

// ip_octets is the octets of a binary string that is an address. A binary
// string that is not 4 or 16 octets is a 22018 error.
fn ip_octets(value Value) ![]u8 {
	octets := value.string_value().bytes()
	if octets.len != 4 && octets.len != 16 {
		return sqlstate_22018()
	}

	return octets
}

// ip_parse is the 4 octets of an IPv4 address, or the 16 octets of an IPv6
// address. The text of an IPv6 address has a colon, and IPv4 text does not.
fn ip_parse(text string) ![]u8 {
	if text.contains(':') {
		return ip_parse_v6(text)
	}

	return ip_parse_v4(text)
}

// ip_parse_v4 is the 4 octets of the text of an IPv4 address. Each octet is
// 1 to 3 decimal digits, without a leading zero, and at most 255.
fn ip_parse_v4(text string) ![]u8 {
	parts := text.split('.')
	if parts.len != 4 {
		return error('not an IPv4 address')
	}

	mut octets := []u8{}
	for part in parts {
		if part.len == 0 || part.len > 3 || (part.len > 1 && part[0] == `0`)
			|| !part.bytes().all(it.is_digit()) || part.int() > 255 {
			return error('not an IPv4 address')
		}
		octets << u8(part.int())
	}

	return octets
}

// ip_parse_v6 is the 16 octets of the text of an IPv6 address. The text has
// these parts:
//
// - Groups of 1 to 4 hexadecimal digits, with colons between them.
// - Zero or one "::", which is one or more groups of zeros.
// - Optionally, an IPv4 address at the end, in place of the last two groups.
//
// RFC 4291, 2.2 Text Representation of Addresses
fn ip_parse_v6(text string) ![]u8 {
	halves := text.split('::')
	if halves.len > 2 {
		return error('not an IPv6 address')
	}

	head := ip_parse_v6_groups(halves[0], halves.len == 1)!
	tail := if halves.len == 2 { ip_parse_v6_groups(halves[1], true)! } else { []u8{} }
	if halves.len == 1 && head.len != 16 {
		return error('not an IPv6 address')
	}
	if halves.len == 2 && head.len + tail.len > 14 {
		return error('not an IPv6 address')
	}

	mut octets := head.clone()
	for octets.len + tail.len < 16 {
		octets << 0
	}
	octets << tail
	return octets
}

// ip_parse_v6_groups is the octets of groups of hexadecimal digits that have
// colons between them. An empty text has no groups. The last group can be an
// IPv4 address only when is_last is true.
fn ip_parse_v6_groups(text string, is_last bool) ![]u8 {
	if text == '' {
		return []u8{}
	}

	groups := text.split(':')
	mut octets := []u8{}
	for i, group in groups {
		if is_last && i == groups.len - 1 && group.contains('.') {
			octets << ip_parse_v4(group)!
			continue
		}
		if group.len == 0 || group.len > 4 || !group.bytes().all(it.is_hex_digit()) {
			return error('not an IPv6 address')
		}
		value := u16(group.parse_uint(16, 16)!)
		octets << u8(value >> 8)
		octets << u8(value)
	}

	return octets
}

// ip_str is the text of an address. The text of an IPv6 address is as
// follows:
//
// - Each group has lower case digits, without leading zeros.
// - "::" is the longest run of two or more groups of zeros. If two runs have
//   the same length, it is the first run.
// - An IPv4-mapped address has the IPv4 address at the end.
//
// RFC 5952, 4 A Recommendation for IPv6 Text Representation and 5 Text
// Representation of Special Addresses
fn ip_str(octets []u8) string {
	if octets.len == 4 {
		return octets.map(it.str()).join('.')
	}

	if octets[..10].all(it == 0) && octets[10] == 0xff && octets[11] == 0xff {
		return '::ffff:' + ip_str(octets[12..])
	}

	groups := []int{len: 8, init: int(octets[2 * index]) << 8 | int(octets[2 * index + 1])}
	mut start := -1
	mut length := 1
	mut i := 0
	for i < 8 {
		mut j := i
		for j < 8 && groups[j] == 0 {
			j++
		}
		if j - i > length {
			start = i
			length = j - i
		}
		i = if j > i { j } else { i + 1 }
	}

	hex := groups.map('${it:x}')
	if start < 0 {
		return hex.join(':')
	}

	return hex[..start].join(':') + '::' + hex[start + length..].join(':')
}

// ip_in_range is true when the first bits of an address are the same as a
// CIDR range, such as "10.0.0.0/8". The number of bits is the prefix length,
// after the "/". The other bits of the range do not have to be zero.
//
// An address of the other family (IPv4 or IPv6) is not in the range. A range
// that is not an address, a "/" and a prefix length is a 22023 error.
fn ip_in_range(octets []u8, cidr string) !bool {
	parts := cidr.split('/')
	network := if parts.len == 2 { ip_parse(parts[0]) or { []u8{} } } else { []u8{} }
	prefix := if parts.len == 2 { parts[1] } else { '' }
	if network.len == 0 || prefix.len == 0 || prefix.len > 3
		|| (prefix.len > 1 && prefix[0] == `0`) || !prefix.bytes().all(it.is_digit())
		|| prefix.int() > 8 * network.len {
		return sqlstate_22023("IP_IN_RANGE: '${cidr}' is not a CIDR range")
	}

	if octets.len != network.len {
		return false
	}

	bits := prefix.int()
	for i in 0 .. bits / 8 {
		if octets[i] != network[i] {
			return false
		}
	}
	if bits % 8 != 0 {
		mask := u8(0xff << (8 - bits % 8))
		if octets[bits / 8] & mask != network[bits / 8] & mask {
			return false
		}
	}

	return true
}

// ip_arg_names are the names of the parameters of the functions in this file
// (see builtin_arg_names).
const ip_arg_names = {
	'BINARY_TO_IP': ['OCTETS']
	'IP_IN_RANGE':  ['IP', 'CIDR']
	'IP_TO_BINARY': ['STRING']
	'IS_IPV4':      ['STRING']
	'IS_IPV6':      ['STRING']
}
