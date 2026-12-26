module vsql

// ISO/IEC 9075-2:2023, 21.4, <embedded SQL C program>
//
// The <host variable definition>s in a declare section of a C program with
// embedded SQL. vsql supports only these:
//
// - <C numeric variable>s.
// - <C character variable>s (char), <C VARCHAR variable>s,
//   <C NCHAR variable>s, <C NCHAR VARYING variable>s, <C CLOB variable>s and
//   <C NCLOB variable>s, without a CHARACTER SET.
// - <C BINARY variable>s, <C VARBINARY variable>s and <C BLOB variable>s.
//
// There are no locators (T041).
//
// ISO/IEC 9075-2:2023, 21.4, <embedded SQL C program>, Syntax Rules, 1 to 3

// CHostVariable is a host variable. typ is its <host parameter data type>. arg
// is the C argument that gives it to a procedure of the implied module:
//
// - For a string, the char array.
// - For a BINARY, the unsigned char array, as a char array.
// - For all other types, the address of the variable.
struct CHostVariable {
	typ string
	arg string
}

// c_declare_section reads the <C variable definition>s of a declare section,
// and returns the C that replaces it. In this C, VARCHAR, NCHAR and NCHAR
// VARYING are char. The length of a char array (but not SQLSTATE, which is
// always char SQLSTATE[6]) becomes the length times k, the maximum octets in a
// UTF-8 character. character_set is true if a definition has a <character set
// specification> (F461). names is the character set of an <embedded character
// set declaration> in the declare section, or an empty name if there is none.
//
// ISO/IEC 9075-2:2023, 21.4, <embedded SQL C program>, Syntax Rules, 5.a, 5.c, 5.d and 5.e
fn c_declare_section(text string, mut variables map[string]CHostVariable) !(string, bool, CharacterSetName) {
	mut character_set := false
	mut names := CharacterSetName{}
	for definition in remove_c_comments(text).split(';') {
		if definition.trim_space() == '' {
			continue
		}
		// The <embedded character set declaration> is not a host variable.
		words := definition.fields()
		if words.len >= 2 && words[0].to_upper() == 'CHARACTER' && words[1].to_upper() == 'SET' {
			names, _ = character_set_words(words, 2)!
			character_set = true
			continue
		}
		character_set = c_variable_definition(definition, mut variables)! || character_set
	}

	// The length is the first brackets of a declarator, which are not in a
	// <C initial value>. c_variable_definition checks the length.
	mut c := ''
	mut i := 0
	mut word := ''
	mut depth := 0
	mut initial := false
	cs := text.runes()
	for i < cs.len {
		mut j := i + 1
		if is_identifier_char(cs[i], false) {
			for j < cs.len && is_identifier_char(cs[j], true) {
				j++
			}
			word = cs[i..j].string()

			// Replace a <C BINARY variable>, <C VARBINARY variable>,
			// <C CLOB variable>, <C NCLOB variable> or <C BLOB variable> up to
			// its semicolon. Keep the same number of lines.
			if word.to_upper() == 'SQL' && depth == 0 && !initial {
				end := c_definition_end(cs, i)
				definition := cs[i..end].string()
				c += c_binary_definition(remove_c_comments(definition))! +
					'\n'.repeat(definition.count('\n'))
				i = end
				continue
			}

			// Remove the <character set specification> of a host variable
			// definition, which is not in the C. Keep the same number of lines.
			if word.to_upper() == 'CHARACTER' && depth == 0 && !initial {
				end := c_character_set_end(cs, i)
				if end > 0 {
					c += '\n'.repeat(cs[i..end].string().count('\n'))
					i = end
					continue
				}
			}

			// Remove the VARYING of an NCHAR VARYING (see c_nchar_varying).
			if word.to_upper() == 'NCHAR' && depth == 0 && !initial {
				j = c_nchar_varying(cs, j)
			}

			// VARCHAR and NCHAR can be in any case.
			//
			// ISO/IEC 9075-2:2023, 21.4, <embedded SQL C program>, Syntax Rules, 7
			c += if word.to_upper() in ['VARCHAR', 'NCHAR'] { 'char' } else { word }
		} else if cs[i] == `[` && depth == 0 && !initial && word != 'SQLSTATE' {
			j = i + cs[i..].index(`]`) + 1
			c += '[${cs[i + 1..j - 1].string().trim_space().int() * max_utf8_octets}]'
		} else {
			j = skip_c_token(cs, i)
			match cs[i] {
				`(`, `[`, `{` { depth++ }
				`)`, `]`, `}` { depth-- }
				`=` { initial = initial || depth == 0 }
				`,`, `;` { initial = initial && depth > 0 }
				else {}
			}
			c += cs[i..j].string()
		}
		i = j
	}

	return c, character_set, names
}

