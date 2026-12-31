module vsql

// ISO/IEC 9075-11:2006, 5.15, COLLATIONS view
// ISO/IEC 9075-11:2006, 5.16, COLLATION_CHARACTER_SET_APPLICABILITY view
//
// The COLLATIONS view describes the collations of the catalog (ISO/IEC
// 9075-11:2006, 6.16, COLLATIONS base table). They are the collations of
// INFORMATION_SCHEMA (see builtin_collations), and the collations that CREATE
// COLLATION made. Each one compares the code points of a string, so it is a
// collation of each character set of vsql (see character_set_names). Thus, the
// COLLATION_CHARACTER_SET_APPLICABILITY view has one row for each collation
// and character set (ISO/IEC 9075-11:2006, 6.17,
// COLLATION_CHARACTER_SET_APPLICABILITY base table).
//
// The views only have the collations that the current user has the USAGE
// privilege on. There are no privileges (#732), so they have every one.
fn (mut catalog CatalogConnection) register_collations_views() ! {
	c := &catalog
	id := information_schema_sql_identifier
	cd := information_schema_character_data
	catalog.add_information_schema_table('CREATE TABLE COLLATIONS (
		COLLATION_CATALOG ${id} NOT NULL,
		COLLATION_SCHEMA ${id} NOT NULL,
		COLLATION_NAME ${id} NOT NULL,
		PAD_ATTRIBUTE ${cd} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			for collation in c.all_collations() {
				// ISO/IEC 9075-11:2006, 6.16, COLLATIONS base table, Description, 2
				pad := if collation.collation & collation_no_pad != 0 {
					'NO PAD'
				} else {
					'PAD SPACE'
				}
				t.next_values([
					new_varchar_value(c.catalog_name), // COLLATION_CATALOG
					new_varchar_value(collation.name.schema_name), // COLLATION_SCHEMA
					new_varchar_value(collation.name.entity_name), // COLLATION_NAME
					new_varchar_value(pad), // PAD_ATTRIBUTE
				])
			}
			t.done()
		})!

	catalog.add_information_schema_table('CREATE TABLE COLLATION_CHARACTER_SET_APPLICABILITY (
		COLLATION_CATALOG ${id} NOT NULL,
		COLLATION_SCHEMA ${id} NOT NULL,
		COLLATION_NAME ${id} NOT NULL,
		CHARACTER_SET_CATALOG ${id} NOT NULL,
		CHARACTER_SET_SCHEMA ${id} NOT NULL,
		CHARACTER_SET_NAME ${id} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			for collation in c.all_collations() {
				for name in character_set_names {
					t.next_values([
						new_varchar_value(c.catalog_name), // COLLATION_CATALOG
						new_varchar_value(collation.name.schema_name), // COLLATION_SCHEMA
						new_varchar_value(collation.name.entity_name), // COLLATION_NAME
						new_varchar_value(c.catalog_name), // CHARACTER_SET_CATALOG
						new_varchar_value(information_schema_name), // CHARACTER_SET_SCHEMA
						new_varchar_value(name), // CHARACTER_SET_NAME
					])
				}
			}
			t.done()
		})!
}

// all_collations is the collations of INFORMATION_SCHEMA, and then the other
// collations of the catalog, sorted by their schema and name.
fn (c &CatalogConnection) all_collations() []CollationObject {
	mut collations := []CollationObject{}
	for builtin in builtin_collations {
		name := Identifier{
			schema_name: information_schema_name
			entity_name: builtin.name
		}
		collations << CollationObject{
			name:      name
			collation: builtin.collation
		}
	}
	mut created := c.storage.collations.values()
	created.sort_with_compare(fn (a &CollationObject, b &CollationObject) int {
		return a.name.storage_id().compare(b.name.storage_id())
	})
	collations << created

	return collations
}
