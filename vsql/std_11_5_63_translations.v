module vsql

// ISO/IEC 9075-11:2006, 5.63, TRANSLATIONS view
//
// The TRANSLATIONS view describes the transliterations of the catalog
// (ISO/IEC 9075-11:2006, 6.52, TRANSLATIONS base table). The transliterations
// of the INFORMATION_SCHEMA (see builtin_transliterations) come first, then
// the translations that CREATE TRANSLATION created, ordered by their schema
// and name (Description, 1). Each row has the source and target character
// sets (Description, 2 and 3), and the routine of the transliteration
// (Description, 4):
//
// - A function of the VSQL schema has its specific name (see
//   vsql_routine_specific_name), if the connection registered it. If not, it
//   has the name of the function.
// - A transliteration of the INFORMATION_SCHEMA is its own routine, which is
//   in the INFORMATION_SCHEMA.
//
// ISO/IEC 9075-11:2006, 6.52, TRANSLATIONS base table, Description, 1, 2, 3 and 4
//
// The view only has the translations that the current user has the USAGE
// privilege on. There are no privileges (#732), so it has every one.
fn (mut catalog CatalogConnection) register_translations_view() ! {
	mut c := &catalog
	id := information_schema_sql_identifier
	catalog.add_information_schema_table('CREATE TABLE TRANSLATIONS (
		TRANSLATION_CATALOG ${id} NOT NULL,
		TRANSLATION_SCHEMA ${id} NOT NULL,
		TRANSLATION_NAME ${id} NOT NULL,
		SOURCE_CHARACTER_SET_CATALOG ${id} NOT NULL,
		SOURCE_CHARACTER_SET_SCHEMA ${id} NOT NULL,
		SOURCE_CHARACTER_SET_NAME ${id} NOT NULL,
		TARGET_CHARACTER_SET_CATALOG ${id} NOT NULL,
		TARGET_CHARACTER_SET_SCHEMA ${id} NOT NULL,
		TARGET_CHARACTER_SET_NAME ${id} NOT NULL,
		TRANSLATION_SOURCE_CATALOG ${id} NOT NULL,
		TRANSLATION_SOURCE_SCHEMA ${id} NOT NULL,
		TRANSLATION_SOURCE_NAME ${id} NOT NULL
	)',
		fn [mut c] (mut t VirtualTable) ! {
			mut translations := []Translation{}
			for name in builtin_transliterations {
				identifier := Identifier{
					schema_name: information_schema_name
					entity_name: name
				}
				translations << Translation{
					name:            identifier
					function_schema: information_schema_name
					function_name:   name
				}
			}
			translations << c.storage.translations()!
			for translation in translations {
				source := type_character_set(translation.source)
				target := type_character_set(translation.target)
				t.next_values([
					new_varchar_value(c.catalog_name), // TRANSLATION_CATALOG
					new_varchar_value(translation.name.schema_name), // TRANSLATION_SCHEMA
					new_varchar_value(translation.name.entity_name), // TRANSLATION_NAME
					new_varchar_value(c.catalog_name), // SOURCE_CHARACTER_SET_CATALOG
					new_varchar_value(source.schema), // SOURCE_CHARACTER_SET_SCHEMA
					new_varchar_value(source.name), // SOURCE_CHARACTER_SET_NAME
					new_varchar_value(c.catalog_name), // TARGET_CHARACTER_SET_CATALOG
					new_varchar_value(target.schema), // TARGET_CHARACTER_SET_SCHEMA
					new_varchar_value(target.name), // TARGET_CHARACTER_SET_NAME
					new_varchar_value(c.catalog_name), // TRANSLATION_SOURCE_CATALOG
					new_varchar_value(translation.function_schema), // TRANSLATION_SOURCE_SCHEMA
					new_varchar_value(translation_source_name(t.conn, translation)), // TRANSLATION_SOURCE_NAME
				])
			}
			t.done()
		})!
}

// translation_source_name is the specific name of the routine of a
// translation (see register_translations_view).
fn translation_source_name(conn &Connection, translation Translation) string {
	if translation.function_schema == vsql_schema_name {
		f := conn.designated_function(SpecificRoutineDesignator{
			name:      Identifier{
				schema_name: vsql_schema_name
				entity_name: translation.function_name
			}
			arg_types: translation.arg_types
		}) or { return translation.function_name }

		return conn.vsql_routine_specific_name(f)
	}

	return translation.function_name
}
