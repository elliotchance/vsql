module vsql

import encoding.utf8
import os
import time

// V416: File functions.
//
// The file functions read and change files, but only the files and
// directories in the options of the connection (ConnectionOptions.files).
// Each one has a name, which is an absolute path in SQL, such as /data. SQL
// cannot use any other path of the file system. Thus, the names are like a
// small file system of their own:
//
// - "/" is a directory that contains the first component of each name. A name
//   with more than one component (such as /my/dir) also makes a directory for
//   each component before the last (/my). These directories cannot be changed.
// - A name for a directory also contains all of the files and directories in
//   it, such as /data/2026/a.csv.
//
// Every path in SQL is absolute, so "a.txt" is the same as "/a.txt". A path
// cannot contain "..", so it cannot leave a directory. A symbolic link in a
// directory that leaves it is the same as a file that does not exist.
//
// The functions are not part of a transaction. A ROLLBACK does not undo a
// change to a file.

// FileAccess is what the file functions can do with a file or directory (and
// the files and directories in it).
pub enum FileAccess {
	// read_only lets the functions read it, but not change it.
	read_only
	// write_only lets the functions change it, but not read it. FILE_EXISTS
	// and DIR_EXISTS can still find it.
	write_only
	// read_write lets the functions read and change it.
	read_write
}

fn (a FileAccess) can_read() bool {
	return a != .write_only
}

fn (a FileAccess) can_write() bool {
	return a != .read_only
}

// FileAlias is a file or directory that the file functions (such as
// READ_FILE) can use.
pub struct FileAlias {
pub:
	// path is where the file or directory is on the file system. A relative
	// path is from the current directory when the connection opens.
	path string
	// name is the absolute path that SQL uses for it, such as "/data". Each
	// name must be different, and cannot be inside another name (such as
	// "/data" and "/data/a.csv").
	name string
	// access is what the file functions can do with it.
	access FileAccess
}

// parse_file_alias reads the "path" or "path:name" of the -fs-read-only,
// -fs-write-only and -fs-read-write options of the vsql command. Without a
// name, the name is the last component of the path, so "my/directory" is
// "/directory". On Windows, the colon of a drive letter (such as "C:\data") is
// part of the path.
pub fn parse_file_alias(arg string, access FileAccess) !FileAlias {
	mut path := arg
	mut name := ''
	mut i := arg.last_index(':') or { -1 }
	$if windows {
		if i == 1 {
			i = -1
		}
	}
	if i >= 0 {
		path = arg[..i]
		name = arg[i + 1..]
	}
	if path == '' {
		return sqlstate_22023('no path for the file name "${name}"')
	}
	if name == '' {
		name = os.base(path.trim_right('/\\'))
	}

	return FileAlias{path, name, access}
}

// check_file_aliases returns the aliases with a clean name (see
// clean_file_name) and an absolute path. It is an error if a name is not
// valid, or is the same as (or inside) another name.
fn check_file_aliases(aliases []FileAlias) ![]FileAlias {
	mut checked := []FileAlias{}
	for alias in aliases {
		name := clean_file_name(alias.name)!
		if name == '/' {
			return sqlstate_22023('the file name of ${alias.path} cannot be /')
		}
		for other in checked {
			if file_name_contains(other.name, name) || file_name_contains(name, other.name) {
				return sqlstate_22023('the file names ${other.name} and ${name} must be different, and one cannot be inside the other')
			}
		}
		checked << FileAlias{os.abs_path(alias.path), name, alias.access}
	}

	return checked
}

// file_name_contains is true if name is dir, or inside dir.
fn file_name_contains(dir string, name string) bool {
	return name == dir || dir == '/' || name.starts_with(dir + '/')
}

