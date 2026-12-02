// The SEQUENCE tab of "vsql app", and the sequences in the sidebar.
module app

import json2
import strings
import vsql

// SequencePayload is the PAYLOAD (JSON) of a SEQUENCE tab, which creates a
// sequence or changes a sequence. app_sequence.js makes the CREATE SEQUENCE
// (or ALTER SEQUENCE) from it. The server reads only original and next_value
// (see write_sequence).
struct SequencePayload {
	// schema and name are as the user types them. A name in double quotes keeps
	// its case, and a different name is in upper case (see toName in
	// app_highlight.js).
	schema string
	name   string
	// data_type, start_with, increment_by, min_value and max_value are as the
	// user types them. If one is empty, the SQL does not have it. Thus, an
	// empty min_value or max_value is NO MINVALUE or NO MAXVALUE.
	data_type    string
	start_with   string
	increment_by string
	min_value    string
	max_value    string
	cycle        bool
	// restart is for a change to a sequence. It is "RESTART" (to START WITH),
	// "RESTART WITH" (to restart_with), or empty.
	restart      string
	restart_with string
	// original is the name of the sequence that the tab changes, as you write
	// it in SQL (such as FOO.BAR). It is empty for a new sequence. The tab
	// cannot change the schema, name, data type or START WITH of a sequence.
	original string
	// next_value is the next value of the sequence that the tab changes, when
	// the tab opened (see next_value).
	next_value string
	// The old options of the sequence that the tab changes. The ALTER SEQUENCE
	// has only the options that are different.
	old_increment_by string
	old_min_value    string
	old_max_value    string
	old_cycle        bool
}

// SidebarSequence is a sequence in the sidebar, with its next value (see
// next_value).
struct SidebarSequence {
	sequence   vsql.Sequence
	next_value string
}

// new_sequence_payload is the PAYLOAD of a new SEQUENCE tab for a schema (as
// you write it in SQL, such as FOO). The tab runs in the file of the schema, so
// the SQL does not name the file (the catalog).
fn new_sequence_payload(schema string) string {
	return json2.encode(SequencePayload{
		schema: schema
	})
}

// edit_sequence_payload is the payload of a SEQUENCE tab to change a sequence,
// with its current options. A MINVALUE or MAXVALUE that the sequence does not
// have is empty.
fn (a &App) edit_sequence_payload(mut conn vsql.Connection, catalog string, schema string, name string) !string {
	set_catalog(mut conn, catalog)!
	defer {
		set_catalog(mut conn, a.catalog_names[0]) or {}
	}

	for s in sidebar_sequences(mut conn)![schema] or { []SidebarSequence{} } {
		sequence := s.sequence
		if sequence.name.entity_name != name {
			continue
		}

		min_value := if sequence.has_min_value { '${sequence.min_value}' } else { '' }
		max_value := if sequence.has_max_value { '${sequence.max_value}' } else { '' }
		return json2.encode(SequencePayload{
			schema:           sequence_entered_name(schema)
			name:             sequence_entered_name(name)
			data_type:        sequence.typ.str()
			start_with:       '${sequence.start_value}'
			increment_by:     '${sequence.increment_by}'
			min_value:        min_value
			max_value:        max_value
			cycle:            sequence.cycle
			original:         sequence_sql(sequence)
			next_value:       s.next_value
			old_increment_by: '${sequence.increment_by}'
			old_min_value:    min_value
			old_max_value:    max_value
			old_cycle:        sequence.cycle
		})
	}

	return error('no such sequence: ${schema}.${name}')
}

// sequence_entered_name is a name as the user types it on a SEQUENCE tab. This
// is the same as you write it in SQL, so a name that is not in upper case has
// double quotes (and keeps its case).
fn sequence_entered_name(name string) string {
	return vsql.Identifier{
		sub_entity_name: name
	}.str()
}

// sequence_sql is the name of a sequence as you write it in SQL (such as
// FOO.BAR). The SQL runs in the file of the catalog, so the name does not have
// the catalog.
fn sequence_sql(sequence vsql.Sequence) string {
	return vsql.Identifier{
		schema_name: sequence.name.schema_name
		entity_name: sequence.name.entity_name
	}.str()
}

