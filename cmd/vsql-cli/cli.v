module main

import cli
import os
import strings
import term
import time
import vsql

fn register_cli_command(mut cmd cli.Command) {
	mut cli_cmd := cli.Command{
		name:        'cli'
		usage:       '[file...]'
		description: 'Run SQL in a vsql file, or in memory without a file'
		execute:     cli_command
	}
	cli_cmd.add_flag(cli.Flag{
		flag:          .bool
		name:          'autocommit'
		default_value: ['true']
		description:   'Commit each statement that is not inside a START TRANSACTION (default true). The SQL standard has no autocommit, which is the same as -autocommit=false'
	})
	cli_cmd.add_flag(cli.Flag{
		flag:          .string
		name:          'history'
		default_value: [default_history_path()]
		description:   'The file that keeps the history of the statements entered in a terminal, which is shared by every session that uses it (default ~/.vsql_history). Up starts with its last statement, and each statement entered is appended to it'
	})
	cli_cmd.add_flag(cli.Flag{
		flag:        .bool
		name:        'no-color'
		description: 'Do not add colors. By default, the SQL has colors while it is typed in a terminal, and so do the values of a -format table result that goes to a terminal'
	})
	cli_cmd.add_flag(cli.Flag{
		flag:          .string
		name:          'format'
		default_value: ['table']
		description:   'How the rows of a result are shown: table (the default), vertical (each value on its own line, after its column name), json (each value on its own line, the same as "vsql out -format json"), compactjson (on one line), csv, tsv or sqlite (separated by | without padding, like sqlite3)'
	})
	cli_cmd.add_flag(cli.Flag{
		flag:        .bool
		name:        'no-column-names'
		description: 'Leave out the column names: the first lines of a table, the names before the values of vertical, the first line of csv or tsv, and each row of json or compactjson is an array instead of an object'
	})
	cli_cmd.add_flag(cli.Flag{
		flag:          .string
		name:          'null'
		default_value: ['NULL']
		description:   'Show NULL as this with -format table, vertical, csv, tsv or sqlite (default NULL)'
	})
	cli_cmd.add_flag(cli.Flag{
		flag:        .string_array
		name:        'execute'
		description: 'Run the statements and exit, instead of reading them from the input. The last statement does not need a semicolon. Can be given more than once, and they are run in order. It stops at the first statement that fails, with exit code 1'
	})
	add_files_flags(mut cli_cmd)
	add_extension_flag(mut cli_cmd)
	cmd.add_command(cli_cmd)
}

fn cli_command(cmd cli.Command) ! {
	execute := cmd.flags.get_strings('execute')!
	if execute.len == 0 {
		print_version()
		println('')
	}

	// The file is the default SQL-server, and the other files are attached to
	// the default SQL-connection as more catalogs. CONNECT TO can connect to
	// other files. Without a file, the database is in memory.
	load_extension_flags(cmd)
	file := if cmd.args.len > 0 { cmd.args[0] } else { ':memory:' }
	catalogs := if cmd.args.len > 1 { cmd.args[1..] } else { []string{} }
	mut agent := vsql.new_agent(file, catalogs: catalogs, files: file_aliases(cmd)!)
	autocommit := cmd.flags.get_bool('autocommit')!
	history_path := cmd.flags.get_string('history')!
	color := !cmd.flags.get_bool('no-color')! && !no_color_env()
	format := cmd.flags.get_string('format')!
	if format !in cli_formats {
		return error('-format must be table, vertical, json, compactjson, csv, tsv or sqlite, not "${format}"')
	}
	options := ResultOptions{
		format:       format
		column_names: !cmd.flags.get_bool('no-column-names')!
		null_value:   cmd.flags.get_string('null')!
		bands:        execute.len == 0
		color:        color && can_color_output()
	}
	if options.null_value != 'NULL' && format in ['json', 'compactjson'] {
		return error('-null needs -format table, vertical, csv, tsv or sqlite')
	}

	// Connect before the first statement, so that a problem with the file shows
	// immediately.
	agent.connect_default()!
	handle_interrupt(&agent)

	if execute.len > 0 {
		run_statements(mut agent, execute, autocommit, options)
		return
	}

	// Each statement is a <direct SQL statement>, so it ends with a semicolon
	// and can be over many lines.
	//
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>
	mut unfinished := ''
	mut reader := new_line_reader(history_path, color)
	defer {
		reader.close()
	}
	for {
		// An empty string means there is no more input. This occurs when the
		// statements come through a pipe, such as:
		//
		//   echo "VALUES CURRENT_CATALOG;" | vsql cli
		line := reader.read_line(if unfinished == '' { 'vsql> ' } else { '   -> ' }) or {
			// ctrl+c discards the statement that is not finished, and shows a
			// new prompt.
			unfinished = ''
			continue
		}
		if line == '' {
			println('')
			break
		}

		// "exit" is a text command that stops the shell. ctrl+c does not stop
		// it.
		if unfinished == '' && line.trim_space() == 'exit' {
			break
		}

		statements, rest := vsql.split_terminated_statements(unfinished + line)
		unfinished = rest
		if unfinished == '' {
			reader.end_statement()
		}
		for stmt in statements {
			// On a line of its own, in case the statement ends with a -- comment.
			run_direct(mut agent, stmt + '\n;', autocommit, options)
		}
	}
	reader.close()

	// A statement without a semicolon at the end of the input is a syntax
	// error.
	if unfinished != '' {
		run_direct(mut agent, unfinished, autocommit, options)
	}

	// Without autocommit, vsql commits an SQL-transaction that is still active
	// at the end. vsql rolls it back if autocommit is on and a START
	// TRANSACTION is not finished.
	//
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 3.a
	agent.close(!autocommit) or { print_error('Error', err, options.color) }
}

