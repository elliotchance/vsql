#!/usr/bin/env -S v

// This script generates docs/libvsql.h.rst from the comments and
// declarations of libvsql/libvsql.h. Each routine, type and constant gets its
// own entry (in Sphinx's C domain). A link can go to the entry, such as
// :c:func:`SQLAllocHandle` or :c:macro:`SQL_NTS`.
//
// Run from the repo root: $ make snippets
//
// The script reads the header in order as blocks, with blank lines between
// them. A block is a comment and then the declarations that it describes. Each
// comment is reStructuredText. This includes the headings of the sections
// (such as "Constants", underlined with "-"), of the groups in them (such as
// "Return codes", underlined with "~") and of the groups in those (such as "Open
// a connection", underlined with "^"). Thus, the page has the same order and
// sections as the header.
//
// The header does not mark up the names of symbols (such as SQLAllocHandle).
// This script links them, so the header stays easy to read.
import os

// Macros that are only used by the header itself.
const hidden_macros = ['LIBVSQL_H', 'VSQL_MAYBE_UNUSED']

enum Kind {
	type
	struct
	macro
	function
}

struct Decl {
	kind      Kind
	name      string
	signature string // after the directive, such as "SQL_NTS" or "SQLRETURN SQLFoo(...)"
	source    string // the typedef, for a type, or the lines of a struct
	value     string // the value of a macro without parameters
	comment   string // a comment on the same line
}

struct Block {
mut:
	comment []string
	code    []string
}

fn main() {
	lines := os.read_lines('libvsql/libvsql.h')!
	blocks := read_blocks(lines)

	mut decls := [][]Decl{}
	mut symbols := map[string]Kind{}
	for block in blocks {
		ds := parse_decls(block.code)
		for d in ds {
			if d.name !in symbols && !is_hidden(d.name) {
				symbols[d.name] = d.kind
			}
		}
		decls << ds
	}

	println('.. scripts/generate-libvsql-docs.vsh makes this file from')
	println('.. libvsql/libvsql.h. Do not edit it.')
	println('')
	heading('libvsql.h', `=`)
	println('This page shows each routine, type and constant of ``libvsql.h``, the header')
	println('of libvsql (see :doc:`language-c`).')
	println('')
	println('.. contents::')
	println('')
	println('.. highlight:: c')
	println('')

	mut seen := map[string]bool{}
	for i, block in blocks {
		mut ds := []Decl{}
		for d in decls[i] {
			if d.name in seen || is_hidden(d.name) {
				continue
			}
			seen[d.name] = true
			ds << d
		}

		// The comment of a helper (such as "VSQL_GET_STRING_ gets ...") is
		// left out with it.
		if ds.len == 0 && block.comment.len > 0
			&& is_hidden(block.comment[0].all_before(' ')) {
			continue
		}

		// A comment that starts with the name of the declaration (such as
		// "SQLAllocHandle allocates ...") goes in its entry, otherwise it comes
		// before them.
		if ds.len == 1 && block.comment.len > 0
			&& block.comment[0].starts_with(ds[0].name + ' ') {
			print_decl(ds[0], block.comment, symbols)
			continue
		}
		print_text(block.comment, symbols, '')
		for d in ds {
			print_decl(d, []string{}, symbols)
		}
	}
}

// is_hidden is true for a helper that is only used by the header itself.
fn is_hidden(name string) bool {
	return name in hidden_macros || name.ends_with('_')
}

fn heading(title string, underline u8) {
	println(title)
	println(underline.ascii_str().repeat(title.len))
	println('')
}

// read_blocks splits the header into blocks of a comment (without the comment
// markers) and the code after it, leaving out the preprocessor conditionals. A
// blank line in braces (such as in a static inline function) does not end a
// block.
fn read_blocks(lines []string) []Block {
	mut blocks := []Block{}
	mut block := Block{}
	mut in_comment := false
	mut continued := false
	mut depth := 0
	for line in lines {
		if in_comment {
			if line.trim_space() == '*/' {
				in_comment = false
				continue
			}
			mut text := line.trim_left(' ')
			if text.contains('*/') {
				in_comment = false
				text = text.all_before('*/')
			}
			if text.starts_with('* ') {
				text = text[2..]
			} else if text == '*' {
				text = ''
			}
			block.comment << text.trim_right(' ')
			continue
		}
		if continued {
			block.code[block.code.len - 1] += '\n' + line
			continued = line.ends_with('\\')
			continue
		}
		trimmed := line.trim_space()
		if depth > 0 {
			block.code << line
			depth += line.count('{') - line.count('}')
			continue
		}
		if trimmed == '' {
			if block.comment.len > 0 || block.code.len > 0 {
				blocks << block
				block = Block{}
			}
			continue
		}
		if trimmed.starts_with('/*') && (block.code.len > 0 || block.comment.len > 0) {
			blocks << block
			block = Block{}
		}
		if trimmed == '/*' {
			in_comment = true
			continue
		}
		if trimmed.starts_with('/*') && trimmed.ends_with('*/') {
			block.comment << trimmed.all_after('/*').all_before_last('*/').trim_space()
			continue
		}
		if trimmed.starts_with('/*') {
			in_comment = true
			block.comment << trimmed.all_after('/*').trim_space()
			continue
		}
		if trimmed.starts_with('#if') || trimmed.starts_with('#else')
			|| trimmed.starts_with('#endif') || trimmed.starts_with('#include')
			|| trimmed.starts_with('extern "C"') || trimmed == '}' {
			continue
		}
		block.code << line
		continued = line.ends_with('\\')
		if !trimmed.starts_with('#define') {
			depth += line.count('{') - line.count('}')
		}
	}
	if block.comment.len > 0 || block.code.len > 0 {
		blocks << block
	}
	return blocks
}

