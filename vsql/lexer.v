// lexer.v contains the lexer (tokenizer), which changes the text of a SQL
// statement into the tokens that the parser reads (see parser.v).

module vsql

import encoding.utf8
import math.big
import strings

// own_copy returns a deep copy of *v for -autofree. It copies a struct, sum
// type or interface (for example IError) through an array, because only an
// array has a clone() for all types. It frees the arrays, because they leak
// outside of an arena. It does not free their contents: the first array shares
// its contents with v, and the second array has the copy.
fn own_copy[T](v &T) T {
	$if T is $array {
		return v.clone()
	} $else $if T is string {
		return v.clone()
	} $else $if T is $struct || T is $sumtype || T is $interface {
		one := [*v]
		copies := one.clone()
		defer {
			unsafe {
				C.array__free(&one)
				C.array__free(&copies)
			}
		}
		return copies[0]
	}
	return *v
}

fn C.array__free(a voidptr)

// Token is a token of a statement. start and end are the byte positions of
// its first character and of the character after it, in the text that the
// lexer read. Thus, the text of the token is text[start..end] (see
// Token.identifier). Only a token whose value is not its text has str:
//
// - A number: its digits, without underscores. A hexadecimal, octal or binary
//   integer is in decimal.
// - A parameter: its name, such as "?1" (for "?" or "$1").
// - A character string literal: its characters, without the quotes and the
//   escapes, and with the parts of a compound literal joined.
// - A binary string literal: its octets.
// - A delimited identifier with a byte that is not valid UTF-8: its text, with
//   U+FFFD in place of that byte.
// - A name that syntax_error_hint puts in place of another token.
//
// Thus, a keyword, a name or an operator does not need memory of its own.
struct Token {
mut:
	token int
	start int
	end   int
	str   string
}

// identifier returns the name of a <regular identifier> or a
// <delimited identifier>, as it is in text. A delimited identifier has its
// quotes, and each quote in it is still doubled (see split_identifier_parts).
fn (t Token) identifier(text string) string {
	if t.str != '' {
		return t.str.clone()
	}

	return text[t.start..t.end]
}

// is_word reports whether the token is the regular identifier word (which must
// be upper case) in any case, such as "explain" for EXPLAIN.
fn (t Token) is_word(text string, word string) bool {
	return t.token == token_literal_identifier && t.str == ''
		&& equal_upper(text, t.start, t.end, word)
}

// string_value returns the value of a token that is not a name or a string:
//
// - The name of a keyword, in upper case (such as "SELECT").
// - The characters of an operator (such as "<>").
// - The str of a number or a parameter.
// - An empty string for a token that is made of more than one token (such as
//   IS TRUE, see tail_substitution), and for an E (see
//   tokenize_with_features).
//
// It is not for a character or binary string literal, whose value is str.
fn (t Token) string_value() string {
	return match t.token {
		token_literal_number, token_operator_question_mark {
			t.str.clone()
		}
		token_e, token_operator_period_asterisk, token_operator_left_paren_asterisk, token_is_true,
		token_is_false, token_is_unknown, token_is_not_true, token_is_not_false,
		token_is_not_unknown {
			''
		}
		token_operator_ilike {
			'ILIKE'
		}
		token_limit {
			'LIMIT'
		}
		token_operator_not_equals {
			'<>'
		}
		token_operator_bang_equals {
			'!='
		}
		token_operator_greater_equals {
			'>='
		}
		token_operator_less_equals {
			'<='
		}
		token_operator_double_pipe {
			'||'
		}
		token_operator_double_colon {
			'::'
		}
		token_operator_left_paren {
			'('
		}
		token_operator_right_paren {
			')'
		}
		token_operator_asterisk {
			'*'
		}
		token_operator_plus {
			'+'
		}
		token_operator_comma {
			','
		}
		token_operator_minus {
			'-'
		}
		token_operator_solidus {
			'/'
		}
		token_operator_semicolon {
			';'
		}
		token_operator_less_than {
			'<'
		}
		token_operator_equals {
			'='
		}
		token_operator_greater_than {
			'>'
		}
		token_operator_period {
			'.'
		}
		token_operator_colon {
			':'
		}
		token_operator_left_bracket {
			'['
		}
		token_operator_right_bracket {
			']'
		}
		else {
			token_labels[t.token]
		}
	}
}

fn tokenize(sql_stmt string) ![]Token {
	tokens, _ := tokenize_with_features(sql_stmt)!

	return tokens
}

// escape_definition_strings is text (the SQL of a definition, as it was
// written) with each character string literal that has a control character
// (such as a newline) written again as a Unicode string (see
// sql_string_literal). The rest of text does not change, also the white space
// and comments between the tokens. If text has an error, it does not change.
fn escape_definition_strings(text string) string {
	tokens := tokenize(text) or { return text }
	mut sb := strings.new_builder(text.len)
	mut i := 0
	for token in tokens {
		if token.token == token_literal_string && token.str.runes().any(is_escaped_literal_character(it)) {
			sb.write_string(text[i..token.start])
			sb.write_string(sql_string_literal(token.str))
			i = token.end
		}
	}
	if i == 0 {
		return text
	}
	sb.write_string(text[i..])

	return builder_string(mut sb)
}

// mixed_parameters_error is the error for a statement that uses "?" and "$n".
// The number of a "?" comes from its position, so a "$n" can have the same
// number.
const mixed_parameters_error = 'cannot use both ? and \$n parameters in a statement'

// max_numbered_parameter is the largest n of a "$n" (the same as PostgreSQL).
const max_numbered_parameter = 65535

// count_dynamic_parameters returns the number of parameter values that a
// statement needs. This is the number of "?", or the largest n of a "$n". A
// statement can use a "$n" more than one time, or not use it.
fn count_dynamic_parameters(tokens []Token) int {
	mut count := 0
	for token in tokens {
		if token.token == token_operator_question_mark {
			// A local, because -autofree does not free a string that is only
			// the receiver of a call.
			digits := token.str[1..]
			n := digits.int()
			if n > count {
				count = n
			}
		}
	}

	return count
}

