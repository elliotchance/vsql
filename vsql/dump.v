// dump.v has the functions that write a database as SQL (a dump), and that
// split a dump into its statements to load it again. See "vsql out" and
// "vsql in".

module vsql

import io

// DumpOptions are the options for Connection.dump.
@[params]
pub struct DumpOptions {
pub:
	// create_public_schema includes CREATE SCHEMA "PUBLIC". dump does
	// not include it by default, because every catalog already has it.
	create_public_schema bool
	// include only includes the objects (sequences, tables, foreign keys,
	// functions and views) that match one of these "schema.name" patterns. Each part can have
	// the wildcards of ``string.match_glob``, and case is ignored. Without any
	// it is the same as ``*.*``.
	include []string
	// exclude leaves out the objects that match one of these "schema.name"
	// patterns, even if they were in include. A foreign key is not left out
	// because the table it references is, so the output might not load.
	exclude []string
	// transaction puts START TRANSACTION and COMMIT around the output, so that
	// loading it either works or does not change anything.
	transaction bool
	// compat changes the output so that another database (not vsql) can load
	// it. See DumpCompat.
	compat DumpCompat
	// data_only leaves out the definitions, so the output is only the rows and
	// the positions of the sequences. Do not use it with schema_only.
	data_only bool
	// schema_only leaves out the rows and the positions of the sequences, so
	// the output is only the definitions. Do not use it with data_only.
	schema_only bool
	// no_schema leaves the schema out of every name, and does not write CREATE
	// SCHEMA, so the output goes into the current schema of whatever loads it.
	// Tables with the same name in different schemas will have the same name in
	// the output. Do not use it with create_public_schema.
	no_schema bool
}

// output_name is the name of an object as the output has it.
fn (o DumpOptions) output_name(name Identifier) Identifier {
	return if o.no_schema {
		Identifier{
			...name
			schema_name: ''
		}
	} else {
		name
	}
}

// output_sql is the SQL of the name of an object as the output has it.
fn (o DumpOptions) output_sql(name Identifier) string {
	// A local, because -autofree does not free a call result that is a
	// receiver.
	output := o.output_name(name)
	return output.storage_sql()
}

// output_foreign_key is a FOREIGN KEY as the output has it.
fn (o DumpOptions) output_foreign_key(key ForeignKey) ForeignKey {
	return ForeignKey{
		...key
		referenced_table: o.output_name(key.referenced_table)
	}
}

// output_definition is the definition of a table as the output has it. With
// no_schema, it removes the schema from a column name in a CHECK or a generated
// column (see without_qualifiers).
fn (o DumpOptions) output_definition(definition string, name Identifier) !string {
	if !o.no_schema {
		return definition
	}

	return without_qualifiers(definition, fn [name] (parts []string) int {
		return if parts.len >= 3 && parts[0] == name.schema_name && parts[1] == name.entity_name {
			1
		} else {
			0
		}
	})
}

// DumpPattern is a "schema.name" pattern for an object. Each part can have the
// wildcards of string.match_glob, and case is ignored. A schema that has no
// objects has no name to match, so only the schema part of a pattern can
// select it (see empty_schema_selected).
struct DumpPattern {
	schema string
	name   string
}

fn new_dump_pattern(pattern string) !DumpPattern {
	parts := pattern.to_upper().split('.')
	if parts.len != 2 || parts[0] == '' || parts[1] == '' {
		return error('${pattern}: must be in the form schema.name')
	}

	return DumpPattern{parts[0], parts[1]}
}

fn new_dump_patterns(patterns []string) ![]DumpPattern {
	mut result := []DumpPattern{}
	for pattern in patterns {
		result << new_dump_pattern(pattern)!
	}

	return result
}

fn (p DumpPattern) schema_matches(schema string) bool {
	return schema.to_upper().match_glob(p.schema)
}

fn (p DumpPattern) matches(schema string, name string) bool {
	return p.schema_matches(schema) && name.to_upper().match_glob(p.name)
}

// DumpFilter is the patterns of DumpOptions.
struct DumpFilter {
	include []DumpPattern
	exclude []DumpPattern
}

// selected is whether an object is in the output.
fn (f DumpFilter) selected(schema string, name string) bool {
	return f.include.any(it.matches(schema, name)) && !f.exclude.any(it.matches(schema, name))
}

