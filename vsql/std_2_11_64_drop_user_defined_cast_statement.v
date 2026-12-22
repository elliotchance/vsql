module vsql

import time

// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>
//
// This file contains DROP CAST.

// DropUserDefinedCastStatement is a <drop user-defined cast statement>.
//
// The standard requires CASCADE or RESTRICT. Without it, the behavior is
// RESTRICT (V120-01). A view that uses the cast is dropped by CASCADE, but a
// CHECK constraint that uses it is an error for both behaviors (see execute).
struct DropUserDefinedCastStatement {
	source   Type
	target   Type
	behavior string // CASCADE or RESTRICT
}

// CastConstraint is a CHECK constraint that uses a cast, for DROP CAST.
struct CastConstraint {
	table_id string
	index    int
}

fn (stmt DropUserDefinedCastStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut catalog := conn.catalog()
	cast, found := catalog.storage.user_defined_cast(cast_type(stmt.source),
		cast_type(stmt.target))!
	if !found {
		return sqlstate_42p01('cast', '${stmt.source} AS ${stmt.target}')
	}
	name := cast_name(cast)

	// A view, a function or a CHECK constraint that uses the cast would fail,
	// or change its result, after the cast is dropped. A RESTRICT keeps all of
	// them. A CASCADE drops the views and functions, but it cannot drop a
	// constraint.
	//
	// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, Syntax Rules, 7.b and 7.c
	views, functions := conn.dependents(catalog, [], [], [], [name])!
	mut dependent_constraints := []CastConstraint{}
	// vsql sorts the tables, so it always finds them in the same order.
	mut table_names := catalog.storage.tables.keys()
	table_names.sort()
	for table_name in table_names {
		table := catalog.storage.table(table_name)
		for i, constraint in table.check_constraints {
			if name in constraint.used_casts(mut conn, table)! {
				dependent_constraints << CastConstraint{table_name, i}
			}
		}
	}
	if dependent_constraints.len > 0 {
		constraint := catalog.storage.table(dependent_constraints[0].table_id).check_constraints[dependent_constraints[0].index]
		return sqlstate_2bp01('constraint ${requote_identifier(constraint.name.entity_name)} on ${catalog.storage.table(dependent_constraints[0].table_id).name}')
	}
	if views.len > 0 || functions.len > 0 {
		if stmt.behavior == 'RESTRICT' {
			if views.len > 0 {
				return sqlstate_2bp01('view ${Identifier{
					...views[0].name
					catalog_name: catalog.catalog_name
				}}')
			}
			return sqlstate_2bp01('function ${Identifier{
				...functions[0].name
				catalog_name: catalog.catalog_name
			}}')
		}
		for dependent in views {
			catalog.storage.delete_view(dependent)!
		}
		for dependent in functions {
			catalog.storage.delete_sql_function(dependent)!
		}
	}

	// ISO/IEC 9075-2:2023, 11.64, <drop user-defined cast statement>, General Rules, 2
	catalog.storage.delete_user_defined_cast(cast)!

	return new_result_msg('DROP CAST 1', elapsed_parse, t.elapsed())
}

fn (stmt DropUserDefinedCastStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN DROP CAST')
}

// drop_user_defined_cast_statement is a <drop user-defined cast statement>,
// which is flagged with S211. Without a <drop behavior>, the behavior is
// RESTRICT (V120-01).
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

	return Stmt(DropUserDefinedCastStatement{
		source:   cast_type(source)
		target:   cast_type(target)
		behavior: behavior
	})
}
