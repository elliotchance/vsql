// parser.v is the parser, which is a hand-written recursive-descent parser.
// Each production is a method of Parser, named after the production, in the
// file of the production (such as Parser.commit_statement in
// std_2_17_7_commit_statement.v).
//
// The parser reads one token at a time, and decides what to do with the next
// token, or the few tokens after it (see peek_at), so it never backtracks,
// except where noted: a query in parentheses is tried as a subquery first (see
// parenthesized), and a table in parentheses as a derived table (see
// table_factor_or_parenthesized_joined_table). See "Parser" in
// docs/contributing.rst for how each decision is made.
//
// Each method returns a node of the syntax tree that the caller owns. A node is
// never in two places in the tree, and doesn't point back at its parent or the
// tokens, so that the tree can be freed without a garbage collector.

module vsql

// A Parser reads the tokens of one statement. text is the text of the tokens
// (see Token.identifier).
struct Parser {
	tokens []Token
	text   string
mut:
	// pos is the token that's read next.
	pos int
	// features are the features outside of Core SQL that the parsed statement
	// uses (see flag).
	features []string
	// sort_key_parts and sort_key_starts find what each <sort key> contains (see
	// flag_sort_key).
	sort_key_parts  []SortKeyPart
	sort_key_starts []int
	// with_scopes are the <with list>s whose names are in scope where the parser
	// is (see add_with_list_element), innermost last.
	with_scopes [][]WithListElement
	// parsing_recursive_query is the RecursiveQuery whose query is being parsed,
	// if any (see add_recursive_query_name).
	parsing_recursive_query &RecursiveQuery = unsafe { nil }
	// furthest is the furthest token that the parser has looked at, which is
	// where a syntax error is (see syntax_error). expected are the tokens that it
	// tried there with accept or expect, and expected_all is false if it also
	// looked at it another way (see peek), so expected might not be all of them.
	furthest     int = -1
	expected     []int
	expected_all bool
}

// A ParseUnhandled is a syntax error, which is returned by a method of Parser
// when the tokens aren't what it parses (see syntax_error). Another method can
// try something else instead.
struct ParseUnhandled {
	Error
}

// unhandled is a syntax error (see ParseUnhandled).
fn unhandled() IError {
	return ParseUnhandled{}
}

// look records that the parser is looking at the next token (see furthest).
// token is the token that it tried, or 0 if it's looking at it another way.
@[inline]
fn (mut p Parser) look(token int) {
	if p.pos < p.furthest {
		return
	}
	if p.pos > p.furthest {
		p.furthest = p.pos
		p.expected.clear()
		p.expected_all = true
	}
	if token == 0 {
		p.expected_all = false
	} else if token !in p.expected {
		p.expected << token
	}
}

// peek is the token that's read next, or 0 at the end of the statement.
@[inline]
fn (mut p Parser) peek() int {
	p.look(0)
	return p.next_token()
}

// next_token is the token that's read next, like peek, but without looking at
// it (see look).
@[inline]
fn (mut p Parser) next_token() int {
	if p.pos < p.tokens.len {
		return p.tokens[p.pos].token
	}

	return 0
}

// peek_at is the token n tokens after the one that's read next, or 0 if that's
// after the end of the statement.
@[inline]
fn (mut p Parser) peek_at(n int) int {
	if n == 0 {
		return p.peek()
	}
	if p.pos + n < p.tokens.len {
		return p.tokens[p.pos + n].token
	}

	return 0
}

// accept reads the next token if it's token, and reports whether it was.
@[inline]
fn (mut p Parser) accept(token int) bool {
	p.look(token)
	if p.next_token() == token {
		p.pos++
		return true
	}

	return false
}

// expect reads the next token, which must be token.
@[inline]
fn (mut p Parser) expect(token int) ! {
	p.look(token)
	if p.next_token() != token {
		return unhandled()
	}
	p.pos++
}

// syntax_error is the error for a statement that couldn't be parsed. The token
// that wasn't expected is the furthest one that the parser looked at, since any
// way of parsing the statement failed there or before it. The tokens that it
// expected are only listed if they're known to be all of them (see look), and
// there are at most four. source is the text, if the error should say where it
// is (see describe_syntax_error).
fn (mut p Parser) syntax_error(source string) IError {
	index := if p.furthest < p.tokens.len { p.furthest } else { p.tokens.len }
	unexpected := if index < p.tokens.len {
		token_display_name(p.tokens[index].token)
	} else {
		'end of statement'
	}
	mut msg := 'unexpected ${unexpected}'
	if p.expected_all && p.expected.len > 0 && p.expected.len <= 4 {
		msg += ', expecting ' + p.expected.map(token_display_name(it)).join(' or ')
	}
	if source == '' {
		return sqlstate_42601(msg)
	}

	return sqlstate_42601(describe_syntax_error(msg, source, p.tokens, index))
}

