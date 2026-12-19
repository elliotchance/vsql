module vsql

// ISO/IEC 9075-2:2023, 13.1, <SQL-client module definition>
//
// This file contains the definition of an SQL-client module.
//
// "vsql module" compiles a module with LANGUAGE C (Feature B112, "Module
// language C") into a C header and source file. Each <externally-invoked
// procedure> becomes a C function that calls the SQL/CLI routines in libvsql.
//
// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.4.4, SQL-client modules
// ISO/IEC 9075-1:2023, 4.11, Modules
// ISO/IEC 9075-2:2023, 4.30, SQL-client modules

// CompiledModule is the C header (.h) and source (.c) of an SQL-client module.
pub struct CompiledModule {
pub:
	// header is the C header (``.h``) of the module.
	header string
	// source is the C source (``.c``) of the module, which includes the header.
	source string
	// features are the Feature IDs outside of Core SQL that the module uses
	// (see the SQL Flagging docs), sorted and without duplicates.
	features []string
}

struct SQLClientModule {
	// The schema is the default schema of the statements of the module:
	//
	// - vsql has no authorization identifiers. Thus, AUTHORIZATION gives the
	//   schema only when there is no SCHEMA.
	// - The catalog is always the current catalog of the SQL-session, because
	//   the schema name cannot have a catalog name.
	// - vsql does not support a <module path specification>. A routine name
	//   without a schema name finds a function in the same way as in all other
	//   statements (see find_function_in).
	//
	// ISO/IEC 9075-2:2023, 13.1, <SQL-client module definition>, Syntax Rules, 2 to 7
	schema     string
	cursors    []ModuleCursor
	procedures []ExternallyInvokedProcedure
	// features are the features that the module uses, other than its language
	// (see compile_module).
	features []string
	// name_features are the features of the names of the module, its
	// procedures and their host parameters. They are not in features, because
	// the implied module of an embedded SQL program has names that are not in
	// SQL (a <host identifier> is not an <identifier>).
	name_features []string
}

// require adds a section of the C runtime, and the sections that it uses.
fn require(mut sections []string, section string) {
	if section in sections {
		return
	}
	sections << section
	for other in c_runtime_requires[section] or { []string{} } {
		require(mut sections, other)
	}
}

// The C runtime that the generated source file uses. It has sections, and the
// source file includes a section only when a procedure needs it. If not, the C
// compiler gives a warning for each static function that it does not use. vsql
// changes the files into strings only when it uses them (see
// sql_compliance_rst).
const c_module_runtime_files = [
	$embed_file('std_2_13_1_sql_client_module_definition.c'),
	$embed_file('std_2_14_7_select_statement_single_row.c'),
	$embed_file('std_2_14_1_declare_cursor.c'),
	$embed_file('std_2_23_1_get_diagnostics_statement.c'),
	$embed_file('std_2_20_1_description_of_sql_descriptor_areas.c'),
	$embed_file('std_2_20_7_prepare_statement.c'),
	$embed_file('std_2_21_2_embedded_exception_declaration.c'),
]

// The other sections that a section of the C runtime uses, which are also
// included.
const c_runtime_requires = {
	'exec':                  ['param']
	'target':                ['put']
	'select':                ['assigned']
	'cursor':                ['cursors']
	'descriptor':            ['connection', 'find_descriptor']
	'allocate_descriptor':   ['connection', 'find_descriptor']
	'deallocate_descriptor': ['connection', 'find_descriptor']
	'get_item':              ['descriptor', 'match']
	'get_data':              ['put']
	'set_count':             ['descriptor']
	'set_item':              ['descriptor']
	'set_data':              ['match']
	'set_number':            ['seconds']
	'items':                 ['seconds']
	'prepared':              ['connection', 'cursors']
	'prepared_statement':    ['prepared']
	'prepare':               ['prepared']
	'deallocate_prepare':    ['prepared']
	'describe':              ['prepared_statement', 'descriptor']
	'describe_input':        ['prepared_statement', 'descriptor']
	'input':                 ['param', 'scan', 'descriptor', 'items']
	'output':                ['target', 'assigned', 'descriptor', 'items']
	'execute_prepared':      ['prepared_statement', 'input', 'output']
	'execute_immediate':     ['connection', 'scan']
	'open_dynamic':          ['prepared_statement', 'input', 'cursor']
	'fetch_dynamic':         ['cursor', 'output']
}