// run_statements runs the statements of -execute and exits. Unlike the input
// of the shell, the last statement does not need a semicolon (like psql -c).
// It stops at the first statement that fails, and exits with 1.
fn run_statements(mut agent vsql.Agent, execute []string, autocommit bool, options ResultOptions) {
	for sql in execute {
		mut statements, rest := vsql.split_terminated_statements(sql)
		// The semicolon is on a line of its own, in case the statement ends
		// with a -- comment.
		statements = statements.map(it + '\n;')
		if rest != '' {
			statements << rest.trim_space() + '\n;'
		}

		for stmt in statements {
			if !run_direct(mut agent, stmt, autocommit, options) {
				// Roll back an SQL-transaction that is still active (without
				// autocommit), because the statements after this one did not
				// run.
				agent.close(false) or {}
				exit(1)
			}
		}
	}

	// Without autocommit, an SQL-transaction that is still active is committed,
	// the same as at the end of the input of the shell.
	agent.close(!autocommit) or {
		print_error('Error', err, options.color)
		exit(1)
	}
}

// run_direct runs a statement and prints its result. The rows (if there are
// any) are first, then the warnings and notices, and then the status (such as
// "2 rows (1 ms)"). These lines have no empty lines between them, and one empty
// line after them. It returns false when the statement failed.
fn run_direct(mut agent vsql.Agent, stmt string, autocommit bool, options ResultOptions) bool {
	start := time.ticks()
	result := run_interruptible(mut agent, stmt, autocommit) or {
		print_error('Error', err, options.color)
		return false
	}

	// The time is how long the statement took, not how long it takes to print
	// its result (see format_time). The parts are the times that it waited for
	// locks, for the disk and for SLEEP.
	time_text := format_time(time.ticks() - start, [
		TimePart{'lock wait', result.elapsed_lock.milliseconds()},
		TimePart{'disk wait', result.elapsed_io.milliseconds()},
		TimePart{'sleep', result.elapsed_sleep.milliseconds()},
	])
	// A CALL can have a msg and a row with its OUT and INOUT parameters.
	mut total_rows := 0
	if result.columns.len > 0 {
		total_rows = print_result(result, options) or {
			print_error('Error', err, options.color)
			return false
		}
	}
	status := if result.msg != '' {
		result.msg
	} else {
		'${total_rows} ${vsql.pluralize(total_rows, 'row')}'
	}

	for warning in agent.warnings {
		// 02000 (no data) is a completion condition, not a warning.
		prefix := if vsql.sqlstate_from_int(warning.code()).starts_with('02') {
			'Notice'
		} else {
			'Warning'
		}
		println(message_line(prefix, warning, options.color))
	}

	println('${status} (${time_text})\n')
	return true
}

