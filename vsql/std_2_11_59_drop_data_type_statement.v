module vsql

import time

// ISO/IEC 9075-2:2023, 11.59, <drop data type statement>
//
// This file contains DROP TYPE.

// The standard requires CASCADE or RESTRICT. Without it, the behavior is
// RESTRICT.
struct DropUserDefinedTypeStatement {
	type_name Identifier
	behavior  string // CASCADE or RESTRICT
}

fn (stmt DropUserDefinedTypeStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	name := conn.resolve_schema_identifier(stmt.type_name)!
	check_writable_schema(name)!
	mut catalog := conn.catalog_for(name)
	// ISO/IEC 9075-2:2023, 11.59, <drop data type statement>, Syntax Rules, 1 and 3
	typ := catalog.storage.distinct_types[name.storage_id()] or {
		return sqlstate_42704('type', name.str())
	}
	conn.drop_distinct_type(mut catalog, typ, stmt.behavior)!

	return new_result_msg('DROP TYPE 1', elapsed_parse, t.elapsed())
}

// drop_distinct_type drops the distinct type of a catalog. With RESTRICT, it
// fails if one of these uses the type, and CASCADE drops them:
//
// - A column of a table.
// - A view that has a CAST to the type.
// - A function that has the type as a parameter or its result, or that has a
//   CAST to the type.
// - A procedure that has the type as a parameter, or that has a CAST to the type.
// - A user-defined cast from or to the type.
//
// CASCADE also drops the views, functions, procedures and casts that use those
// objects (see dependents).
//
// A CAST to the type in a CHECK constraint, a generated column or a domain is
// always an error, unless CASCADE drops its column. So is a function or a
// user-defined cast that one of them uses. The standard drops the constraint or the domain with CASCADE.
//
// ISO/IEC 9075-2:2023, 11.59, <drop data type statement>, Syntax Rules, 4.b, 4.f.i, 4.f.ii, 4.f.iv and 4.g
// ISO/IEC 9075-2:2023, 11.59, <drop data type statement>, General Rules, 1, 3, 4, 8 and 9
fn (mut conn Connection) drop_distinct_type(mut catalog CatalogConnection, typ DistinctType, behavior string) ! {
	distinct := typ.data_type_in(catalog.catalog_name).distinct
	mut columns := []Identifier{}
	mut table_names := catalog.storage.tables.keys()
	table_names.sort()
	for table_name in table_names {
		table := catalog.storage.table(table_name)
		for column in table.columns {
			if column.typ.distinct == distinct {
				columns << Identifier{
					...table.name
					sub_entity_name: column.name.sub_entity_name
				}
			}
		}
	}
	mut views := []View{}
	for view in catalog.sorted_views()! {
		if cast_uses_type(view.bytes(), view.name.schema_name, typ.name)! {
			views << view
		}
	}
	mut functions := []SqlFunction{}
	for function in catalog.storage.all_sql_functions(catalog.catalog_name)! {
		if function.return_type.distinct == distinct
			|| function.parameters.any(it.typ.distinct == distinct)
			|| cast_uses_type(function.bytes(), function.name.schema_name, typ.name)! {
			functions << function
		}
	}
	mut procedures := []SqlProcedure{}
	for procedure in catalog.storage.all_sql_procedures(catalog.catalog_name)! {
		if procedure.parameters.any(it.typ.distinct == distinct)
			|| cast_uses_type(procedure.bytes(), procedure.name.schema_name, typ.name)! {
			procedures << procedure
		}
	}
	mut casts := catalog.storage.casts.values().filter(it.uses_type(distinct))
	casts.sort_with_compare(fn (a &UserDefinedCast, b &UserDefinedCast) int {
		return cast_name(a).compare(cast_name(b))
	})
	if behavior == 'RESTRICT' {
		mut uses := columns.map('column ${it}')
		uses << views.map('view ${it.name}')
		uses << functions.map('function ${it.name}')
		uses << procedures.map('procedure ${it.name}')
		uses << casts.map('cast ${cast_name(it)}')
		if uses.len > 0 {
			return sqlstate_2bp01('type ${typ.name}: ${uses[0]}')
		}
	}

	// vsql cannot find the dependents after it drops a column.
	mut routines := functions.map(it.routine_id())
	routines << procedures.map(it.routine_id())
	dependents := conn.dependents(catalog, views.map(it.name.storage_id()), [], routines, casts.map(cast_name(it)))!
	views << dependents.views
	functions << dependents.functions
	procedures << dependents.procedures.filter(it.name !in procedures.map(it.name))
	casts << dependents.casts
	routines << dependents.functions.map(it.routine_id())

	for column in columns {
		table := catalog.storage.table(Identifier{
			...column
			sub_entity_name: ''
		}.storage_id())
		// CASCADE possibly already dropped a generated column.
		if table.columns.any(it.name.sub_entity_name == column.sub_entity_name) {
			DropColumnDefinition{column, 'CASCADE'}.execute(mut conn, mut catalog, table)!
		}
	}

	if functions.len > 0 {
		conn.check_no_table_calls(catalog, functions[0].name, routines, casts.map(cast_name(it)),
			[], '')!
	}
	for _, table in catalog.storage.tables {
		if cast_uses_type(table.bytes(), table.name.schema_name, typ.name)! {
			return sqlstate_2bp01('type ${typ.name}: table ${table.name}')
		}
	}
	for _, domain in catalog.storage.domains {
		if cast_uses_type(domain.bytes(), domain.name.schema_name, typ.name)! {
			return sqlstate_2bp01('type ${typ.name}: domain ${domain.name}')
		}
	}

	for view in views {
		_, found := catalog.storage.find_view(view.name.storage_id())!
		if found {
			catalog.storage.delete_view(view)!
		}
	}
	for function in functions {
		catalog.storage.delete_sql_function(function)!
	}
	for procedure in procedures {
		// CASCADE possibly already dropped it with a column or a view.
		_, found := catalog.storage.find_sql_procedure(procedure.name)!
		if found {
			catalog.storage.delete_sql_procedure(procedure)!
		}
	}
	for cast in casts {
		catalog.storage.delete_user_defined_cast(cast)!
	}
	catalog.storage.delete_distinct_type(typ)!
}

fn (stmt DropUserDefinedTypeStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP TYPE')
}

// drop_user_defined_type_statement is a <drop data type statement>, which is
// flagged with S011. Without a <drop behavior>, the behavior is RESTRICT.
fn (mut p Parser) drop_user_defined_type_statement() !Stmt {
	p.expect(token_drop)!
	p.expect(token_type)!
	name := p.distinct_type_name()!
	p.flag('S011')
	// CASCADE needs Feature F032, which vsql supports.
	//
	// ISO/IEC 9075-2:2023, 11.59, <drop data type statement>, Conformance Rules, 1
	behavior := p.optional_drop_behavior() or { 'RESTRICT' }

	return Stmt(DropUserDefinedTypeStatement{
		type_name: name
		behavior:  behavior
	})
}
