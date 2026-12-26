module app

import json2
import os
import strings
import vsql

// Confirm is a change (such as a DROP TABLE) that the user must confirm
// before it runs. A popup shows the SQL (sql) and the file that it runs in
// (catalog). When the user confirms it, the popup posts name with value.
struct Confirm {
	sql     string
	name    string
	value   string
	catalog string
}

// page renders the sidebar, the tabs, the SQL editor for tab and its last
// result. If confirm has sql, the page also shows the popup to confirm it.
fn (a &App) page(mut conn vsql.Connection, all_tabs []Tab, tab Tab, result TabResult, confirm Confirm) !string {
	mut sb := strings.new_builder(4096)
	sb.write_string('<!doctype html><html><head><meta charset="utf-8">')
	sb.write_string('<meta name="viewport" content="width=device-width, initial-scale=1">')
	sb.write_string('<title>vsql</title><style>${app_css.to_string()}</style></head><body>')
	a.write_sidebar(mut sb, mut conn, all_tabs, tab)!
	sb.write_string('<main>')
	a.write_tabs(mut sb, all_tabs, tab)

	if tab.id == no_tab.id {
		sb.write_string('</form><p class="empty">Choose a table, or use + to add a tab.</p>')
	} else if tab.tab_type == history_tab {
		// When the user chooses a query, it opens in a new tab, but it does not
		// run.
		sb.write_string('</form>')
		entries := all_history(mut conn, tab.catalog)!
		if entries.len == 0 {
			sb.write_string('<p class="empty">No queries have been run.</p>')
		}
		if entries.len > 0 {
			write_history_search(mut sb)
		}
		write_history_list(mut sb, entries, true)
	} else if tab.tab_type == create_table_tab {
		write_create_table(mut sb, tab, result)
	} else if tab.tab_type == alter_table_tab {
		write_alter_table(mut sb, tab, result)
	} else if tab.tab_type == sequence_tab {
		write_sequence(mut sb, tab, result)!
	} else if tab.tab_type == view_tab {
		write_view(mut sb, tab, result)!
	} else if tab.tab_type == export_tab {
		a.write_export(mut sb, mut conn, tab, result)!
	} else if tab.tab_type == import_tab {
		a.write_import(mut sb, mut conn, tab)!
	} else if tab.tab_type == vacuum_tab {
		a.write_vacuum(mut sb, mut conn, tab)!
	} else {
		entries := history(mut conn, tab.catalog, tab.id)!

		// The editor is a transparent textarea over a highlighted copy of its
		// text (see app.js).
		sb.write_string('<div class="editor"><pre aria-hidden="true"></pre>')
		autofocus := if confirm.sql == '' { ' autofocus' } else { '' }
		sb.write_string('<textarea name="sql" rows="6" spellcheck="false"${autofocus} placeholder="SELECT * FROM ...">${html_escape(tab.query_text)}</textarea></div>')
		// The inputs for each "?" are added as the SQL changes (see app.js).
		sb.write_string('<div class="params" hidden data-values="${html_escape(json2.encode(tab.params.values))}" data-types="${html_escape(json2.encode(tab.params.types))}"></div>')
		// The file that the SQL runs in, and a <select> of the schema that the
		// SQL runs in. Thus, the names in the SQL do not need a schema.
		schemas := a.query_schemas(mut conn, tab.catalog)!
		query_schema := query_tab_schema(schemas, tab.schema)
		sb.write_string('<div class="actions"><span class="catalog">${a.file_dot(tab.catalog)}${html_escape(tab.catalog)}</span><select name="query_schema" class="query-schema" title="The schema that the SQL runs in" aria-label="Schema">')
		for schema in schemas {
			selected := if schema == query_schema { ' selected' } else { '' }
			sb.write_string('<option value="${html_escape(schema)}"${selected}>${html_escape(schema)}</option>')
		}
		sb.write_string('</select>')
		// The isolation level and access mode of each transaction of the tab, see
		// transaction.v. They cannot change while the tab has a transaction open.
		in_transaction := a.has_transaction(tab.ref())
		disabled := if in_transaction {
			' disabled title="It can\'t be changed while a transaction is open"'
		} else {
			''
		}
		sb.write_string('<select name="query_isolation" class="query-isolation" aria-label="Isolation level"${if in_transaction {
			disabled
		} else {
			' title="The isolation level of each transaction"'
		}}>')
		for level in isolation_levels {
			selected := if level == tab.isolation_level { ' selected' } else { '' }
			label := if level == '' { 'Default isolation' } else { level }
			sb.write_string('<option value="${level}"${selected}>${label}</option>')
		}
		sb.write_string('</select><select name="query_access" class="query-access" aria-label="Access mode"${if in_transaction {
			disabled
		} else {
			' title="The access mode of each transaction"'
		}}>')
		for access in ['READ WRITE', 'READ ONLY'] {
			selected := if (access == 'READ ONLY') == tab.read_only { ' selected' } else { '' }
			sb.write_string('<option value="${access}"${selected}>${access}</option>')
		}
		sb.write_string('</select><span class="status">${html_escape(result.status)}</span>')
		if in_transaction {
			sb.write_string('<span class="transaction-open">Transaction open</span>')
			sb.write_string('<button type="submit" name="end_transaction" value="COMMIT" class="run commit" title="Commit the transaction">Commit</button>')
			sb.write_string('<button type="submit" name="end_transaction" value="ROLLBACK" class="run rollback" title="Roll back the transaction">Rollback</button>')
		}
		if result.has_rows {
			edit_attrs := if result.editable {
				''
			} else {
				' disabled title="Only the rows of SELECT * FROM a table with a PRIMARY KEY can be edited"'
			}
			sb.write_string('<span class="edit-hint" hidden>Empty = <code>DEFAULT</code>, <code>\\N</code> = <code>NULL</code>, <code>&quot;&quot;</code> = empty string</span>')
			sb.write_string('<button type="button" class="cancel-edit" hidden>Cancel edit</button><button type="button" class="edit"${edit_attrs}>Edit...</button>')
		}
		sb.write_string('<button type="button" class="show-functions" title="Insert a call to a function">Functions</button>')
		if entries.len > 0 {
			sb.write_string('<button type="button" class="show-history" title="Query History">Query History</button>')
		}
		sb.write_string('<button type="submit" name="export_query_tab" value="1" class="run export-query-tab" title="Export the result of this query">Export</button>')
		sb.write_string('<button type="submit" name="explain" value="1" class="run explain" title="Run with EXPLAIN">Explain</button>')
		sb.write_string('<button type="submit" class="run" title="Run (Ctrl+Enter)">Run <span class="shortcut">&#8963;&#8629;</span></button>${docs_link('https://vsql.readthedocs.io/en/latest/app.html#queries', 'Queries')}</div></form>')
		// When the user chooses a query from the history, it goes into the
		// editor, but it does not run (see app_history.js).
		if entries.len > 0 {
			sb.write_string('<dialog class="history"><div class="history-header"><strong>Query History</strong>${docs_link('https://vsql.readthedocs.io/en/latest/app.html#query-history', 'Query History')}<button type="button" class="close" title="Close">&times;</button></div>')
			write_history_search(mut sb)
			write_history_list(mut sb, entries, false)
			sb.write_string('</dialog>')
		}
		// The functions are loaded when the popup is first opened (see
		// functions_html). Choosing one puts a call to
		// it in the editor, where the cursor is (see app_history.js).
		sb.write_string('<dialog class="functions" data-catalog="${html_escape(tab.catalog)}"><div class="history-header"><strong>Functions</strong>${docs_link('https://vsql.readthedocs.io/en/latest/app.html#functions', 'Functions')}<button type="button" class="close" title="Close">&times;</button></div>')
		sb.write_string('<p class="loading">Loading...</p></dialog>')
	}
	if confirm.sql != '' {
		// The popup (see app_confirm.js) has a red Run button for a DROP.
		run_class := if confirm.sql.starts_with('DROP ') { ' class="delete"' } else { '' }
		sb.write_string('<dialog class="confirm confirm-sql"><form method="post" action="/"><input type="hidden" name="tab" value="${html_escape(tab.ref())}">')
		sb.write_string('<input type="hidden" name="${html_escape(confirm.name)}" value="${html_escape(confirm.value)}"><p class="confirm-file">${html_escape(confirm.catalog)}</p>${statement_docs_link(confirm.sql)}<pre class="sql">${html_escape(confirm.sql)}</pre>')
		sb.write_string('<button type="submit"${run_class} autofocus>Run</button><a href="/" class="cancel">Cancel</a></form></dialog>')
	}
	// A CREATE_TABLE, ALTER_TABLE, SEQUENCE, VIEW or EXPORT tab shows the
	// error itself.
	if result.error != '' && tab.tab_type !in [create_table_tab, alter_table_tab, sequence_tab,
		view_tab, export_tab] {
		sb.write_string('<p class="error">${html_escape(result.error)}</p>')
	}
	if result.notice != '' {
		sb.write_string('<p class="notice">${html_escape(result.notice)}</p>')
	}
	if tab.tab_type == import_tab {
		sb.write_string(result.output)
	}
	if tab.id != no_tab.id && tab.tab_type == query_tab {
		sb.write_string(if result.output == '' && result.status == '' {
			'<p class="empty">Run to see the result.</p>'
		} else {
			result.output
		})
	}

	// Create schema (in the menu of a catalog) is a popup, see app_schema.js.
	sb.write_string('<dialog class="confirm create-schema"><form method="post" action="/"><input type="hidden" name="tab" value="${html_escape(tab.ref())}"><input type="hidden" name="create_schema" value=""><input type="hidden" name="create_schema_catalog" value="">')
	sb.write_string('<p class="confirm-file"></p><label class="schema-name">Schema name <input spellcheck="false" placeholder="NAME"></label>${docs_link('https://vsql.readthedocs.io/en/latest/create-schema.html', 'CREATE SCHEMA')}<pre class="sql"></pre>')
	sb.write_string('<button type="submit" class="create">Create schema</button><button type="button" class="keep">Cancel</button></form></dialog>')

	// Create index (in the menu of a table) is a popup, see app_index.js.
	sb.write_string('<dialog class="confirm create-index"><form method="post" action="/"><input type="hidden" name="tab" value="${html_escape(tab.ref())}"><input type="hidden" name="create_index" value=""><input type="hidden" name="create_index_catalog" value="">')
	sb.write_string('<p class="confirm-file"></p><label class="index-name">Index name <input spellcheck="false" placeholder="NAME"></label><label class="index-unique"><input type="checkbox"> Unique</label><fieldset class="index-columns"><legend>Columns, in the order they&rsquo;re chosen</legend><ul></ul></fieldset>${docs_link('https://vsql.readthedocs.io/en/latest/create-index.html', 'CREATE INDEX')}<pre class="sql"></pre>')
	sb.write_string('<button type="submit" class="create">Create index</button><button type="button" class="keep">Cancel</button></form></dialog>')

	// Add constraint (in the menu of a table) is a popup, see app_constraint.js.
	// NO ACTION is the default ON DELETE and ON UPDATE.
	actions := ['NO ACTION', 'CASCADE', 'SET NULL', 'SET DEFAULT', 'RESTRICT'].map('<option>${it}</option>').join('')
	sb.write_string('<dialog class="confirm add-constraint"><form method="post" action="/"><input type="hidden" name="tab" value="${html_escape(tab.ref())}"><input type="hidden" name="create_constraint" value=""><input type="hidden" name="create_constraint_catalog" value="">')
	sb.write_string('<p class="confirm-file"></p><label class="constraint-type">Type <select><option>CHECK</option><option>UNIQUE</option><option>FOREIGN KEY</option></select></label>')
	sb.write_string('<label class="constraint-name">Constraint name <input spellcheck="false" placeholder="Optional"></label>')
	sb.write_string('<label class="constraint-check">CHECK <input spellcheck="false" placeholder="A &gt; 0"></label>')
	sb.write_string('<fieldset class="index-columns constraint-columns"><legend>Columns, in the order they&rsquo;re chosen</legend><ul></ul></fieldset>')
	sb.write_string('<label class="constraint-references">REFERENCES <select></select></label>')
	sb.write_string('<fieldset class="index-columns constraint-referenced"><legend>Referenced columns (none for its PRIMARY KEY)</legend><ul></ul></fieldset>')
	sb.write_string('<label class="constraint-on-delete">ON DELETE <select>${actions}</select></label><label class="constraint-on-update">ON UPDATE <select>${actions}</select></label>${docs_link('https://vsql.readthedocs.io/en/latest/alter-table.html#add-constraint', 'ADD CONSTRAINT')}<pre class="sql"></pre>')
	sb.write_string('<button type="submit" class="create">Add constraint</button><button type="button" class="keep">Cancel</button></form></dialog>')

	// The scripts are after the result, so they can find the editable table.
	// The full value of a cell in a result is a popup, see app_result.js.
	if tab.id != no_tab.id && tab.tab_type == query_tab {
		sb.write_string('<dialog class="confirm cell-value"><form method="dialog"><p class="confirm-file"></p><textarea rows="12" spellcheck="false"></textarea>')
		sb.write_string('<button type="button" class="create" hidden>Done</button><button type="button" class="copy">Copy</button><button type="button" class="keep">Close</button></form></dialog>')
	}

	sb.write_string('<script>${reserved_words_js()}${app_highlight_js.to_string()}${app_schema_js.to_string()}${app_index_js.to_string()}${app_constraint_js.to_string()}')
	if tab.id != no_tab.id && tab.tab_type == query_tab {
		sb.write_string(app_js.to_string() + app_result_js.to_string() + app_edit_js.to_string())
	}
	if tab.tab_type == export_tab {
		sb.write_string(app_export_js.to_string())
	}
	if tab.tab_type == import_tab {
		sb.write_string(if a.is_importing(tab.ref()) {
			app_import_progress_js.to_string()
		} else if json2.decode[ImportPayload](tab.payload)!.demo != '' {
			app_demo_js.to_string()
		} else {
			app_import_js.to_string()
		})
	}
	if tab.tab_type == create_table_tab {
		sb.write_string(app_columns_js.to_string() + app_create_table_js.to_string())
	}
	if tab.tab_type == vacuum_tab {
		sb.write_string(app_vacuum_js.to_string())
	}
	if tab.tab_type == alter_table_tab {
		sb.write_string(app_columns_js.to_string() + app_alter_table_js.to_string())
	}
	if tab.tab_type == sequence_tab {
		sb.write_string(app_sequence_js.to_string())
	} else if tab.tab_type == view_tab {
		sb.write_string(app_view_js.to_string())
	}
	if confirm.sql != '' {
		sb.write_string(app_confirm_js.to_string())
	}
	sb.write_string('${app_history_js.to_string()}</script>')

	sb.write_string('</main></body></html>')
	return sb.str()
}

// reserved_words_js sets the key words for app_highlight.js:
//
// - reservedWords are the words that need quotes to be a name (see toName).
// - keywords are all of the key words to color, also the key words that can be
//   a name, such as SCHEMA (see vsql.all_keywords).
//
// The key words with one letter (such as T, a size unit) do not get a color,
// because they are usually a name, such as the name of a table.
fn reserved_words_js() string {
	reserved_words := vsql.reserved_words().map('"${it}"').join(',')

	keywords_js := vsql.all_keywords().filter(it.len > 1).map('"${it}"').join(',')

	return 'const reservedWords = new Set([${reserved_words}]);const keywords = new Set([${keywords_js}]);'
}

// write_history_search writes the search box of the history list. The list
// comes after it. As the user types, the search filters the list (see
// app_history.js).
fn write_history_search(mut sb strings.Builder) {
	sb.write_string('<input type="search" class="history-search" placeholder="Search..." aria-label="Search the history" autocomplete="off" autofocus>')
	sb.write_string('<p class="history-no-match" hidden>No queries match.</p>')
}

// write_history_list writes each query with its result. If open is false, the
// user chooses a query in the popup of a tab (see app_history.js). If open is
// true, a query opens in a new tab.
fn write_history_list(mut sb strings.Builder, entries []History, open bool) {
	if entries.len == 0 {
		return
	}
	sb.write_string('<ol class="history-list">')
	for h in entries {
		outcome := if h.error != '' {
			'<span class="failed">${html_escape(h.error)}</span>'
		} else if h.row_count >= 0 {
			'${h.row_count} ${vsql.pluralize(h.row_count, 'row')}'
		} else {
			html_escape(h.message)
		}
		attrs := if open {
			'type="submit" form="app" name="open" value="${html_escape(h.query_text)}" title="Open in a new tab"'
		} else {
			'type="button"'
		}
		sb.write_string('<li><button ${attrs}><pre class="sql">${html_escape(h.query_text)}</pre><span class="meta">${html_escape(h.ran_at)} &middot; ${outcome}</span></button></li>')
	}
	sb.write_string('</ol>')
}

// system_schemas are the schemas that the app does not change. They have no
// menus to change them, and they start collapsed in the sidebar.
// INFORMATION_SCHEMA and VSQL are in all catalogs, and you cannot change them.
// VSQL_APP has the tabs and history that the app needs.
const system_schemas = ['INFORMATION_SCHEMA', 'VSQL', 'VSQL_APP']

// write_sidebar writes the sidebar: the version, and a heading for each
// catalog. Under each catalog are its tabs (tab is the active tab) and its
// schemas, each with its tables. The schemas and tables are in order of name.
//
// When the user chooses a tab, the page goes to it. When the user chooses a
// table, a new tab queries it. Each tab has a menu to close it. The user can
// change the width of the sidebar, and collapse a heading or schema (see
// app_sidebar.js).
//
// The size of each catalog is next to it. Each catalog has a menu with these
// items:
//
// - Create schema (see app_schema.js).
// - Import into the file (see import_tab.v), or load demo data (see demo.v).
// - Export the file (see export.v).
// - Vacuum the file (see write_vacuum_items).
// - Open its Query History.
//
// Each schema and table that is not in a system schema (see system_schemas)
// has a menu to import, export, vacuum or drop it. The menu of a schema can
// also add a table (see create_table.v), a view (see view.v) or a sequence
// (see sequence.v) to it. The menu of a table can also alter it (see
// alter_table.v) or add an index to it (see app_index.js). These statements
// run in the file of the catalog, so the SQL does not name the catalog.
//
// The columns, indexes and constraints of a table are under it (see
// write_fields). The views of a schema are after its tables, and its
// sequences are after its views (see write_sidebar_sequence).
fn (a &App) write_sidebar(mut sb strings.Builder, mut conn vsql.Connection, all_tabs []Tab, tab Tab) ! {
	// A local build has no version.
	version := if vsql.build_version() == '' { 'v0.0.0' } else { vsql.build_version() }
	sb.write_string('<nav class="sidebar"><div class="brand"><a href="${repo_url}" target="_blank" rel="noopener">vsql</a> <span class="version">${html_escape(version)}</span></div>')
	for catalog_name in a.catalog_names {
		set_catalog(mut conn, catalog_name)!
		mut catalog := conn.catalog()
		mut schemas := map[string][]vsql.Table{}
		// The indexes of each table, by its schema and name.
		mut indexes := map[string][]vsql.Index{}
		// The names of the columns of each table (by its schema and name), each
		// also as you write it in SQL, for Create index (see app_index.js) and
		// Add constraint (see app_constraint.js).
		mut columns := map[string][][]string{}
		// The tables (other than in INFORMATION_SCHEMA and VSQL_APP) as they are
		// used in SQL with their columns, which a FOREIGN KEY can reference (see
		// app_constraint.js).
		mut foreign_tables := []ForeignTable{}
		for schema in catalog.schemas()! {
			for index in catalog.indexes(schema.name)! {
				indexes['${schema.name}.${index.table_name.entity_name}'] << index
			}
			schemas[schema.name] = catalog.schema_tables(schema.name)!
			for table in schemas[schema.name] {
				columns['${schema.name}.${table.name.entity_name}'] = table.column_names().map([
					it,
					vsql.Identifier{
						sub_entity_name: it
					}.str(),
				])
				if schema.name !in ['INFORMATION_SCHEMA', 'VSQL_APP'] {
					foreign_tables << ForeignTable{
						table:   vsql.Identifier{
							...table.name
							catalog_name: ''
						}.str()
						columns: columns['${schema.name}.${table.name.entity_name}']
					}
				}
			}
		}
		constraints := table_constraints(mut conn)!
		sequences := sidebar_sequences(mut conn)!
		views := sidebar_views(mut conn)!
		foreign_tables.sort(a.table < b.table)
		mut schema_names := schemas.keys()
		schema_names.sort()

		sb.write_string('<div class="folder-row catalog-row"><details class="menu"><summary title="More" aria-label="More">&#9776;</summary><div class="menu-items">')
		sb.write_string('<button type="button" class="create-schema" data-catalog="${html_escape(catalog_name)}">Create schema</button>')
		sb.write_string('<button type="submit" form="app" name="import:${html_escape(catalog_name)}" value="[]">Import</button>')
		sb.write_string('<button type="submit" form="app" name="demo:${html_escape(catalog_name)}" value="1">Load demo data</button>')
		sb.write_string('<button type="submit" form="app" name="export:${html_escape(catalog_name)}" value="${html_escape(json2.encode([
			'file',
		]))}">Export</button>')
		catalog_sql := 'CATALOG ' + vsql.Identifier{
			catalog_name: catalog_name
		}.str()
		write_vacuum_items(mut sb, catalog_name, catalog_sql)
		sb.write_string('<button type="submit" form="app" name="history" value="${html_escape(catalog_name)}" class="history-nav" aria-label="Query History of ${html_escape(catalog_name)}">Query History</button><a class="menu-link" href="https://vsql.readthedocs.io/en/latest/app.html" target="_blank" rel="noopener">Help</a></div></details>')
		// The size of the file is next to its name.
		sb.write_string('<span class="file-size" title="The size of the file">${html_escape(a.file_size(mut conn, catalog_name))}</span>')
		sb.write_string('<details class="section" data-folder="catalog:${html_escape(catalog_name)}" data-tables="${html_escape(json2.encode(foreign_tables))}" open><summary><span class="icon" aria-hidden="true">&#128452;&#65039;</span>${a.file_dot(catalog_name)}${html_escape(catalog_name)}</summary>')
		catalog_tabs := all_tabs.filter(it.catalog == catalog_name)
		sb.write_string('<details class="folder" data-folder="tabs:${html_escape(catalog_name)}" open><summary><span class="icon" aria-hidden="true">&#128450;&#65039;</span>Tabs <span class="count">${catalog_tabs.len}</span>')
		sb.write_string('<button type="submit" form="app" name="new" value="${html_escape(catalog_name)}" class="new-tab" title="New tab" aria-label="New tab in ${html_escape(catalog_name)}">+</button></summary><ul>')
		for t in catalog_tabs {
			active := if t.ref() == tab.ref() { ' class="active"' } else { '' }
			sb.write_string('<li${active}><button type="submit" form="app" name="goto" value="${html_escape(t.ref())}">${a.file_dot(catalog_name)}${html_escape(t.title)}${a.import_mark(t)}${a.transaction_mark(t)}</button>')
			// The x closes the tab, and so does Close on its menu (see
			// app_sidebar.js).
			sb.write_string('<button type="submit" form="app" name="close" value="${html_escape(t.ref())}" class="close-tab" title="Close" aria-label="Close ${html_escape(t.title)}">&times;</button>')
			sb.write_string('<details class="menu"><summary title="More" aria-label="More">&#9776;</summary><div class="menu-items">')
			sb.write_string('<button type="submit" form="app" name="close" value="${html_escape(t.ref())}">Close</button></div></details></li>')
		}
		sb.write_string('</ul></details>')
		for schema_name in schema_names {
			mut tables := schemas[schema_name].clone()
			tables.sort(a.name.entity_name < b.name.entity_name)
			schema_sequences := sequences[schema_name] or { []SidebarSequence{} }
			schema_views := views[schema_name] or { []SidebarView{} }
			// The menu of a schema (see app_sidebar.js) is next to it, so that
			// the menu shows when the schema is collapsed.
			schema_sql := vsql.Identifier{
				schema_name: schema_name
			}.str()
			sb.write_string('<div class="folder-row schema-row">')
			is_system := schema_name in system_schemas
			if !is_system {
				// A schema with tables, views or sequences is dropped with them.
				drop_behavior := if tables.len + schema_views.len + schema_sequences.len == 0 {
					'RESTRICT'
				} else {
					'CASCADE'
				}
				sb.write_string('<details class="menu"><summary title="More" aria-label="More">&#9776;</summary><div class="menu-items">')
				sb.write_string('<button type="submit" form="app" name="add_table:${html_escape(catalog_name)}" value="${html_escape(schema_sql)}">Add table</button>')
				sb.write_string('<button type="submit" form="app" name="add_sequence:${html_escape(catalog_name)}" value="${html_escape(schema_sql)}">Add sequence</button>')
				sb.write_string('<button type="submit" form="app" name="add_view:${html_escape(catalog_name)}" value="${html_escape(schema_sql)}">Add view</button>')
				sb.write_string('<button type="submit" form="app" name="import:${html_escape(catalog_name)}" value="${html_escape(json2.encode([
					schema_name,
				]))}">Import</button>')
				sb.write_string('<button type="submit" form="app" name="export:${html_escape(catalog_name)}" value="${html_escape(json2.encode([
					'schema',
					schema_name,
				]))}">Export</button>')
				write_vacuum_items(mut sb, catalog_name, 'SCHEMA ${schema_sql}')
				sb.write_string('<button type="submit" form="app" name="drop:${html_escape(catalog_name)}" value="DROP SCHEMA ${html_escape(schema_sql)} ${drop_behavior}" class="danger">Drop schema</button></div></details>')
			}
			// Only PUBLIC starts open. The other schemas start collapsed (see
			// app_sidebar.js), and users seldom look at a system schema.
			folder_state := if schema_name == 'PUBLIC' { ' open' } else { ' data-default-closed' }
			sb.write_string('<details class="folder" data-folder="schema:${html_escape(catalog_name)}.${html_escape(schema_name)}"${folder_state}><summary><span class="icon" aria-hidden="true">&#128193;</span>${html_escape(schema_name)} <span class="count">${tables.len + schema_views.len + schema_sequences.len}</span></summary><ul>')
			if tables.len + schema_views.len == 0 {
				sb.write_string('<li class="empty">There are no tables.</li>')
			}
			for t in tables {
				// The tab of the table runs in this catalog, so the query does
				// not name the catalog.
				table := vsql.Identifier{
					...t.name
					catalog_name: ''
				}
				sb.write_string('<li class="table">')
				a.write_fields(mut sb, catalog_name, t, indexes['${schema_name}.${table.entity_name}'],
					constraints['${schema_name}.${table.entity_name}'], is_system)
				// The menu of a table (see app_sidebar.js). Select queries it
				// in a new tab.
				sb.write_string('<details class="menu"><summary title="More" aria-label="More">&#8943;</summary><div class="menu-items">')
				sb.write_string('<button type="submit" form="app" name="query:${html_escape(catalog_name)}" value="${html_escape(table.str())}" title="SELECT * FROM ${html_escape(table.str())}">Select</button>')
				if !is_system {
					sb.write_string('<button type="submit" form="app" name="alter:${html_escape(catalog_name)}" value="${html_escape(json2.encode([
						schema_name,
						table.entity_name,
					]))}">Alter table</button>')
					sb.write_string('<button type="button" class="create-index" data-catalog="${html_escape(catalog_name)}" data-table="${html_escape(table.str())}" data-table-name="${html_escape(table.entity_name)}" data-columns="${html_escape(json2.encode(columns['${schema_name}.${table.entity_name}']))}">Create index</button>')
					sb.write_string('<button type="button" class="add-constraint" data-catalog="${html_escape(catalog_name)}" data-table="${html_escape(table.str())}" data-columns="${html_escape(json2.encode(columns['${schema_name}.${table.entity_name}']))}">Add constraint</button>')
					sb.write_string('<button type="submit" form="app" name="import:${html_escape(catalog_name)}" value="${html_escape(json2.encode([
						schema_name,
						table.entity_name,
					]))}">Import</button>')
					sb.write_string('<button type="submit" form="app" name="export:${html_escape(catalog_name)}" value="${html_escape(json2.encode([
						'table',
						schema_name,
						table.entity_name,
					]))}">Export</button>')
					write_vacuum_items(mut sb, catalog_name, 'TABLE ${table.str()}')
					sb.write_string('<button type="submit" form="app" name="drop:${html_escape(catalog_name)}" value="DROP TABLE ${html_escape(table.str())}" class="danger">Drop table</button>')
				}
				sb.write_string('</div></details></li>')
			}
			for view in schema_views {
				write_sidebar_view(mut sb, catalog_name, view)
			}
			for sequence in schema_sequences {
				write_sidebar_sequence(mut sb, catalog_name, sequence, is_system)
			}
			sb.write_string('</ul></details></div>')
		}
		sb.write_string('</details></div>')
	}
	set_catalog(mut conn, a.catalog_names[0])!

	// The script sets the width, and collapses the headings and schemas,
	// before the page shows.
	sb.write_string('</nav><div class="resizer" title="Drag to resize"></div><script>${app_sidebar_js.to_string()}</script>')
}

