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
	if !o.no_schema {
		return name
	}

	return Identifier{
		...name
		schema_name: ''
	}
}

// output_foreign_key is a FOREIGN KEY as the output has it.
fn (o DumpOptions) output_foreign_key(key ForeignKey) ForeignKey {
	referenced_table := o.output_name(key.referenced_table)

	return ForeignKey{
		...key
		referenced_table: referenced_table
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
	// domains are by name. The output has the domains of all of the schemas
	// before the tables, which can use them.
	domains []Domain
	// distinct_types are by name. They come before the domains, the functions
	// and the tables, which can use them.
	distinct_types []DistinctType
	sequences      []Sequence
	tables         []Table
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
	// procedures are the SQL procedures, by name. They are in the output after
	// the views, because the body of a procedure can read a view.
	procedures []SqlProcedure
}

// DumpTable is a table in the output, and the FOREIGN KEYs that are part of its
// CREATE TABLE (see is_inline_foreign_key).
struct DumpTable {
	table        Table
	foreign_keys []ForeignKey
}

// dump_order puts tables (which are by name) in an order where each table comes
// after the tables that its FOREIGN KEYs reference. Thus, the output inserts a
// row after the rows that it references. Other tables keep their order. When
// each of the remaining tables references another one of them (a cycle), the
// first of them is next.
fn dump_order(tables []Table) []Table {
	mut remaining := tables.clone()
	mut ordered := []Table{}
	for remaining.len > 0 {
		ids := remaining.map(it.name.storage_id())
		mut next := 0
		for i, table in remaining {
			referenced := table.foreign_keys.map(it.referenced_table.storage_id())
			if !referenced.any(it != ids[i] && it in ids) {
				next = i
				break
			}
		}
		ordered << remaining[next]
		remaining.delete(next)
	}

	return ordered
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

// names is the name of each object.
fn (s DumpSchema) names() []string {
	mut names := s.collations.map(it.name.entity_name)
	names << s.domains.map(it.name.entity_name)
	names << s.distinct_types.map(it.name.entity_name)
	names << s.sequences.map(it.name.entity_name)
	for table in s.tables {
		names << table.name.entity_name
		names << table.foreign_keys.map(it.name)
	}
	names << s.views.map(it.name.entity_name)
	names << s.functions.map(it.name.entity_name)
	names << s.procedures.map(it.name.entity_name)

	return names
}

// dump writes the schemas, collations, sequences, tables, rows, indexes,
// foreign keys, functions and views of the current catalog as SQL. To load the
// output into a new database, run each statement from split_statements. A
// pattern of include that does not match anything is an error. dump cannot include INFORMATION_SCHEMA or VSQL.
pub fn (mut conn Connection) dump(mut w io.Writer, options DumpOptions) ! {
	if options.data_only && options.schema_only {
		return error('data_only and schema_only cannot be used together')
	}
	if options.no_schema && options.create_public_schema {
		return error('no_schema and create_public_schema cannot be used together')
	}
	mut catalog := conn.catalog()
	selection := options.filter()!
	// dump reads the objects first, so that a bad pattern does not write a part
	// of the output.
	objects := catalog.dump_schemas()!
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

	if !options.data_only {
		write_casts(mut w, catalog.storage)!
	}

	dump_tables, foreign_keys := order_tables(objects, selection, options)

	// The functions usually come after the tables. But if a CHECK constraint
	// (also of a domain) or a generated column calls a function, all of the
	// functions (which cannot read a table) must come before the tables. A
	// function can call a function of a different schema, so then all of the
	// schemas come before the functions.
	functions := selected_functions(objects, selection, options.data_only)
	distinct_types := selected_distinct_types(objects, selection, options.data_only)
	domains := selected_domains(objects, selection, options.data_only)
	// A cast that uses an SQL function comes after the function, but a function or a
	// CHECK can use the cast. Thus, the casts are in order with the functions.
	casts := selected_casts(catalog.storage, functions, distinct_types)
	mut functions_first := casts.len > 0
	if functions.len > 0 {
		routine_ids := functions.map(it.routine_id())
		for domain in domains {
			functions_first = functions_first || conn.table_routines(domain.value_table()).any(it in routine_ids)
		}
		for tables in dump_tables {
			for dump_table in tables {
				functions_first = functions_first || conn.table_routines(dump_table.table).any(it in routine_ids)
			}
		}
	}
	// A table can use a domain or a distinct type of a schema that comes after
	// it. Thus, if there are any, all of the schemas come first.
	schemas_first := functions_first || domains.len > 0 || distinct_types.len > 0
	if schemas_first {
		for object in objects {
			write_schema(mut w, catalog.storage, object, selection, options)!
		}
	}
	for typ in distinct_types {
		write_line(mut w, '${DistinctType{
			...typ
			name: options.output_name(typ.name)
		}}\n')!
	}
	first_functions := if functions_first { functions } else { []SqlFunction{} }
	conn.write_domains_and_functions(mut w, catalog, domains, first_functions, casts, options)!

	for i, object in objects {
		if !schemas_first {
			write_schema(mut w, catalog.storage, object, selection, options)!
		}
		for sequence in object.sequences {
			if selection.selected(object.schema.name, sequence.name.entity_name) {
				write_sequence(mut w, catalog.storage, sequence, options)!
			}
		}
		for dump_table in dump_tables[i] {
			conn.write_table(mut w, dump_table, object.table_indexes(dump_table.table), selection,
				options)!
		}
	}

	for foreign_key in foreign_keys {
		write_line(mut w, foreign_key)!
	}

	// The functions (if they are not first) and then the views come after
	// everything else, because a view can read any table and call any function
	// (and a table cannot read a view). The procedures come after the views,
	// because their bodies can read them.
	last_functions := if functions_first { []SqlFunction{} } else { functions }
	views := if options.data_only { []View{} } else { selected_views(objects, selection) }
	procedures := selected_procedures(objects, selection, options.data_only)
	if (last_functions.len > 0 || views.len > 0 || procedures.len > 0) && foreign_keys.len > 0 {
		write_line(mut w, '')!
	}
	write_functions(mut w, catalog.storage, last_functions, options)!
	for view in views {
		write_view(mut w, catalog.storage, view, options)!
	}
	for procedure in procedures {
		write_line(mut w, SqlProcedure{
			...procedure
			name: options.output_name(procedure.name)
		}.bytes().bytestr() + ';')!
	}

	if options.transaction {
		if foreign_keys.len > 0 || last_functions.len > 0 || views.len > 0 || procedures.len > 0 {
			write_line(mut w, '')!
		}
		write_line(mut w, 'COMMIT;')!
	}
}

// filter is the objects that the include and exclude patterns select.
fn (o DumpOptions) filter() !DumpFilter {
	for pattern in o.include {
		upper := pattern.to_upper()
		schema_name := upper.all_before('.')
		if schema_name in system_schema_names {
			return error('${pattern}: ${schema_name} cannot be included')
		}
	}
	mut included := o.include.clone()
	if included.len == 0 {
		included << '*.*'
	}
	include := new_dump_patterns(included)!
	exclude := new_dump_patterns(o.exclude)!

	return DumpFilter{include, exclude}
}

// dump_schemas reads the objects of each schema. Virtual schemas and tables are
// not in the output.
fn (mut conn CatalogConnection) dump_schemas() ![]DumpSchema {
	mut schemas := conn.schemas()!.filter(!it.is_virtual)

	// To make the output the same each time, the objects are in the order of
	// their names (not of the printed names, which can have quotes). The rows
	// are in the order that a SELECT * returns them.
	schemas.sort_with_compare(fn (a &Schema, b &Schema) int {
		return a.name.compare(b.name)
	})

	mut objects := []DumpSchema{cap: schemas.len}
	for schema in schemas {
		objects << conn.dump_schema(schema)!
	}

	return objects
}

// dump_schema reads the objects of one schema.
fn (mut conn CatalogConnection) dump_schema(schema Schema) !DumpSchema {
	mut collations := conn.storage.collations.values().filter(it.name.schema_name == schema.name)
	collations.sort_with_compare(fn (a &CollationObject, b &CollationObject) int {
		return a.name.entity_name.compare(b.name.entity_name)
	})
	mut domains := conn.storage.domains.values().filter(it.name.schema_name == schema.name)
	domains.sort_with_compare(fn (a &Domain, b &Domain) int {
		return a.name.entity_name.compare(b.name.entity_name)
	})
	mut distinct_types := conn.storage.distinct_types.values().filter(it.name.schema_name == schema.name)
	distinct_types.sort_with_compare(fn (a &DistinctType, b &DistinctType) int {
		return a.name.entity_name.compare(b.name.entity_name)
	})
	mut sequences := conn.sequences(schema.name)!
	sequences.sort_with_compare(fn (a &Sequence, b &Sequence) int {
		return a.name.entity_name.compare(b.name.entity_name)
	})

	mut tables := conn.schema_tables(schema.name)!.filter(!it.is_virtual)
	tables.sort_with_compare(fn (a &Table, b &Table) int {
		return a.name.entity_name.compare(b.name.entity_name)
	})
	schema_indexes := conn.indexes(schema.name)!
	mut indexes := []Index{}
	for table in tables {
		for index in schema_indexes {
			if index.table_name.entity_name == table.name.entity_name
				&& !table.is_constraint_index(index) {
				indexes << index
			}
		}
	}
	mut views := conn.storage.all_views()!.values().filter(it.name.schema_name == schema.name)
	views.sort_with_compare(fn (a &View, b &View) int {
		return a.name.entity_name.compare(b.name.entity_name)
	})
	functions := conn.storage.all_sql_functions(conn.catalog_name)!.filter(it.name.schema_name == schema.name)
	procedures := conn.storage.all_sql_procedures(conn.catalog_name)!.filter(it.name.schema_name == schema.name)

	return DumpSchema{schema, collations, domains, distinct_types, sequences, tables, indexes, views, functions, procedures}
}

// order_tables returns the tables of the output for each schema of objects. It
// also returns the statements that add the other FOREIGN KEYs, which are not part
// of a CREATE TABLE.
//
// A FOREIGN KEY is part of the CREATE TABLE when it can be (see
// is_inline_foreign_key), so the tables come after the tables that they
// reference (see dump_order). The output adds the other FOREIGN KEYs after
// all of the tables and rows, because each one references one of these:
// - A table that comes after it (also in a schema that comes after it).
// - A row that can come after it in the same table.
// - A table that is not in the output.
fn order_tables(objects []DumpSchema, selection DumpFilter, options DumpOptions) ([][]DumpTable, []string) {
	mut written := map[string]bool{}
	mut dump_tables := [][]DumpTable{}
	mut inline_keys := map[string]bool{}
	for object in objects {
		mut tables := []DumpTable{}
		for table in dump_order(object.tables.filter(selection.selected(object.schema.name,
			it.name.entity_name))) {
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
	for object in objects {
		// A foreign key is selected separately from its table.
		for table in object.tables {
			name := options.output_name(table.name).storage_sql()
			for key in table.foreign_keys {
				if !options.data_only && selection.selected(object.schema.name, key.name)
					&& table.name.storage_id() + '.' + key.name !in inline_keys {
					output := options.output_foreign_key(key)
					foreign_keys << 'ALTER TABLE ${name} ADD CONSTRAINT ${delimit_identifier(key.name)} ${output};'
				}
			}
		}
	}

	return dump_tables, foreign_keys
}

// write_casts writes the CREATE CAST of each cast that is independent (see
// selected_casts for the other casts). A cast is not in a schema (see
// UserDefinedCast), so a filter cannot select it. It is in every schema dump
// (also with a filter), because a dump without it would not restore the database.
fn write_casts(mut w io.Writer, storage &Storage) ! {
	mut casts := storage.casts.values().filter(it.is_independent())
	casts.sort_with_compare(fn (a &UserDefinedCast, b &UserDefinedCast) int {
		order := a.source.str().compare(b.source.str())
		if order != 0 {
			return order
		}

		return a.target.str().compare(b.target.str())
	})
	for cast in casts {
		write_line(mut w, '${cast}\n')!
	}
}

// write_sequence writes the CREATE SEQUENCE of a sequence, and the statements
// that set its position.
fn write_sequence(mut w io.Writer, storage &Storage, sequence Sequence, options DumpOptions) ! {
	name := options.output_name(sequence.name).storage_sql()
	if !options.data_only {
		comment := storage.object_comment(sequence_object_key(sequence.name), sequence.tid)!
		write_sql_comment(mut w, comment)!
		output_name := options.output_name(sequence.name)
		output := Sequence{
			...sequence
			name: output_name
		}
		write_line(mut w, output.str() + '\n')!
		write_object_comment(mut w, 'SEQUENCE', name, comment)!
	}
	if options.schema_only {
		return
	}

	// The output keeps START WITH for RESTART, so it sets the current
	// position (if it moved) with another statement. A used sequence
	// returns its last value again, so that it is still used (which is
	// important for ALTER SEQUENCE, see Sequence.unused).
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

// write_table writes the CREATE TABLE, the rows and the indexes of a table.
fn (mut conn Connection) write_table(mut w io.Writer, dump_table DumpTable, indexes []Index, selection DumpFilter, options DumpOptions) ! {
	mut catalog := conn.catalog()
	table := dump_table.table
	if !options.data_only {
		write_table_definition(mut w, catalog.storage, dump_table, selection, options)!
	}
	if options.schema_only {
		if write_indexes(mut w, indexes, options, catalog.storage)! {
			write_line(mut w, '')!
		}
		return
	}

	conn.write_rows(mut w, table, options)!
	// The indexes come after the rows, so that the new database builds each
	// index one time.
	if !options.data_only {
		write_indexes(mut w, indexes, options, catalog.storage)!
	}
	catalog.write_identity_position(mut w, table, options)!
	write_line(mut w, '')!
}

// write_table_definition writes the CREATE TABLE of a table, and its comments.
fn write_table_definition(mut w io.Writer, storage &Storage, dump_table DumpTable, selection DumpFilter, options DumpOptions) ! {
	table := dump_table.table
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
		write_line(mut w, 'SET SCHEMA ${new_varchar_value(delimited).literal()};')!
	}
	comments := storage.table_comments(table)!
	output_name := options.output_name(table.name)
	check_constraints := table.own_check_constraints(storage.domains, selection)!
	output := Table{
		...table
		name:              output_name
		columns:           table.columns.map(options.output_column(it, selection))
		check_constraints: check_constraints
		foreign_keys:      dump_table.foreign_keys.map(options.output_foreign_key(it))
	}
	text := without_catalog_qualifiers(output.str())!
	definition := options.output_definition(text, table.name)!
	write_line(mut w, with_sql_comments(definition, table, comments) + '\n')!
	if is_schema_needed {
		write_line(mut w, "SET SCHEMA '${default_schema_name}';\n")!
	}
	write_comments(mut w, table, comments, options)!
}

// write_rows writes an INSERT for each row of a table.
fn (mut conn Connection) write_rows(mut w io.Writer, table Table, options DumpOptions) ! {
	name := options.output_name(table.name).storage_sql()
	// The INSERT cannot have a generated column. The new database
	// calculates it again from the other columns.
	mut column_names := []string{}
	for col in table.columns {
		if col.generated == none {
			column_names << col.name.sub_entity_name
		}
	}
	columns := column_names.map(delimit_identifier(it)).join(', ')

	// An INSERT can put a value into a GENERATED ALWAYS identity column
	// only with OVERRIDING SYSTEM VALUE.
	mut overriding := ''
	if column := table.identity_column() {
		if (column.identity or { &IdentityColumn{} }).always {
			overriding = ' OVERRIDING SYSTEM VALUE'
		}
	}

	for row in conn.query('SELECT * FROM ${table.name.storage_sql()}')! {
		// When all of the columns are generated, there are no values to
		// insert.
		if column_names.len == 0 {
			write_line(mut w, 'INSERT INTO ${name} DEFAULT VALUES;')!
			continue
		}

		mut data := []string{}
		for col in column_names {
			data << (row.get(col)!).dump_literal()
		}

		write_line(mut w, 'INSERT INTO ${name} (${columns})${overriding} VALUES (${data.join(', ')});')!
	}
}

// write_identity_position writes the statement that sets the position of the
// identity column of a table, if it has one that moved.
fn (mut conn CatalogConnection) write_identity_position(mut w io.Writer, table Table, options DumpOptions) ! {
	// The INSERTs do not move the sequence of the identity column, so
	// the output restarts it at the value of the next row. A sequence
	// at its limit (without CYCLE) has no next value. Thus, the output
	// restarts it at its last value, which is the nearest value.
	if column := table.identity_column() {
		sequence := conn.identity_sequence(table)!
		mut next_value := sequence.current_value
		if next := sequence.next() {
			next_value = next.current_value
		}
		if !sequence.unused || next_value != sequence.start_value {
			name := options.output_name(table.name).storage_sql()
			write_line(mut w, 'ALTER TABLE ${name} ALTER COLUMN ${delimit_identifier(column.name.sub_entity_name)} RESTART WITH ${next_value};')!
		}
	}
}

// write_view writes the CREATE VIEW of a view, and its comment.
fn write_view(mut w io.Writer, storage &Storage, view View, options DumpOptions) ! {
	comment := storage.object_comment(view_object_key(view.name), view.tid)!
	write_sql_comment(mut w, comment)!
	output_name := options.output_name(view.name)
	output := View{
		...view
		name: output_name
	}
	write_line(mut w, output.bytes().bytestr() + ';')!
	write_object_comment(mut w, 'VIEW', output_name.storage_sql(), comment)!
}

// write_schema writes the CREATE SCHEMA and the collations of a schema, and
// their comments, if they are in the output.
fn write_schema(mut w io.Writer, storage &Storage, object DumpSchema, selection DumpFilter, options DumpOptions) ! {
	schema := object.schema
	names := object.names()
	schema_comment := storage.object_comment(schema_object_key(schema.name), schema.tid)!
	// The output does not have "CREATE SCHEMA PUBLIC;", because every
	// catalog has PUBLIC, and the statement would fail. For other
	// databases, create_public_schema adds it.
	if !options.data_only && !options.no_schema
		&& (schema.name != 'PUBLIC' || options.create_public_schema)
		&& (names.any(selection.selected(schema.name, it))
			|| (names.len == 0 && selection.empty_schema_selected(schema.name))) {
		write_sql_comment(mut w, schema_comment)!
		write_line(mut w, '${schema}\n')!
	}
	if !options.data_only && !options.no_schema {
		write_object_comment(mut w, 'SCHEMA', delimit_identifier(schema.name), schema_comment)!
	}

	for collation in object.collations.filter(selection.selected(schema.name, it.name.entity_name)) {
		if !options.data_only {
			comment := storage.object_comment(collation_object_key(collation.name), collation.tid)!
			write_sql_comment(mut w, comment)!
			write_line(mut w, '${collation.bytes().bytestr()};\n')!
			write_object_comment(mut w, 'COLLATION', options.output_name(collation.name).storage_sql(),
				comment)!
		}
	}
}

// write_domains_and_functions writes the domains, the functions and the casts in an
// order where each one comes after the objects that it uses (see
// dump_order_by_names). A CHECK of a domain can call a function, and the body
// of a function can have a CAST to a domain. Both can also use a user-defined
// cast. A cast has no name in the SQL of the object that uses it. Thus, the text
// for the order also has the name of each cast as an identifier.
fn (mut conn Connection) write_domains_and_functions(mut w io.Writer, catalog &CatalogConnection, domains []Domain, functions []SqlFunction, casts []UserDefinedCast, options DumpOptions) ! {
	storage := catalog.storage
	mut names := domains.map(it.name.entity_name)
	names << functions.map(it.name.entity_name)
	names << casts.map(cast_dump_name(cast_name(it)))
	mut texts := []string{}
	for domain in domains {
		usage := conn.table_usage(domain.value_table())
		texts << domain.bytes().bytestr() + cast_dump_text(usage.casts)
	}
	for function in functions {
		usage := conn.sql_function_usage(catalog.catalog_name, function) or { ViewUsage{} }
		texts << function.body + cast_dump_text(usage.casts)
	}
	texts << casts.map(it.function_name.storage_sql())
	order := dump_order_by_names(names, texts)
	for i, position in order {
		if position >= domains.len + functions.len {
			cast := casts[position - domains.len - functions.len]
			write_line(mut w, '${UserDefinedCast{
				...cast
				source:        options.output_type(cast.source)
				target:        options.output_type(cast.target)
				function_name: options.output_name(cast.function_name)
			}}\n')!
			continue
		}
		if position < domains.len {
			domain := domains[position]
			output_domain := Domain{
				...domain
				name: options.output_name(domain.name)
			}
			write_line(mut w, '${output_domain}\n')!
			continue
		}
		write_functions(mut w, storage, [functions[position - domains.len]], options)!
		// An empty line is after the last function before a domain or a table.
		if i + 1 == order.len || order[i + 1] < domains.len
			|| order[i + 1] >= domains.len + functions.len {
			write_line(mut w, '')!
		}
	}
}

// cast_dump_name is the name of a cast for dump_order_by_names. If it is also the
// name of a different object, only the order can change.
fn cast_dump_name(name string) string {
	return 'CAST ' + name.replace('"', "'")
}

// cast_dump_text is the SQL that contains the names of the casts for
// dump_order_by_names.
fn cast_dump_text(casts []string) string {
	return casts.map(' "${cast_dump_name(it)}"').join('')
}

// is_independent is true if the cast does not use a distinct type or an SQL
// function. Thus it can come before all of the other objects of a dump.
fn (c UserDefinedCast) is_independent() bool {
	return !c.source.is_distinct() && !c.target.is_distinct()
		&& c.function_name.schema_name in ['', vsql_schema_name]
}

// selected_casts are the casts that are not independent, in the order of their
// names. A cast is in the output only if its function and its distinct types are.
// Thus, the output has no casts if it has only the data.
fn selected_casts(storage &Storage, functions []SqlFunction, distinct_types []DistinctType) []UserDefinedCast {
	routines := functions.map(it.routine_id())
	types := distinct_types.map(it.name.storage_id())
	mut casts := storage.casts.values().filter(fn [routines, types] (c UserDefinedCast) bool {
		return !c.is_independent() && c.routine_id() in routines
			&& (!c.source.is_distinct() || c.source.distinct_name().storage_id() in types)
			&& (!c.target.is_distinct() || c.target.distinct_name().storage_id() in types)
	})
	casts.sort_with_compare(fn (a &UserDefinedCast, b &UserDefinedCast) int {
		return cast_name(a).compare(cast_name(b))
	})

	return casts
}

// selected_domains are the domains of the output. The output has no domains if
// it has only the data.
fn selected_domains(objects []DumpSchema, selection DumpFilter, data_only bool) []Domain {
	if data_only {
		return []
	}
	mut domains := []Domain{}
	for object in objects {
		domains << object.domains.filter(selection.selected(object.schema.name, it.name.entity_name))
	}

	return domains
}

// selected_distinct_types is selected_domains for the distinct types.
fn selected_distinct_types(objects []DumpSchema, selection DumpFilter, data_only bool) []DistinctType {
	if data_only {
		return []
	}
	mut types := []DistinctType{}
	for object in objects {
		types << object.distinct_types.filter(selection.selected(object.schema.name, it.name.entity_name))
	}

	return types
}

// output_type is a type with the name of its distinct type as the output has it.
fn (o DumpOptions) output_type(typ Type) Type {
	if !typ.is_distinct() {
		return typ
	}

	return DistinctType{
		name: o.output_name(typ.distinct_name())
		typ:  typ
	}.data_type()
}

// output_column is a column as the output has it. If the output does not have
// the domain of the column, the column has the type of the domain. If it does
// not have the distinct type of the column, the column has the source type.
fn (o DumpOptions) output_column(column Column, selection DumpFilter) Column {
	name := column.domain_name
	distinct_name := column.typ.distinct_name()

	typ := if !column.typ.is_distinct() {
		column.typ
	} else if selection.selected(distinct_name.schema_name, distinct_name.entity_name) {
		o.output_type(column.typ)
	} else {
		column.typ.source_type()
	}
	domain_name := if name.entity_name != ''
		&& selection.selected(name.schema_name, name.entity_name) {
		o.output_name(name)
	} else {
		Identifier{}
	}

	return Column{
		...column
		typ:         typ
		domain_name: domain_name
	}
}

// own_check_constraints are the CHECK constraints of the table that the output
// must have. If the output has the domain of a column, the table gets the
// constraints of that domain again. Thus, they are not in the result.
fn (t Table) own_check_constraints(domains map[string]Domain, selection DumpFilter) ![]CheckConstraintDefinition {
	mut table := t
	mut used := map[string]bool{}
	for column in t.columns {
		name := column.domain_name
		id := name.storage_id()
		if name.entity_name == '' || id in used
			|| !selection.selected(name.schema_name, name.entity_name) {
			continue
		}
		used[id] = true
		domain := domains[id] or { Domain{} }
		table.check_constraints = table.checks_without_domain(domain)!
	}

	return table.check_constraints
}

fn write_functions(mut w io.Writer, storage &Storage, functions []SqlFunction, options DumpOptions) ! {
	for function in functions {
		comment := storage.object_comment(sql_function_object_key(function.name), function.tid)!
		write_sql_comment(mut w, comment)!
		output_name := options.output_name(function.name)
		output := SqlFunction{
			...function
			name: output_name
		}
		write_line(mut w, output.bytes().bytestr() + ';')!
		write_object_comment(mut w, 'FUNCTION', options.output_name(function.name).storage_sql(),
			comment)!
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
		functions << object.functions.filter(selection.selected(object.schema.name, it.name.entity_name))
	}

	return function_dump_order(functions)
}

// function_dump_order puts functions in an order where each function comes
// after the functions that its body calls, the same as view_dump_order.
fn function_dump_order(functions []SqlFunction) []SqlFunction {
	order := dump_order_by_names(functions.map(it.name.entity_name), functions.map(it.body))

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

// selected_procedures are the SQL procedures of the output, by schema and then
// by name. A procedure cannot use a different procedure. The output has no
// procedures if it has only the data.
fn selected_procedures(objects []DumpSchema, selection DumpFilter, data_only bool) []SqlProcedure {
	if data_only {
		return []
	}
	mut procedures := []SqlProcedure{}
	for object in objects {
		procedures << object.procedures.filter(selection.selected(object.schema.name, it.name.entity_name))
	}

	return procedures
}

// view_dump_order puts views in an order where each view comes after the views
// that its query reads (see dump_order_by_names).
fn view_dump_order(views []View) []View {
	order := dump_order_by_names(views.map(it.name.entity_name), views.map(it.query))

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
fn write_indexes(mut w io.Writer, indexes []Index, options DumpOptions, storage &Storage) !bool {
	for index in indexes {
		comment := storage.object_comment(index_object_key(index.table_id, index.id), index.tid)!
		write_sql_comment(mut w, comment)!
		output_table := options.output_name(index.table_name)
		output := Index{
			...index
			table_name: output_table
		}
		write_line(mut w, output.str())!
		write_object_comment(mut w, 'INDEX', options.output_name(index.name).storage_sql(),
			comment)!
	}

	return indexes.len > 0
}

// with_sql_comments returns definition (the CREATE TABLE of table, which has
// each column on its own line) with the comments as SQL comments. The comment
// of the table is before the CREATE TABLE, and the comment of a column is
// before the column. Thus, a person who reads or copies the CREATE TABLE has the
// comments with it. The SQL comments do nothing when the dump is loaded
// (write_comments writes the statements that set the comments). An SQL comment
// ends at the new line, so a comment that has more than one line is written on
// one line (see compat_comment).
fn with_sql_comments(definition string, table Table, comments map[string]string) string {
	if comments.len == 0 {
		return definition
	}
	mut lines := []string{}
	for i, line in definition.split('\n') {
		if i == 0 {
			if comment := comments[''] {
				lines << compat_comment(comment)
			}
		} else if i <= table.columns.len {
			name := table.columns[i - 1].name.sub_entity_name
			// The check of the name makes sure that the SQL comment is never
			// before a different line.
			if comment := comments[name] {
				if line.starts_with('  ${delimit_identifier(name)} ') {
					lines << '  ${compat_comment(comment)}'
				}
			}
		}
		lines << line
	}

	return lines.join('\n')
}

// write_comments writes a COMMENT for the comment of the table, and for the
// comment of each of its columns, in the order of the columns. comments are
// by the name of the column (see table_comments).
fn write_comments(mut w io.Writer, table Table, comments map[string]string, options DumpOptions) ! {
	if comments.len == 0 {
		return
	}
	name := options.output_name(table.name).storage_sql()
	if comment := comments[''] {
		write_line(mut w, 'COMMENT ON TABLE ${name} IS ${sql_string_literal(comment)};')!
	}
	for column in table.columns {
		column_name := column.name.sub_entity_name
		if comment := comments[column_name] {
			write_line(mut w, 'COMMENT ON COLUMN ${name}.${delimit_identifier(column_name)} IS ${sql_string_literal(comment)};')!
		}
	}
	write_line(mut w, '')!
}

// write_sql_comment writes the comment of an object as an SQL comment on one
// line, before the CREATE of the object (see with_sql_comments). It writes
// nothing when the object has no comment.
fn write_sql_comment(mut w io.Writer, comment string) ! {
	if comment != '' {
		write_line(mut w, compat_comment(comment))!
	}
}

// write_object_comment writes the COMMENT of an object that is not a table or
// a column, after the CREATE of the object. name is the name of the object as
// SQL. It writes nothing when the object has no comment.
fn write_object_comment(mut w io.Writer, object_type string, name string, comment string) ! {
	if comment != '' {
		write_line(mut w, 'COMMENT ON ${object_type} ${name} IS ${sql_string_literal(comment)};\n')!
	}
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
	if v.typ.is_distinct() {
		// The assignment to the column converts the value to the distinct type.
		return v.source_expression(v.source_value().dump_literal())
	}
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

	return ranges.map(script[it.start..it.end].trim_space()), if rest.first < 0 {
		''
	} else {
		script[rest.start..]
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