// clean_file_name makes a path absolute, without empty components or ".",
// such as "a//./b/" to "/a/b". A ".." is an error, so that a path cannot
// leave a directory. So is a NUL, which no file system can have in a name.
fn clean_file_name(path string) !string {
	if path.contains('\0') {
		return sqlstate_22023('a file path cannot contain a NUL character')
	}
	mut components := []string{}
	for component in path.split('/') {
		if component == '..' {
			return sqlstate_22023('a file path cannot contain "..": ${path}')
		}
		if component != '' && component != '.' {
			components << component
		}
	}

	return '/' + components.join('/')
}

// FileKind is what a path in SQL is.
enum FileKind {
	missing
	file
	directory
	// virtual_directory is "/", or a directory that only contains names (see
	// the comment at the top of this file).
	virtual_directory
}

// ResolvedFile is a path in SQL, and where it is on the file system.
struct ResolvedFile {
	// name is the clean path in SQL, such as "/data/a.csv".
	name string
	// path is the path on the file system. It is empty for a virtual
	// directory, or a path outside of the files of the connection.
	path   string
	kind   FileKind
	access FileAccess
}

// resolve_file finds where a path in SQL is on the file system. A path outside
// of the files of the connection is missing.
fn resolve_file(conn &Connection, sql_path string) !ResolvedFile {
	name := clean_file_name(sql_path)!
	for alias in conn.files {
		if !file_name_contains(alias.name, name) {
			continue
		}

		rest := name[alias.name.len..]
		path := alias.path + rest.replace('/', os.path_separator)
		// A symbolic link inside a directory must not leave it. For a file
		// that does not exist (yet), the closest directory before it that
		// exists is checked.
		if rest != '' {
			mut existing := path
			for !os.exists(existing) {
				existing = os.dir(existing)
			}
			if !path_is_inside(os.real_path(existing), os.real_path(alias.path)) {
				return ResolvedFile{name, '', .missing, .read_only}
			}
		}

		return ResolvedFile{name, path, file_kind(path), alias.access}
	}

	// "/", and a path that contains a name, is a virtual directory.
	for alias in conn.files {
		if file_name_contains(name, alias.name) {
			return ResolvedFile{name, '', .virtual_directory, .read_only}
		}
	}

	return ResolvedFile{name, '', if name == '/' { .virtual_directory } else { .missing }, .read_only}
}

// path_is_inside is true if path is dir, or a path inside it.
fn path_is_inside(path string, dir string) bool {
	return path == dir || path.starts_with(dir.trim_right(os.path_separator) + os.path_separator)
}

fn file_kind(path string) FileKind {
	if os.is_dir(path) {
		return .directory
	}
	if os.exists(path) {
		return .file
	}
	return .missing
}

// file_must_exist is a 58P01 error if the file does not exist (or is outside of
// the files of the connection). It is a 22023 error for a directory, and a
// 42501 error if the file is write-only.
fn (f ResolvedFile) file_must_exist() ! {
	if f.kind == .missing {
		return sqlstate_58p01(f.name)
	}
	if f.kind != .file {
		return sqlstate_22023('${f.name} is a directory')
	}
	f.must_be_readable()!
}

// must_be_readable is a 42501 error if the path is write-only.
fn (f ResolvedFile) must_be_readable() ! {
	if !f.access.can_read() {
		return sqlstate_42501('${f.name} is write-only')
	}
}

// must_be_writable is a 58P01 error if the path is outside of the files of the
// connection, or a 42501 error if it is read-only.
fn (f ResolvedFile) must_be_writable() ! {
	if f.path == '' && f.kind != .virtual_directory {
		return sqlstate_58p01(f.name)
	}
	if !f.access.can_write() {
		return sqlstate_42501('${f.name} is read-only')
	}
}

// parent_must_exist is a 58P01 error if the directory of a new file does not
// exist.
fn (f ResolvedFile) parent_must_exist() ! {
	if f.kind == .missing && !os.is_dir(os.dir(f.path)) {
		return sqlstate_58p01(f.name)
	}
}

