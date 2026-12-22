module vsql

import time

// ISO/IEC 9075-2:2023, 11.35, <alter domain statement>
//
// This file contains ALTER DOMAIN, which changes the definition of a domain.
// The action is one of the clauses of 11.36 to 11.39, each in its own file.
// SET NOT NULL and DROP NOT NULL are vsql extensions (the syntax of
// PostgreSQL): the standard only changes a domain with the <domain
// constraint>s of ADD and DROP CONSTRAINT.
//
// A column that uses a domain has the constraints of the domain (see
// TableDefinition.resolve_domain_constraints). Thus, a change to a domain also
// changes each table with a column that uses it. It can fail when a row of such
// a table does not satisfy the new constraint.

type AlterDomainAction = AddDomainConstraintDefinition
	| DropDomainConstraintDefinition
	| DropDomainDefaultClause
	| DropDomainNotNullClause
	| SetDomainDefaultClause
	| SetDomainNotNullClause

struct AlterDomainStatement {
	domain_name Identifier
	action      AlterDomainAction
}

fn (stmt AlterDomainStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	name := conn.resolve_schema_identifier(stmt.domain_name)!
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)
	domain := catalog.storage.domain(name)!
	match stmt.action {
		AddDomainConstraintDefinition {
			stmt.action.execute(mut conn, mut catalog, domain)!
		}
		DropDomainConstraintDefinition {
			stmt.action.execute(mut conn, mut catalog, domain)!
		}
		DropDomainDefaultClause {
			stmt.action.execute(mut conn, mut catalog, domain)!
		}
		DropDomainNotNullClause {
			stmt.action.execute(mut conn, mut catalog, domain)!
		}
		SetDomainDefaultClause {
			stmt.action.execute(mut conn, mut catalog, domain)!
		}
		SetDomainNotNullClause {
			stmt.action.execute(mut conn, mut catalog, domain)!
		}
	}

	return new_result_msg('ALTER DOMAIN 1', elapsed_parse, t.elapsed())
}

fn (stmt AlterDomainStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN ALTER DOMAIN')
}

// alter_domain_statement is an <alter domain statement>, which is flagged
// with F711.
fn (mut p Parser) alter_domain_statement() !Stmt {
	p.expect(token_alter)!
	p.expect(token_domain)!
	domain_name := p.domain_name()!
	action := match p.peek() {
		token_add {
			AlterDomainAction(p.add_domain_constraint_definition()!)
		}
		token_drop {
			match p.peek_at(1) {
				token_constraint { AlterDomainAction(p.drop_domain_constraint_definition()!) }
				token_default { AlterDomainAction(p.drop_domain_default_clause()!) }
				token_not { AlterDomainAction(p.drop_domain_not_null_clause()!) }
				else { return unhandled() }
			}
		}
		token_set {
			match p.peek_at(1) {
				token_default { AlterDomainAction(p.set_domain_default_clause()!) }
				token_not { AlterDomainAction(p.set_domain_not_null_clause()!) }
				else { return unhandled() }
			}
		}
		else { return unhandled() }
	}
	p.flag('F711')

	return Stmt(AlterDomainStatement{
		domain_name: domain_name
		action:      action
	})
}

// set_domain_not_null_clause is SET NOT NULL, which is not in the standard (it
// is the syntax of PostgreSQL, V605-02). It is the same as ADD NOT NULL,
// without a name.
fn (mut p Parser) set_domain_not_null_clause() !SetDomainNotNullClause {
	p.expect(token_set)!
	p.expect(token_not)!
	p.expect(token_null)!
	p.flag('V605-02')

	return SetDomainNotNullClause{}
}

// SetDomainNotNullClause is SET NOT NULL of a domain.
struct SetDomainNotNullClause {}

// execute adds NOT NULL to the domain and to each column that uses it. A row
// with a NULL is an error (23502).
fn (c SetDomainNotNullClause) execute(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	if domain.not_null {
		return
	}

	set_domain_not_null(mut conn, mut catalog, domain)!
	catalog.storage.update_domain(Domain{
		...domain
		not_null: true
	})!
}