// tokenize_with_features returns the tokens of sql_stmt, and the features
// outside of Core SQL that the tokens use (see flag), which the parser cannot
// see:
//
// - F271 for a compound character literal.
// - F393 for a Unicode character string literal.
// - F421 for a national character string literal.
// - T023 for a compound binary string literal.
// - T024 for a space in a binary string literal.
// - T351 for a bracketed comment.
// - T661 for a hexadecimal, octal or binary integer.
// - T662 for an underscore in a number.
// - V304-01 for a numbered parameter ("$1").
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Conformance Rules, 3
// ISO/IEC 9075-2:2023, 5.3, <literal>, Conformance Rules, 4, 6 and 9 to 13
//
// It reads the bytes of sql_stmt, and does not decode them into runes, because
// each character that starts or ends a token is ASCII. A non-ASCII character
// can be only in a string, a delimited identifier, a comment or white space.
// It does not read the semicolons at the start and the end of sql_stmt. Thus,
// the tokens are only from first to last, but their positions are still in
// sql_stmt.
fn tokenize_with_features(sql_stmt string) !([]Token, []string) {
	mut tokens := []Token{}
	mut features := []string{}
	s := sql_stmt
	mut first := 0
	for first < s.len && s[first] == `;` {
		first++
	}
	mut last := s.len
	for last > first && s[last - 1] == `;` {
		last--
	}
	mut i := first
	mut dynamic_parameters := 0
	mut numbered_parameters := false
	for i < last {
		// A comment is a separator, the same as a space.
		if is_comment_at(s, last, i) {
			if s[i] == `/` {
				features << 'T351'
			}
			i = skip_comment_at(s, last, i)!
			continue
		}

		// Each token that the code below finds (there can be more than one,
		// such as the 1 and the E of "1E5") gets the position from
		// first_position to i.
		start_tokens := tokens.len
		first_position := i

		// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target specification>
		//
		// Each <dynamic parameter specification> ("?") gets its name from its
		// position: "?1", "?2" and the other numbers.
		if s[i] == `?` {
			if numbered_parameters {
				return sqlstate_42601(mixed_parameters_error)
			}
			dynamic_parameters++
			tokens << Token{token_operator_question_mark, i, i + 1, '?${dynamic_parameters}'}
			i++
			continue
		}

		// A numbered parameter ("$1", "$2" and the other numbers) is the
		// PostgreSQL form of a dynamic parameter, and is not standard SQL
		// (V304-01). "$n" is the n-th parameter value ("?n"). Thus, a statement
		// can use the same "$n" more than one time for the same value.
		if s[i] == `$` && i + 1 < last && s[i + 1] >= `0` && s[i + 1] <= `9` {
			if dynamic_parameters > 0 {
				return sqlstate_42601(mixed_parameters_error)
			}
			mut end := i + 1
			for end < last && s[end] >= `0` && s[end] <= `9` {
				end++
			}
			digits := s[i + 1..end]
			n := digits.trim_left('0')
			if n == '' || n.len > 5 || n.int() > max_numbered_parameter {
				return sqlstate_42601('invalid parameter: \$${digits}')
			}
			numbered_parameters = true
			features << vsql_numbered_parameter
			tokens << Token{token_operator_question_mark, i, end, '?${n}'}
			i = end
			continue
		}

		// Numbers. A hexadecimal, octal or binary integer (T661) is a number
		// token with its decimal value. It cannot be a part of an exact
		// numeric literal with a period, or the mantissa of an approximate
		// numeric literal.
		//
		// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 32
		if radix := non_decimal_radix_at(s, last, i) {
			word, end := read_non_decimal_integer_at(s, last, i, radix)!
			if word.contains('_') {
				features << 'T662'
			}
			features << 'T661'
			i = end
			if (i < last && s[i] == `.`) || is_exponent_at(s, last, i) {
				return sqlstate_42601('a non-decimal integer cannot have a period or exponent: ${s[first_position..i + 1]}')
			}
			tokens << Token{token_literal_number, 0, 0, non_decimal_integer_value(word, radix)!}
			finish_token(mut tokens, start_tokens, first_position, i)
			continue
		}
		if s[i] >= `0` && s[i] <= `9` {
			start := i
			i = end_of_decimal_integer_at(s, last, i)
			mut word := s[start..i]
			if word.contains('_') {
				features << 'T662'
				word = word.replace('_', '')
			}
			tokens << Token{token_literal_number, 0, 0, word}

			// The SQL grammar has the E of an approximate numeric literal as a
			// separate token. But "e2" alone is a name, not two tokens. Thus,
			// the lexer makes an E token only directly after a number. The
			// literal is one token (5.2, Syntax Rules, 6), so the exponent must
			// come directly after the E, without spaces. A mantissa can also
			// end with a period, such as "1.e5".
			if is_exponent_at(s, last, i + 1) && s[i] == `.` {
				tokens << Token{token_operator_period, 0, 0, ''}
				i++
			}
			if is_exponent_at(s, last, i) {
				tokens << Token{token_e, 0, 0, ''}
				i++
			}

			finish_token(mut tokens, start_tokens, first_position, i)
			continue
		}

		// A binary string literal, like X'0A1B' (5.3). The X may be lower case,
		// but there must not be a space before the quote. Each octet is two
		// hexadecimal digits.
		if i + 1 < last && (s[i] == `X` || s[i] == `x`) && s[i + 1] == `'` {
			parts, end, literal_features := read_string_literal_parts_at(s, last, i + 1)!
			i = end
			// A compound binary literal is T023, rather than F271 like a
			// compound character literal (5.3 Syntax Rule 5).
			// A loop, because -autofree does not free the result of map
			// (https://github.com/vlang/v/issues/33831).
			for feature in literal_features {
				features << if feature == 'F271' { 'T023' } else { feature.clone() }
			}
			// Spaces between the hexits are ignored, even between the two hexits
			// of an octet, such as X'0A 1B' or X'0 A1B'.
			//
			// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 4
			// ISO/IEC 9075-2:2023, 5.3, <literal>, Conformance Rules, 10
			if parts.any(it.contains(' ')) {
				features << 'T024'
			}
			tokens << Token{token_literal_binary, 0, 0, binary_string_literal_octets(parts)!}
			finish_token(mut tokens, start_tokens, first_position, i)
			continue
		}

		// A national character string literal, such as N'abc' (5.3), which
		// needs F421. The national character set is the same as the character
		// set (UTF8), so it is the same as a character string literal.
		if i + 1 < last && (s[i] == `N` || s[i] == `n`) && s[i + 1] == `'` {
			word, end, literal_features := read_string_literal_at(s, last, i + 1)!
			i = end
			features << literal_features
			features << 'F421'
			check_noncharacters(word)!
			tokens << Token{token_literal_string, 0, 0, normalize_nfc(word)}
			// The token has a copy of word (see normalize_nfc), and -autofree
			// does not free a local of a multi-return assignment
			// (https://github.com/vlang/v/issues/34316).
			$if autofree {
				$if !vsql_arena ? {
					unsafe {
						word.free()
						C.array__free(&literal_features)
					}
				}
			}
			finish_token(mut tokens, start_tokens, first_position, i)
			continue
		}

		// A character string literal, or a Unicode string such as U&'\0041'
		// (5.3). The U can be lower case, but there must not be a space before
		// the quote (5.3, Syntax Rules, 3 and 11).
		is_unicode := i + 2 < last && (s[i] == `U` || s[i] == `u`) && s[i + 1] == `&`
			&& s[i + 2] == `'`
		if s[i] == `'` || is_unicode {
			if is_unicode {
				i += 2
			}
			mut word, end, literal_features := read_string_literal_at(s, last, i)!
			i = end
			features << literal_features
			// The strings moved, and -autofree does not free a local of a
			// multi-return assignment
			// (https://github.com/vlang/v/issues/34316).
			$if autofree {
				$if !vsql_arena ? {
					unsafe { C.array__free(&literal_features) }
				}
			}
			if is_unicode {
				features << 'F393'
				// -autofree does not free word when the error returns
				// (https://github.com/vlang/v/issues/34316).
				escape, escape_end := read_unicode_escape_specifier_at(s, last, i) or {
					$if autofree {
						$if !vsql_arena ? {
							unsafe { word.free() }
						}
					}
					return err
				}
				i = escape_end
				// -autofree does not free word when the error returns either.
				word = unescape_unicode(word, escape) or {
					$if autofree {
						$if !vsql_arena ? {
							unsafe { word.free() }
						}
					}
					return err
				}
			}
			check_noncharacters(word)!
			// The character repertoire is always UCS, so the value is normalized
			// (5.3 General Rule 2), after a compound literal is put together.
			tokens << Token{token_literal_string, 0, 0, normalize_nfc(word)}
			// The token has a copy of word (see normalize_nfc).
			$if autofree {
				$if !vsql_arena ? {
					unsafe { word.free() }
				}
			}
			finish_token(mut tokens, start_tokens, first_position, i)
			continue
		}

		// Delimited identifiers. The body must have one or more characters
		// (5.2), and each character must be a source language character (see
		// is_source_language_character). A doubled quote ("") is a quote
		// character in the name. The lexer keeps it doubled, so that
		// split_identifier_parts can find the end of each part of the chain.
		// The name is the text of the token, with its quotes (see
		// Token.identifier).
		if s[i] == `"` {
			start := i
			mut ascii := true
			i++
			for {
				if i >= last {
					return sqlstate_42601('unterminated delimited identifier: ${replace_invalid_utf8(s[start..last])}')
				}
				if s[i] == `"` {
					if i + 1 < last && s[i + 1] == `"` {
						i += 2
						continue
					}
					break
				}
				c, size := decode_rune_at(s, i)
				if !is_source_language_character(c) {
					mut sb := strings.new_builder(64)
					sb.write_string('invalid character in delimited identifier: U+')
					write_hex4(mut sb, u32(c))
					msg := sb.str()
					return sqlstate_42601(msg)
				}
				ascii = ascii && size == 1 && c < 0x80
				i += size
			}
			if i == start + 1 {
				return sqlstate_42601('a delimited identifier cannot be empty')
			}
			i++
			// A byte that is not a part of a valid UTF-8 character is U+FFFD,
			// the same as in all other parts of the statement. The body is
			// compared as a character string literal (Syntax Rules, 30), thus
			// it is normalized to NFC (5.3, General Rules, 2). If one of these
			// changes the name, the name is not the text of the token. A quote
			// does not combine with a mark, thus the quotes stay the same.
			mut name := ''
			if !ascii {
				fixed := normalize_nfc(replace_invalid_utf8(s[start..i]))
				if fixed != s[start..i] {
					name = fixed
				}
			}
			tokens << Token{token_literal_identifier, 0, 0, name}
			finish_token(mut tokens, start_tokens, first_position, i)
			continue
		}

		// Operators
		if i < last - 1 {
			multi_token := multi_operator_token(s[i], s[i + 1])
			if multi_token != 0 {
				tokens << Token{multi_token, 0, 0, ''}
				i += 2
				finish_token(mut tokens, start_tokens, first_position, i)
				continue
			}
		}

		single_token := single_operator_token(s[i])
		if single_token != 0 {
			tokens << Token{single_token, 0, 0, ''}
			i++
			finish_token(mut tokens, start_tokens, first_position, i)
			continue
		}

		// Keyword or regular identifier
		word_start := i
		for i < last && is_identifier_byte(s[i], i > word_start) {
			i++
		}

		// A character that does not start a token must be a separator.
		//
		// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Syntax Rules, 3
		if i == word_start {
			c, size := decode_rune_at(s, i)
			if !is_white_space(c) {
				return sqlstate_42601('invalid character: ${c}')
			}
			i += size
			continue
		}

		tokens << Token{word_token(s, word_start, i), 0, 0, ''}

		finish_token(mut tokens, start_tokens, first_position, i)
	}

	// vsql changes only the kind of a token. With -autofree, a new token frees
	// the value of the old token, but the new token also uses this value.
	for position in 0 .. tokens.len {
		if tokens[position].token == token_ilike && is_ilike_operator(tokens, position) {
			tokens[position].token = token_operator_ilike
		}
	}

	for pos in 0 .. tokens.len {
		if is_limit_clause(tokens, s, pos) {
			tokens[pos].token = token_limit
		}
	}

	// tokenize_with_features returns a clone, because -autofree also frees
	// tokens when the function returns them.
	return tokens.clone(), features
}