// sidebar_sequences are the sequences of each schema of the current catalog,
// in order of name, with their next values. The limits of a sequence without a
// MINVALUE or MAXVALUE change with its data type and direction, so they come
// from INFORMATION_SCHEMA.SEQUENCES.
fn sidebar_sequences(mut conn vsql.Connection) !map[string][]SidebarSequence {
	mut limits := map[string][]i64{}
	for row in conn.query('SELECT sequence_schema, sequence_name, minimum_value, maximum_value FROM information_schema.sequences')! {
		limits['${row.get_string('SEQUENCE_SCHEMA')!}.${row.get_string('SEQUENCE_NAME')!}'] = [
			row.get_string('MINIMUM_VALUE')!.i64(),
			row.get_string('MAXIMUM_VALUE')!.i64(),
		]
	}

	mut catalog := conn.catalog()
	mut sequences := map[string][]SidebarSequence{}
	for schema in catalog.schemas()! {
		mut schema_sequences := catalog.sequences(schema.name)!
		schema_sequences.sort(a.name.entity_name < b.name.entity_name)
		for sequence in schema_sequences {
			limit := limits['${schema.name}.${sequence.name.entity_name}'] or {
				[
					min_i64,
					max_i64,
				]
			}
			sequences[schema.name] << SidebarSequence{
				sequence:   sequence
				next_value: next_value(sequence, limit[0], limit[1])
			}
		}
	}

	return sequences
}

// next_value is the value that NEXT VALUE FOR returns, but it does not use the
// value. It is:
//
// - The last value plus INCREMENT BY. A new or restarted sequence keeps
//   START WITH minus INCREMENT BY as its last value, so this is also correct
//   for it.
// - With CYCLE, after the limit: the minimum value (or the maximum value, for
//   a negative INCREMENT BY).
// - Without CYCLE, after the limit: "none".
// - Empty, if the next value is outside of the range of a BIGINT. vsql cannot
//   tell this from a sequence at its limit.
fn next_value(sequence vsql.Sequence, min i64, max i64) string {
	current := sequence.current_value
	increment := sequence.increment_by
	if (increment > 0 && current > max_i64 - increment)
		|| (increment < 0 && current < min_i64 - increment) {
		return ''
	}

	next := current + increment
	if next >= min && next <= max {
		return '${next}'
	}
	if !sequence.cycle {
		return 'none'
	}

	return if increment > 0 { '${min}' } else { '${max}' }
}

// write_sidebar_sequence writes a sequence in the sidebar, after the tables of
// its schema. Its tooltip is its definition and next value. Its menu can open a
// tab to get the next value, change the sequence or drop it.
fn write_sidebar_sequence(mut sb strings.Builder, catalog_name string, s SidebarSequence, is_system bool) {
	sequence := s.sequence
	mut title := sequence.str()
	if s.next_value != '' {
		title += '\nNext value: ${s.next_value}'
	}
	sb.write_string('<li class="sequence"><span class="entity-name" title="${html_escape(title)}"><span class="icon" aria-hidden="true">&#127903;&#65039;</span><span class="name">${html_escape(sequence.name.entity_name)}</span></span>')
	if !is_system {
		name := sequence_sql(sequence)
		next_sql := next_value_sql(name)
		sb.write_string('<details class="menu"><summary title="More" aria-label="More">&#8943;</summary><div class="menu-items">')
		sb.write_string('<button type="submit" form="app" name="next_value:${html_escape(catalog_name)}" value="${html_escape(name)}" title="${html_escape(next_sql)}">Next value</button>')
		sb.write_string('<button type="submit" form="app" name="edit_sequence:${html_escape(catalog_name)}" value="${html_escape(json2.encode([
			sequence.name.schema_name,
			sequence.name.entity_name,
		]))}">Edit sequence</button>')
		sb.write_string('<button type="submit" form="app" name="drop:${html_escape(catalog_name)}" value="DROP SEQUENCE ${html_escape(name)}" class="danger">Drop sequence</button>')
		sb.write_string('</div></details>')
	}
	sb.write_string('</li>')
}

// next_value_sql is the query that "Next value" (in the menu of a sequence)
// opens in a new tab. The tab does not run it, because the query uses the
// value.
fn next_value_sql(sequence string) string {
	return 'SELECT NEXT VALUE FOR ${sequence} FROM (VALUES 1) AS t'
}

