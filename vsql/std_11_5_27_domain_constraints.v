module vsql

// ISO/IEC 9075-11:2006, 5.27, DOMAIN_CONSTRAINTS view
// ISO/IEC 9075-11:2006, 6.24, DOMAIN_CONSTRAINTS base table, Description, 1 to 4
//
// The DOMAIN_CONSTRAINTS view has a row for each constraint of each domain. The
// domains are in the same order as in the DOMAINS view. The NOT NULL of a
// domain (V124-02) is before its CHECK constraints.
//
// The view only has the domains that the current user has the USAGE privilege
// on. There are no privileges (#732), so it has every domain.
fn (mut catalog CatalogConnection) register_domain_constraints_view() ! {
	c := &catalog
	id := information_schema_sql_identifier
	yn := information_schema_yes_or_no
	catalog.add_information_schema_table('CREATE TABLE DOMAIN_CONSTRAINTS (
		CONSTRAINT_CATALOG ${id} NOT NULL,
		CONSTRAINT_SCHEMA ${id} NOT NULL,
		CONSTRAINT_NAME ${id} NOT NULL,
		DOMAIN_CATALOG ${id} NOT NULL,
		DOMAIN_SCHEMA ${id} NOT NULL,
		DOMAIN_NAME ${id} NOT NULL,
		IS_DEFERRABLE ${yn} NOT NULL,
		INITIALLY_DEFERRED ${yn} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			for constraint in c.domain_constraints() {
				t.next_values([
					new_varchar_value(c.catalog_name), // CONSTRAINT_CATALOG
					new_varchar_value(constraint.domain.schema_name), // CONSTRAINT_SCHEMA
					new_varchar_value(constraint.name), // CONSTRAINT_NAME
					new_varchar_value(c.catalog_name), // DOMAIN_CATALOG
					new_varchar_value(constraint.domain.schema_name), // DOMAIN_SCHEMA
					new_varchar_value(constraint.domain.entity_name), // DOMAIN_NAME
					yes_or_no(constraint.characteristics.is_deferrable()), // IS_DEFERRABLE
					yes_or_no(constraint.characteristics.is_initially_deferred()), // INITIALLY_DEFERRED
				])
			}
			t.done()
		})!
}

// A DomainConstraint is a constraint of a domain, as the DOMAIN_CONSTRAINTS and
// CHECK_CONSTRAINTS views have it.
struct DomainConstraint {
	domain          Identifier
	name            string
	check_clause    string
	characteristics ConstraintCharacteristics
}

// domain_constraints are the constraints of all of the domains (see
// register_domain_constraints_view).
//
// The definition of a domain does not have a name for a constraint without a
// name. Such a constraint gets an implementation-dependent name here, which is
// like the name of a constraint of a table (see constraint_name). For domain D,
// these are D_NOT_NULL_1 and D_CHECK_1. The number is the first one that no
// other constraint in the schema uses. Thus, the name can be different after a
// change to the schema.
//
// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 8.a
fn (catalog &CatalogConnection) domain_constraints() []DomainConstraint {
	mut constraints := []DomainConstraint{}
	mut schema_name := ''
	mut used := map[string]bool{}
	for domain in catalog.sorted_domains() {
		if domain.name.schema_name != schema_name {
			schema_name = domain.name.schema_name
			used = map[string]bool{}
			// No table has an empty name, so these are the names of all of
			// the tables and domains in the schema.
			for name in catalog.storage.schema_constraint_names(Identifier{ schema_name: schema_name }) {
				used[name] = true
			}
		}
		table := domain.value_table()
		named := Table{
			name: domain.name
		}
		if not_null := domain.not_null {
			constraints << DomainConstraint{
				domain:          domain.name
				name:            domain_constraint_name(named, not_null.name, mut used,
					'NOT_NULL')
				check_clause:    '${requote_identifier(table.columns[0].name.sub_entity_name)} IS NOT NULL'
				characteristics: not_null.characteristics
			}
		}
		for check in domain.check_constraints {
			constraints << DomainConstraint{
				domain:          domain.name
				name:            domain_constraint_name(named, check.name, mut used,
					'CHECK')
				check_clause:    check.search_condition.pstr(map[string]Value{})
				characteristics: check.characteristics
			}
		}
	}

	return constraints
}

// domain_constraint_name is name, or a new name if it is empty. domain is a
// table with the name of the domain.
fn domain_constraint_name(domain Table, name Identifier, mut used map[string]bool, kind string) string {
	if name.entity_name != '' {
		return name.entity_name
	}

	return domain.new_constraint_name(mut used, true, kind, 0)
}
