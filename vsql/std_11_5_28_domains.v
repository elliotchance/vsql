module vsql

// ISO/IEC 9075-11:2006, 5.28, DOMAINS view
//
// The DOMAINS view has a row for each domain (CREATE DOMAIN), ordered by schema
// and name (Description, 1 of ISO/IEC 9075-11:2006, 6.25, DOMAINS base table).
// The data type has the same description as the data type of a column (see
// data_type_descriptor). DOMAIN_DEFAULT is the text of the default (Description,
// 3), or NULL.
//
// The view only has the domains that the current user has the USAGE privilege
// on. There are no privileges (#732), so it has every domain.
fn (mut catalog CatalogConnection) register_domains_view() ! {
	c := &catalog
	id := information_schema_sql_identifier
	cd := information_schema_character_data
	cn := information_schema_cardinal_number
	catalog.add_information_schema_table('CREATE TABLE DOMAINS (
		DOMAIN_CATALOG ${id} NOT NULL,
		DOMAIN_SCHEMA ${id} NOT NULL,
		DOMAIN_NAME ${id} NOT NULL,
		DATA_TYPE ${cd} NOT NULL,
		CHARACTER_MAXIMUM_LENGTH ${cn},
		CHARACTER_OCTET_LENGTH ${cn},
		NUMERIC_PRECISION ${cn},
		NUMERIC_PRECISION_RADIX ${cn},
		NUMERIC_SCALE ${cn},
		DATETIME_PRECISION ${cn},
		INTERVAL_TYPE ${cd},
		INTERVAL_PRECISION ${cn},
		CHARACTER_SET_CATALOG ${id},
		CHARACTER_SET_SCHEMA ${id},
		CHARACTER_SET_NAME ${id},
		COLLATION_CATALOG ${id},
		COLLATION_SCHEMA ${id},
		COLLATION_NAME ${id},
		DOMAIN_DEFAULT ${cd}
	)',
		fn [c] (mut t VirtualTable) ! {
			for domain in c.sorted_domains() {
				mut row := [
					new_varchar_value(c.catalog_name), // DOMAIN_CATALOG
					new_varchar_value(domain.name.schema_name), // DOMAIN_SCHEMA
					new_varchar_value(domain.name.entity_name), // DOMAIN_NAME
				]
				row << data_type_descriptor(c.catalog_name, domain.typ)
				row << optional_varchar_value(domain.default_value != none, domain.default_text) // DOMAIN_DEFAULT
				t.next_values(row)
			}
			t.done()
		})!
}

// sorted_domains are the domains of the catalog, ordered by schema and name.
fn (catalog &CatalogConnection) sorted_domains() []Domain {
	mut domains := catalog.storage.domains.values()
	domains.sort_with_compare(fn (a &Domain, b &Domain) int {
		if a.name.schema_name != b.name.schema_name {
			return if a.name.schema_name < b.name.schema_name { -1 } else { 1 }
		}

		return if a.name.entity_name < b.name.entity_name { -1 } else { 1 }
	})

	return domains
}
