// The web server of "vsql app", see docs/app.rst and docs/cli-app.rst.
module app

import io
import json2
import net
import net.urllib
import sync
import time
import vsql

// serve runs the web server of the app on host and port, for the files in
// paths (see App). It returns only if it cannot start. isolation_level is the
// isolation level of each transaction that does not set one, also the imports.
// files are the files that the file functions (such as READ_FILE) can use (see
// ConnectionOptions.files).
pub fn serve(paths []string, host string, port int, isolation_level vsql.IsolationLevel, files []vsql.FileAlias) ! {
	// The app attaches the other files as catalogs, with the name of their
	// file. The names must be unique. Each request opens the files again (see
	// below), so an in-memory database is empty for each request.
	mut catalog_names := []string{}
	for path in paths {
		if path == ':memory:' {
			return error('${path}: an in-memory database is not supported, use a file')
		}
		name := vsql.catalog_name_from_path(path)
		if name in catalog_names {
			return error('${path}: there is already a catalog named "${name}" (catalogs are named after their file, up to the first ".")')
		}
		catalog_names << name
	}

	// Each request opens its own connection, so that it sees the latest
	// committed data. The connections must share one mutex for each file, the
	// same as the server (see ConnectionOptions). A query that uses more than
	// one catalog locks each of them, so the files cannot share a mutex.
	mut options := []vsql.ConnectionOptions{}
	for _ in paths {
		mut file_options := vsql.default_connection_options()
		file_options.mutex = sync.new_rwmutex()
		file_options.isolation_level = isolation_level
		file_options.files = files
		options << file_options
	}

	mut family := net.AddrFamily.ip
	mut address := '${host}:${port}'
	if host.contains(':') {
		family = .ip6
		address = '[${host}]:${port}'
	}
	mut listener := net.listen_tcp(family, address) or {
		return error('cannot listen on ${address}: ${err}')
	}
	println('ready on http://${listener.addr()!}')

	for i, path in paths {
		create_app_tables(path, options[i])!
	}

	a := &App{
		db_files:      paths
		catalog_names: catalog_names
		options:       options
	}
	for {
		mut conn := listener.accept() or { continue }
		spawn a.handle(mut conn)
	}
}

struct App {
	// db_files are the files that the app opens. Each file has its own
	// VSQL_APP, and the first file is the current catalog. catalog_names and
	// options have one item for each file.
	db_files      []string
	catalog_names []string
	options       []vsql.ConnectionOptions
mut:
	// results is the last result of each tab (by its reference, see Tab.ref).
	// When the user goes back to a tab, the tab shows the result again, but it
	// does not run again. The app does not save the results when it stops.
	results shared map[string]TabResult
	// imports are the imports that run now, by tab (see import_tab.v).
	imports shared map[string]ImportJob
	// transactions are the connections of the QUERY tabs (by ref) that have a
	// transaction open, see transaction.v.
	transactions shared map[string]&TabConnection
}

