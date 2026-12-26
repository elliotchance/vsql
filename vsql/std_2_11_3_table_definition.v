module vsql

import strings
import time

// ISO/IEC 9075-2:2023, 11.3, <table definition>
//
// This file contains CREATE TABLE.
//
// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.8.5, Base tables and their components
// ISO/IEC 9075-1:2023, 4.8.5.1, Base tables
// ISO/IEC 9075-2:2023, 4.17, Tables

type TableElement = CheckConstraintDefinition
	| Column
	| LikeClause
	| NotNullConstraint
	| ReferentialConstraintDefinition
	| UniqueConstraintDefinition

// max_columns is the maximum number of columns in a table.
const max_columns = 1600

// A TableDefinition has either table_elements (a <table element list>) or
// as_subquery (an <as subquery clause>).
struct TableDefinition {
	table_name Identifier
mut:
	table_elements []TableElement
	as_subquery    ?AsSubqueryClause
	if_not_exists  bool // V103-01, a table that already exists is not an error
	// is_virtual is a CREATE VIRTUAL TABLE (V005-01), which can only register a
	// virtual table (see Connection.create_virtual_table).
	is_virtual bool
}

// AsSubqueryClause is an <as subquery clause>. It defines the columns of the
// table from the columns of a query (and can give them the names in columns).
// When with_data is true, it also inserts the rows of the query.
struct AsSubqueryClause {
	columns   []Identifier
	query     QueryExpression
	with_data bool
}

// LikeClause is a <like clause> in a <table element list>. CREATE TABLE
// replaces it with the columns of a different table (see
// TableDefinition.with_like_columns).
struct LikeClause {
	table_name Identifier
	options    []LikeOption
}

// LikeOption is an INCLUDING (included is true) or EXCLUDING of IDENTITY,
// DEFAULTS or GENERATED in the <like options> of a <like clause>.
struct LikeOption {
	name     string
	included bool
}

// included returns true if the <like options> have INCLUDING with the option
// (IDENTITY, DEFAULTS or GENERATED). The default is EXCLUDING. Each option can
// be in the SQL only one time.
//
// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 9.b.iv.1, 9.b.iv.2, 9.b.iv.3 and 9.b.iv.4
fn (l LikeClause) included(name string) !bool {
	mut included := false
	mut found := false
	for option in l.options {
		if option.name == name {
			if found {
				return sqlstate_42601('LIKE ${l.table_name} has more than one ${name} option')
			}
			found = true
			included = option.included
		}
	}

	return included
}

fn (s TableDefinition) columns() Columns {
	mut columns := []Column{}
	for c in s.table_elements {
		if c is Column {
			columns << c
		}
	}

	return columns
}

// check_limits returns an error if the table has too many columns, or a column
// has a type that is too large. Like check_data_type, vsql does not use it when
// it reads a table definition from the file.
fn (s TableDefinition) check_limits(table_name Identifier) ! {
	columns := s.columns()
	if columns.len > max_columns {
		return sqlstate_54000('table ${table_name} has ${columns.len} columns, but the maximum is ${max_columns}')
	}

	for column in columns {
		check_data_type(column.typ)!
	}
}

fn (stmt TableDefinition) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	if stmt.is_virtual {
		return virtual_table_not_a_statement()
	}

	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	msg := if stmt.create(mut conn)! { 'CREATE TABLE 1' } else { 'CREATE TABLE 0' }

	return new_result_msg(msg, elapsed_parse, t.elapsed())
}

// create creates the table and returns true, or false if it already exists with
// IF NOT EXISTS. The caller must have the write connection open.
fn (stmt TableDefinition) create(mut conn Connection) !bool {
	result := stmt.create_table(mut conn, false, [])!
	// A local, because -autofree does not free result when the return uses a
	// field of it.
	created := result.created

	return created
}

// CreatedTable is the result of create_table. It is a struct, because
// -autofree does not free the values of a multiple return.
struct CreatedTable {
	created bool
	table   Table
}

