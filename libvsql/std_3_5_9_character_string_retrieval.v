module libvsql

// ISO/IEC 9075-3:2003, 5.9, Character string retrieval
//
// This file contains retrieve_string, which copies a character string value
// into a host variable.

// retrieve_string copies value into target (which has space for target_length
// octets), and sets returned_length to the length of value. If nts (the NULL
// TERMINATION of the SQL-environment) is true, it adds a null character at the
// end. If the value is truncated, it adds the warning 01004 (string data,
// right truncation).
fn retrieve_string(mut diag Diagnostics, nts bool, target &char, value string, target_length i64, returned_length voidptr, returned_length_size int) ! {
	// ISO/IEC 9075-3:2003, 5.9, Character string retrieval, General Rules,
	// 2: the target length must be more than zero.
	//
	// When null termination is False, a zero buffer size is the same as a null
	// pointer (ISO/IEC 9075-3:2003, 4.4.3, Null pointers), so nothing is
	// copied.
	if target_length < 0 || (target_length == 0 && nts) {
		return cli_error('HY090', 'invalid string length or buffer length')
	}

	// ISO/IEC 9075-3:2003, 5.9, Character string retrieval, General Rules,
	// 3 and 4: the returned length (if it is not a null pointer) is the
	// length of the value in octets.
	set_length(returned_length, returned_length_size, value.len)

	// ISO/IEC 9075-3:2003, 5.9, Character string retrieval, General Rules,
	// 5: copy the value. If it is too long, truncate it and add a warning.
	// When null termination is True, the null character must also fit.
	if !copy_c_string(target, value, target_length, nts) {
		diag.warning('01004', 'string data, right truncation')
	}
}

// copy_c_string copies as much of value as fits into target. When nts is true,
// it also adds a null character at the end. It returns false if it truncated
// the value.
fn copy_c_string(target &char, value string, target_length i64, nts bool) bool {
	room := if nts { target_length - 1 } else { target_length }
	n := if value.len <= room { value.len } else { int(room) }
	unsafe {
		vmemcpy(target, value.str, n)
		if nts {
			target[n] = 0
		}
	}

	return n == value.len
}

// set_length sets a SMALLINT (size 2) or INTEGER output length, if ptr is not
// a null pointer.
fn set_length(ptr voidptr, size int, len int) {
	if ptr == unsafe { nil } {
		return
	}

	unsafe {
		if size == 2 {
			*&i16(ptr) = i16(len)
		} else {
			*&SQLInteger(ptr) = SQLInteger(len)
		}
	}
}
