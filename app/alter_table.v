// The ALTER_TABLE tab of "vsql app".
module app

import json2
import strings
import vsql

// AlterTablePayload is the PAYLOAD (JSON) of an ALTER_TABLE tab. It has the
// table as it was when the tab opened (the original of each column).
// app_alter_table.js makes the ALTER TABLE statements from the differences.
struct AlterTablePayload {
	// table is the name of the table as you write it in SQL (SCHEMA.TABLE).
	// The tab runs in the file of the table, so the name has no catalog.
	table string
	// primary_key_name is the PRIMARY KEY constraint to drop when the key
	// changes, or empty if the table has no PRIMARY KEY. primary_key are the
	// columns of the key, in order. Each name is as you write it in SQL.
	primary_key_name string
	primary_key      []string
	columns          []AlterColumn
	// removed are the originals of the columns that the tab removed. It is
	// empty in a new payload, and app_alter_table.js adds to it.
	removed []OriginalColumn
}

// AlterColumn is a column on the tab, with the changes that the user made
// (like a column of a CREATE_TABLE tab). A new column (that
// app_alter_table.js adds) has no original.
struct AlterColumn {
	name        string
	typ         string @[json: 'type']
	not_null    bool
	primary_key bool
	// generated is the kind of generated column (see generatedKinds in
	// app_columns.js), and expression is the expression of a generated column.
	generated     string
	expression    string
	default_value string @[json: 'default']
	identity      IdentityOptions
	original      OriginalColumn
}

struct OriginalColumn {
	// sql_name is the name as you write it in SQL.
	sql_name string
	// typ is the type without its NOT NULL, like the typ of a new AlterColumn.
	typ         string @[json: 'type']
	not_null    bool
	primary_key bool
	// generated is the kind of generated column (like the generated of an
	// AlterColumn).
	generated     string
	default_value string @[json: 'default']
	identity      IdentityOptions
}

// IdentityOptions are the options of an identity column, as you write them in
// SQL. For other columns, they are empty. The generated of the column tells if
// the column is GENERATED ALWAYS or BY DEFAULT. An empty minimum is NO
// MINVALUE, and an empty maximum is NO MAXVALUE.
struct IdentityOptions {
	increment string
	minimum   string
	maximum   string
	cycle     bool
	// restart is the value to RESTART WITH. If it is empty, the column
	// continues from its current value. Only app_alter_table.js sets it.
	restart string
}

