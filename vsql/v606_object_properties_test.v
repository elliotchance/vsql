module vsql

// No property is a character string yet, and only a newer version of vsql
// writes a tag that this version does not know. Thus, the SQL tests cannot
// reach them.
fn test_object_property_value() {
	bytes := object_property_bytes(new_varchar_value('caf\u00e9'))
	assert bytes == [u8(1), `c`, `a`, `f`, 0xc3, 0xa9]
	value := object_property_value(bytes) or { panic('no value') }
	assert value.typ.typ == .is_varchar
	assert value.string_value() == 'caf\u00e9'

	if _ := object_property_value([u8(255), 1]) {
		assert false, 'the tag 255 is not known'
	}
}

// A timestamp has the same 10 octets as in a row, after the tag.
fn test_object_property_timestamp() ! {
	timestamp := new_timestamp_value('2022-07-04 05:35:07.120056-03:30')!
	bytes := object_property_bytes(timestamp)
	assert bytes.len == 11
	assert bytes[0] == 2
	value := object_property_value(bytes) or { panic('no value') }
	assert value.str() == timestamp.str()
}

// The tags are in the file, so each must be different.
fn test_object_property_tags() {
	mut tags := map[u8]bool{}
	for value_type in object_property_value_types {
		assert value_type.tag !in tags
		tags[value_type.tag] = true
	}
}