// empty_schema_selected is whether a schema without any objects is in the
// output. It has no name to match, so only its schema counts, and an exclude
// has to be for all of the schema.
fn (f DumpFilter) empty_schema_selected(schema string) bool {
	return f.include.any(it.schema_matches(schema))
		&& !f.exclude.any(it.name == '*' && it.schema_matches(schema))
}

// DumpSchema is the objects of a schema, ordered by name.
struct DumpSchema {
	schema Schema
	// collations are by name. They come before the tables, which can use
	// them.
	collations []CollationObject
	sequences  []Sequence
	tables     []Table
	// indexes are the indexes of the tables, by table name and then index name.
	// They do not include the index of a UNIQUE constraint or of a DEFERRABLE
	// PRIMARY KEY, because the CREATE TABLE makes it (see
	// is_constraint_index). An index is in the output with its table.
	indexes []Index
	// views are by name. They are in the output after everything else (see
	// view_dump_order).
	views []View
	// functions are the SQL functions, by name. They are in the output before
	// the views (see function_dump_order), or before the tables if a table
	// calls one of them.
	functions []SqlFunction
}

// DumpTable is a table in the output, and the FOREIGN KEYs that are part of its
// CREATE TABLE (see is_inline_foreign_key).
struct DumpTable {
	table        Table
	foreign_keys []ForeignKey
}

// dump_all_pattern includes every object (see DumpOptions.include).
const dump_all_pattern = ['*.*']

// dump_order puts tables (which are by name) in an order where each table comes
// after the tables that its FOREIGN KEYs reference. Thus, the output inserts a
// row after the rows that it references. Other tables keep their order. When
// each of the remaining tables references another one of them (a cycle), the
// first of them is next.
//
// It uses indexes, and not a list of the remaining tables, because -autofree
// does not free the lists that map() makes in a loop.
fn dump_order(tables []Table) []Table {
	mut ids := []string{cap: tables.len}
	for i in 0 .. tables.len {
		ids << tables[i].name.storage_id()
	}
	mut done := []bool{len: tables.len}
	mut ordered := []Table{cap: tables.len}
	for _ in 0 .. tables.len {
		mut next := -1
		mut first := -1
		for i in 0 .. tables.len {
			if done[i] {
				continue
			}
			if first < 0 {
				first = i
			}
			if !references_remaining(tables[i], i, ids, done) {
				next = i
				break
			}
		}
		if next < 0 {
			next = first
		}
		done[next] = true
		ordered << tables[next]
	}

	return ordered
}

// references_remaining is true if a FOREIGN KEY of table (at index i) references
// another table that is not done yet (see dump_order).
fn references_remaining(table Table, i int, ids []string, done []bool) bool {
	for k in 0 .. table.foreign_keys.len {
		referenced := table.foreign_keys[k].referenced_table.storage_id()
		for j in 0 .. ids.len {
			if j != i && !done[j] && ids[j] == referenced {
				return true
			}
		}
	}

	return false
}

// is_inline_foreign_key is whether a FOREIGN KEY of table can be part of its
// CREATE TABLE. written has the tables (by storage_id) that come before it in
// the output, and the referenced table must be one of them.
//
// The rows of a table that references itself can come out in any order, so a
// row can reference a row after it. Thus, that FOREIGN KEY can be part of the
// CREATE TABLE only when there are no rows (schema_only).
fn (s DumpSchema) is_inline_foreign_key(table Table, key ForeignKey, written map[string]bool, schema_only bool) bool {
	referenced := key.referenced_table.storage_id()
	if referenced == table.name.storage_id() {
		return schema_only
	}

	return referenced in written
}

// table_indexes are the indexes of a table, by name.
fn (s DumpSchema) table_indexes(table Table) []Index {
	return s.indexes.filter(it.table_name.entity_name == table.name.entity_name)
}

// matches is whether a pattern selects anything in the schema.
fn (s DumpSchema) matches(pattern DumpPattern) bool {
	names := s.names()

	return names.any(pattern.matches(s.schema.name, it))
		|| (names.len == 0 && pattern.schema_matches(s.schema.name))
}

// selected is whether the selection selects anything in the schema. It is a
// function, because -autofree does not free a local of a for-in loop.
fn (s DumpSchema) selected(selection DumpFilter) bool {
	names := s.names()

	return names.any(selection.selected(s.schema.name, it))
		|| (names.len == 0 && selection.empty_schema_selected(s.schema.name))
}