// write_vacuum_items writes the Vacuum and "Vacuum analyze" items of the menu
// of a file, schema or table. object is the object of VACUUM ON (such as
// "TABLE FOO.BAR"). The two items open a new VACUUM tab for object (see
// new_vacuum_payload). "Vacuum analyze" also chooses ANALYZE.
fn write_vacuum_items(mut sb strings.Builder, catalog string, object string) {
	sb.write_string('<button type="submit" form="app" name="vacuum:${html_escape(catalog)}" value="${html_escape(object)}" title="VACUUM ON ${html_escape(object)}">Vacuum</button>')
	sb.write_string('<button type="submit" form="app" name="analyze:${html_escape(catalog)}" value="${html_escape(object)}" title="VACUUM ANALYZE ON ${html_escape(object)}">Vacuum analyze</button>')
}

// file_size is the size of the file of a catalog, such as "24.1 MB" (see
// FORMAT_SIZE), or empty if the app cannot get it.
fn (a &App) file_size(mut conn vsql.Connection, catalog string) string {
	path := a.db_files[a.catalog_names.index(catalog)] or { return '' }
	bytes := os.file_size(path)
	for row in conn.query('VALUES FORMAT_SIZE(${bytes})') or { return '' } {
		return row.get_string('COL1') or { '' }
	}

	return ''
}

