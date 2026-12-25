#!/usr/bin/env -S v

// This script generates the V client library documentation from the "vsql/" module
// in reStructuredText format.
//
// Run from the repo root: $ make snippets
//
// The "document" module lives in V's cmd/tools/vdoc (it used to be v.doc), so
// the Makefile adds that directory to the module search path.
//
import arrays
import document as doc
import os

// public_content is the source of a symbol without its private struct fields,
// which are not part of the API. A field is private if it is not after "pub:"
// or "pub mut:". A comment above a field belongs to that field.
fn public_content(dn doc.DocNode) string {
	if dn.kind != .struct {
		return dn.content
	}
	mut lines := []string{}
	mut public := false
	mut hidden := false
	for line in dn.content.split_into_lines() {
		trimmed := line.trim_space()
		if trimmed in ['pub:', 'pub mut:', 'mut:', '__global:'] {
			public = trimmed.starts_with('pub')
			if public {
				lines << line
			} else {
				hidden = true
			}
			continue
		}
		if line.starts_with('\t') && !public {
			hidden = true
			continue
		}
		lines << line
	}
	if hidden && lines.len > 0 && lines.last().trim_space() == '}' {
		lines.insert(lines.len - 1, '\t// ... private fields')
	}
	return lines.join('\n')
}

// A Field is a public field of a struct, with its comment.
struct Field {
	name    string
	decl    string // such as "warnings []IError"
	comment string
}

// struct_fields are the public fields of a struct (see public_content), and
// the struct without the comments of its fields. The entries of the fields have
// these comments instead.
fn struct_fields(dn doc.DocNode) ([]Field, string) {
	mut fields := []Field{}
	mut code := []string{}
	mut comment := []string{}
	for line in public_content(dn).split_into_lines() {
		trimmed := line.trim_space()
		if dn.kind != .struct || !line.starts_with('\t') {
			code << line
			continue
		}
		if trimmed == '// ... private fields' {
			code << line
			continue
		}
		if trimmed.starts_with('//') {
			text := trimmed[2..]
			comment << if text.starts_with(' ') { text[1..] } else { text }
			continue
		}
		code << line
		if trimmed != '' && !trimmed.ends_with(':') {
			fields << Field{
				name:    trimmed.all_before(' ')
				decl:    trimmed.fields().join(' ')
				comment: comment.join('\n')
			}
		}
		comment = []
	}
	return fields, code.join('\n')
}

// indent indents every line of s, leaving blank lines empty.
fn indent(s string, prefix string) string {
	return s.split_into_lines().map(if it.trim_space() == '' { '' } else { prefix + it }).join('\n')
}

// declaration_line is the first line of a declaration, without its body, such as
// "pub struct Connection" or "pub fn open(path string) !&Connection".
fn declaration_line(dn doc.DocNode) string {
	lines := dn.content.split_into_lines().filter(!it.starts_with('@['))
	mut line := lines[0] or { '' }
	line = line.trim_right(' {')
	if !line.starts_with('pub ') {
		line = 'pub ${line}'
	}
	return line
}

// comment is the doc comment of a declaration, which is reStructuredText: the
// lines of the "//" comments right above it, exactly as they are (vdoc's
// merge_comments joins the lines into paragraphs, which would break literal
// blocks, lists and tables).
fn comment(dn doc.DocNode) string {
	mut lines := []string{}
	mut next_line := -1
	for i := dn.comments.len - 1; i >= 0; i-- {
		c := dn.comments[i]
		if c.is_multi {
			continue
		}
		if next_line >= 0 && c.pos.line_nr + 1 < next_line {
			break
		}
		next_line = c.pos.line_nr
		mut text := c.text.trim_left('\x01')
		if text.starts_with(' ') {
			text = text[1..]
		}
		lines.prepend(text.trim_right(' '))
	}
	return separate_citations(lines)
}

// separate_citations joins the lines of a comment, with an empty line between
// two lines that cite the SQL standard (such as "ISO/IEC 9075-2:2023, 22.1,
// ..."). Without the empty line, the two citations are one paragraph.
fn separate_citations(lines []string) string {
	mut out := []string{}
	for i, line in lines {
		if i > 0 && line.starts_with('ISO/IEC ') && lines[i - 1].starts_with('ISO/IEC ') {
			out << ''
		}
		out << line
	}
	return out.join('\n')
}

