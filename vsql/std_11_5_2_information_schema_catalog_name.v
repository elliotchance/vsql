module vsql

// ISO/IEC 9075-11:2006, 5.2, INFORMATION_SCHEMA_CATALOG_NAME base table
//
// INFORMATION_SCHEMA_CATALOG_NAME has one row, with the name of the catalog
// that the INFORMATION_SCHEMA is in (Description, 1). The standard makes it a
// base table, with constraints that keep it to that one row. vsql makes it
// when you read it, like the views. Thus, it is a VIEW in the TABLES view, and
// has no constraints. In the two cases, you cannot change its rows. The
// catalog is the catalog that the INFORMATION_SCHEMA describes (ISO/IEC
// 9075-11:2006, 6.8, CATALOG_NAMES base table).
//
// The CATALOG_NAME view (5.77) is its short name view, which
// register_information_schema adds with the other short name views.
fn (mut catalog CatalogConnection) register_information_schema_catalog_name_table() ! {
	c := &catalog
	catalog.add_information_schema_table('CREATE TABLE INFORMATION_SCHEMA_CATALOG_NAME (
		CATALOG_NAME ${information_schema_sql_identifier} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			// A local, because -autofree does not free an array literal that is
			// an argument (https://github.com/vlang/v/issues/33491).
			row_values := [new_varchar_value(c.catalog_name)]
			t.next_values(row_values)
			t.done()
		})!
}
