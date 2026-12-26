module vsql

import time

// ISO/IEC 9075-2:2023, 17.4, <set constraints mode statement>
//
// This file contains SET CONSTRAINTS, which sets the constraint modes of the
// active SQL-transaction, or of the next SQL-transaction.
//
// ISO/IEC 9075-1:2023, 4.9.1, Constraint checking

// The names are empty for ALL.
struct SetConstraintsModeStatement {
	names       []Identifier
	is_deferred bool
}

// execute sets the constraint mode of each constraint. vsql checks a
// constraint that becomes immediate immediately, for the rows that it wrote
// while the constraint was deferred. If the rows do not satisfy it, the
// statement fails and nothing changes. Then the constraint is still deferred,
// and vsql checks it again later. Outside of an SQL-transaction, it sets the
// constraint mode of the next SQL-transaction.
//
// ISO/IEC 9075-2:2023, 4.25.2, Checking of constraints
// ISO/IEC 9075-2:2023, 17.4, <set constraints mode statement>, General Rules, 2 and 3
fn (stmt SetConstraintsModeStatement) execute(mut conn Connection, _ map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut old_modes := map[string]map[string]bool{}
	mut old_checks := map[string]map[string]string{}
	for catalog_name, catalog in conn.catalogs {
		old_modes[catalog_name] = catalog.storage.constraint_modes.clone()
		old_checks[catalog_name] = catalog.storage.deferred_checks.clone()
	}

	if stmt.names.len == 0 {
		for _, mut catalog in conn.catalogs {
			catalog.storage.set_all_constraint_modes(stmt.is_deferred)
		}
	}
	for name in stmt.names {
		// find_constraint returns the name of the catalog, and not the
		// catalog, because -autofree frees a reference that is a value of a
		// multiple return (it freed the catalog).
		resolved, table, characteristics := conn.find_constraint(name)!
		mut catalog := conn.catalog_for(resolved)
		catalog.storage.set_constraint_mode(table, name.entity_name, characteristics,
			stmt.is_deferred)!
	}

	if !stmt.is_deferred {
		conn.check_deferred_constraints() or {
			// The map that is replaced is freed, because -autofree does not
			// free a field that is replaced.
			for catalog_name, mut catalog in conn.catalogs {
				modes := old_modes[catalog_name]
				unsafe { free_map(&catalog.storage.constraint_modes) }
				catalog.storage.constraint_modes = modes.clone()
				catalog.storage.set_deferred_checks(old_checks[catalog_name])
			}
			return err
		}
	}

	return new_result_msg('SET CONSTRAINTS', elapsed_parse, t.elapsed())
}

fn (stmt SetConstraintsModeStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN SET CONSTRAINTS')
}

// find_constraint returns the resolved name (with the catalog), the table and
// the characteristics of the constraint with the name. The name can have its schema and catalog.
//
// ISO/IEC 9075-2:2023, 17.4, <set constraints mode statement>, Syntax Rules, 1
fn (mut conn Connection) find_constraint(name Identifier) !(Identifier, Table, ConstraintCharacteristics) {
	resolved := conn.resolve_identifier(name)
	mut catalog := conn.catalogs[resolved.catalog_name] or {
		return sqlstate_42704('constraint', name.str())
	}
	for _, table in catalog.storage.tables {
		if table.name.schema_name != resolved.schema_name {
			continue
		}

		kind, i := table.find_constraint(resolved) or {
			drop_error(err)
			continue
		}
		return resolved, table, table.constraint_characteristics(kind, i)
	}

	return sqlstate_42704('constraint', name.str())
}

// set_constraints_mode_statement is a <set constraints mode statement>, which
// is flagged with F721. ALL is no constraint names.
fn (mut p Parser) set_constraints_mode_statement() !Stmt {
	p.expect(token_set)!
	p.expect(token_constraints)!
	mut names := []Identifier{}
	if !p.accept(token_all) {
		names << p.constraint_name()!
		for p.accept(token_operator_comma) {
			names << p.constraint_name()!
		}
	}
	deferred := p.accept(token_deferred)
	if !deferred {
		p.expect(token_immediate)!
	}
	p.flag('F721')

	return Stmt(SetConstraintsModeStatement{names, deferred})
}