// ForeignTable is a table that a FOREIGN KEY can reference, for Add constraint
// (see app_constraint.js). table is the name as you write it in SQL. Each item
// of columns is the name of a column, and that name as you write it in SQL.
struct ForeignTable {
	table   string
	columns [][]string
}

// write_fields writes the columns of a table under it, and then its indexes
// and constraints. The table is a folder that starts collapsed (see
// app_sidebar.js). A click on the table opens or closes it. Each column has an
// emoji for its type (see type_emoji), and a key if it is in the PRIMARY KEY.
// The name of a NOT NULL column has a line under it.
fn (a &App) write_fields(mut sb strings.Builder, catalog_name string, table vsql.Table, indexes []vsql.Index, constraints []TableConstraint, is_system bool) {
	folder := 'table:${catalog_name}.${table.name.schema_name}.${table.name.entity_name}'
	sb.write_string('<details class="fields" data-folder="${html_escape(folder)}" data-default-closed><summary><span class="icon" aria-hidden="true">&#128196;</span>${html_escape(table.name.entity_name)}</summary><ul class="table-columns">')
	for column in table.columns {
		name := column.name.sub_entity_name
		// The name of a NOT NULL column also has a line under it.
		mut typ := column.typ.str()
		mut classes := 'column'
		if column.not_null {
			typ += ' NOT NULL'
			classes += ' not-null'
		}
		key := if name in table.primary_key {
			' <span class="key" title="PRIMARY KEY">&#128273;</span>'
		} else {
			''
		}
		sb.write_string('<li class="${classes}"><span class="field-name" title="${html_escape(name)} ${html_escape(typ)}"><span class="icon" aria-hidden="true">${type_emoji(column.typ)}</span><span class="name">${html_escape(name)}</span> <span class="type">${html_escape(typ)}</span>${key}</span></li>')
	}
	sb.write_string('</ul>')
	// The index of a UNIQUE or FOREIGN KEY constraint has the same name as the
	// constraint, so the sidebar shows it only as a constraint.
	constraint_names := constraints.map(it.name)
	a.write_indexes(mut sb, catalog_name, indexes.filter(it.name.entity_name !in constraint_names),
		is_system)
	write_constraints(mut sb, catalog_name, table, constraints, is_system)
	sb.write_string('</details>')
}

