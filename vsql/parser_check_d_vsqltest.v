module vsql

// parser_check_d_vsqltest.v checks the hand-written parser (see parser.v)
// against the LALR parser, for every statement that's parsed by the tests. It's
// only compiled with "-d vsqltest" (see testing_d_vsqltest.v), so it's left out
// of the coverage.

// check_parsers panics unless the LALR parser parses the tokens into the same
// statement, with the same features, as the hand-written parser did. The
// statements are compared by their str(), which has every field of every node.
// The features are compared without their order or duplicates, the same as
// they're used (see unique_features).
fn check_parsers(stmt Stmt, features []string, tokens []Token, text string) {
	mut stack := []YYSymType{}
	lalr_stmt, lalr_features := lalr_parse_statement(tokens, text, '', mut stack) or {
		panic('the hand-written parser parsed a statement that the LALR parser did not (${err}): ${text}')
	}
	want := '${lalr_stmt}'
	got := '${stmt}'
	if got != want {
		panic('the parsers made different statements for: ${text}\n${first_difference(want, got)}')
	}
	got_features := unique_features(features, ...token_features(tokens))
	want_features := unique_features(lalr_features)
	if got_features != want_features {
		panic('the parsers found different features for: ${text}\nLALR: ${want_features}\nhand-written: ${got_features}')
	}
}

// first_difference is the lines around the first line that's different in the
// str() of the statements.
fn first_difference(want string, got string) string {
	want_lines := want.split_into_lines()
	got_lines := got.split_into_lines()
	mut i := 0
	for i < want_lines.len && i < got_lines.len && want_lines[i] == got_lines[i] {
		i++
	}
	start := if i > 8 { i - 8 } else { 0 }

	return 'LALR:\n${want_lines#[start..i + 4].join('\n')}\nhand-written:\n${got_lines#[start..i + 4].join('\n')}'
}