// print_entry prints an entry (vconst, vfunc or vtype, see docs/conf.py) with
// its code (the body of a struct or enum) and comment.
fn print_entry(directive string, sig string, code string, comment string, prefix string, symbols map[string]string, typ string) {
	println('${prefix}.. ${directive}:: ${sig}')
	println('')
	if code != '' {
		println('${prefix}   .. code-block:: v')
		println('')
		println(indent(code, prefix + '      '))
		println('')
	}
	if comment.trim_space() != '' {
		println(indent(link_names(comment, symbols, typ), prefix + '   '))
		println('')
	}
}

// declaration finds the declaration of a type that is not public (but has
// public methods), such as "struct Row", and its comment. vdoc leaves them out.
fn declaration(name string) (string, string) {
	for file in os.ls('vsql') or { []string{} } {
		if !file.ends_with('.v') {
			continue
		}
		lines := os.read_lines('vsql/${file}') or { []string{} }
		for i, line in lines {
			for kind in ['struct', 'enum', 'type', 'interface'] {
				if line.starts_with('${kind} ${name} ') {
					mut comment := []string{}
					for j := i - 1; j >= 0 && lines[j].starts_with('//'); j-- {
						comment.prepend(lines[j].all_after('//').trim_left(' '))
					}
					return '${kind} ${name}', separate_citations(comment)
				}
			}
		}
	}
	return 'type ${name}', ''
}

