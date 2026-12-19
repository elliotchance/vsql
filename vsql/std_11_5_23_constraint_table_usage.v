module vsql

// ISO/IEC 9075-11:2006, 5.23, CONSTRAINT_TABLE_USAGE view
//
// The CONSTRAINT_TABLE_USAGE view has a row for each table that a constraint
// uses, in the same order as the TABLE_CONSTRAINTS view (and with the same
// names):
//
// - The table of a PRIMARY KEY or UNIQUE.
// - The referenced table of a FOREIGN KEY (not its own table).
//
// A check constraint uses only a table that a subquery of its
// <search condition> names (Description, 2 of ISO/IEC 9075-11:2006, 6.15,
// CHECK_TABLE_USAGE base table). A CHECK cannot have a subquery (F671), and
// there are no assertions (F521), so check constraints are never in the view.
//
// The view has only the tables in the schemas that the current user owns.
// _SYSTEM, which is the only user, owns all of the schemas (see SCHEMATA), so
// the view has all of the constraints.
fn (mut catalog CatalogConnection) register_constraint_table_usage_view() ! {
	c := &catalog
	id := information_schema_sql_identifier
	catalog.add_information_schema_table('CREATE TABLE CONSTRAINT_TABLE_USAGE (
		TABLE_CATALOG ${id} NOT NULL,
		TABLE_SCHEMA ${id} NOT NULL,
		TABLE_NAME ${id} NOT NULL,
		CONSTRAINT_CATALOG ${id} NOT NULL,
		CONSTRAINT_SCHEMA ${id} NOT NULL,
		CONSTRAINT_NAME ${id} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			for table in c.information_schema_tables(mut t.conn)! {
				mut usages := []ConstraintUsage{}
				if table.primary_key.len > 0 {
					usages << ConstraintUsage{table, [], table.primary_key_name}
				}
				for constraint in table.unique_constraints {
					usages << ConstraintUsage{table, [], constraint.name}
				}
				for key in table.foreign_keys {
					usages << ConstraintUsage{c.storage.table_named(key.referenced_table), [], key.name}
				}

				for usage in usages {
					// A local, because -autofree does not free an array literal that is
					// an argument (https://github.com/vlang/v/issues/33491).
					row_values := [
						new_varchar_value(c.catalog_name), // TABLE_CATALOG
						new_varchar_value(usage.table.name.schema_name), // TABLE_SCHEMA
						new_varchar_value(usage.table.name.entity_name), // TABLE_NAME
						new_varchar_value(c.catalog_name), // CONSTRAINT_CATALOG
						new_varchar_value(table.name.schema_name), // CONSTRAINT_SCHEMA
						new_varchar_value(usage.name), // CONSTRAINT_NAME
					]
					t.next_values(row_values)
				}
			}
			t.done()
		})!
}
