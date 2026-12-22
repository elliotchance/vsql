module vsql

// ISO/IEC 9075-2:2023, 11.39, <drop domain constraint definition>
//
// This file contains DROP CONSTRAINT, which removes a CHECK or NOT NULL
// constraint from a domain.

// The standard has no drop behavior for DROP CONSTRAINT: GR 1 removes the
// constraint from the domain. RESTRICT and CASCADE are a PostgreSQL extension
// (V606-01). Without one, vsql also removes the constraint from the columns
// that use the domain, like CASCADE.
struct DropDomainConstraintDefinition {
	name     Identifier
	behavior string // '', CASCADE or RESTRICT
}

// execute removes the constraint from the domain. A column that uses the
// domain has the constraint, so RESTRICT is an error when there is such a
// column. CASCADE and the standard form also remove it from each of those
// columns (see drop_domain_check and drop_domain_not_null).
fn (d DropDomainConstraintDefinition) execute(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	kind, i := domain.find_constraint(d.name.entity_name)!
	tables := domain_column_tables(catalog, domain.name)
	if d.behavior == 'RESTRICT' && tables.len > 0 {
		return sqlstate_2bp01('constraint ${requote_identifier(d.name.entity_name)} on ${domain.name}')
	}
	match kind {
		.not_null {
			drop_domain_not_null(mut conn, mut catalog, domain)!
			catalog.storage.update_domain(Domain{
				...domain
				not_null:                 false
				not_null_name:            ''
				not_null_characteristics: ConstraintCharacteristics{}
			})!
		}
		.check {
			drop_domain_check(mut catalog, domain, domain.check_constraints[i])!
			mut checks := domain.check_constraints.clone()
			checks.delete(i)
			catalog.storage.update_domain(Domain{
				...domain
				check_constraints: checks
			})!
		}
	}
}

// drop_domain_check removes the CHECK constraint from each table with a column
// that uses the domain. The table has the constraint as a CHECK on the column
// (see Domain.check_for_column), so it is found by its search condition.
fn drop_domain_check(mut catalog CatalogConnection, domain Domain, check CheckConstraintDefinition) ! {
	for table in domain_column_tables(catalog, domain.name) {
		mut checks := table.check_constraints.clone()
		mut changed := false
		for i in domain_columns(table, domain.name) {
			column_name := table.columns[i].name.sub_entity_name
			text := domain.check_for_column(check, column_name)!.search_condition.pstr(map[string]Value{})
			for j, constraint in checks {
				if constraint.search_condition.pstr(map[string]Value{}) == text {
					checks.delete(j)
					changed = true
					break
				}
			}
		}
		if changed {
			catalog.storage.update_table(Table{
				...table
				check_constraints: checks
			})!
		}
	}
}

// drop_domain_constraint_definition is a <drop domain constraint definition>.
fn (mut p Parser) drop_domain_constraint_definition() !DropDomainConstraintDefinition {
	p.expect(token_drop)!
	p.expect(token_constraint)!
	name := p.constraint_name()!
	behavior := p.optional_drop_behavior() or { '' }
	if behavior != '' {
		p.flag('V606-01')
	}

	return DropDomainConstraintDefinition{
		name:     name
		behavior: behavior
	}
}
