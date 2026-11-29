// lexer.v contains the lexer (tokenizer) that convert a SQL string into tokens
// to be read by the parser.v

module vsql

import encoding.utf8
import math.big

// YYSym is the value of a symbol on the parser's stack. Every node of the
// syntax tree is kept in a YYBox (see below), so that YYSym stays small. Only a
// string (the text of a token, like a keyword or a number) and a bool aren't
// boxed, because they're no bigger than a YYBox and are only ever read as
// themselves.
type YYSym = YYBox | bool | string

// YYSymType is the yacc internal type for the stack that contains the symbols
// to reduce (pass to the code). The only requirement here is that `yys` is
// included as it contains the position of the token.
// yy_as is used by the grammar actions instead of `as` (see
// scripts/generate-grammar.vsh). V3 expands every `as` on a sum type into a
// check for each variant, so having one function for each type keeps the
// parser small.
fn yy_as[T](sym YYSym) T {
	if sym is T {
		return sym
	}

	panic('expected ${T.name}')
}

// yy_append adds v to the end of the list in the box of sym (the $1 of a rule
// that builds a list) and returns that box, for $$. The list grows in place,
// rather than being copied for each item, which made a list of n items take
// O(n^2) time.
fn yy_append[T](sym YYSym, v T) YYBox {
	if sym is YYBox {
		if sym.typ == typeof[[]T]().idx {
			mut list := unsafe { &[]T(sym.ptr) }
			list << v
			return sym
		}
	}

	panic('expected []${T.name}')
}

// yy_concat is yy_append for each item of values.
fn yy_concat[T](sym YYSym, values []T) YYBox {
	if sym is YYBox {
		if sym.typ == typeof[[]T]().idx {
			mut list := unsafe { &[]T(sym.ptr) }
			for v in values {
				list << v
			}
			return sym
		}
	}

	panic('expected []${T.name}')
}

// YYBox holds a node of the syntax tree on the heap. A sum type is as big as
// its biggest type, and the parser copies a YYSymType for every token and every
// rule it reduces, so every node (even a small one, so that no one has to decide
// which are big enough) is boxed, and a YYSymType is only a few words. The
// grammar actions use yy_box to make one, and yy_unbox (generated for any type
// that is not in YYSym, see scripts/generate-grammar.vsh) to get it back.
struct YYBox {
	typ int
	ptr voidptr
}

fn yy_box[T](v T) YYBox {
	mut ptr := unsafe { &T(voidptr(malloc(int(sizeof(T))))) }
	unsafe {
		*ptr = v
	}
	return YYBox{typeof[T]().idx, voidptr(ptr)}
}

fn yy_unbox[T](sym YYSym) T {
	if sym is YYBox {
		if sym.typ == typeof[T]().idx {
			return unsafe { *(&T(sym.ptr)) }
		}
	}

	panic('expected ${T.name}')
}

// yy_ref is the value in the box of sym itself, rather than a copy of it (see
// yy_unbox), for a node of the syntax tree that keeps a reference to it. A box
// is popped off the stack when its rule is reduced, so the node is the only
// thing that has it after that.
fn yy_ref[T](sym YYSym) &T {
	if sym is YYBox && sym.typ == typeof[T]().idx {
		return unsafe { &T(sym.ptr) }
	}

	panic('expected ${T.name}')
}

// yy_stmt returns the statement that was parsed. It isn't generic so that the
// result is known to be a Stmt (V doesn't always know that the result of
// yy_unbox[Stmt] is a sum type).
fn yy_stmt(sym YYSym) Stmt {
	return yy_unbox[Stmt](sym)
}

struct YYSymType {
mut:
	v   YYSym
	yys int
}

