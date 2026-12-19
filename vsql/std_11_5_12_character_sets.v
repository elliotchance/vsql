module vsql

// ISO/IEC 9075-11:2006, 5.12, CHARACTER_SETS view
//
// The CHARACTER_SETS view describes the character sets of the catalog
// (ISO/IEC 9075-11:2006, 6.11, CHARACTER_SETS base table). All of the character
// sets are in the INFORMATION_SCHEMA (the same as the CHARACTER_SET_SCHEMA in
// the COLUMNS view):
//
// - UTF8, whose repertoire is UCS and whose form of use is UTF8. It is the
//   character set of every value.
// - SQL_CHARACTER, the <standard character set name> of the SQL language. Its
//   repertoire is the <SQL language character>s (see is_sql_character).
// - SQL_TEXT and SQL_IDENTIFIER, the <implementation-defined character set
//   name>s of character string literals and of identifiers. vsql implements
//   both with the same repertoire and form of use as UTF8.
//
// The description of a character set is its row (Description, 1-3). Base
// tables that exist only as this view describe the repertoire and the form of
// use:
//
//   ISO/IEC 9075-11:2006, 6.9, CHARACTER_ENCODING_FORMS base table
//   ISO/IEC 9075-11:2006, 6.10, CHARACTER_REPERTOIRES base table
//
// The default collation of each character set is UCS_BASIC, also in the
// INFORMATION_SCHEMA (Description, 4). vsql compares strings by their code
// points, which is UCS_BASIC. It has the PAD SPACE characteristic (so 'a' = 'a
// '), because the standard lets each implementation decide this for a default
// collation.
//
// The view only has the character sets that the current user has the USAGE
// privilege on. There are no privileges (#732), so it has every one.
fn (mut catalog CatalogConnection) register_character_sets_view() ! {
	mut c := &catalog
	id := information_schema_sql_identifier
	catalog.add_information_schema_table('CREATE TABLE CHARACTER_SETS (
		CHARACTER_SET_CATALOG ${id} NOT NULL,
		CHARACTER_SET_SCHEMA ${id} NOT NULL,
		CHARACTER_SET_NAME ${id} NOT NULL,
		CHARACTER_REPERTOIRE ${id} NOT NULL,
		FORM_OF_USE ${id} NOT NULL,
		DEFAULT_COLLATE_CATALOG ${id} NOT NULL,
		DEFAULT_COLLATE_SCHEMA ${id} NOT NULL,
		DEFAULT_COLLATE_NAME ${id} NOT NULL
	)',
		fn [mut c] (mut t VirtualTable) ! {
			// The name and the repertoire of each character set. SQL_CHARACTER
			// is the characters of the SQL language, and the others are UCS in
			// vsql. The order is the order of character_set_names.
			for name in character_set_names {
				repertoire := if name == sql_character_set_name { 'SQL_CHARACTER' } else { 'UCS' }
				// A local, because -autofree does not free an array literal that
				// is an argument (https://github.com/vlang/v/issues/33491).
				row_values := [
					new_varchar_value(c.catalog_name), // CHARACTER_SET_CATALOG
					new_varchar_value(information_schema_name), // CHARACTER_SET_SCHEMA
					new_varchar_value(name), // CHARACTER_SET_NAME
					new_varchar_value(repertoire), // CHARACTER_REPERTOIRE
					new_varchar_value('UTF8'), // FORM_OF_USE
					new_varchar_value(c.catalog_name), // DEFAULT_COLLATE_CATALOG
					new_varchar_value(information_schema_name), // DEFAULT_COLLATE_SCHEMA
					new_varchar_value('UCS_BASIC'), // DEFAULT_COLLATE_NAME
				]
				t.next_values(row_values)
			}

			// Then the character sets that CREATE CHARACTER SET created,
			// ordered by their schema and name. Each one is a copy of UTF8,
			// SQL_TEXT or SQL_IDENTIFIER, so its repertoire is UCS.
			for character_set in c.storage.character_sets()! {
				// A local, because -autofree does not free an array literal that
				// is an argument (https://github.com/vlang/v/issues/33491).
				row_values := [
					new_varchar_value(c.catalog_name), // CHARACTER_SET_CATALOG
					new_varchar_value(character_set.name.schema_name), // CHARACTER_SET_SCHEMA
					new_varchar_value(character_set.name.entity_name), // CHARACTER_SET_NAME
					new_varchar_value('UCS'), // CHARACTER_REPERTOIRE
					new_varchar_value('UTF8'), // FORM_OF_USE
					new_varchar_value(c.catalog_name), // DEFAULT_COLLATE_CATALOG
					new_varchar_value(information_schema_name), // DEFAULT_COLLATE_SCHEMA
					new_varchar_value('UCS_BASIC'), // DEFAULT_COLLATE_NAME
				]
				t.next_values(row_values)
			}
			t.done()
		})!
}