// link_names links the names of constants, functions, types and methods (such
// as Connection.query) in a comment. It does not link them in inline literals,
// interpreted text and URLs. It links a name that is also a word (such as
// "open") only as a call, such as "open()". The comments of a type (typ) and
// its methods can name a method of the type without the type, such as "next()"
// or "get_lob". It does not link a type with a number after it
// (such as "Table 39" of the standard).
fn link_names(s string, symbols map[string]string, typ string) string {
	mut out := ''
	mut i := 0
	for i < s.len {
		c := s[i]
		if c == `\`` {
			delim := if s[i..].starts_with('``') { '``' } else { '`' }
			end := s.index_after(delim, i + delim.len) or { s.len - delim.len }
			out += s[i..end + delim.len]
			i = end + delim.len
			continue
		}
		if s[i..].starts_with('http://') || s[i..].starts_with('https://') {
			mut j := i
			for j < s.len && !s[j].is_space() {
				j++
			}
			out += s[i..j]
			i = j
			continue
		}
		if c.is_letter() || c == `_` {
			mut j := i
			for j < s.len && (s[j].is_letter() || s[j].is_digit() || s[j] == `_`
				|| (s[j] == `.` && j + 1 < s.len && s[j + 1].is_letter())) {
				j++
			}
			word := s[i..j]
			call := j < s.len && s[j] == `(`
			mut target := word
			mut role := symbols[word] or { if call { symbols['${word}()'] or { '' } } else { '' } }
			if role == '' && typ != '' && (call || word.contains('_')) {
				if r := symbols['${typ}.${word}'] {
					role = r
					target = '${typ}.${word}'
				}
			}
			if role == 'vtype' && s[j..].len > 1 && s[j] == ` ` && s[j + 1].is_digit() {
				role = ''
			}
			if role != '' {
				if i > 0 && !' -:/\'"<([{\n'.contains(s[i - 1].ascii_str()) {
					out += '\\ '
				}
				out += if target == word {
					':${role}:`${word}`'
				} else {
					':${role}:`${word} <${target}>`'
				}
				if j < s.len && !' -.,:;!?/\'")]}>\n'.contains(s[j].ascii_str()) {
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

fn heading(title string, underline string) {
	println(title)
	println(underline.repeat(title.len))
	println('')
}

fn main() {
	root_dir := 'vsql'

	// pub_only = true, with_comments = true
	d := doc.generate(root_dir, true, true, doc.Platform.cross)!

	mut consts := []doc.DocNode{}
	mut funcs := []doc.DocNode{}
	mut types := []doc.DocNode{}
	mut errors := []doc.DocNode{}
	for node in d.contents.arr() {
		// V generates a public Enum.from() for every enum (even private ones).
		// These have no description and are not part of the documented API.
		if node.name.ends_with('.from') && node.content.contains('.from[W](input W) !') {
			continue
		}
		match node.kind {
			.const_group { consts << node.children }
			.function { funcs << node }
			else {
				if node.name.starts_with('SQLState') { errors << node } else { types << node }
			}
		}
	}

	types.sort(a.name < b.name)
	errors.sort(a.name < b.name)

	// The names that are linked in comments, with their roles. A function
	// without "_" in its name (such as "open") is only linked as a call.
	mut symbols := map[string]string{}
	for c in consts {
		symbols[c.name] = 'vconst'
	}
	for f in funcs {
		if f.name.contains('_') {
			symbols[f.name] = 'vfunc'
		} else {
			symbols['${f.name}()'] = 'vfunc'
		}
	}
	for t in arrays.concat(types, ...errors) {
		symbols[t.name] = 'vtype'
		fields, _ := struct_fields(t)
		for f in fields {
			symbols['${t.name}.${f.name}'] = 'vfield'
		}
		for m in t.children {
			if m.kind == .method {
				symbols['${t.name}.${m.name}'] = 'vfunc'
			}
		}
	}

	println('.. vernacular: checked')
	println('')
	println('.. scripts/generate-v-client-library-docs.vsh makes this file. Do not edit')
	println('.. it.')
	println('')
	heading('V API', '=')
	println('This page shows each public function and type of the ``vsql`` module.')
	println('')
	println('.. contents::')
	println('   :local:')
	println('')

	heading('Constants', '-')
	for c in consts {
		print_entry('vconst', c.content.trim_space(), '', comment(c), '', symbols, '')
	}

	heading('Functions', '-')
	for f in funcs {
		print_entry('vfunc', declaration_line(f), '', comment(f), '', symbols, '')
	}

	heading('Types', '-')
	for t in types {
		heading(t.name, '~')
		print_type(t, '', symbols)
	}

	// Each SQLSTATE is its own type (see std_2_24_1_sqlstate.v), which links
	// to what its code means in docs/sqlstate.rst.
	if errors.len == 0 {
		return
	}
	heading('SQLSTATE Errors', '-')
	println('An error from vsql is one of these types. To examine the type, use ``is``,')
	println('such as ``err is vsql.SQLState42P01``. All of the types embed')
	println(':vtype:`SQLState`. :doc:`sqlstate` gives the meaning of each SQLSTATE.')
	println('')
	sections := sqlstate_sections()
	for t in errors {
		code := t.name.all_after('SQLState')
		see := if title := sections[code] {
			'See :ref:`${code} <sqlstate:${title}>` for its causes.'
		} else {
			''
		}
		print_type(t, see, symbols)
	}
}

// sqlstate_sections are the titles of the sections of docs/sqlstate.rst (such
// as "``42P01`` table does not exist"), by their SQLSTATE.
fn sqlstate_sections() map[string]string {
	mut sections := map[string]string{}
	lines := os.read_lines('docs/sqlstate.rst') or { []string{} }
	for i, line in lines {
		if line.starts_with('``') && i + 1 < lines.len && lines[i + 1].starts_with('^^^') {
			code := line.all_after('``').all_before('``')
			// The label keeps the inline literal of the title, whose backticks
			// are escaped in the :ref:.
			sections[code] = line.replace('`', '\\`')
		}
	}
	return sections
}

// print_type prints the entry of a type, with its public fields and methods.
// see is added to the end of its comment.
fn print_type(t doc.DocNode, see string, symbols map[string]string) {
	mut sig := declaration_line(t)
	mut text := comment(t)
	if t.content == '' {
		sig, text = declaration(t.name)
	}
	if see != '' {
		text += '\n\n' + see
	}
	fields, content := struct_fields(t)
	code := if content.contains('\n') { content } else { '' }
	print_entry('vtype', sig, code, text, '', symbols, t.name)
	for f in fields {
		rest := f.decl.all_after(' ')
		print_entry('vfield', '${t.name}.${f.name} ${rest}'.trim_space(), '', f.comment,
			'   ', symbols, t.name)
	}
	for m in t.children {
		if m.kind != .method {
			continue
		}
		print_entry('vfunc', declaration_line(m), '', comment(m), '   ', symbols, t.name)
	}
}
