module vsql

// The ROUTINES and PARAMETERS views only have the SQL-invoked routines (see
// vsql_routines). VSQL.FUNCTIONS and VSQL.FUNCTION_PARAMETERS have all of the
// functions that you can call, with the same columns. FUNCTIONS also has the
// category and description of each built-in function (see
// builtin_function_docs).

// FunctionDoc is the description of a built-in function.
pub struct FunctionDoc {
pub:
	// name is the name of the function, such as CEIL.
	name string
	// category is the group of functions that it is in, such as Rounding. Each
	// category has a page of the docs, docs/functions-<category>.rst.
	category string
	// short_description is a few words about what the function does, for the
	// index of the functions in the docs (docs/functions-index.rst).
	short_description string
	// long_description is what the function does, in reStructuredText. It is
	// after the types of the function in the page of its category.
	long_description string
}

// function_docs returns the description of each built-in function, sorted by
// name. scripts/generate-function-docs.vsh makes the docs from it.
pub fn function_docs() []FunctionDoc {
	return builtin_function_docs
}

// non_deterministic_syntax_functions are the functions that are part of the
// grammar (vsql does not register them, see VsqlFunction), and can return a
// different result for the same arguments. All of the other functions of the
// grammar are DETERMINISTIC.
const non_deterministic_syntax_functions = [
	'CURRENT_CATALOG',
	'CURRENT_DATE',
	'CURRENT_SCHEMA',
	'CURRENT_TIME',
	'CURRENT_TIMESTAMP',
	'DIAGNOSTICS',
	'JSON',
	'JSON_EXISTS',
	'JSON_QUERY',
	'JSON_SERIALIZE',
	'JSON_TABLE',
	'JSON_VALUE',
	'LOCALTIME',
	'LOCALTIMESTAMP',
]

// A VsqlFunction is a row of VSQL.FUNCTIONS. It is one of:
//
// - An overload of a function that vsql registers (has_func).
// - A function that is part of the grammar, such as SUBSTRING or RANK, which
//   has only its doc.
//
// The specific name is the name and the number of the overload (from 1), such
// as ROUND_2. It is not the same as the specific name in ROUTINES, which
// counts only the routines.
//
// func is a borrow: of a function of the connection (see Func.free), or of a
// grammar_functions.
struct VsqlFunction {
	specific_name string
	has_func      bool
	func          &Func
	doc           FunctionDoc
}

// grammar_functions describe the functions of builtin_function_docs, in the
// same order, for a function that is part of the grammar (see VsqlFunction).
// The return type is NULL (see functions_view_row).
const grammar_functions = builtin_function_docs.map(Func{
	name:        it.name
	return_type: Type{ typ: SQLType.is_integer }
})

// vsql_functions returns every function (see VsqlFunction), sorted by name,
// and then in the sequence that they were registered.
fn (conn &Connection) vsql_functions() []VsqlFunction {
	// The index of each doc, by name. Indexes, because free_map does not free
	// the values of a map, and a map of docs would copy each doc.
	mut docs := map[string]int{}
	for i in 0 .. builtin_function_docs.len {
		docs[builtin_function_docs[i].name] = i
	}

	mut overloads := map[string]int{}
	// The capacity, so that the array never grows (-autofree does not free
	// the buffer that it outgrows).
	mut functions := []VsqlFunction{cap: conn.funcs.len + builtin_function_docs.len}
	for f in conn.funcs {
		overloads[f.name]++
		// A function that create_function registered is not built in, so it
		// does not have a doc, also if it has the same name.
		// The doc is not a local, because -autofree does not free the value of
		// an if expression that is copied into a struct.
		name := '${f.name}_${overloads[f.name]}'
		doc_index := docs[f.name] or { -1 }
		if doc_index >= 0 && !conn.has_external_function(f) {
			functions << VsqlFunction{name, true, f, builtin_function_docs[doc_index]}
		} else {
			functions << VsqlFunction{name, true, f, FunctionDoc{}}
		}
	}
	for i, doc in builtin_function_docs {
		if doc.name !in overloads {
			functions << VsqlFunction{'${doc.name}_1', false, unsafe { &grammar_functions[i] }, doc}
		}
	}

	functions.sort_with_compare(fn (a &VsqlFunction, b &VsqlFunction) int {
		if a.func.name != b.func.name {
			return if a.func.name < b.func.name { -1 } else { 1 }
		}
		return a.specific_name.all_after_last('_').int() - b.specific_name.all_after_last('_').int()
	})

	return functions
}