// names is the name of each object.
fn (s DumpSchema) names() []string {
	mut names := s.collations.map(it.name.entity_name)
	for i in 0 .. s.sequences.len {
		names << s.sequences[i].name.entity_name
	}
	// Indexes, because -autofree does not free the copy of each table, or a
	// map() result that is pushed.
	for i in 0 .. s.tables.len {
		names << s.tables[i].name.entity_name
		for j in 0 .. s.tables[i].foreign_keys.len {
			names << s.tables[i].foreign_keys[j].name
		}
	}
	for i in 0 .. s.views.len {
		names << s.views[i].name.entity_name
	}
	for i in 0 .. s.functions.len {
		names << s.functions[i].name.entity_name
	}

	return names
}

// dump writes the schemas, collations, sequences, tables, rows, indexes,
// foreign keys, functions and views of the current catalog as SQL. To load the output into a new database,
// run each statement from split_statements. A pattern of include that does not
// match anything is an error. dump cannot include INFORMATION_SCHEMA or VSQL.
pub fn (mut conn Connection) dump(mut w io.Writer, options DumpOptions) ! {
	conn.dump_objects(mut w, options)!
}

fn (mut conn Connection) dump_objects(mut w io.Writer, options DumpOptions) ! {
	if options.data_only && options.schema_only {
		return error('data_only and schema_only cannot be used together')
	}
	if options.no_schema && options.create_public_schema {
		return error('no_schema and create_public_schema cannot be used together')
	}
	mut catalog := conn.catalog()
	// Virtual schemas and tables are not in the output. Locals and loops,
	// because -autofree does not free a call result that is the receiver of a
	// call. It also does not free the result of filter() in a variable
	// (https://github.com/vlang/v/issues/33831).
	all_schemas := catalog.schemas()!
	mut schemas := []Schema{}
	for i in 0 .. all_schemas.len {
		if !all_schemas[i].is_virtual {
			schemas << all_schemas[i]
		}
	}

	for pattern in options.include {
		// A local, because -autofree does not free the result of to_upper
		// when all_before reads it.
		upper := pattern.to_upper()
		schema_name := upper.all_before('.')
		if schema_name in system_schema_names {
			return error('${pattern}: ${schema_name} cannot be included')
		}
	}
	// Locals, because -autofree does not free an array literal that is an
	// argument.
	include := new_dump_patterns(if options.include.len == 0 {
		dump_all_pattern
	} else {
		options.include
	})!
	exclude := new_dump_patterns(options.exclude)!
	selection := DumpFilter{
		include: include
		exclude: exclude
	}

	// To make the output the same each time, the objects are in the order of
	// their names (not of the printed names, which can have quotes). The rows
	// are in the order that a SELECT * returns them.
	schemas.sort_with_compare(fn (a &Schema, b &Schema) int {
		return a.name.compare(b.name)
	})

	// dump reads the objects first, so that a bad pattern does not write a part
	// of the output.
	mut objects := []DumpSchema{}
	for schema in schemas {
		mut collations := catalog.storage.collations.values().filter(it.name.schema_name == schema.name)
		collations.sort_with_compare(fn (a &CollationObject, b &CollationObject) int {
			return a.name.entity_name.compare(b.name.entity_name)
		})
		mut sequences := catalog.sequences(schema.name)!
		sequences.sort_with_compare(fn (a &Sequence, b &Sequence) int {
			return a.name.entity_name.compare(b.name.entity_name)
		})

		all_tables := catalog.schema_tables(schema.name)!
		// The capacity, so that the list never grows (-autofree does not free
		// the buffer that it outgrows).
		mut tables := []Table{cap: all_tables.len}
		for i in 0 .. all_tables.len {
			if !all_tables[i].is_virtual {
				tables << all_tables[i]
			}
		}
		tables.sort_with_compare(fn (a &Table, b &Table) int {
			return a.name.entity_name.compare(b.name.entity_name)
		})
		schema_indexes := catalog.indexes(schema.name)!
		mut indexes := []Index{}
		for table in tables {
			for index in schema_indexes {
				if index.table_name.entity_name == table.name.entity_name
					&& !table.is_constraint_index(index) {
					indexes << index
				}
			}
		}
		all_views := catalog.storage.all_views()!.values()
		mut views := []View{}
		for i in 0 .. all_views.len {
			if all_views[i].name.schema_name == schema.name {
				views << all_views[i]
			}
		}
		views.sort_with_compare(fn (a &View, b &View) int {
			return a.name.entity_name.compare(b.name.entity_name)
		})
		functions := catalog.storage.all_sql_functions(catalog.catalog_name)!.filter(it.name.schema_name == schema.name)
		objects << DumpSchema{schema, collations, sequences, tables, indexes, views, functions}
	}

	for pattern in options.include {
		parsed := new_dump_pattern(pattern)!
		if !objects.any(it.matches(parsed)) {
			return error('${pattern}: does not match anything')
		}
	}

	if options.compat != .vsql {
		return conn.dump_compat(mut w, objects, selection, options)
	}

	if options.transaction {
		write_line(mut w, 'START TRANSACTION;\n')!
	}

	// A FOREIGN KEY is part of the CREATE TABLE when it can be (see
	// is_inline_foreign_key), so the tables come after the tables that they
	// reference (see dump_order). The output adds the other FOREIGN KEYs after
	// all of the tables and rows, because each one references one of these:
	// - A table that comes after it (also in a schema that comes after it).
	// - A row that can come after it in the same table.
	// - A table that is not in the output.
	mut written := map[string]bool{}
	mut dump_tables := [][]DumpTable{}
	mut inline_keys := map[string]bool{}
	for object in objects {
		// The capacity, so that the lists never grow (-autofree does not free
		// the buffer that a list outgrows).
		mut tables := []DumpTable{cap: object.tables.len}
		mut selected := []Table{cap: object.tables.len}
		for i in 0 .. object.tables.len {
			if selection.selected(object.schema.name, object.tables[i].name.entity_name) {
				selected << object.tables[i]
			}
		}
		ordered := dump_order(selected)
		for table in ordered {
			written[table.name.storage_id()] = true
			mut keys := []ForeignKey{}
			for key in table.foreign_keys {
				if !options.data_only && selection.selected(object.schema.name, key.name)
					&& object.is_inline_foreign_key(table, key, written, options.schema_only) {
					keys << key
					inline_keys[table.name.storage_id() + '.' + key.name] = true
				}
			}
			tables << DumpTable{table, keys}
		}
		dump_tables << tables
	}

	mut foreign_keys := []string{}

	// The functions usually come after the tables. But if a CHECK constraint or
	// a generated column calls a function, all of the functions (which cannot
	// read a table) must come before the tables. A function can call a function
	// of a different schema, so then all of the schemas come before the
	// functions.
	functions := selected_functions(objects, selection, options.data_only)
	mut functions_first := false
	if functions.len > 0 {
		mut routine_ids := []string{cap: functions.len}
		for i in 0 .. functions.len {
			routine_ids << functions[i].routine_id()
		}
		for i in 0 .. dump_tables.len {
			for j in 0 .. dump_tables[i].len {
				routines := conn.table_routines(dump_tables[i][j].table)
				functions_first = functions_first || routines.any(it in routine_ids)
			}
		}
	}
	if functions_first {
		for object in objects {
			write_schema(mut w, object, selection, options)!
		}
		write_functions(mut w, functions, options)!
		write_line(mut w, '')!
	}

	for i, object in objects {
		schema := object.schema
		if !functions_first {
			write_schema(mut w, object, selection, options)!
		}

		mut sequences := []Sequence{}
		for j in 0 .. object.sequences.len {
			if selection.selected(schema.name, object.sequences[j].name.entity_name) {
				sequences << object.sequences[j]
			}
		}
		for sequence_index in 0 .. sequences.len {
			// Borrowed, because -autofree does not free the copy of a loop
			// variable that a struct update uses.
			sequence := unsafe { &sequences[sequence_index] }
			if !options.data_only {
				// Locals, because -autofree does not free a struct literal or a
				// call result in an interpolation. The assignment frees the name
				// that it replaces.
				mut output := own_value(*sequence)
				output.name = options.output_name(sequence.name)
				text := output.str()
				write_line(mut w, '${text}\n')!
			}
			if options.schema_only {
				continue
			}

			// The output keeps START WITH for RESTART, so it sets the current
			// position (if it moved) with another statement. A used sequence
			// returns its last value again, so that it is still used (which is
			// important for ALTER SEQUENCE, see Sequence.unused).
			name := options.output_sql(sequence.name)
			if sequence.unused {
				next_value := sequence.next_value() or { sequence.start_value }
				if next_value != sequence.start_value {
					write_line(mut w, 'ALTER SEQUENCE ${name} RESTART WITH ${next_value};\n')!
				}
			} else {
				write_line(mut w, 'ALTER SEQUENCE ${name} RESTART WITH ${sequence.current_value};')!
				write_line(mut w, 'SELECT NEXT VALUE FOR ${name} FROM (VALUES 1) AS t;\n')!
			}
		}

		// A foreign key is selected separately from its table.
		for table in object.tables {
			name := options.output_sql(table.name)
			for key in table.foreign_keys {
				if !options.data_only && selection.selected(schema.name, key.name)
					&& table.name.storage_id() + '.' + key.name !in inline_keys {
					// A local, because -autofree does not free a call result
					// in an interpolation.
					output_key := options.output_foreign_key(key)
					foreign_keys << 'ALTER TABLE ${name} ADD CONSTRAINT ${delimit_identifier(key.name)} ${output_key};'
				}
			}
		}

		for dump_table in dump_tables[i] {
			table := dump_table.table
			indexes := object.table_indexes(table)
			if !options.data_only {
				// A column in a CHECK or generation expression can have only
				// the table name as its qualifier. That name refers to the
				// table only when the schema of the table is the current schema
				// at the CREATE TABLE.
				is_schema_needed := !options.no_schema
					&& table.name.schema_name != default_schema_name
					&& (table.check_constraints.len > 0 || table.columns.any(it.generated != none))
				if is_schema_needed {
					// The value of SET SCHEMA is an identifier, so the output
					// delimits it to keep its case.
					delimited := '"' + table.name.schema_name.replace('"', '""') + '"'
					// A local, because -autofree does not free a call result that
					// is a receiver.
					schema_value := new_varchar_value(delimited)
					literal := schema_value.literal()
					write_line(mut w, 'SET SCHEMA ${literal};')!
				}
				// Locals, because -autofree does not free a call result that
				// is an argument or a receiver. The assignments free the name
				// and the FOREIGN KEYs that they replace.
				mut output_table := table.clone()
				output_table.name = options.output_name(table.name)
				// A loop, because -autofree copies each result of a map.
				mut foreign_keys_out := []ForeignKey{cap: dump_table.foreign_keys.len}
				for key_index in 0 .. dump_table.foreign_keys.len {
					output_key := options.output_foreign_key(dump_table.foreign_keys[key_index])
					foreign_keys_out << output_key
				}
				output_table.foreign_keys = foreign_keys_out
				table_text := output_table.str()
				definition := without_catalog_qualifiers(table_text)!
				output := options.output_definition(definition, table.name)!
				write_line(mut w, output + '\n')!
				if is_schema_needed {
					write_line(mut w, "SET SCHEMA '${default_schema_name}';\n")!
				}
			}
			if options.schema_only {
				if write_indexes(mut w, indexes, options)! {
					write_line(mut w, '')!
				}
				continue
			}

			name := options.output_sql(table.name)
			// The INSERT cannot have a generated column. The new database
			// calculates it again from the other columns.
			mut column_names := []string{}
			for col in table.columns {
				if col.generated == none {
					column_names << col.name.sub_entity_name
				}
			}
			// A local, because -autofree does not free the result of map when
			// join reads it.
			mut delimited := column_names.map(delimit_identifier(it))
			columns := delimited.join(', ')
			$if autofree {
				unsafe { delimited.free() }
			}

			// An INSERT can put a value into a GENERATED ALWAYS identity column
			// only with OVERRIDING SYSTEM VALUE.
			identity_column := table.identity_column()
			mut overriding := ''
			if column := identity_column {
				if (column.identity or { IdentityColumn{} }).always {
					overriding = ' OVERRIDING SYSTEM VALUE'
				}
			}

			table_sql := table.name.storage_sql()
			query := 'SELECT * FROM ${table_sql}'
			result := conn.query(query)!
			for row in result {
				// When all of the columns are generated, there are no values to
				// insert.
				if column_names.len == 0 {
					write_line(mut w, 'INSERT INTO ${name} DEFAULT VALUES;')!
					continue
				}

				// The capacity, so that the array never grows (-autofree does
				// not free the buffer that it outgrows).
				mut data := []string{cap: column_names.len}
				for col in column_names {
					value := row.get(col)!
					data << value.dump_literal()
				}

				// A local, because -autofree does not free a call result in an
				// interpolation.
				values := data.join(', ')
				write_line(mut w, 'INSERT INTO ${name} (${columns})${overriding} VALUES (${values});')!
			}

			// The indexes come after the rows, so that the new database builds
			// each index one time.
			if !options.data_only {
				write_indexes(mut w, indexes, options)!
			}

			// The INSERTs do not move the sequence of the identity column, so
			// the output restarts it at the value of the next row. A sequence
			// at its limit (without CYCLE) has no next value. Thus, the output
			// restarts it at its last value, which is the nearest value.
			if column := identity_column {
				next_value, has_moved := catalog.identity_position(table)!
				if has_moved {
					write_line(mut w, 'ALTER TABLE ${name} ALTER COLUMN ${delimit_identifier(column.name.sub_entity_name)} RESTART WITH ${next_value};')!
				}
			}

			write_line(mut w, '')!
		}
	}

	for foreign_key in foreign_keys {
		write_line(mut w, foreign_key)!
	}

	// The functions (if they are not first) and then the views come after
	// everything else, because a view can read any table and call any function
	// (and a table cannot read a view).
	last_functions := if functions_first { []SqlFunction{} } else { functions }
	views := if options.data_only { []View{} } else { selected_views(objects, selection) }
	if (last_functions.len > 0 || views.len > 0) && foreign_keys.len > 0 {
		write_line(mut w, '')!
	}
	write_functions(mut w, last_functions, options)!
	// Locals, because -autofree does not free a struct literal or a call
	// result that is a receiver. Each field, because a struct update of an
	// element does not copy it.
	for i in 0 .. views.len {
		output_view := View{
			name:         options.output_name(views[i].name)
			columns:      views[i].columns.clone()
			query:        views[i].query.clone()
			check_option: views[i].check_option.clone()
			tid:          views[i].tid
		}
		data := output_view.bytes()
		text := data.bytestr()
		line := text + ';'
		write_line(mut w, line)!
	}

	if options.transaction {
		if foreign_keys.len > 0 || last_functions.len > 0 || views.len > 0 {
			write_line(mut w, '')!
		}
		write_line(mut w, 'COMMIT;')!
	}
}

