module main

import cli
import strings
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
		description:   'How the rows of a result are shown: table (the default), json (each value on its own line, the same as "vsql out -format json"), compactjson (on one line), csv, tsv or sqlite (separated by | without padding, like sqlite3)'
	})
	cli_cmd.add_flag(cli.Flag{
		flag:        .bool
		name:        'no-column-names'
		description: 'Leave out the column names: the first lines of a table, the first line of csv or tsv, and each row of json or compactjson is an array instead of an object'
	})
	cli_cmd.add_flag(cli.Flag{
		flag:          .string
		name:          'null'
		default_value: ['NULL']
		description:   'Show NULL as this with -format table, csv, tsv or sqlite (default NULL)'
	})
	cli_cmd.add_flag(cli.Flag{
		flag:        .string_array
		name:        'execute'
		description: 'Run the statements and exit, instead of reading them from the input. The last statement does not need a semicolon. Can be given more than once, and they are run in order. It stops at the first statement that fails, with exit code 1'
	})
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
	file := if cmd.args.len > 0 { cmd.args[0] } else { ':memory:' }
	catalogs := if cmd.args.len > 1 { cmd.args[1..] } else { []string{} }
	mut agent := vsql.new_agent(file, catalogs: catalogs)
	autocommit := cmd.flags.get_bool('autocommit')!
	history_path := cmd.flags.get_string('history')!
	color := !cmd.flags.get_bool('no-color')! && !no_color_env()
	format := cmd.flags.get_string('format')!
	if format !in cli_formats {
		return error('-format must be table, json, compactjson, csv, tsv or sqlite, not "${format}"')
	}
	options := ResultOptions{
		format:       format
		column_names: !cmd.flags.get_bool('no-column-names')!
		null_value:   cmd.flags.get_string('null')!
		color:        color && can_color_output()
	}
	if options.null_value != 'NULL' && format in ['json', 'compactjson'] {
		return error('-null needs -format table, csv, tsv or sqlite')
	}

	// Connect before the first statement, so that a problem with the file shows
	// immediately.
	agent.connect_default()!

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
		line := reader.read_line(if unfinished == '' { 'vsql> ' } else { '   -> ' })
		if line == '' {
			println('')
			break
		}

		// In Docker, ctrl+C does not always get to vsql. Also, "exit" is a text
		// command that stops the shell.
		if unfinished == '' && line.trim_space() == 'exit' {
			break
		}

		statements, rest := vsql.split_terminated_statements(unfinished + line)
		unfinished = rest
		if unfinished == '' {
			reader.end_statement()
		}
		for stmt in statements {
			run_direct(mut agent, stmt + ';', autocommit, options)
		}
	}
	reader.close()

	// A statement without a semicolon at the end of the input is a syntax
	// error.
	if unfinished != '' {
		run_direct(mut agent, unfinished, autocommit, options)
	}

	// Without autocommit, vsql commits an SQL-transaction that is still active
	// at the end. vsql rolls it back if the shell stops in a different way
	// (such as with ctrl+C), or if autocommit is on and a START TRANSACTION is
	// not finished.
	//
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 3.a
	agent.close(!autocommit) or { print_error('Error', err, options.color) }
}

// run_statements runs the statements of -execute and exits. Unlike the input
// of the shell, the last statement doesn't need a semicolon (like psql -c). It stops
// at the first statement that fails, and exits with 1.
fn run_statements(mut agent vsql.Agent, execute []string, autocommit bool, options ResultOptions) {
	for sql in execute {
		mut statements, rest := vsql.split_terminated_statements(sql)
		statements = statements.map(it + ';')
		if rest != '' {
			// On a line of its own, in case the statement ends with a -- comment.
			statements << rest.trim_space() + '\n;'
		}

		for stmt in statements {
			if !run_direct(mut agent, stmt, autocommit, options) {
				// An SQL-transaction that is still active (without autocommit) is
				// rolled back, since the statements after this one weren't run.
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
	result := agent.direct(stmt, autocommit: autocommit) or {
		print_error('Error', err, options.color)
		return false
	}

	mut status := result.msg
	if status == '' {
		total_rows := print_result(result, options) or {
			print_error('Error', err, options.color)
			return false
		}
		status = '${total_rows} ${vsql.pluralize(total_rows, 'row')}'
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

	println('${status} (${time.ticks() - start} ms)\n')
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
const cli_formats = ['table', 'json', 'compactjson', 'csv', 'tsv', 'sqlite']

// ResultOptions are how the rows of a result are shown: -format,
// -no-column-names and -null. color is true when a table has colors (no
// -no-color, and the output is a terminal).
struct ResultOptions {
	format       string
	column_names bool
	null_value   string
	color        bool
}

// print_result prints the rows of a result in the format of -format, and
// returns the number of rows.
fn print_result(result vsql.Result, options ResultOptions) !int {
	if options.format == 'table' {
		return print_table(result, options.column_names, options.null_value, options.color)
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
	mut total_rows := 0
	for row in result {
		if total_rows == 0 && column_names {
			println(result.columns.map(it.name.sub_entity_name).join('|'))
		}
		mut cells := []string{}
		for column in result.columns {
			value := row.get_column(column)!
			cells << if value.is_null { null_value } else { value.str() }
		}
		println(cells.join('|'))
		total_rows++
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
// If color is true, the column names are bold, and each value has the color of
// its type (see value_color). The lines between the cells are gray.
fn print_table(result vsql.Result, column_names bool, null_value string, color bool) !int {
	mut rows := [][]string{}
	mut colors := [][]string{}
	for row in result {
		mut cells := []string{}
		mut cell_colors := []string{}
		for column in result.columns {
			value := row.get_column(column)!
			cells << if value.is_null { null_value } else { value.str() }
			cell_colors << if color { value_color(value) } else { '' }
		}
		rows << cells
		colors << cell_colors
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
			utf8_str_visible_length(column.name.sub_entity_name)
		} else {
			0
		}
		right_align << is_number(column.typ)
	}

	for cells in rows {
		for i, cell in cells {
			widths[i] = int_max(widths[i], utf8_str_visible_length(cell))
		}
	}

	separator := if color { color_frame + ' | ' + color_reset } else { ' | ' }
	if column_names {
		name_colors := []string{len: names.len, init: if color { color_column_name } else { '' }}
		println(table_line(names, name_colors, widths, right_align, separator))
		line := widths.map('-'.repeat(it)).join('-+-')
		println(if color { color_frame + line + color_reset } else { line })
	}
	for i, cells in rows {
		println(table_line(cells, colors[i], widths, right_align, separator))
	}

	return rows.len
}

// table_line pads each cell to the width of its column. It does not pad the
// last cell on the right, so that lines do not end with spaces. Each cell has
// the color with the same index. An empty color is no color. The color is only
// on the text of the cell, not on its padding. separator is between the cells.
fn table_line(cells []string, colors []string, widths []int, right_align []bool, separator string) string {
	mut padded := []string{}
	for i, cell in cells {
		padding := ' '.repeat(widths[i] - utf8_str_visible_length(cell))
		text := if colors[i] == '' { cell } else { colors[i] + cell + color_reset }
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

fn is_number(typ vsql.Type) bool {
	return typ.typ in [.is_smallint, .is_integer, .is_bigint, .is_real, .is_double_precision,
		.is_numeric, .is_decimal]
}