// create_table creates the table (see create) and also returns the table. When
// defer_foreign_keys is true, the file gets the table without its foreign keys.
// But the foreign keys get names (which cannot be in reserved_names), and the
// returned table has them. Thus, the caller can add them when the tables that
// they reference exist (see SchemaDefinition.create_elements).
fn (stmt TableDefinition) create_table(mut conn Connection, defer_foreign_keys bool, reserved_names []string) !CreatedTable {
	table_name := conn.resolve_schema_identifier(stmt.table_name)!
	check_writable_schema(table_name)!
	mut catalog := conn.catalog_for(table_name)
	// A local, because -autofree does not free a call result that is an
	// argument (or the left side of in).
	storage_id := table_name.storage_id()
	if storage_id in catalog.storage.tables || catalog.storage.is_view(storage_id)!
		|| storage_id in catalog.virtual_tables {
		// The table does not change, and vsql does not compare it with this
		// definition. vsql also does not check the definition.
		if stmt.if_not_exists {
			return CreatedTable{}
		}

		// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 7
		return sqlstate_42p07_table(table_name) // duplicate table
	}

	// as_table_elements and with_like_columns return a deep copy of a
	// definition that they do not change (see with_table_elements). AS
	// replaces the <table element list>, so a definition has either AS or
	// LIKE.
	//
	// Each definition is a local, because -autofree does not free the result
	// of "call()!" when it calls a method of it.
	// The columns of a character string type without a character set have
	// the DEFAULT CHARACTER SET of the schema.
	// The nodes of the columns of a LIKE.
	// The table shares them (see Storage.definition_boxes).
	like_boxes := catalog.storage.table_definition_boxes()
	schema_stmt := stmt.with_schema_character_set(catalog.storage.schemas[table_name.schema_name].character_set)
	if schema_stmt.as_subquery != none {
		elements := schema_stmt.as_table_elements(mut conn)!
		return elements.create_defined_table(mut conn, stmt, table_name, mut catalog,
			defer_foreign_keys, reserved_names)
	}
	if schema_stmt.table_elements.any(it is LikeClause) {
		definition := schema_stmt.with_like_columns(mut conn, table_name, like_boxes)!
		return definition.create_defined_table(mut conn, stmt, table_name, mut catalog,
			defer_foreign_keys, reserved_names)
	}
	return schema_stmt.create_defined_table(mut conn, stmt, table_name, mut catalog, defer_foreign_keys,
		reserved_names)
}

// create_defined_table is create_table for the definition of stmt, which has
// the columns of AS and LIKE.
fn (definition TableDefinition) create_defined_table(mut conn Connection, stmt TableDefinition, table_name Identifier, mut catalog CatalogConnection, defer_foreign_keys bool, reserved_names []string) !CreatedTable {
	definition.check_limits(table_name)!
	mut table := definition.table(table_name, 0)!
	// -autofree does not free table when one of the checks fails.
	complete_new_table(mut conn, mut table, mut catalog, defer_foreign_keys, reserved_names) or {
		$if autofree {
			unsafe { table.free() }
		}
		return err
	}

	// Storage.create_table copies the table that it keeps.
	catalog.storage.create_table(table, defer_foreign_keys)!

	// WITH DATA inserts the rows of the query into the new table.
	//
	// ISO/IEC 9075-2:2023, 11.3, <table definition>, General Rules, 10
	if as_subquery := stmt.as_subquery {
		if as_subquery.with_data {
			// A local, because -autofree does not always free a map literal that
			// is an argument (as_table_elements leaked it).
			empty_params := map[string]Value{}
			// A copy of table_name, because -autofree does not free a variable
			// that one branch moves (https://github.com/vlang/v/issues/33765).
			// A local, because -autofree does not free a struct literal that is
			// a receiver.
			// It has a copy of the query, because -autofree shares the field of
			// as_subquery and then frees it with insert
			// (https://github.com/vlang/v/issues/36011).
			insert := InsertStatement{
				table_name: table_name.clone()
				query:      own_value(as_subquery.query)
			}
			insert.insert(mut conn, empty_params)!
		}
	}

	return CreatedTable{
		created: true
		table:   table
	}
}

// complete_new_table names the constraints of a new table, resolves its
// generated columns and foreign keys, and checks its defaults and CHECK
// constraints (see create_table).
fn complete_new_table(mut conn Connection, mut table Table, mut catalog CatalogConnection, defer_foreign_keys bool, reserved_names []string) ! {
	mut other_names := catalog.storage.schema_constraint_names(table.name)
	// Copies, because << of a list does not copy the strings, and the caller
	// frees reserved_names.
	for i in 0 .. reserved_names.len {
		other_names << reserved_names[i].clone()
	}
	// A local, because -autofree does not free a call result that is an
	// argument of a call with "!".
	index_names := catalog.storage.schema_index_names(table.name)!
	table.name_constraints(other_names, index_names)!
	resolve_generated_columns(mut conn, mut table, 0)!
	if !defer_foreign_keys {
		resolve_foreign_keys(mut conn, mut table)!
	}
	for column in table.columns {
		check_default_clause(mut conn, column)!
	}
	check_new_check_constraints(mut conn, table, 0)!
}

