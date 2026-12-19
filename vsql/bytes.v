// bytes.v contains a byte stream that you can read from and write to.
//
// Numbers are always big-endian (the most significant byte is first), so the
// data is the same on all platforms, and the order of the bytes is also the
// sort order. The encoding.binary functions shift the bits and do not copy
// memory, so they do not depend on the byte order of the CPU.

module vsql

import encoding.binary
import math

// Bytes is a buffer. You can read from it at any position, and each write adds
// to the end of it.
//
// Bytes does not return errors, because the caller must know where the buffer
// ends. A read after the end of the buffer causes a panic.
struct Bytes {
mut:
	at   int
	data []u8
}

// new_empty_bytes creates a new buffer with no data, to read from or write
// to. The data moves to new memory when it grows. Thus, after a write, use
// the data only through the buffer. This is also true for
// new_bytes_with_capacity.
fn new_empty_bytes() Bytes {
	mut b := Bytes{}
	return b
}

// new_bytes_with_capacity creates a new buffer with no data, to write to. It
// has space for capacity bytes before it must grow. Without this space, a long
// value is copied each time that the buffer doubles in size.
fn new_bytes_with_capacity(capacity int) Bytes {
	mut b := Bytes{
		data: []u8{cap: capacity}
	}
	return b
}

// new_bytes creates a buffer from data, to read from or write to. It uses a
// copy of the data, so you can safely change the buffer.
fn new_bytes(data []u8) Bytes {
	return Bytes{
		data: data.clone()
	}
}

// set_pos moves the position for future reads.
fn (mut b Bytes) set_pos(pos int) {
	b.at = pos
}

// bytes returns the entire buffer. It does not move the current position.
//
// With -autofree, it returns a copy. V thinks that the result of a call is a
// new value, and frees the buffer of a local Bytes when the function ends,
// also when the function returns its bytes().
fn (b Bytes) bytes() []u8 {
	// A clone, not own_array. -autofree thinks that a generic function can
	// return its argument, so the caller would not free the result.
	$if autofree {
		return b.data.clone()
	}
	return b.data
}

// has_more is true if the position is before the end of the buffer.
fn (b Bytes) has_more() bool {
	return b.at < b.data.len
}

fn (mut b Bytes) write_u8(d u8) {
	b.data << d
	b.at++
}

fn (mut b Bytes) read_u8() u8 {
	b.at++
	return b.data[b.at - 1]
}

fn (mut b Bytes) write_bool(d bool) {
	b.write_u8(if d { u8(1) } else { 0 })
}

fn (mut b Bytes) read_bool() bool {
	return b.read_u8() != 0
}

// write_u8s writes bytes as they are. Use it only for binary data, not for
// numbers.
fn (mut b Bytes) write_u8s(data []u8) {
	b.data << data
	b.at += data.len
}

// read_u8s is the opposite of write_u8s.
fn (mut b Bytes) read_u8s(len int) []u8 {
	data := b.data[b.at..b.at + len].clone()
	b.at += len

	return data
}

fn (mut b Bytes) write_i16(data i16) {
	b.write_u16(u16(data))
}

fn (mut b Bytes) read_i16() i16 {
	return i16(b.read_u16())
}

fn (mut b Bytes) write_u16(data u16) {
	b.write_big_endian(u64(data), 2)
}

// write_big_endian writes the low size bytes of data, with the most
// significant byte first. It does not make an array of the bytes. It is used
// instead of encoding.binary, because the functions of encoding.binary return
// an array. -autofree does not free that array when it goes directly to a
// different function (https://github.com/vlang/v/issues/32980).
fn (mut b Bytes) write_big_endian(data u64, size int) {
	for i := size - 1; i >= 0; i-- {
		b.data << u8(data >> (8 * i))
	}
	b.at += size
}

// write_zeros writes n zero bytes.
fn (mut b Bytes) write_zeros(n int) {
	for _ in 0 .. n {
		b.data << 0
	}
	b.at += n
}

fn (mut b Bytes) read_u16() u16 {
	data := binary.big_endian_u16_at(b.data, b.at)
	b.at += 2

	return data
}

fn (mut b Bytes) write_i32(data int) {
	b.write_big_endian(u64(u32(i32(data))), 4)
}

fn (mut b Bytes) read_i32() int {
	data := int(i32(binary.big_endian_u32_at(b.data, b.at)))
	b.at += 4

	return data
}

fn (mut b Bytes) write_i64(data i64) {
	b.write_u64(u64(data))
}

fn (mut b Bytes) read_i64() i64 {
	return i64(b.read_u64())
}

fn (mut b Bytes) write_u64(data u64) {
	b.write_big_endian(data, 8)
}

fn (mut b Bytes) read_u64() u64 {
	data := binary.big_endian_u64_at(b.data, b.at)
	b.at += 8

	return data
}

fn (mut b Bytes) write_f32(data f32) {
	b.write_big_endian(u64(math.f32_bits(data)), 4)
}

fn (mut b Bytes) read_f32() f32 {
	data := math.f32_from_bits(binary.big_endian_u32_at(b.data, b.at))
	b.at += 4

	return data
}

fn (mut b Bytes) write_f64(data f64) {
	b.write_u64(math.f64_bits(data))
}

fn (mut b Bytes) read_f64() f64 {
	return math.f64_from_bits(b.read_u64())
}

// write_string4 writes the length of s as 4 bytes (an i32), then the bytes of
// s. Thus s can be up to 2 GB.
fn (mut b Bytes) write_string4(s string) {
	b.write_i32(s.len)
	unsafe { b.data.push_many(s.str, s.len) }
	b.at += s.len
}

// read_string4 is the opposite of write_string4.
fn (mut b Bytes) read_string4() string {
	len := b.read_i32()
	b.at += len

	// bytestr copies the bytes, so read_u8s does not have to copy them.
	return b.data[b.at - len..b.at].bytestr()
}
