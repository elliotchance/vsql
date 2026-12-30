module vsql

// ISO/IEC 9075-2:2023, 11.36, <set domain default clause>
//
// This file contains SET DEFAULT, which sets the default of a domain.

struct SetDomainDefaultClause {
	default_clause DefaultClause
}

// execute sets the default of the domain, and of each column that has the
// default of the domain. The other columns keep their own default.
//
// ISO/IEC 9075-2:2023, 11.36, <set domain default clause>, General Rules, 1 and 2
fn (c SetDomainDefaultClause) execute(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	new_domain := Domain{
		...domain
		default_value: new_ref(c.default_clause.option)
		default_text:  c.default_clause.text
	}
	check_default_clause(mut conn, new_domain.value_table().columns[0])!
	catalog.storage.update_domain(new_domain)!

	for table in catalog.storage.tables_with_domain(domain) {
		catalog.storage.update_table(Table{
			...table
			columns: table.columns.map(if it.has_default_of(domain) {
				Column{
					...it
					default_value: new_domain.default_value
					default_text:  new_domain.default_text
				}
			} else {
				it
			})
		})!
	}
}

// has_default_of is true if the column uses the domain and does not have its
// own default. The file does not show which default a column got from its
// domain. Thus, a DEFAULT that is the same as the default of the domain is not
// the column's own default. An identity or generated column has no default.
fn (c Column) has_default_of(domain Domain) bool {
	return c.uses_domain(domain.name.storage_id()) && c.identity == none && c.generated == none
		&& (c.default_value == none || c.default_text == domain.default_text)
}
