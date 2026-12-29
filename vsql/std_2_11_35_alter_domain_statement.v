module vsql

import time

// ISO/IEC 9075-2:2023, 11.35, <alter domain statement>
//
// This file contains ALTER DOMAIN, which changes the default or the constraints
// of a domain. The actions are in the files of 11.36 to 11.39. This file also
// has SET NOT NULL and DROP NOT NULL, which are not in the standard.
//
// Each table has its own copy of the default and the constraints for each column
// that uses the domain (see Connection.with_domain_types). Thus, each action
// also changes those tables.

type AlterDomainAction = AddDomainConstraintDefinition
	| DropDomainConstraintDefinition
	| DropDomainDefaultClause
	| DropDomainNotNullClause
	| SetDomainDefaultClause
	| SetDomainNotNullClause

struct AlterDomainStatement {
	name   Identifier
	action AlterDomainAction
}

// ISO/IEC 9075-2:2023, 11.35, <alter domain statement>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 11.35, <alter domain statement>, General Rules, 1
fn (stmt AlterDomainStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	name := conn.temporary_object(`D`, stmt.name) or {
		conn.resolve_schema_identifier(stmt.name)!
	}
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)
	domain := Domain{
		...catalog.storage.domains[name.storage_id()] or {
			return sqlstate_42704('domain', name.str())
		}
		name: name
	}

	match stmt.action {
		AddDomainConstraintDefinition { stmt.action.execute(mut conn, mut catalog, domain)! }
		DropDomainConstraintDefinition { stmt.action.execute(mut conn, mut catalog, domain)! }
		DropDomainDefaultClause { stmt.action.execute(mut catalog, domain)! }
		DropDomainNotNullClause { drop_domain_not_null(mut conn, mut catalog, domain)! }
		SetDomainDefaultClause { stmt.action.execute(mut conn, mut catalog, domain)! }
		SetDomainNotNullClause { stmt.action.execute(mut conn, mut catalog, domain)! }
	}

	return new_result_msg('ALTER DOMAIN 1', elapsed_parse, t.elapsed())
}

fn (stmt AlterDomainStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN ALTER DOMAIN')
}

// SetDomainNotNullClause is SET NOT NULL (V127-01). It is the same as ADD NOT
// NULL, but it does nothing if the domain already has a NOT NULL.
struct SetDomainNotNullClause {}

fn (c SetDomainNotNullClause) execute(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	if domain.not_null == none {
		AddDomainConstraintDefinition{NotNullConstraint{}}.execute(mut conn, mut catalog, domain)!
	}
}

// DropDomainNotNullClause is DROP NOT NULL (V127-02). It is the same as DROP
// CONSTRAINT for the NOT NULL, which does not need a name. It does nothing if
// the domain has no NOT NULL.
struct DropDomainNotNullClause {}

// tables_with_domain are the tables of the catalog that have a column that uses
// the domain. vsql sorts them, so it always changes them in the same order.
fn (f &Storage) tables_with_domain(domain Domain) []Table {
	id := domain.name.storage_id()
	mut names := f.tables.keys()
	names.sort()

	return names.map(f.table(it)).filter(it.columns.any(it.uses_domain(id)))
}

// alter_domain_statement is an <alter domain statement>, which is flagged with
// F711.
//
// ISO/IEC 9075-2:2023, 11.35, <alter domain statement>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 11.36, <set domain default clause>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 11.37, <drop domain default clause>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 11.38, <add domain constraint definition>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 11.39, <drop domain constraint definition>, Conformance Rules, 1 and 2
fn (mut p Parser) alter_domain_statement() !Stmt {
	p.expect(token_alter)!
	p.expect(token_domain)!
	name := p.domain_name()!
	p.flag('F711')

	return Stmt(AlterDomainStatement{
		name:   name
		action: p.alter_domain_action()!
	})
}

// alter_domain_action is an <alter domain action>, SET NOT NULL or DROP NOT
// NULL.
fn (mut p Parser) alter_domain_action() !AlterDomainAction {
	if p.accept(token_add) {
		return AlterDomainAction(AddDomainConstraintDefinition{p.domain_constraint()!})
	}
	if p.accept(token_set) {
		if p.accept(token_not) {
			p.expect(token_null)!
			p.flag(vsql_set_domain_not_null)

			return AlterDomainAction(SetDomainNotNullClause{})
		}

		return AlterDomainAction(SetDomainDefaultClause{p.default_clause()!})
	}

	p.expect(token_drop)!
	if p.accept(token_default) {
		return AlterDomainAction(DropDomainDefaultClause{})
	}
	if p.accept(token_not) {
		p.expect(token_null)!
		p.flag(vsql_drop_domain_not_null)

		return AlterDomainAction(DropDomainNotNullClause{})
	}
	p.expect(token_constraint)!

	return AlterDomainAction(DropDomainConstraintDefinition{p.constraint_name()!})
}
