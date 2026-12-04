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
	format := cmd.flags.get_string('format')!
	if format !in cli_formats {
		return error('-format must be table, vertical, json, compactjson, csv, tsv or sqlite, not "${format}"')
	}
	options := ResultOptions{
		format:       format
		column_names: !cmd.flags.get_bool('no-column-names')!
		null_value:   cmd.flags.get_string('null')!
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
	mut reader := new_line_reader(history_path)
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
	// (such as with ctrl+C at the prompt), or if autocommit is on and a START
	// TRANSACTION is not finished.
	//
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 3.a
	agent.close(!autocommit) or { print_error('Error', err) }
}

// run_statements runs the statements of -execute and exits. Unlike the input
// of the shell, the last statement does not need a semicolon (like psql -c).
// It stops at the first statement that fails, and exits with 1.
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
		print_error('Error', err)
		exit(1)
	}
}

// run_direct runs a statement and prints its result. It returns false if the
// statement failed.
fn run_direct(mut agent vsql.Agent, stmt string, autocommit bool, options ResultOptions) bool {
	start := time.ticks()
	result := run_interruptible(mut agent, stmt, autocommit) or {
		print_error('Error', err)
		return false
	}

	for warning in agent.warnings {
		// 02000 (no data) is a completion condition, not a warning.
		if vsql.sqlstate_from_int(warning.code()).starts_with('02') {
			print_error('Notice', warning)
		} else {
			print_error('Warning', warning)
		}
	}

	if result.msg != '' {
		println('${result.msg} (${time.ticks() - start} ms)\n')
		return true
	}

	total_rows := print_result(result, options) or {
		print_error('Error', err)
		return false
	}

	println('${total_rows} ${vsql.pluralize(total_rows, 'row')} (${time.ticks() - start} ms)\n')
	return true
}

fn print_error(prefix string, err IError) {
	if err.code() > 0 {
		sqlstate := vsql.sqlstate_from_int(err.code())
		println('${prefix} ${sqlstate}: ${err.msg()}\n')
	} else {
		println('ERROR: ${err}\n')
	}
}

// cli_formats are the values of -format.
const cli_formats = ['table', 'vertical', 'json', 'compactjson', 'csv', 'tsv', 'sqlite']

// ResultOptions are how the rows of a result are shown: -format,
// -no-column-names and -null.
struct ResultOptions {
	format       string
	column_names bool
	null_value   string
}

// print_result prints the rows of a result in the format of -format, and
// returns the number of rows.
fn print_result(result vsql.Result, options ResultOptions) !int {
	if options.format == 'table' {
		return print_table(result, options.column_names, options.null_value)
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
fn print_table(result vsql.Result, column_names bool, null_value string) !int {
	// rows has the lines of each value of each row.
	mut rows := [][][]string{}
	for row in result {
		mut cells := [][]string{}
		for column in result.columns {
			value := row.get_column(column)!
			cells << cell_lines(if value.is_null { null_value } else { value.str() })
		}
		rows << cells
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

	mut heights := []int{}
	for cells in rows {
		mut height := 1
		for i, lines in cells {
			for line in lines {
				widths[i] = int_max(widths[i], utf8_str_visible_length(line))
			}
			height = int_max(height, lines.len)
		}
		heights << height
	}

	divider := widths.map('-'.repeat(it)).join('-+-')
	if column_names {
		println(table_line(names, widths, right_align))
		println(divider)
	}
	for r, cells in rows {
		if r > 0 && (heights[r] > 1 || heights[r - 1] > 1) {
			println(divider)
		}
		for l in 0 .. heights[r] {
			line := table_line(cells.map(if l < it.len { it[l] } else { '' }), widths,
				right_align)
			// A line after the first can have empty values at the end, which
			// would leave spaces at the end of the line.
			println(if l > 0 { line.trim_right(' ') } else { line })
		}
	}

	return rows.len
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
			name_width = int_max(name_width, utf8_str_visible_length(name))
		}
	}

	// rows has the lines of each value of each row.
	mut rows := [][][]string{}
	mut value_width := 1
	for row in result {
		mut cells := [][]string{}
		for column in result.columns {
			value := row.get_column(column)!
			lines := cell_lines(if value.is_null { null_value } else { value.str() })
			for line in lines {
				value_width = int_max(value_width, utf8_str_visible_length(line))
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
	for r, cells in rows {
		if r > 0 {
			println(divider)
		}
		for i, lines in cells {
			for l, line in lines {
				if !column_names {
					println(line)
					continue
				}
				name := if l == 0 { names[i] } else { '' }
				padding := ' '.repeat(name_width - utf8_str_visible_length(name))
				println('${name}${padding} | ${line}'.trim_right(' '))
			}
		}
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
// last cell on the right, so that lines do not end with spaces.
fn table_line(cells []string, widths []int, right_align []bool) string {
	mut padded := []string{}
	for i, cell in cells {
		padding := ' '.repeat(widths[i] - utf8_str_visible_length(cell))
		padded << if right_align[i] {
			padding + cell
		} else if i == cells.len - 1 {
			cell
		} else {
			cell + padding
		}
	}

	return padded.join(' | ')
}

fn is_number(typ vsql.Type) bool {
	return typ.typ in [.is_smallint, .is_integer, .is_bigint, .is_real, .is_double_precision,
		.is_numeric, .is_decimal, .is_decfloat]
}
