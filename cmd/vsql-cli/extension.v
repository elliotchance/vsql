module main

import cli
import libvsql

// add_extension_flag adds -extension, which is a shared library with dynamic
// extensions (see libvsql.h).
fn add_extension_flag(mut cmd cli.Command) {
	cmd.add_flag(cli.Flag{
		flag:        .string_array
		name:        'extension'
		description: 'A shared library with extensions (see VSQL_EXTENSION in libvsql.h) to load on each connection. Can be given more than once, and they are loaded in order'
	})
}

// load_extension_flags makes each connection that the command opens after
// this load the extensions of -extension.
fn load_extension_flags(cmd cli.Command) {
	libvsql.load_extensions_on_open(cmd.flags.get_strings('extension') or { []string{} })
}