// functions_view_row is a row of VSQL.FUNCTIONS. A registered function is
// described like a routine (see routines_view_row): a built-in function as if
// it was created with:
//
//   CREATE FUNCTION VSQL.CBRT (DOUBLE PRECISION) RETURNS DOUBLE PRECISION
//     SPECIFIC CBRT_1 LANGUAGE C PARAMETER STYLE GENERAL DETERMINISTIC
//     NO SQL RETURNS NULL ON NULL INPUT EXTERNAL NAME 'CBRT'
//
// The routine schema is VSQL only for a function that you can call as
// VSQL.<name> (see Func.is_vsql_routine). For the other functions, the routine
// catalog and schema are NULL, such as for UPPER, which is not in a schema.
//
// A function that is part of the grammar does not have a data type or an
// external name, so they are NULL. IS_NULL_CALL is NULL, because it changes
// with the arguments.
fn functions_view_row(catalog_name string, function VsqlFunction, external ?ExternalFunction) []Value {
	f := function.func
	routine_schema := if function.has_func && f.is_vsql_routine() { vsql_schema_name } else { '' }
	mut row := routines_view_row(catalog_name, function.specific_name, routine_schema, f,
		external)
	if f.is_agg {
		// An aggregate function is DETERMINISTIC: the same values always have
		// the same result. Func.is_deterministic is only for the other
		// functions.
		// A local, because -autofree does not free a Value call result that is
		// an argument (https://github.com/vlang/v/issues/35697).
		deterministic := yes_or_no(true)
		replace_value(mut row, 41, deterministic)
	}
	if !function.has_func {
		// DATA_TYPE to INTERVAL_PRECISION, then DTD_IDENTIFIER, the external
		// name, language and parameter style, IS_DETERMINISTIC and IS_NULL_CALL
		// (see routines_columns).
		for i in 13 .. 28 {
			replace_value(mut row, i, new_null_value(row[i].typ.typ))
		}
		for i in [35, 38, 39, 40, 43] {
			replace_value(mut row, i, new_null_value(.is_varchar))
		}
		// A local, because -autofree does not free a Value call result that is
		// an argument (https://github.com/vlang/v/issues/35697).
		deterministic := yes_or_no(f.name !in non_deterministic_syntax_functions)
		replace_value(mut row, 41, deterministic)
	}

	doc := function.doc
	if doc.name == '' {
		row << [new_null_value(.is_varchar), new_null_value(.is_varchar), new_null_value(.is_varchar)]
	} else {
		// Locals, because -autofree does not free a call result that is an
		// argument.
		short_description := rst_to_text(doc.short_description)
		long_description := rst_to_text(doc.long_description)
		row << [new_varchar_value(doc.category), new_varchar_value(short_description),
			new_varchar_value(long_description)]
	}

	return row
}

// replace_value replaces the value at i of row. -autofree does not free the
// value that an assignment to an element replaces, so replace_value frees it.
fn replace_value(mut row []Value, i int, v Value) {
	$if autofree {
		unsafe { row[i].free() }
	}
	row[i] = v
}

