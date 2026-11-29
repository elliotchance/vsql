// parser.v is the parser, which is a hand-written recursive-descent parser.
// Each production is a method of Parser, named after the production, in the
// file of the production (such as Parser.commit_statement in
// std_2_17_7_commit_statement.v).
//
// The parser reads one token at a time. It decides what to do from the next
// token, or the few tokens after it (see peek_at), so it does not go back. The
// exception is a subquery. Where a subquery can start, the parser tries a
// subquery first. If that is not possible, it goes back (see Parser.mark) and
// reads the tokens again in a different way. This occurs for:
//
// - A query in parentheses (see parenthesized).
// - A table in parentheses (see table_factor_or_parenthesized_joined_table).
// - The subquery of IN (see in_predicate_part_2).
// - The subquery of SOME or ANY (see comparison_predicate_part_2).
//
// See "Parser" in docs/contributing.rst for how the parser makes each
// decision.
//
// Each method returns a node of the syntax tree that the caller owns. A node is
// never in two places in the tree, and does not point back to its parent or
// the tokens. Thus, vsql can free the tree without a garbage collector.

module vsql

// A Parser reads the tokens of one statement. text is the text of the tokens
// (see Token.identifier).
struct Parser {
	tokens []Token
	text   string
mut:
	// pos is the position of the token that the parser reads next.
	pos int
	// features are the features outside of Core SQL that the parsed statement
	// uses (see flag).
	features []string
	// character_sets are the names of the character sets that are not in the
	// INFORMATION_SCHEMA in the statement (see
	// Connection.check_character_sets).
	character_sets []CharacterSetName
	// type_names are the names of the domains and the distinct types that are a
	// type in the statement. cast_type_names are the names that are the type of
	// a CAST (see cast_uses_type).
	type_names      []Identifier
	cast_type_names []Identifier
	// is_domain_check is true in the CHECK of a domain, where VALUE is the value
	// of the domain. The parser reads it as the name of a column.
	//
	// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target specification>, Syntax Rules, 6
	is_domain_check bool
	// sort_key_parts and sort_key_starts find what each <sort key> contains (see
	// flag_sort_key).
	sort_key_parts  []SortKeyPart
	sort_key_starts []int
	// with_scopes are the <with list>s whose names are in scope where the parser
	// is (see add_with_list_element), innermost last.
	with_scopes [][]WithListElement
	// parsing_recursive_query is the RecursiveQuery whose query the parser
	// reads now, if there is one (see add_recursive_query_name).
	parsing_recursive_query &RecursiveQuery = unsafe { nil }
	// furthest is the furthest token that the parser looked at. A syntax error
	// is at that token (see syntax_error). expected is the tokens that the
	// parser tried there with accept or expect. expected_all is false if the
	// parser also looked at that token in a different way (see peek). Then
	// expected can be incomplete.
	furthest     int = -1
	expected     []int
	expected_all bool
}

// A ParseUnhandled is a syntax error, which a method of Parser returns when the
// tokens are not what it parses (see syntax_error). Another method can then
// try something different.
struct ParseUnhandled {
	Error
}

// unhandled is a syntax error (see ParseUnhandled).
fn unhandled() IError {
	return ParseUnhandled{}
}

// look records that the parser looks at the next token (see furthest). token
// is the token that it tried, or 0 if it looks at the token in a different
// way.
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

// peek returns the token that the parser reads next, or 0 at the end of the
// statement.
@[inline]
fn (mut p Parser) peek() int {
	p.look(0)
	return p.next_token()
}

// next_token returns the token that the parser reads next, like peek, but it
// does not look at the token (see look).
@[inline]
fn (mut p Parser) next_token() int {
	if p.pos < p.tokens.len {
		return p.tokens[p.pos].token
	}

	return 0
}

// peek_at returns the token that is n tokens after the next token, or 0 if
// that is after the end of the statement.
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

// accept reads the next token if it is token, and reports whether it was.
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

// syntax_error returns the error for a statement that the parser could not
// parse. The unexpected token is the furthest token that the parser looked at,
// because each way to parse the statement failed there or before it. The error
// lists the tokens that the parser expected only if the list is complete (see
// look), and has four or fewer tokens. source is the text, if the error must
// tell where it is (see describe_syntax_error).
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
		token_operator_returning { 'RETURNING' }
		token_operator_on_conflict { 'ON CONFLICT' }
		token_operator_do { 'DO' }
		token_operator_nothing { 'NOTHING' }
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