fn register_file_funcs(mut conn Connection) ! {
	varchar := Type{SQLType.is_varchar, 0, 0, false, false}
	bigint := Type{SQLType.is_bigint, 0, 0, false, false}
	boolean := Type{SQLType.is_boolean, 0, 0, false, false}
	json := Type{SQLType.is_json, 0, 0, false, false}

	// They do more than return a value, so they are NOT DETERMINISTIC.
	conn.register_func(Func{'READ_FILE', [varchar], false, file_func_read_file, varchar, false, false, [
		vsql_read_file,
	], ['PATH'], false})!
	conn.register_func(Func{'READ_FILE', [varchar, bigint, bigint], false, file_func_read_file_range, varchar, false, false, [
		vsql_read_file,
	], ['PATH', 'OFFSET', 'SIZE'], false})!
	conn.register_func(Func{'WRITE_FILE', [varchar, varchar], false, file_func_write_file, bigint, false, false, [
		vsql_write_file,
	], ['PATH', 'CONTENT'], false})!
	conn.register_func(Func{'READ_JSON_FILE', [varchar], false, file_func_read_json_file, json, false, false, [vsql_read_json_file], ['PATH'], false})!
	conn.register_func(Func{'WRITE_JSON_FILE', [varchar, json], false, file_func_write_json_file, bigint, false, false, [vsql_write_json_file], [
		'PATH',
		'CONTENT',
	], false})!
	conn.register_func(Func{'APPEND_FILE', [varchar, varchar], false, file_func_append_file, bigint, false, false, [
		vsql_append_file,
	], ['PATH', 'CONTENT'], false})!
	conn.register_func(Func{'FILE_EXISTS', [varchar], false, file_func_file_exists, boolean, false, false, [
		vsql_file_exists,
	], ['PATH'], false})!
	conn.register_func(Func{'DIR_EXISTS', [varchar], false, file_func_dir_exists, boolean, false, false, [
		vsql_dir_exists,
	], ['PATH'], false})!
	conn.register_func(Func{'FILE_SIZE', [varchar], false, file_func_file_size, bigint, false, false, [
		vsql_file_size,
	], ['PATH'], false})!
	conn.register_func(Func{'DELETE_FILE', [varchar], false, file_func_delete_file, boolean, false, false, [
		vsql_delete_file,
	], ['PATH'], false})!
	conn.register_func(Func{'MAKE_DIR', [varchar], false, file_func_make_dir, boolean, false, false, [
		vsql_make_dir,
	], ['PATH'], false})!
	conn.register_func(Func{'REMOVE_DIR', [varchar], false, file_func_remove_dir, boolean, false, false, [
		vsql_remove_dir,
	], ['PATH'], false})!
}

// The functions that vsql registers run the file functions with file_io, so
// that an error from the operating system is a 58030 io error.

fn file_func_read_file(ctx FunctionContext, args []Value) !Value {
	return file_io(ctx, args, func_read_file)
}

fn file_func_read_file_range(ctx FunctionContext, args []Value) !Value {
	return file_io(ctx, args, func_read_file_range)
}

fn file_func_write_file(ctx FunctionContext, args []Value) !Value {
	return file_io(ctx, args, func_write_file)
}

fn file_func_read_json_file(ctx FunctionContext, args []Value) !Value {
	return file_io(ctx, args, func_read_json_file)
}

fn file_func_write_json_file(ctx FunctionContext, args []Value) !Value {
	return file_io(ctx, args, func_write_json_file)
}

fn file_func_append_file(ctx FunctionContext, args []Value) !Value {
	return file_io(ctx, args, func_append_file)
}

fn file_func_file_exists(ctx FunctionContext, args []Value) !Value {
	return file_io(ctx, args, func_file_exists)
}

fn file_func_dir_exists(ctx FunctionContext, args []Value) !Value {
	return file_io(ctx, args, func_dir_exists)
}

fn file_func_file_size(ctx FunctionContext, args []Value) !Value {
	return file_io(ctx, args, func_file_size)
}

