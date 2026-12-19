module vsql

// ISO/IEC 9075-2:2023, 11.23, <drop column definition>
//
// This file contains DROP COLUMN, which removes a column from a base table.

// The standard requires CASCADE or RESTRICT. Without it, the behavior is
// RESTRICT, like DROP CONSTRAINT.
struct DropColumnDefinition {
	column_name Identifier
	behavior    string // CASCADE or RESTRICT
}

// execute drops the column and its values from all of the rows. It cannot be
// the only column of the table (also after CASCADE drops the generated columns
// that use it).
//
// execute also drops each constraint of the table that uses only the column:
// its NOT NULL, a CHECK, or a PRIMARY KEY or UNIQUE of one column. Without
// CASCADE, it is an error if a different constraint uses the column. CASCADE
// drops these constraints:
//
// - A PRIMARY KEY or UNIQUE of more than one column.
// - A CHECK that also uses other columns.
// - A FOREIGN KEY (of each table) that has the column in its columns or its
//   referenced columns, because it also uses the columns of the other side.
//
// Without CASCADE, these objects are also errors. CASCADE drops them:
//
// - A generated column whose expression uses the column. CASCADE drops it
//   first.
// - An index that has the column.
// - A view that uses the column (see dependent_views).
//
// ISO/IEC 9075-2:2023, 11.23, <drop column definition>, Syntax Rules, 4, 7.a, 7.b and 7.f
// ISO/IEC 9075-2:2023, 11.23, <drop column definition>, General Rules, 3.b to 8
//
// vsql writes the rows again, because a row has its values in the order of the
// columns (see Row.bytes). It also drops the current value of the sequence of
// an identity column.
fn (d DropColumnDefinition) execute(mut conn Connection, mut catalog CatalogConnection, original_table Table) ! {
	mut table := original_table
	column := table.column(d.column_name.sub_entity_name)!
	name := column.name.sub_entity_name
	mut generated_columns := []Column{}
	for generated_column in table.columns {
		generated := generated_column.generated or { continue }
		if generated_column.name.sub_entity_name == name {
			continue
		}
		// A local, because -autofree does not free a call result that is the
		// right side of "in".
		used := generated.columns(mut conn, table, generated_column)!
		if name in used {
			generated_columns << generated_column
		}
	}
	if generated_columns.len > 0 && d.behavior == 'RESTRICT' {
		return sqlstate_2bp01('column ${requote_identifier(generated_columns[0].name.sub_entity_name)} on ${table.name}')
	}
	if table.columns.len - generated_columns.len == 1 {
		return sqlstate_42601('cannot drop the only column of ${table.name}')
	}
	// A local, because -autofree does not free a struct literal that
	// is a receiver.
	column_id_literal := Identifier{
		schema_name:     table.name.schema_name
		entity_name:     table.name.entity_name
		sub_entity_name: name
	}
	column_id := column_id_literal.storage_id()
	dependents := conn.dependent_views(catalog, [], [column_id])
	if dependents.len > 0 && d.behavior == 'RESTRICT' {
		// Locals, because -autofree does not free a call result in an
		// interpolation.
		view_name := Identifier{
			...dependents[0].name
			catalog_name: catalog.catalog_name
		}
		view_text := view_name.str()
		return sqlstate_2bp01('view ${view_text}')
	}
	for dependent in dependents {
		catalog.storage.delete_view(dependent)!
	}
	for generated_column in generated_columns {
		DropColumnDefinition{generated_column.name, 'CASCADE'}.execute(mut conn, mut catalog,
			table)!
		table = catalog.storage.table_named(table.name)
	}

	// A constraint that also uses other columns needs CASCADE. With RESTRICT,
	// the error is about the first one.
	is_restrict := d.behavior == 'RESTRICT'
	in_primary_key := name in table.primary_key
	if in_primary_key && table.primary_key.len > 1 && is_restrict {
		return drop_column_restrict_error(table.name, table.primary_key_name)
	}
	// The list is only copied when it stays, because -autofree does not free
	// the old value of a variable that is assigned.
	primary_key := if in_primary_key { []string{} } else { table.primary_key.clone() }
	primary_key_name := if in_primary_key { '' } else { table.primary_key_name }

	mut unique_constraints := []UniqueConstraint{}
	for constraint in table.unique_constraints {
		if name !in constraint.columns {
			unique_constraints << constraint
		} else if constraint.columns.len > 1 && is_restrict {
			return drop_column_restrict_error(table.name, constraint.name)
		}
	}

	mut check_constraints := []CheckConstraintDefinition{}
	for constraint in table.check_constraints {
		check_columns := constraint.columns(mut conn, table)!
		if name !in check_columns {
			check_constraints << constraint
		} else if check_columns.len > 1 && is_restrict {
			return drop_column_restrict_error(table.name, constraint.name.entity_name)
		}
	}

	// vsql sorts the tables, so it always returns the same error and always
	// changes the tables in the same order.
	mut referencing_tables := []Table{}
	mut table_names := catalog.storage.tables.keys()
	table_names.sort()
	mut foreign_keys := []ForeignKey{}
	for table_name in table_names {
		mut referencing := catalog.storage.table(table_name)
		is_table := table_name == table.name.storage_id()
		mut keys := []ForeignKey{}
		for key in referencing.foreign_keys {
			is_referenced := key.referenced_table.storage_id() == table.name.storage_id()
				&& name in key.referenced_columns
			if !is_referenced && !(is_table && name in key.columns) {
				keys << key
				continue
			}

			// Only a FOREIGN KEY of the table that references the same column
			// of the table does not use other columns.
			if !(is_table && is_referenced && key.columns.all(it == name)
				&& key.referenced_columns.all(it == name)) && is_restrict {
				return drop_column_restrict_error(referencing.name, key.name)
			}
		}

		if is_table {
			// The new table owns the list. (-autofree does not free keys
			// after a clone.)
			foreign_keys = unsafe { keys }
		} else if keys.len != referencing.foreign_keys.len {
			// The table is a copy (see Storage.table), and each key is a copy.
			// -autofree does not free the old value of a field that is
			// assigned, so the old keys are freed.
			free_foreign_keys(referencing.foreign_keys)
			referencing.foreign_keys = keys
			referencing_tables << referencing
		}
	}

	// The index of a UNIQUE constraint is dropped with the constraint.
	mut indexes := []Index{}
	// A local, because -autofree does not free the array of a for-in over a call.
	table_indexes := catalog.storage.table_indexes(table.id)
	for index in table_indexes {
		if index.columns.any(it.name == name) {
			indexes << index
		}
	}
	// A loop, because -autofree does not free the result of filter() in a
	// variable (https://github.com/vlang/v/issues/33831).
	if d.behavior == 'RESTRICT' {
		for i in 0 .. indexes.len {
			if !table.is_constraint_index(indexes[i]) {
				return sqlstate_2bp01('index ${indexes[i].name}')
			}
		}
	}
	for index in indexes {
		catalog.storage.delete_index(index)!
	}

	mut columns := []Column{cap: table.columns.len}
	for i in 0 .. table.columns.len {
		if table.columns[i].name.sub_entity_name != name {
			columns << table.columns[i]
		}
	}
	mut not_null_names := table.not_null_names.clone()
	not_null_names.delete(name)
	mut deferrable_not_nulls := table.deferrable_not_nulls.clone()
	deferrable_not_nulls.delete(name)
	// A struct update ("Table{...table.clone(), columns: columns}") does not
	// free the fields of the clone that it replaces, and neither does an
	// assignment. Thus they are freed first. The free of a typed array also
	// frees each element.
	mut new_table := table.clone()
	$if autofree {
		$if !vsql_arena ? {
			unsafe {
				new_table.columns.free()
				new_table.primary_key.free()
				new_table.primary_key_name.free()
				new_table.unique_constraints.free()
				new_table.check_constraints.free()
				new_table.foreign_keys.free()
			}
			drop_map(mut new_table.deferrable_not_nulls)
			drop_map(mut new_table.not_null_names)
		}
	}
	new_table.columns = columns
	new_table.primary_key = primary_key
	new_table.primary_key_name = primary_key_name
	new_table.deferrable_not_nulls = deferrable_not_nulls
	new_table.not_null_names = not_null_names
	new_table.unique_constraints = unique_constraints
	new_table.check_constraints = check_constraints
	new_table.foreign_keys = foreign_keys

	for referencing in referencing_tables {
		catalog.storage.update_table(referencing)!
	}
	replace_table_definition(mut conn, mut catalog, table, new_table)!
	if _ := column.identity {
		catalog.storage.delete_identity(table.id)!
	}
}

// drop_column_restrict_error is the error of a DROP COLUMN with RESTRICT, when
// a constraint also uses other columns. Locals, because -autofree does not free
// a call result in an interpolation.
fn drop_column_restrict_error(table_name Identifier, constraint string) IError {
	quoted := requote_identifier(constraint)
	table := table_name.str()
	return sqlstate_2bp01('constraint ${quoted} on ${table}')
}