// character_set_words reads a <character set name> from words[i..], which are
// the words of a C declaration, and returns it and the position after it. The
// name is [ schema <period> ] <SQL language identifier>.
fn character_set_words(words []string, i int) !(CharacterSetName, int) {
	mut parts := []string{}
	mut j := i
	for {
		if j >= words.len {
			return sqlstate_42601('expected character set name')
		}
		parts << words[j]
		j++
		if parts.len == 3 || j >= words.len || words[j] != '.' {
			break
		}
	}
	name := check_predefined_character_set(character_set_from_text(parts.join(''))!)!

	return name, j
}

// c_character_set removes the <character set specification> at the start of
// text, which is the words of a C declaration after its data type, if there is
// one. It returns the rest of the text, and true if there was one. The
// character set is not in the C, so it is only checked.
fn c_character_set(text string) !(string, bool) {
	words := text.fields()
	if words.len < 2 || words[0].to_upper() != 'CHARACTER' || words[1].to_upper() != 'SET' {
		// A copy, because the result must not be an alias of text.
		return text.clone(), false
	}
	_, n := character_set_words(words, 2)!

	// Remove the first n words, which are CHARACTER, SET and the name.
	mut i := 0
	for _ in 0 .. n {
		for i < text.len && text[i] in [` `, `\t`, `\n`, `\r`, `\f`, `\v`] {
			i++
		}
		for i < text.len && text[i] !in [` `, `\t`, `\n`, `\r`, `\f`, `\v`] {
			i++
		}
	}

	return text[i..].clone(), true
}

// c_character_set_end returns the position after the <character set
// specification> "CHARACTER SET <name>" at cs[i] (which is the CHARACTER).
// If SET is not after the CHARACTER, it returns 0. An example is a C variable
// named character. c_variable_definition has already checked the name.
fn c_character_set_end(cs []rune, i int) int {
	mut j := i
	for j < cs.len && is_identifier_char(cs[j], true) {
		j++
	}
	j = skip_c_space(cs, j)
	mut k := j
	for k < cs.len && is_identifier_char(cs[k], true) {
		k++
	}
	if cs[j..k].string().to_upper() != 'SET' {
		return 0
	}
	j = skip_c_space(cs, k)
	mut parts := 1
	for {
		if j < cs.len && cs[j] == `"` {
			j++
			for j < cs.len && cs[j] != `"` {
				j++
			}
			if j < cs.len {
				j++
			}
		} else {
			for j < cs.len && is_identifier_char(cs[j], true) {
				j++
			}
		}
		k = skip_c_space(cs, j)
		if parts == 3 || k >= cs.len || cs[k] != `.` {
			break
		}
		parts++
		j = skip_c_space(cs, k + 1)
	}

	return j
}

// c_nchar_varying returns the position after the VARYING of an NCHAR VARYING,
// when VARYING and then an identifier come after NCHAR (which ends at cs[i]).
// If not, it returns i.
fn c_nchar_varying(cs []rune, i int) int {
	mut j := skip_c_space(cs, i)
	mut k := j
	for k < cs.len && is_identifier_char(cs[k], true) {
		k++
	}
	if cs[j..k].string().to_upper() != 'VARYING' {
		return i
	}
	j = skip_c_space(cs, k)
	if j == cs.len || !is_identifier_char(cs[j], false) {
		return i
	}

	return k
}

