module app

import net.urllib
import strings
import time
import vsql

struct TabResult {
	// status is the number of rows (or the message of a statement) and the
	// time. It shows next to the Run button.
	status string
	// output is the HTML of the rows or the error.
	output string
	// error is an error to show above the output, such as the error of a change
	// to a row (see edit.v). The app does not save it.
	error string
	// has_rows is true if output is a table of rows. Then the tab shows the
	// Edit button, which is disabled if editable is false (see edit.v).
	has_rows bool
	editable bool
	// notice tells the user what the app did (such as the import of a file). It
	// shows above the output until the tab runs again.
	notice string
}

// max_result_rows is the maximum number of rows of a result that a tab shows.
// A page with more rows is slow. To see the other rows, change the query.
const max_result_rows = 10000

// max_cell_length is the maximum number of characters of a string that a cell
// shows, see app_result.js.
const max_cell_length = 50

// explain_terms are the terms with more than one word that start a line of a
// plan. Each other term is the first word of the line, such as EXPR or WHERE.
const explain_terms = ['VIRTUAL TABLE', 'PRIMARY KEY', 'GROUP BY', 'ORDER BY', 'FETCH FIRST',
	'INNER JOIN', 'LEFT JOIN', 'RIGHT JOIN']

// explain_keywords are the key words to highlight in a line of a plan, after
// its first term:
//
// - ON, before the table of an INDEX.
// - RANGE, before the range of a PRIMARY KEY or INDEX.
// - ON, before the condition of a join.
const explain_keywords = {
	'INDEX':       [' ON ', ' RANGE ']
	'PRIMARY KEY': [' RANGE ']
	'INNER JOIN':  [' ON ']
	'LEFT JOIN':   [' ON ']
	'RIGHT JOIN':  [' ON ']
}

// explain_line is the HTML of a line of a plan, with the first term (and the
// explain_keywords of that term) highlighted.
fn explain_line(line string) string {
	text := line.trim_left(' ')
	indent := line[..line.len - text.len]
	mut term := text.all_before(' ')
	for known in explain_terms {
		if text.starts_with('${known} ') {
			term = known
		}
	}

	mut html := '${indent}<span class="kw">${html_escape(term)}</span>'
	mut rest := text[term.len..]
	for keyword in explain_keywords[term] or { []string{} } {
		i := top_level_index(rest, keyword)
		if i < 0 {
			continue
		}
		html += '${html_escape(rest[..i])} <span class="kw">${keyword.trim_space()}</span> '
		rest = rest[i + keyword.len..]
	}

	return html + html_escape(rest)
}

// top_level_index is the position of the first s in text that is not in a
// quoted name, a string or parentheses (such as the columns of a table). It is
// -1 if there is no such s.
fn top_level_index(text string, s string) int {
	mut depth := 0
	mut quote := u8(0)
	for i, c in text {
		if quote != 0 {
			// A quote in a name or string is doubled. For this function, that
			// is the same as the end of the name or string, and then the start
			// of a new one.
			if c == quote {
				quote = 0
			}
		} else if c == `"` || c == `'` {
			quote = c
		} else if c == `(` {
			depth++
		} else if c == `)` {
			depth--
		} else if depth == 0 && text[i..].starts_with(s) {
			return i
		}
	}

	return -1
}

// default_query_schema is the schema of a QUERY tab, if the user does not
// choose a different schema.
const default_query_schema = 'PUBLIC'

// query_schemas is the schemas that you can choose on a QUERY tab of a file,
// in order of name.
fn (a &App) query_schemas(mut conn vsql.Connection, catalog string) ![]string {
	set_catalog(mut conn, catalog)!
	defer {
		set_catalog(mut conn, a.catalog_names[0]) or {}
	}
	mut cat := conn.catalog()
	mut names := cat.schemas()!.map(it.name)
	names.sort()

	return names
}

// query_tab_schema is the schema that a QUERY tab runs in. If the saved schema
// does not exist now, it is default_query_schema.
fn query_tab_schema(schemas []string, schema string) string {
	return if schema in schemas { schema } else { default_query_schema }
}

