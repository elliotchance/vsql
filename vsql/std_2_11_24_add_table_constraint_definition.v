module vsql

// ISO/IEC 9075-2:2023, 11.24, <add table constraint definition>
//
// This file contains ADD CONSTRAINT, which adds a constraint to a table.

struct AddTableConstraintDefinition {
	constraint TableElement
}

// execute adds the constraint after the other constraints of the same kind. It
// makes the definition of the table again with the constraint, so the checks
// are the same as for a CREATE TABLE. For example:
//
// - A second PRIMARY KEY.
// - A name that a different constraint uses.
// - A FOREIGN KEY that does not reference a unique constraint.
//
// All of the rows must satisfy the new constraint. The columns of a new PRIMARY
// KEY become NOT NULL.
//
// ISO/IEC 9075-2:2023, 11.24, <add table constraint definition>, General Rules, 1 and 2
// ISO/IEC 9075-2:2023, 11.7, <unique constraint definition>, Syntax Rules, 10
fn (d AddTableConstraintDefinition) execute(mut conn Connection, mut catalog CatalogConnection, table Table) ! {
	mut elements := table.elements()
	elements << d.constraint
	replace_table_elements(mut conn, mut catalog, table, elements)!
}

// replace_table_elements replaces the definition of a table with a new
// definition that has more constraints. elements are the elements of the table
// with the new constraints. The new CHECK constraints are after the others.
fn replace_table_elements(mut conn Connection, mut catalog CatalogConnection, table Table, elements []TableElement) ! {
	definition := TableDefinition{
		table_name:     table.name
		table_elements: elements
	}
	mut new_table := Table{
		...definition.table(table.name, table.tid)!
		id: table.id
	}
	new_table.name_constraints(conn.schema_constraint_names(table.name), conn.schema_index_names(table.name)!)!
	resolve_foreign_keys(mut conn, mut new_table)!
	check_new_check_constraints(mut conn, new_table, table.check_constraints.len)!

	replace_table_definition(mut conn, mut catalog, table, new_table)!
}

// replace_table_definition replaces the definition of a table with a new
// definition that has different constraints (or fewer columns). It returns an
// error if a row does not satisfy a constraint (like an INSERT, but for all of
// the rows of the table):
//
// - When the key columns change, the rows move, because their PRIMARY KEY is
//   their key. (If the table has no PRIMARY KEY, or it is DEFERRABLE, the key
//   is a row ID, see Table.key_columns.)
// - When the NOT NULL of a column changes, vsql writes the rows again, because
//   only a nullable column has a flag for NULL (see Row.bytes). vsql also
//   writes them again when a column is dropped.
// - When the type of a column changes, vsql casts its values to the new type.
//   It writes the rows again, because the encoding of a value depends on its
//   type. If the column is a key column, the rows move. vsql also creates each
//   index of the column again, because the type also changes the key of an
//   entry.
fn replace_table_definition(mut conn Connection, mut catalog CatalogConnection, table Table, new_table Table) ! {
	check_constraints := new_check_constraints(mut conn, new_table)!
	mut changed_types := map[string]Type{}
	for i, column in new_table.columns {
		if i < table.columns.len && column.typ != table.columns[i].typ {
			changed_types[column.name.sub_entity_name] = column.typ
		}
	}
	is_rewritten := new_table.columns.map(it.not_null) != table.columns.map(it.not_null)
		|| new_table.columns.len != table.columns.len || changed_types.len > 0
	indexes := catalog.storage.table_indexes(table.id)!.filter(it.columns.any(it.name in changed_types))
	for index in indexes {
		catalog.storage.delete_index(index)!
	}
	// A new DEFERRABLE PRIMARY KEY gets an index (see
	// build_constraint_indexes). update_table builds it from the rows that are
	// in the table at that time. Thus, the rows move (vsql writes them after
	// update_table), and vsql does not write them again before update_table.
	is_moved := new_table.key_columns() != table.key_columns()
		|| (is_rewritten && new_table.primary_key != table.primary_key)
		|| new_table.key_columns().any(it in changed_types)

	mut rows := []Row{}
	mut moved := []Row{}
	for row in catalog.storage.read_rows(table.name)! {
		mut r := row.for_storage()

		// vsql deletes a row that moves by its key with the old types.
		if is_moved {
			catalog.storage.delete_row(table.name.storage_id(), mut r)!
		}
		for name, typ in changed_types {
			r.data.set(name, cast(mut conn, 'for column ${name}', r.data.value(name), typ)!)
		}
		for column in new_table.columns {
			if column.not_null && r.data.value(column.name.sub_entity_name).is_null {
				return sqlstate_23502(new_table, column.name.sub_entity_name)
			}
		}
		check_constraints.verify(mut conn, r)!

		if is_moved {
			moved << Row{
				...r
				id: []u8{}
			}
		} else {
			rows << r
		}
	}

	// vsql writes the rows before the definition, because update_table creates
	// a missing index of a constraint again from the rows.
	if is_rewritten {
		for row in rows {
			mut new_row := row
			catalog.storage.update_row(row, mut new_row, new_table)!
		}
	}
	catalog.storage.update_table(new_table)!
	for mut row in moved {
		catalog.storage.write_row(mut row, new_table)!
	}
	rows << moved
	for index in indexes {
		if index.name.storage_id() !in catalog.storage.all_indexes()! {
			catalog.storage.create_index(index, new_table, true)!
		}
	}
	catalog.storage.check_unique_constraints(new_table, rows)!
	catalog.storage.check_foreign_keys(mut conn, new_table, rows)!
}
