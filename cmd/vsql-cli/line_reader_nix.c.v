module main

import os
import readline
import term
import term.termios

// Terminal edits lines with V's readline module.
struct Terminal {
mut:
	rl readline.Readline
	// raw is set when the terminal has been put in raw mode. It stays in raw
	// mode until close, including while a statement runs, so that keys typed
	// (or pasted) before the next prompt aren't echoed by the terminal, which
	// would show them out of place. readline draws them when it reads them.
	raw bool
	// original is how the terminal was set up before raw mode.
	original termios.Termios
	// raw_termios is the raw mode.
	raw_termios termios.Termios
}

// can_edit_lines is true when lines can be edited. readline needs the width of
// the terminal, and can't edit lines on a dumb terminal. (It isn't called
// is_terminal, which is a function of builtin on Windows.)
fn can_edit_lines() bool {
	if os.is_atty(0) <= 0 || os.is_atty(1) <= 0 || os.getenv('TERM') == 'dumb' {
		return false
	}
	columns, _ := term.get_terminal_size()
	return columns > 0
}

// init sets up readline the first time the terminal is used, which may be to
// add the entries of the history file before the first line is read.
fn (mut t Terminal) init() {
	if t.rl.previous_lines.len == 0 {
		// readline uses the first and last entries itself, the history is
		// between them.
		t.rl.previous_lines = [[]rune{}, []rune{}]
		t.rl.skip_empty = true
		os.signal_opt(.int, restore_terminal_and_exit) or {}

		// Raw mode without catching signals, so that ctrl+c still stops the
		// shell (and rolls back an active transaction) instead of ending the
		// input.
		t.rl.enable_raw_mode_nosig()
		if t.rl.is_raw {
			t.raw = true
			t.original = t.rl.orig_termios
			termios.tcgetattr(0, mut t.raw_termios)
			// A panic exits without going back to the end of cli_command.
			at_exit(restore_terminal) or {}
		}
	}
}

fn (mut t Terminal) read_line(prompt string) !string {
	t.init()

	if t.raw {
		// readline puts the terminal back to orig_termios at the end of each
		// line, which keeps it in raw mode.
		t.rl.is_raw = true
		t.rl.orig_termios = t.raw_termios
	} else {
		t.rl.enable_raw_mode_nosig()
	}

	// readline keeps the row of the cursor within the last line from the line
	// before, which moves the prompt up when that line was wider than the
	// terminal. The cursor is at the start of a new line.
	t.rl.cursor_row_offset = 0
	history_len := t.rl.previous_lines.len
	mut eof := false
	line := t.rl.read_line(prompt) or {
		eof = true
		''
	}

	// readline adds every line to the history, but the history is whole
	// statements (see LineReader.end_statement).
	if t.rl.previous_lines.len > history_len {
		t.rl.previous_lines.delete(1)
	}

	if eof {
		return error('end of input')
	}

	return line
}

fn (mut t Terminal) add_history(entry string) {
	t.init()
	if t.rl.previous_lines.len > 2 && t.rl.previous_lines[1].string() == entry {
		return
	}
	t.rl.previous_lines.insert(1, entry.runes())
}

// close puts the terminal back to how it was before raw mode.
fn (mut t Terminal) close() {
	if t.raw {
		termios.tcsetattr(0, C.TCSADRAIN, mut t.original)
		t.raw = false
		t.rl.is_raw = false
	}
}

// restore_terminal_and_exit handles ctrl+c. The terminal may be in raw mode, so
// it's put back to how a terminal is normally set up before exiting.
fn restore_terminal_and_exit(_ os.Signal) {
	restore_terminal()
	println('')
	exit(130)
}

// restore_terminal puts the terminal back to how a terminal is normally set up.
fn restore_terminal() {
	mut t := termios.Termios{}
	if termios.tcgetattr(0, mut t) == 0 {
		t.c_iflag |= termios.flag(int(C.ICRNL) | int(C.IXON))
		t.c_lflag |= termios.flag(int(C.ECHO) | int(C.ICANON) | int(C.IEXTEN))
		termios.tcsetattr(0, C.TCSADRAIN, mut t)
	}
}