// handle answers one HTTP request and closes the connection. A GET shows the
// active tab. The tabs and the editor are one form that posts with the current
// tab. Thus, the app always saves the SQL in the editor before it runs the SQL,
// or goes to, adds or closes a tab.
fn (a &App) handle(mut conn net.TcpConn) {
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(10 * time.second)
	mut reader := io.new_buffered_reader(reader: conn)
	defer {
		reader.free()
	}

	// For example: "GET / HTTP/1.1"
	parts := (reader.read_line() or { return }).split(' ')
	if parts.len != 3 {
		write_response(mut conn, '400 Bad Request', 'text/plain', 'bad request')
		return
	}
	method, url := parts[0], parts[1]
	if method !in ['GET', 'POST'] || url.all_before('?') != '/' {
		write_response(mut conn, '404 Not Found', 'text/plain', 'not found')
		return
	}

	mut content_length := 0
	for {
		line := reader.read_line() or { return }
		if line == '' {
			break
		}
		if line.to_lower().starts_with('content-length:') {
			content_length = line.all_after(':').trim_space().int()
		}
	}

	mut body := []u8{len: content_length}
	mut n := 0
	for n < content_length {
		n += reader.read(mut body[n..]) or { return }
	}

	form := urllib.parse_query(body.bytestr()) or { urllib.new_values() }
	// The command of an EXPORT tab as its options change, see export.v.
	if _ := form.get('export_command') {
		preview := a.export_preview(form) or {
			write_response(mut conn, '400 Bad Request', 'text/plain; charset=utf-8', err.msg())
			return
		}
		write_response(mut conn, '200 OK', 'application/json', preview)
		return
	}
	// The command of an IMPORT tab as its options change, see import_tab.v.
	if _ := form.get('import_command') {
		preview := a.import_preview(form) or {
			write_response(mut conn, '400 Bad Request', 'text/plain; charset=utf-8', err.msg())
			return
		}
		write_response(mut conn, '200 OK', 'application/json', preview)
		return
	}
	// The functions of a file, for the Functions popup of a query tab (see
	// functions.v).
	if catalog := form.get('functions') {
		html := a.functions_html(catalog) or {
			write_response(mut conn, '500 Internal Server Error', 'text/plain; charset=utf-8',
				err.msg())
			return
		}
		write_response(mut conn, '200 OK', 'text/html; charset=utf-8', html)
		return
	}
	// The progress of an IMPORT tab, see import_tab.v.
	if _ := form.get('import_status') {
		write_response(mut conn, '200 OK', 'application/json', a.import_status(form.get('tab') or {
			''
		}))
		return
	}
	if _ := form.get('import_cancel') {
		a.cancel_import(form.get('tab') or { '' }, false)
		conn.write_string('HTTP/1.0 303 See Other\r\nLocation: /\r\nContent-Length: 0\r\nConnection: close\r\n\r\n') or {}
		return
	}
	// Load on a tab of demo data, with the file that the browser downloaded. It
	// runs in the background, the same as the import of a different file.
	if demo_text := form.get('demo_text') {
		a.start_demo(form, demo_text) or {
			write_response(mut conn, '500 Internal Server Error', 'text/plain', err.msg())
			return
		}
		conn.write_string('HTTP/1.0 303 See Other\r\nLocation: /\r\nContent-Length: 0\r\nConnection: close\r\n\r\n') or {}
		return
	}
	// Only the Import button of an IMPORT tab posts the file. The import runs
	// in the background.
	if import_text := form.get('import_text') {
		a.start_import(form, import_text) or {
			write_response(mut conn, '500 Internal Server Error', 'text/plain', err.msg())
			return
		}
		conn.write_string('HTTP/1.0 303 See Other\r\nLocation: /\r\nContent-Length: 0\r\nConnection: close\r\n\r\n') or {}
		return
	}
	// Export is a download, so the page does not change. But if the export
	// fails, the tab shows the error.
	if _ := form.get('export_run') {
		a.respond(true, form) or {}
		ref := form.get('tab') or { '' }
		if download := a.export_download(form) {
			lock a.results {
				a.results[ref] = TabResult{}
			}
			// The filename is in quotes, so it cannot have a quote.
			filename := download.filename.runes().map(if it < ` ` || it == `"` { `_` } else { it }).string()
			conn.write_string('HTTP/1.0 200 OK\r\nContent-Type: ${download.content_type}\r\nContent-Disposition: attachment; filename="${filename}"\r\nContent-Length: ${download.body.len}\r\nConnection: close\r\n\r\n${download.body}') or {}
			return
		} else {
			lock a.results {
				a.results[ref] = TabResult{
					error: err.msg()
				}
			}
			conn.write_string('HTTP/1.0 303 See Other\r\nLocation: /\r\nContent-Length: 0\r\nConnection: close\r\n\r\n') or {}
			return
		}
	}
	response := a.respond(method == 'POST', form) or {
		write_response(mut conn, '500 Internal Server Error', 'text/plain', err.msg())
		return
	}
	if response.starts_with('/') {
		conn.write_string('HTTP/1.0 303 See Other\r\nLocation: ${response}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n') or {}
	} else {
		write_response(mut conn, '200 OK', 'text/html; charset=utf-8', response)
	}
}

