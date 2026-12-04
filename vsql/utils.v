// utils.v contains general functions that are not part of a different
// file.

module vsql

// pluralize returns word with an "s" on the end, unless n is 1, such as
// ``pluralize(2, 'row')`` for ``rows``.
pub fn pluralize(n int, word string) string {
	if n == 1 {
		return word
	}

	return '${word}s'
}

// compare_bytes returns a negative number, zero or a positive number when a is
// less than, equal to or greater than b. Only the sign is meaningful.
fn compare_bytes(a []u8, b []u8) int {
	// Compare the bytes up to the length of the shorter value.
	min := if a.len < b.len { a.len } else { b.len }

	if min > 0 {
		cmp := unsafe { int(C.memcmp(a.data, b.data, u32(min))) }
		if cmp != 0 {
			return cmp
		}
	}

	// The bytes are equal. If the lengths are also equal, the values are equal.
	if a.len == b.len {
		return 0
	}

	// If one value starts with all of the other value, the longer value is
	// greater.
	return a.len - b.len
}

fn left_pad(s string, c string, len int) string {
	mut new_s := s
	for new_s.len < len {
		new_s = c + new_s
	}

	return new_s
}

fn append_list[T](list []T, element T) []T {
	mut new_list := list.clone()
	new_list << element
	return new_list
}

fn concat_lists[T](a []T, b []T) []T {
	mut new_list := a.clone()
	new_list << b
	return new_list
}

fn prepend_list[T](element T, list []T) []T {
	mut new_list := [element]
	new_list << list
	return new_list
}

fn push_list[T](element T, list []T) []T {
	mut new_list := [element]
	for e in list {
		new_list << e
	}

	return new_list
}

// free_when_grown lets a (with -autofree) free its old memory each time it
// grows. This is a workaround for https://github.com/vlang/v/issues/32977:
// without a GC, an array that grows leaks each buffer that it outgrows. Use it
// only for an array that is never sliced while it grows, because a slice then
// points to freed memory.
@[inline]
fn free_when_grown[T](mut a []T) {
	$if autofree {
		unsafe {
			a.flags |= .noslices
		}
	}
}
