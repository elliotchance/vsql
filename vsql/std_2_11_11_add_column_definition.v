module vsql

// ISO/IEC 9075-2:2023, 11.11, <add column definition>
//
// This file contains ADD COLUMN, which adds a column to a table.

// The column_definition is the column, followed by the table constraints of
// its column constraints (see add_column_constraint).
struct AddColumnDefinition {
	column_definition []TableElement
}

// execute adds the column after the last column of the table. It makes the
// definition of the table again with the new column, so the checks are the
// same as for a CREATE TABLE. For example, a duplicate column name, a second
// PRIMARY KEY or a second identity column.
//
// All of the rows get the default of the column, which vsql evaluates only one
// time. When vsql reads a row that it wrote before the new column, the value of
// the column is NULL (see new_row_from_bytes). Thus, vsql writes the rows again
// only in these conditions:
//
// - The default is not NULL.
// - The column is NOT NULL (to check it).
// - The column is a generated column, which gets the result of its generation
//   expression for each row.
//
// The rows must satisfy the constraints of the new column. Thus:
//
// - You can add a NOT NULL column without a default only to an empty table.
// - You can add a UNIQUE column with a default only to a table with one row or
//   no rows.
// - You can add a REFERENCES column with a default only if each row can
//   reference that default.
//
// ISO/IEC 9075-2:2023, 11.11, <add column definition>, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 11.11, <add column definition>, General Rules, 1, 2 and 4
fn (d AddColumnDefinition) execute(mut conn Connection, mut catalog CatalogConnection, table Table, params map[string]Value) ! {
	mut elements := table.elements()
	// Locals, because -autofree does not free a call result whose field is
	// read.
	character_set := catalog.storage.schemas[table.name.schema_name].character_set
	only_column := TableDefinition{
		table_elements: d.column_definition
	}
	with_character_set := only_column.with_schema_character_set(character_set)
	elements << with_character_set.table_elements

	definition := TableDefinition{
		table_name:     table.name
		table_elements: elements
	}
	definition.check_limits(table.name)!
	// The id is set after, because -autofree does not free the rest of a
	// call result that is a spread.
	mut new_table := definition.table(table.name, table.tid)!
	new_table.id = table.id
	// Locals, because -autofree does not free a call result that is an
	// argument of a call with "!".
	constraint_names := catalog.storage.schema_constraint_names(table.name)
	index_names := catalog.storage.schema_index_names(table.name)!
	new_table.name_constraints(constraint_names, index_names)!
	resolve_generated_columns(mut conn, mut new_table, table.columns.len)!
	resolve_foreign_keys(mut conn, mut new_table)!
	// A pointer, because -autofree did not free a copy of the column when an
	// error returned from the loop below.
	column := unsafe { &new_table.columns[new_table.columns.len - 1] }
	check_default_clause(mut conn, column)!
	check_new_check_constraints(mut conn, new_table, table.check_constraints.len)!
	check_constraints := new_check_constraints(mut conn, new_table)!
	generated_columns := new_generated_columns(mut conn, new_table)!

	// vsql checks NOT NULL here, so it is an error only when there are rows.
	// An identity column gets the next value of its sequence for each row
	// (GR 2.b.i). vsql keeps the sequence only after it adds the column, so the
	// values come from a copy of the sequence.
	mut value := insert_value(mut conn, params, table, Column{
		...*column
		not_null: false
		identity: none
	}, ContextuallyTypedValueSpecification(DefaultSpecification{}))!
	mut identity_sequence := ?Sequence(none)
	if identity := column.identity {
		identity_sequence = identity.sequence
	}

	// A row that gets a new key, because the column is the PRIMARY KEY, is
	// deleted and written again (like an UPDATE).
	mut moved := []Row{}
	mut updated := []Row{}
	if !value.is_null || new_table.has_not_null(column) || column.generated != none {
		for row in catalog.storage.read_rows(table.name)! {
			if sequence := identity_sequence {
				next_sequence := sequence.next()!
				value = cast(mut conn, new_bigint_value(next_sequence.current_value),
					column.typ)!
				identity_sequence = next_sequence
			}
			mut before := row.for_storage()
			mut after := row.for_storage()
			after.data.set(column.name.sub_entity_name, value)
			generated_columns.apply(mut conn, mut after)!
			if column.not_null && after.data.is_null(column.name.sub_entity_name) {
				return sqlstate_23502(new_table, column.name.sub_entity_name)
			}
			check_constraints.verify(mut conn, after)!
			// Locals, because -autofree does not free a call result that is
			// an operand.
			before_key := before.object_key(table)!
			after_key := after.object_key(new_table)!
			if before_key != after_key {
				catalog.storage.delete_row(table.name.storage_id(), mut before)!
				moved << after
			} else {
				catalog.storage.update_row(before, mut after, new_table)!
				updated << after
			}
		}
	}

	catalog.storage.update_table(new_table)!
	if sequence := identity_sequence {
		catalog.storage.create_identity(new_table.id, sequence)!
	}

	for mut row in moved {
		catalog.storage.write_row(mut row, new_table)!
	}
	updated << moved
	catalog.storage.check_unique_constraints(new_table, updated)!
	catalog.storage.check_foreign_keys(mut conn, new_table, updated)!
}