fn file_func_delete_file(ctx FunctionContext, args []Value) !Value {
	return file_io(ctx, args, func_delete_file)
}

fn file_func_make_dir(ctx FunctionContext, args []Value) !Value {
	return file_io(ctx, args, func_make_dir)
}

fn file_func_remove_dir(ctx FunctionContext, args []Value) !Value {
	return file_io(ctx, args, func_remove_dir)
}

fn file_io(ctx FunctionContext, args []Value, f fn (FunctionContext, []Value) !Value) !Value {
	return f(ctx, args) or { return io_error(err) }
}

// read_text is the text of a file, which must be UTF-8.
fn read_text(f ResolvedFile) !string {
	text := os.read_file(f.path)!
	if !utf8.validate_str(text) {
		return sqlstate_22021('${f.name} is not UTF-8')
	}

	return text
}

// READ_FILE(path) is the text of a file. It is a 22001 error if the file has
// more characters than a CHARACTER VARYING can have. A UTF-8 character has at
// most 4 octets, so a file that has more than 4 times as many octets is not
// read.
fn func_read_file(ctx FunctionContext, args []Value) !Value {
	f := resolve_file(ctx.conn, args[0].string_value())!
	f.file_must_exist()!
	too_long := sqlstate_22001(Type{.is_varchar, max_character_length, 0, false, false})
	if os.file_size(f.path) > u64(max_character_length) * 4 {
		return too_long
	}
	text := read_text(f)!
	if text.len_utf8() > max_character_length {
		return too_long
	}

	return new_varchar_value(text)
}

// READ_FILE(path, offset, size) is up to size characters of a file, from the
// character at offset (0 is the first). A negative offset is from the end, so
// -1 is the last character. The offset must be in the file, or at its end
// (then the text is empty).
fn func_read_file_range(ctx FunctionContext, args []Value) !Value {
	f := resolve_file(ctx.conn, args[0].string_value())!
	size := args[2].int_value()
	if size < 0 || size > max_character_length {
		return sqlstate_22023('READ_FILE size must be from 0 to ${max_character_length}')
	}
	f.file_must_exist()!
	characters := read_text(f)!.runes()
	offset := args[1].int_value()
	start := if offset < 0 { characters.len + offset } else { offset }
	if start < 0 || start > characters.len {
		return sqlstate_22011()
	}
	end := if size > characters.len - start { characters.len } else { start + size }

	return new_varchar_value(characters[start..end].string())
}

// WRITE_FILE(path, content) replaces the file (or creates it), and returns the
// number of octets that it wrote.
fn func_write_file(ctx FunctionContext, args []Value) !Value {
	return write_file(ctx, args, false)
}

// APPEND_FILE(path, content) adds to the end of the file (or creates it), and
// returns the number of octets that it wrote.
fn func_append_file(ctx FunctionContext, args []Value) !Value {
	return write_file(ctx, args, true)
}

fn write_file(ctx FunctionContext, args []Value, append bool) !Value {
	return write_text(ctx, args[0].string_value(), args[1].string_value(), append)
}

// write_text replaces (or adds to the end of) the file at the path in SQL with
// the content, and returns the number of octets that it wrote.
fn write_text(ctx FunctionContext, path string, content string, append bool) !Value {
	f := resolve_file(ctx.conn, path)!
	f.must_be_writable()!
	f.parent_must_exist()!
	if f.kind != .missing && f.kind != .file {
		return sqlstate_22023('${f.name} is a directory')
	}
	mut file := if append { os.open_append(f.path)! } else { os.create(f.path)! }
	defer {
		file.close()
	}
	file.write_string(content)!

	return new_bigint_value(content.len)
}

// READ_JSON_FILE(path) is the JSON value of the JSON text in a file. It is the
// same as JSON(READ_FILE(path)), thus it has the same errors (such as 22001
// for a file that is too large for a CHARACTER VARYING).
fn func_read_json_file(ctx FunctionContext, args []Value) !Value {
	return new_json_value(parse_json_text(func_read_file(ctx, args)!.string_value())!)
}

