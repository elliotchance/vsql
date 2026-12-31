module vsql

import time

// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>
//
// This file contains DROP CAST.

// DropUserDefinedCastStatement is a <drop user-defined cast statement>.
//
// The standard requires CASCADE or RESTRICT. Without it, the behavior is
// RESTRICT (V120-01). With RESTRICT, you cannot drop a cast that one of these
// uses, and CASCADE drops them:
//
// - A view, an SQL function, a procedure, or a different cast (its function uses
//   the cast).
// - A table or a domain that has a CHECK constraint that uses the cast.
//
// CASCADE also drops the objects that use those objects. These are an error for
// both:
//
// - A generated column that uses the cast. The standard has no rule for it.
// - A table or a domain that calls a function that CASCADE drops, the same as for
//   DROP FUNCTION (see check_no_table_calls).
struct DropUserDefinedCastStatement {
	// source and target are the data types. A distinct type has only its name.
	source   SqlParameterDeclaration
	target   SqlParameterDeclaration
	behavior string // CASCADE or RESTRICT
}

fn (stmt DropUserDefinedCastStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	source := cast_type(conn.cast_operand_type(stmt.source)!)
	target := cast_type(conn.cast_operand_type(stmt.target)!)
	key := cast_key(source, target)
	// A cast with a distinct type is in the catalog of the type.
	type_catalog := if source.is_distinct() {
		source.distinct_name().catalog_name
	} else {
		target.distinct_name().catalog_name
	}
	mut catalog := if type_catalog == '' {
		conn.catalog()
	} else {
		conn.catalog_for(Identifier{
			catalog_name: type_catalog
		})
	}
	if temporary := conn.temporary_catalog(Identifier{}) {
		if key in temporary.storage.casts {
			catalog = temporary
		}
	}

	// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, Syntax Rules, 2
	cast := catalog.storage.casts[key] or {
		return sqlstate_42704('cast', '${source} AS ${target}')
	}

	// The temporary objects of this connection can use a permanent cast too. Nothing
	// is dropped until all of the objects are checked.
	mut catalogs := [catalog]
	if !is_temporary_catalog(catalog.catalog_name) {
		if temporary := conn.catalogs[temporary_catalog_name(catalog.catalog_name)] {
			catalogs << temporary
		}
	}
	mut uses := []CastUses{}
	for used_by in catalogs {
		uses << conn.cast_uses(used_by, cast, stmt.behavior)!
	}
	for i, mut used_by in catalogs {
		uses[i].drop(mut used_by)!
	}

	// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, General Rules, 7
	catalog.storage.delete_user_defined_cast(cast)!

	return new_result_msg('DROP CAST 1', elapsed_parse, t.elapsed())
}

fn (c UserDefinedCast) dependent_error(object string) IError {
	return sqlstate_2bp01('cast ${cast_name(c)}: ${object}')
}

// CastUses are the objects of a catalog that DROP CAST with CASCADE also drops.
struct CastUses {
	dependents Dependents
	tables     []Table
	domains    []Domain
}

// cast_uses finds the objects of a catalog that use the cast. It is an error
// (2BP01) if there are any with RESTRICT, or if CASCADE cannot drop one of them.
//
// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, Syntax Rules, 7, 7.a, 7.b and 7.c
fn (mut conn Connection) cast_uses(catalog &CatalogConnection, cast UserDefinedCast, behavior string) !CastUses {
	dependents := conn.dependents(catalog, [], [], [], [cast_name(cast)])!
	if behavior == 'RESTRICT' {
		mut names := dependents.views.map('view ${Identifier{
			...it.name
			catalog_name: catalog.catalog_name
		}}')
		names << dependents.functions.map('function ${it.name}')
		names << dependents.procedures.map('procedure ${it.name}')
		names << dependents.cast_names().map('cast ${it}')
		if names.len > 0 {
			return cast.dependent_error(names[0])
		}
	}

	mut casts := dependents.cast_names()
	casts << cast_name(cast)
	routines := dependents.functions.map(it.routine_id())
	mut tables := []Table{}
	// The tables are in order, so the error is always the same.
	mut table_names := catalog.storage.tables.keys()
	table_names.sort()
	for table_name in table_names {
		table := catalog.storage.table(table_name)
		if !conn.table_usage(table).uses(routines, casts) {
			continue
		}
		// Without the generated columns, only the CHECK constraints are left.
		in_check := conn.table_usage(Table{
			...table
			columns: table.columns.map(Column{
				...it
				generated: none
			})
		}).uses([], casts)
		if behavior == 'RESTRICT' || !in_check {
			return cast.dependent_error('table ${table.name}')
		}
		tables << table
	}
	mut domains := []Domain{}
	for _, domain in catalog.storage.domains {
		usage := conn.table_usage(domain.value_table())
		if !usage.uses(routines, casts) {
			continue
		}
		if behavior == 'RESTRICT' || !usage.uses([], casts) {
			return cast.dependent_error('domain ${domain.name}')
		}
		domains << domain
	}

	return CastUses{
		// A view or a procedure can also use one of the tables.
		dependents: conn.dependents(catalog, tables.map(it.name.storage_id()), [], [],
			[cast_name(cast)])!
		tables:     tables
		domains:    domains
	}
}

// drop deletes the objects from the catalog. A table is dropped like a DROP TABLE
// CASCADE, which also drops the FOREIGN KEYs that reference it. A domain is dropped
// like a DROP DOMAIN CASCADE.
//
// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, General Rules, 1, 1.a, 1.b, 2, 2.a and 2.b
// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, General Rules, 3, 3.a, 3.b, 5, 5.a and 5.b
fn (u CastUses) drop(mut catalog CatalogConnection) ! {
	u.dependents.drop(mut catalog)!
	names := u.tables.map(it.name.storage_id())
	catalog.storage.drop_foreign_keys_referencing(names)!
	for name in names {
		// A change of a FOREIGN KEY gives the table a new transaction ID.
		catalog.storage.delete_table(name, catalog.storage.table(name).tid)!
	}
	for domain in u.domains {
		drop_domain(mut catalog, domain, 'CASCADE')!
	}
}

fn (stmt DropUserDefinedCastStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP CAST')
}

// drop_user_defined_cast_statement is a <drop user-defined cast statement>,
// which is flagged with S211. Without a <drop behavior>, the behavior is
// RESTRICT (V120-01). CASCADE is flagged with F032.
fn (mut p Parser) drop_user_defined_cast_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_cast)!
	p.expect(token_operator_left_paren)!
	source := p.sql_parameter_type()!
	p.expect(token_as)!
	target := p.sql_parameter_type()!
	p.expect(token_operator_right_paren)!
	// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, Conformance Rules, 1
	p.flag('S211')
	behavior := p.optional_drop_behavior() or {
		p.flag(vsql_drop_cast_behavior)
		'RESTRICT'
	}
	if behavior == 'CASCADE' {
		p.flag('F032')
	}

	return Stmt(DropUserDefinedCastStatement{
		source:   source
		target:   target
		behavior: behavior
	})
}