// write_schema writes the CREATE SCHEMA and the collations of a schema, if they
// are in the output.
fn write_schema(mut w io.Writer, object DumpSchema, selection DumpFilter, options DumpOptions) ! {
	schema := object.schema
	// The output does not have "CREATE SCHEMA PUBLIC;", because every
	// catalog has PUBLIC, and the statement would fail. For other
	// databases, create_public_schema adds it.
	if !options.data_only && !options.no_schema
		&& (schema.name != 'PUBLIC' || options.create_public_schema)
		&& object.selected(selection) {
		write_line(mut w, '${schema}\n')!
	}

	for collation in object.collations.filter(selection.selected(schema.name, it.name.entity_name)) {
		if !options.data_only {
			collation_bytes := collation.bytes()
			text := collation_bytes.bytestr()
			write_line(mut w, '${text};\n')!
		}
	}
}

fn write_functions(mut w io.Writer, functions []SqlFunction, options DumpOptions) ! {
	for function in functions {
		// Locals, because -autofree does not free a call result that is a
		// receiver. The struct update frees the name that it replaces.
		copy := own_value(function)
		output := SqlFunction{
			...copy
			name: options.output_name(function.name)
		}
		output_bytes := output.bytes()
		text := output_bytes.bytestr()
		write_line(mut w, '${text};')!
	}
}