// parse_decls finds the typedefs, structs, macros and routines that are
// declared in the code of a block.
fn parse_decls(code []string) []Decl {
	mut decls := []Decl{}
	mut pending := ''
	mut depth := 0
	mut body := []string{}
	for line in code {
		// A struct is part of the API, with its members.
		if body.len > 0 || (pending == '' && depth == 0 && line.starts_with('struct ')
			&& line.ends_with('{')) || line == 'typedef struct {' {
			body << line
			if body[0] == 'typedef struct {' && line.starts_with('} ') {
				name := line.all_after('} ').trim_right(';')
				decls << Decl{
					kind:      .type
					name:      name
					signature: name
					source:    body.join('\n')
				}
				body = []string{}
				continue
			}
			if line == '};' {
				name := body[0].all_after('struct ').all_before(' ')
				decls << Decl{
					kind:      .struct
					name:      name
					signature: name
					source:    body.join('\n')
				}
				body = []string{}
			}
			continue
		}
		if pending == '' && depth == 0 && line.starts_with('#define ') {
			decls << parse_macro(line)
			continue
		}
		// A function that is defined in the header (such as a static inline
		// helper) is not part of the API.
		if depth > 0 || line.contains('{') {
			depth += line.count('{') - line.count('}')
			pending = ''
			continue
		}
		pending += ' ' + line.trim_space()
		if !pending.ends_with(';') {
			continue
		}
		decl := squash(pending.trim_right(';'))
		pending = ''
		if decl.starts_with('typedef ') {
			name := if decl.contains('(*') {
				decl.all_after('(*').all_before(')')
			} else {
				decl.all_after_last(' ').trim_left('*')
			}
			decls << Decl{
				kind:      .type
				name:      name
				signature: name
				source:    decl + ';'
			}
		} else {
			name := decl.all_before('(').all_after_last(' ').trim_left('*')
			decls << Decl{
				kind:      .function
				name:      name
				signature: decl
			}
		}
	}
	return decls
}

fn parse_macro(line string) Decl {
	rest := line.all_after('#define ').trim_space()
	mut name := ''
	for c in rest {
		if !(c.is_letter() || c.is_digit() || c == `_`) {
			break
		}
		name += c.ascii_str()
	}
	after := rest[name.len..]
	if after.starts_with('(') {
		return Decl{
			kind:      .macro
			name:      name
			signature: name + after.all_before(')') + ')'
		}
	}
	mut value := after.trim_space()
	mut comment := ''
	if value.contains('/*') {
		comment = value.all_after('/*').all_before_last('*/').trim_space()
		value = value.all_before('/*').trim_space()
	}
	return Decl{
		kind:      .macro
		name:      name
		signature: name
		value:     value
		comment:   comment
	}
}

// squash puts a declaration on one line, with single spaces.
fn squash(s string) string {
	mut out := s.fields().join(' ')
	out = out.replace('( ', '(').replace(' )', ')')
	return out
}

fn print_decl(d Decl, comment []string, symbols map[string]Kind) {
	directive := match d.kind {
		.type { 'type' }
		.struct { 'struct' }
		.macro { 'macro' }
		.function { 'function' }
	}
	println('.. c:${directive}:: ${d.signature}')
	println('')
	if d.source != '' {
		println('   .. code-block:: c')
		println('')
		for line in d.source.split_into_lines() {
			println('      ${line}')
		}
		println('')
	}
	if d.value != '' {
		mut text := '``${d.value}``'
		if d.comment != '' {
			text += ': ' + link_names(d.comment, symbols)
		}
		println('   ${text}')
		println('')
	}
	print_text(comment, symbols, '   ')
}

