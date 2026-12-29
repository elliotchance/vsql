module vsql

// ISO/IEC 9075-11:2006, 5.50, SCHEMATA view
//
// The SCHEMATA view has a row for each schema of the catalog, also the
// INFORMATION_SCHEMA and VSQL schemas, ordered by name (Description, 1 and 2
// of ISO/IEC 9075-11:2006, 6.41, SCHEMATA base table).
//
// There are no authorization identifiers yet (#732), so the owner of all of
// the schemas is _SYSTEM, which is the default (and only) user (Description,
// 3). It is the special grantor value of the standard. You can write it only
// as a delimited identifier, so it cannot be the same as a user that a later
// version adds. The standard makes the INFORMATION_SCHEMA its own owner, which
// is not the same:
//
//   ISO/IEC 9075-11:2006, 5.1, INFORMATION_SCHEMA Schema
//
// The default character set of every schema is UTF8 (Description, 4), which is
// the only one (see CHARACTER_SETS). A schema cannot have a
// <schema path specification>, so SQL_PATH is NULL (Description, 5.b).
//
// The view only has the schemas owned by the current user, which is every one.
fn (mut catalog CatalogConnection) register_schemata_view() ! {
	c := &catalog
	id := information_schema_sql_identifier
	catalog.add_information_schema_table('CREATE TABLE SCHEMATA (
		CATALOG_NAME ${id} NOT NULL,
		SCHEMA_NAME ${id} NOT NULL,
		SCHEMA_OWNER ${id} NOT NULL,
		DEFAULT_CHARACTER_SET_CATALOG ${id} NOT NULL,
		DEFAULT_CHARACTER_SET_SCHEMA ${id} NOT NULL,
		DEFAULT_CHARACTER_SET_NAME ${id} NOT NULL,
		SQL_PATH ${information_schema_character_data}
	)',
		fn [c] (mut t VirtualTable) ! {
			mut names := c.storage.schemas.keys()
			// A file from before the VSQL schema could already have a schema with
			// that name.
			for name in system_schema_names {
				if name !in names {
					names << name
				}
			}
			names.sort()
			for name in names {
				// The catalog of the temporary objects has copies of the schemas
				// that are not temporary.
				if is_temporary_catalog(c.catalog_name) && !c.storage.schemas[name].is_temporary {
					continue
				}
				// A schema without a DEFAULT CHARACTER SET (and a system schema)
				// has UTF8.
				character_set := type_character_set(c.storage.schemas[name].character_set)
				t.next_values([
					new_varchar_value(c.catalog_name), // CATALOG_NAME
					new_varchar_value(name), // SCHEMA_NAME
					new_varchar_value('_SYSTEM'), // SCHEMA_OWNER
					new_varchar_value(c.catalog_name), // DEFAULT_CHARACTER_SET_CATALOG
					new_varchar_value(character_set.schema), // DEFAULT_CHARACTER_SET_SCHEMA
					new_varchar_value(character_set.name), // DEFAULT_CHARACTER_SET_NAME
					new_null_value(.is_varchar), // SQL_PATH
				])
			}
			t.done()
		})!
}