// skip_c_space returns the position of the first character from cs[i] that is
// not white space and not in a comment.
fn skip_c_space(cs []rune, i int) int {
	mut j := i
	for j < cs.len {
		if cs[j] in [` `, `\t`, `\n`, `\r`, `\f`, `\v`] {
			j++
		} else if cs[j] == `/` && j + 1 < cs.len && cs[j + 1] in [`/`, `*`] {
			j = skip_c_token(cs, j)
		} else {
			break
		}
	}

	return j
}

// c_definition_end returns the position of the semicolon at the end of the
// <C variable definition> at cs[i] (or the end of cs).
fn c_definition_end(cs []rune, i int) int {
	mut j := i
	for j < cs.len && cs[j] != `;` {
		j = skip_c_token(cs, j)
	}

	return j
}

// c_binary_definition returns the C that replaces a <C BINARY variable>, a
// <C VARBINARY variable>, a <C CLOB variable>, a <C NCLOB variable> or a
// <C BLOB variable> (without the semicolon). Each <C host identifier> has its
// own struct for a VARBINARY, CLOB, NCLOB or BLOB. The data portion of a
// CLOB(L) or NCLOB(L) has L*k octets.
//
// ISO/IEC 9075-2:2023, 21.4, <embedded SQL C program>, Syntax Rules, 5.f, 5.g, 5.h and 5.i
fn c_binary_definition(definition string) !string {
	typ, length, declarators, _ := c_binary_type(definition)!
	octets := if typ in ['CLOB', 'NCLOB'] { length * max_utf8_octets } else { length }
	mut c := []string{}
	for declarator in declarators {
		name := declarator.all_before('=').trim_space()
		initial := if declarator.contains('=') { ' =${declarator.all_after('=')}' } else { '' }
		c << if typ == 'BINARY' {
			'${name}[${length}]${initial}'
		} else {
			'struct { long ${name}_reserved; unsigned long ${name}_length; char ${name}_data[${octets}]; } ${name}${initial}'
		}
	}

	return if typ == 'BINARY' { 'unsigned char ${c.join(', ')}' } else { c.join('; ') }
}

// c_binary_type reads the type (BINARY, VARBINARY, CLOB, NCLOB or BLOB), the
// length and the declarators of a <C BINARY variable>, <C VARBINARY variable>,
// <C CLOB variable>, <C NCLOB variable> or <C BLOB variable>. The definition
// is "SQL TYPE IS BINARY ( L )" (or a different type), then one or more
// <C host identifier>s, each with an optional <C initial value>. The length of
// a CLOB, NCLOB or BLOB is a number, without K, M or G. character_set is true
// if there is a <character set specification> after the type.
//
// ISO/IEC 9075-2:2023, 21.4, <embedded SQL C program>, Syntax Rules, 4.c.i and 4.c.ii
fn c_binary_type(definition string) !(string, int, []string, bool) {
	words := definition.replace('(', ' ( ').replace(')', ' ) ').fields()
	if words.len < 8 || words[..3].map(it.to_upper()) != ['SQL', 'TYPE', 'IS']
		|| words[3].to_upper() !in ['BINARY', 'VARBINARY', 'CLOB', 'NCLOB', 'BLOB'] || words[4] != '(' || words[6] != ')'
		|| words[5].int() < 1 || words[5].int().str() != words[5] {
		return sqlstate_42601('unsupported host variable definition: ${definition.trim_space()}')
	}
	rest, character_set := c_character_set(definition.all_after(')'))!
	declarators := split_c_declarators(rest)
	for declarator in declarators {
		name := declarator.all_before('=').trim_space()
		if name == '' || !name.runes().all(is_identifier_char(it, true))
			|| !is_identifier_char(name.runes()[0], false) {
			return sqlstate_42601('unsupported host variable definition: ${definition.trim_space()}')
		}
	}

	return words[3].to_upper(), words[5].int(), declarators, character_set
}