// A TableConstraint is a constraint of a table, from INFORMATION_SCHEMA.
struct TableConstraint {
	name string
	// kind is the CONSTRAINT_TYPE, such as PRIMARY KEY.
	kind    string
	columns []string
	// check is the condition of a CHECK.
	check string
	// references is the table that a FOREIGN KEY references.
	references string
	// referenced is true for a PRIMARY KEY or UNIQUE that a FOREIGN KEY
	// references. You can drop such a constraint only with CASCADE.
	referenced bool
}

// table_constraints are the constraints of all of the tables in the current
// catalog, by schema and table name, in the order of
// INFORMATION_SCHEMA.TABLE_CONSTRAINTS.
fn table_constraints(mut conn vsql.Connection) !map[string][]TableConstraint {
	mut columns := map[string][]string{}
	for row in conn.query('SELECT constraint_schema, constraint_name, column_name FROM information_schema.key_column_usage ORDER BY constraint_schema, constraint_name, ordinal_position')! {
		columns['${row.get_string('CONSTRAINT_SCHEMA')!}.${row.get_string('CONSTRAINT_NAME')!}'] << row.get_string('COLUMN_NAME')!
	}
	mut checks := map[string]string{}
	for row in conn.query('SELECT constraint_schema, constraint_name, check_clause FROM information_schema.check_constraints')! {
		checks['${row.get_string('CONSTRAINT_SCHEMA')!}.${row.get_string('CONSTRAINT_NAME')!}'] = row.get_string('CHECK_CLAUSE')!
	}
	// The referenced table of a FOREIGN KEY is the table of the constraint that
	// it references.
	mut references := map[string]string{}
	mut referenced := map[string]bool{}
	for row in conn.query('SELECT r.constraint_schema, r.constraint_name, r.unique_constraint_schema, r.unique_constraint_name, t.table_schema, t.table_name FROM information_schema.referential_constraints r JOIN information_schema.table_constraints t ON t.constraint_schema = r.unique_constraint_schema AND t.constraint_name = r.unique_constraint_name')! {
		referenced['${row.get_string('UNIQUE_CONSTRAINT_SCHEMA')!}.${row.get_string('UNIQUE_CONSTRAINT_NAME')!}'] = true
		references['${row.get_string('CONSTRAINT_SCHEMA')!}.${row.get_string('CONSTRAINT_NAME')!}'] = vsql.Identifier{
			schema_name: row.get_string('TABLE_SCHEMA')!
			entity_name: row.get_string('TABLE_NAME')!
		}.str()
	}

	mut constraints := map[string][]TableConstraint{}
	for row in conn.query('SELECT table_schema, table_name, constraint_schema, constraint_name, constraint_type FROM information_schema.table_constraints')! {
		key := '${row.get_string('CONSTRAINT_SCHEMA')!}.${row.get_string('CONSTRAINT_NAME')!}'
		constraints['${row.get_string('TABLE_SCHEMA')!}.${row.get_string('TABLE_NAME')!}'] << TableConstraint{
			name:       row.get_string('CONSTRAINT_NAME')!
			kind:       row.get_string('CONSTRAINT_TYPE')!
			columns:    columns[key]
			check:      checks[key]
			references: references[key]
			referenced: referenced[key]
		}
	}

	return constraints
}