// word_token returns the token of the keyword or regular identifier
// s[start..end]. E is a token only directly after a number (see
// tokenize_with_features). In other positions, it is a regular identifier.
// LIMIT is the same (see is_limit_clause).
fn word_token(s string, start int, end int) int {
	token := keyword_token(s, start, end)
	if token != 0 && token != token_e && token != token_limit {
		return token
	}

	return token_literal_identifier
}

// decode_rune_at returns the character that starts at s[i], and its length in
// bytes. A byte that is not a part of a valid UTF-8 character is U+FFFD (one
// byte), the same as in string.runes().
@[inline]
fn decode_rune_at(s string, i int) (rune, int) {
	if s[i] < 0x80 {
		return rune(s[i]), 1
	}

	return utf8.decode_rune_at(s, i)
}

// replace_invalid_utf8 returns s, with U+FFFD in place of each byte that is
// not a part of a valid UTF-8 character. This is the same as when you decode s
// into runes.
fn replace_invalid_utf8(s string) string {
	if utf8.validate_str(s) {
		return s.clone()
	}

	// A local, because -autofree does not free a call result that is a part of
	// a chain.
	runes := s.runes()
	return runes_string(runes)
}

// equal_upper reports whether s[start..end] is word (which must be upper case)
// in any case. It does not make a copy of s[start..end].
fn equal_upper(s string, start int, end int, word string) bool {
	if end - start != word.len {
		return false
	}
	for i in 0 .. word.len {
		mut c := s[start + i]
		if c >= `a` && c <= `z` {
			c -= 32
		}
		if c != word[i] {
			return false
		}
	}

	return true
}