// compile_module compiles an SQL-client module (with LANGUAGE C) into C. The C
// source includes the header as name + ".h", so name is usually the file name
// of the module without its extension. Compile the C source with libvsql.h,
// and link it with libvsql.
//
// ISO/IEC 9075-2:2023, 13.1, <SQL-client module definition>, Conformance Rules, 6
pub fn compile_module(source string, name string) !CompiledModule {
	m := parse_sql_client_module(source)!
	mut features := m.features.clone()
	features << m.name_features

	return CompiledModule{
		header:   m.c_header(name)
		source:   m.c_source(name, false, [])
		features: unique_features(features, 'B112')
	}
}

// parse_sql_client_module reads an <SQL-client module definition>. Each part
// that ends with a semicolon is one of these:
//
// - A <declare cursor>.
// - A "PROCEDURE ... (...)".
// - The <SQL procedure statement> after a "PROCEDURE ... (...)".
//
// The first part also starts with the module header. The function reads the
// cursors before the procedures, because a dynamic cursor can be for a
// statement that the module prepares after it. But a procedure can use only
// the cursors before it. Each <declare cursor> must have exactly one OPEN. A
// <dynamic declare cursor> does not have that rule, so it can have zero or more
// OPENs.
//
// ISO/IEC 9075-2:2023, 13.1, <SQL-client module definition>, Syntax Rules, 11, 12 and 14
fn parse_sql_client_module(source string) !SQLClientModule {
	parts := split_module(source)!

	mut t := new_module_tokens(parts[0])!
	schema, mut features := t.module_header()!
	module_character_set := t.character_set

	mut cursors := []ModuleCursor{}
	mut declarations := []ModuleTokens{}
	mut statements := []string{}
	mut declared_counts := []int{}
	mut i := 0
	for i < parts.len {
		if i > 0 {
			t = new_module_tokens(parts[i])!
		}
		if peek := t.peek() {
			if peek.kind == .word && peek.text.to_upper() == 'DECLARE' {
				cursor := declare_module_cursor(parts[i].runes()[peek.start..].string(), cursors.len)!

				// Each cursor has a different name.
				//
				// ISO/IEC 9075-2:2023, 14.1, <declare cursor>, Syntax Rules, 1.a
				// ISO/IEC 9075-2:2023, 20.15, <dynamic declare cursor>, Syntax Rules, 1
				for c in cursors {
					if c.name == cursor.name {
						return sqlstate_42601('cursor ${cursor.name} is declared more than once')
					}
				}
				cursors << cursor
				i++
				continue
			}
		}
		if i + 1 >= parts.len {
			return sqlstate_42601('a module must end with a procedure that has a statement')
		}
		declarations << t
		statements << parts[i + 1]
		declared_counts << cursors.len
		i += 2
	}

	// The statement of a dynamic cursor must be a statement that the module
	// prepares.
	//
	// ISO/IEC 9075-2:2023, 20.15, <dynamic declare cursor>, Syntax Rules, 2
	prepared := prepared_statement_names(statements)
	for cursor in cursors {
		if cursor.statement != '' && cursor.statement !in prepared {
			return sqlstate_42601('cursor ${cursor.name}: statement ${cursor.statement} is not prepared in the module')
		}
	}

	mut names := t.names.clone()
	mut procedures := []ExternallyInvokedProcedure{}
	mut opened := []string{}
	mut indicators := []string{}
	for j, declaration in declarations {
		t = declaration
		mut procedure := t.procedure_declaration()!

		// Each procedure has a different name.
		//
		// ISO/IEC 9075-2:2023, 13.3, <externally-invoked procedure>, Syntax Rules, 1
		for p in procedures {
			if p.name.to_upper() == procedure.name.to_upper() {
				return sqlstate_42601('procedure ${procedure.name} is defined more than once')
			}
		}

		names << procedure.name
		names << procedure.parameters.map(it.name)

		declared := cursors[..declared_counts[j]]
		compiled, statement_names := parse_module_statement(statements[j], procedure,
			declared, prepared)!
		procedure.statement = compiled
		procedures << procedure
		features << name_features(statement_names)
		features << procedure.parameter_features()!
		features << module_statement_features(statements[j], procedure, declared)!
		indicators << indicator_types(statements[j], procedure)!

		mut statement := new_module_tokens(statements[j])!
		if statement.next_word() == 'OPEN' {
			cursor := statement.module_cursor(procedure, declared)!
			opened << cursor.name
			indicators << indicator_types(cursor.query, procedure)!
		}
	}

	for cursor in cursors {
		opens := opened.count(it == cursor.name)
		if cursor.statement == '' && opens != 1 {
			return sqlstate_42601('cursor ${cursor.name} must be opened by exactly one procedure, not ${opens}')
		}
	}

	for cursor in cursors {
		features << cursor.features
	}
	// A <character string literal> without an introducer has the character
	// set of the module.
	//
	// ISO/IEC 9075-2:2023, 5.3, <literal>, Syntax Rules, 16.a and 18.b
	_, lexical_features, _ := tokenize_all(source, module_character_set)!
	features << lexical_features

	// Without F611, the indicator parameters must have the same data type. The
	// standard lets each implementation decide the exact numeric types that it
	// permits.
	//
	// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target specification>, Conformance Rules, 7
	if unique_features(indicators).len > 1 {
		features << 'F611'
	}

	return SQLClientModule{schema, cursors, procedures, features, name_features(names)}
}

