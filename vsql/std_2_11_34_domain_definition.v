module vsql

import time

// ISO/IEC 9075-2:2023, 11.34, <domain definition>
//
// This file contains CREATE DOMAIN. A domain has only a data type. It cannot
// have a <default clause> or a <domain constraint>.

struct DomainDefinition {
	name Identifier
	typ  Type
	// is_temporary is a CREATE TEMPORARY DOMAIN (V124-01), see
	// v103_temporary_objects.v.
	is_temporary bool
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
//
// ISO/IEC 9075-2:2023, 11.34, <domain definition>, General Rules, 1 to 3
fn (stmt DomainDefinition) create(mut conn Connection) ! {
	name := conn.new_object_name(stmt.name, stmt.is_temporary)!
	mut catalog := conn.catalog_for(name)

	// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 3
	if conn.has_object(`D`, name)! {
		return duplicate_object(`D`, name.str())
	}
	conn.check_name_of_other_connections([`D`], name)!
	check_data_type(stmt.typ)!

	// ISO/IEC 9075-2:2023, 11.34, <domain definition>, Syntax Rules, 4
	character_set := if stmt.typ.typ.is_string() && stmt.typ.character_set == '' {
		conn.catalog_for(name.as_permanent()).storage.schemas[name.schema_name].character_set
	} else {
		stmt.typ.character_set
	}

	catalog.storage.create_domain(Domain{
		name: name
		typ:  Type{
			...stmt.typ
			character_set: character_set
		}
	})!
}

fn (stmt DomainDefinition) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN CREATE DOMAIN')
}

// domain_definition is a <domain definition>, which is flagged with F251. AS
// is optional.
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

	if p.peek() in [token_default, token_constraint, token_check, token_not] {
		return sqlstate_42601('a domain cannot have a default or a constraint')
	}

	return DomainDefinition{
		name:         name
		typ:          typ
		is_temporary: is_temporary
	}
}