struct Lexer {
mut:
	tokens []Token
	pos    int
	// features are the features outside of Core SQL that the parsed statement
	// uses (see flag).
	features []string
	// sort_key_parts and sort_key_starts find what each <sort key> contains (see
	// flag_sort_key).
	sort_key_parts  []SortKeyPart
	sort_key_starts []int
	// source is the text that the tokens are from, if it's known. A syntax error
	// then says where it is (see syntax_error_position).
	source string
	// text is also the text that the tokens are from, if it's known, but it's
	// only used to keep part of the statement as it was written (see
	// written_text), so it's known even when a syntax error doesn't say where it
	// is.
	text string
	// at_end is true once the parser has been given the end of the tokens.
	at_end bool
	// with_scopes are the <with list>s whose names are in scope where the parser
	// is (see add_with_list_element), innermost last.
	with_scopes [][]WithListElement
	// recursive_table_names are the unqualified table names that have been read
	// while each WITH RECURSIVE in with_scopes (by its position) is being parsed
	// (see add_recursive_query_name).
	recursive_table_names map[int][]string
}

fn (mut l Lexer) lex(mut lval YYSymType) int {
	if l.pos >= l.tokens.len {
		l.at_end = true
		return 0
	}

	l.pos++
	unsafe {
		*lval = l.tokens[l.pos - 1].sym(l.text)
	}
	return l.tokens[l.pos - 1].token
}

// last_token is the index of the last token of the rule that the parser is
// reducing. The parser might have already read the token after it, which is
// the end (that isn't a token) when the rule is at the end of the statement.
fn (l Lexer) last_token(has_lookahead bool) int {
	return if has_lookahead && !l.at_end { l.pos - 2 } else { l.pos - 1 }
}

// written_text is the text from the token at first to the token at last
// (inclusive) as it was written, including any comments and white space
// between them. It's empty if the text of the tokens isn't known.
fn (l Lexer) written_text(first int, last int) string {
	return l.text#[l.tokens[first].start..l.tokens[last].end]
}

fn (mut l Lexer) error(s string) IError {
	msg := cleanup_yacc_error(s)
	if l.source == '' {
		return sqlstate_42601(msg)
	}

	// The token that the parser didn't expect is the last one it was given, or
	// the end.
	index := if l.at_end { l.tokens.len } else { l.pos - 1 }

	return sqlstate_42601(describe_syntax_error(msg, l.source, l.tokens, index))
}

fn cleanup_yacc_error(s string) string {
	mut msg := s

	msg = msg.replace('OPERATOR_ILIKE', 'ILIKE')
	msg = msg.replace('OPERATOR_COMMA', '","')
	msg = msg.replace('OPERATOR_RIGHT_PAREN', '")"')
	msg = msg.replace('OPERATOR_DOUBLE_PIPE', '"||"')
	msg = msg.replace('OPERATOR_PLUS', '"+"')
	msg = msg.replace('OPERATOR_MINUS', '"-"')
	msg = msg.replace('OPERATOR_SEMICOLON', '";"')
	msg = msg.replace('OPERATOR_EQUALS', '"="')
	msg = msg.replace('OPERATOR_LEFT_PAREN', '"("')
	msg = msg.replace('OPERATOR_ASTERISK', '"*"')
	msg = msg.replace('OPERATOR_PERIOD', '"."')
	msg = msg.replace('OPERATOR_SOLIDUS', '"/"')
	msg = msg.replace('OPERATOR_DOUBLE_COLON', '"::"')
	msg = msg.replace('OPERATOR_COLON', '":"')
	msg = msg.replace('OPERATOR_QUESTION_MARK', '"?"')
	msg = msg.replace('OPERATOR_LESS_THAN', '"<"')
	msg = msg.replace('OPERATOR_GREATER_THAN', '">"')
	msg = msg.replace('OPERATOR_NOT_EQUALS', '"<>"')
	msg = msg.replace('OPERATOR_BANG_EQUALS', '"!="')
	msg = msg.replace('OPERATOR_GREATER_EQUALS', '">="')
	msg = msg.replace('OPERATOR_LESS_EQUALS', '"<="')
	msg = msg.replace('OPERATOR_PERIOD_ASTERISK', '"." "*"')
	msg = msg.replace('OPERATOR_LEFT_PAREN_ASTERISK', '"(" "*"')

	msg = msg.replace('LITERAL_IDENTIFIER', 'identifier')
	msg = msg.replace('LITERAL_STRING', 'string')
	msg = msg.replace('LITERAL_NUMBER', 'number')
	msg = msg.replace('LITERAL_BINARY', 'binary string')

	return msg['syntax error: '.len..]
}