// write_constraints writes the constraints of a table, after its indexes (see
// write_fields). A NOT NULL constraint is a CHECK, but the list does not show
// it, because its column shows it. Each constraint has a menu to drop it (see
// app_sidebar.js), if it is not in a system schema. If a FOREIGN KEY
// references the constraint, the menu drops it with CASCADE, which also drops
// the FOREIGN KEY.
fn write_constraints(mut sb strings.Builder, catalog_name string, table vsql.Table, constraints []TableConstraint, is_system bool) {
	shown := constraints.filter(!is_not_null_constraint(table, it))
	if shown.len == 0 {
		return
	}

	// If all of the columns of a constraint are NOT NULL, the constraint cannot
	// have a NULL. Thus, its name has a line under it, the same as the names of
	// its columns. A CHECK does not have columns.
	mut not_null_columns := []string{}
	for column in table.columns {
		if column.not_null {
			not_null_columns << column.name.sub_entity_name
		}
	}
	sb.write_string('<ul class="constraints">')
	for c in shown {
		classes := if c.columns.len > 0 && c.columns.all(it in not_null_columns) {
			'constraint not-null'
		} else {
			'constraint'
		}
		icon, detail := match c.kind {
			'PRIMARY KEY' { // key
				'&#128273;', '(${html_escape(c.columns.join(', '))})'
			}
			'UNIQUE' { // snowflake
				'&#10052;&#65039;', '(${html_escape(c.columns.join(', '))})'
			}
			'FOREIGN KEY' {
				// link
				'&#128279;', '(${html_escape(c.columns.join(', '))}) &rarr; ${html_escape(c.references)}'
			}
			else { // check mark
				'&#9989;', '(${html_escape(c.check)})'
			}
		}
		sb.write_string('<li class="${classes}"><span class="field-name" title="${html_escape(c.kind)} ${html_escape(c.name)}"><span class="icon" aria-hidden="true">${icon}</span><span class="name">${html_escape(c.name)}</span> <span class="type">${detail}</span></span>')
		if !is_system {
			// The ALTER TABLE runs in the file of the catalog, so it does not
			// name the catalog.
			table_sql := vsql.Identifier{
				schema_name: table.name.schema_name
				entity_name: table.name.entity_name
			}.str()
			name_sql := vsql.Identifier{
				entity_name: c.name
			}.str()
			behavior := if c.referenced { ' CASCADE' } else { '' }
			sb.write_string('<details class="menu"><summary title="More" aria-label="More">&#8943;</summary><div class="menu-items">')
			sb.write_string('<button type="submit" form="app" name="drop:${html_escape(catalog_name)}" value="ALTER TABLE ${html_escape(table_sql)} DROP CONSTRAINT ${html_escape(name_sql)}${behavior}" class="danger">Drop constraint</button></div></details>')
		}
		sb.write_string('</li>')
	}
	sb.write_string('</ul>')
}