// is_ilike_operator reports whether the word ILIKE at tokens[i] is the operator
// and not a name. ILIKE is not a word of the standard, so older SQL can use it
// as a name, also as an alias without AS. The parser cannot choose between the
// two from one token: "x ILIKE FROM" has an alias and "x ILIKE y" does not.
// Thus, it is the operator only if it comes after the end of a value (or after
// the end of a value and NOT), and before the start of a value.
//
// The other case that looks the same is an alias with a column list, in
// "FROM t ILIKE (a, b)", which correlation_or_recognition permits.
fn is_ilike_operator(tokens []Token, i int) bool {
	if i == 0 || i + 1 == tokens.len {
		return false
	}

	reserved := reserved_word_names
	before := if tokens[i - 1].token == token_not && i > 1 { i - 2 } else { i - 1 }

	return ends_value(tokens[before], reserved) && starts_value(tokens[i + 1], reserved)
}

// ends_value reports whether a value can end with the token. All names and
// literals can, but most of the reserved words cannot, because they can come
// before a name. The non-reserved words that come before a name in the
// grammar also cannot. Thus, a column with one of those names needs quotes to
// be the left operand of ILIKE.
fn ends_value(token Token, reserved []string) bool {
	name := token_labels[token.token]
	if name.starts_with('OPERATOR_') {
		return name in ['OPERATOR_RIGHT_PAREN', 'OPERATOR_QUESTION_MARK']
	}

	if name in ['ADD', 'CONNECTION', 'CONSTRAINTS', 'SCHEMA', 'SEQUENCE'] {
		return false
	}

	return name !in reserved
		|| name in ['CURRENT_CATALOG', 'CURRENT_SCHEMA', 'END', 'FALSE', 'TRUE', 'UNKNOWN']
}

// starts_value reports whether the pattern of ILIKE can start with the token. All
// names and literals do, but only the reserved words that can be a character
// string. A pattern of any other type is an error anyway.
fn starts_value(token Token, reserved []string) bool {
	name := token_labels[token.token]
	if name.starts_with('OPERATOR_') {
		return name in ['OPERATOR_LEFT_PAREN', 'OPERATOR_QUESTION_MARK']
	}

	return name !in reserved || name in ['CASE', 'CAST', 'COALESCE', 'CURRENT_CATALOG', 'CURRENT_SCHEMA',
		'ANY_VALUE', 'BTRIM', 'GREATEST', 'LEAST', 'LOWER', 'LPAD', 'LTRIM', 'MAX', 'MIN', 'NULLIF',
		'RPAD', 'RTRIM', 'SUBSTRING', 'TRIM', 'UPPER']
}

// is_limit_clause returns true if tokens[i] is the regular identifier LIMIT,
// and it starts a limit_clause and is not a name (such as a column or an
// alias, with or without AS). The parser cannot tell the two apart, because it
// sees only the next token. All of the tokens that can come after a table can
// come after "FROM t limit". A token that starts a row count never comes after
// an identifier, so that token decides.
//
// The exception is a sign, because "limit - 1" can be an expression. But then
// the parser must expect an operand, and a limit_clause cannot be there,
// because the query is not complete. Thus, LIMIT starts a limit_clause unless
// an expression can come directly after the token before it, or that token
// is a period (for "t.limit - 1").
fn is_limit_clause(tokens []Token, text string, i int) bool {
	if !tokens[i].is_word(text, 'LIMIT') || i + 1 >= tokens.len {
		return false
	}

	next := tokens[i + 1].token
	after := if i + 2 < tokens.len { tokens[i + 2].token } else { 0 }
	if next in [token_operator_plus, token_operator_minus] {
		return i > 0 && (after == token_literal_number || after == token_operator_period)
			&& tokens[i - 1].token !in [
				token_all,
				token_and,
				token_asymmetric,
				token_between,
				token_by,
				token_case,
				token_distinct,
				token_else,
				token_for,
				token_from,
				token_having,
				token_not,
				token_on,
				token_operator_asterisk,
				token_operator_bang_equals,
				token_operator_comma,
				token_operator_equals,
				token_operator_greater_equals,
				token_operator_greater_than,
				token_operator_left_paren,
				token_operator_less_equals,
				token_operator_less_than,
				token_operator_minus,
				token_operator_not_equals,
				token_operator_period,
				token_operator_plus,
				token_operator_solidus,
				token_or,
				token_select,
				token_symmetric,
				token_then,
				token_values,
				token_when,
				token_where,
			]
	}

	// DATE, TIME and TIMESTAMP are also data types: "limit DATE" is a column.
	if next in [token_date, token_time, token_timestamp] {
		return after == token_literal_string
	}

	// A number can start with a period, but "limit.x" is a qualified name.
	if next == token_operator_period {
		return after == token_literal_number
	}

	return next in [token_literal_number, token_literal_string, token_true, token_false, token_unknown]
}

