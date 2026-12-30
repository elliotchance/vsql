module vsql

import time

// ISO/IEC 9075-2:2023, 11.34, <domain definition>
//
// This file contains CREATE DOMAIN.

struct DomainDefinition {
	name           Identifier
	typ            Type
	default_clause ?DefaultClause
	// not_null is the NOT NULL of the domain, if it has one (V124-02).
	not_null          ?NotNullConstraint
	check_constraints []CheckConstraintDefinition
	// is_temporary is a CREATE TEMPORARY DOMAIN (V124-01), see
	// v103_temporary_objects.v.
	is_temporary bool
}

fn (stmt DomainDefinition) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	if stmt.is_temporary {
		conn.open_temporary_write_connection()!
		defer {
			conn.release_temporary_write_connection()
		}

		stmt.create(mut conn)!
		// The other connections must know the name before this connection
		// unlocks the file.
		conn.publish_temporary_names()!
	} else {
		conn.open_write_connection()!
		defer {
			conn.release_write_connection()
		}

		stmt.create(mut conn)!
	}

	return new_result_msg('CREATE DOMAIN 1', elapsed_parse, t.elapsed())
}

// create creates the domain. The caller must have the write connection open. For a
// temporary domain, it can be open_temporary_write_connection.
//
// ISO/IEC 9075-2:2023, 11.34, <domain definition>, General Rules, 1 to 3 and 5
fn (stmt DomainDefinition) create(mut conn Connection) ! {
	name := conn.new_object_name(stmt.name, stmt.is_temporary)!
	mut catalog := conn.catalog_for(name)

	conn.check_type_name(name)!
	check_data_type(stmt.typ)!

	// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 4
	character_set := if stmt.typ.typ.is_string() && stmt.typ.character_set == '' {
		conn.schema_character_set(name)
	} else {
		stmt.typ.character_set
	}

	domain := Domain{
		...stmt.domain()
		name: name
		typ:  Type{
			...stmt.typ
			character_set: character_set
		}
	}

	conn.check_domain_constraint_names(domain)!

	// The <search condition> has the same restrictions as the CHECK of a table,
	// such as no subquery. The domain does not exist yet, so the condition
	// cannot use it.
	//
	// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 6
	table := domain.value_table()
	check_default_clause(mut conn, table.columns[0])!
	check_new_check_constraints(mut conn, table, 0)!

	catalog.storage.create_domain(domain)!
}

// check_domain_constraint_names checks the names of the new constraints of a
// domain. A constraint name must be unique in the schema, which is the schema of
// the domain.
//
// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 2 and 8.d
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Syntax Rules, 13.c
fn (conn &Connection) check_domain_constraint_names(domain Domain) ! {
	name := domain.name
	mut constraint_names := conn.schema_constraint_names(name)
	for constraint in domain.constraint_names() {
		if constraint.catalog_name !in ['', name.catalog_name]
			|| constraint.schema_name !in ['', name.schema_name] {
			return sqlstate_42601('constraint ${constraint} must be in the same schema as domain ${name}')
		}
		constraint_name := constraint.entity_name
		if constraint_name in constraint_names {
			return sqlstate_42710('constraint', constraint_name)
		}
		constraint_names << constraint_name
	}
}

// domain is the domain of the definition.
fn (stmt DomainDefinition) domain() Domain {
	mut domain := Domain{
		name:              stmt.name
		typ:               stmt.typ
		not_null:          stmt.not_null
		check_constraints: stmt.check_constraints
	}
	if clause := stmt.default_clause {
		domain = Domain{
			...domain
			default_value: new_ref(clause.option)
			default_text:  clause.text
		}
	}

	return domain
}

fn (stmt DomainDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE DOMAIN')
}

// domain_definition is a <domain definition>, which is flagged with F251. AS
// is optional. VALUE can only be in the CHECK of a domain, so it is also flagged.
//
// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target specification>, Conformance Rules, 2
fn (mut p Parser) domain_definition() !DomainDefinition {
	p.expect(token_create)!
	is_temporary := p.accept(token_temporary)
	if is_temporary {
		p.flag(vsql_create_temporary_domain)
	}
	p.expect(token_domain)!
	name := p.domain_name()!
	p.accept(token_as)
	typ := p.data_type()!
	p.flag('F251')

	mut default_clause := ?DefaultClause(none)
	if p.peek() == token_default {
		default_clause = p.default_clause()!
	}

	mut not_null := ?NotNullConstraint(none)
	mut check_constraints := []CheckConstraintDefinition{}
	for p.peek() in [token_constraint, token_not, token_check] {
		constraint := p.domain_constraint()!
		if constraint is NotNullConstraint {
			if not_null != none {
				return sqlstate_42601('a domain cannot have more than one NOT NULL')
			}
			not_null = constraint
		} else {
			check_constraints << constraint as CheckConstraintDefinition
		}
	}

	return DomainDefinition{
		name:              name
		typ:               typ
		default_clause:    default_clause
		not_null:          not_null
		check_constraints: check_constraints
		is_temporary:      is_temporary
	}
}

// domain_constraint is a <domain constraint>, which is a CHECK. A NOT NULL is
// also possible, which is flagged with V124-02.
//
// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 8.a and 8.b
fn (mut p Parser) domain_constraint() !ColumnConstraint {
	name := if p.accept(token_constraint) { p.constraint_name()! } else { Identifier{} }
	if p.accept(token_not) {
		p.expect(token_null)!
		p.flag(vsql_domain_not_null)

		return ColumnConstraint(NotNullConstraint{
			name:            name
			characteristics: p.domain_constraint_characteristics()!
		})
	}

	p.is_domain_check = true
	constraint := p.check_constraint_definition()!
	p.is_domain_check = false

	return ColumnConstraint(CheckConstraintDefinition{
		...constraint
		name:            name
		characteristics: p.domain_constraint_characteristics()!
	})
}

// domain_constraint_characteristics are the <constraint characteristics> of a
// <domain constraint>. vsql does not have NOT ENFORCED for a domain.
fn (mut p Parser) domain_constraint_characteristics() !ConstraintCharacteristics {
	mut characteristics := ConstraintCharacteristics{}
	for p.at_constraint_characteristic() {
		characteristics = characteristics.add(p.constraint_characteristic()!)!
	}
	if p.peek() == token_enforced || (p.peek() == token_not && p.peek_at(1) == token_enforced) {
		return sqlstate_42601('a domain constraint cannot have ENFORCED or NOT ENFORCED')
	}

	return characteristics
}