// drop_domain_not_null_clause is DROP NOT NULL, which is not in the standard
// (it is the syntax of PostgreSQL, V605-03). It is the same as DROP CONSTRAINT
// of the NOT NULL, without a name.
fn (mut p Parser) drop_domain_not_null_clause() !DropDomainNotNullClause {
	p.expect(token_drop)!
	p.expect(token_not)!
	p.expect(token_null)!
	p.flag('V605-03')

	return DropDomainNotNullClause{}
}

// DropDomainNotNullClause is DROP NOT NULL of a domain.
struct DropDomainNotNullClause {}

// execute removes NOT NULL from the domain and from each column that uses it.
fn (c DropDomainNotNullClause) execute(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	if !domain.not_null {
		return
	}

	drop_domain_not_null(mut conn, mut catalog, domain)!
	catalog.storage.update_domain(Domain{
		...domain
		not_null:                 false
		not_null_name:            ''
		not_null_characteristics: ConstraintCharacteristics{}
	})!
}

// domain_column_tables returns the tables that have a column that uses the
// domain. It is ordered by name, so that a statement always changes them in the
// same order.
fn domain_column_tables(catalog CatalogConnection, name Identifier) []Table {
	mut tables := []Table{}
	mut table_names := catalog.storage.tables.keys()
	table_names.sort()
	for table_name in table_names {
		table := catalog.storage.tables[table_name] or { continue }
		if table.columns.any(it.domain_name.storage_id() == name.storage_id()) {
			tables << table
		}
	}

	return tables
}

// domain_columns returns the indexes of the columns of the table that use the
// domain.
fn domain_columns(table Table, name Identifier) []int {
	mut columns := []int{}
	for i, column in table.columns {
		if column.domain_name.storage_id() == name.storage_id() {
			columns << i
		}
	}

	return columns
}

// set_domain_not_null adds NOT NULL to each column that uses the domain. Each
// table is checked again, so a row with a NULL is an error (23502).
fn set_domain_not_null(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	for table in domain_column_tables(catalog, domain.name) {
		mut columns := table.columns.clone()
		mut changed := false
		for i in domain_columns(table, domain.name) {
			if !table.has_not_null(table.columns[i]) {
				columns[i] = Column{
					...table.columns[i]
					not_null: true
				}
				changed = true
			}
		}
		if !changed {
			continue
		}

		mut new_table := Table{
			...table
			columns: columns
		}
		new_table.name_constraints(catalog.storage.schema_constraint_names(new_table.name),
			catalog.storage.schema_index_names(new_table.name)!)!
		replace_table_definition(mut conn, mut catalog, table, new_table)!
	}
}

// drop_domain_not_null removes NOT NULL from each column that uses the domain
// (a column keeps it only if it is in the PRIMARY KEY, which is an error). A
// column cannot tell if its NOT NULL came from the domain or from its own
// definition, so this drops it too (see docs/domains.rst).
fn drop_domain_not_null(mut conn Connection, mut catalog CatalogConnection, domain Domain) ! {
	for table in domain_column_tables(catalog, domain.name) {
		mut columns := table.columns.clone()
		mut not_null_names := table.not_null_names.clone()
		mut deferrable_not_nulls := table.deferrable_not_nulls.clone()
		mut changed := false
		for i in domain_columns(table, domain.name) {
			column := table.columns[i]
			if !table.has_not_null(column) {
				continue
			}
			// ISO/IEC 9075-2:2023, 11.16, <drop column not null clause>, Syntax Rules, 4
			if column.name.sub_entity_name in table.primary_key {
				return sqlstate_42601('column ${column.name.sub_entity_name} is in the PRIMARY KEY, so its NOT NULL cannot be dropped')
			}
			columns[i] = Column{
				...column
				not_null: false
			}
			not_null_names.delete(column.name.sub_entity_name)
			deferrable_not_nulls.delete(column.name.sub_entity_name)
			changed = true
		}
		if !changed {
			continue
		}

		replace_table_definition(mut conn, mut catalog, table, Table{
			...table
			columns:              columns
			not_null_names:       not_null_names
			deferrable_not_nulls: deferrable_not_nulls
		})!
	}
}
