module vsql

// file_functions_test.v tests what the SQL tests of the file functions
// (tests/v416_file_functions.sql) cannot. These are the options of the files,
// symbolic links, files that are not UTF-8 and errors from the operating
// system.
import os

// file_test_dir is an empty directory for a test, which it removes after.
fn file_test_dir(name string) string {
	dir := os.join_path(os.temp_dir(), 'vsql-file-${name}-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir) or { panic(err) }
	return dir
}

fn open_with_files(files []FileAlias) !&Connection {
	mut options := default_connection_options()
	options.files = files
	return open_database(':memory:', options)
}

// file_test_error is the SQLSTATE and message of the error of a statement.
fn file_test_error(mut db Connection, stmt string) string {
	db.query(stmt) or { return '${sqlstate_from_int(err.code())} ${err.msg()}' }
	return ''
}

// The name is after the last colon, or the last part of the path.
fn test_parse_file_alias() ! {
	assert parse_file_alias('my/directory', .read_only)! == FileAlias{'my/directory', 'directory', .read_only}
	assert parse_file_alias('my/directory/', .read_write)! == FileAlias{'my/directory/', 'directory', .read_write}
	assert parse_file_alias('../somepath.txt:secretfile.txt', .read_write)! == FileAlias{'../somepath.txt', 'secretfile.txt', .read_write}
	assert parse_file_alias('a:b:/c/d', .read_only)! == FileAlias{'a:b', '/c/d', .read_only}
	$if windows {
		// The colon of a drive letter is part of the path.
		assert parse_file_alias('C:\\data', .read_only)! == FileAlias{'C:\\data', 'data', .read_only}
	} $else {
		assert parse_file_alias('a:/x', .read_only)! == FileAlias{'a', '/x', .read_only}
	}
	parse_file_alias(':name', .read_only) or {
		assert err.msg() == 'invalid parameter value: no path for the file name "name"'
		return
	}
	assert false
}

// Each name must be different, cannot be inside another, and cannot be /.
// The connection does not open (or create a file) when a name is wrong.
fn test_file_names_must_be_different() ! {
	dir := file_test_dir('names')
	defer {
		os.rmdir_all(dir) or {}
	}
	for files in [
		[FileAlias{'a', '/x', .read_only}, FileAlias{'b', 'x', .read_write}],
		[FileAlias{'a', '/x', .read_only}, FileAlias{'b', '/x/y', .read_only}],
		[FileAlias{'a', '/x/y', .read_only}, FileAlias{'b', '/x/', .read_only}],
		[FileAlias{'a', '/', .read_only}],
		[FileAlias{'a', '/a/../b', .read_only}],
	] {
		mut options := default_connection_options()
		options.files = files
		path := os.join_path(dir, 'db.vsql')
		open_database(path, options) or {
			assert sqlstate_from_int(err.code()) == '22023'
			assert !os.exists(path)
			continue
		}
		assert false, '${files}'
	}

	mut db := open_with_files([FileAlias{'a', '/x/y', .read_only}, FileAlias{'b', '/x/z', .read_only}])!
	db.close()
}

// A path cannot contain a NUL, which no file system can have in a name. SQL cannot make
// one, but a parameter or the name of a file can have one.
fn test_file_path_with_nul() ! {
	open_with_files([FileAlias{'a', 'a\0b', .read_only}]) or {
		assert err.msg() == 'invalid parameter value: a file path cannot contain a NUL character'
		mut db := open_with_files([])!
		defer {
			db.close()
		}
		mut stmt := db.prepare('VALUES READ_FILE(?)')!
		stmt.query({
			'?1': new_varchar_value('/a\0b')
		}) or {
			assert err.msg() == 'invalid parameter value: a file path cannot contain a NUL character'
			return
		}
		assert false
		return
	}
	assert false
}

// A relative path is from the current directory when the connection opens,
// not when the function runs.
fn test_file_relative_path() ! {
	dir := file_test_dir('relative')
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file(os.join_path(dir, 'a.txt'), 'a')!
	cwd := os.getwd()
	os.chdir(dir)!
	mut db := open_with_files([FileAlias{'a.txt', 'a.txt', .read_only}]) or {
		os.chdir(cwd) or {}
		return err
	}
	os.chdir(cwd)!
	defer {
		db.close()
	}
	assert db.query("VALUES READ_FILE('/a.txt')")!.rows[0].get_string('COL1')! == 'a'
}

// A link to a file outside of the directory of a name does not exist. This
// test also runs on Windows, unlike test_file_symbolic_links.
fn test_file_symbolic_link_to_outside() ! {
	dir := file_test_dir('link-outside')
	defer {
		os.rmdir_all(dir) or {}
	}
	data := os.join_path(dir, 'data')
	os.mkdir_all(data)!
	os.write_file(os.join_path(dir, 'secret.txt'), 'secret')!
	os.symlink(os.join_path(dir, 'secret.txt'), os.join_path(data, 'out.txt'))!

	mut db := open_with_files([FileAlias{data, '/data', .read_only}])!
	defer {
		db.close()
	}
	assert file_test_error(mut db, "VALUES READ_FILE('/data/out.txt')") == '58P01 file does not exist: /data/out.txt'
}

// A symbolic link in a directory that leaves it is a file that does not exist.
// A link that stays inside it is fine. The name of a file can itself be a
// link.
fn test_file_symbolic_links() ! {
	$if windows {
		return
	}
	dir := file_test_dir('links')
	defer {
		os.rmdir_all(dir) or {}
	}
	data := os.join_path(dir, 'data')
	os.mkdir_all(os.join_path(data, 'sub'))!
	os.write_file(os.join_path(dir, 'secret.txt'), 'secret')!
	os.write_file(os.join_path(data, 'a.txt'), 'a')!
	os.symlink(os.join_path(dir, 'secret.txt'), os.join_path(data, 'out.txt'))!
	os.symlink(dir, os.join_path(data, 'outdir'))!
	os.symlink(os.join_path(data, 'a.txt'), os.join_path(data, 'in.txt'))!
	os.symlink(os.join_path(dir, 'secret.txt'), os.join_path(dir, 'link.txt'))!
	// A directory next to data, with a name that starts with "data".
	os.mkdir_all(data + '2')!
	os.symlink(data + '2', os.join_path(data, 'data2'))!

	mut db := open_with_files([FileAlias{data, '/data', .read_write},
		FileAlias{os.join_path(dir, 'link.txt'), '/link.txt', .read_only}])!
	defer {
		db.close()
	}
	assert file_test_error(mut db, "VALUES READ_FILE('/data/out.txt')") == '58P01 file does not exist: /data/out.txt'
	assert file_test_error(mut db, "VALUES READ_FILE('/data/outdir/secret.txt')") == '58P01 file does not exist: /data/outdir/secret.txt'
	assert file_test_error(mut db, "VALUES WRITE_FILE('/data/outdir/new.txt', 'x')") == '58P01 file does not exist: /data/outdir/new.txt'
	assert file_test_error(mut db, "VALUES WRITE_FILE('/data/outdir/x/new.txt', 'x')") == '58P01 file does not exist: /data/outdir/x/new.txt'
	assert file_test_error(mut db, "VALUES MAKE_DIR('/data/outdir/x')") == '58P01 file does not exist: /data/outdir/x'
	assert db.query("VALUES FILE_EXISTS('/data/out.txt')")!.rows[0].get_string('COL1')! == 'FALSE'
	assert file_test_error(mut db, "SELECT * FROM READ_DIR('/data/data2')") == '58P01 file does not exist: /data/data2'
	assert !os.exists(os.join_path(dir, 'new.txt'))
	assert !os.exists(os.join_path(dir, 'x'))
	assert db.query("VALUES READ_FILE('/data/in.txt')")!.rows[0].get_string('COL1')! == 'a'
	assert db.query("VALUES READ_FILE('/link.txt')")!.rows[0].get_string('COL1')! == 'secret'

	mut names := []string{}
	for row in db.query("SELECT name, type FROM READ_DIR('/data')")! {
		names << '${row.get_string('NAME')!} ${row.get_string('TYPE')!}'
	}
	assert names == ['a.txt FILE', 'in.txt FILE', 'sub DIRECTORY']
}

// READ_FILE is an error for a file that is not UTF-8.
fn test_read_file_not_utf8() ! {
	dir := file_test_dir('utf8')
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file_array(os.join_path(dir, 'a.bin'), [u8(0x61), 0xff, 0xfe])!
	mut db := open_with_files([FileAlias{dir, '/d', .read_only}])!
	defer {
		db.close()
	}
	assert file_test_error(mut db, "VALUES READ_FILE('/d/a.bin')") == '22021 character not in repertoire: /d/a.bin is not UTF-8'
	assert file_test_error(mut db, "VALUES READ_FILE('/d/a.bin', 0, 1)") == '22021 character not in repertoire: /d/a.bin is not UTF-8'
	assert db.query("VALUES FILE_SIZE('/d/a.bin')")!.rows[0].get_int('COL1')! == 3
}

// READ_FILE (and READ_JSON_FILE) of the whole file is a 22001 error when the
// file has more characters than a CHARACTER VARYING can have. A file with more than 4 octets
// for each of them is an error before it is read (it is a sparse file, so the
// test does not write it all).
fn test_read_file_too_large() ! {
	dir := file_test_dir('large')
	defer {
		os.rmdir_all(dir) or {}
	}
	os.write_file(os.join_path(dir, 'a.txt'), 'a'.repeat(max_character_length + 1))!
	os.write_file(os.join_path(dir, 'b.txt'), 'é'.repeat(max_character_length))!
	mut f := os.create(os.join_path(dir, 'c.txt'))!
	f.close()
	os.truncate(os.join_path(dir, 'c.txt'), u64(max_character_length) * 4 + 1)!
	mut db := open_with_files([FileAlias{dir, '/d', .read_only}])!
	defer {
		db.close()
	}
	too_long := '22001 string data right truncation for CHARACTER VARYING(${max_character_length})'
	assert file_test_error(mut db, "VALUES READ_FILE('/d/a.txt')") == too_long
	assert file_test_error(mut db, "VALUES READ_FILE('/d/c.txt')") == too_long
	assert file_test_error(mut db, "VALUES READ_JSON_FILE('/d/a.txt')") == too_long
	assert file_test_error(mut db, "VALUES READ_JSON_FILE('/d/c.txt')") == too_long
	assert db.query("VALUES CHAR_LENGTH(READ_FILE('/d/b.txt'))")!.rows[0].get_int('COL1')! == max_character_length
	assert db.query("VALUES READ_FILE('/d/a.txt', -2, 5)")!.rows[0].get_string('COL1')! == 'aa'
}

// An error from the operating system (such as a file that cannot be read) is
// a 58030 io error. A process of root can read any file, so it is not tested
// there.
fn test_file_io_errors() ! {
	$if windows {
		return
	}
	if os.geteuid() == 0 {
		return
	}
	dir := file_test_dir('io')
	locked := os.join_path(dir, 'locked')
	defer {
		os.chmod(locked, 0o700) or {}
		os.rmdir_all(dir) or {}
	}
	os.mkdir_all(locked)!
	os.write_file(os.join_path(locked, 'a.txt'), 'a')!
	os.mkdir(os.join_path(locked, 'empty'))!
	os.write_file(os.join_path(dir, 'b.txt'), 'b')!
	os.chmod(os.join_path(dir, 'b.txt'), 0)!
	mut db := open_with_files([FileAlias{dir, '/d', .read_write}])!
	defer {
		db.close()
	}

	read_error := file_test_error(mut db, "VALUES READ_FILE('/d/b.txt')")
	assert read_error.starts_with('58030 '), read_error
	assert file_test_error(mut db, "VALUES READ_FILE('/d/b.txt', 0, 1)").starts_with('58030 ')
	assert file_test_error(mut db, "VALUES APPEND_FILE('/d/b.txt', 'x')").starts_with('58030 ')
	os.chmod(locked, 0)!
	assert file_test_error(mut db, "SELECT * FROM READ_DIR('/d/locked')").starts_with('58030 ')
	os.chmod(locked, 0o500)!
	assert file_test_error(mut db, "VALUES WRITE_FILE('/d/locked/new.txt', 'x')").starts_with('58030 ')
	assert file_test_error(mut db, "VALUES DELETE_FILE('/d/locked/a.txt')").starts_with('58030 ')
	assert file_test_error(mut db, "VALUES MAKE_DIR('/d/locked/sub')").starts_with('58030 ')
	assert file_test_error(mut db, "VALUES REMOVE_DIR('/d/locked/empty')").starts_with('58030 ')
}