// selected_functions are the SQL functions of the output, in the order of
// function_dump_order. The output has no functions if it has only the data.
fn selected_functions(objects []DumpSchema, selection DumpFilter, data_only bool) []SqlFunction {
	if data_only {
		return []
	}
	mut functions := []SqlFunction{}
	for object in objects {
		// A loop, because -autofree does not free the result of filter that is
		// appended.
		for function in object.functions {
			if selection.selected(object.schema.name, function.name.entity_name) {
				functions << function
			}
		}
	}

	return function_dump_order(functions)
}

// function_dump_order puts functions in an order where each function comes
// after the functions that its body calls, the same as view_dump_order.
fn function_dump_order(functions []SqlFunction) []SqlFunction {
	// Locals, because -autofree does not free a call result that is an argument.
	names := functions.map(it.name.entity_name)
	bodies := functions.map(it.body)
	order := dump_order_by_names(names, bodies)

	return order.map(functions[it])
}

// selected_views are the views of the output, in the order of view_dump_order.
fn selected_views(objects []DumpSchema, selection DumpFilter) []View {
	mut views := []View{}
	for object in objects {
		for view in object.views {
			if selection.selected(object.schema.name, view.name.entity_name) {
				views << view
			}
		}
	}

	return view_dump_order(views)
}

