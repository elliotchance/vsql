module vsql

// ISO/IEC 9075-2:2023, 11.36, <set domain default clause>
//
// This file contains SET DEFAULT, which sets the default of a domain.

struct SetDomainDefaultClause {
	default_clause DefaultClause
}

// execute checks the default like the default of a CREATE DOMAIN, and sets it
// on the domain and on each column that uses it. A column that has its own
// default keeps it (see TableDefinition.resolve_domain_constraints).
fn (c SetDomainDefaultClause) execute(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	check_default_clause(mut conn, Column{
		name:          Identifier{
			entity_name:     domain.name.entity_name
			sub_entity_name: domain.name.entity_name
		}
		typ:           domain.typ
		default_value: new_ref(c.default_clause.option)
		default_text:  c.default_clause.text
	})!

	for table in domain_column_tables(catalog, domain.name) {
		mut columns := table.columns.clone()
		mut changed := false
		for i in domain_columns(table, domain.name) {
			// An identity or generated column has its own value.
			if columns[i].identity != none || columns[i].generated != none {
				continue
			}
			if columns[i].default_value == none || columns[i].default_text == domain.default_text {
				columns[i] = Column{
					...columns[i]
					default_value: new_ref(c.default_clause.option)
					default_text:  c.default_clause.text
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
		default_value: new_ref(c.default_clause.option)
		default_text:  c.default_clause.text
	})!
}

// set_domain_default_clause is a <set domain default clause>.
fn (mut p Parser) set_domain_default_clause() !SetDomainDefaultClause {
	p.expect(token_set)!

	return SetDomainDefaultClause{
		default_clause: p.default_clause()!
	}
}
