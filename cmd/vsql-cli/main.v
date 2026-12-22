module main

import cli
import libvsql
import os

fn main() {
	// The extensions that are compiled into the command register their
	// objects on each connection that it opens (see libvsql.h).
	libvsql.use_connection_hooks()

	mut cmd := cli.Command{
		name:        'vsql'
		description: 'vsql is a single-file or PostgreSQL-compatible SQL database written in V.\nhttps://github.com/elliotchance/vsql'
		execute:     unknown_command
	}

	register_app_command(mut cmd)
	register_bench_command(mut cmd)
	register_cli_command(mut cmd)
	register_in_command(mut cmd)
	register_module_command(mut cmd)
	register_precompile_command(mut cmd)
	register_out_command(mut cmd)
	register_server_command(mut cmd)
	register_up_command(mut cmd)
	register_version_command(mut cmd)

	cmd.setup()
	cmd.parse(flags_first(cmd, os.args))
}

// flags_first moves the flags of a command that come after its arguments to
// before them. Thus, "vsql cli mydb.vsql -execute 'VALUES 1'" is the same as
// "vsql cli -execute 'VALUES 1' mydb.vsql". The cli module reads only the
// flags before the first argument. An argument that is not a flag of the
// command stays an argument.
fn flags_first(cmd cli.Command, args []string) []string {
	if args.len < 3 {
		return args
	}

	for command in cmd.commands {
		if command.name != args[1] {
			continue
		}

		mut flags := []string{}
		mut arguments := []string{}
		mut i := 2
		for i < args.len {
			arg := args[i]
			i++
			flag := find_flag(command.flags, arg) or {
				arguments << arg
				continue
			}

			flags << arg
			if arg.contains('=') {
				continue
			}
			if i >= args.len {
				// Otherwise the argument before it would become its value.
				if flag.flag != .bool {
					eprintln('Failed to parse flag `${arg}`: Missing argument for `${flag.name}`')
					exit(1)
				}
				continue
			}

			// The value of a flag is the next argument, except for a bool flag,
			// which only takes true or false.
			if flag.flag != .bool || args[i] in ['true', 'false'] {
				flags << args[i]
				i++
			}
		}

		mut reordered := args[..2].clone()
		reordered << flags
		reordered << arguments
		return reordered
	}

	return args
}

// find_flag is the flag that arg is (such as -execute or -execute=...), the
// same as the cli module matches them.
fn find_flag(flags []cli.Flag, arg string) ?cli.Flag {
	for flag in flags {
		for name in [flag.name, flag.abbrev] {
			if name != '' && (arg == '-${name}' || arg.starts_with('-${name}=')) {
				return flag
			}
		}
	}

	return none
}

fn unknown_command(_ cli.Command) ! {
	println('unknown or missing command, see "vsql help"')
	exit(1)
}
