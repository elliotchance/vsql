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
			// A local, because -autofree does not free a call result that is the
			// source of a for-in loop.
			collations := c.all_collations()
			for collation in collations {
				// ISO/IEC 9075-11:2006, 6.16, COLLATIONS base table, Description, 2
				pad := if collation.collation & collation_no_pad != 0 {
					'NO PAD'
				} else {
					'PAD SPACE'
				}
				// A local, because -autofree frees a local after next_values,
				// but not a call result or an array literal (next_values copies
				// the values).
				view_row := [
					new_varchar_value(c.catalog_name), // COLLATION_CATALOG
					new_varchar_value(collation.name.schema_name), // COLLATION_SCHEMA
					new_varchar_value(collation.name.entity_name), // COLLATION_NAME
					new_varchar_value(pad), // PAD_ATTRIBUTE
				]
				t.next_values(view_row)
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
			// A local, because -autofree does not free a call result that is the
			// source of a for-in loop.
			collations := c.all_collations()
			for collation in collations {
				for name in character_set_names {
					// A local, because -autofree frees a local after next_values,
					// but not a call result or an array literal (next_values copies
					// the values).
					view_row := [
						new_varchar_value(c.catalog_name), // COLLATION_CATALOG
						new_varchar_value(collation.name.schema_name), // COLLATION_SCHEMA
						new_varchar_value(collation.name.entity_name), // COLLATION_NAME
						new_varchar_value(c.catalog_name), // CHARACTER_SET_CATALOG
						new_varchar_value(information_schema_name), // CHARACTER_SET_SCHEMA
						new_varchar_value(name), // CHARACTER_SET_NAME
					]
					t.next_values(view_row)
				}
			}
			t.done()
		})!
}

// all_collations is the collations of INFORMATION_SCHEMA, and then the other
// collations of the catalog, sorted by their schema and name.
fn (c &CatalogConnection) all_collations() []CollationObject {
	mut created := c.storage.collations.values()
	created.sort_with_compare(fn (a &CollationObject, b &CollationObject) int {
		// Locals, because -autofree does not free a call result that is a
		// receiver or an argument.
		a_id := a.name.storage_id()
		b_id := b.name.storage_id()
		return a_id.compare(b_id)
	})
	// Loops, because -autofree does not free a struct literal in a map(), or
	// each element of an array that "<<" adds.
	mut collations := []CollationObject{cap: builtin_collations.len + created.len}
	for builtin in builtin_collations {
		collations << CollationObject{
			name:      Identifier{
				schema_name: information_schema_name
				entity_name: builtin.name
			}
			collation: builtin.collation
		}
	}
	for collation in created {
		collations << collation
	}

	return collations
}