fn write_response(mut conn net.TcpConn, status string, content_type string, body string) {
	conn.write_string('HTTP/1.0 ${status}\r\nContent-Type: ${content_type}\r\nContent-Length: ${body.len}\r\nConnection: close\r\n\r\n${body}') or {}
}

// open opens the first file, and attaches the others as catalogs.
fn (a &App) open() !&vsql.Connection {
	mut conn := vsql.open_database(a.db_files[0], a.options[0])!
	for i, path in a.db_files {
		if i > 0 {
			conn.add_catalog(a.catalog_names[i], path, a.options[i])!
		}
	}

	return conn
}

// respond returns the page, or the URL to redirect to (it starts with "/").
fn (a &App) respond(is_post bool, form urllib.Values) !string {
	mut conn := a.open()!
	defer {
		conn.close()
	}

	// When the page shows a tab, the tab does not run (only Run does that). It
	// shows the last result.
	//
	// An import can complete while the app makes the page (for example, just
	// after the user cancels it). Then the page has the tab from before the
	// import completed, and no result, which looks like an interrupted import.
	// Thus, the app makes the page again if an import started or completed at
	// the same time.
	if !is_post {
		for {
			running := a.running_imports()
			tabs := a.tabs(mut conn)!
			tab := tabs.filter(it.active)[0] or { no_tab }
			result := rlock a.results {
				a.results[tab.ref()] or { TabResult{} }
			}
			page := a.page(mut conn, tabs, tab, result, Confirm{})!
			if a.running_imports() == running {
				return page
			}
		}
	}

	all_tabs := a.tabs(mut conn)!

	tab_ref := form.get('tab') or { '' }
	tab := all_tabs.filter(it.ref() == tab_ref)[0] or { no_tab }
	query_text := form.get('sql') or { tab.query_text }
	// The value and type of each "?" are posted with the SQL.
	params := if _ := form.get('sql') { posted_params(form) } else { tab.params }
	payload := if tab.tab_type == export_tab && (form.get('export_file') or { '\0' }) != '\0' {
		json2.encode(export_form(form, json2.decode[ExportPayload](tab.payload)!.source))
	} else if tab.tab_type == import_tab && (form.get('import_schema') or { '\0' }) != '\0' {
		json2.encode(import_form(form))
	} else if tab.tab_type == import_tab && (form.get('demo_schema') or { '\0' }) != '\0' {
		json2.encode(demo_form(form))
	} else {
		form.get('payload') or { tab.payload }
	}
	query_schema := form.get('query_schema') or { tab.schema }
	// The isolation level and access mode cannot change while the tab has a
	// transaction open, so the form does not post them.
	posted_isolation := form.get('query_isolation') or { tab.isolation_level }
	isolation_level := if posted_isolation in isolation_levels { posted_isolation } else { '' }
	read_only := if access := form.get('query_access') {
		access == 'READ ONLY'
	} else {
		tab.read_only
	}
	if tab.tab_type == query_tab && tab.id != no_tab.id {
		save_tab(mut conn, tab, query_text, params, query_schema, isolation_level, read_only)!
	}
	if tab.tab_type != query_tab && payload != tab.payload {
		save_payload(mut conn, tab, payload)!
	}
	// If there is no tab, a new tab is in the first file.
	catalog := if tab.id == no_tab.id { a.catalog_names[0] } else { tab.catalog }

	// Export on a query tab opens a new tab to export it.
	if tab.tab_type == query_tab && tab.id != no_tab.id && (form.get('export_query_tab') or { '' }) != '' {
		a.open_query_export(mut conn, tab, query_text, params)!
		return '/'
	}

	for file in a.catalog_names {
		// Export in the menu of a file, schema or table opens a new tab to
		// export it.
		if value := form.get('export:${file}') {
			a.open_export(mut conn, file, value)!
			return '/'
		}
		// Load demo data in the menu of a file opens a new tab to choose it.
		if _ := form.get('demo:${file}') {
			a.open_demo(mut conn, file)!
			return '/'
		}
		// Import in the menu of a file, schema or table opens a new tab to
		// import into it.
		if value := form.get('import:${file}') {
			a.open_import(mut conn, file, value)!
			return '/'
		}
		// A table in the sidebar opens a new tab of its file that runs SELECT *
		// on it. The tab runs in that file, so the query does not need the
		// catalog.
		if table := form.get('query:${file}') {
			a.query_table(mut conn, file, table)!
			return '/'
		}
		// The drop of a schema, table, sequence, index or constraint in the
		// sidebar (such as "DROP TABLE FOO.BAR" or
		// "ALTER TABLE FOO.BAR DROP CONSTRAINT C"). It runs in the file of the
		// object after the user confirms it. Then the page shows the tab again,
		// with its last result (the tab does not run again).
		if stmt := form.get('drop:${file}') {
			last := rlock a.results {
				a.results[tab.ref()] or { TabResult{} }
			}
			return a.page(mut conn, all_tabs, Tab{
				...tab
				query_text: query_text
				params:     params
				payload:    payload
			}, last, Confirm{stmt, 'drop_confirmed:${file}', stmt, file})
		}
		if stmt := form.get('drop_confirmed:${file}') {
			a.run_in_file(mut conn, file, stmt) or {
				last := rlock a.results {
					a.results[tab.ref()] or { TabResult{} }
				}
				return a.page(mut conn, all_tabs, tab, TabResult{
					...last
					error: err.msg()
				}, Confirm{})
			}
			return '/'
		}
		// Vacuum and "Vacuum analyze" are in the menu of a file, schema or
		// table. They open a new VACUUM tab of the file, where the user chooses
		// the options (see vacuum.v). The posted value is the object of
		// VACUUM ON, such as "TABLE FOO.BAR".
		for name, analyze in {
			'vacuum':  false
			'analyze': true
		} {
			if object := form.get('${name}:${file}') {
				a.add_tab(mut conn, file, vacuum_tab, 'Vacuum', new_vacuum_payload(object,
					analyze))!
				return '/'
			}
		}
		// A table in the sidebar (its schema and name as JSON) opens a new tab
		// of its file to alter it.
		if table := form.get('alter:${file}') {
			names := json2.decode[[]string](table)!
			if names.len != 2 {
				return error('bad table: ${table}')
			}
			a.add_tab(mut conn, file, alter_table_tab, 'Alter ${names[1]}', a.alter_table_payload(mut conn,
				file, names[0], names[1])!)!
			return '/'
		}
		// A schema in the sidebar opens a new tab of its file to create a
		// sequence in it. A sequence (its schema and name as JSON) opens a new
		// tab to change it.
		if schema := form.get('add_sequence:${file}') {
			a.add_tab(mut conn, file, sequence_tab, 'New sequence', new_sequence_payload(schema))!
			return '/'
		}
		if sequence := form.get('edit_sequence:${file}') {
			names := json2.decode[[]string](sequence)!
			if names.len != 2 {
				return error('bad sequence: ${sequence}')
			}
			a.add_tab(mut conn, file, sequence_tab, 'Edit ${names[1]}', a.edit_sequence_payload(mut conn,
				file, names[0], names[1])!)!
			return '/'
		}
		// "Next value" on a sequence opens a new tab of its file with
		// NEXT VALUE FOR. The tab does not run it, because the query uses the
		// value.
		if sequence := form.get('next_value:${file}') {
			a.add_query_tab(mut conn, file, next_value_sql(sequence))!
			return '/'
		}
		// A schema in the sidebar opens a new tab of its file to create a view
		// in it. A view (its schema and name as JSON) opens a new tab to change
		// it.
		if schema := form.get('add_view:${file}') {
			a.add_tab(mut conn, file, view_tab, 'New view', new_view_payload(schema))!
			return '/'
		}
		if view := form.get('edit_view:${file}') {
			names := json2.decode[[]string](view)!
			if names.len != 2 {
				return error('bad view: ${view}')
			}
			a.add_tab(mut conn, file, view_tab, 'Edit ${names[1]}', a.edit_view_payload(mut conn,
				file, names[0], names[1])!)!
			return '/'
		}
		// A schema in the sidebar opens a new tab of its file to create a table
		// in it.
		if schema := form.get('add_table:${file}') {
			a.add_tab(mut conn, file, create_table_tab, 'New table', new_table_payload(schema))!
			return '/'
		}
	}
	// "Create schema" in the menu of a catalog posts the CREATE SCHEMA.
	// "Create index" and "Add constraint" in the menu of a table post the
	// CREATE INDEX or the ALTER TABLE ... ADD. Each also posts the file to run
	// it in.
	for object in ['schema', 'index', 'constraint'] {
		if create_sql := form.get('create_${object}') {
			create_catalog := form.get('create_${object}_catalog') or { '' }
			if create_catalog !in a.catalog_names {
				return error('no such catalog: ${create_catalog}')
			}
			a.run_in_file(mut conn, create_catalog, create_sql) or {
				last := rlock a.results {
					a.results[tab.ref()] or { TabResult{} }
				}
				return a.page(mut conn, all_tabs, Tab{
					...tab
					query_text: query_text
					params:     params
					payload:    payload
				}, TabResult{
					...last
					error: err.msg()
				}, Confirm{})
			}
			return '/'
		}
	}
	if other_tab := form.get('goto') {
		a.activate_tab(mut conn, all_tabs.filter(it.ref() == other_tab)[0] or { no_tab })!
		return '/'
	}
	// The + of the sidebar adds a tab to its file. The + of the tab bar adds a
	// tab to the file of the current tab.
	if new_catalog := form.get('new') {
		a.add_query_tab(mut conn, if new_catalog in a.catalog_names { new_catalog } else { catalog },
			show_tables_sql)!
		return '/'
	}
	if close := form.get('close') {
		for t in all_tabs {
			if t.ref() == close {
				a.close_tab(mut conn, t, tab)!
			}
		}
		return '/'
	}
	// The history tab shows the history of a file. A query from it opens in a
	// new tab of that file, but it does not run.
	if history_catalog := form.get('history') {
		a.show_history_tab(mut conn, all_tabs, if history_catalog in a.catalog_names {
			history_catalog
		} else {
			a.catalog_names[0]
		})!
		return '/'
	}
	if open_sql := form.get('open') {
		// The new tab uses the schema of the tab that the query comes from, if
		// that tab has a schema.
		a.add_tab(mut conn, catalog, query_tab, open_sql, json2.encode(QueryPayload{
			query_text: open_sql
			schema:     query_schema
		}))!
		return '/'
	}

	// An ALTER_TABLE tab runs its statements in a transaction. Then it closes,
	// and a new tab of the file queries the table. If a statement fails, the
	// transaction changes nothing, and the tab shows the error.
	if tab.tab_type == alter_table_tab {
		if _ := form.get('alter_table') {
			a.run_in_transaction(mut conn, tab.catalog, form.get('alter_sql') or { '' }) or {
				return a.page(mut conn, all_tabs, Tab{
					...tab
					payload: payload
				}, TabResult{
					error: err.msg()
				}, Confirm{})
			}
			a.close_tab(mut conn, tab, tab)!
			a.query_table(mut conn, tab.catalog, json2.decode[AlterTablePayload](payload)!.table)!
		}
		return '/'
	}
	// A CREATE_TABLE tab creates the table. Then it closes, and a new tab of
	// the file queries the table (which is empty). If the CREATE TABLE fails,
	// the tab shows the error. A different post (such as a save of the payload)
	// shows the tab again.
	if tab.tab_type == create_table_tab {
		if _ := form.get('create_table') {
			a.run_in_file(mut conn, tab.catalog, form.get('create_sql') or { '' }) or {
				return a.page(mut conn, all_tabs, Tab{
					...tab
					payload: payload
				}, TabResult{
					error: err.msg()
				}, Confirm{})
			}
			a.close_tab(mut conn, tab, tab)!
			a.query_table(mut conn, tab.catalog, form.get('created_table') or { '' })!
		}
		return '/'
	}
	// Run on a VACUUM tab opens a new tab of the file that runs the VACUUM and
	// shows what it did (see vacuum_query). The VACUUM tab stays open.
	if tab.tab_type == vacuum_tab {
		if _ := form.get('run_vacuum') {
			a.run_in_new_tab(mut conn, tab.catalog, vacuum_query(form.get('vacuum_sql') or {
				''
			}), default_query_schema)!
		}
		return '/'
	}
	// A VIEW tab is closed once the view is created (and the view it changes
	// is dropped, in the same transaction), and the view is queried in a new
	// tab of the file. If it fails, nothing is changed and the error is shown
	// on the tab.
	if tab.tab_type == view_tab {
		// Run opens the query of the view in a new tab. The query runs in the
		// schema of the view, because its names are looked up there. The VIEW
		// tab is kept.
		if _ := form.get('run_view') {
			view := json2.decode[ViewPayload](payload)!
			a.run_in_new_tab(mut conn, tab.catalog, view.query.trim_space(), entered_name(view.schema))!
			return '/'
		}
		if _ := form.get('save_view') {
			a.run_in_transaction(mut conn, tab.catalog, form.get('view_sql') or { '' }) or {
				return a.page(mut conn, all_tabs, Tab{
					...tab
					payload: payload
				}, TabResult{
					error: err.msg()
				}, Confirm{})
			}
			a.close_tab(mut conn, tab, tab)!
			a.query_table(mut conn, tab.catalog, form.get('view_name') or { '' })!
		}
		return '/'
	}
	// A SEQUENCE tab closes after it creates or changes the sequence. If the
	// statement fails, it changes nothing, and the tab shows the error.
	if tab.tab_type == sequence_tab {
		if _ := form.get('save_sequence') {
			a.run_in_file(mut conn, tab.catalog, form.get('sequence_sql') or { '' }) or {
				return a.page(mut conn, all_tabs, Tab{
					...tab
					payload: payload
				}, TabResult{
					error: err.msg()
				}, Confirm{})
			}
			a.close_tab(mut conn, tab, tab)!
		}
		return '/'
	}
	if tab.id == no_tab.id || tab.tab_type != query_tab {
		return '/'
	}

	// Commit or Rollback on a tab that has a transaction open. The last result
	// is kept.
	if end := form.get('end_transaction') {
		last := rlock a.results {
			a.results[tab.ref()] or { TabResult{} }
		}
		stmt := if end == 'COMMIT' { 'COMMIT' } else { 'ROLLBACK' }
		msg := a.end_transaction(tab.ref(), stmt) or {
			add_history(mut conn, catalog, tab.id, History{
				query_text: stmt
				error:      err.msg()
			})!
			return a.page(mut conn, a.tabs(mut conn)!, tab, TabResult{
				...last
				error: err.msg()
			}, Confirm{})
		}
		add_history(mut conn, catalog, tab.id, History{
			query_text: stmt
			message:    msg
		})!
		lock a.results {
			a.results[tab.ref()] = TabResult{
				...last
				notice: if stmt == 'COMMIT' {
					'The transaction was committed.'
				} else {
					'The transaction was rolled back.'
				}
			}
		}
		return '/'
	}

	// The changes to the rows of an editable result (see edit.v), which all
	// run in one transaction. If they fail, the page has the error and
	// app_edit.js keeps the changes to try again.
	if changes := form.get('changes') {
		last := rlock a.results {
			a.results[tab.ref()] or { TabResult{} }
		}
		table := a.find_edit_table(mut conn, form.get('catalog') or { '' }, form.get('schema') or {
			''
		}, form.get('table') or { '' })!
		mut queries := []string{}
		for i in 0 .. changes.int() {
			queries << build_change(table, change_form(form, i)) or {
				return a.page(mut conn, all_tabs, tab, TabResult{
					...last
					error: err.msg()
				}, Confirm{})
			}
		}
		a.apply_changes(Tab{
			...tab
			isolation_level: isolation_level
			read_only:       read_only
		}, queries, query_text, params, query_schema) or {
			return a.page(mut conn, all_tabs, tab, TabResult{
				...last
				error: err.msg()
			}, Confirm{})
		}
		return '/'
	}

	// Explain runs the SQL with EXPLAIN before it. The SQL of the tab does not
	// change.
	mut explain := false
	if _ := form.get('explain') {
		explain = true
	}
	run_sql := if explain { 'EXPLAIN ${query_text}' } else { query_text }
	result, h := a.run_tab(Tab{
		...tab
		isolation_level: isolation_level
		read_only:       read_only
	}, run_sql, params, query_schema, explain)!
	add_history(mut conn, catalog, tab.id, h)!
	lock a.results {
		a.results[tab.ref()] = result
	}
	title_tab(mut conn, tab, query_text)!
	a.activate_tab(mut conn, tab)!
	return a.page(mut conn, a.tabs(mut conn)!, Tab{tab.id, tab.tab_type, tab_title(query_text), query_text, true, params, '', catalog, query_schema, tab.viewed, isolation_level, read_only},
		result, Confirm{})
}