// WRITE_JSON_FILE(path, content) replaces the file (or creates it) with the
// JSON text of the JSON value, and returns the number of octets that it wrote.
fn func_write_json_file(ctx FunctionContext, args []Value) !Value {
	return write_text(ctx, args[0].string_value(), serialize_json(args[1].string_value()),
		false)
}

// FILE_EXISTS(path) is TRUE for a file. It is FALSE for a directory, a path
// that does not exist, or a path outside of the files of the connection.
fn func_file_exists(ctx FunctionContext, args []Value) !Value {
	f := resolve_file(ctx.conn, args[0].string_value())!
	return new_boolean_value(f.kind == .file)
}

// DIR_EXISTS(path) is TRUE for a directory. It is FALSE for a file, a path
// that does not exist, or a path outside of the files of the connection.
fn func_dir_exists(ctx FunctionContext, args []Value) !Value {
	f := resolve_file(ctx.conn, args[0].string_value())!
	return new_boolean_value(f.kind in [.directory, .virtual_directory])
}

// FILE_SIZE(path) is the number of octets in a file.
fn func_file_size(ctx FunctionContext, args []Value) !Value {
	f := resolve_file(ctx.conn, args[0].string_value())!
	f.file_must_exist()!
	return new_bigint_value(i64(os.file_size(f.path)))
}

// DELETE_FILE(path) deletes a file. It is TRUE if the file was deleted, and
// FALSE if it does not exist.
fn func_delete_file(ctx FunctionContext, args []Value) !Value {
	f := resolve_file(ctx.conn, args[0].string_value())!
	f.must_be_writable()!
	if f.kind == .missing {
		return new_boolean_value(false)
	}
	if f.kind != .file {
		return sqlstate_22023('${f.name} is a directory')
	}
	os.rm(f.path)!

	return new_boolean_value(true)
}

// MAKE_DIR(path) creates a directory, and the directories before it that do
// not exist. It is TRUE if the directory was created, and FALSE if it already
// exists. It is a 58P01 error if there is a file in the path.
fn func_make_dir(ctx FunctionContext, args []Value) !Value {
	f := resolve_file(ctx.conn, args[0].string_value())!
	f.must_be_writable()!
	if f.kind != .missing {
		if f.kind == .file {
			return sqlstate_22023('${f.name} is a file')
		}
		return new_boolean_value(false)
	}
	mut existing := os.dir(f.path)
	for !os.exists(existing) {
		existing = os.dir(existing)
	}
	if !os.is_dir(existing) {
		return sqlstate_58p01(f.name)
	}
	os.mkdir_all(f.path)!

	return new_boolean_value(true)
}

// REMOVE_DIR(path) removes an empty directory. It is TRUE if the directory was
// removed, and FALSE if it does not exist.
fn func_remove_dir(ctx FunctionContext, args []Value) !Value {
	f := resolve_file(ctx.conn, args[0].string_value())!
	f.must_be_writable()!
	if f.kind == .missing {
		return new_boolean_value(false)
	}
	if f.kind == .file {
		return sqlstate_22023('${f.name} is a file')
	}
	if !os.is_dir_empty(f.path) {
		return sqlstate_22023('${f.name} is not empty')
	}
	os.rmdir(f.path)!

	return new_boolean_value(true)
}

// ReadDirOperation is READ_DIR(path) in FROM. It has a row for each file and
// directory in a directory (not the ones inside them), ordered by name.
struct ReadDirOperation {
	arg    ValueExpression
	params map[string]Value
mut:
	conn &Connection
}

const read_dir_columns = ['NAME', 'PATH', 'TYPE', 'SIZE', 'MODIFIED']

