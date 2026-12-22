module vsql

// ISO/IEC 9075-2:2023, 11.38, <add domain constraint definition>
//
// This file contains ADD CONSTRAINT, which adds a CHECK or NOT NULL constraint
// to a domain.

struct AddDomainConstraintDefinition {
	// name is the <constraint name definition>, which is empty if the
	// constraint has no name.
	name Identifier
	// characteristics are the <constraint characteristics>.
	characteristics ConstraintCharacteristics
	// check is the CHECK constraint, or none for NOT NULL.
	check ?CheckConstraintDefinition
}

// execute adds the constraint to the domain. Each column that uses the domain
// gets it too, and each row of the table must satisfy it (see
// add_domain_check and set_domain_not_null).
fn (a AddDomainConstraintDefinition) execute(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	if a.name.entity_name != '' && a.name.entity_name in domain.constraint_names() {
		return sqlstate_42710('constraint', a.name.entity_name)
	}
	if check := a.check {
		constraint := CheckConstraintDefinition{
			...check
			name:            a.name
			characteristics: a.characteristics
		}
		mut checks := domain.check_constraints.clone()
		checks << constraint
		new_domain := Domain{
			...domain
			check_constraints: checks
		}
		add_domain_check(mut conn, mut catalog, domain, new_domain, constraint)!
		catalog.storage.update_domain(new_domain)!
	} else {
		if domain.not_null {
			return sqlstate_42710('constraint', 'NOT NULL on ${domain.name}')
		}
		set_domain_not_null(mut conn, mut catalog, domain)!
		catalog.storage.update_domain(Domain{
			...domain
			not_null:                 true
			not_null_name:            a.name.entity_name
			not_null_characteristics: a.characteristics
		})!
	}
}

// add_domain_check adds the CHECK constraint of the new definition of the
// domain to each column that uses the domain. It checks every row of the table
// (see replace_table_definition). Thus, it is an error if a row does not
// satisfy the constraint.
fn add_domain_check(mut conn Connection, mut catalog CatalogConnection, old Domain, new Domain, check CheckConstraintDefinition) ! {
	for table in domain_column_tables(catalog, old.name) {
		mut new_table := Table{
			...table
		}
		for i in domain_columns(table, old.name) {
			column_name := table.columns[i].name.sub_entity_name
			new_table.check_constraints << new.check_for_column(check, column_name)!
		}
		new_table.name_constraints(catalog.storage.schema_constraint_names(new_table.name),
			catalog.storage.schema_index_names(new_table.name)!)!
		check_new_check_constraints(mut conn, new_table, table.check_constraints.len)!
		replace_table_definition(mut conn, mut catalog, table, new_table)!
	}
}

// add_domain_constraint_definition is an <add domain constraint definition>.
fn (mut p Parser) add_domain_constraint_definition() !AddDomainConstraintDefinition {
	p.expect(token_add)!
	mut name := Identifier{}
	if p.accept(token_constraint) {
		name = p.constraint_name()!
	}
	mut characteristics := ConstraintCharacteristics{}
	if p.peek() == token_not {
		p.pos++
		p.expect(token_null)!
		p.flag('V605-01')
		for p.at_constraint_characteristic() {
			characteristics = characteristics.add(p.constraint_characteristic()!)!
		}

		return AddDomainConstraintDefinition{
			name:            name
			characteristics: characteristics
		}
	}

	// VALUE is the value of the domain in the CHECK (see domain_definition).
	p.value_is_identifier = true
	check := p.check_constraint_definition()!
	p.value_is_identifier = false
	for p.at_constraint_characteristic() {
		characteristics = characteristics.add(p.constraint_characteristic()!)!
	}

	return AddDomainConstraintDefinition{
		name:            name
		characteristics: characteristics
		check:           check
	}
}