// Token is a token of a statement. start and end are where it is in the text
// that was tokenized, as the byte positions of its first character and the
// character after it, so the text of the token is text[start..end] (see
// Token.identifier). Only a token whose value isn't its text has str:
//
// - A number: its digits, without any underscores, and in decimal for a
//   hexadecimal, octal or binary integer.
// - A parameter: its name, such as "?1" (for "?" or "$1").
// - A character string literal: its characters, after the quotes, escapes and
//   parts of a compound literal are taken out.
// - A binary string literal: its octets.
// - A name that's put in place of another token (see syntax_error_hint).
//
// So a keyword, a name or an operator doesn't need any memory of its own.
struct Token {
mut:
	token int
	start int
	end   int
	str   string
}

// identifier is the name of a <regular identifier> or a <delimited identifier>
// (with its quotes, and with each quote inside it still doubled, see
// split_identifier_parts), as it's written in text.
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

// string_value is the value of a token that isn't a name or a string: the name
// of a keyword (such as "SELECT", in upper case), the characters of an operator
// (such as "<>"), or the str of a number or a parameter. It isn't used for a
// character or binary string literal (see Token.sym). A token that's made of
// more than one (such as IS TRUE, see tail_substitution) or an E (see
// tokenize_with_features) is an empty string.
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
		else {
			yy_toknames[t.token - 57343]
		}
	}
}

// sym is the value of the token for the parser. text is the text that was
// tokenized.
fn (t Token) sym(text string) YYSymType {
	return YYSymType{
		v: match t.token {
			token_literal_identifier {
				YYSym(yy_box[IdentifierChain](IdentifierChain{
					identifier: t.identifier(text)
				}))
			}
			token_literal_string {
				YYSym(yy_box[Value](new_character_value(t.str)))
			}
			token_literal_binary {
				YYSym(yy_box[Value](new_binary_string_value(.is_binary, t.str)))
			}
			else {
				YYSym(t.string_value())
			}
		}
	}
}

fn tokenize(sql_stmt string) ![]Token {
	tokens, _ := tokenize_with_features(sql_stmt)!

	return tokens
}

// tokenize_with_features also returns the features outside of Core SQL that
// the tokens use (see flag), which the parser can't see: F271 for a compound
// character literal, F393 for a Unicode character string literal, T351 for a
// bracketed comment, T661 for a hexadecimal, octal or binary integer, T662 for
// an underscore in a number and V304-01 for a numbered parameter ("$1").
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Conformance Rules, 3
// ISO/IEC 9075-2:2023, 5.3, <literal>, Conformance Rules, 6, 11, 12 and 13
// The same statement can't use both "?" and "$n", since a "?" is numbered by its
// position.
const mixed_parameters_error = 'cannot use both ? and \$n parameters in a statement'

// max_numbered_parameter is the largest n of a "$n" (the same as PostgreSQL).
const max_numbered_parameter = 65535

// count_dynamic_parameters is the number of parameter values that a statement
// needs: the number of "?", or the largest n of a "$n", which can be used more
// than once or not at all.
fn count_dynamic_parameters(tokens []Token) int {
	mut count := 0
	for token in tokens {
		if token.token == token_operator_question_mark {
			n := token.str[1..].int()
			if n > count {
				count = n
			}
		}
	}

	return count
}