// run_in_transaction runs every statement with a file as the current catalog,
// or none of them if one fails.
fn (a &App) run_in_transaction(mut conn vsql.Connection, catalog string, statements string) ! {
	set_catalog(mut conn, catalog)!
	defer {
		set_catalog(mut conn, a.catalog_names[0]) or {}
	}
	conn.query('START TRANSACTION')!
	for stmt in vsql.split_statements(statements) {
		conn.query(stmt) or {
			conn.query('ROLLBACK') or {}
			return err
		}
	}
	conn.query('COMMIT')!
}

// query_table opens a new tab of a file that runs SELECT * on a table.
fn (a &App) query_table(mut conn vsql.Connection, catalog string, table string) !Tab {
	return a.run_in_new_tab(mut conn, catalog, 'SELECT * FROM ${table}', default_query_schema)
}

// run_in_new_tab opens SQL in a new QUERY tab of a file, with a schema chosen
// (by name), and runs it.
fn (a &App) run_in_new_tab(mut conn vsql.Connection, catalog string, query_text string, schema string) !Tab {
	new_tab := a.add_tab(mut conn, catalog, query_tab, query_text, json2.encode(QueryPayload{
		query_text: query_text
		schema:     if schema == default_query_schema { '' } else { schema }
	}))!
	result, h := a.run_query(mut conn, query_text, Params{}, catalog, schema, false)!
	add_history(mut conn, catalog, new_tab.id, h)!
	lock a.results {
		a.results[new_tab.ref()] = result
	}

	return new_tab
}

// run_in_file runs SQL with a file as the current catalog.
fn (a &App) run_in_file(mut conn vsql.Connection, catalog string, query_text string) ! {
	set_catalog(mut conn, catalog)!
	defer {
		set_catalog(mut conn, a.catalog_names[0]) or {}
	}
	conn.query(query_text)!
}

// apply_changes runs the changes to the rows (see run_changes), then the SQL
// of the tab again for its result. They run on the connection of the tab, so
// they are part of its transaction if it has one open (see transaction.v).
fn (a &App) apply_changes(tab Tab, queries []string, query_text string, params Params, schema string) ! {
	mut tc := a.tab_connection(tab)!
	mut conn := tc.conn
	run_changes(mut conn, queries) or {
		a.release_tab_connection(tab.ref(), mut tc) or {}
		return err
	}
	result, _ := a.run_query(mut conn, query_text, params, tab.catalog, schema, false) or {
		a.release_tab_connection(tab.ref(), mut tc) or {}
		return err
	}
	a.release_tab_connection(tab.ref(), mut tc)!
	lock a.results {
		a.results[tab.ref()] = TabResult{
			...result
			status: 'Saved ${queries.len} ${vsql.pluralize(queries.len, 'change')}, ${result.status}'
		}
	}
}
