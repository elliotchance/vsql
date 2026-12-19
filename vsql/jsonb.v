// jsonb.v contains the binary encoding of a JSON value. vsql keeps a JSON value
// in this encoding in memory (as the string_value of a Value) and in a row.
// See "JSON Values" in docs/file-format.rst for the layout.

module vsql

import encoding.binary
import math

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

// jsonb_datetime is an SQL/JSON datetime, such as the result of the item
// method datetime(). There is no datetime in JSON text, but a JSON value can
// have one. It is followed by:
//
// - The type of the datetime, as one octet (see jsonb_datetime_types).
// - The precision of the datetime, as one octet.
// - The bytes of its Time (see Time.bytes): 8 octets, and then 2 octets of the
//   time zone if the type is WITH TIME ZONE.
//
// The first JSON value with a datetime that vsql writes to a row increases the
// Read Version and the Write Version (see json_datetime_file_format_version).
const jsonb_datetime = u8(38)

// jsonb_datetime_types is the type of a datetime node for each value of the
// octet after the tag. These values are in the file, so they never change.
const jsonb_datetime_types = [SQLType.is_date, .is_time_without_time_zone, .is_time_with_time_zone,
	.is_timestamp_without_time_zone, .is_timestamp_with_time_zone]

// new_json_value is a JSON value with the encoding s (see jsonb.v).
fn new_json_value(s string) Value {
	return Value{
		typ: Type{.is_json, 0, 0, false, false}
		v:   InternalValue{
			string_value: own_string(s)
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

	// Indexes, because -autofree copies each value of a for loop, and does
	// not free the copy.
	mut size := 4 + 4 * elements.len
	for i in 0 .. elements.len {
		size += elements[i].len
	}

	mut node := []u8{cap: 5 + size}
	node << jsonb_array
	jsonb_put_u32(mut node, size)
	jsonb_put_u32(mut node, elements.len)
	mut offset := 0
	for i in 0 .. elements.len {
		jsonb_put_u32(mut node, offset)
		offset += elements[i].len
	}
	for i in 0 .. elements.len {
		unsafe { node.push_many(elements[i].data, elements[i].len) }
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

	// Indexes and push_many, because -autofree copies each value of a for
	// loop, and does not free the copy or a call result that is pushed.
	mut size := 4 + 4 * members.len
	mut offsets := []int{cap: members.len}
	mut offset := 0
	for i in 0 .. members.len {
		offsets << offset
		offset += 4 + members[i].key.len + members[i].value.len
	}
	size += offset

	order := jsonb_member_order(members)
	mut node := []u8{cap: 5 + size}
	node << jsonb_object
	jsonb_put_u32(mut node, size)
	jsonb_put_u32(mut node, members.len)
	for i in 0 .. order.len {
		jsonb_put_u32(mut node, offsets[order[i]])
	}
	for i in 0 .. members.len {
		jsonb_put_u32(mut node, members[i].key.len)
		unsafe {
			node.push_many(members[i].key.str, members[i].key.len)
			node.push_many(members[i].value.data, members[i].value.len)
		}
	}

	return node
}

// jsonb_member_order is the positions of the members in the order of their
// keys. The members with the same key stay in the order of the text. It is a
// merge sort, and not sort_with_compare, because -autofree never frees a
// closure.
fn jsonb_member_order(members []JsonbMember) []int {
	mut order := []int{len: members.len, init: index}
	mut sorted := []int{len: members.len}
	mut width := 1
	for width < members.len {
		mut low := 0
		for low < members.len {
			middle := math.min(low + width, members.len)
			high := math.min(low + 2 * width, members.len)
			mut i := low
			mut j := middle
			for k in low .. high {
				if i < middle && (j >= high || members[order[i]].key <= members[order[j]].key) {
					sorted[k] = order[i]
					i++
				} else {
					sorted[k] = order[j]
					j++
				}
			}
			low = high
		}
		for k in 0 .. members.len {
			order[k] = sorted[k]
		}
		width *= 2
	}

	return order
}

// jsonb_number_node is the node of the number with the characters s, which are
// the characters of a <signed numeric literal>. is_integer is true if s has no
// point and no exponent, and is_approximate is true if s has an exponent.
fn jsonb_number_node(s string, is_integer bool, is_approximate bool) ![]u8 {
	if is_approximate {
		// A number that is too large for a DOUBLE PRECISION is a 22003 error
		// (numeric value out of range), as for a literal.
		value := approximate_numeric_literal_value(s)!
		mut node := []u8{cap: 9}
		node << jsonb_approximate
		jsonb_put_u64(mut node, math.f64_bits(value.f64_value()))
		return node
	}

	// i64() does not return an error for a number that is out of range, so the
	// number must be the same as its digits. "-0" is not, so it keeps its sign
	// as an exact number.
	if is_integer {
		n := s.i64()
		if n >= 0 && n <= 9 && s.len == 1 {
			return [jsonb_small_integer + u8(n)]
		}
		if n.str() == s {
			mut node := []u8{cap: 9}
			node << jsonb_integer
			jsonb_put_u64(mut node, u64(n))
			return node
		}
	}

	// A number is the value of a literal, so it must fit in an exact numeric
	// type, as for a literal (see numeric_literal). A JSON number is a value,
	// not SQL, so the error is 22003 (numeric value out of range), not a
	// syntax error.
	if exact_literal_digits(s) > max_numeric_precision {
		return sqlstate_22003()
	}

	return jsonb_string_node(jsonb_exact, s)
}

// jsonb_root is the node of the encoding s of a JSON value.
fn jsonb_root(s string) []u8 {
	data := s.bytes()
	if data[0] == json_format_jsonb_v1 {
		return data[1..]
	}

	return data
}

// jsonb_node_size is the number of octets of the node at position at of data.
fn jsonb_node_size(data []u8, at int) int {
	return match data[at] {
		jsonb_integer, jsonb_approximate { 9 }
		jsonb_exact, jsonb_string, jsonb_array, jsonb_object { 5 + jsonb_u32(data, at + 1) }
		jsonb_datetime { 3 + jsonb_datetime_type(data[at..]).time_bytes_len() }
		else { 1 }
	}
}

// jsonb_is_array is true if the node is an array.
fn jsonb_is_array(node []u8) bool {
	return node[0] in [jsonb_empty_array, jsonb_array]
}

// jsonb_is_number is true if the node is a number.
fn jsonb_is_number(node []u8) bool {
	return (node[0] >= jsonb_small_integer && node[0] <= jsonb_small_integer + 9)
		|| node[0] in [jsonb_integer, jsonb_exact, jsonb_approximate]
}

// jsonb_elements is the elements of the array node, in order. Each element is
// a part of the node, not a copy.
fn jsonb_elements(node []u8) [][]u8 {
	if node[0] == jsonb_empty_array {
		return []
	}

	count := jsonb_u32(node, 5)
	start := 9 + 4 * count
	mut elements := [][]u8{cap: count}
	for i in 0 .. count {
		at := start + jsonb_u32(node, 9 + 4 * i)
		elements << node[at..at + jsonb_node_size(node, at)]
	}

	return elements
}

// jsonb_element_offsets is the position in the array node of each element, in
// order (see jsonb_elements).
fn jsonb_element_offsets(node []u8) []int {
	if node[0] == jsonb_empty_array {
		return []
	}

	count := jsonb_u32(node, 5)
	start := 9 + 4 * count
	mut offsets := []int{cap: count}
	for i in 0 .. count {
		offsets << start + jsonb_u32(node, 9 + 4 * i)
	}

	return offsets
}

// jsonb_text_member_offsets is the position in the object node of the value of
// each member, in the order of the text (see jsonb_text_members).
fn jsonb_text_member_offsets(node []u8) []int {
	if node[0] == jsonb_empty_object {
		return []
	}

	count := jsonb_u32(node, 5)
	mut at := 9 + 4 * count
	mut offsets := []int{cap: count}
	for _ in 0 .. count {
		value := at + 4 + jsonb_u32(node, at)
		offsets << value
		at = value + jsonb_node_size(node, value)
	}

	return offsets
}

// jsonb_is_object is true if the node is an object.
fn jsonb_is_object(node []u8) bool {
	return node[0] in [jsonb_empty_object, jsonb_object]
}

// jsonb_text_members is each member of the object node, in the order of the
// text (see jsonb_members for the members sorted by key). Each value is a part
// of the node, not a copy.
fn jsonb_text_members(node []u8) []JsonbMember {
	if node[0] == jsonb_empty_object {
		return []
	}

	count := jsonb_u32(node, 5)
	mut at := 9 + 4 * count
	mut members := []JsonbMember{cap: count}
	for _ in 0 .. count {
		key := jsonb_key(node, at)
		value := at + 4 + key.len
		at = value + jsonb_node_size(node, value)
		members << JsonbMember{key, node[value..at]}
	}

	return members
}

// jsonb_datetime_node is the node of the SQL/JSON datetime with the value of
// v, which is a DATE, TIME or TIMESTAMP that is not NULL.
fn jsonb_datetime_node(v Value) []u8 {
	mut node := [jsonb_datetime, u8(jsonb_datetime_types.index(v.typ.typ)), u8(v.typ.size)]
	node << v.time_value().bytes()

	return node
}

// jsonb_datetime_type is the type of the datetime node.
fn jsonb_datetime_type(node []u8) Type {
	return Type{
		typ:  jsonb_datetime_types[node[1]]
		size: node[2]
	}
}

// jsonb_has_datetime is true if the node is a datetime, or has a datetime in an
// element or in the value of a member.
fn jsonb_has_datetime(node []u8) bool {
	if node[0] == jsonb_datetime {
		return true
	}
	if node[0] !in [jsonb_array, jsonb_object] {
		return false
	}

	array := node[0] == jsonb_array
	values := if array { jsonb_elements(node) } else { jsonb_members(node).map(it.value) }
	return values.any(jsonb_has_datetime(it))
}

// jsonb_member is the value of the member of the object node with the key. If
// more than one member has the key, it is the last one, as in JavaScript.
// A node that is not an object, or has no member with the key, has none.
fn jsonb_member(node []u8, key string) ?[]u8 {
	at := jsonb_member_at(node, key)?
	return node[at..at + jsonb_node_size(node, at)]
}

// jsonb_member_at is the position in the object node of the value of the last
// member with key (see jsonb_member).
fn jsonb_member_at(node []u8, key string) ?int {
	if node[0] != jsonb_object {
		return none
	}

	// The offsets are sorted by key, then by the order of the text. Thus the
	// last member with the key is before the first offset with a greater key.
	count := jsonb_u32(node, 5)
	start := 9 + 4 * count
	mut low := 0
	mut high := count
	for low < high {
		middle := (low + high) / 2
		at := start + jsonb_u32(node, 9 + 4 * middle)
		if jsonb_key(node, at) <= key {
			low = middle + 1
		} else {
			high = middle
		}
	}
	if low == 0 {
		return none
	}
	at := start + jsonb_u32(node, 9 + 4 * (low - 1))
	if jsonb_key(node, at) != key {
		return none
	}

	return at + 4 + jsonb_u32(node, at)
}

// jsonb_members is the members of the object node, sorted by key (octet by
// octet). Members with the same key are in the order of the text. Each value
// is a part of the node, not a copy.
fn jsonb_members(node []u8) []JsonbMember {
	if node[0] != jsonb_object {
		return []
	}

	count := jsonb_u32(node, 5)
	start := 9 + 4 * count
	mut members := []JsonbMember{cap: count}
	for i in 0 .. count {
		at := start + jsonb_u32(node, 9 + 4 * i)
		value := at + 4 + jsonb_u32(node, at)
		members << JsonbMember{
			key:   jsonb_key(node, at)
			value: node[value..value + jsonb_node_size(node, value)]
		}
	}

	return members
}

// jsonb_key is the key of the member at position at of the object node.
fn jsonb_key(node []u8, at int) string {
	return node[at + 4..at + 4 + jsonb_u32(node, at)].bytestr()
}

// jsonb_scalar_string is the string of jsonb_scalar_value. The caller owns
// it. -autofree does not free a call result that is a receiver, so the value
// is freed here.
@[manualfree]
fn jsonb_scalar_string(node []u8) string {
	mut v := jsonb_scalar_value(node)
	s := v.string_value()
	unsafe { v.free() }
	return s
}

// jsonb_scalar_str is the str() of jsonb_scalar_value (see
// jsonb_scalar_string).
@[manualfree]
fn jsonb_scalar_str(node []u8) string {
	mut v := jsonb_scalar_value(node)
	s := v.str()
	unsafe { v.free() }
	return s
}

// jsonb_scalar_time is the time_value() of jsonb_scalar_value (see
// jsonb_scalar_string). A Time has nothing on the heap.
@[manualfree]
fn jsonb_scalar_time(node []u8) Time {
	mut v := jsonb_scalar_value(node)
	t := v.time_value()
	unsafe { v.free() }
	return t
}

// jsonb_scalar_value is the SQL value of the scalar node, which is not the
// SQL/JSON null. A number is a NUMERIC (also an integer, which is an exact
// number with a scale of 0) or a DOUBLE PRECISION. A datetime is a DATE, TIME
// or TIMESTAMP.
fn jsonb_scalar_value(node []u8) Value {
	if node[0] >= jsonb_small_integer && node[0] <= jsonb_small_integer + 9 {
		return new_numeric_value((node[0] - jsonb_small_integer).str())
	}

	return match node[0] {
		jsonb_false, jsonb_true {
			new_boolean_value(node[0] == jsonb_true)
		}
		jsonb_integer {
			new_numeric_value(i64(binary.big_endian_u64_at(node, 1)).str())
		}
		jsonb_approximate {
			new_double_precision_value(math.f64_from_bits(binary.big_endian_u64_at(node, 1)))
		}
		jsonb_exact {
			new_numeric_value(node[5..].bytestr())
		}
		jsonb_datetime {
			typ := jsonb_datetime_type(node)
			Value{
				typ: typ
				v:   InternalValue{
					time_value: box_time(new_time_from_bytes(typ, node[3..]))
				}
			}
		}
		jsonb_string {
			jsonb_string_value(node)
		}
		else {
			// An empty string.
			new_varchar_value('')
		}
	}
}

// jsonb_string_value is the VARCHAR of a string node. The text is a local,
// because -autofree does not free a temporary in a match branch.
fn jsonb_string_value(node []u8) Value {
	text := node[5..].bytestr()
	return new_varchar_value(text)
}

// jsonb_number_node_of is the node of the number v, which is a NUMERIC or a
// DOUBLE PRECISION.
fn jsonb_number_node_of(v Value) ![]u8 {
	if v.typ.typ == .is_double_precision {
		mut node := []u8{cap: 9}
		node << jsonb_approximate
		jsonb_put_u64(mut node, math.f64_bits(v.f64_value()))
		return node
	}

	return jsonb_number_node(v.numeric_value().str(), v.typ.scale == 0, false)!
}