// with_schema_character_set returns the definition with character_set as the
// character set of each column with a character string type that does not
// have one. character_set is the default character set of the schema of the
// table, as Type.character_set has it. This is only for a column with a data
// type. A column of an <as subquery clause> or a <like clause> gets the type
// of a different column, so it comes after this.
//
// ISO/IEC 9075-2:2023, 11.4, <column definition>, Syntax Rules, 15.b
fn (stmt TableDefinition) with_schema_character_set(character_set string) TableDefinition {
	if character_set == '' {
		return own_value(stmt)
	}

	mut elements := []TableElement{}
	for element in stmt.table_elements {
		if element is Column {
			if element.typ.typ.is_string() && element.typ.character_set == '' {
				elements << TableElement(Column{
					...element
					typ: Type{
						...element.typ
						character_set: character_set
					}
				})
				continue
			}
		}
		elements << element
	}

	return stmt.with_table_elements(elements)
}

// with_table_elements is a deep copy of stmt with elements. It is not a struct
// update of stmt, and these functions do not return stmt. With -autofree, the
// result would share the fields of stmt, and both are freed.
fn (stmt TableDefinition) with_table_elements(elements []TableElement) TableDefinition {
	mut result := stmt.without_as_subquery(elements)
	if as_subquery := stmt.as_subquery {
		// A copy, because -autofree does not copy the value of an if guard.
		result.as_subquery = own_value(as_subquery)
	}
	return result
}

// without_as_subquery is with_table_elements, but the result does not have the
// <as subquery clause>.
fn (stmt TableDefinition) without_as_subquery(elements []TableElement) TableDefinition {
	return TableDefinition{
		table_name:     stmt.table_name
		table_elements: elements
		if_not_exists:  stmt.if_not_exists
		is_virtual:     stmt.is_virtual
	}
}

// as_table_elements returns the definition with the columns of its <as subquery
// clause> as a <table element list>. Each column has the name (unless the
// <column name list> gives one), type and nullability of a column of the
// query, but nothing else, such as a default. A definition that already has a
// <table element list> is returned as it is.
//
// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 10
fn (stmt TableDefinition) as_table_elements(mut conn Connection) !TableDefinition {
	// A deep copy, because -autofree frees as_subquery, and a plain copy
	// shares the fields of stmt.
	as_subquery := own_value(stmt.as_subquery or { return own_value(stmt) })

	// The table is not a range variable in the query, so the query cannot
	// refer to the table (which does not exist yet). vsql plans the query
	// without parameters, because the query cannot use them.
	//
	// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 4 and 16
	// A local, because -autofree does not always free a map literal that
	// is an argument (as_table_elements leaked it).
	empty_params := map[string]Value{}
	plan := create_plan(as_subquery.query, empty_params, mut conn) or {
		if err is SQLState42P02 {
			message := 'parameter ${err.parameter_name} cannot be used in CREATE TABLE'
			drop_error(err)
			return sqlstate_42601(message)
		}
		return err
	}
	query_columns := plan_columns(plan.operations)

	// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 10.e
	if as_subquery.columns.len > 0 && as_subquery.columns.len != query_columns.len {
		return sqlstate_42601('CREATE TABLE has ${as_subquery.columns.len} column names, but the query has ${query_columns.len} columns')
	}

	// Two columns with the same name are an error of table, the same as for a
	// <table element list>.
	//
	// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 10.b, 10.d and 10.f.i
	mut elements := []TableElement{}
	for i, column in query_columns {
		name := if as_subquery.columns.len > 0 {
			as_subquery.columns[i].sub_entity_name.clone()
		} else if column.unnamed {
			return sqlstate_42601('column ${i + 1} of the query needs a name, or a column name list is needed')
		} else {
			column.name.sub_entity_name.clone()
		}
		// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 10.f.ii, 10.f.iii, 10.f.iv and 10.g
		elements << Column{
			name:     Identifier{
				sub_entity_name: name
			}
			typ:      column.typ
			not_null: column.not_null
		}
	}

	return stmt.without_as_subquery(elements)
}

