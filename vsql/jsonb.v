// jsonb.v contains the binary encoding of a JSON value. vsql keeps a JSON value
// in this encoding in memory (as the string_value of a Value) and in a row.
// See "JSON Values" in docs/file-format.rst for the layout.

module vsql

import encoding.binary

// The first byte of an encoded JSON value is its format. 0 to 31 are values
// that are only one byte, with no more bytes:
//
// - 0 to 5 are null, false, true, "", [] and {}.
// - 6 to 15 are the integers 0 to 9 (see jsonb_small_integer).
// - 16 to 31 are reserved for other common values.
//
// 32 is JSONB version 1, which is followed by one node. A later version of the
// encoding gets a new number, so that values in the old encoding can still be
// read.
const json_format_jsonb_v1 = u8(32)

// The tag of a node in JSONB version 1 is its first byte. Tags 0 to 31 are the
// values of one byte, which are also formats (see json_format_jsonb_v1). The
// tags of the nodes that have more bytes start at 32.
const jsonb_null = u8(0)
const jsonb_false = u8(1)
const jsonb_true = u8(2)
const jsonb_empty_string = u8(3)
const jsonb_empty_array = u8(4)
const jsonb_empty_object = u8(5)

// jsonb_small_integer is the tag of the integer 0. The integers 1 to 9 have
// the tags after it, to a maximum of jsonb_small_integer + 9.
const jsonb_small_integer = u8(6)

// jsonb_integer is an exact number without a fraction, that fits in a BIGINT
// and is not 0 to 9. It is followed by an i64.
const jsonb_integer = u8(32)

// jsonb_exact is an exact number that is not a jsonb_integer, such as 1.50.
// It is followed by a u32 length and the characters of the number, so that it
// keeps all of its digits and its scale.
const jsonb_exact = u8(33)

// jsonb_approximate is a number with an exponent, such as 1e2. It is followed
// by an f64.
const jsonb_approximate = u8(34)

// jsonb_string is a string that is not empty. It is followed by a u32 length
// and the octets of the string in UTF-8.
const jsonb_string = u8(35)

// jsonb_array is an array that is not empty. It is followed by:
//
// - A u32 size, which is the number of octets after the size.
// - A u32 count of elements.
// - A u32 offset for each element, from the start of the elements.
// - The elements, each a node.
const jsonb_array = u8(36)

// jsonb_object is an object that is not empty. It is followed by:
//
// - A u32 size, which is the number of octets after the size.
// - A u32 count of members.
// - A u32 offset for each member, from the start of the members. The offsets
//   are sorted by the key of their member (octet by octet), so that a key can
//   be found with a binary search. Members with the same key stay in the
//   order of the text.
// - The members, in the order of the text. Each member is a u32 length and
//   the octets of the key in UTF-8, then the value as a node.
const jsonb_object = u8(37)

// new_json_value is a JSON value with the encoding s (see jsonb.v).
fn new_json_value(s string) Value {
	return Value{
		typ: Type{.is_json, 0, 0, false, false}
		v:   InternalValue{
			string_value: s
		}
	}
}

// json_encoding is the encoding of a JSON value of the node. A node that is
// one of the formats is the encoding alone. Other nodes are in JSONB version
// 1.
fn json_encoding(node []u8) string {
	if node.len == 1 {
		return node.bytestr()
	}

	mut buf := []u8{cap: node.len + 1}
	buf << json_format_jsonb_v1
	buf << node

	return buf.bytestr()
}

// jsonb_u32 is the u32 at position at of data.
fn jsonb_u32(data []u8, at int) int {
	return int(binary.big_endian_u32_at(data, at))
}

// jsonb_put_u32 appends n to buf, as a u32.
fn jsonb_put_u32(mut buf []u8, n int) {
	buf << [u8(n >> 24), u8(n >> 16), u8(n >> 8), u8(n)]
}

// jsonb_put_u64 appends n to buf, as a u64.
fn jsonb_put_u64(mut buf []u8, n u64) {
	jsonb_put_u32(mut buf, int(n >> 32))
	jsonb_put_u32(mut buf, int(n))
}

// jsonb_string_node is the node of the string s.
fn jsonb_string_node(tag u8, s string) []u8 {
	mut node := []u8{cap: 5 + s.len}
	node << tag
	jsonb_put_u32(mut node, s.len)
	node << s.bytes()

	return node
}

// jsonb_array_node is the node of an array with the elements (each a node).
fn jsonb_array_node(elements [][]u8) []u8 {
	if elements.len == 0 {
		return [jsonb_empty_array]
	}

	mut size := 4 + 4 * elements.len
	for element in elements {
		size += element.len
	}

	mut node := []u8{cap: 5 + size}
	node << jsonb_array
	jsonb_put_u32(mut node, size)
	jsonb_put_u32(mut node, elements.len)
	mut offset := 0
	for element in elements {
		jsonb_put_u32(mut node, offset)
		offset += element.len
	}
	for element in elements {
		node << element
	}

	return node
}

// JsonbMember is a member of an object, while vsql makes its node.
struct JsonbMember {
	key   string
	value []u8
}

// jsonb_object_node is the node of an object with the members, in the order
// of the text. The order is implementation-dependent, and vsql keeps the
// members with the same key.
//
// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text, General Rules, 3.a.iii.3.A.VIII.1 and 3.a.iii.3.A.VIII.2
fn jsonb_object_node(members []JsonbMember) []u8 {
	if members.len == 0 {
		return [jsonb_empty_object]
	}

	mut size := 4 + 4 * members.len
	mut offsets := []int{cap: members.len}
	mut offset := 0
	for member in members {
		offsets << offset
		offset += 4 + member.key.len + member.value.len
	}
	size += offset

	// The order of the members with the same key does not change, because the
	// sort compares their positions when the keys are equal.
	mut order := []int{len: members.len, init: index}
	order.sort_with_compare(fn [members] (a &int, b &int) int {
		x := members[*a].key
		y := members[*b].key
		if x < y {
			return -1
		}
		if x > y {
			return 1
		}
		return *a - *b
	})

	mut node := []u8{cap: 5 + size}
	node << jsonb_object
	jsonb_put_u32(mut node, size)
	jsonb_put_u32(mut node, members.len)
	for i in order {
		jsonb_put_u32(mut node, offsets[i])
	}
	for member in members {
		jsonb_put_u32(mut node, member.key.len)
		node << member.key.bytes()
		node << member.value
	}

	return node
}
