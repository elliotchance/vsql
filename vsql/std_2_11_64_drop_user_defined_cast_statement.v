module vsql

import time

// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>
//
// This file contains DROP CAST.

// DropUserDefinedCastStatement is a <drop user-defined cast statement>.
//
// The standard requires CASCADE or RESTRICT. Without it, the behavior is
// RESTRICT (V120-01). With RESTRICT, you cannot drop a cast that a view, an SQL
// function or a table uses. CASCADE also drops the views and functions, but a
// table (in a CHECK constraint or a generated column) or a domain is an error for
// both.
struct DropUserDefinedCastStatement {
	source   Type
	target   Type
	behavior string // CASCADE or RESTRICT
}

fn (stmt DropUserDefinedCastStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut catalog := conn.catalog()
	if temporary := conn.temporary_catalog(Identifier{}) {
		if cast_key(stmt.source, stmt.target) in temporary.storage.casts {
			catalog = temporary
		}
	}

	// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, Syntax Rules, 2
	cast := catalog.storage.casts[cast_key(stmt.source, stmt.target)] or {
		return sqlstate_42704('cast', '${stmt.source} AS ${stmt.target}')
	}

	// The temporary objects of this connection can use a permanent cast too. Nothing
	// is dropped until all of the objects are checked.
	mut catalogs := [catalog]
	if !is_temporary_catalog(catalog.catalog_name) {
		if temporary := conn.catalogs[temporary_catalog_name(catalog.catalog_name)] {
			catalogs << temporary
		}
	}
	mut views := [][]View{}
	mut functions := [][]SqlFunction{}
	mut procedures := [][]SqlProcedure{}
	for used_by in catalogs {
		dependent_views, dependent_functions, dependent_procedures := conn.dependents(used_by, [], [], [], [
			cast_name(cast),
		])!

		// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, Syntax Rules, 7, 7.a and 7.b
		if stmt.behavior == 'RESTRICT' {
			for view in dependent_views {
				name := Identifier{
					...view.name
					catalog_name: catalog.catalog_name
				}
				return cast.dependent_error('view ${name}')
			}
			for function in dependent_functions {
				return cast.dependent_error('function ${function.name}')
			}
			for procedure in dependent_procedures {
				return cast.dependent_error('procedure ${procedure.name}')
			}
		}
		conn.check_no_table_casts(used_by, cast, dependent_functions)!
		views << dependent_views
		functions << dependent_functions
		procedures << dependent_procedures
	}

	// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, General Rules, 1, 1.a, 1.b, 2, 2.a and 2.b
	for i, mut used_by in catalogs {
		for view in views[i] {
			used_by.storage.delete_view(view)!
		}
		for function in functions[i] {
			used_by.storage.delete_sql_function(function)!
		}
		for procedure in procedures[i] {
			used_by.storage.delete_sql_procedure(procedure)!
		}
	}

	// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, General Rules, 7
	catalog.storage.delete_user_defined_cast(cast)!

	return new_result_msg('DROP CAST 1', elapsed_parse, t.elapsed())
}

fn (c UserDefinedCast) dependent_error(object string) IError {
	return sqlstate_2bp01('cast ${cast_name(c)}: ${object}')
}

// check_no_table_casts returns an error (2BP01) if a CHECK constraint of a table or
// domain uses the cast, or if a generated column uses it. The same is true if one of
// them calls one of the functions, which DROP CAST also drops.
//
// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, Syntax Rules, 7.c
fn (mut conn Connection) check_no_table_casts(catalog &CatalogConnection, cast UserDefinedCast, functions []SqlFunction) ! {
	routines := functions.map(it.routine_id())
	// The tables are in order, so the error is always the same.
	mut table_names := catalog.storage.tables.keys()
	table_names.sort()
	for table_name in table_names {
		table := catalog.storage.table(table_name)
		usage := conn.table_usage(table)
		if cast_name(cast) in usage.casts || usage.routines.any(it.storage_id() in routines) {
			return cast.dependent_error('table ${table.name}')
		}
	}
	for _, domain in catalog.storage.domains {
		usage := conn.table_usage(domain.value_table())
		if cast_name(cast) in usage.casts || usage.routines.any(it.storage_id() in routines) {
			return cast.dependent_error('domain ${domain.name}')
		}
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
	source := p.data_type()!
	p.expect(token_as)!
	target := p.data_type()!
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
		source:   cast_type(source)
		target:   cast_type(target)
		behavior: behavior
	})
}