// hex_digit_value is the value (0 to 15) of a hexadecimal digit.
fn hex_digit_value(c u8) u8 {
	return match c {
		`0`...`9` { c - `0` }
		`a`...`f` { c - `a` + 10 }
		else { c - `A` + 10 }
	}
}

// binary_string_literal_octets returns the octets of the value of a
// <binary string literal>, from its <hexit>s (two for each octet). The
// standard lets each implementation decide the declared type. In vsql, it is a
// BINARY, which needs T021 (see Parser.unsigned_literal).
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 20
// ISO/IEC 9075-2:2023, 5.3, <literal>, Conformance Rules, 8
//
// Each part of a compound literal is whole octets (Syntax Rules, 5), so two
// parts cannot share an octet.
fn binary_string_literal_octets(parts []string) !string {
	for part in parts {
		hexits := part.replace(' ', '')
		// A loop, because -autofree does not free a temporary value of a
		// chain.
		mut valid := hexits.len % 2 == 0
		for j in 0 .. hexits.len {
			if !hexits[j].is_hex_digit() {
				valid = false
			}
		}
		if !valid {
			return sqlstate_42601("X'${part}' is not a valid binary string literal")
		}
	}

	joined := parts.join('')
	hexits := joined.replace(' ', '')
	mut octets := []u8{len: hexits.len / 2}
	// Each digit, because -autofree does not free a substring that is a
	// receiver. The digits are valid (see above).
	for i in 0 .. octets.len {
		octets[i] = hex_digit_value(hexits[i * 2]) * 16 + hex_digit_value(hexits[i * 2 + 1])
	}

	return octets.bytestr()
}

// read_string_literal returns the characters of the string that starts with
// the quote at cs[start], and the position after it. A doubled quote ('') is
// one quote. Strings with only separators between them are one string, if the
// separators have a new line or a comment. Thus, 'ab' is the same as:
//
//   'a'
//   'b'
//
// A string without a closing quote is a syntax error. The last value is the
// features of a string with more than one part (a compound literal), and of
// the separators between the parts. See tokenize_with_features.
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 1, 2 and 7
//
// It is for the parts of a module that vsql reads as runes (see ModuleToken).
// Thus, it is read_string_literal_at of the text from the quote.
fn read_string_literal(cs []rune, start int) !(string, int, []string) {
	text := runes_string(cs[start..])
	word, end, features := read_string_literal_at(text, text.len, 0)!

	return word, start + text[..end].runes().len, features
}

// is_comment returns true if a comment starts at cs[i]. A simple comment
// starts with two (or more) minus signs, and continues to the end of the line.
// A bracketed comment starts with "/*" and ends with the matching "*/". Thus,
// "1--1" is 1 and then a comment, and a subtraction of a negative number needs
// a separator ("1 - -1").
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, Syntax Rules, 4
fn is_comment(cs []rune, i int) bool {
	return i + 1 < cs.len && ((cs[i] == `-` && cs[i + 1] == `-`)
		|| (cs[i] == `/` && cs[i + 1] == `*`))
}

// skip_comment returns the position after the comment that starts at
// cs[start]. A simple comment ends at the new line (or the end of the SQL),
// which is not a part of the comment.
//
// A "/*" in a bracketed comment starts a nested bracketed comment (5.2, Syntax
// Rules, 11), so each one needs its own "*/".
fn skip_comment(cs []rune, start int) !int {
	mut i := start
	if cs[i] == `-` {
		for i < cs.len && cs[i] != `\n` {
			i++
		}
		return i
	}

	mut depth := 0
	for i + 1 < cs.len {
		if cs[i] == `/` && cs[i + 1] == `*` {
			depth++
			i += 2
		} else if cs[i] == `*` && cs[i + 1] == `/` {
			depth--
			i += 2
			if depth == 0 {
				return i
			}
		} else {
			i++
		}
	}

	return sqlstate_42601('unterminated comment: ${runes_string(cs[start..])}')
}

// unescape_unicode replaces each escape in a Unicode string. An escape is the
// escape character, and then one of these:
//
// - 4 hexits (such as \0041 for A).
// - A plus sign and 6 hexits (such as \+01F600).
// - The escape character (for the escape character).
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Syntax Rules, 20
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Syntax Rules, 22 to 24
fn unescape_unicode(s string, escape rune) !string {
	cs := s.runes()
	mut result := []rune{cap: cs.len}
	mut i := 0
	for i < cs.len {
		if cs[i] != escape {
			result << cs[i]
			i++
			continue
		}

		if i + 1 < cs.len && cs[i + 1] == escape {
			result << escape
			i += 2
			continue
		}

		start, digits := if i + 1 < cs.len && cs[i + 1] == `+` { i + 2, 6 } else { i + 1, 4 }
		if start + digits > cs.len || !cs[start..start + digits].all(is_hexit(it)) {
			return sqlstate_42601('invalid Unicode escape: ${runes_string(cs[i..])}')
		}

		mut code_point := u32(0)
		for c in cs[start..start + digits] {
			code_point = code_point * 16 + u32(hexit_value(c))
		}
		if code_point > 0x10FFFF || (code_point >= 0xD800 && code_point <= 0xDFFF) {
			return sqlstate_42601('invalid Unicode code point: ${runes_string(cs[i..start + digits])}')
		}

		result << rune(code_point)
		i = start + digits
	}

	return runes_string(result)
}

// The functions from here to is_exponent_at read the bytes of the statement s
// for tokenize_with_features. They read only the bytes before end, which is
// before the semicolons at the end of the statement.

// is_comment_at is is_comment for the bytes of s.
fn is_comment_at(s string, end int, i int) bool {
	return i + 1 < end && ((s[i] == `-` && s[i + 1] == `-`) || (s[i] == `/` && s[i + 1] == `*`))
}

