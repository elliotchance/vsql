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

// is_identifier_char accepts the Unicode categories of an <identifier start>
// and an <identifier extend>.
fn test_lexer_identifier_char() {
	// An ASCII letter is a start, and a digit or an underscore is an extend.
	assert is_identifier_char(`a`, false)
	assert is_identifier_char(`Z`, true)
	assert !is_identifier_char(`0`, false)
	assert is_identifier_char(`0`, true)
	// An underscore is an <identifier extend>, but vsql also lets it be first.
	assert is_identifier_char(`_`, false)
	assert is_identifier_char(`_`, true)

	// U+00FC is Ll, U+0663 is Nd, U+0300 is Mn and U+00B7 is its own extend.
	// U+200B is a format character, which is not an <identifier extend>.
	assert is_identifier_char(rune(0xfc), false)
	assert is_identifier_char(rune(0xfc), true)
	assert !is_identifier_char(rune(0x663), false)
	assert is_identifier_char(rune(0x663), true)
	assert !is_identifier_char(rune(0x300), false)
	assert is_identifier_char(rune(0x300), true)
	assert !is_identifier_char(rune(0xb7), false)
	assert is_identifier_char(rune(0xb7), true)
	assert !is_identifier_char(rune(0x200b), false)
	assert !is_identifier_char(rune(0x200b), true)

	// U+1F418 is So, so it cannot be in an identifier.
	assert !is_identifier_char(rune(0x1f418), false)
	assert !is_identifier_char(rune(0x1f418), true)
}

// A regular identifier can have a Unicode letter and the characters of an
// <identifier extend>. Key word matching stays ASCII.
fn test_lexer_unicode_identifier() ! {
	sql := 'SELECT aü3_ FROM foo'
	tokens := tokenize(sql)!
	assert tokens.len == 4
	assert tokens[0].token == token_select
	assert tokens[1].token == token_literal_identifier
	assert tokens[1].identifier(sql) == 'aü3_'
	assert tokens[2].token == token_from
	assert tokens[3].identifier(sql) == 'foo'
}

// A character that is not an <identifier start> or an <identifier extend> is
// an error, not ignored.
fn test_lexer_identifier_invalid_character() {
	if _ := tokenize('SELECT \u0300x') {
		assert false
	} else {
		assert err.msg().starts_with('syntax error: invalid character:')
	}
	if _ := tokenize('SELECT 🐘') {
		assert false
	} else {
		assert err.msg() == 'syntax error: invalid character: 🐘'
	}
}

// The case-normal form of an identifier is its Unicode upper case form, in
// NFC.
fn test_upper_case_identifier() {
	assert upper_case_identifier('foo') == 'FOO'
	assert upper_case_identifier('ä') == 'Ä'
	assert upper_case_identifier('Ä') == 'Ä'
	assert upper_case_identifier('a' + rune(0x308).str()) == 'Ä'
}

// The case mapping can make an identifier longer. The name as written and its
// case-normal form must both have 128 or fewer characters.
fn test_split_identifier_parts_length() {
	// ß is "SS", so 64 ß is 128 characters in its case-normal form.
	parts := split_identifier_parts('ß'.repeat(64)) or { panic(err) }
	assert parts == ['S'.repeat(128)]

	// 65 ß is 130 characters in its case-normal form, which is too long. The
	// error shows the name as written.
	split_identifier_parts('ß'.repeat(65)) or {
		assert err.msg() == 'syntax error: identifier is longer than 128 characters: ${'ß'.repeat(65)}'
		return
	}
	assert false
}
