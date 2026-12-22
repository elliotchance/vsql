module libvsql

// ISO/IEC 9075-3:2003, 4.4.2, Null terminated strings
//
// The length of an input string is its length in octets, or NULL TERMINATED
// (SQL_NTS) to use the length of the C string. An output string ends with a
// null character when the NULL TERMINATION environment attribute is True (see
// retrieve_string in ISO/IEC 9075-3:2003, 5.9, Character string retrieval).

const sql_nts = -3

// input_string returns the first len octets of s, with the rules that apply
// to each routine that has an input string. A null pointer has a length of
// zero.
fn input_string(s &char, len i64) !string {
	if s == unsafe { nil } {
		return ''
	}

	if len >= 0 {
		return unsafe { tos(&u8(s), int(len)) }.clone()
	}

	if len == sql_nts {
		return unsafe { cstring_to_vstring(s) }
	}

	return cli_error('HY090', 'invalid string length or buffer length')
}
