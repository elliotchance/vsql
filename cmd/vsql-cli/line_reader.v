module main

import os

// LineReader reads the lines that the user types at the vsql> prompt. In a
// terminal, the user can edit the line, and the up and down keys go through the
// statements that the user typed before. In other cases (such as input from a
// pipe), LineReader reads plain lines, so scripts work the same.
struct LineReader {
mut:
	terminal Terminal
	is_tty   bool
	// color is true when the line has colors while the user types it (no
	// -no-color).
	color bool
	// entry is the lines typed since the last finished statement.
	entry []string
	// history_file is open (to append) when vsql can write to the history file.
	// last_entry is the last entry in the history.
	history_file ?os.File
	last_entry   string
}

// default_history_path is the history file when there is no -history. Thus,
// all of the sessions of the same user share the history.
fn default_history_path() string {
	return os.join_path(os.home_dir(), '.vsql_history')
}

// new_line_reader returns a LineReader. In a terminal, the history starts with
// the entries in the history file (so up starts with the last entry). Each
// statement is added to the end of the file, and the file is created if it does
// not exist. If color is true, each line has colors while the user types it
// (see highlight.v). When the input is not a terminal, the history file is not
// used, so scripts do not fill it.
//
// If vsql cannot read or write the file, it prints a warning and the session
// continues without the file. vsql tries only one time, so you must start the
// shell again after you correct the problem.
fn new_line_reader(history_path string, color bool) LineReader {
	is_tty := can_edit_lines()
	mut r := LineReader{
		is_tty: is_tty
		color:  color && is_tty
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

// read_line prints the prompt and returns the next line with its "\n" at the
// end, or an empty string at the end of the input. A ctrl+c is an error. It
// discards the lines of the statement that the user was typing, and the caller
// must discard them too.
fn (mut r LineReader) read_line(prompt string) !string {
	// A ctrl+c from before the prompt (such as when a result was printed) does
	// not discard the next line.
	take_interrupt()

	if r.is_tty {
		before := if r.color { r.entry.map(it + '\n').join('') } else { '' }
		colored_prompt := if r.color { color_frame + prompt + color_reset } else { prompt }
		line := r.terminal.read_line(colored_prompt, r.color, before) or {
			if err.msg() == 'interrupted' {
				r.entry = []
				return err
			}
			return ''
		}
		r.entry << line
		return line + '\n'
	}

	// A ctrl+c does not stop the read (see interrupt_reads), so the line that
	// it reads is discarded.
	print(prompt)
	os.flush()
	line := os.get_raw_line()
	if take_interrupt() {
		return error('interrupted')
	}
	return line
}

// end_statement is called when the input until now does not end with an
// unfinished statement. The lines since the last call become one entry in the
// history. Thus, the history shows a statement on many lines as one line.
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

// add_history adds an entry to the history, but not when it is the same as the
// last entry.
fn (mut r LineReader) add_history(entry string) {
	if entry == r.last_entry {
		return
	}
	r.last_entry = entry
	r.terminal.add_history(entry)
}

// close closes the history file and puts the terminal back to how it was
// before the first line. You can call it more than one time.
fn (mut r LineReader) close() {
	if mut f := r.history_file {
		f.close()
		r.history_file = none
	}
	if r.is_tty {
		r.terminal.close()
	}
}
