module main

import os
import readline
import term
import term.termios

fn C.siginterrupt(sig i32, flag i32) i32

// interrupt_reads makes a ctrl+c stop a read of stdin that waits for the user,
// when on is true. The read fails, and take_interrupt is true. When on is
// false, the C library starts the read again after on_interrupt. Only readline
// can continue after a read fails, so only its reads stop.
fn interrupt_reads(on bool) {
	C.siginterrupt(C.SIGINT, if on { 1 } else { 0 })
}

// Terminal edits lines with V's readline module.
struct Terminal {
mut:
	rl readline.Readline
	// raw is true when the terminal is in raw mode. It stays in raw mode until
	// close, also while a statement runs. Thus, the terminal does not echo the
	// keys that the user types (or pastes) before the next prompt, because they
	// would show in the wrong place. readline shows them when it reads them.
	raw bool
	// original is the settings of the terminal before raw mode.
	original termios.Termios
	// raw_termios is the raw mode.
	raw_termios termios.Termios
}

// can_edit_lines is true when the user can edit lines: stdin and stdout are a
// terminal, and readline can get its width (readline cannot edit lines on a
// dumb terminal). The name is not is_terminal, because builtin has a function
// with that name on Windows.
fn can_edit_lines() bool {
	if os.is_atty(0) <= 0 || os.is_atty(1) <= 0 || os.getenv('TERM') == 'dumb' {
		return false
	}
	columns, _ := term.get_terminal_size()
	return columns > 0
}

// init prepares readline the first time that vsql uses the terminal. This can
// occur when vsql adds the entries of the history file, before the first line.
fn (mut t Terminal) init() {
	if t.rl.previous_lines.len == 0 {
		// readline uses the first and last entries itself. The history is
		// between them.
		t.rl.previous_lines = [[]rune{}, []rune{}]
		t.rl.skip_empty = true

		// Raw mode does not catch signals, so that ctrl+c gets to on_interrupt.
		// If raw mode caught signals, ctrl+c would only end the input.
		t.rl.enable_raw_mode_nosig()
		if t.rl.is_raw {
			t.raw = true
			t.original = t.rl.orig_termios
			termios.tcgetattr(0, mut t.raw_termios)
			// A panic stops vsql, and does not go back to the end of
			// cli_command (which closes the reader).
			at_exit(restore_terminal) or {}
		}
	}
}

// read_line reads a line after the prompt. When color is true, the line has
// colors while the user types it (see highlight_sql). before is the lines that
// the user typed before it in the same statement.
fn (mut t Terminal) read_line(prompt string, color bool, before string) !string {
	t.init()
	if color {
		start := before.len
		t.rl.highlight_callback = fn [before, start] (text string) string {
			return highlight_sql(before + text, start)
		}
	}

	if t.raw {
		// readline puts the terminal back to orig_termios at the end of each
		// line, which keeps it in raw mode.
		t.rl.is_raw = true
		t.rl.orig_termios = t.raw_termios
	} else {
		t.rl.enable_raw_mode_nosig()
	}

	// readline keeps the row of the cursor in the last line from the line
	// before. This moves the prompt up when that line was wider than the
	// terminal. The cursor is at the start of a new line, so set the row to 0.
	t.rl.cursor_row_offset = 0
	history_len := t.rl.previous_lines.len
	mut eof := false
	interrupt_reads(true)
	line := t.rl.read_line(prompt) or {
		eof = true
		''
	}
	interrupt_reads(false)

	// readline adds every line to the history, but the history is whole
	// statements (see LineReader.end_statement).
	if t.rl.previous_lines.len > history_len {
		t.rl.previous_lines.delete(1)
	}

	if eof {
		// ctrl+c stops the read. Show it as in other shells, and go to a new
		// line for the next prompt.
		if take_interrupt() {
			println('^C')
			return error('interrupted')
		}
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

// restore_terminal puts back the usual settings of a terminal (echo, line
// mode, and the CR to NL and XON/XOFF input flags).
fn restore_terminal() {
	mut t := termios.Termios{}
	if termios.tcgetattr(0, mut t) == 0 {
		t.c_iflag |= termios.flag(int(C.ICRNL) | int(C.IXON))
		t.c_lflag |= termios.flag(int(C.ECHO) | int(C.ICANON) | int(C.IEXTEN))
		termios.tcsetattr(0, C.TCSADRAIN, mut t)
	}
}
