module vsql

import strings

// ISO/IEC 9075-2:2023, 9.45
//
// This file contains the lexer of the SQL/JSON path language. Its tokens are
// the tokens of JavaScript (ECMAScript 5.1, section 7), with these changes:
//
// - There are no comments and no reserved words. A key word, such as lax or
//   last, is a name. The parser decides from its position whether it is a key
//   word.
// - "@" is also a punctuator.
// - There are no regular expression literals.
//
// vsql does not support every token of JavaScript: a name has only ASCII
// letters, digits, "_" and "$", or any character that is not ASCII. A name
// cannot have an escape. A punctuator is one of the punctuators that the
// SQL/JSON path language uses.

// JsonPathTokenKind is the kind of a token of an SQL/JSON path.
enum JsonPathTokenKind {
	end        // after the last token
	name       // a name (an IdentifierName), such as lax, a or $a
	number     // a number, such as 12 or 1.5e3
	string     // a string, such as "a b", without its quotes and escapes
	punctuator // a punctuator, such as ".", "[" or "=="
}

// JsonPathToken is a token of an SQL/JSON path. pos is the position of its
// first character in the path (counted in octets from 0).
struct JsonPathToken {
	kind JsonPathTokenKind
	text string
	pos  int
}

// JsonPathLexer reads the tokens of the SQL/JSON path text. pos is the
// position of the next octet.
struct JsonPathLexer {
	text string
mut:
	pos int
}

// json_path_error is a 42601 error (syntax error) in an SQL/JSON path, at the
// position pos (counted in octets from 0).
fn json_path_error(message string, pos int) IError {
	return sqlstate_42601('${message} at position ${pos + 1} of SQL/JSON path')
}

// tokenize_json_path is the tokens of the SQL/JSON path text. The last token is
// always an end token.
//
// ISO/IEC 9075-2:2023, 9.45, Syntax Rules, 1 and 2
fn tokenize_json_path(text string) ![]JsonPathToken {
	// A reference, because -autofree copies each token of a local lexer and
	// does not free the token that next returns
	// (https://github.com/vlang/v/issues/33830). -autofree does not free a
	// reference, so the defer frees it.
	mut lexer := &JsonPathLexer{
		text: text
	}
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe {
					lexer.text.free()
					free(lexer)
				}
			}
		}
	}
	// One return at the end, so that -autofree can free each buffer that
	// tokens outgrows.
	mut tokens := []JsonPathToken{}
	mut done := false
	for !done {
		token := lexer.next()!
		done = token.kind == .end
		tokens << token
	}
	return tokens
}

// next is the next token, after white space and line terminators.
fn (mut l JsonPathLexer) next() !JsonPathToken {
	for l.pos < l.text.len && l.text[l.pos] in [` `, `\t`, `\n`, `\r`, `\v`, `\f`] {
		l.pos++
	}
	start := l.pos
	if l.pos >= l.text.len {
		return JsonPathToken{.end, '', start}
	}

	c := l.text[l.pos]
	if is_json_path_name_start(c) {
		for l.pos < l.text.len && (is_json_path_name_start(l.text[l.pos])
			|| l.text[l.pos].is_digit()) {
			l.pos++
		}
		return JsonPathToken{.name, l.text[start..l.pos], start}
	}

	if c.is_digit() || (c == `.` && l.pos + 1 < l.text.len && l.text[l.pos + 1].is_digit()) {
		return l.number()!
	}

	if c in [`"`, `'`] {
		return JsonPathToken{.string, l.string()!, start}
	}

	if l.pos + 1 < l.text.len {
		// A local, because -autofree does not free a substring that is a
		// part of an expression.
		pair := l.text[l.pos..l.pos + 2]
		if pair in json_path_punctuators {
			l.pos += 2
			return JsonPathToken{.punctuator, pair, start}
		}
	}
	l.pos++
	return JsonPathToken{.punctuator, c.ascii_str(), start}
}

// json_path_punctuators is the punctuators that have two characters.
const json_path_punctuators = ['==', '!=', '<>', '<=', '>=', '&&', '||']

// is_json_path_name_start is true if c can be the first octet of a name. An
// octet that is not ASCII is a part of a character that is not ASCII.
fn is_json_path_name_start(c u8) bool {
	return c.is_letter() || c in [`_`, `$`] || c >= 0x80
}

