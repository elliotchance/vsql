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
	// history_file is open (to append) when the history file can be written,
	// and last_entry is the last entry in the history.
	history_file ?os.File
	last_entry   string
}

// default_history_path is the history file when -history isn't given, so that
// every session of the same user shares the history.
fn default_history_path() string {
	return os.join_path(os.home_dir(), '.vsql_history')
}

// new_line_reader returns a LineReader. In a terminal, the history starts with
// the entries in the history file (so up starts with the last one), and each
// statement is appended to the file, which is created if it doesn't exist. The
// history file isn't used when the input isn't a terminal, so scripts don't
// fill it.
//
// If the file can't be read or written, a warning is printed and the session
// goes on without it. It's only tried once, so the shell has to be restarted
// after fixing it.
fn new_line_reader(history_path string) LineReader {
	mut r := LineReader{
		is_tty: can_edit_lines()
	}
	if !r.is_tty || history_path == '' {
		return r
	}

	if os.exists(history_path) {
		lines := os.read_lines(history_path) or {
			println("Warning: Can't read the history file ${history_path}. Restart vsql after fixing it.\n")
			[]string{}
		}
		for line in lines {
			if line.trim_space() != '' {
				r.add_history(line.trim_space())
			}
		}
	}

	if f := os.open_append(history_path) {
		r.history_file = f
	} else {
		println("Warning: Can't write to the history file ${history_path}, so statements won't be saved to it. Restart vsql after fixing it.\n")
	}

	return r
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
	if entry == '' || entry == r.last_entry {
		return
	}

	r.add_history(entry)
	if mut f := r.history_file {
		f.writeln(entry) or {}
		f.flush()
		r.history_file = f
	}
}

// add_history adds an entry to the history, unless it's the same as the last
// one.
fn (mut r LineReader) add_history(entry string) {
	if entry == r.last_entry {
		return
	}
	r.last_entry = entry
	r.terminal.add_history(entry)
}

// close closes the history file and puts the terminal back to how it was
// before the first line was read. It can be called more than once.
fn (mut r LineReader) close() {
	if mut f := r.history_file {
		f.close()
		r.history_file = none
	}
	if r.is_tty {
		r.terminal.close()
	}
}