fn new_read_dir_operation(args []ValueExpression, params map[string]Value, mut conn Connection) !&ReadDirOperation {
	mut c := table_function_compiler(conn, params, 'READ_DIR')
	mut types := []Type{}
	for arg in args {
		compiled := arg.compile(mut c)!
		if compiled.contains_agg {
			return sqlstate_42601('an aggregate function cannot be used in READ_DIR')
		}
		types << compiled.typ
	}
	if types.len != 1 || !types[0].typ.is_string() {
		return sqlstate_42883('function does not exist: READ_DIR(${types.map(it.str()).join(', ')})')
	}

	return &ReadDirOperation{args[0], params, conn}
}

fn (o &ReadDirOperation) str() string {
	return 'READ DIR (${o.columns()}) = ${o.arg.pstr(o.params)}'
}

fn (o &ReadDirOperation) columns() Columns {
	types := [
		Type{SQLType.is_varchar, 0, 0, false, false},
		Type{SQLType.is_varchar, 0, 0, false, false},
		Type{SQLType.is_varchar, 0, 0, false, false},
		Type{SQLType.is_bigint, 0, 0, false, false},
		Type{SQLType.is_timestamp_with_time_zone, 0, 0, false, false},
	]
	mut columns := Columns([]Column{})
	for i, name in read_dir_columns {
		columns << Column{
			name: Identifier{
				sub_entity_name: name
			}
			typ:  types[i]
		}
	}

	return columns
}

// execute lists the directory, with the files that start with "." (but not "."
// and ".."). A NULL path has no rows. TYPE is FILE or DIRECTORY. SIZE is the
// octets of a file. MODIFIED is when a file or directory was last changed, in
// the time zone of the session. Both are NULL for a virtual directory, and
// for a name that is write-only.
fn (mut o ReadDirOperation) execute(_ []Row) ![]Row {
	o.conn.begin_row()
	mut c := table_function_compiler(o.conn, o.params, 'READ_DIR')
	v := o.arg.compile(mut c)!.run(mut o.conn, Row{}, o.params)!
	if v.is_null {
		return []Row{}
	}

	dir := resolve_file(o.conn, v.string_value())!
	if dir.kind == .missing {
		return sqlstate_58p01(dir.name)
	}
	if dir.kind == .file {
		return sqlstate_22023('${dir.name} is a file')
	}
	dir.must_be_readable()!

	prefix := if dir.name == '/' { '/' } else { dir.name + '/' }
	mut names := []string{}
	if dir.kind == .virtual_directory {
		for alias in o.conn.files {
			if alias.name.starts_with(prefix) {
				name := alias.name[prefix.len..].all_before('/')
				if name !in names {
					names << name
				}
			}
		}
	} else {
		names = (os.ls(dir.path) or { return io_error(err) }).filter(it !in ['.', '..'])
	}
	names.sort()

	mut rows := []Row{}
	for name in names {
		f := resolve_file(o.conn, prefix + name)!
		mut size := new_null_value(.is_bigint)
		mut modified := new_null_value(.is_timestamp_with_time_zone)
		if f.kind == .missing {
			// A symbolic link that leaves the directory.
			continue
		}
		if f.kind != .virtual_directory && f.access.can_read() {
			if f.kind == .file {
				size = new_bigint_value(i64(os.file_size(f.path)))
			}
			modified = file_modified(o.conn, f.path)!
		}

		rows << Row{
			data: new_row_data_from_map({
				'NAME':     new_varchar_value(name)
				'PATH':     new_varchar_value(f.name)
				'TYPE':     new_varchar_value(if f.kind == .file { 'FILE' } else { 'DIRECTORY' })
				'SIZE':     size
				'MODIFIED': modified
			})
		}
	}

	return rows
}

// file_modified is when a file was last changed, as a TIMESTAMP(0) WITH TIME
// ZONE in the time zone of the session.
fn file_modified(conn &Connection, path string) !Value {
	utc := time.unix(os.file_last_mod_unix(path))
	return new_timestamp_value(timestamp_with_time_zone_str(utc, conn.statement_time_zone,
		0))
}
