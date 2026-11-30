module main

import cli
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
	cmd.add_command(cli_cmd)
}

fn cli_command(cmd cli.Command) ! {
	print_version()
	println('')

	// The file is the default SQL-server, and the other files are attached to
	// the default SQL-connection as more catalogs. CONNECT TO can connect to
	// other files. Without a file, the database is in memory.
	file := if cmd.args.len > 0 { cmd.args[0] } else { ':memory:' }
	catalogs := if cmd.args.len > 1 { cmd.args[1..] } else { []string{} }
	mut agent := vsql.new_agent(file, catalogs: catalogs)
	autocommit := cmd.flags.get_bool('autocommit')!
	history_path := cmd.flags.get_string('history')!

	// Connecting before the first statement shows a problem with the file
	// straight away.
	agent.connect_default()!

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
		// An empty string means there is no more input. This happens when the
		// statements are being fed through a pipe like:
		//
		//   echo "VALUES CURRENT_CATALOG;" | vsql cli
		line := reader.read_line(if unfinished == '' { 'vsql> ' } else { '   -> ' })
		if line == '' {
			println('')
			break
		}

		// When running on Docker, ctrl+C doesn't always get passed through. Also,
		// this provides another text based way to break out of the shell.
		if unfinished == '' && line.trim_space() == 'exit' {
			break
		}

		statements, rest := vsql.split_terminated_statements(unfinished + line)
		unfinished = rest
		if unfinished == '' {
			reader.end_statement()
		}
		for stmt in statements {
			run_direct(mut agent, stmt + ';', autocommit)
		}
	}
	reader.close()

	// A statement without a semicolon at the end of the input is a syntax error.
	if unfinished != '' {
		run_direct(mut agent, unfinished, autocommit)
	}

	// Without autocommit, an SQL-transaction that is still active at the end is
	// committed. If the shell stops any other way (such as with ctrl+C), or a
	// START TRANSACTION isn't finished with autocommit, it's rolled back.
	//
	// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 3.a
	agent.close(!autocommit) or { print_error('Error', err) }
}

fn run_direct(mut agent vsql.Agent, stmt string, autocommit bool) {
	start := time.ticks()
	result := agent.direct(stmt, autocommit: autocommit) or {
		print_error('Error', err)
		return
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
		return
	}

	total_rows := print_table(result) or {
		print_error('Error', err)
		return
	}

	println('${total_rows} ${vsql.pluralize(total_rows, 'row')} (${time.ticks() - start} ms)\n')
}

fn print_error(prefix string, err IError) {
	if err.code() > 0 {
		sqlstate := vsql.sqlstate_from_int(err.code())
		println('${prefix} ${sqlstate}: ${err.msg()}\n')
	} else {
		println('ERROR: ${err}\n')
	}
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
// when there are no rows.
fn print_table(result vsql.Result) !int {
	mut rows := [][]string{}
	for row in result {
		mut cells := []string{}
		for column in result.columns {
			cells << row.get_column(column)!.str()
		}
		rows << cells
	}

	if rows.len == 0 {
		return 0
	}

	mut header := []string{}
	mut widths := []int{}
	mut right_align := []bool{}
	for column in result.columns {
		header << column.name.sub_entity_name
		widths << utf8_str_visible_length(column.name.sub_entity_name)
		right_align << is_number(column.typ)
	}

	for cells in rows {
		for i, cell in cells {
			widths[i] = int_max(widths[i], utf8_str_visible_length(cell))
		}
	}

	println(table_line(header, widths, right_align))
	println(widths.map('-'.repeat(it)).join('-+-'))
	for cells in rows {
		println(table_line(cells, widths, right_align))
	}

	return rows.len
}

// table_line pads each cell to the width of its column. The last cell isn't
// padded on the right, so that lines don't end with spaces.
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
		.is_numeric, .is_decimal]
}
