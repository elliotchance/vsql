module vsql

import time

// ISO/IEC 9075-2:2023, 11.34, <domain definition>
//
// This file contains CREATE DOMAIN.

// A <domain constraint> is a <check constraint definition> or a NOT NULL.
struct DomainNotNullConstraint {
	name            Identifier
	characteristics ConstraintCharacteristics
}

struct DomainDefinition {
	name Identifier
	typ  Type
	// base_domain is the domain that the data type is, if it is a domain. The
	// new domain then has the base type and constraints of it.
	base_domain       Identifier
	default_clause    ?DefaultClause
	not_null          ?DomainNotNullConstraint
	check_constraints []CheckConstraintDefinition
}

fn (stmt DomainDefinition) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	stmt.create(mut conn)!

	return new_result_msg('CREATE DOMAIN 1', elapsed_parse, t.elapsed())
}

// create creates the domain. The caller must have the write connection open.
fn (stmt DomainDefinition) create(mut conn Connection) ! {
	domain_name := conn.resolve_schema_identifier(stmt.name)!
	check_writable_schema(domain_name)!
	mut catalog := conn.catalog_for(domain_name)

	// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 1
	if _ := catalog.storage.domain(domain_name) {
		return sqlstate_42p07('domain', domain_name.str()) // duplicate domain
	}

	mut domain := stmt.domain(domain_name)!
	if stmt.base_domain.entity_name != '' {
		// The domain is based on another domain, so it has its base type and
		// its constraints too.
		//
		// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 4
		base := catalog.storage.domain(stmt.base_domain)!
		domain.typ = base.typ
		if domain.default_value == none {
			domain.default_value = base.default_value
			domain.default_text = base.default_text
		}
		domain.not_null = domain.not_null || base.not_null
		mut checks := base.check_constraints.clone()
		checks << domain.check_constraints
		domain.check_constraints = checks
	}

	check_data_type(domain.typ)!
	check_default_clause(mut conn, Column{
		name:          domain_name
		typ:           domain.typ
		default_value: domain.default_value
		default_text:  domain.default_text
	})!

	catalog.storage.create_domain(domain)!
}

// domain returns the domain that the definition describes.
//
// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 3
fn (stmt DomainDefinition) domain(domain_name Identifier) !Domain {
	mut domain := Domain{
		name: domain_name
		typ:  stmt.typ
	}
	if clause := stmt.default_clause {
		mut option := clause.option
		domain.default_value = new_ref(option)
		domain.default_text = clause.text
	}
	if not_null := stmt.not_null {
		domain.not_null = true
		domain.not_null_name = not_null.name.entity_name
		domain.not_null_characteristics = not_null.characteristics
	}
	domain.check_constraints = stmt.check_constraints

	return domain
}

fn (stmt DomainDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE DOMAIN')
}

// domain_definition is a <domain definition>, which is flagged with F251. AS
// is optional.
fn (mut p Parser) domain_definition() !DomainDefinition {
	p.expect(token_create)!
	p.expect(token_domain)!
	name := p.domain_name()!
	p.accept(token_as)
	typ := p.data_type()!
	base_domain := p.last_domain

	mut default_clause := ?DefaultClause(none)
	if p.peek() == token_default {
		default_clause = p.default_clause()!
	}

	mut not_null := ?DomainNotNullConstraint(none)
	mut check_constraints := []CheckConstraintDefinition{}
	for {
		mut constraint_ident := Identifier{}
		if p.accept(token_constraint) {
			constraint_ident = p.constraint_name()!
		}
		mut characteristics := ConstraintCharacteristics{}
		if p.peek() == token_not {
			p.pos++
			p.expect(token_null)!
			for p.at_constraint_characteristic() {
				characteristics = characteristics.add(p.constraint_characteristic()!)!
			}
			if not_null != none {
				return sqlstate_42601('NOT NULL is specified more than once')
			}
			not_null = DomainNotNullConstraint{
				name:            constraint_ident
				characteristics: characteristics
			}
		} else if p.peek() == token_check {
			// VALUE is the value of the domain in the CHECK, so the parser
			// reads it as a column reference.
			p.value_is_identifier = true
			mut constraint := p.check_constraint_definition()!
			p.value_is_identifier = false
			for p.at_constraint_characteristic() {
				characteristics = characteristics.add(p.constraint_characteristic()!)!
			}
			constraint = CheckConstraintDefinition{
				...constraint
				name:            constraint_ident
				characteristics: characteristics
			}
			check_constraints << constraint
		} else {
			if constraint_ident.entity_name != '' {
				return unhandled()
			}

			break
		}
	}

	p.flag('F251')

	return DomainDefinition{
		name:              name
		typ:               typ
		base_domain:       base_domain
		default_clause:    default_clause
		not_null:          not_null
		check_constraints: check_constraints
	}
}