// operator_display_name returns an operator in quotes, or none if token is not
// an operator.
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
		token_operator_left_bracket { '[' }
		token_operator_right_bracket { ']' }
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
// "T241" (see features).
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
			p.returning(p.update_statement_searched()!, vsql_update_returning)!
		}
		token_insert {
			p.returning(p.insert_statement()!, vsql_insert_returning)!
		}
		token_delete {
			p.returning(p.delete_statement_searched()!, vsql_delete_returning)!
		}
		token_call {
			p.call_statement()!
		}
		token_merge {
			p.merge_statement()!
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
			} else if p.peek_at(1) == token_domain {
				p.alter_domain_statement()!
			} else {
				p.alter_table_statement()!
			}
		}
		token_vacuum {
			p.vacuum_statement()!
		}
		token_show {
			p.show_statement()!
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
			// COMMENT is not a key word.
			if p.pos < p.tokens.len && p.tokens[p.pos].is_word(p.text, 'COMMENT') {
				p.comment_statement()!
			} else {
				return unhandled()
			}
		}
	}
	// The statement must end here, so a token that is left over is the error.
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
	if token == token_value && p.is_domain_check {
		p.pos++
		return IdentifierChain{'VALUE'}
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
	character_sets  int
	type_names      int
	cast_type_names int
	sort_key_parts  int
	sort_key_starts int
	with_scopes     int
	// parsing_recursive_query is Parser.parsing_recursive_query.
	parsing_recursive_query &RecursiveQuery = unsafe { nil }
}

// mark is where the parser is (see reset).
fn (mut p Parser) mark() ParserMark {
	return ParserMark{p.pos, p.features.len, p.character_sets.len, p.type_names.len, p.cast_type_names.len, p.sort_key_parts.len, p.sort_key_starts.len, p.with_scopes.len, p.parsing_recursive_query}
}

// reset goes back to where the parser was at the mark. The parser forgets what
// it read after the mark.
fn (mut p Parser) reset(mark ParserMark) {
	p.pos = mark.pos
	p.features.trim(mark.features)
	p.character_sets.trim(mark.character_sets)
	p.type_names.trim(mark.type_names)
	p.cast_type_names.trim(mark.cast_type_names)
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
		token_collation, token_no {
			return p.set_session_collation_statement()!
		}
		else {
			// COSTS is not a key word.
			if p.pos + 1 < p.tokens.len && p.tokens[p.pos + 1].is_word(p.text, 'COSTS') {
				return p.set_costs_statement()!
			}
			// OPTIMIZATIONS is not a key word.
			if p.pos + 1 < p.tokens.len && p.tokens[p.pos + 1].is_word(p.text, 'OPTIMIZATIONS') {
				return p.set_optimizations_statement()!
			}
			// EXTENSIONS is not a key word.
			if p.pos + 1 < p.tokens.len && p.tokens[p.pos + 1].is_word(p.text, 'EXTENSIONS') {
				return p.set_extensions_statement()!
			}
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
		token_temporary {
			if p.peek_at(2) == token_schema {
				return p.schema_definition()!
			}
			if p.peek_at(2) in [token_view, token_recursive] {
				return Stmt(p.view_definition()!)
			}
			if p.peek_at(2) == token_sequence {
				return Stmt(p.sequence_generator_definition()!)
			}
			if p.peek_at(2) == token_function {
				return p.schema_function()!
			}
			if p.peek_at(2) == token_domain {
				return Stmt(p.domain_definition()!)
			}
			if p.peek_at(2) == token_collation {
				return Stmt(p.collation_definition()!)
			}
			if p.peek_at(2) == token_character {
				return Stmt(p.character_set_definition()!)
			}
			if p.peek_at(2) == token_translation {
				return Stmt(p.transliteration_definition()!)
			}
			if p.peek_at(2) == token_cast {
				return p.user_defined_cast_definition()!
			}
			return Stmt(p.table_definition()!)
		}
		token_view, token_recursive {
			return Stmt(p.view_definition()!)
		}
		token_sequence {
			return Stmt(p.sequence_generator_definition()!)
		}
		token_character {
			return Stmt(p.character_set_definition()!)
		}
		token_domain {
			return Stmt(p.domain_definition()!)
		}
		token_type {
			return Stmt(p.user_defined_type_definition()!)
		}
		token_collation {
			return Stmt(p.collation_definition()!)
		}
		token_translation {
			return Stmt(p.transliteration_definition()!)
		}
		token_cast {
			return p.user_defined_cast_definition()!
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
		token_procedure {
			return p.schema_procedure()!
		}
		token_or {
			// REPLACE is not a key word.
			if p.pos + 2 < p.tokens.len && p.tokens[p.pos + 2].is_word(p.text, 'REPLACE') {
				return p.schema_function()!
			}
			p.pos++
			p.peek()
			return unhandled()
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
		token_character {
			return p.drop_character_set_statement()!
		}
		token_domain {
			return p.drop_domain_statement()!
		}
		token_type {
			return p.drop_user_defined_type_statement()!
		}
		token_collation {
			return p.drop_collation_statement()!
		}
		token_translation {
			return p.drop_transliteration_statement()!
		}
		token_cast {
			return p.drop_user_defined_cast_statement()!
		}
		token_index {
			return p.drop_index_statement()!
		}
		token_function {
			return p.drop_routine_statement(.function)!
		}
		token_procedure {
			return p.drop_routine_statement(.procedure)!
		}
		token_specific {
			if p.peek_at(2) == token_procedure {
				return p.drop_routine_statement(.procedure)!
			}
			p.pos += 2
			p.peek()
			return unhandled()
		}
		else {
			p.pos++
			p.peek()
			return unhandled()
		}
	}
}
