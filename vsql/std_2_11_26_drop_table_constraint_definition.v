module vsql

// ISO/IEC 9075-2:2023, 11.26, <drop table constraint definition>
//
// This file contains DROP CONSTRAINT, which removes a constraint from a table.

// The standard requires CASCADE or RESTRICT. Without it, the behavior is
// RESTRICT, like DROP TABLE.
struct DropTableConstraintDefinition {
	name     Identifier
	behavior string // CASCADE or RESTRICT
}

// execute drops the constraint, which must be a constraint of the table. A
// FOREIGN KEY depends on the PRIMARY KEY or UNIQUE that has its referenced
// columns. With RESTRICT, you cannot drop that PRIMARY KEY or UNIQUE. CASCADE
// also drops the FOREIGN KEY.
//
// You cannot drop the NOT NULL of a column in the PRIMARY KEY, or of an
// identity column. DROP CONSTRAINT of the PRIMARY KEY does not drop the NOT
// NULL of its columns, because they are different constraints (see
// check_constraints_view_rows). When vsql drops a PRIMARY KEY that is not
// DEFERRABLE, the rows move, because the PRIMARY KEY is their key. When vsql
// drops a NOT NULL, it writes the rows again (see replace_table_definition).
//
// ISO/IEC 9075-2:2023, 11.26, <drop table constraint definition>, Syntax Rules, 2, 3, 11.a, 11.d and 13.a
// ISO/IEC 9075-2:2023, 11.26, <drop table constraint definition>, General Rules, 1.b and 6 to 8
fn (d DropTableConstraintDefinition) execute(mut conn Connection, mut catalog CatalogConnection, table Table) ! {
	kind, i := table.find_constraint(d.name)!

	// A struct update ("Table{...table.clone(), columns: columns}") does not
	// free the fields of the clone that it replaces, and neither does an
	// assignment. Thus each replaced field is freed first. The free of a typed array also frees each element.
	mut new_table := table.clone()
	match kind {
		.not_null {
			column := table.columns[i]
			if column.name.sub_entity_name in table.primary_key {
				return sqlstate_42601('column ${column.name.sub_entity_name} is in the PRIMARY KEY, so its NOT NULL cannot be dropped')
			}
			if column.identity != none {
				return sqlstate_42601('column ${column.name.sub_entity_name} is an identity column, so its NOT NULL cannot be dropped')
			}

			$if autofree {
				$if !vsql_arena ? {
					drop_map(mut new_table.not_null_names)
					drop_map(mut new_table.deferrable_not_nulls)
				}
			}
			// -autofree does not free the element that an assignment replaces.
			new_column := Column{
				...column
				not_null: false
			}
			$if autofree {
				$if !vsql_arena ? {
					drop_column(&new_table.columns[i])
				}
			}
			new_table.columns[i] = new_column
			mut not_null_names := table.not_null_names.clone()
			not_null_names.delete(column.name.sub_entity_name)
			mut deferrable_not_nulls := table.deferrable_not_nulls.clone()
			deferrable_not_nulls.delete(column.name.sub_entity_name)
			new_table.not_null_names = not_null_names
			new_table.deferrable_not_nulls = deferrable_not_nulls
		}
		.primary_key {
			$if autofree {
				$if !vsql_arena ? {
					unsafe {
						new_table.primary_key.free()
						new_table.primary_key_name.free()
						new_table.primary_key_characteristics.clauses.free()
					}
				}
			}
			new_table.primary_key = []string{}
			new_table.primary_key_name = ''
			new_table.primary_key_characteristics = ConstraintCharacteristics{}
		}
		.unique {
			mut constraints := []UniqueConstraint{}
			for j in 0 .. table.unique_constraints.len {
				if table.unique_constraints[j].name != table.unique_constraints[i].name {
					constraints << table.unique_constraints[j]
				}
			}
			$if autofree {
				$if !vsql_arena ? {
					unsafe { new_table.unique_constraints.free() }
				}
			}
			new_table.unique_constraints = constraints
		}
		.foreign_key {
			mut keys := []ForeignKey{}
			for j in 0 .. table.foreign_keys.len {
				if table.foreign_keys[j].name != table.foreign_keys[i].name {
					keys << table.foreign_keys[j]
				}
			}
			$if autofree {
				$if !vsql_arena ? {
					unsafe { new_table.foreign_keys.free() }
				}
			}
			new_table.foreign_keys = keys
		}
		.check {
			mut checks := []CheckConstraintDefinition{}
			for j in 0 .. table.check_constraints.len {
				if table.check_constraints[j].name.entity_name != table.check_constraints[i].name.entity_name {
					checks << table.check_constraints[j]
				}
			}
			$if autofree {
				$if !vsql_arena ? {
					unsafe { new_table.check_constraints.free() }
				}
			}
			new_table.check_constraints = checks
		}
	}

	if kind in [.primary_key, .unique] {
		unique_columns := if kind == .primary_key {
			table.primary_key
		} else {
			table.unique_constraints[i].columns
		}
		new_table = catalog.storage.drop_dependent_foreign_keys(table, new_table, unique_columns,
			d.behavior, d.name.entity_name)!
	}

	if kind in [.primary_key, .not_null] {
		replace_table_definition(mut conn, mut catalog, table, new_table)!
	} else {
		catalog.storage.update_table(new_table)!
	}
}

// drop_dependent_foreign_keys drops the FOREIGN KEYs that reference the unique
// columns of table. The new definition (new_table) does not have the PRIMARY
// KEY or UNIQUE of these columns. drop_dependent_foreign_keys returns new_table
// without the dependent FOREIGN KEYs (a FOREIGN KEY of the table itself can be
// dependent). With RESTRICT, a dependent FOREIGN KEY is an error.
fn (mut f Storage) drop_dependent_foreign_keys(table Table, new_table Table, unique_columns []string, behavior string, name string) !Table {
	mut sorted := unique_columns.clone()
	sorted.sort()
	is_dependent := fn [table, sorted] (key ForeignKey) bool {
		mut columns := key.referenced_columns.clone()
		columns.sort()
		return key.referenced_table.storage_id() == table.name.storage_id() && columns == sorted
	}

	// vsql sorts the tables, so it always changes them in the same order.
	mut result := new_table
	mut names := f.tables.keys()
	names.sort()
	for table_name in names {
		mut referencing := if table_name == table.name.storage_id() {
			new_table
		} else {
			f.table(table_name)
		}
		keys := referencing.foreign_keys.filter(!is_dependent(it))
		if keys.len == referencing.foreign_keys.len {
			continue
		}
		if behavior == 'RESTRICT' {
			return sqlstate_2bp01('constraint ${requote_identifier(name)} on ${table.name}')
		}

		// A table from the storage is a copy (see Storage.table), and filter()
		// copies the keys. -autofree does not free the old value of a field
		// that is assigned, so the old keys of the copy are freed.
		if table_name != table.name.storage_id() {
			free_foreign_keys(referencing.foreign_keys)
		}
		referencing.foreign_keys = keys
		if table_name == table.name.storage_id() {
			result = referencing
		} else {
			f.update_table(referencing)!
		}
	}

	return result
}

// free_foreign_keys frees keys, the old value of a field that the caller
// assigns, because -autofree does not free it.
@[manualfree]
fn free_foreign_keys(keys []ForeignKey) {
	$if autofree {
		$if !vsql_arena ? {
			unsafe { keys.free() }
		}
	}
}
