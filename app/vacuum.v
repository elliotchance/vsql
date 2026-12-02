// The VACUUM tab of "vsql app", see docs/app.rst.
module app

import json2
import strings
import vsql

// VacuumPayload is the PAYLOAD (JSON) of a VACUUM tab. app_vacuum.js changes
// it. Its fields are:
//
// - on is the type of object of VACUUM ON: CATALOG (the file of the tab),
//   SCHEMA (schema) or TABLE (table, as you write it in SQL, such as FOO.BAR).
// - mode is COMPACT, FULL or FREE PAGES.
// - timeout is the seconds of TIMEOUT, or empty for no TIMEOUT.
// - indexes and large_objects are only for a TABLE.
struct VacuumPayload {
	on            string = 'CATALOG'
	schema        string
	table         string
	analyze       bool
	mode          string = 'COMPACT'
	timeout       string
	indexes       bool = true
	large_objects bool = true
}

// VacuumSchema is a schema that a VACUUM tab can choose, and its tables. The
// names are as you write them in SQL.
struct VacuumSchema {
	name   string
	tables []string
}

// new_vacuum_payload is the PAYLOAD of a new VACUUM tab from the menu of a
// file, schema or table. object is the object of VACUUM ON (such as
// "TABLE FOO.BAR"), and the tab starts with it. analyze is true for
// "Vacuum analyze", which chooses ANALYZE.
fn new_vacuum_payload(object string, analyze bool) string {
	kind := object.all_before(' ')
	name := object.all_after(' ')
	return json2.encode(VacuumPayload{
		on:      kind
		schema:  if kind == 'SCHEMA' { name } else { '' }
		table:   if kind == 'TABLE' { name } else { '' }
		analyze: analyze
	})
}

// vacuum_schemas are the schemas of a file that a VACUUM tab can choose, and
// their tables, in order of name. It does not have the system schemas (the
// same as the menus of the sidebar).
fn (a &App) vacuum_schemas(mut conn vsql.Connection, catalog_name string) ![]VacuumSchema {
	set_catalog(mut conn, catalog_name)!
	defer {
		set_catalog(mut conn, a.catalog_names[0]) or {}
	}
	mut catalog := conn.catalog()
	mut names := catalog.schemas()!.filter(!it.is_virtual && it.name !in system_schemas).map(it.name)
	names.sort()
	mut schemas := []VacuumSchema{}
	for name in names {
		mut tables := catalog.schema_tables(name)!.filter(!it.is_virtual).map(it.name.entity_name)
		tables.sort()
		schemas << VacuumSchema{
			name:   vsql.Identifier{
				schema_name: name
			}.str()
			tables: tables.map(vsql.Identifier{
				schema_name: name
				entity_name: it
			}.str())
		}
	}

	return schemas
}

