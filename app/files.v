// The files of "vsql app", which can be attached and detached while it's
// running, see docs/app.rst.
module app

import os
import sync
import vsql

// AppFiles are the files that are open, each has its own VSQL_APP and the
// first one is the current catalog. catalog_names and options are for each
// file. They are only kept while the app is running: a file that's attached
// in the app isn't open the next time it's started, unless it's given again.
struct AppFiles {
mut:
	paths         []string
	catalog_names []string
	options       []vsql.ConnectionOptions
}

// check_attach returns an error if path can't be another file. The catalog
// names must be unique, and a file can't be open twice (it would have two
// mutexes).
fn (files AppFiles) check_attach(path string) ! {
	if path == ':memory:' {
		return error('${path}: an in-memory database is not supported, use a file')
	}
	name := vsql.catalog_name_from_path(path)
	if name in files.catalog_names {
		return error('${path}: there is already a catalog named "${name}" (catalogs are named after their file, up to the first ".")')
	}
	real_path := os.real_path(path)
	for i, other in files.paths {
		if os.real_path(other) == real_path {
			return error('${path}: the file is already open as "${files.catalog_names[i]}"')
		}
	}
}

// add adds a file after the others (see check_attach). Each request opens its
// own connection (so it sees the latest committed data), they must share the
// same mutex for each file like the server, see ConnectionOptions. A query that
// uses more than one catalog locks each of them, so they can't share a mutex.
fn (mut files AppFiles) add(path string, isolation_level vsql.IsolationLevel) {
	mut options := vsql.default_connection_options()
	options.mutex = sync.new_rwmutex()
	options.isolation_level = isolation_level
	files.paths << path
	files.catalog_names << vsql.catalog_name_from_path(path)
	files.options << options
}

// attach_file is Attach file in the menu of the first file. The file is
// created if it doesn't exist, like the files given to "vsql app", and its
// VSQL_APP is created. A relative path is from the folder that the app was
// started in.
fn (a &App) attach_file(path string) ! {
	if path == '' {
		return error('enter the path of a file to attach')
	}
	files := rlock a.files {
		AppFiles{
			paths:         a.files.paths.clone()
			catalog_names: a.files.catalog_names.clone()
		}
	}
	files.check_attach(path)!
	mut new_files := AppFiles{}
	new_files.add(path, a.isolation_level)
	create_app_tables(path, new_files.options[0]) or { return error('${path}: ${err.msg()}') }

	// It's checked again in case the same file was attached in the meantime.
	lock a.files {
		a.files.check_attach(path)!
		a.files.paths << new_files.paths[0]
		a.files.catalog_names << new_files.catalog_names[0]
		a.files.options << new_files.options[0]
	}
}

// detach_file is Detach in the menu of a file other than the first one. Its
// tabs are kept in the file, so they're there again when it's attached again.
// If the active tab is one of them, the first tab of the other files is
// active. A file that's importing can't be detached.
fn (a &App) detach_file(mut conn vsql.Connection, catalog string) ! {
	names := a.catalog_names()
	if catalog !in names {
		return error('no such catalog: ${catalog}')
	}
	if catalog == names[0] {
		return error("${catalog}: the first file can't be detached")
	}
	if a.running_imports().any(it.all_before_last(':') == catalog) {
		return error('${catalog}: a file is being imported into it, it can be detached once the import is finished or cancelled')
	}

	was_active := a.tabs(mut conn)!.any(it.active && it.catalog == catalog)
	conn.query('UPDATE ${app_table(catalog, 'tabs')} SET active = FALSE WHERE active')!
	lock a.files {
		i := a.files.catalog_names.index(catalog)
		if i > 0 {
			a.files.paths.delete(i)
			a.files.catalog_names.delete(i)
			a.files.options.delete(i)
		}
	}
	lock a.results {
		for ref in a.results.keys() {
			if ref.all_before_last(':') == catalog {
				a.results.delete(ref)
			}
		}
	}
	if was_active {
		a.activate_tab(mut conn, a.tabs(mut conn)![0] or { no_tab })!
	}
}