// with_like_columns returns the definition with the columns of the table of
// each <like clause>, in the position of the <like clause>. Each column gets
// the name, type and nullability of its column. INCLUDING IDENTITY, INCLUDING
// DEFAULTS and INCLUDING GENERATED also copy the identity, the default and the
// generation expression. vsql does not copy the constraints of the table, other
// than NOT NULL.
//
// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 9.b
fn (stmt TableDefinition) with_like_columns(mut conn Connection, table_name Identifier, boxes &AstBoxes) !TableDefinition {
	mut elements := []TableElement{}
	for element in stmt.table_elements {
		if element is LikeClause {
			// The table can be any table, also a table of the
			// INFORMATION_SCHEMA.
			like_table := conn.like_table(element.table_name)!
			include_identity := element.included('IDENTITY')!
			include_defaults := element.included('DEFAULTS')!
			include_generated := element.included('GENERATED')!

			// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 9.b.ii
			if like_table.is_virtual && element.options.len > 0 {
				return sqlstate_42601('LIKE ${element.table_name} cannot have options, because it is a view')
			}

			for column in like_table.columns {
				// The column is made once from its parts, because -autofree does
				// not free the old value of a variable that is assigned.
				//
				// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 9.b.iv.5
				mut identity_column := ?IdentityColumn(none)
				if identity := column.identity {
					if include_identity {
						identity_column = IdentityColumn{
							always:  identity.always
							options: [
								SequenceGeneratorOption(SequenceGeneratorStartWithOption{new_bigint_value(identity.sequence.start_value)}),
								SequenceGeneratorIncrementByOption{new_bigint_value(identity.sequence.increment_by)},
								SequenceGeneratorMinvalueOption{new_bigint_value(identity.sequence.min_value)},
								SequenceGeneratorMaxvalueOption{new_bigint_value(identity.sequence.max_value)},
								SequenceGeneratorCycleOption{identity.sequence.cycle},
							]
						}
					}
				}

				// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 9.b.iv.6
				mut generated_clause := ?&GenerationClause(none)
				if generated := column.generated {
					if include_generated {
						generated_clause = like_generated_column(table_name, generated.text, boxes)!.generated
					}
				}

				// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 9.b.iv.7
				mut default_option := ?&DefaultOption(none)
				mut default_text := ''
				if default_value := column.default_value {
					if include_defaults {
						default_option = default_value
						default_text = column.default_text
					}
				}

				// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 9.b.iii and 9.b.v
				new_column := Column{
					name:          Identifier{
						sub_entity_name: column.name.sub_entity_name
					}
					typ:           column.typ
					not_null:      column.not_null
					default_value: default_option
					default_text:  default_text
					identity:      identity_column
					generated:     generated_clause
				}

				elements << new_column
			}
		} else {
			elements << element
		}
	}

	return stmt.with_table_elements(elements)
}

// like_generated_column returns a column with the generation clause of a column
// that a <like clause> with INCLUDING GENERATED copies. A column reference in
// the expression can refer only to a column of the table that the
// <like clause> copies. Thus, each column reference loses its qualifier,
// which makes it a column of the new table. vsql parses the expression again in
// a definition of the new table (table_name), as when it reads it from the
// file.
//
// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 9.b.iv.6.A and 9.b.iv.6.B
fn like_generated_column(table_name Identifier, text string, boxes &AstBoxes) !Column {
	tokens := tokenize(text)!
	// A builder, and a local for each part, because -autofree does not free
	// the old value of "+=", or a slice that is an argument.
	mut sb := strings.new_builder(text.len)
	mut from := 0
	for i, token in tokens {
		// A name with a period after it is the qualifier of the name after the
		// period. A name can also be a key word, such as T or PUBLIC. A number
		// can also have a period after it (such as "1.e5"), but then the period
		// is part of the number.
		if token.token != token_literal_number && i + 2 < tokens.len
			&& tokens[i + 1].token == token_operator_period {
			part := text[from..token.start]
			sb.write_string(part)
			from = tokens[i + 2].start
		}
	}
	rest := text[from..]
	sb.write_string(rest)
	new_text := sb.str()
	storage_name := table_name.storage_sql()
	sql := 'CREATE TABLE ${storage_name} (c INTEGER GENERATED ALWAYS AS ${new_text})'
	sql_bytes := sql.bytes()
	stmt := parse_definition_boxes(sql_bytes, boxes)!

	return (stmt as TableDefinition).table_elements[0] as Column
}

// like_table returns the table of a <like clause>, which can also be a virtual
// table.
fn (mut conn Connection) like_table(name Identifier) !Table {
	table_name := conn.resolve_table_identifier(name, true)!
	catalog := conn.catalog_for(table_name)
	id := table_name.storage_id()
	if table := catalog.storage.find_table(id) {
		return table
	}

	// resolve_table_identifier found it, so it is a virtual table.
	// A reference, because -autofree frees a copy, and the catalog owns the
	// virtual table.
	virtual_table := unsafe { &catalog.virtual_tables[id] }

	return virtual_table.table()
}

