module vsql

import time

// ISO/IEC 9075-2:2023, 11.34, <domain definition>
//
// This file contains CREATE DOMAIN.

// domains_file_format_version is the Read Version and Write Version that the
// first domain raises, because an older version of vsql cannot read a table
// that uses a domain (see "Compatibility" in the "File Format" docs).
const domains_file_format_version = u16(14)

// A <domain constraint> is a <check constraint definition> or a NOT NULL.
struct DomainNotNullConstraint {
	name            Identifier
	characteristics ConstraintCharacteristics
}

struct DomainDefinition {
	name              Identifier
	typ               Type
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

	// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 3
	if _ := catalog.storage.domain(domain_name) {
		return sqlstate_42p07('domain', domain_name.str()) // duplicate domain
	}
	// A distinct type is also a data type, so it has the same namespace.
	if _ := catalog.storage.distinct_type(domain_name) {
		return sqlstate_42p07('type', domain_name.str())
	}

	domain := stmt.domain(domain_name)!

	// A constraint name must be unique in the schema.
	//
	// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 8.d
	mut constraint_names := map[string]bool{}
	for name in catalog.storage.schema_constraint_names(domain_name) {
		constraint_names[name] = true
	}
	for name in domain.constraint_names() {
		if name == '' {
			continue
		}
		if name in constraint_names {
			return sqlstate_42710('constraint', name)
		}
		constraint_names[name] = true
	}

	check_data_type(domain.typ)!
	check_default_clause(mut conn, Column{
		name:          domain_name
		typ:           domain.typ
		default_value: domain.default_value
		default_text:  domain.default_text
	})!

	// The search condition of a domain constraint has the same restrictions
	// as the search condition of a table constraint, such as no subquery.
	//
	// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 8.c
	check_table := Table{
		name:    domain_name
		columns: [
			Column{
				name: Identifier{
					sub_entity_name: 'VALUE'
				}
				typ:  domain.typ
			},
		]
	}
	for constraint in stmt.check_constraints {
		constraint.compile(mut conn, check_table, false)!
	}

	// ISO/IEC 9075-2:2023, 11.34, <domain definition>, General Rules, 1
	catalog.storage.create_domain(domain)!
}

// domain returns the domain that the definition describes.
//
// ISO/IEC 9075-2:2023, 11.34, <domain definition>, General Rules, 2, 3 and 5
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
	// The data type of a domain can be a domain name here, so that vsql can
	// say that it must be a predefined type.
	typ := p.collated_data_type(true, true)!
	// The data type is a <predefined type>, not a domain or a distinct type.
	if p.last_domain.entity_name != '' || typ.is_distinct() {
		return sqlstate_42601('the data type of a domain must be a predefined type')
	}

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
		// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 8.a and 8.b
		mut characteristics := ConstraintCharacteristics{}
		if p.peek() == token_not {
			if p.peek_at(1) == token_enforced {
				return sqlstate_42601('a domain constraint cannot be NOT ENFORCED')
			}
			// NOT NULL is not a <domain constraint> in the standard, which
			// has CHECK (VALUE IS NOT NULL) instead.
			p.flag('V605-01')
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
		default_clause:    default_clause
		not_null:          not_null
		check_constraints: check_constraints
	}
}
