module main

import vsql

// ISO/IEC 9075-3:2003, 5.10, Binary large object string retrieval
//
// This file contains retrieve_octets, which copies a binary string value (such
// as a BINARY LARGE OBJECT) into a host variable.
//
// The same rules apply to a BINARY or BINARY VARYING value (SQL_BINARY or
// SQL_VARBINARY), which is not in SQL/CLI 2003.

// retrieve_octets copies value into target (which has space for target_length
// octets), and sets returned_length to the length of value. It does not add a
// null character at the end. If the value is truncated, it adds the warning
// 01004 (string data, right truncation).
fn retrieve_octets(mut diag Diagnostics, target &char, value string, target_length i64, returned_length voidptr) ! {
	if !vsql.c_retrieve_octets(target, value, target_length, returned_length)! {
		diag.warning('01004', 'string data, right truncation')
	}
}