// view_dump_order puts views in an order where each view comes after the views
// that its query reads (see dump_order_by_names).
fn view_dump_order(views []View) []View {
	// Locals, because -autofree does not free the result of map that is an
	// argument.
	names := views.map(it.name.entity_name)
	queries := views.map(it.query)
	order := dump_order_by_names(names, queries)

	return order.map(views[it])
}

// dump_order_by_names returns the positions of objects (each with a name and
// the SQL of its definition) in an order where each object comes after the
// objects that it uses. Other objects keep their order. An object uses another
// object if its SQL has a name that is the same as the name of the other
// object. The name can refer to a different object, but then only the order
// changes. When each of the remaining objects uses another one of them, the
// first of them is next.
fn dump_order_by_names(object_names []string, texts []string) []int {
	mut names := [][]string{}
	for text in texts {
		mut text_names := []string{}
		// The SQL was tokenized when the object was created. A name that is a
		// non-reserved word (such as T) is the token of that word.
		for token in tokenize(text) or { []Token{} } {
			match token.token {
				token_literal_identifier {
					name := token.identifier(text)
					text_names << if name.starts_with('"') {
						name[1..name.len - 1]
					} else {
						name.to_upper()
					}
				}
				token_literal_string, token_literal_binary {}
				else {
					text_names << token.string_value()
				}
			}
		}
		names << text_names
	}

	mut remaining := []int{len: object_names.len, init: index}
	mut ordered := []int{}
	for remaining.len > 0 {
		mut next := 0
		for i, object_index in remaining {
			if !remaining.any(it != object_index && object_names[it] in names[object_index]) {
				next = i
				break
			}
		}
		ordered << remaining[next]
		remaining.delete(next)
	}

	return ordered
}