// number is the number at the current position. A number with an exponent is
// approximate. A hexadecimal integer, such as 0x1F, is exact (Feature T840).
// The character after a number cannot be a digit or a letter, so 01 and 1a
// are not numbers.
//
// ISO/IEC 9075-2:2023, 9.45, General Rules, 1.a
fn (mut l JsonPathLexer) number() !JsonPathToken {
	start := l.pos
	if l.pos + 1 < l.text.len && is_json_path_hex(l.text[l.pos..l.pos + 2]) {
		l.pos += 2
		for l.pos < l.text.len && l.text[l.pos].is_hex_digit() {
			l.pos++
		}
		if l.pos == start + 2 {
			return json_path_error('expected a hexadecimal digit', l.pos)
		}
	} else if l.text[l.pos] == `0` {
		l.pos++
	} else {
		l.digits()
	}
	if l.pos < l.text.len && l.text[l.pos] == `.` && !is_json_path_hex(l.text[start..l.pos]) {
		l.pos++
		l.digits()
	}
	if l.pos < l.text.len && l.text[l.pos] in [`e`, `E`] && !is_json_path_hex(l.text[start..l.pos]) {
		l.pos++
		if l.pos < l.text.len && l.text[l.pos] in [`+`, `-`] {
			l.pos++
		}
		if !l.digits() {
			return json_path_error('expected a digit', l.pos)
		}
	}
	if l.pos < l.text.len && (is_json_path_name_start(l.text[l.pos]) || l.text[l.pos].is_digit()) {
		return json_path_error('unexpected character after a number', l.pos)
	}

	return JsonPathToken{.number, l.text[start..l.pos], start}
}

// is_json_path_hex is true if the number s is a hexadecimal integer.
fn is_json_path_hex(s string) bool {
	return s.len > 1 && s[0] == `0` && s[1] in [`x`, `X`]
}

// digits moves past any number of digits. It is false if there are none.
fn (mut l JsonPathLexer) digits() bool {
	start := l.pos
	for l.pos < l.text.len && l.text[l.pos].is_digit() {
		l.pos++
	}

	return l.pos > start
}

// string is the characters of the string at the current position, without its
// quotes and escapes. A string is in double quotes or single quotes. It can
// have the escapes of JavaScript: \b, \f, \n, \r, \t, \v, \0, \xHH and
// \uHHHH. A backslash before any other character is that character.
//
// ISO/IEC 9075-2:2023, 9.45, General Rules, 1.b
fn (mut l JsonPathLexer) string() !string {
	start := l.pos
	quote := l.text[l.pos]
	l.pos++
	mut sb := strings.new_builder(16)
	for l.pos < l.text.len {
		c := l.text[l.pos]
		l.pos++
		if c == quote {
			return builder_string(mut sb)
		}
		if c in [`\n`, `\r`] {
			break
		}
		if c != `\\` {
			sb.write_u8(c)
			continue
		}
		if l.pos >= l.text.len {
			break
		}

		e := l.text[l.pos]
		l.pos++
		match e {
			`b` { sb.write_u8(0x08) }
			`f` { sb.write_u8(0x0c) }
			`n` { sb.write_u8(`\n`) }
			`r` { sb.write_u8(`\r`) }
			`t` { sb.write_u8(`\t`) }
			`v` { sb.write_u8(0x0b) }
			`0` { sb.write_u8(0) }
			`x` { sb.write_rune(rune(l.hex(2)!)) }
			`u` { sb.write_rune(l.unicode_escape()!) }
			else { sb.write_u8(e) }
		}
	}

	return json_path_error('unterminated string', start)
}

// unicode_escape is the character of a \u escape, after the \u. A character
// outside of the Basic Multilingual Plane is two escapes (a surrogate pair).
fn (mut l JsonPathLexer) unicode_escape() !rune {
	start := l.pos - 2
	high := l.hex(4)!
	if high < 0xd800 || high > 0xdfff {
		return json_character(rune(high))!
	}
	if high <= 0xdbff && l.text[l.pos..].starts_with('\\u') {
		l.pos += 2
		low := l.hex(4)!
		if low >= 0xdc00 && low <= 0xdfff {
			return json_character(rune(0x10000 + ((high - 0xd800) << 10) + (low - 0xdc00)))!
		}
	}

	return json_path_error('expected a surrogate pair', start)
}

// hex is the value of the n hexadecimal digits at the current position.
fn (mut l JsonPathLexer) hex(n int) !int {
	if l.pos + n > l.text.len {
		return json_path_error('expected ${n} hexadecimal digits', l.pos)
	}

	digits := l.text[l.pos..l.pos + n]
	if !digits.bytes().all(it.is_hex_digit()) {
		return json_path_error('expected ${n} hexadecimal digits', l.pos)
	}
	l.pos += n

	return int(digits.parse_int(16, 32) or { 0 })
}