// print_error prints an error, a warning or a notice (prefix) with its
// SQLSTATE, and an empty line after it. If color is true, the start of the
// message (such as "Error 42601:") has a color (see error_heading).
fn print_error(prefix string, err IError, color bool) {
	println(message_line(prefix, err, color) + '\n')
}

// message_line is the line of an error, a warning or a notice (prefix), such
// as "Error 42601: syntax error", without an empty line after it.
fn message_line(prefix string, err IError, color bool) string {
	if err.code() > 0 {
		sqlstate := vsql.sqlstate_from_int(err.code())
		return '${error_heading('${prefix} ${sqlstate}:', color)} ${err.msg()}'
	}
	return '${error_heading('ERROR:', color)} ${err}'
}

// error_heading is the start of a message, before the text of the message. If
// color is true, the start of an error ("Error" or "ERROR") is red. The start
// of a warning is yellow, and the start of a notice is gray.
fn error_heading(heading string, color bool) string {
	if !color {
		return heading
	}
	start := heading.to_upper()
	heading_color := if start.starts_with('ERROR') {
		color_error
	} else if start.starts_with('WARNING') {
		color_warning
	} else if start.starts_with('NOTICE') {
		color_notice
	} else {
		return heading
	}
	return heading_color + heading + color_reset
}

// cli_formats are the values of -format.
const cli_formats = ['table', 'vertical', 'json', 'compactjson', 'csv', 'tsv', 'sqlite']

// ResultOptions are how the rows of a result are shown: -format,
// -no-column-names and -null. bands is false with -execute, which does not
// show a table in bands (see print_table). color is true when a table has
// colors (no -no-color, and the output is a terminal).
struct ResultOptions {
	format       string
	column_names bool
	null_value   string
	bands        bool
	color        bool
}

// print_result prints the rows of a result in the format of -format, and
// returns the number of rows.
// The results of a query are printed in writes of about output_buffer_size
// bytes, because a write for each line is slow on a terminal.
const output_buffer_size = 65536

// flush_output prints the lines in out when there are enough of them.
fn flush_output(mut out strings.Builder) {
	if out.len >= output_buffer_size {
		print(out.str())
	}
}

fn print_result(result vsql.Result, options ResultOptions) !int {
	if options.format == 'table' {
		return print_table(result, options.column_names, options.null_value, options.bands,
			options.color)
	}
	if options.format == 'vertical' {
		return print_vertical(result, options.column_names, options.null_value)
	}
	if options.format == 'sqlite' {
		return print_sqlite(result, options.column_names, options.null_value)
	}

	mut sb := strings.new_builder(1024)
	names := result.columns.map(it.name.sub_entity_name)
	total_rows := match options.format {
		'csv' {
			write_delimited(mut sb, result, names, `,`, options.column_names, options.null_value)!
		}
		'tsv' {
			write_delimited(mut sb, result, names, `\t`, options.column_names, options.null_value)!
		}
		else { write_json(mut sb, result, names, options.format == 'json', options.column_names)! }
	}
	print(sb.str())

	return total_rows
}

// print_sqlite prints the rows of a result like the list mode of sqlite3, and
// returns the number of rows. A | separates the values, with no padding or
// quotes. Thus, the output is shorter than a table, but a | in a value looks
// the same as a separator:
//
//   NAME|PRICE
//   Bagel|2.25
//   Coffee|4.50
//
// The first line is the column names, unless column_names is false. Nothing is
// printed when there are no rows. A NULL is shown as null_value.
fn print_sqlite(result vsql.Result, column_names bool, null_value string) !int {
	mut out := strings.new_builder(output_buffer_size)
	defer {
		print(out.str())
	}
	mut total_rows := 0
	for row in result {
		check_interrupt()!
		if total_rows == 0 && column_names {
			out.writeln(result.columns.map(it.name.sub_entity_name).join('|'))
		}
		mut cells := []string{}
		for column in result.columns {
			value := row.get_column(column)!
			cells << if value.is_null { null_value } else { value.str() }
		}
		out.writeln(cells.join('|'))
		total_rows++
		flush_output(mut out)
	}

	return total_rows
}

