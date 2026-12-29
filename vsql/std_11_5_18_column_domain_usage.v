module vsql

// ISO/IEC 9075-11:2006, 5.18, COLUMN_DOMAIN_USAGE view
//
// The COLUMN_DOMAIN_USAGE view has a row for each column that uses a domain of
// the catalog. The rows are in the order of the schema and name of the table,
// and then of the columns. The column has the same domain in the COLUMNS view.
//
// The view has only the domains of the schemas that the current user owns.
// _SYSTEM, which is the only user, owns all of the schemas (see SCHEMATA), so
// the view has all of the domains.
fn (mut catalog CatalogConnection) register_column_domain_usage_view() ! {
	c := &catalog
	id := information_schema_sql_identifier
	catalog.add_information_schema_table('CREATE TABLE COLUMN_DOMAIN_USAGE (
		DOMAIN_CATALOG ${id} NOT NULL,
		DOMAIN_SCHEMA ${id} NOT NULL,
		DOMAIN_NAME ${id} NOT NULL,
		TABLE_CATALOG ${id} NOT NULL,
		TABLE_SCHEMA ${id} NOT NULL,
		TABLE_NAME ${id} NOT NULL,
		COLUMN_NAME ${id} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			for table in c.information_schema_tables(mut t.conn)! {
				for column in table.columns {
					if column.domain_name.entity_name == '' {
						continue
					}
					t.next_values([
						new_varchar_value(c.catalog_name), // DOMAIN_CATALOG
						new_varchar_value(column.domain_name.schema_name), // DOMAIN_SCHEMA
						new_varchar_value(column.domain_name.entity_name), // DOMAIN_NAME
						new_varchar_value(c.catalog_name), // TABLE_CATALOG
						new_varchar_value(table.name.schema_name), // TABLE_SCHEMA
						new_varchar_value(table.name.entity_name), // TABLE_NAME
						new_varchar_value(column.name.sub_entity_name), // COLUMN_NAME
					])
				}
			}
			t.done()
		})!
}
