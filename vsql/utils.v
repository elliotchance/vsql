// utils.v contains general functions that are not part of a different
// file.

module vsql

import strings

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

// prepend_list is a new list of element and then the elements of list. The new
// list has its own copies, because -autofree frees the arguments of the caller
// (the locals of the parser).
fn prepend_list[T](element T, list []T) []T {
	mut new_list := []T{cap: list.len + 1}
	new_list << own_value(element)
	for i in 0 .. list.len {
		new_list << own_value(list[i])
	}
	return new_list
}

fn push_list[T](element T, list []T) []T {
	mut new_list := [element]
	for e in list {
		new_list << e
	}

	return new_list
}

// prefixed_join is prefix + a.join(sep), without a separate string for the
// join. -autofree does not always free a local that only a result uses, and
// whether it frees it changes with the other uses of the local
// (https://github.com/vlang/v/issues/34563).
fn prefixed_join(prefix string, a []string, sep string) string {
	mut sb := strings.new_builder(prefix.len + a.len * 8)
	sb.write_string(prefix)
	for i in 0 .. a.len {
		if i > 0 {
			sb.write_string(sep)
		}
		sb.write_string(a[i])
	}
	return builder_string(mut sb)
}

// join_strings is a.join(sep), and it frees a. Use it for
// join_strings(x.map(...), sep) instead of x.map(...).join(sep). -autofree does
// not free the array of a map() when it is a receiver or an argument. Do not
// pass an array that something else owns.
fn join_strings(a []string, sep string) string {
	s := a.join(sep)
	$if autofree {
		unsafe { a.free() }
	}
	return s
}

// has_null is true when a value is NULL. It is a loop, because -autofree does
// not free an array that any() makes.
fn has_null(values []Value) bool {
	for value in values {
		if value.is_null {
			return true
		}
	}
	return false
}