// tokenize_with_features reads the bytes of sql_stmt, rather than decoding it
// into runes, since every character that starts or ends a token is ASCII. A
// non-ASCII character can only be in a string, a delimited identifier, a comment
// or white space. The semicolons at the start and the end of sql_stmt are left
// out, so the tokens are only from first to last (but their positions are still
// in sql_stmt).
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

		// Every token that is found from here (there can be more than one, such
		// as "1E") is given the position from start to i.
		start_tokens := tokens.len
		first_position := i

		// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target
		// specification>
		//
		// Each <dynamic parameter specification> ("?") is named by its
		// position: "?1", "?2", etc.
		if s[i] == `?` {
			if numbered_parameters {
				return sqlstate_42601(mixed_parameters_error)
			}
			dynamic_parameters++
			tokens << Token{token_operator_question_mark, i, i + 1, '?${dynamic_parameters}'}
			i++
			continue
		}

		// A numbered parameter ("$1", "$2", etc.) is the PostgreSQL form of a
		// dynamic parameter, and isn't standard SQL (V304-01). "$n" is the n-th
		// parameter value ("?n"), so the same "$n" can be used more than once for
		// the same value.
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
		// token of its decimal value, and can't be part of an exact numeric
		// literal with a period or the mantissa of an approximate one.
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
			unsafe {
				goto next
			}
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

			// There is a special case for approximate numbers where 'E' is considered
			// a separate token in the SQL BNF. However, "e2" should not be treated as
			// two tokens, but rather we need to catch this case only when with a
			// number token. The literal is a single token (5.2 Syntax Rule 5), so the
			// exponent must follow the E without any spaces. A mantissa may also end
			// with a period, such as "1.e5".
			if is_exponent_at(s, last, i + 1) && s[i] == `.` {
				tokens << Token{token_operator_period, 0, 0, ''}
				i++
			}
			if is_exponent_at(s, last, i) {
				tokens << Token{token_e, 0, 0, ''}
				i++
			}

			unsafe {
				goto next
			}
		}

		// A binary string literal, like X'0A1B' (5.3). The X may be lower case,
		// but there must not be a space before the quote. Each octet is two
		// hexadecimal digits.
		if i + 1 < last && (s[i] == `X` || s[i] == `x`) && s[i + 1] == `'` {
			parts, end, literal_features := read_string_literal_parts_at(s, last, i + 1)!
			i = end
			// A compound binary literal is T023, rather than F271 like a
			// compound character literal (5.3 Syntax Rule 5).
			features << literal_features.map(if it == 'F271' { 'T023' } else { it })
			// Spaces between the hexits are ignored, even between the two hexits
			// of an octet, such as X'0A 1B' or X'0 A1B'.
			//
			// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 4
			// ISO/IEC 9075-2:2023, 5.3, <literal>, Conformance Rules, 10
			if parts.any(it.contains(' ')) {
				features << 'T024'
			}
			tokens << Token{token_literal_binary, 0, 0, binary_string_literal_octets(parts)!}
			unsafe {
				goto next
			}
		}

		// A national character string literal, like N'abc' (5.3). The national
		// character set is the same as the character set (UTF8), so it's the same
		// as a character string literal.
		if i + 1 < last && (s[i] == `N` || s[i] == `n`) && s[i + 1] == `'` {
			word, end, literal_features := read_string_literal_at(s, last, i + 1)!
			i = end
			features << literal_features
			features << 'F421'
			check_noncharacters(word)!
			tokens << Token{token_literal_string, 0, 0, normalize_nfc(word)}
			unsafe {
				goto next
			}
		}

		// Strings, including a Unicode string like U&'\0041' (5.3). The U may be
		// lower case, but there must not be a space before the quote (5.3 Syntax
		// Rules 3 and 11).
		is_unicode := i + 2 < last && (s[i] == `U` || s[i] == `u`) && s[i + 1] == `&`
			&& s[i + 2] == `'`
		if s[i] == `'` || is_unicode {
			if is_unicode {
				i += 2
			}
			mut word, end, literal_features := read_string_literal_at(s, last, i)!
			i = end
			features << literal_features
			if is_unicode {
				features << 'F393'
				escape, escape_end := read_unicode_escape_specifier_at(s, last, i)!
				i = escape_end
				word = unescape_unicode(word, escape)!
			}
			check_noncharacters(word)!
			// The character repertoire is always UCS, so the value is normalized
			// (5.3 General Rule 2), after a compound literal is put together.
			tokens << Token{token_literal_string, 0, 0, normalize_nfc(word)}
			unsafe {
				goto next
			}
		}

		// Delimited identifiers. The body must have at least one character (5.2),
		// and each one must be a source language character (see
		// is_source_language_character). A doubled quote ("") is a quote
		// character in the name, but it's kept doubled so that
		// split_identifier_parts can find the end of each part of the chain. The
		// name is the text of the token, with its quotes (see Token.identifier).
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
					return sqlstate_42601('invalid character in delimited identifier: U+${u32(c):04X}')
				}
				ascii = ascii && size == 1 && c < 0x80
				i += size
			}
			if i == start + 1 {
				return sqlstate_42601('a delimited identifier cannot be empty')
			}
			i++
			// A byte that isn't part of a valid UTF-8 character is U+FFFD, the
			// same as anywhere else in the statement, so the name isn't its text.
			mut name := ''
			if !ascii {
				fixed := replace_invalid_utf8(s[start..i])
				if fixed.len != i - start {
					name = fixed
				}
			}
			tokens << Token{token_literal_identifier, 0, 0, name}
			unsafe {
				goto next
			}
		}

		// Operators
		if i < last - 1 {
			multi_token := multi_operator_token(s[i], s[i + 1])
			if multi_token != 0 {
				tokens << Token{multi_token, 0, 0, ''}
				i += 2
				unsafe {
					goto next
				}
			}
		}

		single_token := single_operator_token(s[i])
		if single_token != 0 {
			tokens << Token{single_token, 0, 0, ''}
			i++
			unsafe {
				goto next
			}
		}

		// Keyword or regular identifier
		word_start := i
		for i < last && is_identifier_byte(s[i], i > word_start) {
			i++
		}

		// A character that doesn't start a token must be a separator.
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

		next: for j in start_tokens .. tokens.len {
			tokens[j].start = first_position
			tokens[j].end = i
		}
		length, new_token := tail_substitution(tokens)
		if length > 0 {
			start := tokens[tokens.len - length].start
			end := tokens[tokens.len - 1].end
			tokens.trim(tokens.len - length)
			tokens << Token{new_token, start, end, ''}
		}
	}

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

	return tokens, features
}

