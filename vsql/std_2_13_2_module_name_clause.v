module vsql

// ISO/IEC 9075-2:2023, 13.2, <module name clause>
//
// This file contains the MODULE clause, which gives the name of an SQL-client
// module and, with F461, its character set.
//
// ISO/IEC 9075-2:2023, 13.2, <module name clause>, Conformance Rules, 1

// module_name_clause reads MODULE, the optional <SQL-client module name> and
// the optional <module character set specification> (NAMES ARE, F461), and
// returns the features that it uses. vsql does not use the name, because the C
// functions have the names of the procedures. The character set is the
// character set of each <character string literal> without an introducer in
// the module (see ModuleTokens.character_set).
fn (mut t ModuleTokens) module_name_clause() ![]string {
	t.expect('MODULE')!

	// A module can be named NAMES, so NAMES is only the start of the <module
	// character set specification> if ARE comes after it.
	names_are := t.pos + 1 < t.tokens.len && t.tokens[t.pos].text.to_upper() == 'NAMES'
		&& t.tokens[t.pos + 1].text.to_upper() == 'ARE'
	if tok := t.peek() {
		if tok.kind == .delimited || (tok.text.to_upper() != 'LANGUAGE' && !names_are) {
			t.identifier('SQL-client module name')!
		}
	}

	mut features := []string{}
	if t.accept('NAMES') {
		t.expect('ARE')!
		specification := t.character_set_specification()!
		character_set := specification.type_name()
		t.character_set = if character_set == utf8_character_set_name {
			''
		} else {
			character_set
		}
		features << 'F461'
	}

	return features
}