// table checks the definition and returns the table that it describes. vsql
// also uses it when it reads a table definition from the file. A constraint
// that does not have a <constraint name definition> has an empty name (see
// Table.name_constraints).
fn (stmt TableDefinition) table(table_name Identifier, tid u64) !Table {
	// The table elements must have one or more columns. Table constraints
	// alone are not sufficient.
	//
	// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 9.a
	if !stmt.table_elements.any(it is Column) {
		return sqlstate_42601_table('a table must have at least one column', table_name)
	}

	mut columns := []Column{}
	mut primary_key := []string{}
	// A copy, because -autofree frees the string on an error only if the
	// variable has an owned value from the start.
	mut primary_key_name := ''.clone()
	mut primary_key_characteristics := ConstraintCharacteristics{}
	mut deferrable_not_nulls := map[string]ConstraintCharacteristics{}
	mut not_null_names := map[string]string{}
	mut check_constraints := []CheckConstraintDefinition{}
	mut unique_constraints := []UniqueConstraint{}
	mut foreign_keys := []ForeignKey{}
	mut column_names := map[string]bool{}
	// A pointer to each element, because -autofree does not free a copy of it
	// (from "for x in" or an index) at the end of each iteration.
	for e in 0 .. stmt.table_elements.len {
		table_element := unsafe { &stmt.table_elements[e] }
		match table_element {
			Column {
				if table_element.name.sub_entity_name in column_names {
					return sqlstate_42601_table('column ${table_element.name.sub_entity_name} is defined more than once', table_name)
				}
				column_names[table_element.name.sub_entity_name] = true

				// A table can have at most one identity column (also for ADD
				// COLUMN), which is implicitly NOT NULL.
				//
				// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 15
				// ISO/IEC 9075-2:2023, 11.11, <add column definition>, Syntax Rules, 3
				// ISO/IEC 9075-2:2023, 11.4, <column definition>, Syntax Rules, 16
				if identity := table_element.identity {
					if has_identity_column(columns) {
						return sqlstate_42601_table('table ${table_name} has more than one identity column', table_name)
					}
					// The sequence needs the column without its identity.
					column := table_column(table_name, table_element, none)
					sequence := new_identity_sequence(column, identity.options)!
					// A local, because -autofree does not free a struct literal
					// that is an argument (table_column copies it).
					identity_column := IdentityColumn{
						always:   identity.always
						options:  identity.options
						sequence: sequence
					}
					columns << table_column(table_name, table_element, identity_column)
				} else {
					columns << table_column(table_name, table_element, none)
				}
			}
			CheckConstraintDefinition {
				// A local, because with "!" in an argument, the C for
				// table_element has the wrong type
				// (https://github.com/vlang/v/issues/35431).
				check_name := table_constraint_name(table_element.name, table_name)!
				check_constraints << named_check_constraint(table_element, check_name)
			}
			NotNullConstraint {
				if table_element.characteristics.is_deferrable() {
					deferrable_not_nulls[table_element.column] = table_element.characteristics.copy()
				}
				if table_element.name.entity_name == '' {
					continue
				}
				if not_null_names[table_element.column] != '' {
					return sqlstate_42601_table('column ${table_element.column} has more than one named NOT NULL', table_name)
				}
				not_null_names[table_element.column] = table_constraint_name(table_element.name,
					table_name)!
			}
			UniqueConstraintDefinition {
				// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, Syntax Rules, 9
				if table_element.is_primary_key && primary_key.len > 0 {
					return sqlstate_42601_table('only one PRIMARY KEY can be defined', table_name)
				}

				constraint := if table_element.is_primary_key { 'PRIMARY KEY' } else { 'UNIQUE' }
				mut unique_columns := []string{}
				for column in table_element.columns {
					if column.sub_entity_name in unique_columns {
						return sqlstate_42601_table('column ${column.sub_entity_name} appears more than once in ${constraint}', table_name)
					}

					// Each column must be a column of the table, and only once. A
					// column of any type can be in a PRIMARY KEY or UNIQUE,
					// because they can all be grouped.
					//
					// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, Syntax Rules, 1 and 6.a
					if !stmt.has_column(column.sub_entity_name) {
						return sqlstate_42703(table_name, column.sub_entity_name)
					}
					check_groupable_column(column.sub_entity_name, stmt.column_type(column.sub_entity_name),
						constraint)!
					unique_columns << column.sub_entity_name.clone()
				}

				name := table_constraint_name(table_element.name, table_name)!
				if table_element.is_primary_key {
					primary_key = unique_columns.clone()
					primary_key_name = name
					if table_element.characteristics.is_deferrable() {
						primary_key_characteristics = table_element.characteristics.copy()
					}
				} else {
					unique_constraints << UniqueConstraint{
						name:               name
						columns:            unique_columns
						characteristics:    table_element.characteristics.copy()
						nulls_not_distinct: table_element.nulls_not_distinct
					}
				}
			}
			LikeClause {
				// Replaced by with_like_columns.
			}
			ReferentialConstraintDefinition {
				// Each referencing column must be a column of the table, and only
				// once.
				//
				// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 8
				mut referencing_columns := []string{}
				for column in table_element.columns {
					if column.sub_entity_name in referencing_columns {
						return sqlstate_42601_table('column ${column.sub_entity_name} appears more than once in FOREIGN KEY', table_name)
					}
					if !stmt.has_column(column.sub_entity_name) {
						return sqlstate_42703(table_name, column.sub_entity_name)
					}
					check_groupable_column(column.sub_entity_name, stmt.column_type(column.sub_entity_name),
						'FOREIGN KEY')!
					referencing_columns << column.sub_entity_name.clone()
				}

				// A referenced column can be in the list only one time.
				// resolve_foreign_keys checks the other rules for the
				// referenced table and columns.
				//
				// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 4.a
				mut referenced_columns := []string{}
				for column in table_element.referenced_columns {
					if column.sub_entity_name in referenced_columns {
						return sqlstate_42601_table('column ${column.sub_entity_name} appears more than once in REFERENCES', table_name)
					}
					referenced_columns << column.sub_entity_name.clone()
				}

				// Copies, because -autofree frees foreign_keys at the end, which
				// must not free the statement.
				mut referenced_table := table_element.referenced_table.clone()
				if referenced_table.catalog_name == '' {
					unsafe {
						referenced_table.catalog_name = table_name.catalog_name.clone()
					}
				}
				foreign_keys << ForeignKey{
					name:               table_constraint_name(table_element.name, table_name)!
					columns:            referencing_columns
					referenced_table:   referenced_table
					referenced_columns: referenced_columns
					// SIMPLE is the same as no MATCH.
					//
					// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 1
					match_type:         if table_element.match_type == 'SIMPLE' {
						''
					} else {
						table_element.match_type.clone()
					}
					// NO ACTION is the same as no ON UPDATE or ON DELETE.
					//
					// ISO/IEC 9075-2:2023, 11.8, <referential constraint definition>, Syntax Rules, 12 and 13
					update_rule:        if table_element.update_rule == 'NO ACTION' {
						''
					} else {
						table_element.update_rule.clone()
					}
					delete_rule:        if table_element.delete_rule == 'NO ACTION' {
						''
					} else {
						table_element.delete_rule.clone()
					}
					characteristics:    table_element.characteristics.copy()
				}
			}
		}
	}

	// Each unique constraint must have a different set of columns, in any order.
	//
	// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, Syntax Rules, 6.c
	//
	// Position -1 is the PRIMARY KEY. Indexes, loops and no map, because
	// -autofree copies each value of a for loop. It also does not free the
	// result of map (https://github.com/vlang/v/issues/33831), and never frees
	// a local map (https://github.com/vlang/v/issues/33839).
	mut column_sets := []string{}
	for i in -1 .. unique_constraints.len {
		// A call, not an if expression, because -autofree copies the string
		// of an if expression into column_sets, and does not free it.
		set := unique_column_set_at(primary_key, unique_constraints, i)
		if set == '' {
			continue
		}
		if set in column_sets {
			listed := if i < 0 {
				requoted_column_list(primary_key)
			} else {
				requoted_column_list(unique_constraints[i].columns)
			}
			return sqlstate_42601_table('UNIQUE (${listed}) has the same columns as another unique constraint', table_name)
		}
		column_sets << set
	}

	// Columns in the PRIMARY KEY are implicitly NOT NULL, even when the
	// PRIMARY KEY is DEFERRABLE, because the column is known not nullable. Any
	// other column with a DEFERRABLE NOT NULL is nullable (see
	// Table.deferrable_not_nulls).
	//
	// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, Syntax Rules, 8
	//
	// An index loop, because after a for-in loop over columns, -autofree copies
	// columns into the table below, and does not free columns.
	for i in 0 .. columns.len {
		not_null := columns[i].name.sub_entity_name in primary_key
			|| (columns[i].not_null && columns[i].name.sub_entity_name !in deferrable_not_nulls)
		// The field is set in place, because -autofree does not free an element
		// that an assignment replaces (https://github.com/vlang/v/issues/33673).
		columns[i].not_null = not_null
	}

	return Table{
		tid:                         tid
		name:                        table_name
		columns:                     columns
		primary_key:                 primary_key
		// A copy, because -autofree does not free a local that moves to a
		// struct when an earlier error returns.
		primary_key_name:            primary_key_name.clone()
		primary_key_characteristics: primary_key_characteristics
		not_null_names:              not_null_names
		deferrable_not_nulls:        deferrable_not_nulls
		check_constraints:           check_constraints
		unique_constraints:          unique_constraints
		foreign_keys:                foreign_keys
	}
}