// skip_c_token returns the position after the C comment, string literal or
// character constant that starts at cs[i]. If none starts there, it returns
// the position after cs[i].
fn skip_c_token(cs []rune, i int) int {
	mut j := i + 1
	if cs[i] == `/` && j < cs.len && cs[j] == `/` {
		for j < cs.len && cs[j] != `\n` {
			j++
		}
		return j
	}
	if cs[i] == `/` && j < cs.len && cs[j] == `*` {
		j += 2
		for j < cs.len && !(cs[j - 1] == `*` && cs[j] == `/`) {
			j++
		}
	} else if cs[i] == `"` || cs[i] == `'` {
		for j < cs.len && cs[j] != cs[i] {
			j += if cs[j] == `\\` { 2 } else { 1 }
		}
	} else {
		return j
	}

	return if j < cs.len { j + 1 } else { cs.len }
}

// c_variable_definition reads a <C variable definition> (without the
// semicolon). A <C initial value> is the C after the "=", which the C compiler
// checks. It returns true if there is a <character set specification> (F461).
//
// ISO/IEC 9075-2:2023, 21.4, <embedded SQL C program>, Syntax Rules, 6
fn c_variable_definition(definition string, mut variables map[string]CHostVariable) !bool {
	mut words := definition.fields()
	for words.len > 0 && words[0] in ['auto', 'extern', 'static', 'const', 'volatile'] {
		words.delete(0)
	}

	// The <host parameter data type> of a BINARY, VARBINARY, CLOB, NCLOB or
	// BLOB. It is a host parameter of the implied module, which needs T021,
	// T046 (and F421 for an NCLOB) or T045 (see parameter_features).
	//
	// ISO/IEC 9075-2:2023, 21.4, <embedded SQL C program>, Syntax Rules, 4.b.i, 4.b.ii, 4.b.v, 4.c.i, 4.c.ii and 4.c.iii
	// ISO/IEC 9075-2:2023, 21.4, <embedded SQL C program>, Conformance Rules, 7, 8, 12 and 13
	if words.len > 0 && words[0].to_upper() == 'SQL' {
		typ, length, declarators, character_set := c_binary_type(words.join(' '))!
		for declarator in declarators {
			name := declarator.all_before('=').trim_space()
			check_new_c_host_variable(variables, name)!
			variables[name] = CHostVariable{
				typ: match typ {
					'BINARY' { 'BINARY(${length})' }
					'VARBINARY' { 'BINARY VARYING(${length})' }
					'CLOB' { 'CHARACTER LARGE OBJECT(${length})' }
					'NCLOB' { 'NATIONAL CHARACTER LARGE OBJECT(${length})' }
					else { 'BINARY LARGE OBJECT(${length})' }
				}
				arg: if typ == 'BINARY' { '(char *)${name}' } else { '&${name}' }
			}
		}
		return character_set
	}
	mut c_type := if words.len > 0 { words[0] } else { '' }
	mut type_words := 1
	if c_type == 'long' && words.len > 1 && words[1] == 'long' {
		c_type = 'long long'
		type_words = 2
	}
	if c_type.to_upper() in ['VARCHAR', 'NCHAR'] {
		c_type = c_type.to_upper()
	}
	// The same as c_nchar_varying, for the words without comments.
	if c_type == 'NCHAR' && words.len > 2 && words[1].to_upper() == 'VARYING'
		&& is_identifier_char(words[2].runes()[0], false) {
		c_type = 'NCHAR VARYING'
		type_words = 2
	}

	// The <host parameter data type> of each type. An NCHAR or NCHAR VARYING
	// is a host parameter of the implied module, which needs F421 (see
	// parameter_features).
	//
	// ISO/IEC 9075-2:2023, 21.4, <embedded SQL C program>, Syntax Rules, 4.a.i to 4.a.v
	// ISO/IEC 9075-2:2023, 21.4, <embedded SQL C program>, Syntax Rules, 4.b.i and 4.b.ii
	sql_type := match c_type {
		'long long' { 'BIGINT' }
		'long' { 'INTEGER' }
		'short' { 'SMALLINT' }
		'float' { 'REAL' }
		'double' { 'DOUBLE PRECISION' }
		'char' { 'CHARACTER' }
		'VARCHAR' { 'CHARACTER VARYING' }
		'NCHAR' { 'NATIONAL CHARACTER' }
		'NCHAR VARYING' { 'NATIONAL CHARACTER VARYING' }
		else {
			return sqlstate_42601('unsupported host variable definition: ${definition.trim_space()}')
		}
	}
	is_array := c_type in ['char', 'VARCHAR', 'NCHAR', 'NCHAR VARYING']
	declarators, character_set := c_character_set(words[type_words..].join(' '))!

	for declarator in split_c_declarators(declarators) {
		name_and_length := declarator.all_before('=').trim_space()
		name := name_and_length.all_before('[').trim_space()
		length := name_and_length.all_after('[').all_before(']').trim_space()
		if name == '' || !name.runes().all(is_identifier_char(it, true))
			|| !is_identifier_char(name.runes()[0], false) {
			return sqlstate_42601('unsupported host variable definition: ${definition.trim_space()}')
		}
		check_new_c_host_variable(variables, name)!

		// A string has a terminating null character, so the length is one less
		// than the array.
		//
		// ISO/IEC 9075-2:2023, 21.4, <embedded SQL C program>, Syntax Rules, 4.b.iii and 4.b.iv
		if is_array != name_and_length.contains('[') || (is_array && length.int() < 2) {
			return sqlstate_42601('host variable ${name} must be ${if is_array {
				'an array of at least 2 characters'
			} else {
				'a number, not an array'
			}}')
		}
		// ISO/IEC 9075-2:2023, 13.3, <externally-invoked procedure>, Syntax Rules, 11.a
		if name == 'SQLSTATE' && !(c_type == 'char' && length.int() == 6) {
			return sqlstate_42601('SQLSTATE must be char SQLSTATE[6]')
		}

		variables[name] = CHostVariable{
			typ: if is_array { '${sql_type}(${length.int() - 1})' } else { sql_type }
			arg: if is_array { name } else { '&${name}' }
		}
	}

	return character_set
}