// word_token is the token of the keyword or regular identifier s[start..end].
// E is only a token directly after a number (see tokenize_with_features),
// otherwise it's a regular identifier. LIMIT is the same (see is_limit_clause).
fn word_token(s string, start int, end int) int {
	token := keyword_token(s, start, end)
	if token != 0 && token != token_e && token != token_limit {
		return token
	}

	return token_literal_identifier
}

// decode_rune_at is the character that starts at s[i], and how many bytes it
// is. A byte that isn't part of a valid UTF-8 character is U+FFFD (one byte), the
// same as string.runes().
@[inline]
fn decode_rune_at(s string, i int) (rune, int) {
	if s[i] < 0x80 {
		return rune(s[i]), 1
	}

	return utf8.decode_rune_at(s, i)
}

// replace_invalid_utf8 is s, with each byte that isn't part of a valid UTF-8
// character replaced by U+FFFD, the same as decoding it into runes.
fn replace_invalid_utf8(s string) string {
	if utf8.validate_str(s) {
		return s.clone()
	}

	return s.runes().string()
}

// equal_upper reports whether s[start..end] is word (which must be upper case)
// in any case, without making a copy of it.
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
// rather than a name. ILIKE isn't a word of the standard, so existing SQL can use
// it as a name, including as an alias without AS. The parser can't choose between
// those from one token: "x ILIKE FROM" has an alias and "x ILIKE y" doesn't. So
// it's the operator only if it's after the end of a value (or that and NOT), and
// before the start of one.
//
// The other case that looks like that is an alias with a column list, in "FROM t
// ILIKE (a, b)", which is allowed by correlation_or_recognition.
fn is_ilike_operator(tokens []Token, i int) bool {
	if i == 0 || i + 1 == tokens.len {
		return false
	}

	reserved := reserved_word_names
	before := if tokens[i - 1].token == token_not && i > 1 { i - 2 } else { i - 1 }

	return ends_value(tokens[before], reserved) && starts_value(tokens[i + 1], reserved)
}

