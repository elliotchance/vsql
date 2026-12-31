module vsql

import time

// ISO/IEC 9075-2:2023, 11.40, <drop domain statement>
//
// This file contains DROP DOMAIN.

// The standard requires CASCADE or RESTRICT. Without it, the behavior is
// RESTRICT.
struct DropDomainStatement {
	name     Identifier
	behavior string // CASCADE or RESTRICT
}

fn (stmt DropDomainStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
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
	// ISO/IEC 9075-2:2023, 11.40, <drop domain statement>, Syntax Rules, 1
	domain := Domain{
		...catalog.storage.domains[name.storage_id()] or {
			return sqlstate_42704('domain', name.str())
		}
		name: name
	}
	check_no_domain_uses(catalog, [domain])!
	drop_domain(mut catalog, domain, stmt.behavior)!

	return new_result_msg('DROP DOMAIN 1', elapsed_parse, t.elapsed())
}

// drop_domain drops the domain of a catalog. A column that uses it is an error
// with RESTRICT. With CASCADE, the column keeps the type of the domain, and the
// default and the constraints that it got from the domain.
//
// A CAST in the definition of a table, view, function or procedure that uses it
// is always an error. The standard drops those objects with CASCADE.
//
// ISO/IEC 9075-2:2023, 11.40, <drop domain statement>, Syntax Rules, 2
// ISO/IEC 9075-2:2023, 11.40, <drop domain statement>, General Rules, 1.b
fn drop_domain(mut catalog CatalogConnection, domain Domain, behavior string) ! {
	id := domain.name.storage_id()
	mut tables := []Table{}
	for _, table in catalog.storage.tables {
		if cast_uses_type(table.bytes(), table.name.schema_name, domain.name)! {
			return sqlstate_2bp01('domain ${domain.name}: table ${table.name}')
		}
		if table.columns.any(it.uses_domain(id)) {
			if behavior == 'RESTRICT' {
				return sqlstate_2bp01('domain ${domain.name}: table ${table.name}')
			}
			tables << table
		}
	}
	for _, view in catalog.storage.all_views()! {
		if cast_uses_type(view.bytes(), view.name.schema_name, domain.name)! {
			return sqlstate_2bp01('domain ${domain.name}: view ${view.name}')
		}
	}
	for function in catalog.storage.all_sql_functions(catalog.catalog_name)! {
		if cast_uses_type(function.bytes(), function.name.schema_name, domain.name)! {
			return sqlstate_2bp01('domain ${domain.name}: function ${function.name}')
		}
	}
	for procedure in catalog.storage.all_sql_procedures(catalog.catalog_name)! {
		if cast_uses_type(procedure.bytes(), procedure.name.schema_name, domain.name)! {
			return sqlstate_2bp01('domain ${domain.name}: procedure ${procedure.name}')
		}
	}

	for table in tables {
		columns := table.columns.map(Column{
			...it
			domain_name: if it.uses_domain(id) { Identifier{} } else { it.domain_name }
		})
		catalog.storage.update_table(Table{
			...table
			columns: columns
		})!
	}
	catalog.storage.delete_domain(domain)!
}

// check_no_domain_uses is an error if a CAST in the CHECK of a different domain
// uses one of the domains.
fn check_no_domain_uses(catalog &CatalogConnection, dropped []Domain) ! {
	dropped_ids := dropped.map(it.name.storage_id())
	for id, other in catalog.storage.domains {
		if id in dropped_ids {
			continue
		}
		for domain in dropped {
			if cast_uses_type(other.bytes(), other.name.schema_name, domain.name)! {
				return sqlstate_2bp01('domain ${domain.name}: domain ${other.name}')
			}
		}
	}
}

fn (stmt DropDomainStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP DOMAIN')
}

// drop_domain_statement is a <drop domain statement>, which is flagged with
// F251.
fn (mut p Parser) drop_domain_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_domain)!
	name := p.domain_name()!
	p.flag('F251')

	return Stmt(DropDomainStatement{
		name:     name
		behavior: p.optional_drop_behavior() or { 'RESTRICT' }
	})
}
