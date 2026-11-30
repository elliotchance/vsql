module main

// Terminal isn't used on Windows. The console already lets a line be edited,
// and has a history, when reading plain lines.
struct Terminal {}

fn can_edit_lines() bool {
	return false
}

fn (mut t Terminal) read_line(prompt string) !string {
	return error('not a terminal')
}

fn (mut t Terminal) add_history(entry string) {}

fn (mut t Terminal) close() {}
