module vsql

// lexer_test.v tests what the SQL tests can't: a statement that isn't valid
// UTF-8, which can't be in a test file.

// A byte that isn't part of a valid UTF-8 character is U+FFFD, the same as
// decoding the statement into runes.
fn test_lexer_invalid_utf8() ! {
	mut db := open(':memory:')!

	mut result := db.query("SELECT 'a\xffb' AS x")!
	assert (result.next() or { return error('no rows') }).get_string('X')! == 'a�b'

	result = db.query('SELECT 1 AS "a\xffb"')!
	assert result.columns[0].name.sub_entity_name == 'a�b'

	// A byte that isn't valid is still one character of the position.
	if _ := db.query("SELECT 'a\xffb' 1") {
		assert false
	} else {
		assert err.msg().contains('column 14 near "SELECT \'a�b\' 1"')
	}

	if _ := db.query("SELECT 'a\xff") {
		assert false
	} else {
		assert err.msg() == "syntax error: unterminated string: 'a�"
	}
}

// keyword_token finds every name that the grammar has, in any case, and nothing
// else.
fn test_lexer_keyword_token() {
	for pos, name in yy_toknames {
		if name.starts_with('OPERATOR_') || name.starts_with('LITERAL_') {
			continue
		}
		// A name such as $end or error isn't a word of the grammar.
		if name.to_upper() != name {
			continue
		}
		assert keyword_token(name, 0, name.len) == pos + 57343
		lower := name.to_lower()
		assert keyword_token(lower, 0, lower.len) == pos + 57343
	}
	assert keyword_token('xSELECTx', 1, 7) == token_select
	assert keyword_token('SELEC', 0, 5) == 0
	assert keyword_token('SELECTS', 0, 7) == 0
	assert keyword_token('', 0, 0) == 0
}