// ends_value reports whether a value can end with the token. All names and
// literals do, but not most of the reserved words, which can be before a name.
// Neither do the only non-reserved words that are before a name in the grammar,
// so a column that's called one of those needs quotes to be the left of ILIKE.
fn ends_value(token Token, reserved []string) bool {
	name := yy_toknames[token.token - 57343]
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
	name := yy_toknames[token.token - 57343]
	if name.starts_with('OPERATOR_') {
		return name in ['OPERATOR_LEFT_PAREN', 'OPERATOR_QUESTION_MARK']
	}

	return name !in reserved || name in ['CASE', 'CAST', 'COALESCE', 'CURRENT_CATALOG', 'CURRENT_SCHEMA',
		'ANY_VALUE', 'BTRIM', 'GREATEST', 'LEAST', 'LOWER', 'LPAD', 'LTRIM', 'MAX', 'MIN', 'NULLIF',
		'RPAD', 'RTRIM', 'SUBSTRING', 'TRIM', 'UPPER']
}

// is_limit_clause returns true if tokens[i] is the regular identifier LIMIT and
// it starts a limit_clause rather than being a name, such as a column or an
// alias (with or without AS). The parser can't tell them apart because it only
// sees the next token, and "FROM t limit" can be followed by anything that
// follows a table. An identifier is never followed by something that starts a
// row count, so that decides it.
//
// The exception is a sign, because "limit - 1" can be an expression. However,
// that needs an operand to be expected, and a limit_clause can't be there since
// the query isn't finished. So it's a limit_clause unless the token before it
// is one that an expression can directly follow in the grammar, or a period for
// "t.limit - 1".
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

// binary_string_literal_octets is the octets of the BINARY value of the <hexit>s of a <binary
// string literal>, two for each octet. The declared type is
// implementation-defined.
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 20
//
// It's flagged with T021 (see binary_string_literal in the grammar).
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Conformance Rules, 8
//
// Each part of a compound literal is whole octets (Syntax Rules, 5), so an
// octet can't be split between two parts.
fn binary_string_literal_octets(parts []string) !string {
	for part in parts {
		hexits := part.replace(' ', '')
		if hexits.len % 2 != 0 || !hexits.bytes().all(it.is_hex_digit()) {
			return sqlstate_42601("X'${part}' is not a valid binary string literal")
		}
	}

	hexits := parts.join('').replace(' ', '')
	mut octets := []u8{len: hexits.len / 2}
	for i in 0 .. octets.len {
		octets[i] = u8(hexits[i * 2..i * 2 + 2].parse_uint(16, 8) or { 0 })
	}

	return octets.bytestr()
}

// read_string_literal returns the characters of the string that starts with
// the quote at cs[i], and the position after it. A doubled quote ('') is a
// single quote. Strings that are only separated by spaces that include a new
// line are one string, so 'ab' is the same as:
//
//   'a'
//   'b'
//
// A string without a closing quote is a syntax error. The last value is the
// features of a string with more than one part (a compound literal), including
// the separators between the parts. See tokenize_with_features.
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 1, 2 and 7
//
// It's for the parts of a module that are read as runes (see ModuleToken), so
// it's read_string_literal_at of the text from the quote.
fn read_string_literal(cs []rune, start int) !(string, int, []string) {
	text := cs[start..].string()
	word, end, features := read_string_literal_at(text, text.len, 0)!

	return word, start + text[..end].runes().len, features
}

// is_comment returns true if a comment starts at cs[i]. A simple comment
// starts with two (or more) minus signs and continues to the end of the line. A
// bracketed comment starts with "/*" and ends with the matching "*/". So
// "1--1" is 1 followed by a comment, a subtraction of a negative number needs a
// separator ("1 - -1").
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, Syntax Rules, 4
fn is_comment(cs []rune, i int) bool {
	return i + 1 < cs.len && ((cs[i] == `-` && cs[i + 1] == `-`)
		|| (cs[i] == `/` && cs[i + 1] == `*`))
}

