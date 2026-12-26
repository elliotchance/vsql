module vsql

import strings

// ISO/IEC 9075-2:2023, 10.5, <character set specification>
//
// This file contains a <character set specification>, which names a character
// set (and, with F690, a collation of it).
//
// vsql has four character sets, all in the INFORMATION_SCHEMA (see
// std_11_5_12_character_sets.v):
//
// - UTF8, whose repertoire is UCS and whose form of use is UTF8. It is the
//   character set of every value, and the default of every schema and of every
//   SQL-session.
// - SQL_CHARACTER, the <standard character set name> of the SQL language. Its
//   repertoire is fixed: the <SQL language character>s (5.2).
// - SQL_TEXT and SQL_IDENTIFIER, the <implementation-defined character set
//   name>s of character string literals and of identifiers. vsql implements
//   both with the same repertoire and form of use as UTF8.
//
// CREATE CHARACTER SET makes a copy of one of them with a new name in a
// different schema (see CharacterSet).
//
// ISO/IEC 9075-2:2023, 10.5, <character set specification>, Syntax Rules, 1-6
// ISO/IEC 9075-2:2023, 10.5, <character set specification>, General Rules, 1-5
// ISO/IEC 9075-2:2023, 10.5, <character set specification>, Conformance Rules, 1

// utf8_character_set_name is the name of the character set of every value.
const utf8_character_set_name = 'UTF8'

// sql_character_set_name is the <standard character set name> of the SQL
// language (10.5, Syntax Rule 3).
const sql_character_set_name = 'SQL_CHARACTER'

// sql_text_character_set_name and sql_identifier_character_set_name are the
// <implementation-defined character set name>s of character string literals
// and of identifiers (10.5, Syntax Rule 4).
const sql_text_character_set_name = 'SQL_TEXT'
const sql_identifier_character_set_name = 'SQL_IDENTIFIER'

// character_set_names are the names of the character sets of vsql.
const character_set_names = [utf8_character_set_name, sql_character_set_name,
	sql_text_character_set_name, sql_identifier_character_set_name]

// CharacterSetName is a <character set name>: the name of a character set, and
// the schema of that name. The schema is INFORMATION_SCHEMA if the name does
// not have one (5.4, Syntax Rule 12.a). An empty name is no character set
// specification at all (see character_set_clause).
struct CharacterSetName {
	schema string
	name   string
}

// str is the name with its schema, such as INFORMATION_SCHEMA.UTF8. It is not
// for an empty name.
fn (c CharacterSetName) str() string {
	return '${c.schema}.${c.name}'
}

// is_predefined is true for a character set in the INFORMATION_SCHEMA, which
// is one of character_set_names. A character set in a different schema is a
// copy that CREATE CHARACTER SET created (see CharacterSet).
fn (c CharacterSetName) is_predefined() bool {
	return c.schema == information_schema_name
}

// type_name is the name as Type.character_set has it. A predefined character
// set has only its name, such as UTF8. A different one has its delimited
// schema, such as "PUBLIC".LATIN. The parser reads it as the same name.
fn (c CharacterSetName) type_name() string {
	if c.is_predefined() {
		// A copy, because the caller frees the result and c.
		return c.name.clone()
	}

	return '${delimit_identifier(c.schema)}.${c.name}'
}

// type_character_set is the name of the character set of Type.character_set
// (see type_name). An empty name is UTF8.
fn type_character_set(name string) CharacterSetName {
	if !name.starts_with('"') {
		return CharacterSetName{
			schema: information_schema_name
			// A copy, because the caller frees the result and name.
			name:   if name == '' { utf8_character_set_name } else { name.clone() }
		}
	}

	// The name is an <SQL language identifier>, so the last period is the one
	// after the schema.
	period := name.last_index_u8(`.`)

	return CharacterSetName{
		schema: name[1..period - 1].replace('""', '"')
		name:   name[period + 1..]
	}
}