// skip_comment_at is skip_comment for the bytes of s.
fn skip_comment_at(s string, end int, start int) !int {
	mut i := start
	if s[i] == `-` {
		for i < end && s[i] != `\n` {
			i++
		}
		return i
	}

	mut depth := 0
	for i + 1 < end {
		if s[i] == `/` && s[i + 1] == `*` {
			depth++
			i += 2
		} else if s[i] == `*` && s[i + 1] == `/` {
			depth--
			i += 2
			if depth == 0 {
				return i
			}
		} else {
			i++
		}
	}

	return sqlstate_42601('unterminated comment: ${replace_invalid_utf8(s[start..end])}')
}

// skip_separators_at returns the position after the white space and comments
// that start at s[i], which may be none of them.
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>
fn skip_separators_at(s string, end int, start int) !int {
	mut i := start
	for i < end {
		if is_comment_at(s, end, i) {
			i = skip_comment_at(s, end, i)!
			continue
		}
		c, size := decode_rune_at(s, i)
		if !is_white_space(c) {
			break
		}
		i += size
	}

	return i
}

// read_string_literal_at is read_string_literal for the bytes of s.
fn read_string_literal_at(s string, end int, start int) !(string, int, []string) {
	parts, after, features := read_string_literal_parts_at(s, end, start)!

	return parts.join(''), after, features
}

// read_string_literal_parts_at returns the parts of the string literal that
// starts with the quote at s[start] (see read_string_literal), the position
// after it, and its features. A part is the bytes between its quotes (a slice
// of s, unless it has a doubled quote). A byte that is not a part of a valid
// UTF-8 character is U+FFFD, the same as when you decode the statement into
// runes.
fn read_string_literal_parts_at(s string, end int, start int) !([]string, int, []string) {
	mut i := start + 1
	mut doubled := false
	mut ascii := true
	for {
		if i >= end {
			return sqlstate_42601('unterminated string: ${replace_invalid_utf8(s[start..end])}')
		}
		if s[i] == `'` {
			// A doubled quote ('') represents a single quote character.
			if i + 1 < end && s[i + 1] == `'` {
				doubled = true
				i += 2
				continue
			}
			break
		}
		ascii = ascii && s[i] < 0x80
		i++
	}
	mut word := s[start + 1..i]
	if doubled {
		word = word.replace("''", "'")
	}
	if !ascii {
		word = replace_invalid_utf8(word)
	}
	i++

	mut j := i
	mut has_newline := false
	mut separator_features := []string{}
	for j < end {
		if is_comment_at(s, end, j) {
			// A comment is the same as a new line (5.2, Syntax Rules, 12),
			// even if the comment is on one line.
			comment_end := skip_comment_at(s, end, j)!
			has_newline = true
			if s[j] == `/` {
				separator_features << 'T351'
			}
			j = comment_end
			continue
		}
		c, size := decode_rune_at(s, j)
		if !is_white_space(c) {
			break
		}
		has_newline = has_newline || c == `\n`
		j += size
	}
	mut parts := []string{}
	parts << word
	if has_newline && j < end && s[j] == `'` {
		next_parts, next_end, next_features := read_string_literal_parts_at(s, end, j)!
		separator_features << 'F271'
		separator_features << next_features
		parts << next_parts
		// -autofree does not free the arrays on the right of <<. The strings
		// moved, so only the buffers are freed.
		$if autofree {
			$if !vsql_arena ? {
				unsafe {
					C.array__free(&next_features)
					C.array__free(&next_parts)
				}
			}
		}
		return parts, next_end, separator_features
	}

	return parts, i, []string{}
}

// read_unicode_escape_specifier_at returns the escape character of a Unicode
// string, from the optional UESCAPE '<character>' after the string at s[i], and
// the position after it. Otherwise, the escape character is a backslash.
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Syntax Rules, 17 to 19
fn read_unicode_escape_specifier_at(s string, end int, start int) !(rune, int) {
	mut i := skip_separators_at(s, end, start)!
	if i + 7 > end || !equal_upper(s, i, i + 7, 'UESCAPE')
		|| (i + 7 < end && is_identifier_byte(s[i + 7], true)) {
		return `\\`, start
	}

	i = skip_separators_at(s, end, i + 7)!
	if i + 2 >= end || s[i] != `'` {
		return sqlstate_42601('UESCAPE must be followed by a single character in quotes')
	}
	escape, size := decode_rune_at(s, i + 1)
	if i + 1 + size >= end || s[i + 1 + size] != `'` {
		return sqlstate_42601('UESCAPE must be followed by a single character in quotes')
	}

	if is_hexit(escape) || escape in [`+`, `'`, `"`] || is_white_space(escape) {
		return sqlstate_42601("invalid Unicode escape character: '${escape}'")
	}

	return escape, i + 2 + size
}

// end_of_decimal_integer_at returns the position after the
// <unsigned decimal integer> that starts at s[start]. An underscore can be
// between two digits (T662), but not at the end or next to another
// underscore. Thus, "1_000" ends after the last 0, and "1__0" and "1_" end
// after the 1.
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 22
fn end_of_decimal_integer_at(s string, end int, start int) int {
	mut i := start
	for i < end {
		if s[i] >= `0` && s[i] <= `9` {
			i++
		} else if s[i] == `_` && i + 1 < end && s[i + 1] >= `0` && s[i + 1] <= `9` {
			i += 2
		} else {
			break
		}
	}

	return i
}

// non_decimal_radix_at returns the radix (16, 8 or 2) if an
// <unsigned hexadecimal integer>, <unsigned octal integer> or
// <unsigned binary integer> starts at s[i]. That is "0X", "0O" or "0B" (in
// upper or lower case), with a digit of the radix (or an underscore and a
// digit) directly after it. If not, it is an ordinary 0, such as "0x" (0 and
// then the name x).
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 26 and 27
fn non_decimal_radix_at(s string, end int, i int) ?u32 {
	if s[i] != `0` || i + 1 >= end {
		return none
	}
	radix := match s[i + 1] {
		`x`, `X` { u32(16) }
		`o`, `O` { u32(8) }
		`b`, `B` { u32(2) }
		else { return none }
	}
	mut first := i + 2
	if first < end && s[first] == `_` {
		first++
	}
	if first < end && is_radix_digit(s[first], radix) {
		return radix
	}

	return none
}

