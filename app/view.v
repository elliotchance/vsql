// The VIEW tab of "vsql app", and the views in the sidebar.
module app

import json2
import strings
import vsql

// ViewPayload is the PAYLOAD (JSON) of a VIEW tab, which creates a view, or
// changes one. The CREATE VIEW is built from it by app_view.js, so the server
// does not need to read it.
struct ViewPayload {
	// schema and name are as they are entered: a name in double quotes keeps
	// its case, otherwise it is upper case (see toName in app_highlight.js).
	schema string
	name   string
	// columns are the names of the columns, separated by commas, or empty to
	// use the names from the query.
	columns string
	query   string
	// check_option is "CASCADED" or "LOCAL" for WITH CHECK OPTION, or empty.
	check_option string
	// original is the view being changed, as it is used in SQL (such as
	// FOO.BAR), which is dropped first. It is empty for a new view.
	original string
}

// SidebarView is a view in the sidebar, with the columns of its result.
struct SidebarView {
	name    vsql.Identifier
	columns []vsql.Column
}

// new_view_payload is the PAYLOAD of a new VIEW tab for a schema (as it is
// used in SQL, such as FOO). The tab runs in the file of the schema, so the
// file is not in the SQL.
fn new_view_payload(schema string) string {
	return json2.encode(ViewPayload{
		schema: schema
		query:  'SELECT * FROM '
	})
}

// edit_view_payload is the payload of a VIEW tab to change a view. Its query
// and CHECK OPTION are from INFORMATION_SCHEMA.VIEWS. The names of its columns
// are only kept when the query would give it other names (it was created with
// a list of columns).
fn (a &App) edit_view_payload(mut conn vsql.Connection, catalog string, schema string, name string) !string {
	set_catalog(mut conn, catalog)!
	defer {
		set_catalog(mut conn, a.catalog_names[0]) or {}
	}

	mut stmt := conn.prepare('SELECT view_definition, check_option FROM information_schema.views WHERE table_schema = ? AND table_name = ? AND view_definition IS NOT NULL')!
	rows := stmt.query({
		'?1': vsql.new_varchar_value(schema)
		'?2': vsql.new_varchar_value(name)
	})!
	mut query := ''
	mut check_option := ''
	mut found := false
	for row in rows {
		query = row.get_string('VIEW_DEFINITION')!
		option := row.get_string('CHECK_OPTION')!
		check_option = if option == 'NONE' { '' } else { option }
		found = true
	}
	if !found {
		return error('no such view: ${schema}.${name}')
	}

	view := vsql.Identifier{
		schema_name: schema
		entity_name: name
	}
	view_columns := result_columns(mut conn, 'SELECT * FROM ${view}')!.map(it.name.sub_entity_name)
	query_columns := result_columns(mut conn, 'SELECT * FROM (${query}) AS q') or { []vsql.Column{} }.map(it.name.sub_entity_name)
	columns := if view_columns == query_columns {
		''
	} else {
		view_columns.map(vsql.Identifier{ sub_entity_name: it }.str()).join(', ')
	}

	return json2.encode(ViewPayload{
		schema:       sql_name(schema)
		name:         sql_name(name)
		columns:      columns
		query:        query
		check_option: check_option
		original:     view.str()
	})
}

// sql_name is a name as it is entered on a VIEW tab. That is the same as it is
// used in SQL, so a name that is not upper case keeps its case.
fn sql_name(name string) string {
	return vsql.Identifier{
		sub_entity_name: name
	}.str()
}

// entered_name is the name of a name as it is entered on a VIEW tab (see
// sql_name). A name in double quotes keeps its case. Other names are upper
// case.
fn entered_name(name string) string {
	trimmed := name.trim_space()
	if trimmed.len >= 2 && trimmed.starts_with('"') && trimmed.ends_with('"') {
		return trimmed[1..trimmed.len - 1].replace('""', '"')
	}
	return trimmed.to_upper()
}

// result_columns are the columns of the result of a query, without reading its
// rows.
fn result_columns(mut conn vsql.Connection, query string) ![]vsql.Column {
	return conn.query('${query} WHERE FALSE')!.columns
}

// sidebar_views are the views of each schema of the current catalog (made by
// CREATE VIEW, not the tables of INFORMATION_SCHEMA), sorted by name. A view
// that cannot be read has no columns.
fn sidebar_views(mut conn vsql.Connection) !map[string][]SidebarView {
	mut views := map[string][]SidebarView{}
	for row in conn.query('SELECT table_schema, table_name FROM information_schema.views WHERE view_definition IS NOT NULL ORDER BY table_schema, table_name')! {
		name := vsql.Identifier{
			schema_name: row.get_string('TABLE_SCHEMA')!
			entity_name: row.get_string('TABLE_NAME')!
		}
		views[name.schema_name] << SidebarView{
			name:    name
			columns: result_columns(mut conn, 'SELECT * FROM ${name}') or { []vsql.Column{} }
		}
	}

	return views
}