// check_character_set_name returns the standard error for a name in the
// INFORMATION_SCHEMA that is not a character set of vsql. The schema of a name
// without one is INFORMATION_SCHEMA (5.4, Syntax Rule 12.a). A name in a
// different schema is checked when the statement executes (see
// Connection.check_character_sets).
fn check_character_set_name(schema string, name string) ! {
	if (schema == '' || schema == information_schema_name) && name !in character_set_names {
		return sqlstate_2c000(if schema == '' { name } else { '${schema}.${name}' })
	}
}

// character_set returns the character set that CREATE CHARACTER SET created
// in the current catalog, or an error if there is no such character set
// (2C000). name is not in the INFORMATION_SCHEMA.
fn (mut conn Connection) character_set(name CharacterSetName) !CharacterSet {
	// vsql reads the file only in a read connection. It can be in a different
	// read or write connection (see open_read_connection).
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	return conn.catalog().storage.character_set(Identifier{
		catalog_name: conn.current_catalog
		schema_name:  name.schema
		entity_name:  name.name
	})!
}

// check_character_sets returns an error (2C000) if a character set that a
// statement names, and that is not in the INFORMATION_SCHEMA, does not exist.
// The parser does not know which character sets exist, so this is when the
// statement executes.
//
// ISO/IEC 9075-2:2023, 10.5, <character set specification>, Syntax Rules, 1
fn (mut conn Connection) check_character_sets(names []CharacterSetName) ! {
	for name in names {
		conn.character_set(name)!
	}
}

// is_sql_character is true if c is in the repertoire of SQL_CHARACTER: a
// <simple Latin letter>, a <digit> or an <SQL special character>.
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Syntax Rules, 1 to 3
fn is_sql_character(c rune) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`)
		|| c in [` `, `"`, `%`, `&`, `'`, `(`, `)`, `*`, `+`, `,`, `-`, `.`, `/`, `:`, `;`, `<`,
			`=`, `>`, `?`, `[`, `]`, `^`, `_`, `|`, `{`, `}`, `~`]
}

// check_character_set_characters returns an error (22021) if s has a character
// that is not in the repertoire of the character set name (in the
// INFORMATION_SCHEMA). SQL_CHARACTER is the only character set of vsql with a
// repertoire that is not UCS.
//
// ISO/IEC 9075-2:2023, 10.5, <character set specification>, General Rules, 3
fn check_character_set_characters(name string, s string) ! {
	if name != sql_character_set_name {
		return
	}
	for c in s.runes() {
		if !is_sql_character(c) {
			// Not a format in the interpolation, because -autofree does not free
			// its text.
			mut sb := strings.new_builder(64)
			sb.write_string('U+')
			write_hex4(mut sb, u32(c))
			sb.write_string(' is not a character of ')
			sb.write_string(information_schema_name)
			sb.write_string('.')
			sb.write_string(name)
			msg := sb.str()
			return sqlstate_22021(msg)
		}
	}
}

// character_set_specification is a <character set specification> in SQL. Its
// <character set name> is [ <schema name> <period> ] <SQL language identifier>.
//
// ISO/IEC 9075-2:2023, 10.5, <character set specification>
fn (mut p Parser) character_set_specification() !CharacterSetName {
	mut parts := []string{}
	for {
		parts << p.identifier()!.identifier
		if parts.len == 3 || !p.accept(token_operator_period) {
			break
		}
	}

	name := character_set_name_from_parts(parts)!
	if !name.is_predefined() {
		p.character_sets << name
	}

	return name
}

// character_set_name_from_parts returns the <character set name> of parts, which
// are each written as in SQL (a delimited identifier has its quotes).
fn character_set_name_from_parts(parts []string) !CharacterSetName {
	// A local, because -autofree does not free a call result that is an
	// argument of a call that returns an error.
	names := character_set_name_parts(parts)!
	return new_character_set_name(names)!
}

// character_set_name_parts are the names of the parts of a <character set
// name>, which are each written as in SQL (a delimited identifier has its
// quotes). The last part must be an <SQL language identifier>.
fn character_set_name_parts(parts []string) ![]string {
	// A local, because -autofree does not free a call result that is an
	// argument of a call that returns an error.
	last := parts.last()
	check_sql_language_identifier(last)!
	mut names := []string{}
	for part in parts {
		normal := split_identifier_parts(part)!
		if normal.len != 1 {
			return sqlstate_42602('invalid identifier: ${part}')
		}
		names << normal[0]
	}

	return names
}

