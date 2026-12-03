#!/usr/bin/env -S v

// check-docs-links.vsh checks each link to the docs in the files of the
// repository, such as
// https://vsql.readthedocs.io/en/<version>/<page>.html#<anchor>. The page
// must be in docs/. If the link has an anchor, the anchor must be a heading or
// a label (".. _name:") of that page.
//
// Sphinx makes the anchor of a heading or label like docutils' make_id. The
// anchor is lowercase, and each run of other characters is a "-". Sphinx
// removes a "-" or digit at the start, and a "-" at the end.
import os

fn main() {
	mut anchors := map[string]map[string]bool{} // page -> anchor -> true
	for path in os.walk_ext('docs', '.rst') {
		page := path.all_after('docs/').all_before_last('.rst')
		anchors[page] = page_anchors(os.read_lines(path)!)
	}

	mut errors := 0
	mut links := 0
	files := os.exec_or_panic(['git', 'ls-files']).output.split_into_lines()
	for file in files {
		if file.starts_with('docs/standard/') || !os.is_file(file) {
			continue
		}
		content := os.read_file(file) or { continue }
		if !content.contains('vsql.readthedocs.io/en/') {
			continue
		}
		for i, line in content.split_into_lines() {
			for link in find_links(line) {
				links++
				// A link at the end of a sentence does not include its period.
				url := link.trim_right('.,;:')
				path := url.all_after('/en/').all_after('/')
				page_html := path.all_before('#')
				anchor := if path.contains('#') { path.all_after('#') } else { '' }
				page := if page_html == '' {
					'index'
				} else if page_html.ends_with('/') {
					page_html + 'index'
				} else {
					page_html.trim_string_right('.html')
				}
				where := '${file}:${i + 1}: ${url}'
				if page !in anchors {
					eprintln('${where}: there is no docs/${page}.rst')
					errors++
				} else if anchor != '' && anchor !in anchors[page] {
					eprintln('${where}: docs/${page}.rst has no heading or label for #${anchor}')
					errors++
				}
			}
		}
	}

	if errors > 0 {
		eprintln('${errors} broken links to the docs')
		exit(1)
	}
	println('${links} links to the docs are OK')
}

// find_links are the links to the docs in a line, each up to the first
// character that cannot be in it (such as a quote or a space).
fn find_links(line string) []string {
	mut links := []string{}
	mut rest := line
	for {
		start := rest.index('vsql.readthedocs.io/en/') or { break }
		rest = rest[start..]
		mut end := 0
		for end < rest.len && rest[end] !in ' \t"\'`()<>[]{}'.bytes() {
			end++
		}
		links << rest[..end]
		rest = rest[end..]
	}
	return links
}

// page_anchors are the anchors of the headings and labels of a page.
fn page_anchors(lines []string) map[string]bool {
	mut anchors := map[string]bool{}
	for i, line in lines {
		if line.starts_with('.. _') && line.ends_with(':') {
			anchors[make_id(line.trim_string_left('.. _').trim_string_right(':'))] = true
		}
		if i + 1 < lines.len && is_heading(line, lines[i + 1]) {
			anchors[make_id(line)] = true
		}
	}
	return anchors
}

// is_heading is true when title is underlined by underline: a punctuation
// character repeated at least as long as the title.
fn is_heading(title string, underline string) bool {
	if title.trim_space() == '' || title.starts_with(' ') || underline.len < title.len
		|| underline.len < 2 {
		return false
	}
	c := underline[0]
	if !c.is_letter() && !c.is_digit() && c != 32 && underline.trim(c.ascii_str()) == '' {
		return title.trim(c.ascii_str()) != ''
	}
	return false
}

// make_id is the anchor that Sphinx (docutils) makes for a heading or label.
fn make_id(text string) string {
	mut id := []u8{}
	for c in text.to_lower().bytes() {
		if c.is_letter() || c.is_digit() {
			id << c
		} else if id.len > 0 && id.last() != 45 {
			id << 45
		}
	}
	return id.bytestr().trim_left('-0123456789').trim_right('-')
}