// is_not_null_constraint is true for the CHECK of a NOT NULL on a column of
// table. Its condition is the name of the column and then IS NOT NULL.
fn is_not_null_constraint(table vsql.Table, c TableConstraint) bool {
	if c.kind != 'CHECK' || !c.check.ends_with(' IS NOT NULL') {
		return false
	}
	column := c.check.all_before_last(' IS NOT NULL')
	return table.columns.any(column == it.name.sub_entity_name
		|| column == '"${it.name.sub_entity_name.replace('"', '""')}"')
}

// type_emoji is the emoji of a column of type t in the sidebar. It is a square
// with one color for all of the types in a group:
//
// - Blue for numbers.
// - Green for character strings.
// - Orange for dates and times.
// - Purple for BOOLEAN.
// - Brown for binary strings.
// - Yellow for intervals.
//
// These colors are kept for the other groups:
//
// - Red for collections (ROW, ARRAY and MULTISET).
// - Black for user-defined types.
// - White for JSON and XML.
fn type_emoji(t vsql.Type) string {
	return match t.typ {
		.is_smallint, .is_integer, .is_bigint, .is_decimal, .is_numeric, .is_real,
		.is_double_precision, .is_decfloat {
			'&#128998;' // blue
		}
		.is_character, .is_varchar, .is_clob {
			'&#129001;' // green
		}
		.is_date, .is_time_without_time_zone, .is_time_with_time_zone,
		.is_timestamp_without_time_zone, .is_timestamp_with_time_zone {
			'&#128999;' // orange
		}
		.is_boolean {
			'&#129002;' // purple
		}
		.is_binary, .is_varbinary, .is_blob {
			'&#129003;' // brown
		}
		.is_interval_year_month, .is_interval_day_time {
			'&#129000;' // yellow
		}
		.is_json {
			'&#11036;' // white
		}
	}
}

// write_indexes writes the indexes of a table, with their columns, after the
// columns of the table (see write_fields). A UNIQUE index has a snowflake, and
// the other indexes have a card index. Each index has a menu to drop it (see
// app_sidebar.js), if it is not in a system schema.
fn (a &App) write_indexes(mut sb strings.Builder, catalog_name string, indexes []vsql.Index, is_system bool) {
	if indexes.len == 0 {
		return
	}

	sb.write_string('<ul class="indexes">')
	for index in indexes {
		// The DROP INDEX runs in the file of the catalog, so it does not name
		// the catalog.
		name := vsql.Identifier{
			schema_name: index.name.schema_name
			entity_name: index.name.entity_name
		}.str()
		columns := index.columns.map(if it.desc { '${it.name} DESC' } else { it.name }).join(', ')
		icon := if index.unique { '&#10052;&#65039;' } else { '&#128199;' }
		sb.write_string('<li class="index"><span class="index-name" title="${html_escape(index.str())}"><span class="icon" aria-hidden="true">${icon}</span><span class="name">${html_escape(index.name.entity_name)}</span> <span class="columns">(${html_escape(columns)})</span></span>')
		if !is_system {
			sb.write_string('<details class="menu"><summary title="More" aria-label="More">&#8943;</summary><div class="menu-items">')
			sb.write_string('<button type="submit" form="app" name="drop:${html_escape(catalog_name)}" value="DROP INDEX ${html_escape(name)}" class="danger">Drop index</button></div></details>')
		}
		sb.write_string('</li>')
	}
	sb.write_string('</ul>')
}

// write_tabs starts the form, with the tabs of all of the files (tab is the
// active tab). The caller must close the form (</form>).
fn (a &App) write_tabs(mut sb strings.Builder, all_tabs []Tab, tab Tab) {
	sb.write_string('<form method="post" action="/" id="app"><input type="hidden" name="tab" value="${html_escape(tab.ref())}"><div class="tabs">')
	for t in all_tabs {
		active := if t.ref() == tab.ref() { ' active' } else { '' }
		// If there is more than one file, the tooltip of the tab is the name of
		// its file.
		file := if a.catalog_names.len > 1 { ' title="${html_escape(t.catalog)}"' } else { '' }
		sb.write_string('<span class="tab${active}"><button type="submit" name="goto" value="${html_escape(t.ref())}"${file}>${a.file_dot(t.catalog)}${html_escape(t.title)}${a.import_mark(t)}${a.transaction_mark(t)}</button>')
		sb.write_string('<button type="submit" name="close" value="${html_escape(t.ref())}" class="close" title="Close">&times;</button></span>')
	}
	sb.write_string('<button type="submit" name="new" value="" class="new" title="New tab">+</button></div>')
}

// file_dots is the number of colors for file_dot, see .dot-0 onwards in
// app.css.
const file_dots = 8

// file_dot is the colored dot of a file, which is next to its name in the
// sidebar and in front of each of its tabs. Each file has its own color, until
// there are more files than colors.
fn (a &App) file_dot(catalog string) string {
	return '<span class="dot dot-${a.catalog_names.index(catalog) % file_dots}" aria-hidden="true"></span>'
}

// repo_url is the address of the "vsql" link in the sidebar.
const repo_url = 'https://github.com/elliotchance/vsql'

const app_css = $embed_file('app.css')
const app_js = $embed_file('app.js')
const app_result_js = $embed_file('app_result.js')
const app_edit_js = $embed_file('app_edit.js')
const app_sidebar_js = $embed_file('app_sidebar.js')
const app_confirm_js = $embed_file('app_confirm.js')
const app_schema_js = $embed_file('app_schema.js')
const app_index_js = $embed_file('app_index.js')
const app_constraint_js = $embed_file('app_constraint.js')
const app_import_js = $embed_file('app_import.js')
const app_import_progress_js = $embed_file('app_import_progress.js')
const app_demo_js = $embed_file('app_demo.js')

// import_formats are the file extensions that you can import.
const import_formats = '.sql,.csv,.tsv,.json'
const app_columns_js = $embed_file('app_columns.js')
const app_create_table_js = $embed_file('app_create_table.js')
const app_vacuum_js = $embed_file('app_vacuum.js')
const app_view_js = $embed_file('app_view.js')
const app_highlight_js = $embed_file('app_highlight.js')
const app_history_js = $embed_file('app_history.js')
const app_alter_table_js = $embed_file('app_alter_table.js')
const app_sequence_js = $embed_file('app_sequence.js')
const app_export_js = $embed_file('app_export.js')

const show_tables_sql = 'SELECT * FROM INFORMATION_SCHEMA.TABLES'

// tab_title is the start of the SQL in a tab, on one line.
fn tab_title(query_text string) string {
	line := query_text.replace_each(['\r\n', ' ', '\n', ' ', '\r', ' ']).fields().join(' ')
	if line == '' {
		return 'New tab'
	}

	return if line.runes().len > 30 { line.runes()[..30].string() + '...' } else { line }
}

// set_catalog makes a catalog current, such as to read its tables.
fn set_catalog(mut conn vsql.Connection, name string) ! {
	conn.query("SET CATALOG '${name.replace("'", "''")}'")!
}

fn html_escape(s string) string {
	return s.replace_each(['&', '&amp;', '<', '&lt;', '>', '&gt;', '"', '&quot;', "'", '&#39;'])
}

// import_mark is next to the title of a tab while it imports a file.
fn (a &App) import_mark(t Tab) string {
	return if a.is_importing(t.ref()) { ' &hellip;' } else { '' }
}