// check_sql_language_identifier returns a syntax error if name, as it is
// written, is not an <SQL language identifier>. That is a <simple Latin letter>
// followed by fewer than 128 simple Latin letters, digits and underscores. So
// the name of a character set cannot be a delimited identifier, but its schema
// can. A reserved word is not an identifier, so it cannot be one either.
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Syntax Rules, 1 to 3
fn check_sql_language_identifier(name string) ! {
	if name.len > 128 {
		return sqlstate_42601('invalid character set name: ${name}')
	}
	for i, c in name {
		if !((c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`)
			|| (i > 0 && ((c >= `0` && c <= `9`) || c == `_`))) {
			return sqlstate_42601('invalid character set name: ${name}')
		}
	}
	if name == '' {
		return sqlstate_42601('expected character set name')
	}
}

// new_character_set_name checks the parts of a <character set name>, which are
// [ <catalog name> <period> ] [ <schema name> <period> ] <SQL language
// identifier>, and returns the name. A name without a schema is in the
// INFORMATION_SCHEMA (5.4, Syntax Rule 12.a).
fn new_character_set_name(parts []string) !CharacterSetName {
	// The parser does not know the current catalog, so a name with a catalog
	// is not one of the character sets of vsql.
	if parts.len > 2 {
		return sqlstate_2c000(parts.join('.'))
	}
	written_schema := if parts.len == 1 { '' } else { parts[0] }
	name := parts.last()
	check_character_set_name(written_schema, name)!

	return CharacterSetName{
		schema: if written_schema == '' { information_schema_name } else { written_schema }
		name:   name
	}
}

// character_set_clause is the <character set specification> after CHARACTER
// SET in a data type, if there is one (an empty name if not). It is flagged
// with F461.
fn (mut p Parser) character_set_clause() !CharacterSetName {
	if p.peek() != token_character || p.peek_at(1) != token_set {
		return CharacterSetName{}
	}
	p.pos += 2
	p.flag('F461')

	return p.character_set_specification()!
}

// character_set_specification reads a <character set specification> in a
// module, which is the same as in SQL. It must be a predefined character set
// (see check_predefined_character_set).
fn (mut t ModuleTokens) character_set_specification() !CharacterSetName {
	mut parts := []string{}
	for {
		tok := t.peek() or { return sqlstate_42601('expected character set name${t.near()}') }
		parts << if tok.kind == .delimited {
			t.pos++
			'"${tok.text.replace('"', '""')}"'
		} else {
			t.c_name('character set name')!
		}
		if parts.len == 3 || !t.accept('.') {
			break
		}
	}

	return check_predefined_character_set(character_set_name_from_parts(parts)!)!
}

// check_predefined_character_set returns an error (2C000) for a character set
// that is not in the INFORMATION_SCHEMA. A module and the declarations of
// embedded SQL are compiled without a database, so they cannot use a character
// set that CREATE CHARACTER SET created.
fn check_predefined_character_set(name CharacterSetName) !CharacterSetName {
	if !name.is_predefined() {
		return sqlstate_2c000(name.str())
	}

	return name
}

// character_set_from_text returns the <character set name> in text, such as
// UTF8, SQL_TEXT or INFORMATION_SCHEMA.UTF8. It is for the introducer of a
// literal and for the declarations of embedded SQL, which are text.
fn character_set_from_text(text string) !CharacterSetName {
	parts := split_identifier_text(text)
	if parts.len == 0 || parts.len > 3 {
		return sqlstate_42601('expected character set name: ${text}')
	}

	return character_set_name_from_parts(parts)!
}

// split_identifier_text splits a name like "a"."B".c at each period that is
// not in a <delimited identifier>. Each part keeps its quotes.
fn split_identifier_text(text string) []string {
	mut parts := []string{}
	mut part := []rune{}
	mut delimited := false
	for c in text.runes() {
		if c == `"` {
			delimited = !delimited
		} else if c == `.` && !delimited {
			parts << part.string()
			part = []
			continue
		}
		part << c
	}
	parts << part.string()

	return parts
}
