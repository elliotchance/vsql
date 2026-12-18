module vsql

// ISO/IEC 9075-11:2006, 5.72, USER_DEFINED_TYPES view
// ISO/IEC 9075-11:2006, 6.61, USER_DEFINED_TYPES base table
//
// The USER_DEFINED_TYPES view has a row for each user-defined type (CREATE
// TYPE), ordered by schema and name (Description, 1 of ISO/IEC 9075-11:2006,
// 6.61, USER_DEFINED_TYPES base table). vsql has distinct types (S011), so
// USER_DEFINED_TYPE_CATEGORY is DISTINCT, and a distinct type is instantiable
// and final. The data type has the same description as the data type of a
// column (see data_type_descriptor), for the source type of the distinct type.
// There are no reference types (S041), so REFERENCE_TYPE is NULL, and vsql does
// not define an ordering (F854), so the ORDERING fields are NULL.
//
// The view only has the types that the current user has the USAGE privilege
// on. There are no privileges (#732), so it has every type.
fn (mut catalog CatalogConnection) register_user_defined_types_view() ! {
	mut c := &catalog
	id := information_schema_sql_identifier
	cd := information_schema_character_data
	cn := information_schema_cardinal_number
	yn := information_schema_yes_or_no
	catalog.add_information_schema_table('CREATE TABLE USER_DEFINED_TYPES (
		USER_DEFINED_TYPE_CATALOG ${id} NOT NULL,
		USER_DEFINED_TYPE_SCHEMA ${id} NOT NULL,
		USER_DEFINED_TYPE_NAME ${id} NOT NULL,
		USER_DEFINED_TYPE_CATEGORY ${cd} NOT NULL,
		IS_INSTANTIABLE ${yn} NOT NULL,
		IS_FINAL ${yn},
		ORDERING_FORM ${cd},
		ORDERING_CATEGORY ${cd},
		ORDERING_ROUTINE_CATALOG ${id},
		ORDERING_ROUTINE_SCHEMA ${id},
		ORDERING_ROUTINE_NAME ${id},
		REFERENCE_TYPE ${id},
		DATA_TYPE ${cd} NOT NULL,
		CHARACTER_MAXIMUM_LENGTH ${cn},
		CHARACTER_OCTET_LENGTH ${cn},
		CHARACTER_SET_CATALOG ${id},
		CHARACTER_SET_SCHEMA ${id},
		CHARACTER_SET_NAME ${id},
		COLLATION_CATALOG ${id},
		COLLATION_SCHEMA ${id},
		COLLATION_NAME ${id},
		NUMERIC_PRECISION ${cn},
		NUMERIC_PRECISION_RADIX ${cn},
		NUMERIC_SCALE ${cn},
		DATETIME_PRECISION ${cn},
		INTERVAL_TYPE ${cd},
		INTERVAL_PRECISION ${cn}
	)',
		fn [mut c] (mut t VirtualTable) ! {
			mut types := c.storage.all_distinct_types()
			types.sort_with_compare(fn (a &DistinctType, b &DistinctType) int {
				if a.name.schema_name != b.name.schema_name {
					return if a.name.schema_name < b.name.schema_name { -1 } else { 1 }
				}

				return if a.name.entity_name < b.name.entity_name { -1 } else { 1 }
			})
			for typ in types {
				descriptor := data_type_descriptor(c.catalog_name, typ.typ)
				mut row := [
					new_varchar_value(c.catalog_name), // USER_DEFINED_TYPE_CATALOG
					new_varchar_value(typ.name.schema_name), // USER_DEFINED_TYPE_SCHEMA
					new_varchar_value(typ.name.entity_name), // USER_DEFINED_TYPE_NAME
					new_varchar_value('DISTINCT'), // USER_DEFINED_TYPE_CATEGORY
					yes_or_no(true), // IS_INSTANTIABLE
					yes_or_no(true), // IS_FINAL
					new_null_value(.is_varchar), // ORDERING_FORM
					new_null_value(.is_varchar), // ORDERING_CATEGORY
					new_null_value(.is_varchar), // ORDERING_ROUTINE_CATALOG
					new_null_value(.is_varchar), // ORDERING_ROUTINE_SCHEMA
					new_null_value(.is_varchar), // ORDERING_ROUTINE_NAME
					new_null_value(.is_varchar), // REFERENCE_TYPE
				]
				row << [
					descriptor[0], // DATA_TYPE
					descriptor[1], // CHARACTER_MAXIMUM_LENGTH
					descriptor[2], // CHARACTER_OCTET_LENGTH
					descriptor[9], // CHARACTER_SET_CATALOG
					descriptor[10], // CHARACTER_SET_SCHEMA
					descriptor[11], // CHARACTER_SET_NAME
					descriptor[12], // COLLATION_CATALOG
					descriptor[13], // COLLATION_SCHEMA
					descriptor[14], // COLLATION_NAME
					descriptor[3], // NUMERIC_PRECISION
					descriptor[4], // NUMERIC_PRECISION_RADIX
					descriptor[5], // NUMERIC_SCALE
					descriptor[6], // DATETIME_PRECISION
					descriptor[7], // INTERVAL_TYPE
					descriptor[8], // INTERVAL_PRECISION
				]
				t.next_values(row)
			}
			t.done()
		})!
}