// write_sequence writes a SEQUENCE tab, after the tabs. The schema, sequence
// name and options come from the payload, and app_sequence.js makes the SQL
// from them. A change to a sequence can also RESTART it. The
// "Create sequence" (or "Save sequence") button runs the SQL and closes the
// tab. Cancel closes the tab after the user confirms it. It also writes the
// end of the form (</form>).
fn write_sequence(mut sb strings.Builder, tab Tab, result TabResult) ! {
	payload := json2.decode[SequencePayload](tab.payload)!
	sb.write_string('<div class="create-table create-sequence" data-payload="${html_escape(tab.payload)}">')
	sb.write_string('<input type="hidden" name="payload" value="${html_escape(tab.payload)}"><input type="hidden" name="sequence_sql" value="">')
	// The links to the docs go to CREATE SEQUENCE, or to ALTER SEQUENCE for a
	// change to a sequence.
	is_new := payload.original == ''
	statement_docs := if is_new {
		docs_link('https://vsql.readthedocs.io/en/latest/create-sequence.html', 'CREATE SEQUENCE')
	} else {
		docs_link('https://vsql.readthedocs.io/en/latest/alter-sequence.html', 'ALTER SEQUENCE')
	}
	options_docs := if is_new {
		docs_link('https://vsql.readthedocs.io/en/latest/create-sequence.html#options',
			'The options of CREATE SEQUENCE')
	} else {
		docs_link('https://vsql.readthedocs.io/en/latest/alter-sequence.html#options',
			'The options of ALTER SEQUENCE')
	}
	sb.write_string('${statement_docs}<pre class="sql create-sql"></pre>')
	if result.error != '' {
		sb.write_string('<p class="error">${html_escape(result.error)}</p>')
	}
	sb.write_string('<label class="table-schema">Schema <input spellcheck="false" placeholder="SCHEMA" data-field="schema"></label>')
	sb.write_string('<label class="table-name">Sequence name <input spellcheck="false" placeholder="NAME" data-field="name" autofocus></label>')
	sb.write_string('<div class="sequence-options">')
	sb.write_string('<label>Data type <input spellcheck="false" placeholder="BIGINT" data-field="data_type" list="sequence-types">${docs_link('https://vsql.readthedocs.io/en/latest/create-sequence.html#data-type', 'The data type of a sequence')}</label>')
	sb.write_string('<datalist id="sequence-types"><option>SMALLINT</option><option>INTEGER</option><option>BIGINT</option><option>NUMERIC(10)</option></datalist>')
	sb.write_string('<label>START WITH <input spellcheck="false" placeholder="MINVALUE" data-field="start_with"></label>')
	sb.write_string('<label>INCREMENT BY <input spellcheck="false" placeholder="1" data-field="increment_by"></label>')
	sb.write_string('<label>MINVALUE <input spellcheck="false" placeholder="NO MINVALUE" data-field="min_value"></label>')
	sb.write_string('<label>MAXVALUE <input spellcheck="false" placeholder="NO MAXVALUE" data-field="max_value"></label>')
	sb.write_string('<label class="sequence-cycle"><input type="checkbox" data-field="cycle"> CYCLE${options_docs}</label>')
	if payload.original != '' {
		next := if payload.next_value == '' { 'unknown' } else { payload.next_value }
		sb.write_string('<label class="sequence-restart">RESTART <select data-field="restart"><option value="">No (the next value is ${html_escape(next)})</option><option value="RESTART">At START WITH</option><option value="RESTART WITH">WITH</option></select> <input spellcheck="false" placeholder="VALUE" data-field="restart_with">${docs_link('https://vsql.readthedocs.io/en/latest/alter-sequence.html#options', 'RESTART')}</label>')
	}
	sb.write_string('</div>')
	action := if payload.original == '' { 'Create sequence' } else { 'Save sequence' }
	sb.write_string('<div class="create-actions"><button type="submit" name="save_sequence" value="1" class="create">${action}</button>')
	sb.write_string('<button type="button" class="cancel-create">Cancel</button></div></div></form>')
	what := if payload.original == '' { 'this sequence' } else { 'the changes' }
	sb.write_string('<dialog class="confirm discard"><p>Discard ${what}?</p><div class="create-actions">')
	sb.write_string('<button type="submit" form="app" name="close" value="${html_escape(tab.ref())}" class="delete">Discard</button>')
	sb.write_string('<button type="button" class="keep">Keep editing</button></div></dialog>')
}