// print_table prints the rows of a result as a table, and returns the number of
// rows:
//
//   NAME   | PRICE
//   -------+------
//   Bagel  |  2.25
//   Coffee |  4.50
//
// Numbers are right-aligned so that their digits line up. Nothing is printed
// when there are no rows. When column_names is false, the column names and the
// line under them are left out. A NULL is shown as null_value.
//
// A value with newlines is printed on more than one line, and the row is as
// tall as its tallest value. A divider separates a row of more than one line
// from the rows next to it, so that it reads as one row. There is only ever
// one divider between two rows (also under the column names), and none at the
// start or end of the table:
//
//   NAME   | PRICE
//   -------+------
//   Bagel  |  2.25
//   -------+------
//   Coffee |  4.50
//   (hot)  |
//   -------+------
//   Tea    |  3.00
//
// When bands_allowed is true and the table is wider than the terminal, the
// columns are in numbered bands that each fit in the terminal. The column
// names have one line for each band, and each row has the same lines. Thus,
// each row has more than one line, and a divider separates the rows:
//
//   1 | NAME   | PRICE
//   2 | DESCRIPTION
//   --+-------------------
//   1 | Bagel  |  2.25
//   2 | Freshly baked
//   --+-------------------
//   1 | Coffee |  4.50
//   2 | Single origin
//
// A column that is wider than the terminal on its own is wrapped. The output
// does not change when it is not a terminal (such as a file or a pipe).
//
// If color is true, the column names are bold, and each value has the color of
// its type (see value_color) on each of its lines. The lines between the cells,
// the dividers and the numbers of the bands are gray.
fn print_table(result vsql.Result, column_names bool, null_value string, bands_allowed bool, color bool) !int {
	// rows has the lines of each value of each row, and colors has the color of
	// each value of each row. Without color, every row has the same empty
	// colors.
	no_colors := []string{len: result.columns.len}
	mut rows := [][][]string{}
	mut colors := [][]string{}
	for row in result {
		check_interrupt()!
		mut cells := [][]string{}
		mut cell_colors := []string{cap: if color { result.columns.len } else { 0 }}
		for column in result.columns {
			value := row.get_column(column)!
			cells << cell_lines(if value.is_null { null_value } else { value.str() })
			if color {
				cell_colors << value_color(value)
			}
		}
		rows << cells
		colors << if color { cell_colors } else { no_colors }
	}

	if rows.len == 0 {
		return 0
	}

	mut names := []string{}
	mut widths := []int{}
	mut right_align := []bool{}
	for column in result.columns {
		names << column.name.sub_entity_name
		widths << if column_names {
			visible_width(column.name.sub_entity_name)
		} else {
			0
		}
		right_align << is_number(column.typ)
	}

	for cells in rows {
		for i, lines in cells {
			for line in lines {
				widths[i] = int_max(widths[i], visible_width(line))
			}
		}
	}

	// The columns are in bands of the width of the terminal, when they do not
	// fit on one line. digits is the width of the number of the band (0 is no
	// bands). A table with one column has no bands, but its values are wrapped
	// to the width of the terminal.
	mut bands := [[]int{len: widths.len, init: index}]
	mut digits := 0
	max_width := if bands_allowed { terminal_width() } else { 0 }
	if max_width > 4 && band_width(widths, bands[0]) > max_width {
		if widths.len > 1 {
			digits = 1
			for {
				bands = table_bands(widths, max_width - digits - 3)
				if bands.len.str().len <= digits {
					break
				}
				digits = bands.len.str().len
			}
		}

		// A column that is wider than the terminal on its own is wrapped.
		available := if digits == 0 { max_width } else { max_width - digits - 3 }
		for band in bands {
			i := band[0]
			if band.len == 1 && widths[i] > available {
				for mut cells in rows {
					cells[i] = wrap_lines(cells[i], available)
				}
				widths[i] = available
				if column_names {
					widths[i] = int_max(widths[i], visible_width(names[i]))
				}
			}
		}
	}

	plain_divider := if digits == 0 {
		widths.map('-'.repeat(it)).join('-+-')
	} else {
		mut width := 0
		for band in bands {
			width = int_max(width, band_width(widths, band))
		}
		'-'.repeat(digits) + '-+-' + '-'.repeat(width)
	}
	divider := if color { color_frame + plain_divider + color_reset } else { plain_divider }
	separator := if color { color_frame + ' | ' + color_reset } else { ' | ' }
	mut out := strings.new_builder(output_buffer_size)
	defer {
		print(out.str())
	}
	if column_names {
		name_colors := []string{len: names.len, init: if color { color_column_name } else { '' }}
		for b, band in bands {
			out.writeln(band_prefix(digits, b, true, color) +
				table_line(band.map(names[it]), band.map(name_colors[it]), band.map(widths[it]),
					band.map(right_align[it]), separator))
		}
		out.writeln(divider)
	}
	mut previous_tall := false
	for r, cells in rows {
		mut heights := []int{}
		for band in bands {
			mut height := 1
			for i in band {
				height = int_max(height, cells[i].len)
			}
			heights << height
		}
		tall := bands.len > 1 || heights[0] > 1
		if r > 0 && (tall || previous_tall) {
			out.writeln(divider)
		}
		previous_tall = tall

		for b, band in bands {
			for l in 0 .. heights[b] {
				line := band_prefix(digits, b, l == 0, color) +
					table_line(band.map(if l < cells[it].len { cells[it][l] } else { '' }), band.map(colors[r][it]),
						band.map(widths[it]), band.map(right_align[it]), separator)
				// A line after the first can have empty values at the end,
				// which would leave spaces at the end of the line.
				out.writeln(if l > 0 { trim_line_end(line) } else { line })
			}
		}
		flush_output(mut out)
	}

	return rows.len
}