// write_indexes writes the CREATE INDEX of each index, and returns true if
// there were any.
fn write_indexes(mut w io.Writer, indexes []Index, options DumpOptions) !bool {
	// Indexes, because -autofree does not free the copy of each index.
	for i in 0 .. indexes.len {
		// Locals, because -autofree does not free a struct literal that is a
		// receiver, or a call result that is an argument of a call with "!".
		output := Index{
			...indexes[i]
			table_name: options.output_name(indexes[i].table_name)
		}
		text := output.str()
		write_line(mut w, text)!
	}

	return indexes.len > 0
}

fn write_line(mut w io.Writer, line string) ! {
	bytes := '${line}\n'.bytes()
	w.write(bytes)!
}

// dump_literal returns v as an SQL literal that gives the same value when the
// dump is loaded. A character string that is not in NFC cannot be a literal,
// because the value of a literal is normalized (ISO/IEC 9075-2:2023, 5.3,
// General Rules, 2). It is an expression of literals that are each in NFC
// instead, and REPLACE, which does not normalize its result (see
// concatenate_strings).
fn (v Value) dump_literal() string {
	if v.is_null || v.typ.typ !in [.is_varchar, .is_character, .is_clob] {
		return v.literal()
	}
	s := v.string_value()
	if is_normalized_nfc(s) {
		return v.literal()
	}

	return exact_string_expression(s)
}

// exact_string_expression returns an SQL expression that evaluates to s, which
// is not in NFC. Each part of s replaces a sentinel that follows the expression
// of the parts before it. REPLACE does not normalize its result, so the
// expression is exactly s.
fn exact_string_expression(s string) string {
	parts := exact_parts(s)
	sentinel_literal := sql_string_literal(nfc_sentinel(s))

	mut expr := parts[0]
	for part in parts[1..] {
		expr = 'REPLACE(${expr} || ${sentinel_literal}, ${sentinel_literal}, ${part})'
	}

	return expr
}

// exact_parts are the SQL expressions of the parts of s, which are each exactly
// the value that they evaluate to. A part is a literal when it is in NFC, since
// a literal is normalized when it is read (see dump_literal). A character that
// is not in NFC on its own is CHR of its code point instead, because a function
// does not normalize its result.
fn exact_parts(s string) []string {
	mut parts := []string{}
	for group in nfc_groups(s) {
		if is_normalized_nfc(group) {
			parts << sql_string_literal(group)
			continue
		}
		for r in group.runes() {
			parts << if is_normalized_nfc(r.str()) {
				sql_string_literal(r.str())
			} else {
				'CHR(${int(r)})'
			}
		}
	}

	return parts
}