// alter_table_payload is the payload of a new ALTER_TABLE tab for a table (see
// find_edit_table).
fn (a &App) alter_table_payload(mut conn vsql.Connection, catalog string, schema string, name string) !string {
	table := a.find_edit_table(mut conn, catalog, schema, name)!
	set_catalog(mut conn, if catalog == '' { a.catalog_names[0] } else { catalog })!
	defer {
		set_catalog(mut conn, a.catalog_names[0]) or {}
	}

	mut defaults := map[string]string{}
	mut identity_options := map[string]IdentityOptions{}
	mut generated := map[string]string{}
	mut expressions := map[string]string{}
	mut not_null := map[string]bool{}
	mut stmt := conn.prepare('SELECT column_name, column_default, is_nullable, is_identity, identity_generation, identity_increment, identity_minimum, identity_maximum, identity_cycle, generation_expression FROM information_schema.columns WHERE table_schema = ? AND table_name = ?')!
	for row in stmt.query({
		'?1': vsql.new_varchar_value(schema)
		'?2': vsql.new_varchar_value(name)
	})! {
		column := row.get_string('COLUMN_NAME')!
		defaults[column] = if row.get_null('COLUMN_DEFAULT')! {
			''
		} else {
			row.get_string('COLUMN_DEFAULT')!
		}
		if row.get_string('IS_IDENTITY')! == 'YES' {
			generated[column] = if row.get_string('IDENTITY_GENERATION')! == 'ALWAYS' {
				'identity_always'
			} else {
				'identity_by_default'
			}
			identity_options[column] = IdentityOptions{
				increment: row.get_string('IDENTITY_INCREMENT')!
				minimum:   row.get_string('IDENTITY_MINIMUM')!
				maximum:   row.get_string('IDENTITY_MAXIMUM')!
				cycle:     row.get_string('IDENTITY_CYCLE')! == 'YES'
			}
		} else if !row.get_null('GENERATION_EXPRESSION')! {
			generated[column] = 'expression'
			expressions[column] = row.get_string('GENERATION_EXPRESSION')!
		}
		not_null[column] = row.get_string('IS_NULLABLE')! == 'NO'
	}

	mut primary_key_name := ''
	stmt = conn.prepare('SELECT constraint_name, constraint_type FROM information_schema.table_constraints WHERE table_schema = ? AND table_name = ?')!
	for row in stmt.query({
		'?1': vsql.new_varchar_value(schema)
		'?2': vsql.new_varchar_value(name)
	})! {
		if row.get_string('CONSTRAINT_TYPE')! == 'PRIMARY KEY' {
			primary_key_name = sql_constraint_name(row.get_string('CONSTRAINT_NAME')!)
		}
	}

	mut columns := []AlterColumn{}
	for column in table.columns {
		original := OriginalColumn{
			sql_name:      column.sql_name()
			typ:           vsql.Type{
				...column.typ
				not_null: false
			}.str()
			not_null:      not_null[column.name]
			primary_key:   column.name in table.primary_key
			generated:     generated[column.name]
			default_value: defaults[column.name]
			identity:      identity_options[column.name] or { IdentityOptions{} }
		}
		columns << AlterColumn{
			name:          column.name
			typ:           original.typ
			not_null:      original.not_null
			primary_key:   original.primary_key
			generated:     original.generated
			expression:    expressions[column.name]
			default_value: original.default_value
			identity:      original.identity
			original:      original
		}
	}

	return json2.encode(AlterTablePayload{
		table:            vsql.Identifier{
			schema_name: schema
			entity_name: name
		}.str()
		primary_key_name: primary_key_name
		primary_key:      table.primary_key.map(vsql.Identifier{
			sub_entity_name: it
		}.str())
		columns:          columns
	})
}

fn sql_constraint_name(name string) string {
	return vsql.Identifier{
		entity_name: name
	}.str()
}

// write_alter_table writes an ALTER_TABLE tab, after the tabs. It is like a
// CREATE_TABLE tab (see write_create_table), with the ALTER TABLE statements
// at the top (you cannot edit them). If the table has an identity column, the
// options of that column are after the columns. The "Alter table" button runs
// the statements in a transaction, closes the tab and queries the table in a
// new tab. It also writes the end of the form (</form>).
fn write_alter_table(mut sb strings.Builder, tab Tab, result TabResult) {
	sb.write_string('<div class="create-table alter-table" data-payload="${html_escape(tab.payload)}">')
	sb.write_string('<input type="hidden" name="payload" value="${html_escape(tab.payload)}"><input type="hidden" name="alter_sql" value="">')
	sb.write_string('${docs_link('https://vsql.readthedocs.io/en/latest/alter-table.html', 'ALTER TABLE')}<pre class="sql create-sql"></pre>')
	if result.error != '' {
		sb.write_string('<p class="error">${html_escape(result.error)}</p>')
	}
	sb.write_string('<table class="columns"><thead><tr><th>Name</th><th>Type</th><th>NOT NULL</th><th>PRIMARY KEY</th><th>Generated</th><th>DEFAULT</th><th></th></tr></thead><tbody></tbody></table>')
	sb.write_string('<button type="button" class="add-column">+ Add column</button><div class="identities"></div>')
	sb.write_string('<div class="create-actions"><button type="submit" name="alter_table" value="1" class="create">Alter table</button>')
	sb.write_string('<button type="button" class="cancel-create">Cancel</button></div></div></form>')
	sb.write_string('<dialog class="confirm discard"><p>Discard these changes?</p><div class="create-actions">')
	sb.write_string('<button type="submit" form="app" name="close" value="${html_escape(tab.ref())}" class="delete">Discard</button>')
	sb.write_string('<button type="button" class="keep">Keep editing</button></div></dialog>')
}