// token_display_name is how a token is shown in a syntax error: a key word, an
// operator in quotes, or the kind of a literal.
fn token_display_name(token int) string {
	return match token {
		token_literal_identifier { 'identifier' }
		token_literal_string { 'string' }
		token_literal_number { 'number' }
		token_literal_binary { 'binary string' }
		token_operator_ilike { 'ILIKE' }
		token_operator_period_asterisk { '".*"' }
		token_operator_left_paren_asterisk { '"(*"' }
		token_is_true { 'IS TRUE' }
		token_is_false { 'IS FALSE' }
		token_is_unknown { 'IS UNKNOWN' }
		token_is_not_true { 'IS NOT TRUE' }
		token_is_not_false { 'IS NOT FALSE' }
		token_is_not_unknown { 'IS NOT UNKNOWN' }
		else { operator_display_name(token) or { token_labels[token] } }
	}
}

// operator_display_name is an operator in quotes, or none if token isn't one.
fn operator_display_name(token int) ?string {
	text := match token {
		token_operator_comma { ',' }
		token_operator_right_paren { ')' }
		token_operator_left_paren { '(' }
		token_operator_double_pipe { '||' }
		token_operator_plus { '+' }
		token_operator_minus { '-' }
		token_operator_semicolon { ';' }
		token_operator_equals { '=' }
		token_operator_asterisk { '*' }
		token_operator_period { '.' }
		token_operator_solidus { '/' }
		token_operator_double_colon { '::' }
		token_operator_colon { ':' }
		token_operator_question_mark { '?' }
		token_operator_less_than { '<' }
		token_operator_greater_than { '>' }
		token_operator_not_equals { '<>' }
		token_operator_bang_equals { '!=' }
		token_operator_greater_equals { '>=' }
		token_operator_less_equals { '<=' }
		else { return none }
	}

	return '"${text}"'
}

// flag records that the statement uses a feature outside of Core SQL, such as
// "T241" (see flag).
@[inline]
fn (mut p Parser) flag(feature string) {
	p.features << feature
}

// start is the whole statement, which must use all of the tokens.
fn (mut p Parser) start() !Stmt {
	stmt := match p.peek() {
		token_start, token_begin {
			p.start_transaction_statement()!
		}
		token_commit, token_end {
			p.commit_statement()!
		}
		token_rollback, token_abort {
			p.rollback_statement()!
		}
		token_savepoint {
			p.savepoint_statement()!
		}
		token_release {
			p.release_savepoint_statement()!
		}
		token_update {
			p.update_statement_searched()!
		}
		token_insert {
			p.insert_statement()!
		}
		token_delete {
			p.delete_statement_searched()!
		}
		token_select, token_values, token_table, token_with, token_operator_left_paren {
			p.cursor_specification()!
		}
		token_set {
			p.set_statement()!
		}
		token_declare {
			p.declare_cursor()!
		}
		token_open {
			p.open_statement()!
		}
		token_fetch {
			p.fetch_statement()!
		}
		token_close {
			p.close_statement()!
		}
		token_create {
			p.create_statement()!
		}
		token_drop {
			p.drop_statement()!
		}
		token_alter {
			if p.peek_at(1) == token_sequence {
				p.alter_sequence_generator_statement()!
			} else {
				p.alter_table_statement()!
			}
		}
		token_vacuum {
			p.vacuum_statement()!
		}
		// A connection statement is flagged with F771 (and so is SET
		// CONNECTION, see set_statement).
		//
		// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Conformance Rules, 8
		// ISO/IEC 9075-2:2023, 18.1, <connect statement>, Conformance Rules, 1
		// ISO/IEC 9075-2:2023, 18.2, <set connection statement>, Conformance Rules, 1
		// ISO/IEC 9075-2:2023, 18.3, <disconnect statement>, Conformance Rules, 1
		token_connect {
			p.flag('F771')
			p.connect_statement()!
		}
		token_disconnect {
			p.flag('F771')
			p.disconnect_statement()!
		}
		else {
			return unhandled()
		}
	}
	// The statement must end here, so a token that's left over is the error.
	if p.peek() != 0 {
		return unhandled()
	}

	return stmt
}

