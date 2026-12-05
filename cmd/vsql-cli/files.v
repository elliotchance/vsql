module main

import cli
import vsql

// files_flags are the flags for the files and directories that the file
// functions (such as READ_FILE) can use (see ConnectionOptions.files).
const files_flags = {
	'fs-read-only':  vsql.FileAccess.read_only
	'fs-write-only': vsql.FileAccess.write_only
	'fs-read-write': vsql.FileAccess.read_write
}

// add_files_flags adds -fs-read-only, -fs-write-only and -fs-read-write.
fn add_files_flags(mut cmd cli.Command) {
	cmd.add_flag(cli.Flag{
		flag:        .string_array
		name:        'fs-read-only'
		description: 'A file or directory that the file functions (such as READ_FILE) can read, as "path" or "path:name". SQL uses the name, which is an absolute path such as /data (the last part of the path by default). Can be given more than once'
	})
	cmd.add_flag(cli.Flag{
		flag:        .string_array
		name:        'fs-write-only'
		description: 'The same as -fs-read-only, but the file functions (such as WRITE_FILE) can only change it, and not read it'
	})
	cmd.add_flag(cli.Flag{
		flag:        .string_array
		name:        'fs-read-write'
		description: 'The same as -fs-read-only, but the file functions can also change it'
	})
}

// file_aliases are the files of -fs-read-only, -fs-write-only and
// -fs-read-write.
fn file_aliases(cmd cli.Command) ![]vsql.FileAlias {
	mut files := []vsql.FileAlias{}
	for flag, access in files_flags {
		for arg in cmd.flags.get_strings(flag) or { []string{} } {
			files << vsql.parse_file_alias(arg, access)!
		}
	}

	return files
}
