module vsql

// ISO/IEC 9075-2:2023, 11.38, <add domain constraint definition>
//
// This file contains ADD, which adds a constraint to a domain.

struct AddDomainConstraintDefinition {
	// constraint is a CHECK, or a NOT NULL (V124-02).
	constraint ColumnConstraint
}

// execute adds the constraint to the domain, and to each table for each column
// that uses the domain. All of the rows must satisfy the constraint.
//
// A temporary table does not keep the name of a permanent domain (see
// Connection.with_domain_types). Thus, it does not get the constraint, and it
// does not prevent it (Syntax Rules, 3).
//
// ISO/IEC 9075-2:2023, 11.38, <add domain constraint definition>, Syntax Rules, 1 and 3
// ISO/IEC 9075-2:2023, 11.38, <add domain constraint definition>, General Rules, 1 and 2
fn (d AddDomainConstraintDefinition) execute(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	mut checks := []CheckConstraintDefinition{}
	mut not_null := ?NotNullConstraint(none)
	constraint := d.constraint
	if constraint is NotNullConstraint {
		if domain.not_null != none {
			return sqlstate_42601('a domain cannot have more than one NOT NULL')
		}
		not_null = constraint
	} else {
		checks << constraint as CheckConstraintDefinition
	}

	// added is a domain that has only the new constraint.
	added := Domain{
		name:              domain.name
		typ:               domain.typ
		not_null:          not_null
		check_constraints: checks
	}
	conn.check_domain_constraint_names(added)!
	conn.check_domain_not_in_use(added)!

	mut all_checks := domain.check_constraints.clone()
	all_checks << checks
	catalog.storage.update_domain(Domain{
		...domain
		not_null:          if not_null == none { domain.not_null } else { not_null }
		check_constraints: all_checks
	})!

	for table in catalog.storage.tables_with_domain(domain) {
		elements := table.elements_with_domain_constraints(added)!
		if elements.len > table.elements().len {
			replace_table_elements(mut conn, mut catalog, table, elements)!
		}
	}
}

// check_domain_not_in_use checks the CHECK constraints that ALTER DOMAIN adds. A
// CHECK of a domain cannot use the same domain, because the CAST would check
// itself again without an end. The CHECK can use the domain in a CAST, or
// through a function or a different domain (see Compiler.cast_domain).
//
// ISO/IEC 9075-2:2023, 11.38, <add domain constraint definition>, Syntax Rules, 2
fn (mut conn Connection) check_domain_not_in_use(added Domain) ! {
	conn.altered_domain = added.name
	defer {
		conn.altered_domain = Identifier{}
	}

	check_new_check_constraints(mut conn, added.value_table(), 0)!
}

// elements_with_domain_constraints are the elements of the table, with the
// constraints of added for each column that uses that domain. A column that
// already is NOT NULL does not change.
fn (t Table) elements_with_domain_constraints(added Domain) ![]TableElement {
	id := added.name.storage_id()
	mut elements := []TableElement{}
	mut new_elements := []TableElement{}
	for element in t.elements() {
		if element is Column && element.uses_domain(id) {
			column := element.name.sub_entity_name
			for check in added.column_checks(column)! {
				new_elements << TableElement(check)
			}
			if not_null := added.not_null {
				if !t.has_not_null(element) {
					elements << TableElement(Column{
						...element
						not_null: true
					})
					new_elements << TableElement(NotNullConstraint{
						column:          column
						characteristics: not_null.characteristics
					})
					continue
				}
			}
		}
		elements << element
	}
	elements << new_elements

	return elements
}