// skip_comment returns the position after the comment that starts at cs[i]. A
// simple comment ends at the new line (or the end of the SQL), which isn't part
// of it.
//
// A "/*" inside a bracketed comment starts a nested bracketed comment (Syntax
// Rule 10), so each one needs its own "*/".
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

	return sqlstate_42601('unterminated comment: ${cs[start..].string()}')
}

// unescape_unicode replaces each escape in a Unicode string: the escape
// character followed by 4 hexits (such as \0041 for A), a plus and 6 hexits
// (such as \+01F600), or another escape character (for the escape character
// itself).
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Syntax Rules, 20 to 23
fn unescape_unicode(s string, escape rune) !string {
	cs := s.runes()
	mut result := []rune{}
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
			return sqlstate_42601('invalid Unicode escape: ${cs[i..].string()}')
		}

		mut code_point := u32(0)
		for c in cs[start..start + digits] {
			code_point = code_point * 16 + u32(hexit_value(c))
		}
		if code_point > 0x10FFFF || (code_point >= 0xD800 && code_point <= 0xDFFF) {
			return sqlstate_42601('invalid Unicode code point: ${cs[i..start + digits].string()}')
		}

		result << rune(code_point)
		i = start + digits
	}

	return result.string()
}

// The functions from here to is_exponent_at read the bytes of the statement s
// for tokenize_with_features. Only the bytes before end are read, which is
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

// read_string_literal_parts_at is read_string_literal_parts for the bytes of s.
// A part is the bytes between its quotes (a slice of s, unless it has a doubled
// quote), and a byte that isn't part of a valid UTF-8 character is U+FFFD, the
// same as decoding the statement into runes.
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
			comment_end := skip_comment_at(s, end, j)!
			has_newline = has_newline || s[j..comment_end].contains_u8(`\n`)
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
		return parts, next_end, separator_features
	}

	return parts, i, []string{}
}

// read_unicode_escape_specifier_at returns the escape character of a Unicode
// string, from the optional UESCAPE '<character>' after the string at s[i], and
// the position after it. Otherwise, the escape character is a backslash.
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Syntax Rules, 17 to 18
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

// end_of_decimal_integer_at returns the position after the <unsigned decimal
// integer> that starts at s[start]. An underscore can be between two digits
// (T662), but not at the end or next to another underscore, so "1_000" ends
// after the last 0, and "1__0" and "1_" end after the 1.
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

// non_decimal_radix_at returns the radix (16, 8 or 2) if an <unsigned
// hexadecimal integer>, <unsigned octal integer> or <unsigned binary integer>
// starts at s[i]. That's "0X", "0O" or "0B" (in either case), directly followed
// by a digit of the radix, or an underscore and a digit. Otherwise it's an
// ordinary 0, such as "0x" (0 followed by the name x).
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
// and the position after them. Each underscore must be followed by a digit.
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

	// A digit or letter straight after it isn't another token (such as "0b12"
	// or "0xFG").
	if i < end && is_identifier_byte(s[i], true) && !is_exponent_at(s, end, i) {
		return sqlstate_42601('invalid ${radix_name(radix)} integer: ${s[start..i + 1]}')
	}

	return s[start + 2..i], i
}

