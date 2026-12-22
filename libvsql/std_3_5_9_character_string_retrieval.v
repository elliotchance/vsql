module main

import vsql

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
	if !vsql.c_retrieve_string(nts, target, value, target_length, returned_length, returned_length_size)! {
		diag.warning('01004', 'string data, right truncation')
	}
}
