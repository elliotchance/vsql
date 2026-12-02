module vsql

// lexer_test.v tests what the SQL tests cannot: a statement that is not valid
// UTF-8, which a test file cannot contain.

// A byte that is not a part of a valid UTF-8 character is U+FFFD, the same as
// when you decode the statement into runes.
fn test_lexer_invalid_utf8() ! {
	mut db := open(':memory:')!

	mut result := db.query("SELECT 'a\xffb' AS x")!
	assert (result.next() or { return error('no rows') }).get_string('X')! == 'a�b'

	result = db.query('SELECT 1 AS "a\xffb"')!
	assert result.columns[0].name.sub_entity_name == 'a�b'

	// A byte that is not valid is still one character of the position.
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

// keyword_token finds every key word, in any case, and nothing else.
fn test_lexer_keyword_token() {
	for pos, name in token_labels {
		// The end of the statement (0) has no name.
		if name == '' || name.starts_with('OPERATOR_') || name.starts_with('LITERAL_') {
			continue
		}
		assert keyword_token(name, 0, name.len) == pos
		lower := name.to_lower()
		assert keyword_token(lower, 0, lower.len) == pos
	}
	assert keyword_token('xSELECTx', 1, 7) == token_select
	assert keyword_token('SELEC', 0, 5) == 0
	assert keyword_token('SELECTS', 0, 7) == 0
	assert keyword_token('', 0, 0) == 0
}
