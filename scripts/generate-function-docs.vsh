#!/usr/bin/env -S v

// generate-function-docs.vsh writes the descriptions of the built-in functions
// (vsql.function_docs(), which VSQL.FUNCTIONS also shows) into the docs, so
// that they are always the same:
//
// - The table of docs/functions-index.rst (everything after its header row)
//   has a row for each function, with its short description and category. A
//   function whose long description starts "``X`` is another name for" is an
//   alias, which is linked with :alias: instead of :ref:.
// - The long description of each function is in the page of its category
//   (the docs/functions-*.rst page titled "<category> Functions"), after the
//   types of the function (one or more code blocks after its heading) and
//   before its first "**...**" line (such as **Examples**). The rest of the
//   page is not changed.
//
// Each function must have a heading in the page of its category, and each
// heading must be a function.
//
// Run from the repo root: $ make snippets
import os
import vsql

const index_path = 'docs/functions-index.rst'
const index_header = '     - Category'

fn main() {
	// The page of each category.
	mut pages := map[string]string{}
	for path in os.glob('docs/functions-*.rst')! {
		if path != index_path {
			// The title is the first line, or the line after the marker
			// ".. vernacular: checked" and a blank line.
			title := os.read_lines(path)!.filter(it != '' && !it.starts_with('..'))[0]
			pages[title.trim_string_right(' Functions')] = path
		}
	}

	docs := vsql.function_docs()
	mut by_name := map[string]vsql.FunctionDoc{}
	mut errors := []string{}
	for doc in docs {
		by_name[doc.name] = doc
		if doc.category !in pages {
			errors << '${doc.name}: there is no page titled "${doc.category} Functions"'
		}
	}

	mut seen := map[string]bool{}
	for _, path in pages {
		lines := os.read_lines(path)!
		mut out := []string{}
		mut i := 0
		for i < lines.len {
			if !is_heading(lines, i) {
				out << lines[i]
				i++
				continue
			}
			name := lines[i]
			out << lines[i..i + 2]
			i += 2
			doc := by_name[name] or {
				errors << "${path}: ${name} isn't in vsql.function_docs()"
				continue
			}
			if pages[doc.category] != path {
				errors << '${path}: ${name} has the category ${doc.category}'
			}
			seen[name] = true

			// The types: code blocks and the blank lines around them.
			for i < lines.len {
				if lines[i] == '' || lines[i].starts_with(' ') {
					out << lines[i]
					i++
				} else if lines[i].starts_with('.. code-block::') {
					out << lines[i]
					i++
				} else {
					break
				}
			}
			out << doc.long_description.split_into_lines()
			out << ''
			for i < lines.len && !lines[i].starts_with('**') && !is_heading(lines, i) {
				i++
			}
		}
		os.write_file(path, out.join('\n') + '\n')!
	}
	for doc in docs {
		if doc.name !in seen {
			errors << '${doc.name} has no heading in ${pages[doc.category]}'
		}
	}

	text := os.read_file(index_path)!
	if !text.contains('\n' + index_header + '\n') {
		errors << '${index_path} has no line: ${index_header}'
	}
	if errors.len > 0 {
		for e in errors {
			eprintln(e)
		}
		exit(1)
	}

	mut index := text.all_before('\n' + index_header + '\n') + '\n' + index_header + '\n'
	for doc in docs {
		role := if doc.long_description.starts_with('``${doc.name}`` is another name for ``') {
			'alias'
		} else {
			'ref'
		}
		page := os.file_name(pages[doc.category]).all_before_last('.rst')
		index += '   * - :${role}:`${doc.name} <${page}:${doc.name}>`\n'
		index += '     - ${doc.short_description}\n'
		index += '     - ${doc.category}\n'
	}
	os.write_file(index_path, index)!
}

// is_heading is true if lines[i] is the heading of a function, such as ABS or
// LOG10, underlined with ^.
fn is_heading(lines []string, i int) bool {
	if i + 1 >= lines.len || lines[i].len == 0 || lines[i + 1].len == 0
		|| lines[i + 1].trim('^') != '' {
		return false
	}
	for c in lines[i] {
		if !c.is_capital() && !c.is_digit() && c != `_` {
			return false
		}
	}
	return true
}
