module vsql

// ISO/IEC 9075-2:2023, 11.39, <drop domain constraint definition>
//
// This file contains DROP CONSTRAINT, which removes a constraint from a domain.

struct DropDomainConstraintDefinition {
	name Identifier
}

// execute removes the constraint from the domain, and from each table that has
// a copy of it.
//
// ISO/IEC 9075-2:2023, 11.39, <drop domain constraint definition>, Syntax Rules, 1 to 3
// ISO/IEC 9075-2:2023, 11.39, <drop domain constraint definition>, General Rules, 1 to 3
fn (d DropDomainConstraintDefinition) execute(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	in_schema := d.name.catalog_name in ['', domain.name.catalog_name]
		&& d.name.schema_name in ['', domain.name.schema_name]
	if not_null := domain.not_null {
		if in_schema && not_null.name.entity_name == d.name.entity_name {
			drop_domain_not_null(mut conn, mut catalog, domain)!
			return
		}
	}
	dropped := domain.check_constraints.filter(in_schema && it.name.entity_name == d.name.entity_name)
	if dropped.len == 0 {
		return sqlstate_42704('constraint', '${d.name} on ${domain.name}')
	}

	catalog.storage.update_domain(Domain{
		...domain
		check_constraints: domain.check_constraints.filter(it.name.entity_name != d.name.entity_name)
	})!
	for table in catalog.storage.tables_with_domain(domain) {
		catalog.storage.update_table(Table{
			...table
			check_constraints: table.checks_without_domain(Domain{
				...domain
				check_constraints: dropped
			})!
		})!
	}
}

// drop_domain_not_null removes the NOT NULL of the domain, if it has one, and of
// the columns that use the domain. A column of the PRIMARY KEY or an identity
// column stays NOT NULL.
//
// The file does not show if a column got its NOT NULL from the domain. Thus, a
// NOT NULL in the definition of the column is also removed.
//
// ISO/IEC 9075-2:2023, 11.39, <drop domain constraint definition>, General Rules, 2
fn drop_domain_not_null(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	if domain.not_null == none {
		return
	}

	catalog.storage.update_domain(Domain{
		...domain
		not_null: none
	})!
	id := domain.name.storage_id()
	for table in catalog.storage.tables_with_domain(domain) {
		mut new_table := Table{
			...table
			columns:              table.columns.clone()
			not_null_names:       table.not_null_names.clone()
			deferrable_not_nulls: table.deferrable_not_nulls.clone()
		}
		for i, column in table.columns {
			name := column.name.sub_entity_name
			if !column.uses_domain(id) || name in table.primary_key || column.identity != none {
				continue
			}
			new_table.columns[i] = Column{
				...column
				not_null: false
			}
			new_table.not_null_names.delete(name)
			new_table.deferrable_not_nulls.delete(name)
		}
		replace_table_definition(mut conn, mut catalog, table, new_table)!
	}
}

// checks_without_domain are the CHECK constraints of the table without the
// copies of the constraints of the domain (see Domain.column_checks). Only one
// constraint is removed for each copy. Thus, a table keeps its own constraint
// that is the same.
fn (t Table) checks_without_domain(domain Domain) ![]CheckConstraintDefinition {
	id := domain.name.storage_id()
	mut checks := t.check_constraints.clone()
	for column in t.columns {
		if !column.uses_domain(id) {
			continue
		}
		for domain_check in domain.column_checks(column.name.sub_entity_name)! {
			for i, check in checks {
				if check.str() == domain_check.str() {
					checks.delete(i)
					break
				}
			}
		}
	}

	return checks
}