// named_check_constraint is a deep copy of e with the name, for the table of a
// TableDefinition. A copy, because -autofree frees the constraints of the
// table function, which must not free the statement. It is a function,
// because -autofree does not free a local struct that is pushed to an array.
fn named_check_constraint(e &CheckConstraintDefinition, name string) CheckConstraintDefinition {
	mut c := own_copy(e)
	unsafe {
		c.name = Identifier{
			entity_name: name
		}
	}
	return c
}

// table_column is the column of the table for the column of a <table element
// list>. An identity column is also NOT NULL. It is a function, because
// -autofree copies a local struct that is pushed to an array (or assigned) and
// does not free the original. Each field is named, and "...e" is not used.
// -autofree copies the name of e for the struct update and does not free the
// copy.
fn table_column(table_name Identifier, e Column, identity ?IdentityColumn) Column {
	return Column{
		name:           Identifier{
			catalog_name:    table_name.catalog_name
			schema_name:     table_name.schema_name
			entity_name:     table_name.entity_name
			sub_entity_name: e.name.sub_entity_name
		}
		typ:            e.typ
		not_null:       e.not_null || identity != none
		default_value:  e.default_value
		default_text:   e.default_text
		identity:       identity
		generated:      e.generated
		unnamed:        e.unnamed
		from_aggregate: e.from_aggregate
		recursive:      e.recursive
		features:       e.features
	}
}