// write_vacuum writes a VACUUM tab, after the tabs. The VACUUM can be ON the
// file, one of its schemas or one of its tables (see vacuum_schemas). The
// menu that opened the tab chose only the first options. app_vacuum.js makes
// the VACUUM from the options, and shows it again after each change.
//
// Run opens a new tab of the file that runs the VACUUM (see vacuum_query).
// This tab stays open, so that the user can change the options and run it
// again. It also writes the end of the form (</form>).
fn (a &App) write_vacuum(mut sb strings.Builder, mut conn vsql.Connection, tab Tab) ! {
	catalog_sql := 'CATALOG ' + vsql.Identifier{
		catalog_name: tab.catalog
	}.str()
	schemas := a.vacuum_schemas(mut conn, tab.catalog)!
	sb.write_string('<div class="vacuum" data-payload="${html_escape(tab.payload)}" data-catalog="${html_escape(catalog_sql)}" data-schemas="${html_escape(json2.encode(schemas))}">')
	sb.write_string('<input type="hidden" name="payload" value="${html_escape(tab.payload)}"><input type="hidden" name="vacuum_sql" value="">')
	sb.write_string('${docs_link('https://vsql.readthedocs.io/en/latest/vacuum.html', 'VACUUM')}<pre class="sql create-sql"></pre>')
	sb.write_string('<label class="vacuum-analyze"><input type="checkbox"> ANALYZE <span class="vacuum-hint">Find out how much space each object takes, and what each mode would leave, without changing anything.</span></label>')
	sb.write_string('<fieldset class="vacuum-on"><legend>On</legend>')
	sb.write_string('<label><input type="radio" name="vacuum_on" value="CATALOG"> File <span class="vacuum-hint">Every table and index of the file ${html_escape(tab.catalog)}.</span></label>')
	sb.write_string('<label><input type="radio" name="vacuum_on" value="SCHEMA"> Schema <select class="vacuum-schema"></select><span class="vacuum-hint">Every table of the schema, and their indexes and large values.</span></label>')
	sb.write_string('<label><input type="radio" name="vacuum_on" value="TABLE"> Table <select class="vacuum-table"></select><span class="vacuum-hint">One table, with or without its indexes and large values:</span></label>')
	sb.write_string('<div class="vacuum-table-options">')
	sb.write_string('<label class="vacuum-indexes"><input type="checkbox"> Indexes <span class="vacuum-hint">Its indexes as well (otherwise WITHOUT INDEXES).</span></label>')
	sb.write_string('<label class="vacuum-large-objects"><input type="checkbox"> Large objects <span class="vacuum-hint">Its large values as well (otherwise WITHOUT LARGE OBJECTS).</span></label>')
	sb.write_string('</div></fieldset>')
	sb.write_string('<fieldset class="vacuum-mode"><legend>Mode</legend>')
	for mode in [
		['COMPACT', 'Pack the rows into fewer pages, and make the file shorter. This is the default.'],
		['FULL', 'Rebuild the file as small as it can be, in one go. Only for the whole file.'],
		['FREE PAGES', 'Only make the file shorter, by moving pages into the free pages.'],
	] {
		sb.write_string('<label><input type="radio" name="vacuum_mode" value="${mode[0]}"> ${mode[0]} <span class="vacuum-hint">${mode[1]}</span></label>')
	}
	sb.write_string('</fieldset>')
	sb.write_string('<label class="vacuum-timeout">TIMEOUT <input type="number" min="1" step="1" placeholder="None"> seconds <span class="vacuum-hint">Stop after the batch that is running when the time is up, and keep what was done.</span></label>')
	sb.write_string('<div class="create-actions"><button type="submit" name="run_vacuum" value="1" class="create">Run</button></div></div></form>')
}

// vacuum_query is the SQL of the tab that Run on a VACUUM tab opens. It is the
// VACUUM, and then a query of VSQL.LAST_VACUUM, which shows what the VACUUM
// did. For VACUUM ANALYZE, the query is of VSQL.LAST_VACUUM_ANALYZE (with
// FORMAT_SIZE). It shows the size of each table, index and the file, and the
// size that a VACUUM would leave. The two views keep their rows only until
// the connection closes, so the VACUUM must be in the same tab.
fn vacuum_query(statement string) string {
	if statement.starts_with('VACUUM ANALYZE') {
		return '${statement};\n\nSELECT OBJECT_SCHEMA, OBJECT_NAME, OBJECT_TYPE, FORMAT_SIZE(TOTAL_BYTES) AS TOTAL_SIZE, FORMAT_SIZE(USED_BYTES) AS USED_SIZE, FORMAT_SIZE(TOTAL_BYTES_AFTER_COMPACT) AS SIZE_AFTER_VACUUM, FORMAT_SIZE(TOTAL_BYTES_AFTER_FULL) AS SIZE_AFTER_FULL\nFROM VSQL.LAST_VACUUM_ANALYZE'
	}

	return '${statement};\n\nSELECT OBJECT_SCHEMA, OBJECT_NAME, OBJECT_TYPE, PAGES_READ, PAGES_FREED, IS_FINISHED\nFROM VSQL.LAST_VACUUM'
}