// nfc_groups splits s into the longest parts that are each in NFC, where it can.
// A part can be not in NFC when its first character is not. Each part has at
// least one character.
fn nfc_groups(s string) []string {
	mut groups := []string{}
	mut group := ''
	for r in s.runes() {
		if group != '' && !is_normalized_nfc(group + r.str()) {
			groups << group
			group = ''
		}
		group += r.str()
	}
	groups << group

	return groups
}

// nfc_sentinel returns a string that is not in s for the REPLACE of
// exact_string_expression. It is a printable ASCII character when it can be, so
// that the dump is readable, and a private use character otherwise. The
// character must not be in s at all, because the sentinel follows a prefix of
// s, and that prefix can end with it. None of them compose with anything or are
// reordered, so a concatenation with it does not change it.
fn nfc_sentinel(s string) string {
	for c in '~!#%&*+-./:;<=>?@^_|'.bytes() {
		candidate := c.ascii_str()
		if !s.contains(candidate) {
			return candidate
		}
	}
	// One character that is not in s is not in any prefix of s either, so no
	// occurrence of it starts in s.
	mut c := rune(0xE000)
	for s.contains(c.str()) {
		c = rune(c + 1)
	}

	return c.str()
}

// split_statements splits a SQL script into its statements, which semicolons
// separate. A semicolon inside a string, a delimited identifier or a comment
// does not end the statement. It returns the statements without the semicolon,
// and leaves out empty statements (also ones that are only comments).
pub fn split_statements(script string) []string {
	mut statements, rest := split_terminated_statements(script)
	if rest != '' {
		statements << rest.trim_space()
	}

	return statements
}

// split_terminated_statements is split_statements for statements that must end
// with a semicolon, such as a <direct SQL statement>. It returns the text after
// the last semicolon separately (as it is, so that you can append more text to
// it), or an empty string if that text is only white space and comments.
pub fn split_terminated_statements(script string) ([]string, string) {
	ranges, rest := statement_ranges(script)

	// A loop with a local, because -autofree does not free a slice that is a
	// receiver.
	mut statements := []string{cap: ranges.len}
	for range in ranges {
		text := script.substr(range.start, range.end)
		statements << text.trim_space()
	}

	// V requires each value of a multi-return to be a copy, not part of a parameter.
	return statements, if rest.first < 0 {
		''
	} else {
		script[rest.start..].clone()
	}
}

// StatementRange is where a statement is in a script.
pub struct StatementRange {
pub:
	// start is the position after the semicolon before the statement.
	start int
	// end is the position of the semicolon of the statement.
	end int
	// first is the position of the first thing that is not white space or a
	// comment.
	first int
}

// statement_ranges finds the statements of a script that end with a semicolon,
// and leaves out empty ones (also ones that are only comments). It returns the
// range of the text after the last semicolon separately. Its first is less than
// zero if there is nothing but white space and comments, possibly because more
// of the script is still to come.
pub fn statement_ranges(script string) ([]StatementRange, StatementRange) {
	mut ranges := []StatementRange{}
	mut start := 0
	mut first := -1
	mut quote := u8(0)
	mut comment_depth := 0
	mut i := 0
	for i < script.len {
		c := script[i]
		next := if i + 1 < script.len { script[i + 1] } else { u8(0) }
		if quote != 0 {
			// A doubled quote ('' or "") is read as two strings next to each
			// other. The end of the statement is the same in the two cases.
			if c == quote {
				quote = 0
			}
		} else if comment_depth > 0 {
			// A bracketed comment can have other bracketed comments in it, like
			// in skip_comment.
			if c == `/` && next == `*` {
				comment_depth++
				i++
			} else if c == `*` && next == `/` {
				comment_depth--
				i++
			}
		} else if c == `-` && next == `-` {
			for i < script.len && script[i] != `\n` {
				i++
			}
			continue
		} else if c == `/` && next == `*` {
			comment_depth = 1
			i++
		} else if c == `;` {
			if first >= 0 {
				ranges << StatementRange{start, i, first}
			}
			start = i + 1
			first = -1
		} else if !c.is_space() {
			if c == `'` || c == `"` {
				quote = c
			}
			if first < 0 {
				first = i
			}
		}
		i++
	}

	// A string or comment without an end is not complete, also when it is
	// empty.
	if first < 0 && comment_depth > 0 {
		first = start
	}

	return ranges, StatementRange{start, script.len, first}
}
