module vsql

import time

// ISO/IEC 9075-2:2023, 11.40, <drop domain statement>
//
// This file contains DROP DOMAIN.

// The standard requires CASCADE or RESTRICT. Without it, the behavior is
// RESTRICT. vsql records the columns that use a domain (see Column.domain_name),
// so RESTRICT fails when a column uses the domain. CASCADE keeps the column,
// with the base type of the domain and the default and CHECK constraints that
// it got from the domain.
struct DropDomainStatement {
	domain_name Identifier
	behavior    string // CASCADE or RESTRICT
}

fn (stmt DropDomainStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	name := conn.resolve_schema_identifier(stmt.domain_name)!
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)
	drop_domain(mut catalog, name, stmt.behavior)!

	return new_result_msg('DROP DOMAIN 1', elapsed_parse, t.elapsed())
}

// drop_domain drops the domain of a catalog. DROP DOMAIN and DROP SCHEMA use
// it. With RESTRICT, it fails if a column uses the domain. With CASCADE, the
// column keeps the base type of the domain, and the default and CHECK
// constraints that it got from the domain (see Column.domain_name).
//
// ISO/IEC 9075-2:2023, 11.40, <drop domain statement>, General Rules, 1
fn drop_domain(mut catalog CatalogConnection, name Identifier, behavior string) ! {
	// ISO/IEC 9075-2:2023, 11.40, <drop domain statement>, Syntax Rules, 2
	domain := catalog.storage.domain(name)!

	// ISO/IEC 9075-2:2023, 11.40, <drop domain statement>, General Rules, 1.b
	mut table_names := []string{}
	for table_name, table in catalog.storage.tables {
		if table.columns.any(it.domain_name.storage_id() == name.storage_id()) {
			table_names << table_name
		}
	}
	if table_names.len > 0 && behavior == 'RESTRICT' {
		return sqlstate_2bp01(name.str())
	}

	for table_name in table_names {
		table := catalog.storage.table(table_name)
		mut columns := table.columns.clone()
		for i, column in columns {
			if column.domain_name.storage_id() == name.storage_id() {
				columns[i] = Column{
					...column
					domain_name: Identifier{}
				}
			}
		}
		catalog.storage.update_table(Table{
			...table
			columns: columns
		})!
	}

	catalog.storage.delete_domain(name, domain.tid)!
}

fn (stmt DropDomainStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP DOMAIN')
}

// drop_domain_statement is a <drop domain statement>, which is flagged with
// F251. Without a <drop behavior>, the behavior is RESTRICT.
fn (mut p Parser) drop_domain_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_domain)!
	name := p.domain_name()!
	p.flag('F251')
	behavior := p.optional_drop_behavior() or { 'RESTRICT' }

	return Stmt(DropDomainStatement{
		domain_name: name
		behavior:    behavior
	})
}