// unique_column_set is the columns of a unique constraint in order. Two
// constraints with the same columns in a different order then have the same
// set.
fn unique_column_set(columns []string) string {
	mut sorted := columns.clone()
	sorted.sort()
	mut parts := []string{cap: sorted.len}
	for i in 0 .. sorted.len {
		part := delimit_identifier(sorted[i])
		parts << part
	}

	return parts.join(', ')
}

// unique_column_set_at is the unique_column_set of the PRIMARY KEY (i is -1)
// or of the ith unique constraint.
fn unique_column_set_at(primary_key []string, unique_constraints []UniqueConstraint, i int) string {
	if i < 0 {
		return unique_column_set(primary_key)
	}
	return unique_column_set(unique_constraints[i].columns)
}

// requoted_column_list is the columns of a unique constraint, as they are in
// an error message.
fn requoted_column_list(columns []string) string {
	mut parts := []string{cap: columns.len}
	for i in 0 .. columns.len {
		part := requote_identifier(columns[i])
		parts << part
	}

	return parts.join(', ')
}

// table_constraint_name returns the name of a constraint of a table, or empty
// if the constraint does not have a name. The only permitted qualifier of the
// name is the schema of the table. This is also the schema of a name without a
// qualifier.
//
// ISO/IEC 9075-2:2023, 11.6, <table constraint definition>, Syntax Rules, 2
fn table_constraint_name(name Identifier, table_name Identifier) !string {
	if (name.catalog_name != '' && name.catalog_name != table_name.catalog_name)
		|| (name.schema_name != '' && name.schema_name != table_name.schema_name) {
		return sqlstate_42601_table('constraint ${name} must be in the same schema as table ${table_name}', table_name)
	}

	return name.entity_name
}

// column_type is the type of a column of the table elements, which must exist
// (see has_column).
fn (stmt TableDefinition) column_type(name string) Type {
	mut typ := Type{}
	for e in stmt.table_elements {
		if e is Column && e.name.sub_entity_name == name {
			typ = e.typ
		}
	}

	return typ
}

// check_groupable_column returns an error if a key cannot compare a column of a
// PRIMARY KEY, UNIQUE or FOREIGN KEY, because its type is a CHARACTER LARGE
// OBJECT or BINARY LARGE OBJECT. vsql can keep these values outside of the row,
// and reads them only when it must. A JSON can be in a key (Feature T880, see
// flag_json_keys).
//
// ISO/IEC 9075-2:2023, 9.12, Grouping operations, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 9.12, Grouping operations, Conformance Rules, 2
fn check_groupable_column(column string, typ Type, context string) ! {
	if typ.typ in [.is_clob, .is_blob] {
		return sqlstate_42601('column ${requote_identifier(column)} in ${context} cannot be a ${typ.typ}')
	}
}

