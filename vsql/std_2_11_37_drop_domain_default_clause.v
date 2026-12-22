module vsql

// ISO/IEC 9075-2:2023, 11.37, <drop domain default clause>
//
// This file contains DROP DEFAULT, which removes the default of a domain.

struct DropDomainDefaultClause {}

// execute removes the default of the domain. Each column that uses the domain
// and has no default of its own gets the default of the domain, because its
// descriptor keeps it (GR 2). A column that has its own default keeps it. The
// domain must have a default (which can be DEFAULT NULL).
fn (c DropDomainDefaultClause) execute(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	default := domain.default_value or {
		return sqlstate_42601('domain ${domain.name} has no DEFAULT')
	}

	for table in domain_column_tables(catalog, domain.name) {
		mut columns := table.columns.clone()
		mut changed := false
		for i in domain_columns(table, domain.name) {
			// An identity or generated column has its own value.
			if columns[i].identity != none || columns[i].generated != none {
				continue
			}
			// The column descriptor does not already contain a default value.
			if columns[i].default_value == none {
				columns[i] = Column{
					...columns[i]
					default_value: default
					default_text:  domain.default_text
				}
				changed = true
			}
		}
		if changed {
			catalog.storage.update_table(Table{
				...table
				columns: columns
			})!
		}
	}

	catalog.storage.update_domain(Domain{
		...domain
		default_value: none
		default_text:  ''
	})!
}

// drop_domain_default_clause is a <drop domain default clause>.
fn (mut p Parser) drop_domain_default_clause() !DropDomainDefaultClause {
	p.expect(token_drop)!
	p.expect(token_default)!

	return DropDomainDefaultClause{}
}