// module_header reads everything before the first PROCEDURE, and returns the
// schema of the module and the features of its header.
fn (mut t ModuleTokens) module_header() !(string, []string) {
	features := t.module_name_clause()!

	// A <language clause>, which must be C (ISO/IEC 9899), because vsql does not
	// support the other host languages.
	//
	// ISO/IEC 9075-2:2023, 13.1, <SQL-client module definition>, Syntax Rules, 1
	// ISO/IEC 9075-2:2023, 10.2, <language clause>, General Rules, 1
	t.expect('LANGUAGE')!
	language := t.next_word()
	if language != 'C' {
		return sqlstate_42601('only LANGUAGE C is supported, not ${language}')
	}

	// - <module authorization clause>.
	mut schema := ''
	if t.accept('SCHEMA') {
		schema = t.identifier('schema name')!
	}
	if t.accept('AUTHORIZATION') {
		authorization := t.identifier('module authorization identifier')!

		// Without SCHEMA, the schema has the same name as the <module
		// authorization identifier>.
		//
		// ISO/IEC 9075-2:2023, 13.1, <SQL-client module definition>, Syntax Rules, 2
		if schema == '' {
			schema = authorization
		}
	}
	if schema == '' {
		return sqlstate_42601('expected SCHEMA or AUTHORIZATION after LANGUAGE C')
	}

	// vsql does not support the other optional parts of the module (such as
	// FOR STATIC ONLY or PATH) at this time. Each of them needs a feature.
	//
	// ISO/IEC 9075-2:2023, 13.1, <SQL-client module definition>, Conformance Rules, 1 to 4
	if t.next_word() !in ['PROCEDURE', 'DECLARE'] {
		return sqlstate_42601('expected PROCEDURE or DECLARE after the module authorization clause')
	}
	t.pos--

	return schema, features
}

// split_module splits the module at each semicolon that is not in a literal, a
// delimited identifier or a comment. After the last semicolon, only spaces and
// comments are permitted.
fn split_module(source string) ![]string {
	cs := source.runes()
	mut parts := []string{}
	mut start := 0
	mut i := 0
	for i < cs.len {
		if is_comment(cs, i) {
			i = skip_comment(cs, i)!
		} else if cs[i] == `'` {
			_, end, _ := read_string_literal(cs, i)!
			i = end
		} else if cs[i] == `"` {
			i = skip_delimited_identifier(cs, i)
		} else {
			if cs[i] == `;` {
				parts << cs[start..i].string()
				start = i + 1
			}
			i++
		}
	}

	if tokenize(cs[start..].string())!.len > 0 {
		return sqlstate_42601('a statement in a module must end with a semicolon')
	}

	return parts
}