// terminal_width is the number of columns of the terminal that shows the
// results. It is 0 when the results do not go to a terminal (such as to a file
// or a pipe).
fn terminal_width() int {
	if os.is_atty(1) <= 0 {
		return 0
	}
	columns, _ := term.get_terminal_size()
	return int_max(columns, 0)
}

// band_width is the width of the line of a table with the columns of band.
fn band_width(widths []int, band []int) int {
	mut width := 0
	for i in band {
		width += widths[i]
	}
	return width + 3 * (band.len - 1)
}

// table_bands puts the columns in bands that each fit in width, in order. Each
// band is the indexes of its columns. A column that is wider than width on its
// own is a band by itself.
fn table_bands(widths []int, width int) [][]int {
	mut bands := [][]int{}
	mut used := 0
	for i, w in widths {
		if bands.len > 0 && used + 3 + w <= width {
			bands[bands.len - 1] << i
			used += 3 + w
		} else {
			bands << [i]
			used = w
		}
	}
	return bands
}

// band_prefix is the start of a line of band b. On the first line of a value,
// it is the number of the band. On the lines after it, it is spaces. It is
// empty when there are no bands (digits is 0). If color is true, it is gray.
fn band_prefix(digits int, b int, first bool, color bool) string {
	if digits == 0 {
		return ''
	}
	number := if first { (b + 1).str() } else { '' }
	prefix := ' '.repeat(digits - number.len) + number + ' | '
	return if color { color_frame + prefix + color_reset } else { prefix }
}

// trim_line_end removes the spaces at the end of a line of a table. The spaces
// can be before the color_reset of a separator, which stays at the end.
fn trim_line_end(line string) string {
	mut end := line.len
	mut reset := false
	for {
		for end > 0 && line[end - 1] == ` ` {
			end--
		}
		if !line[..end].ends_with(color_reset) {
			break
		}
		end -= color_reset.len
		reset = true
	}
	return if reset { line[..end] + color_reset } else { line[..end] }
}