fn is_radix_digit(c u8, radix u32) bool {
	return match radix {
		16 { c.is_hex_digit() }
		8 { c >= `0` && c <= `7` }
		else { c == `0` || c == `1` }
	}
}

// read_non_decimal_integer_at reads the digits of an integer after its radix
// indicator (see non_decimal_radix_at), with the underscores, and returns them
// and the position after them. A digit must come after each underscore.
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Format
fn read_non_decimal_integer_at(s string, end int, start int, radix u32) !(string, int) {
	mut i := start + 2
	for i < end {
		if is_radix_digit(s[i], radix) {
			i++
		} else if s[i] == `_` && i + 1 < end && is_radix_digit(s[i + 1], radix) {
			i += 2
		} else {
			break
		}
	}

	// A digit or a letter directly after it is an error, not the start of
	// another token (such as "0b12" or "0xFG").
	if i < end && is_identifier_byte(s[i], true) && !is_exponent_at(s, end, i) {
		return sqlstate_42601('invalid ${radix_name(radix)} integer: ${s[start..i + 1]}')
	}

	// V requires each value of a multi-return to be a copy, not part of a parameter.
	return s[start + 2..i].clone(), i
}

// is_exponent_at returns true if s[i] is the E of an approximate numeric
// literal, with the exponent directly after it.
fn is_exponent_at(s string, end int, i int) bool {
	return i + 1 < end && (s[i] == `e` || s[i] == `E`)
		&& ((s[i + 1] >= `0` && s[i + 1] <= `9`) || s[i + 1] == `+` || s[i + 1] == `-`)
}

// is_identifier_byte is is_identifier_char for a byte of the statement. A byte
// of a non-ASCII character is never part of a regular identifier.
@[inline]
fn is_identifier_byte(c u8, is_not_first bool) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || c == `_`
		|| (is_not_first && c >= `0` && c <= `9`)
}

fn radix_name(radix u32) string {
	return match radix {
		16 { 'hexadecimal' }
		8 { 'octal' }
		else { 'binary' }
	}
}

// non_decimal_integer_value is the decimal digits of the value of the digits of
// a hexadecimal, octal or binary integer, without its underscores.
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 23 to 25
// ISO/IEC 9075-2:2023, 5.3, <literal>, General Rules, 4 to 6
fn non_decimal_integer_value(digits string, radix u32) !string {
	// Locals, because -autofree does not free the strings of a chain.
	cleaned := digits.replace('_', '')
	lower := cleaned.to_lower()
	value := big.integer_from_radix(lower, radix) or {
		return sqlstate_42601('invalid ${radix_name(radix)} integer: ${digits}')
	}

	return value.str()
}

fn is_hexit(c rune) bool {
	return (c >= `0` && c <= `9`) || (c >= `a` && c <= `f`) || (c >= `A` && c <= `F`)
}

fn hexit_value(c rune) int {
	return match true {
		c >= `a` { int(c - `a`) + 10 }
		c >= `A` { int(c - `A`) + 10 }
		else { int(c - `0`) }
	}
}

