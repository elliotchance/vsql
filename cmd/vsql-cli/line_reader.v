module main

import os

// LineReader reads the lines typed at the vsql> prompt. In a terminal, the line
// can be edited and the up and down keys go through the statements entered
// before. Otherwise (such as when the input is piped), plain lines are read, so
// scripts work the same.
struct LineReader {
mut:
	terminal Terminal
	is_tty   bool
	// entry is the lines typed since the last finished statement.
	entry []string
}

fn new_line_reader() LineReader {
	return LineReader{
		is_tty: can_edit_lines()
	}
}

// read_line prints the prompt and returns the next line with its line ending,
// or an empty string at the end of the input.
fn (mut r LineReader) read_line(prompt string) string {
	if r.is_tty {
		line := r.terminal.read_line(prompt) or { return '' }
		r.entry << line
		return line + '\n'
	}

	print(prompt)
	os.flush()
	return os.get_raw_line()
}

// end_statement is called when the input so far doesn't end with an unfinished
// statement. The lines since the last time become one entry in the history, so
// a statement over many lines is recalled as one line.
fn (mut r LineReader) end_statement() {
	if r.entry.len == 0 {
		return
	}

	entry := r.entry.map(it.trim_space()).filter(it != '').join(' ')
	r.entry = []
	if entry != '' {
		r.terminal.add_history(entry)
	}
}