// wrap_lines splits each line that is wider than width into lines of width.
//
// A printable ASCII character is one column, and it always starts a new
// character on the screen (a grapheme). Another character can join the
// characters before it, such as a combining accent. So only the end of the
// line after its last ASCII character (tail) is measured again for each
// character. Measuring the whole line for each character took seconds for long
// values.
fn wrap_lines(lines []string, width int) []string {
	mut wrapped := []string{}
	for line in lines {
		mut part_start := 0
		mut tail_start := 0
		// head_width is the width of line[part_start..tail_start].
		mut head_width := 0
		mut tail_width := 0
		mut i := 0
		for i < line.len {
			n := int_max(utf8_char_len(line[i]), 1)
			end := int_min(i + n, line.len)
			ascii := n == 1 && line[i] >= ` ` && line[i] < 0x7f
			new_width := if ascii {
				head_width + tail_width + 1
			} else {
				head_width + visible_width(line[tail_start..end])
			}
			if i > part_start && new_width > width {
				wrapped << line[part_start..i]
				part_start = i
				tail_start = i
				head_width = 0
				tail_width = if ascii { 1 } else { visible_width(line[i..end]) }
			} else if ascii {
				head_width += tail_width
				tail_start = i
				tail_width = 1
			} else {
				tail_width = new_width - head_width
			}
			i = end
		}
		wrapped << line[part_start..]
	}
	return wrapped
}

// print_vertical prints each value of a result on its own line, after the name
// of its column, and returns the number of rows. A divider separates the rows:
//
//   NAME  | Bagel
//   PRICE | 2.25
//   ------+-------
//   NAME  | Coffee
//   PRICE | 4.50
//
// This is easier to read than a table when a row has many columns, or long
// values. A value with newlines continues on the lines under it, without the
// name. Nothing is printed when there are no rows. When column_names is false,
// each line is only the value. A NULL is shown as null_value.
fn print_vertical(result vsql.Result, column_names bool, null_value string) !int {
	names := result.columns.map(it.name.sub_entity_name)
	mut name_width := 0
	if column_names {
		for name in names {
			name_width = int_max(name_width, visible_width(name))
		}
	}

	// rows has the lines of each value of each row.
	mut rows := [][][]string{}
	mut value_width := 1
	for row in result {
		check_interrupt()!
		mut cells := [][]string{}
		for column in result.columns {
			value := row.get_column(column)!
			lines := cell_lines(if value.is_null { null_value } else { value.str() })
			for line in lines {
				value_width = int_max(value_width, visible_width(line))
			}
			cells << lines
		}
		rows << cells
	}

	divider := if column_names {
		'-'.repeat(name_width) + '-+-' + '-'.repeat(value_width)
	} else {
		'-'.repeat(value_width)
	}
	mut out := strings.new_builder(output_buffer_size)
	defer {
		print(out.str())
	}
	for r, cells in rows {
		if r > 0 {
			out.writeln(divider)
		}
		for i, lines in cells {
			for l, line in lines {
				if !column_names {
					out.writeln(line)
					continue
				}
				name := if l == 0 { names[i] } else { '' }
				padding := ' '.repeat(name_width - visible_width(name))
				out.writeln('${name}${padding} | ${line}'.trim_right(' '))
			}
		}
		flush_output(mut out)
	}

	return rows.len
}

// cell_lines splits a value into the lines that print_table prints. A CR LF is
// one newline, and a newline at the end of the value does not make an empty
// line.
fn cell_lines(s string) []string {
	return s.replace('\r\n', '\n').trim_right('\n').split('\n')
}

// table_line pads each cell to the width of its column. It does not pad the
// last cell on the right, so that lines do not end with spaces. Each cell has
// the color with the same index. An empty color is no color. The color is only
// on the text of the cell, not on its padding. separator is between the cells.
fn table_line(cells []string, colors []string, widths []int, right_align []bool, separator string) string {
	mut padded := []string{}
	for i, cell in cells {
		padding := ' '.repeat(widths[i] - visible_width(cell))
		// An empty cell has no color, so that a line can end with it.
		text := if colors[i] == '' || cell == '' { cell } else { colors[i] + cell + color_reset }
		padded << if right_align[i] {
			padding + text
		} else if i == cells.len - 1 {
			text
		} else {
			text + padding
		}
	}

	return padded.join(separator)
}

// visible_width is the number of columns that s uses on a terminal. Text that is
// only printable ASCII characters uses one column for each character, which is
// much faster to find than the width of other text.
fn visible_width(s string) int {
	for c in s {
		if c < ` ` || c >= 0x7f {
			return utf8_str_visible_length(s)
		}
	}
	return s.len
}

fn is_number(typ vsql.Type) bool {
	return typ.typ in [.is_smallint, .is_integer, .is_bigint, .is_real, .is_double_precision,
		.is_numeric, .is_decimal, .is_decfloat]
}