// is_identifier_char is true if c can be in a <regular identifier>. It is
// only ASCII, not the Unicode letters and digits (ISO/IEC 9075-2:2023, 5.2,
// <token> and <separator>, Syntax Rules, 1 and 2). This is #761.
@[inline]
fn is_identifier_char(c rune, is_not_first bool) bool {
	yes := (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || c == `_`

	if is_not_first {
		return yes || (c >= `0` && c <= `9`)
	}

	return yes
}

// finish_token sets the position of the tokens that the lexer made for the text
// from first_position to i (the tokens from start_tokens), and then replaces
// the last tokens with one token if they are one (see tail_substitution). Each
// kind of token calls it, and then continues with the next token. A "goto" to
// the end of the loop would not free the values of the kind (the drops of a
// block do not run with "goto" with -autofree).
fn finish_token(mut tokens []Token, start_tokens int, first_position int, i int) {
	for j in start_tokens .. tokens.len {
		tokens[j].start = first_position
		tokens[j].end = i
	}
	length, new_token := tail_substitution(tokens)
	if length > 0 {
		start := tokens[tokens.len - length].start
		end := tokens[tokens.len - 1].end
		// vsql makes the array shorter in place, and does not replace it
		// with a copy. With -autofree, V does not free the old array.
		tokens.trim(tokens.len - length)
		tokens << Token{new_token, start, end, ''}
	}
}

fn tail_substitution(tokens []Token) (int, int) {
	len := tokens.len

	if len > 2 && tokens[len - 2].token == token_operator_period
		&& tokens[len - 1].token == token_operator_asterisk {
		return 2, token_operator_period_asterisk
	}
	if len > 2 && tokens[len - 2].token == token_operator_left_paren
		&& tokens[len - 1].token == token_operator_asterisk {
		return 2, token_operator_left_paren_asterisk
	}
	if len > 2 && tokens[len - 2].token == token_is && tokens[len - 1].token == token_true {
		return 2, token_is_true
	}
	if len > 2 && tokens[len - 2].token == token_is && tokens[len - 1].token == token_false {
		return 2, token_is_false
	}
	if len > 2 && tokens[len - 2].token == token_is && tokens[len - 1].token == token_unknown {
		return 2, token_is_unknown
	}
	if len > 3 && tokens[len - 3].token == token_is && tokens[len - 2].token == token_not
		&& tokens[len - 1].token == token_true {
		return 3, token_is_not_true
	}
	if len > 3 && tokens[len - 3].token == token_is && tokens[len - 2].token == token_not
		&& tokens[len - 1].token == token_false {
		return 3, token_is_not_false
	}
	if len > 3 && tokens[len - 3].token == token_is && tokens[len - 2].token == token_not
		&& tokens[len - 1].token == token_unknown {
		return 3, token_is_not_unknown
	}

	return 0, 0
}

// reserved_words are the key words of the grammar that a regular identifier
// cannot be, such as SELECT and FROM, sorted by name. Non-reserved key words,
// such as NAME, are not included, because an identifier can be one.
pub fn reserved_words() []string {
	// The array has space for all of the tokens. With -autofree and without
	// the garbage collector, an array that grows leaks its old memory.
	mut words := []string{cap: token_labels.len}
	for name in token_labels {
		// Only words are tokens in the lexer (operators and literals are not).
		// E is a regular identifier, unless it is directly after a number.
		// LIMIT is a regular identifier, unless it is directly before a row
		// count.
		if name.len > 0 && name[0].is_letter() && !name.starts_with('OPERATOR_')
			&& !name.starts_with('LITERAL_') && name != 'E'
			&& name != 'LIMIT' && name !in non_reserved_word_names {
			words << name
		}
	}
	words.sort()

	return words
}

// extension_keywords are the key words of vsql extensions (sorted by name) that
// a regular identifier can still be, so they are not in reserved_words. They
// are for display, such as to highlight SQL, and must not decide if a
// name needs quotes.
pub fn extension_keywords() []string {
	return ['ANALYZE', 'COMPACT', 'IF', 'ILIKE', 'INDEX', 'INDEXES', 'LIMIT', 'OBJECTS', 'PAGES',
		'TIMEOUT', 'VACUUM', 'VIRTUAL']
}

// all_keywords returns all of the key words, sorted by name and without
// duplicates:
//
// - The reserved words (see reserved_words).
// - The non-reserved words of the SQL standard (such as NAME and SCHEMA).
// - The key words of vsql extensions (see extension_keywords).
//
// Only the reserved words need quotes to be a name. A regular identifier can
// be each of the others, so they are for display, such as to highlight SQL.
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>
pub fn all_keywords() []string {
	mut all := reserved_words()
	all << non_reserved_word_names
	all << extension_keywords()
	all.sort()
	mut words := []string{}
	for word in all {
		if words.len == 0 || words.last() != word {
			words << word
		}
	}

	return words
}

// multi_operator_token returns the token of an operator with two characters, or
// 0 if a and b are not one.
fn multi_operator_token(a u8, b u8) int {
	if a == `<` && b == `>` {
		return token_operator_not_equals
	}
	if a == `!` && b == `=` {
		return token_operator_bang_equals
	}
	if a == `>` && b == `=` {
		return token_operator_greater_equals
	}
	if a == `<` && b == `=` {
		return token_operator_less_equals
	}
	if a == `|` && b == `|` {
		return token_operator_double_pipe
	}
	if a == `:` && b == `:` {
		return token_operator_double_colon
	}

	return 0
}

// single_operator_token returns the token of an operator that is one
// character, or 0 if c is not one. It is a match and not a map, because
// tokenize_with_features calls it for the first character of each word.
fn single_operator_token(c u8) int {
	return match c {
		`(` { token_operator_left_paren }
		`)` { token_operator_right_paren }
		`*` { token_operator_asterisk }
		`+` { token_operator_plus }
		`,` { token_operator_comma }
		`-` { token_operator_minus }
		`/` { token_operator_solidus }
		`;` { token_operator_semicolon }
		`<` { token_operator_less_than }
		`=` { token_operator_equals }
		`>` { token_operator_greater_than }
		`.` { token_operator_period }
		`:` { token_operator_colon }
		`[` { token_operator_left_bracket }
		`]` { token_operator_right_bracket }
		else { 0 }
	}
}

// A Keyword is the token of a key word (see token_labels).
struct Keyword {
	name  string
	token int
}

// keywords_by_name is all of the key words, sorted by name. Thus,
// keyword_token can find a key word without a map, and without an upper case
// copy of the word.
const keywords_by_name = new_keywords_by_name()

fn new_keywords_by_name() []Keyword {
	// See reserved_words.
	mut keywords := []Keyword{cap: token_labels.len}
	for tok_pos, tok_name in token_labels {
		// The name of an operator or a literal is not a word.
		if tok_name != '' && !tok_name.starts_with('OPERATOR_') && !tok_name.starts_with('LITERAL_') {
			keywords << Keyword{tok_name, tok_pos}
		}
	}
	keywords.sort(a.name < b.name)

	return keywords
}

// keyword_token returns the token of the name s[start..end] in any case (such
// as token_select for "select"), or 0 if it is not a key word. It does a binary
// search of keywords_by_name, and compares each byte as upper case.
@[direct_array_access]
fn keyword_token(s string, start int, end int) int {
	mut low := 0
	mut high := keywords_by_name.len - 1
	for low <= high {
		mid := (low + high) / 2
		name := keywords_by_name[mid].name
		mut cmp := 0
		for i in 0 .. if end - start < name.len { end - start } else { name.len } {
			mut c := s[start + i]
			if c >= `a` && c <= `z` {
				c -= 32
			}
			if c != name[i] {
				cmp = if c < name[i] { -1 } else { 1 }
				break
			}
		}
		if cmp == 0 {
			cmp = if end - start < name.len {
				-1
			} else if end - start > name.len {
				1
			} else {
				0
			}
		}
		if cmp == 0 {
			return keywords_by_name[mid].token
		}
		if cmp < 0 {
			high = mid - 1
		} else {
			low = mid + 1
		}
	}

	return 0
}

// reserved_word_names is reserved_words. vsql finds it only one time.
const reserved_word_names = reserved_words()

// is_source_language_character reports whether ch can be in an identifier.
// The characters in these Unicode General Categories cannot be in an
// identifier:
//
// - Cc (controls).
// - Cf (format characters).
// - Cn (unassigned code points).
// - Cs (surrogates).
// - Zl and Zp (line and paragraph separators).
//
// The private use characters (Co) and the space separators (Zs) other than
// the space are permitted, but an identifier should not contain them.
//
// ISO/IEC 9075-1:2023, 4.10.2, Source language character set
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Syntax Rules, 7
fn is_source_language_character(ch rune) bool {
	code_point := u64(ch)
	mut low := 0
	mut high := unicode_excluded_identifier_characters.len - 1
	for low <= high {
		mid := (low + high) / 2
		first := unicode_excluded_identifier_characters[mid] >> 21
		last := unicode_excluded_identifier_characters[mid] & 0x1fffff
		if code_point < first {
			high = mid - 1
		} else if code_point > last {
			low = mid + 1
		} else {
			return false
		}
	}

	return true
}