// skip_delimited_identifier returns the position after the delimited
// identifier that starts at cs[i]. Two quotes together are one quote in the
// name. The position can be after the end, if there is no closing quote.
fn skip_delimited_identifier(cs []rune, i int) int {
	mut j := i + 1
	for j < cs.len && (cs[j] != `"` || (j + 1 < cs.len && cs[j + 1] == `"`)) {
		j += if cs[j] == `"` { 2 } else { 1 }
	}

	return j + 1
}

// c_header declares a C function for each procedure.
fn (m SQLClientModule) c_header(name string) string {
	guard := c_identifier(name).to_upper() + '_H'
	mut s := '/* Generated by "vsql module". */\n\n#ifndef ${guard}\n#define ${guard}\n\n'
	s += '#ifdef __cplusplus\nextern "C" {\n#endif\n\n'
	for p in m.procedures {
		s += '${p.c_prototype()};\n'
	}
	s += '\n#ifdef __cplusplus\n}\n#endif\n\n#endif\n'

	return s
}

// c_source defines a C function for each procedure, after the parts of the C
// runtime that the procedures use. The functions of the implied module of an
// embedded SQL program are static, and there is no header. runtime is the
// other sections of the C runtime that the embedded SQL program uses.
//
// ISO/IEC 9075-2:2023, 21.1, <embedded SQL host program>, Syntax Rules, 21
fn (m SQLClientModule) c_source(name string, embedded bool, runtime []string) string {
	mut sections := ['core']
	sections << runtime
	for p in m.procedures {
		for section in p.statement.sections {
			require(mut sections, section)
		}
	}

	command := if embedded { 'precompile' } else { 'module' }
	mut s := '/* Generated by "vsql ${command}". */\n\n#include <ctype.h>\n#include <stdlib.h>\n#include <string.h>\n\n'
	s += '#include "libvsql.h"\n'
	if !embedded {
		s += '#include "${name}.h"\n'
	}
	s += '\n'
	// The value of SET SCHEMA is an identifier, so the name is delimited to keep
	// its case.
	set_schema := 'SET SCHEMA \'"' + m.schema.replace('"', '""').replace("'", "''") + '"\''
	s += 'static const char vsql_m_set_schema[] = ${c_string(set_schema)};\n\n'
	if 'cursors' in sections {
		s += 'static const int vsql_m_cursor_count = ${m.cursors.len};\n\n'
	}

	// The name and the prepared statement of each cursor (NULL for a cursor that
	// is not dynamic). The last item of each array is always NULL.
	if 'prepared' in sections {
		mut names := []string{}
		mut statements := []string{}
		for cursor in m.cursors {
			names << c_string(cursor.name)
			statements << if cursor.statement == '' { 'NULL' } else { c_string(cursor.statement) }
		}
		names << 'NULL'
		statements << 'NULL'
		s += 'static const char *const vsql_m_cursor_names[] = {${names.join(', ')}};\n\n'
		s += 'static const char *const vsql_m_cursor_statements[] = {${statements.join(', ')}};\n\n'
	}
	// On Windows, the runtime can have CRLF line endings after a Git checkout.
	for section in join_strings(c_module_runtime_files.map(it.to_string()), '').replace('\r\n', '\n').split('/* section ')[1..] {
		section_name := section.all_before(' ')
		if section_name in sections {
			s += section.all_after('*/\n') + '\n'
		}
	}
	for p in m.procedures {
		if embedded {
			s += 'static '
		}
		s += p.c_function()
	}

	return s
}

// c_string is a C string literal.
fn c_string(s string) string {
	return '"' + s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\r',
		'\\r').replace('\t', '\\t') + '"'
}

// c_identifier replaces each character of name that cannot be in a C
// identifier with an underscore.
fn c_identifier(name string) string {
	mut s := ''
	for i, c in name.runes() {
		s += if is_identifier_char(c, i > 0) { c.str() } else { '_' }
	}

	return s
}

// ModuleToken is a word (a keyword or a regular identifier, as it was written),
// a delimited identifier (without the quotes), a number, a character string
// literal (its value) or another character. start is the position of its first
// character.
struct ModuleToken {
	kind  ModuleTokenKind
	text  string
	start int
}

enum ModuleTokenKind {
	word
	delimited
	number
	literal
	other
}