// check_new_c_host_variable returns an error if the program already defines a
// host variable with the name.
//
// ISO/IEC 9075-2:2023, 21.1, <embedded SQL host program>, Syntax Rules, 16
fn check_new_c_host_variable(variables map[string]CHostVariable, name string) ! {
	if name in variables {
		return sqlstate_42601('host variable ${name} is defined more than once')
	}
}

// split_c_declarators splits the declarators of a definition at each comma
// that is not in brackets, braces, parentheses or a string.
fn split_c_declarators(text string) []string {
	mut parts := []string{}
	mut depth := 0
	mut quote := rune(0)
	mut start := 0
	cs := text.runes()
	for i, c in cs {
		if quote != 0 {
			if c == quote && cs[i - 1] != `\\` {
				quote = 0
			}
		} else if c == `"` || c == `'` {
			quote = c
		} else if c in [`(`, `[`, `{`] {
			depth++
		} else if c in [`)`, `]`, `}`] {
			depth--
		} else if c == `,` && depth == 0 {
			parts << cs[start..i].string()
			start = i + 1
		}
	}
	parts << cs[start..].string()

	return parts
}

// remove_c_comments replaces each C comment with a space.
fn remove_c_comments(text string) string {
	mut s := ''
	mut i := 0
	cs := text.runes()
	for i < cs.len {
		if i + 1 < cs.len && cs[i] == `/` && cs[i + 1] == `/` {
			for i < cs.len && cs[i] != `\n` {
				i++
			}
			s += ' '
		} else if i + 1 < cs.len && cs[i] == `/` && cs[i + 1] == `*` {
			i += 2
			for i + 1 < cs.len && !(cs[i] == `*` && cs[i + 1] == `/`) {
				i++
			}
			i += 2
			s += ' '
		} else {
			s += cs[i].str()
			i++
		}
	}

	return s
}