// has_column is true if one of the table elements is the column.
fn (stmt TableDefinition) has_column(name string) bool {
	for e in stmt.table_elements {
		if e is Column && e.name.sub_entity_name == name {
			return true
		}
	}

	return false
}

fn (stmt TableDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE TABLE')
}

// table_definition is a <table definition>: a list of table elements, or AS a
// query (T172). IF NOT EXISTS is not in the standard (V103-01).
fn (mut p Parser) table_definition() !TableDefinition {
	p.expect(token_create)!
	p.expect(token_table)!
	if_not_exists := p.if_not_exists()!
	if if_not_exists {
		p.flag(vsql_create_table_if_not_exists)
	}
	table_name := p.table_name()!

	if p.peek() == token_as || (p.peek() == token_operator_left_paren && p.at_as_subquery_columns()) {
		as_subquery := p.as_subquery_clause()!
		p.flag('T172')
		return TableDefinition{
			table_name:    table_name
			if_not_exists: if_not_exists
			as_subquery:   as_subquery
		}
	}

	p.expect(token_operator_left_paren)!
	mut elements := []TableElement{}
	// Each element is a local, because -autofree does not free the array of a
	// propagated call result that is appended
	// (https://github.com/vlang/v/issues/34956).
	first := p.table_element()!
	elements << first
	for p.accept(token_operator_comma) {
		element := p.table_element()!
		elements << element
	}
	p.expect(token_operator_right_paren)!
	p.flag_unique_columns(elements)
	p.flag_json_keys(elements)

	return TableDefinition{
		table_name:     table_name
		if_not_exists:  if_not_exists
		table_elements: elements
	}
}

// at_as_subquery_columns reports whether the next "(" starts a list of column
// names with AS after it (the columns of an as_subquery_clause), and not the
// table elements.
fn (mut p Parser) at_as_subquery_columns() bool {
	mut i := 1
	for p.peek_at(i) == token_literal_identifier || is_non_reserved_word(p.peek_at(i)) {
		if p.peek_at(i + 1) == token_operator_right_paren {
			return p.peek_at(i + 2) == token_as
		}
		if p.peek_at(i + 1) != token_operator_comma {
			return false
		}
		i += 2
	}

	return false
}

// as_subquery_clause is an <as subquery clause>. Its query does not have to be
// in parentheses (V103-02). Without WITH DATA or WITH NO DATA, it is WITH DATA
// (V103-03).
fn (mut p Parser) as_subquery_clause() !AsSubqueryClause {
	mut columns := []Identifier{}
	if p.accept(token_operator_left_paren) {
		columns = p.column_name_list()!
		p.expect(token_operator_right_paren)!
	}
	p.expect(token_as)!
	query, parenthesized := p.any_query_expression()!
	if !parenthesized {
		p.flag(vsql_create_table_as_query)
	}
	p.flag_query_expression(query, .subquery)

	mut with_data := true
	if p.accept(token_with) {
		with_data = !p.accept(token_no)
		p.expect(token_data)!
	} else {
		p.flag(vsql_create_table_as_with_data)
	}

	return AsSubqueryClause{
		columns:   columns
		query:     query
		with_data: with_data
	}
}

// table_element is a <table element>: a column, a table constraint, or a <like
// clause> (T171).
fn (mut p Parser) table_element() ![]TableElement {
	match p.peek() {
		// Each element is a local, because -autofree makes the array before the
		// call and does not free it when the call fails.
		token_constraint, token_unique, token_primary, token_foreign, token_check {
			constraint := p.table_constraint_definition()!
			return [constraint]
		}
		token_like {
			p.flag('T171')
			like := p.like_clause()!
			return [TableElement(like)]
		}
		else {
			return p.column_definition()!
		}
	}
}

// like_clause is a <like clause>. Its <like options> are flagged with T173.
fn (mut p Parser) like_clause() !LikeClause {
	p.expect(token_like)!
	table_name := p.table_name()!
	mut options := []LikeOption{}
	for p.peek() in [token_including, token_excluding] {
		including := p.peek() == token_including
		p.pos++
		name := match p.peek() {
			token_identity { 'IDENTITY' }
			token_defaults { 'DEFAULTS' }
			token_generated { 'GENERATED' }
			else { return unhandled() }
		}
		p.pos++
		options << LikeOption{name, including}
	}
	if options.len > 0 {
		p.flag('T173')
	}

	return LikeClause{
		table_name: table_name
		options:    options
	}
}

// written_text returns the text from the token at first to the token at last
// (inclusive) as the SQL has it. The text also has the comments and white space
// between the tokens.
fn (mut p Parser) written_text(first int, last int) string {
	return p.text#[p.tokens[first].start..p.tokens[last].end]
}
