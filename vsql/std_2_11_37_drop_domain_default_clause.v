module vsql

// ISO/IEC 9075-2:2023, 11.37, <drop domain default clause>
//
// This file contains DROP DEFAULT, which removes the default of a domain.

struct DropDomainDefaultClause {}

// execute removes the default of the domain, which must have one (it can be
// DEFAULT NULL). The columns that have the default of the domain keep it. They
// already have a copy, so the tables do not change.
//
// ISO/IEC 9075-2:2023, 11.37, <drop domain default clause>, Syntax Rules, 1 and 2
// ISO/IEC 9075-2:2023, 11.37, <drop domain default clause>, General Rules, 1 to 3
fn (c DropDomainDefaultClause) execute(mut catalog CatalogConnection, domain Domain) ! {
	if domain.default_value == none {
		return sqlstate_42601('domain ${domain.name} has no DEFAULT')
	}

	catalog.storage.update_domain(Domain{
		...domain
		default_value: none
		default_text:  ''
	})!
}
