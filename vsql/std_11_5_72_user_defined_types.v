module vsql

// ISO/IEC 9075-11:2006, 5.72, USER_DEFINED_TYPES view
// ISO/IEC 9075-11:2006, 6.61, USER_DEFINED_TYPES base table
//
// The USER_DEFINED_TYPES view has a row for each distinct type (CREATE TYPE),
// ordered by schema and name. The columns that describe a data type are for its
// source type. There are no structured types (S023), so a type is always
// instantiable and final, and has no reference type (Description, 1 to 5, 9 and
// 10 of ISO/IEC 9075-11:2006, 6.61, USER_DEFINED_TYPES base table).
//
// Two values of the type have the order of their source type, which is an
// ordering with a map function. Two large objects can only be equal or not
// equal. The map function is the cast to the source type. It is not a routine of
// the catalog, so the ORDERING_ROUTINE columns are NULL (Description, 6 to 8).
//
// The view only has the types that the current user has the USAGE privilege
// on. There are no privileges (#732), so it has every type.
//
// ISO/IEC 9075-2:2023, 11.51, <user-defined type definition>, General Rules, 2.c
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
			mut types := c.storage.distinct_types.values()
			types.sort_with_compare(fn (a &DistinctType, b &DistinctType) int {
				if a.name.schema_name != b.name.schema_name {
					return if a.name.schema_name < b.name.schema_name { -1 } else { 1 }
				}

				return if a.name.entity_name < b.name.entity_name { -1 } else { 1 }
			})
			for typ in types {
				mut row := [
					new_varchar_value(c.catalog_name), // USER_DEFINED_TYPE_CATALOG
					new_varchar_value(typ.name.schema_name), // USER_DEFINED_TYPE_SCHEMA
					new_varchar_value(typ.name.entity_name), // USER_DEFINED_TYPE_NAME
					new_varchar_value('DISTINCT'), // USER_DEFINED_TYPE_CATEGORY
					yes_or_no(true), // IS_INSTANTIABLE
					yes_or_no(true), // IS_FINAL
					new_varchar_value(if typ.typ.typ.is_lob() { 'EQUALS' } else { 'FULL' }), // ORDERING_FORM
					new_varchar_value('MAP'), // ORDERING_CATEGORY
					new_null_value(.is_varchar), // ORDERING_ROUTINE_CATALOG
					new_null_value(.is_varchar), // ORDERING_ROUTINE_SCHEMA
					new_null_value(.is_varchar), // ORDERING_ROUTINE_NAME
					new_null_value(.is_varchar), // REFERENCE_TYPE
				]
				row << routine_data_type(c.catalog_name, typ.typ)
				t.next_values(row)
			}
			t.done()
		})!
}