// set_schema makes a schema current, in the current catalog.
fn set_schema(mut conn vsql.Connection, name string) ! {
	conn.query("SET SCHEMA '${name.replace("'", "''")}'")!
}

// run_query runs all of the statements of query_text in a file (catalog). It
// returns the result of the last statement, and the entry for the history. If
// explain is true, the tab shows a plan as lines of text, not as a table.
fn (a &App) run_query(mut conn vsql.Connection, query_text string, params Params, catalog string, schema string, explain bool) !(TabResult, History) {
	schemas := a.query_schemas(mut conn, catalog)!
	set_catalog(mut conn, catalog)!
	defer {
		set_catalog(mut conn, a.catalog_names[0]) or {}
	}
	// The SET SCHEMA is not in the SQL of the tab, or in its history.
	query_schema := query_tab_schema(schemas, schema)
	if query_schema in schemas {
		set_schema(mut conn, query_schema)!
	}
	defer {
		set_schema(mut conn, default_query_schema) or {}
	}

	mut status := ''
	mut output := strings.new_builder(4096)
	// All of the statements run, and the tab shows the result of the last
	// statement. The time is for all of the statements, the same as the CLI.
	start := time.ticks()
	mut result := vsql.Result{}
	mut failure := ''
	mut count := -1
	mut is_editable := false
	mut has_rows := false
	mut next_param := 0
	for stmt in vsql.split_statements(query_text) {
		result = run_statement(mut conn, stmt, params, mut &next_param) or {
			output.write_string('<p class="error">${html_escape(err.msg())}</p>')
			failure = err.msg()
			break
		}
	}
	elapsed := time.ticks() - start
	if failure != '' {
		status = 'Error (${elapsed} ms)'
	} else if result.msg != '' {
		status = '${result.msg} (${elapsed} ms)'
	} else if explain && result.columns.len == 1
		&& result.columns[0].name.sub_entity_name == 'EXPLAIN' {
		// Only the first statement has EXPLAIN before it, so the result of the
		// last statement is possibly not a plan.
		mut lines := []string{}
		for row in result {
			lines << row.get_column(result.columns[0])!.str()
		}
		output.write_string('<pre class="explain">${lines.map(explain_line(it)).join('\n')}</pre>')
		count = lines.len
		status = '${count} ${vsql.pluralize(count, 'row')} (${elapsed} ms)'
	} else if result.columns.len > 0 {
		// The user can change the rows of SELECT * FROM a table with a PRIMARY
		// KEY (see edit.v and app_edit.js). The row actions are hidden until
		// the user chooses Edit.
		edit := a.editable_table(mut conn, query_text, result)
		if table := edit {
			is_editable = true
			output.write_string('<table class="result editable" data-catalog="${html_escape(table.catalog)}" data-schema="${html_escape(table.schema)}" data-table="${html_escape(table.name)}"><thead><tr><th class="row-actions"></th>')
		} else {
			output.write_string('<table class="result"><thead><tr>')
		}
		// A column of a table can be NOT NULL. But vsql also says that a column
		// on the outer side of a join is NOT NULL, and that column can be NULL.
		// Thus, the tab does not show NOT NULL if the query has a join. vsql
		// does not know NOT NULL for a column that the SELECT names (see #897).
		for i, column in result.columns {
			is_not_null := column.not_null && !query_text.to_upper().contains('JOIN')
			// The name of a NOT NULL column has a line under it, the same as in
			// the sidebar.
			mut classes := []string{}
			if is_number_type(column.typ) {
				classes << 'number'
			}
			if is_not_null {
				classes << 'not-null'
			}
			mut th_attrs := if classes.len > 0 { ' class="${classes.join(' ')}"' } else { '' }
			// The user cannot sort a column without a name (such as COL1), see
			// app_result.js.
			th_attrs += if column.unnamed { ' data-unnamed' } else { ' title="Click to sort"' }
			if table := edit {
				if !table.columns[i].generated {
					th_attrs += ' data-column="${html_escape(column.name.sub_entity_name)}"'
					if column.typ.typ == .is_boolean {
						th_attrs += ' data-boolean'
					}
					if table.columns[i].required {
						th_attrs += ' data-required'
					}
				}
			}
			not_null := if is_not_null { ' NOT NULL' } else { '' }
			output.write_string('<th${th_attrs}><span class="title"><span class="icon" aria-hidden="true">${type_emoji(column.typ)}</span><span class="name">${html_escape(column.name.sub_entity_name)}</span></span><span class="type">${html_escape(column.typ.str())}${not_null}</span></th>')
		}
		output.write_string('</tr></thead><tbody>')
		count = 0
		for row in result {
			// The rows after max_result_rows are only counted.
			count++
			if count > max_result_rows {
				continue
			}
			if table := edit {
				output.write_string('<tr data-key="${html_escape(row_key(table, row)!)}"><td class="row-actions"><button type="button" class="delete" title="Delete">&times;</button></td>')
			} else {
				output.write_string('<tr>')
			}
			for i, column in result.columns {
				value := row.get_column(column)!
				text := value.str()
				mut classes := []string{}
				if value.is_null {
					classes << 'null'
				}
				if is_number_type(column.typ) {
					classes << 'number'
				}
				if column.typ.typ == .is_boolean {
					classes << 'boolean-${text.to_lower()}'
				}
				mut attrs := if classes.len > 0 { ' class="${classes.join(' ')}"' } else { '' }
				if table := edit {
					if !table.columns[i].generated {
						attrs += ' data-column="${html_escape(column.name.sub_entity_name)}"'
						if column.typ.typ == .is_boolean {
							attrs += ' data-boolean'
						}
					}
				}
				// app_result.js shows only the start of a long string, and it
				// can show all of the string (data-full).
				if !value.is_null && column.typ.typ in [.is_varchar, .is_character]
					&& text.runes().len > max_cell_length {
					attrs += ' data-full="${html_escape(text)}"'
				}
				output.write_string('<td${attrs}>${html_escape(text)}</td>')
			}
			output.write_string('</tr>')
		}
		output.write_string('</tbody>')
		if table := edit {
			output.write_string('<tfoot><tr><td class="row-actions"><button type="button" class="add" title="Add a row">+</button></td><td colspan="${table.columns.len}"></td></tr></tfoot>')
		}
		output.write_string('</table>')
		if count > max_result_rows {
			output.write_string('<p class="more-rows">There are more rows than the ${max_result_rows} shown. Change the query to see the others, such as with WHERE or OFFSET.</p>')
			status = '${max_result_rows}+ rows (${elapsed} ms)'
		} else {
			status = '${count} ${vsql.pluralize(count, 'row')} (${elapsed} ms)'
		}
		has_rows = true
	}

	return TabResult{
		status:   status
		output:   output.str()
		has_rows: has_rows
		editable: is_editable
	}, History{
		query_text: query_text
		row_count:  count
		message:    if failure == '' { result.msg } else { '' }
		error:      failure
	}
}

// is_number_type is true for a type that the tab shows as a number.
fn is_number_type(typ vsql.Type) bool {
	return typ.typ in [.is_smallint, .is_integer, .is_bigint, .is_real, .is_double_precision,
		.is_decimal, .is_numeric]
}

// Params are the value and type of each "?" of a tab. The numbers of the "?"s
// continue through all of the statements of the tab. vsql does not CAST a
// parameter to the type that it is used as, so each parameter needs a type.
// The user chooses the type of each "?", or app.js guesses it from the value.
// The form posts a guessed type as "auto:" and the type.
struct Params {
	values []string
	types  []string
}

// run_statement runs a statement with the next params for each "?" in it.
fn run_statement(mut conn vsql.Connection, stmt string, params Params, mut next_param &int) !vsql.Result {
	mut prepared := conn.prepare(stmt)!
	mut values := map[string]vsql.Value{}
	for i in 1 .. prepared.dynamic_parameter_count() + 1 {
		text := params.values[*next_param] or { '' }
		typ := params.types[*next_param] or { 'auto:text' }
		next_param++
		values['?${i}'] = param_value(text, typ) or {
			return error('?${*next_param}: ${err.msg()}')
		}
	}

	return prepared.query(values)
}

// param_value is the value of a "?" with its type. For the types null, true,
// false and unknown, the type is the value (text is not used). Only the
// chosen type "text" can have an empty value. A guessed type needs a value.
fn param_value(text string, typ string) !vsql.Value {
	match typ {
		'null' {
			return vsql.new_null_value(.is_varchar)
		}
		'true' {
			return vsql.new_boolean_value(true)
		}
		'false' {
			return vsql.new_boolean_value(false)
		}
		'unknown' {
			return vsql.new_unknown_value()
		}
		'text' {
			return vsql.new_varchar_value(text)
		}
		else {}
	}
	if text == '' {
		return error('no value')
	}
	match typ.all_after('auto:') {
		'text' {
			return vsql.new_varchar_value(text)
		}
		'number' {
			upper := text.to_upper()
			if is_decimal(text) {
				return vsql.new_numeric_value(text)
			}
			if upper.contains('E') && is_decimal(upper.all_before('E'))
				&& is_decimal(upper.all_after('E')) {
				return vsql.new_double_precision_value(text.f64())
			}
			return error('${text} is not a number')
		}
		'boolean' {
			match text.to_upper() {
				'TRUE' { return vsql.new_boolean_value(true) }
				'FALSE' { return vsql.new_boolean_value(false) }
				'UNKNOWN' { return vsql.new_unknown_value() }
				else { return error('${text} is not TRUE, FALSE or UNKNOWN') }
			}
		}
		'date' {
			return vsql.new_date_value(text)
		}
		'time' {
			return vsql.new_time_value(text)
		}
		'timestamp' {
			return vsql.new_timestamp_value(text.replace('T', ' '))
		}
		else {
			return error('unknown type: ${typ}')
		}
	}
}

// is_decimal is true for digits with an optional sign and decimal point.
fn is_decimal(text string) bool {
	digits := text.trim_left('+-')
	return text.len - digits.len <= 1 && digits.count('.') <= 1 && digits.replace('.', '') != ''
		&& digits.bytes().all(it.is_digit() || it == `.`)
}

// posted_params are the value and type of each "?" that the form posts with
// the SQL. The fields are param:1 and param_type:1, param:2 and param_type:2,
// and so on.
fn posted_params(form urllib.Values) Params {
	mut values := []string{}
	mut types := []string{}
	for {
		values << form.get('param:${values.len + 1}') or { break }
		types << form.get('param_type:${values.len}') or { 'auto:text' }
	}

	return Params{values, types}
}