// is_heading is true when the line i of a comment is a heading, which is
// underlined with "-", "~" or "^".
fn is_heading(comment []string, i int) bool {
	if i + 1 >= comment.len || comment[i] == '' || comment[i + 1].len < comment[i].len {
		return false
	}
	under := comment[i + 1]
	return under[0] in [`-`, `~`, `^`] && under.trim_right(under[0].ascii_str()) == ''
}

// is_border is true for a line of "=" (and spaces) that is the border of a
// simple table.
fn is_border(line string) bool {
	return line.starts_with('=') && line.trim_right('= ') == ''
}

// print_text prints the lines of a comment (which are reStructuredText) with
// links for the names of symbols. It does not change the lines of a literal
// block (after "::" or a directive such as "code-block"). It prints a simple
// table as a list-table, so that its cells can have links.
fn print_text(comment []string, symbols map[string]Kind, indent string) {
	mut literal := false
	mut i := 0
	for i < comment.len {
		line := comment[i]
		if line == '' {
			println('')
			i++
			continue
		}
		if literal && line.starts_with(' ') {
			println(indent + line)
			i++
			continue
		}
		literal = false
		// A heading is not linked, so it stays as long as its underline.
		if is_heading(comment, i) {
			println(indent + line)
			println(indent + comment[i + 1])
			i += 2
			continue
		}
		if is_border(line) {
			mut table := []string{}
			for i < comment.len && comment[i] != '' {
				table << comment[i]
				i++
			}
			print_table(table, symbols, indent)
			continue
		}
		if line.starts_with('.. ') {
			println(indent + line)
			literal = true
			i++
			continue
		}
		println(indent + link_names(line, symbols))
		literal = line.ends_with('::')
		i++
	}
	println('')
}

// print_table prints a simple table (the lines from its first border to its
// last) as a list-table. A row is a continuation of the row above it when its
// first column is empty.
fn print_table(table []string, symbols map[string]Kind, indent string) {
	mut starts := []int{}
	border := table[0]
	for j, c in border {
		if c == `=` && (j == 0 || border[j - 1] == ` `) {
			starts << j
		}
	}
	mut rows := [][]string{}
	mut header_rows := 0
	mut borders := 0
	for line in table {
		if is_border(line) {
			borders++
			if borders == 2 && line != table.last() {
				header_rows = rows.len
			}
			continue
		}
		mut cells := []string{}
		for k, start in starts {
			end := if k + 1 < starts.len { starts[k + 1] } else { line.len }
			cells << if start < line.len {
				line[start..int_min(end, line.len)].trim_space()
			} else {
				''
			}
		}
		if cells[0] == '' && rows.len > 0 {
			for k, cell in cells {
				if cell != '' {
					rows[rows.len - 1][k] = (rows[rows.len - 1][k] + ' ' + cell).trim_space()
				}
			}
			continue
		}
		rows << cells
	}
	println('${indent}.. list-table::')
	println('${indent}   :widths: auto')
	if header_rows > 0 {
		println('${indent}   :header-rows: ${header_rows}')
	}
	println('')
	for row in rows {
		for k, cell in row {
			bullet := if k == 0 { '* -' } else { '  -' }
			println('${indent}   ${bullet} ${link_names(cell, symbols)}'.trim_right(' '))
		}
	}
}

// link_names links the names of symbols in a line of reStructuredText, except in
// inline literals, interpreted text (such as roles) and URLs.
fn link_names(s string, symbols map[string]Kind) string {
	mut out := ''
	mut i := 0
	for i < s.len {
		c := s[i]
		// ``literal`` and `interpreted text` (with any role before it).
		if c == `\`` {
			delim := if s[i..].starts_with('``') { '``' } else { '`' }
			end := s.index_after(delim, i + delim.len) or { s.len - delim.len }
			out += s[i..end + delim.len]
			i = end + delim.len
			continue
		}
		if s[i..].starts_with('http://') || s[i..].starts_with('https://') {
			mut j := i
			for j < s.len && s[j] != ` ` {
				j++
			}
			out += s[i..j]
			i = j
			continue
		}
		if c.is_letter() || c.is_digit() || c == `_` {
			mut j := i
			for j < s.len && (s[j].is_letter() || s[j].is_digit() || s[j] == `_`) {
				j++
			}
			word := s[i..j]
			if word in symbols && !(j < s.len && s[j] == `:`
				&& (i == 0 || s[i - 1] == `:`)) {
				role := match symbols[word] {
					.type { 'type' }
					.struct { 'struct' }
					.macro { 'macro' }
					.function { 'func' }
				}
				if i > 0 && !' -:/\'"<([{'.contains(s[i - 1].ascii_str()) {
					out += '\\ '
				}
				out += ':c:${role}:`${word}`'
				if j < s.len && !' -.,:;!?/\'")]}>'.contains(s[j].ascii_str()) {
					out += '\\ '
				}
			} else {
				out += word
			}
			i = j
			continue
		}
		out += c.ascii_str()
		i++
	}
	return out
}