// write_sidebar_view is a view in the sidebar, after the tables of its schema.
// Its columns are under it, like a table, and its menu can query, change,
// export or drop it.
fn write_sidebar_view(mut sb strings.Builder, catalog_name string, view SidebarView) {
	folder := 'view:${catalog_name}.${view.name.schema_name}.${view.name.entity_name}'
	sb.write_string('<li class="view"><details class="fields" data-folder="${html_escape(folder)}" data-default-closed><summary><span class="icon" aria-hidden="true">&#128065;&#65039;</span>${html_escape(view.name.entity_name)}</summary><ul class="table-columns">')
	for column in view.columns {
		name := column.name.sub_entity_name
		typ := column.typ.str()
		sb.write_string('<li class="column"><span class="field-name" title="${html_escape(name)} ${html_escape(typ)}"><span class="icon" aria-hidden="true">${type_emoji(column.typ)}</span><span class="name">${html_escape(name)}</span> <span class="type">${html_escape(typ)}</span></span></li>')
	}
	sb.write_string('</ul></details>')

	sb.write_string('<details class="menu"><summary title="More" aria-label="More">&#8943;</summary><div class="menu-items">')
	sb.write_string('<button type="submit" form="app" name="query:${html_escape(catalog_name)}" value="${html_escape(view.name.str())}" title="SELECT * FROM ${html_escape(view.name.str())}">Select</button>')
	sb.write_string('<button type="submit" form="app" name="edit_view:${html_escape(catalog_name)}" value="${html_escape(json2.encode([
		view.name.schema_name,
		view.name.entity_name,
	]))}">Edit view</button>')
	sb.write_string('<button type="submit" form="app" name="export:${html_escape(catalog_name)}" value="${html_escape(json2.encode([
		'table',
		view.name.schema_name,
		view.name.entity_name,
	]))}">Export</button>')
	sb.write_string('<button type="submit" form="app" name="drop:${html_escape(catalog_name)}" value="DROP VIEW ${html_escape(view.name.str())}" class="danger">Drop view</button>')
	sb.write_string('</div></details></li>')
}

// check_options are the choices of CHECK OPTION on a VIEW tab, with the label
// of each. CASCADED is the default of WITH CHECK OPTION, so it is not written.
const check_options = {
	'':         'None'
	'CASCADED': 'CASCADED'
	'LOCAL':    'LOCAL'
}

// check_option_titles explain each choice of CHECK OPTION (as a tooltip, and
// under it for the one chosen). The help icon next to it links to
// check_option_docs.
const check_option_titles = {
	'':         'Rows can be inserted or updated through the view even when the view would not show them.'
	'CASCADED': 'Rows inserted or updated through the view must match its WHERE, and the WHERE of every view it is based on.'
	'LOCAL':    'Rows inserted or updated through the view must match its WHERE, and the WHERE of the views it is based on that have a CHECK OPTION of their own.'
}

const check_option_docs = 'https://vsql.readthedocs.io/en/latest/create-view.html#with-check-option'

// write_view is a VIEW tab, after the tabs. The schema, view name, columns,
// query and CHECK OPTION are from the payload, and the SQL is built from them
// by app_view.js. Changing a view drops it and creates it again, in one
// transaction. Create view (or Save view) runs the SQL, closes the tab and
// queries the view (view_name) in a new tab. Run runs only the query, in a
// new tab, and keeps this one.
//
// Cancel closes the tab when the user confirms it. The form is closed.
fn write_view(mut sb strings.Builder, tab Tab, result TabResult) ! {
	payload := json2.decode[ViewPayload](tab.payload)!
	sb.write_string('<div class="create-table create-view" data-payload="${html_escape(tab.payload)}">')
	sb.write_string('<input type="hidden" name="payload" value="${html_escape(tab.payload)}"><input type="hidden" name="view_sql" value=""><input type="hidden" name="view_name" value="">')
	sb.write_string('<pre class="sql create-sql"></pre>')
	if result.error != '' {
		sb.write_string('<p class="error">${html_escape(result.error)}</p>')
	}
	sb.write_string('<label class="table-schema">Schema <input spellcheck="false" placeholder="SCHEMA"></label>')
	sb.write_string('<label class="table-name">View name <input spellcheck="false" placeholder="NAME" autofocus></label>')
	sb.write_string('<label class="view-columns">Columns <input spellcheck="false" placeholder="Optional, such as A, B"></label>')
	sb.write_string('<label class="view-query">Query</label><div class="editor"><pre aria-hidden="true"></pre><textarea rows="8" spellcheck="false" aria-label="Query" placeholder="SELECT * FROM ..."></textarea></div>')
	sb.write_string('<label class="view-check">CHECK OPTION <a class="help" href="${check_option_docs}" target="_blank" rel="noopener" title="WITH CHECK OPTION in the vsql docs" aria-label="WITH CHECK OPTION in the vsql docs">&#9432;</a><select>')
	for value, label in check_options {
		sb.write_string('<option value="${value}" title="${html_escape(check_option_titles[value])}">${label}</option>')
	}
	sb.write_string('</select></label><p class="check-hint"></p>')
	action := if payload.original == '' { 'Create view' } else { 'Save view' }
	sb.write_string('<div class="create-actions"><button type="submit" name="save_view" value="1" class="create">${action}</button>')
	sb.write_string('<button type="submit" name="run_view" value="1" class="run-view" title="Run the query in a new tab, without creating the view">Run</button>')
	sb.write_string('<button type="button" class="cancel-create">Cancel</button></div></div></form>')
	what := if payload.original == '' { 'this view' } else { 'the changes' }
	sb.write_string('<dialog class="confirm discard"><p>Discard ${what}?</p><div class="create-actions">')
	sb.write_string('<button type="submit" form="app" name="close" value="${html_escape(tab.ref())}" class="delete">Discard</button>')
	sb.write_string('<button type="button" class="keep">Keep editing</button></div></dialog>')
}
