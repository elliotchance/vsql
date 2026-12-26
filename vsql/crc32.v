module vsql

// crc32_tables are the tables of crc32_update, which reads 8 bytes at a time
// ("slicing-by-8"). There are 8 tables of 256 values. Table k is for a byte
// that has k more bytes after it, in the 8 bytes. Thus table 0 is the usual
// table of the IEEE polynomial, and it is also the table for one byte.
const crc32_tables = new_crc32_tables()

fn new_crc32_tables() []u32 {
	mut t := []u32{len: 8 * 256}
	for i in 0 .. 256 {
		mut c := u32(i)
		for _ in 0 .. 8 {
			c = if c & 1 == 1 { (c >> 1) ^ u32(0xedb88320) } else { c >> 1 }
		}
		t[i] = c
	}
	for k in 1 .. 8 {
		for i in 0 .. 256 {
			previous := t[(k - 1) * 256 + i]
			t[k * 256 + i] = (previous >> 8) ^ t[int(previous & 0xff)]
		}
	}

	return t
}

// crc32_update returns the CRC-32 (IEEE) of data. crc is the CRC-32 of the
// data before it, or 0 if there is no data before it. The result is equal to
// hash.crc32. But crc32_update reads 8 bytes at a time instead of one, because
// vsql calculates a checksum for each page that it writes (see wal_checksum).
@[direct_array_access]
fn crc32_update(crc u32, data []u8) u32 {
	mut c := ~crc
	mut i := 0
	for i + 8 <= data.len {
		lo := c ^ (u32(data[i]) | (u32(data[i + 1]) << 8) | (u32(data[i + 2]) << 16) | (u32(data[i + 3]) << 24))
		hi := u32(data[i + 4]) | (u32(data[i + 5]) << 8) | (u32(data[i + 6]) << 16) | (u32(data[i + 7]) << 24)
		c = crc32_tables[7 * 256 + int(lo & 0xff)] ^ crc32_tables[6 * 256 + int((lo >> 8) & 0xff)] ^ crc32_tables[5 * 256 +
			int((lo >> 16) & 0xff)] ^ crc32_tables[4 * 256 + int(lo >> 24)] ^ crc32_tables[3 * 256 + int(hi & 0xff)] ^ crc32_tables[2 * 256 + int((hi >> 8) & 0xff)] ^ crc32_tables[256 + int((hi >> 16) & 0xff)] ^ crc32_tables[int(hi >> 24)]
		i += 8
	}
	for i < data.len {
		c = crc32_tables[int(u8(c) ^ data[i])] ^ (c >> 8)
		i++
	}

	return ~c
}

// crc32_update_range is crc32_update of the bytes of data from start to end
// (not included). It does not make a slice, because a slice stops -autofree
// from freeing the old memory of data when it grows.
@[direct_array_access]
fn crc32_update_range(crc u32, data []u8, start int, end int) u32 {
	mut c := ~crc
	mut i := start
	for i + 8 <= end {
		lo := c ^ (u32(data[i]) | (u32(data[i + 1]) << 8) | (u32(data[i + 2]) << 16) | (u32(data[i + 3]) << 24))
		hi := u32(data[i + 4]) | (u32(data[i + 5]) << 8) | (u32(data[i + 6]) << 16) | (u32(data[i + 7]) << 24)
		c = crc32_tables[7 * 256 + int(lo & 0xff)] ^ crc32_tables[6 * 256 + int((lo >> 8) & 0xff)] ^ crc32_tables[5 * 256 +
			int((lo >> 16) & 0xff)] ^ crc32_tables[4 * 256 + int(lo >> 24)] ^ crc32_tables[3 * 256 + int(hi & 0xff)] ^ crc32_tables[2 * 256 + int((hi >> 8) & 0xff)] ^ crc32_tables[256 + int((hi >> 16) & 0xff)] ^ crc32_tables[int(hi >> 24)]
		i += 8
	}
	for i < end {
		c = crc32_tables[int(u8(c) ^ data[i])] ^ (c >> 8)
		i++
	}

	return ~c
}
