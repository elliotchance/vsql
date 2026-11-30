// parser.v is the hand-written recursive-descent parser, which is replacing
// the LALR parser that's generated from the grammar (vsql/*.y). Each production
// that it has is a method of Parser, named after the production, in the file
// of the production (such as Parser.commit_statement in
// std_2_17_7_commit_statement.v).
//
// The statements that it doesn't have yet are parsed by the LALR parser (see
// parse_statement), which also describes a syntax error. Every statement that
// the SQL tests parse with it is also parsed by the LALR parser, and they must
// be the same (see check_parsers).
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
	// features are the features outside of Core SQL that the statement uses
	// (see flag).
	features []string
}

// A ParseUnhandled is returned by a Parser for a statement that it doesn't
// handle yet, or that is a syntax error, so that the LALR parser is used
// instead (see parse_statement).
struct ParseUnhandled {
	Error
}

// rd_parse_statement parses the tokens of a statement (see Parser), and also
// returns the features outside of Core SQL that it uses. It's none if the
// parser doesn't handle the statement, or it's a syntax error (or an error from
// a name, such as an identifier that's too long), so that the LALR parser
// parses it instead, which gives the same error.
fn rd_parse_statement(tokens []Token, text string) ?(Stmt, []string) {
	mut p := Parser{
		tokens: tokens
		text:   text
	}
	stmt := p.start() or { return none }

	return stmt, p.features
}

// unhandled is the error for a statement that the parser can't parse (see
// ParseUnhandled).
fn unhandled() IError {
	return ParseUnhandled{}
}

// peek is the token that's read next, or 0 at the end of the statement.
@[inline]
fn (p &Parser) peek() int {
	if p.pos < p.tokens.len {
		return p.tokens[p.pos].token
	}

	return 0
}

// peek_at is the token n tokens after the one that's read next, or 0 if that's
// after the end of the statement.
@[inline]
fn (p &Parser) peek_at(n int) int {
	if p.pos + n < p.tokens.len {
		return p.tokens[p.pos + n].token
	}

	return 0
}

// accept reads the next token if it's token, and reports whether it was.
@[inline]
fn (mut p Parser) accept(token int) bool {
	if p.peek() == token {
		p.pos++
		return true
	}

	return false
}

// expect reads the next token, which must be token.
@[inline]
fn (mut p Parser) expect(token int) ! {
	if p.peek() != token {
		return unhandled()
	}
	p.pos++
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
		token_select {
			p.cursor_specification()!
		}
		token_set {
			if p.peek_at(1) == token_transaction
				|| (p.peek_at(1) == token_local && p.peek_at(2) == token_transaction) {
				p.set_transaction_statement()!
			} else {
				return unhandled()
			}
		}
		else {
			return unhandled()
		}
	}
	if p.pos != p.tokens.len {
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
		return IdentifierChain{yy_toknames[token - 57343]}
	}

	return unhandled()
}

// non_reserved_words is true for the token of each <non-reserved word>, by its
// position in yy_toknames.
const non_reserved_words = new_non_reserved_words()

fn new_non_reserved_words() []bool {
	mut words := []bool{len: yy_toknames.len}
	for name in grammar_non_reserved_words() {
		words[keyword_token(name, 0, name.len) - 57343] = true
	}

	return words
}

// is_non_reserved_word reports whether token is a <non-reserved word>, which
// can also be a name.
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>
@[inline]
fn is_non_reserved_word(token int) bool {
	i := token - 57343
	return i >= 0 && i < non_reserved_words.len && non_reserved_words[i]
}