// identifier is an <identifier>: a regular or delimited identifier, or a
// <non-reserved word>, as an IdentifierChain (see Token.identifier).
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers
fn (mut p Parser) identifier() !IdentifierChain {
	token := p.peek()
	if token == token_literal_identifier {
		name := p.tokens[p.pos].identifier(p.text)
		p.pos++
		if is_long_identifier(name) {
			p.flag('F391')
		}
		return IdentifierChain{name}
	}
	if is_non_reserved_word(token) {
		p.pos++
		return IdentifierChain{token_labels[token]}
	}

	return unhandled()
}

// non_reserved_words is true for the token of each <non-reserved word>, by its
// position in token_labels.
const non_reserved_words = new_non_reserved_words()

fn new_non_reserved_words() []bool {
	mut words := []bool{len: token_labels.len}
	for name in non_reserved_word_names {
		words[keyword_token(name, 0, name.len)] = true
	}

	return words
}

// is_non_reserved_word reports whether token is a <non-reserved word>, which
// can also be a name.
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>
@[inline]
fn is_non_reserved_word(token int) bool {
	return token > 0 && token < non_reserved_words.len && non_reserved_words[token]
}

// keyword is the name of the next token, which is a keyword.
fn (mut p Parser) keyword() string {
	return token_labels[p.peek()]
}

// at_identifier reports whether the next token is an identifier (see
// identifier).
@[inline]
fn (mut p Parser) at_identifier() bool {
	return p.peek() == token_literal_identifier || is_non_reserved_word(p.peek())
}

// A ParserMark is where the parser was (see Parser.mark), so that it can go
// back there to try something else.
struct ParserMark {
	pos             int
	features        int
	sort_key_parts  int
	sort_key_starts int
	with_scopes     int
	// parsing_recursive_query is Parser.parsing_recursive_query.
	parsing_recursive_query &RecursiveQuery = unsafe { nil }
}

// mark is where the parser is (see reset).
fn (mut p Parser) mark() ParserMark {
	return ParserMark{p.pos, p.features.len, p.sort_key_parts.len, p.sort_key_starts.len, p.with_scopes.len, p.parsing_recursive_query}
}

// reset goes back to where the parser was at the mark, forgetting what it has
// read since then.
fn (mut p Parser) reset(mark ParserMark) {
	p.pos = mark.pos
	p.features.trim(mark.features)
	p.sort_key_parts.trim(mark.sort_key_parts)
	p.sort_key_starts.trim(mark.sort_key_starts)
	p.with_scopes.trim(mark.with_scopes)
	p.parsing_recursive_query = mark.parsing_recursive_query
}

// set_statement is a statement that starts with SET, which the next token
// decides.
fn (mut p Parser) set_statement() !Stmt {
	match p.peek_at(1) {
		token_transaction, token_local {
			return p.set_transaction_statement()!
		}
		token_constraints {
			return p.set_constraints_mode_statement()!
		}
		token_connection {
			p.flag('F771')
			return p.set_connection_statement()!
		}
		token_session {
			return p.set_session_characteristics_statement()!
		}
		token_time {
			return p.set_local_time_zone_statement()!
		}
		token_catalog {
			return p.set_catalog_statement()!
		}
		token_schema {
			return p.set_schema_statement()!
		}
		token_names {
			return p.set_names_statement()!
		}
		else {
			p.pos++
			p.peek()
			return unhandled()
		}
	}
}

// create_statement is a statement that starts with CREATE, which the next
// token decides.
fn (mut p Parser) create_statement() !Stmt {
	match p.peek_at(1) {
		token_schema {
			return p.schema_definition()!
		}
		token_table {
			return Stmt(p.table_definition()!)
		}
		token_view, token_recursive {
			return Stmt(p.view_definition()!)
		}
		token_sequence {
			return Stmt(p.sequence_generator_definition()!)
		}
		token_index, token_unique {
			return p.create_index_statement()!
		}
		token_virtual {
			return p.virtual_table_definition()!
		}
		token_function {
			return p.schema_function()!
		}
		else {
			p.pos++
			p.peek()
			return unhandled()
		}
	}
}

// drop_statement is a statement that starts with DROP, which the next token
// decides.
fn (mut p Parser) drop_statement() !Stmt {
	match p.peek_at(1) {
		token_schema {
			return p.drop_schema_statement()!
		}
		token_table {
			return p.drop_table_statement()!
		}
		token_view {
			return p.drop_view_statement()!
		}
		token_sequence {
			return p.drop_sequence_generator_statement()!
		}
		token_index {
			return p.drop_index_statement()!
		}
		else {
			p.pos++
			p.peek()
			return unhandled()
		}
	}
}
