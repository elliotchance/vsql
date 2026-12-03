module app

import strings
import vsql

// Function is a function of a file, from VSQL.FUNCTIONS, with its parameters
// from VSQL.FUNCTION_PARAMETERS. There is one for each overload (SPECIFIC_NAME)
// of a function. A function that is part of the grammar (such as SUBSTRING) has
// no return type or parameters, and is_syntax.
struct Function {
	schema            string
	name              string
	specific_name     string
	params            []FunctionParam
	return_type       string
	deterministic     bool
	is_syntax         bool
	category          string
	short_description string
	long_description  string
}

// FunctionParam is a parameter of a function. Its name is empty if it does not
// have one. The last parameter of a variadic function (such as CONCAT) is named
// VARIADIC, and has the rest of the arguments.
struct FunctionParam {
	name      string
	data_type string
}

// is_variadic is true for the parameter that has the rest of the arguments.
fn (p FunctionParam) is_variadic() bool {
	return p.name == 'VARIADIC' && p.data_type == 'ARRAY'
}

// functions are the functions of a file, in the order of VSQL.FUNCTIONS. The
// views are read separately, since joining them is slow.
fn functions(mut conn vsql.Connection, catalog string) ![]Function {
	set_catalog(mut conn, catalog)!
	mut params := map[string][]FunctionParam{}
	for row in conn.query('SELECT specific_name, parameter_name, data_type FROM VSQL.FUNCTION_PARAMETERS ORDER BY ordinal_position')! {
		params[row.get_string('SPECIFIC_NAME')!] << FunctionParam{
			name:      optional_string(row, 'PARAMETER_NAME')!
			data_type: optional_string(row, 'DATA_TYPE')!
		}
	}

	mut funcs := []Function{}
	for row in conn.query('SELECT specific_name, routine_schema, routine_name, data_type, is_deterministic, category, short_description, long_description FROM VSQL.FUNCTIONS')! {
		specific_name := row.get_string('SPECIFIC_NAME')!
		funcs << Function{
			schema:            optional_string(row, 'ROUTINE_SCHEMA')!
			name:              row.get_string('ROUTINE_NAME')!
			specific_name:     specific_name
			params:            params[specific_name]
			return_type:       optional_string(row, 'DATA_TYPE')!
			deterministic:     row.get_string('IS_DETERMINISTIC')! == 'YES'
			is_syntax:         row.get_null('DATA_TYPE')!
			category:          optional_string(row, 'CATEGORY')!
			short_description: optional_string(row, 'SHORT_DESCRIPTION')!
			long_description:  optional_string(row, 'LONG_DESCRIPTION')!
		}
	}

	return funcs
}

// optional_string is a column that can be NULL, which is empty.
fn optional_string(row vsql.Row, name string) !string {
	return if row.get_null(name)! { '' } else { row.get_string(name)! }
}

// qualified_name is how the function is called. A function that is not in a
// schema (such as UPPER) is part of the grammar, so its name is a key word,
// which is not quoted. A function in the VSQL schema is found without its
// schema.
fn (f Function) qualified_name() string {
	if f.schema == '' {
		return f.name
	}
	name := vsql.Identifier{
		sub_entity_name: f.name
	}.str()
	if f.schema == 'VSQL' {
		return name
	}

	return vsql.Identifier{
		sub_entity_name: f.schema
	}.str() + '.' + name
}

// signature is the name of the function with the name and type of each
// parameter, such as "CBRT(X DOUBLE PRECISION)". The rest of the arguments of a
// variadic function are "...". A function that is part of the grammar is only
// its name, since its syntax is its own (see its docs).
fn (f Function) signature() string {
	if f.is_syntax {
		return f.qualified_name()
	}
	params := f.params.map(if it.is_variadic() {
		'...'
	} else {
		'${it.name} ${it.data_type}'.trim_space()
	})
	return '${f.qualified_name()}(${params.join(', ')})'
}

// call_sql is an empty call to the function, such as "CBRT()", for the
// arguments to be typed in. A function that is part of the grammar is only its
// name, since its syntax is its own.
fn (f Function) call_sql() string {
	if f.is_syntax {
		return f.qualified_name()
	}
	return '${f.qualified_name()}()'
}

// functions_html is the list of the functions of a file (see
// write_functions). The Functions popup of a query tab loads it when you open
// the popup for the first time (see app_history.js).
fn (a &App) functions_html(catalog string) !string {
	mut conn := a.open()!
	defer {
		conn.close()
	}
	mut sb := strings.new_builder(65536)
	write_functions(mut sb, functions(mut conn, if catalog in a.catalog_names {
		catalog
	} else {
		a.catalog_names[0]
	})!)
	return sb.str()
}

// write_functions writes the functions of a file, and above them:
//
// - A list of the categories (and All) to show. Each category has the number
//   of its functions, which app_history.js changes to the number that match
//   the search.
// - A search box. As you type, it filters the functions by their signature,
//   category and descriptions (the same as the history).
//
// A function without a category (such as one from create_function) is in
// Other. Each function shows its signature, short description, category,
// return type and if it is not deterministic. The pointer over a function
// shows its long description. When you click a function, the app puts a call
// to it in the editor.
fn write_functions(mut sb strings.Builder, funcs []Function) {
	if funcs.len == 0 {
		sb.write_string('<p class="empty">There are no functions.</p>')
		return
	}
	// How many functions (not overloads) there are in each category.
	mut names := map[string]map[string]bool{}
	mut all := map[string]bool{}
	for f in funcs {
		names[f.category_name()][f.name] = true
		all[f.name] = true
	}
	mut categories := names.keys()
	categories.sort()
	sb.write_string('<div class="function-filters"><select class="function-category" aria-label="Category"><option value="">All (${all.len})</option>')
	for category in categories {
		sb.write_string('<option value="${html_escape(category)}">${html_escape(category)} (${names[category].len})</option>')
	}
	sb.write_string('</select><input type="search" class="history-search function-search" placeholder="Search..." aria-label="Search the functions" autocomplete="off"></div>')
	sb.write_string('<p class="no-match" hidden>No functions match.</p>')
	sb.write_string('<ol class="function-list">')
	for f in funcs {
		mut meta := []string{}
		if f.category != '' {
			meta << html_escape(f.category)
		}
		if f.return_type != '' {
			meta << 'Returns ${html_escape(f.return_type)}'
		}
		if !f.deterministic {
			meta << 'Not deterministic'
		}
		description := if f.short_description == '' {
			''
		} else {
			'<span class="description">${html_escape(f.short_description)}</span>'
		}
		title := html_escape(if f.long_description == '' {
			'Insert ${f.call_sql()}'
		} else {
			f.long_description
		})
		sb.write_string('<li data-name="${html_escape(f.name)}" data-category="${html_escape(f.category_name())}"><button type="button" data-call="${html_escape(f.call_sql())}" title="${title}"><pre class="sql">${html_escape(f.signature())}</pre>${description}<span class="meta">${meta.join(' &middot; ')}</span></button></li>')
	}
	sb.write_string('</ol>')
}

// category_name is the category of the function, or Other if it does not have
// one.
fn (f Function) category_name() string {
	return if f.category == '' { 'Other' } else { f.category }
}
