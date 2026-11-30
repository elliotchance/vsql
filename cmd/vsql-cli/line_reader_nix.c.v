module main

import os
import readline
import term
import term.termios

// Terminal edits lines with V's readline module.
struct Terminal {
mut:
	rl readline.Readline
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
	}
}

fn (mut t Terminal) read_line(prompt string) !string {
	t.init()

	// Raw mode without catching signals, so that ctrl+c still stops the shell
	// (and rolls back an active transaction) instead of ending the input.
	t.rl.enable_raw_mode_nosig()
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

// restore_terminal_and_exit handles ctrl+c. The terminal may be in raw mode, so
// it's put back to how a terminal is normally set up before exiting.
fn restore_terminal_and_exit(_ os.Signal) {
	mut t := termios.Termios{}
	if termios.tcgetattr(0, mut t) == 0 {
		t.c_iflag |= termios.flag(int(C.ICRNL) | int(C.IXON))
		t.c_lflag |= termios.flag(int(C.ECHO) | int(C.ICANON) | int(C.IEXTEN))
		termios.tcsetattr(0, C.TCSADRAIN, mut t)
	}
	println('')
	exit(130)
}
