module vsql

// <truncating whitespace> is the characters that a string can lose when vsql
// truncates it without an error or a warning. vsql also removes these
// characters from the start and the end of a string that it casts to a number.
// The standard lets each implementation decide which characters it has, but
// it must have the space. In vsql, it is only the space, so vsql never
// truncates or removes a tab or a new line.
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Syntax Rules, 4

// is_truncating_whitespace reports whether ch is <truncating whitespace>.
fn is_truncating_whitespace(ch rune) bool {
	return ch == ` `
}

// trim_truncating_whitespace removes the <truncating whitespace> at the start
// and the end of s.
fn trim_truncating_whitespace(s string) string {
	return s.trim(' ')
}
