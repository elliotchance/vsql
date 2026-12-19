#!/usr/bin/env -S v

// check-function-index.vsh checks that the table of docs/functions-index.rst
// has one row for each function of the docs/functions-*.rst pages (each
// heading underlined with ^), and the other way around. Each row must link to the function's heading, have a
// description, have the category of its page (the page's title without
// " Functions"), and be in alphabetical order.
//
// A function whose page says "``X`` is another name for ``Y``" is an alias: its
// row links with :alias: (shown in italics) instead of :ref:, and its
// description is "Same as ``Y``". Only an alias uses :alias:.
import os

struct Row {
	name        string
	page        string
	description string
	category    string
	is_alias    bool
}

fn main() {
	// The functions of each page, and the category of each page.
	mut functions := map[string]string{} // name -> page
	mut categories := map[string]string{} // page -> category
	mut aliases := map[string]string{} // alias name -> function name
	for path in os.glob('docs/functions-*.rst')! {
		page := os.file_name(path).all_before_last('.rst')
		if page == 'functions-index' {
			continue
		}
		lines := os.read_lines(path)!
		categories[page] = page_title(lines).trim_string_right(' Functions')
		mut current := ''
		for i := 0; i < lines.len; i++ {
			if i + 1 < lines.len && is_name(lines[i]) && lines[i + 1].len > 0
				&& lines[i + 1].trim('^') == '' {
				current = lines[i]
				functions[current] = page
			}
			prefix := '``${current}`` is another name for ``'
			if current != '' && lines[i].starts_with(prefix) {
				aliases[current] = lines[i].all_after(prefix).all_before('``')
			}
		}
	}

	mut rows := []Row{}
	lines := os.read_lines('docs/functions-index.rst')!
	for i, line in lines {
		if line.starts_with('   * - :ref:`') || line.starts_with('   * - :alias:`') {
			target := line.all_after('`').all_before_last('`')
			rows << Row{
				name:        target.all_before(' <')
				page:        target.all_after('<').all_before(':')
				description: if i + 1 < lines.len {
					lines[i + 1].trim_string_left('     - ')
				} else {
					''
				}
				category:    if i + 2 < lines.len {
					lines[i + 2].trim_string_left('     - ')
				} else {
					''
				}
				is_alias:    line.starts_with('   * - :alias:`')
			}
		}
	}

	mut errors := []string{}
	mut seen := map[string]bool{}
	for i, row in rows {
		if row.name in seen {
			errors << '${row.name} is in the table more than once'
		}
		seen[row.name] = true
		if row.name !in functions {
			errors << '${row.name} is in the table, but has no heading in docs/functions-*.rst'
			continue
		}
		page := functions[row.name]
		if row.page != page {
			errors << '${row.name} links to ${row.page}, but its heading is in ${page}'
		}
		if row.description == '' || row.description.starts_with('* - ') {
			errors << '${row.name} has no description'
		}
		if row.category != categories[page] {
			errors << '${row.name} has the category "${row.category}", but ${page} is "${categories[page]}"'
		}
		if row.name in aliases {
			if !row.is_alias {
				errors << '${row.name} is another name for ${aliases[row.name]}, so it must use :alias:'
			}
			if row.description != 'Same as ``${aliases[row.name]}``' {
				errors << '${row.name} must have the description "Same as ``${aliases[row.name]}``"'
			}
		} else if row.is_alias {
			errors << '${row.name} uses :alias:, but its page doesn\'t say "``${row.name}`` is another name for ``...``"'
		}
		if i > 0 && rows[i - 1].name >= row.name {
			errors << '${row.name} is not in alphabetical order (after ${rows[i - 1].name})'
		}
	}
	mut names := functions.keys()
	names.sort()
	for name in names {
		if name !in seen {
			errors << '${name} (${functions[name]}) is missing from docs/functions-index.rst'
		}
	}

	for e in errors {
		println(e)
	}
	if errors.len > 0 {
		exit(1)
	}
	println('${rows.len} functions')
}

// is_name is a function heading, such as ABS or LOG10.
fn is_name(s string) bool {
	if s.len == 0 || !s[0].is_capital() {
		return false
	}
	for c in s {
		if !c.is_capital() && !c.is_digit() && c != `_` {
			return false
		}
	}
	return true
}

// page_title is the title of a page: the first line that is underlined with =.
// The title is not the first line when the page starts with a comment, such as
// ".. vernacular: checked".
fn page_title(lines []string) string {
	for i := 0; i + 1 < lines.len; i++ {
		if lines[i] != '' && lines[i + 1] != '' && lines[i + 1].trim('=') == '' {
			return lines[i]
		}
	}
	return ''
}