// register_functions_views adds VSQL.FUNCTIONS and VSQL.FUNCTION_PARAMETERS to
// a catalog. FUNCTIONS has the columns of ROUTINES, and:
//
// - CATEGORY is the group of functions that it is in, such as Rounding.
// - SHORT_DESCRIPTION is a few words about what the function does, as plain
//   text (see rst_to_text).
// - LONG_DESCRIPTION is what the function does, as it is in the docs, as
//   plain text.
//
// They are NULL for a function that is not built in. FUNCTION_PARAMETERS has
// the columns of PARAMETERS, with a row for each parameter of each function in
// FUNCTIONS (a function that is part of the grammar does not have parameters).
fn register_functions_views(mut catalog CatalogConnection) ! {
	catalog_name := catalog.catalog_name
	cd := information_schema_character_data
	// A local, because -autofree does not free an interpolated argument of a
	// call with "!".
	create_functions := 'CREATE TABLE FUNCTIONS (\n${routines_columns()},
		CATEGORY ${cd},
		SHORT_DESCRIPTION ${cd},
		LONG_DESCRIPTION ${cd}\n)'
	register_vsql_view(mut catalog, create_functions, vsql_functions_view, fn [catalog_name] (mut t VirtualTable) ! {
		// Locals and an index, because -autofree does not free a call result
		// that is an argument. It also does not free the copy of each function
		// of a for loop.
		functions := t.conn.vsql_functions()
		for i in 0 .. functions.len {
			external := t.conn.external_function(functions[i].func)
			row := functions_view_row(catalog_name, functions[i], external)
			t.next_values(row)
		}
		t.done()
	})!

	// A local, because -autofree does not free an interpolated string that is
	// an argument of a ! call.
	create_parameters := 'CREATE TABLE FUNCTION_PARAMETERS (\n${parameters_columns()}\n)'
	register_vsql_view(mut catalog, create_parameters,
		vsql_function_parameters_view, fn [catalog_name] (mut t VirtualTable) ! {
			// Locals and indexes, like the FUNCTIONS view.
			functions := t.conn.vsql_functions()
			for i in 0 .. functions.len {
				rows := parameters_view_rows(catalog_name, functions[i].specific_name,
					functions[i].func, [])
				for j in 0 .. rows.len {
					t.next_values(rows[j])
				}
			}
			t.done()
		})!
}

// rst_to_text is reStructuredText as plain text, for the descriptions. It
// removes the markup:
//
// - ``code``, **strong**, links (`text`_) and roles become their text, such as
//   "vacuum" for :doc:`vacuum` and "Custom Functions" for
//   :ref:`language-v:Custom Functions`.
// - It removes the lines of a directive (such as ".. code-block:: sql") and
//   its options, but not its content.
fn rst_to_text(rst string) string {
	mut lines := []string{}
	// Locals, because -autofree does not free a call result that is the
	// container of a for loop, an argument or a receiver.
	rst_lines := rst.split_into_lines()
	for line in rst_lines {
		trimmed := line.trim_space()
		if (trimmed.starts_with('.. ') && trimmed.contains('::'))
			|| (line.starts_with(' ') && trimmed.starts_with(':') && trimmed.len > 1
				&& trimmed[1..].contains(': ')) {
			continue
		}
		lines << line
	}
	joined := lines.join('\n')
	without_code := joined.replace('``', '')
	mut text := without_code.replace('**', '')

	// A role (:name:`text`) or a link (`text`_). The text of a :ref: is after
	// the page that it is in.
	// The text only gets shorter, so out never grows (-autofree does not free
	// the buffer that an array outgrows).
	mut out := []u8{cap: text.len}
	mut i := 0
	for i < text.len {
		mut start := i
		if text[i] == `:` {
			for start + 1 < text.len && (text[start + 1].is_letter() || text[start + 1] == `-`) {
				start++
			}
			if start > i && start + 2 < text.len && text[start + 1] == `:` && text[start + 2] == `\`` {
				start += 2
			} else {
				start = i
			}
		}
		if text[start] == `\`` {
			mut end := start + 1
			for end < text.len && text[end] != `\`` {
				end++
			}
			if end < text.len {
				inner := text[start + 1..end]
				// Locals and push_many, because -autofree does not free a
				// temporary value of an expression.
				if start > i {
					part := inner.all_after_last(':')
					unsafe { out.push_many(part.str, part.len) }
				} else {
					unsafe { out.push_many(inner.str, inner.len) }
				}
				i = end + 1
				if i < text.len && text[i] == `_` {
					i++
				}
				continue
			}
		}
		out << text[i]
		i++
	}

	return out.bytestr()
}
