module main

// Terminal is not used on Windows. When vsql reads plain lines, the console
// already lets the user edit a line, and it has a history.
struct Terminal {}

fn can_edit_lines() bool {
	return false
}

fn (mut t Terminal) read_line(prompt string, color bool, before string) !string {
	return error('not a terminal')
}

fn (mut t Terminal) add_history(entry string) {}

fn (mut t Terminal) close() {}

// restore_terminal does nothing, because vsql does not change the console.
fn restore_terminal() {}
