module main

import vsql

// A value in the SQL has the same color as the value in a table (see
// value_color). These are the other colors of the SQL: key words, parameters
// and comments.
const color_keyword = '\x1b[1;34m' // bold blue
const color_parameter = '\x1b[4m' // underlined, with no color
const color_comment = '\x1b[3;90m' // gray italic

// highlight_keywords are the words highlighted as key words: the reserved
// words, and the key words of vsql extensions (the same as "vsql app").
const highlight_keywords = new_highlight_keywords()

fn new_highlight_keywords() map[string]bool {
	mut words := map[string]bool{}
	for word in vsql.reserved_words() {
		words[word] = true
	}
	for word in vsql.extension_keywords() {
		words[word] = true
	}

	return words
}

// highlight_sql returns text[start..] with ANSI colors for the key words,
// strings, numbers, parameters and comments. The text before start is the
// lines that the user typed before it in the same statement. Thus, a string or
// comment that is open at the end of those lines continues. The user usually
// did not finish the text, so a string or comment without its end goes to the
// end of the text. highlight_sql adds only colors, so the text that the user
// sees does not change.
fn highlight_sql(text string, start int) string {
	mut out := []u8{cap: text.len * 2}
	mut i := 0
	for i < text.len {
		end, color := next_highlight_token(text, i)
		if end > start {
			from := if i > start { i } else { start }
			if color == '' {
				out << text[from..end].bytes()
			} else {
				out << color.bytes()
				out << text[from..end].bytes()
				out << color_reset.bytes()
			}
		}
		i = end
	}

	return out.bytestr()
}

// next_highlight_token returns the end of the token at i and its color, which
// is empty when the token has no color. A token always has at least one byte.
// Thus, the text that has no color (spaces, operators and names) is one byte at
// a time, or a full word or quoted name.
fn next_highlight_token(text string, i int) (int, string) {
	c := text[i]
	next := if i + 1 < text.len { text[i + 1] } else { u8(0) }
	match true {
		c == `-` && next == `-` {
			return end_of_line(text, i), color_comment
		}
		c == `/` && next == `*` {
			end := text.index_after('*/', i + 2) or { return text.len, color_comment }
			return end + 2, color_comment
		}
		c == `'` {
			return end_of_quoted(text, i, `'`), color_string
		}
		c == `"` {
			return end_of_quoted(text, i, `"`), ''
		}
		c.is_digit() || (c == `.` && next.is_digit()) {
			return end_of_number(text, i), color_number
		}
		c == `?` {
			return i + 1, color_parameter
		}
		c == `$` && next.is_digit() {
			mut end := i + 1
			for end < text.len && text[end].is_digit() {
				end++
			}
			return end, color_parameter
		}
		is_word_byte(c) {
			mut end := i + 1
			for end < text.len && (is_word_byte(text[end]) || text[end].is_digit()) {
				end++
			}
			word := text[i..end].to_upper()
			// A binary string literal, such as X'0A1B', has no space before
			// the quote.
			if word == 'X' && end < text.len && text[end] == `'` {
				return end_of_quoted(text, end, `'`), color_binary
			}
			// A datetime or interval literal, such as DATE '2026-12-02', is
			// yellow from the key word to the end of the string. The
			// qualifier of an interval (such as DAY TO SECOND) is key words.
			if word in ['DATE', 'TIME', 'TIMESTAMP', 'INTERVAL'] {
				mut quote := end
				for quote < text.len && text[quote] in [` `, `\t`] {
					quote++
				}
				if quote < text.len && text[quote] == `'` {
					return end_of_quoted(text, quote, `'`), color_datetime
				}
			}
			if word in ['TRUE', 'FALSE', 'UNKNOWN'] {
				return end, color_boolean
			}
			if word == 'NULL' {
				return end, color_null
			}
			if word in highlight_keywords {
				return end, color_keyword
			}
			return end, ''
		}
		else {
			return i + 1, ''
		}
	}
}

// is_word_byte is true for a byte that starts a word (a key word or a name).
// The bytes of a character that is not ASCII are part of a word. Thus, a key
// word that is part of a longer name has no color.
fn is_word_byte(c u8) bool {
	return c.is_letter() || c == `_` || c >= 0x80
}

// end_of_line is the position of the line ending after i, or the end of the
// text.
fn end_of_line(text string, i int) int {
	return text.index_after('\n', i) or { text.len }
}

// end_of_quoted is the end of a string or a quoted name that starts at i. A
// quote is doubled inside it.
fn end_of_quoted(text string, i int, quote u8) int {
	mut end := i + 1
	for end < text.len {
		if text[end] == quote {
			if end + 1 < text.len && text[end + 1] == quote {
				end += 2
				continue
			}
			return end + 1
		}
		end++
	}

	return text.len
}

// end_of_number is the end of a number that starts at i, such as 12, 1_000,
// 1.5, .5, 1.5E-3 or 0xFF.
fn end_of_number(text string, i int) int {
	mut end := i
	for end < text.len {
		c := text[end]
		if (c == `e` || c == `E`) && end + 1 < text.len && (text[end + 1] == `+`
			|| text[end + 1] == `-`) {
			end += 2
		} else if c.is_alnum() || c == `_` || c == `.` {
			end++
		} else {
			break
		}
	}

	return end
}