// ModuleTokens reads the tokens of a module, other than the statements that
// libvsql executes. Unlike tokenize, a keyword is kept as it was written, since
// the name of a procedure or host parameter is also a C name.
struct ModuleTokens {
	tokens []ModuleToken
mut:
	pos int
	// names are the identifiers that identifier reads, with the quotes of a
	// <delimited identifier>. name_features flags them.
	names []string
	// character_set is the character set of the module (NAMES ARE), as
	// Type.character_set has it. An empty name is UTF8.
	character_set string
}

fn new_module_tokens(text string) !ModuleTokens {
	cs := text.runes()
	mut tokens := []ModuleToken{}
	mut i := 0
	for i < cs.len {
		start := i
		if is_comment(cs, i) {
			i = skip_comment(cs, i)!
		} else if cs[i] == `'` {
			value, end, _ := read_string_literal(cs, i)!
			tokens << ModuleToken{.literal, value, start}
			i = end
		} else if cs[i] == `"` {
			i = skip_delimited_identifier(cs, i)
			if i - start == 2 {
				return sqlstate_42601('invalid delimited identifier: ${cs[start..].string()}')
			}
			tokens << ModuleToken{.delimited, cs[start + 1..i - 1].string().replace('""', '"'), start}
		} else if is_identifier_char(cs[i], false) {
			for i < cs.len && is_identifier_char(cs[i], true) {
				i++
			}
			tokens << ModuleToken{.word, cs[start..i].string(), start}
		} else if cs[i] >= `0` && cs[i] <= `9` {
			for i < cs.len && cs[i] >= `0` && cs[i] <= `9` {
				i++
			}
			tokens << ModuleToken{.number, cs[start..i].string(), start}
		} else {
			if cs[i].str().trim_space() != '' {
				tokens << ModuleToken{.other, cs[i].str(), start}
			}
			i++
		}
	}

	return ModuleTokens{
		tokens: tokens
	}
}

// next_word reads the next token, and returns it as an upper case word, or the
// character of an "other" token. It returns an empty string at the end, and for
// a delimited identifier, a number or a literal.
fn (mut t ModuleTokens) next_word() string {
	t.pos++
	if t.pos > t.tokens.len {
		return ''
	}

	tok := t.tokens[t.pos - 1]
	return match tok.kind {
		.word { tok.text.to_upper() }
		.other { tok.text }
		else { '' }
	}
}

// accept reads the next token if it is word.
fn (mut t ModuleTokens) accept(word string) bool {
	if t.next_word() == word {
		return true
	}
	t.pos--

	return false
}

fn (mut t ModuleTokens) expect(word string) ! {
	if !t.accept(word) {
		return sqlstate_42601('expected ${word}${t.near()}')
	}
}

// peek is the next token, if there is one.
fn (t ModuleTokens) peek() ?ModuleToken {
	if t.pos < t.tokens.len {
		return t.tokens[t.pos]
	}

	return none
}

// near describes where the next token is, for an error message.
fn (t ModuleTokens) near() string {
	tok := t.peek() or { return ' at the end' }

	return ' near ${tok.text}'
}

// identifier reads an <identifier>, which is delimited ("Name") or upper case
// (name is NAME).
fn (mut t ModuleTokens) identifier(what string) !string {
	if tok := t.peek() {
		if tok.kind == .delimited {
			t.pos++
			t.names << '"' + tok.text.replace('"', '""') + '"'
			return tok.text
		}
	}

	name := t.c_name(what)!
	t.names << name

	return upper_case_identifier(name)
}

// c_name reads an <identifier> that is also a C name, so it must be a regular
// identifier. c_name keeps it as it is in the module.
fn (mut t ModuleTokens) c_name(what string) !string {
	if tok := t.peek() {
		if tok.kind == .word {
			t.pos++
			return tok.text
		}
	}

	return sqlstate_42601('expected ${what}${t.near()}')
}

// length reads an <unsigned integer> for the length of a string.
fn (mut t ModuleTokens) length() !int {
	if tok := t.peek() {
		if tok.kind == .number && tok.text.int() > 0 {
			t.pos++
			return tok.text.int()
		}
	}

	return sqlstate_42601('expected a length${t.near()}')
}
