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

	mut new_table := table.copy()
	match kind {
		.not_null {
			column := table.columns[i]
			if column.name.sub_entity_name in table.primary_key {
				return sqlstate_42601('column ${column.name.sub_entity_name} is in the PRIMARY KEY, so its NOT NULL cannot be dropped')
			}
			if column.identity != none {
				return sqlstate_42601('column ${column.name.sub_entity_name} is an identity column, so its NOT NULL cannot be dropped')
			}

			new_table.columns[i] = Column{
				...column
				not_null: false
			}
			new_table.not_null_names.delete(column.name.sub_entity_name)
			new_table.deferrable_not_nulls.delete(column.name.sub_entity_name)
		}
		.primary_key {
			new_table.primary_key = []string{}
			new_table.primary_key_name = ''
			new_table.primary_key_characteristics = ConstraintCharacteristics{}
			catalog.storage.drop_dependent_foreign_keys(table, mut new_table, table.primary_key,
				d.behavior, d.name.entity_name)!
		}
		.unique {
			new_table.unique_constraints.delete(i)
			catalog.storage.drop_dependent_foreign_keys(table, mut new_table,
				table.unique_constraints[i].columns, d.behavior, d.name.entity_name)!
		}
		.foreign_key {
			new_table.foreign_keys.delete(i)
		}
		.check {
			new_table.check_constraints.delete(i)
		}
	}

	if kind in [.primary_key, .not_null] {
		replace_table_definition(mut conn, mut catalog, table, new_table)!
	} else {
		catalog.storage.update_table(new_table)!
	}
}

// drop_dependent_foreign_keys drops the FOREIGN KEYs that reference the unique
// columns of table. The new definition (new_table) does not have the PRIMARY
// KEY or UNIQUE of these columns. drop_dependent_foreign_keys also removes the
// dependent FOREIGN KEYs of new_table (a FOREIGN KEY of the table itself can be
// dependent). With RESTRICT, a dependent FOREIGN KEY is an error.
fn (mut f Storage) drop_dependent_foreign_keys(table Table, mut new_table Table, unique_columns []string, behavior string, name string) ! {
	mut sorted := unique_columns.clone()
	sorted.sort()
	is_dependent := fn [table, sorted] (key ForeignKey) bool {
		mut columns := key.referenced_columns.clone()
		columns.sort()
		return key.referenced_table.storage_id() == table.name.storage_id() && columns == sorted
	}

	// vsql sorts the tables, so it always changes them in the same order.
	mut names := f.tables.keys()
	names.sort()
	for table_name in names {
		is_table := table_name == table.name.storage_id()
		mut referencing := if is_table { new_table } else { f.table(table_name) }
		keys := referencing.foreign_keys.filter(!is_dependent(it))
		if keys.len == referencing.foreign_keys.len {
			continue
		}
		if behavior == 'RESTRICT' {
			return sqlstate_2bp01('constraint ${requote_identifier(name)} on ${table.name}')
		}

		if is_table {
			new_table.foreign_keys = keys
		} else {
			referencing.foreign_keys = keys
			f.update_table(referencing)!
		}
	}
}