// is_exponent_at returns true if s[i] is the E of an approximate numeric
// literal that's immediately followed by the exponent.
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
	value := big.integer_from_radix(digits.replace('_', '').to_lower(), radix) or {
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

// is_identifier_char is true if c can be in a <regular identifier>. It's only
// ASCII, rather than the Unicode letters and digits (ISO/IEC 9075-2:2023,
// 5.2, <token> and <separator>, Syntax Rules, 1 and 2), which is #761.
@[inline]
fn is_identifier_char(c rune, is_not_first bool) bool {
	yes := (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || c == `_`

	if is_not_first {
		return yes || (c >= `0` && c <= `9`)
	}

	return yes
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

// reserved_words are the key words of the grammar that can't be used as a
// regular identifier, such as SELECT and FROM, sorted by name. Non-reserved
// key words, such as NAME, can be used as an identifier so they aren't
// included.
pub fn reserved_words() []string {
	mut non_reserved := map[string]bool{}
	for name in grammar_non_reserved_words() {
		non_reserved[name] = true
	}

	// A name that's only used for a precedence, such as SUBQUERY, isn't
	// declared with %token, so it's never a word.
	mut tokens := map[string]bool{}
	for line in $embed_file('grammar.y').to_string().split_into_lines() {
		if line.starts_with('%token ') {
			for name in line.fields()[1..] {
				tokens[name.trim_right(';')] = true
			}
		}
	}

	mut words := []string{}
	for name in yy_toknames {
		// Only words are tokens in the lexer (operators and literals are not).
		// E is a regular identifier, unless it's directly after a number, and
		// LIMIT unless it's directly before a row count.
		if name.len > 0 && name[0].is_letter() && name == name.to_upper()
			&& !name.starts_with('OPERATOR_') && !name.starts_with('LITERAL_') && name != 'E'
			&& name != 'LIMIT' && name !in non_reserved && name in tokens {
			words << name
		}
	}
	words.sort()

	return words
}

// grammar_non_reserved_words are the names of the <non-reserved word>s, from
// the grammar so that they are always the same as the LALR parser.
fn grammar_non_reserved_words() []string {
	// A word can have a precedence, such as "IF %prec IF_WORD".
	grammar := $embed_file('std_2_5_2_token_and_separator.y').to_string()
	mut names := []string{}
	for line in grammar.all_after('\nnon_reserved_word:\n').all_before('\n\n').split_into_lines() {
		names << line.trim_left('| ').all_before('%prec').trim_space()
	}

	return names
}

// extension_keywords are the key words of vsql extensions that can still be used
// as a regular identifier, so they aren't in reserved_words, sorted by name. They
// are for display, such as highlighting SQL, and mustn't decide if a name needs
// quotes.
pub fn extension_keywords() []string {
	return ['ANALYZE', 'COMPACT', 'IF', 'ILIKE', 'INDEX', 'INDEXES', 'LIMIT', 'OBJECTS', 'PAGES',
		'TIMEOUT', 'VACUUM', 'VIRTUAL']
}

// multi_operator_token returns the token of an operator with two characters, or
// 0 if a and b aren't one.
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

// single_operator_token is the token of an operator that's one character, or 0
// if c isn't one. It's a match rather than a map, since it's looked up for the
// first character of every word.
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
		else { 0 }
	}
}

// A Keyword is the token of a name that the grammar has.
struct Keyword {
	name  string
	token int
}

// keywords_by_name is every name that the grammar has, sorted by name, so that
// keyword_token can find one without a map or making an upper case copy of the
// word.
const keywords_by_name = new_keywords_by_name()

fn new_keywords_by_name() []Keyword {
	mut keywords := []Keyword{}
	for tok_pos, tok_name in yy_toknames {
		// The name of an operator or a literal isn't a word.
		if !tok_name.starts_with('OPERATOR_') && !tok_name.starts_with('LITERAL_') {
			keywords << Keyword{tok_name, tok_pos + 57343}
		}
	}
	keywords.sort(a.name < b.name)

	return keywords
}

// keyword_token is the token of the name s[start..end] in any case (such as
// token_select for "select"), or 0 if the grammar doesn't have it. It's a binary
// search of keywords_by_name, comparing each byte as upper case.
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

// reserved_word_names is reserved_words, which is only found once.
const reserved_word_names = reserved_words()

// is_source_language_character reports whether ch can be in an identifier. The
// characters in the Unicode General Categories Cc, Cf, Cn, Cs, Zl and Zp
// (controls, format characters, unassigned code points, surrogates, and line and
// paragraph separators) can't be. The private use characters (Co) and the space
// separators (Zs) other than the space, which an identifier shouldn't contain,
// are allowed.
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
