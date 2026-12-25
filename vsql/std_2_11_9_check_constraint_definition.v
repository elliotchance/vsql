module vsql

// ISO/IEC 9075-2:2023, 11.9, <check constraint definition>
//
// This file contains CHECK constraints.
//
// ISO/IEC 9075-1:2023, 4.9, Integrity constraints and constraint checking
//
// The concept is also in:
//
// ISO/IEC 9075-2:2023, 4.25, Integrity constraints

struct CheckConstraintDefinition {
	search_condition BooleanValueExpression
	// column_name is set for a CHECK on a column, which can use only that
	// column. The file does not have it, so a CHECK from the file is always a
	// table constraint.
	//
	// ISO/IEC 9075-2:2023, 11.4, <column definition>, Syntax Rules, 17.d
	column_name string
	// name is empty when the constraint does not have a <constraint name
	// definition> (see Table.name_constraints).
	name            Identifier
	characteristics ConstraintCharacteristics
}

// str returns the SQL of the constraint. The file has this SQL in the CREATE
// TABLE (see Table.bytes).
fn (e CheckConstraintDefinition) str() string {
	return 'CHECK (${e.search_condition.pstr(map[string]Value{})})${e.characteristics}'
}

// compile returns the search condition, to evaluate for a row of the table. It
// returns an error if a CHECK constraint cannot use the search condition, which
// cannot contain:
//
// - A parameter.
// - An aggregate function.
// - A subquery.
// - A possible source of non-determinism (see Clause.restriction), other than
//   a retrospectively deterministic comparison (see compile_retrospective).
//
// The table does not have to exist, so the CREATE TABLE can check the
// constraint before it creates the table. stored is false for a new
// constraint, which resolves its names with the current schema and catalog
// (see Compiler.stored_definition).
//
// ISO/IEC 9075-2:2023, 11.9, <check constraint definition>, Syntax Rules, 1, 2 and 5
fn (e CheckConstraintDefinition) compile(mut conn Connection, table Table, stored bool) !BoundExpr {
	mut c := Compiler{
		conn:              conn
		params:            map[string]Value{}
		tables:            {
			table.name.id(): &Table{
				...table
			}
		}
		context:           table.name
		clause:            .check_condition
		check_column:      e.column_name
		stored_definition: stored
	}
	return e.compile_with(mut c)
}

// columns are the names of the columns of the table that the constraint uses.
fn (e CheckConstraintDefinition) columns(mut conn Connection, table Table) ![]string {
	mut c := Compiler{
		conn:              conn
		params:            map[string]Value{}
		tables:            {
			table.name.id(): &Table{
				...table
			}
		}
		context:           table.name
		clause:            .check_constraint
		stored_definition: true
	}
	e.compile_with(mut c)!

	return c.check_columns.keys()
}

// used_casts are the user-defined casts that the constraint uses (see
// cast_name).
fn (e CheckConstraintDefinition) used_casts(mut conn Connection, table Table) ![]string {
	mut c := Compiler{
		conn:              conn
		params:            map[string]Value{}
		tables:            {
			table.name.id(): &Table{
				...table
			}
		}
		context:           table.name
		clause:            .check_constraint
		stored_definition: true
	}
	e.compile_with(mut c)!

	return c.used_casts
}

fn (e CheckConstraintDefinition) compile_with(mut c Compiler) !BoundExpr {
	compiled := e.search_condition.compile(mut c)!

	check_no_aggregate(compiled.contains_agg, 'a CHECK constraint')!

	if compiled.typ.typ != .is_boolean {
		return sqlstate_42804('in CHECK constraint', 'BOOLEAN', compiled.typ.str())
	}

	return compiled
}

// CheckConstraints are the compiled CHECK constraints of a table. Thus, a
// statement that writes many rows compiles them only one time.
struct CheckConstraints {
	table       Table
	constraints []BoundExpr
}

fn new_check_constraints(mut conn Connection, table Table) !CheckConstraints {
	mut constraints := []BoundExpr{}
	for constraint in table.check_constraints {
		constraints << constraint.compile(mut conn, table, true)!
	}

	return CheckConstraints{table, constraints}
}

// check_new_check_constraints checks the CHECK constraints of table from the
// position first. These are the new constraints. The file already has the
// constraints before first.
fn check_new_check_constraints(mut conn Connection, table Table, first int) ! {
	for constraint in table.check_constraints[first..] {
		constraint.compile(mut conn, table, false)!
	}
}

// verify returns an error if a new row does not satisfy a CHECK constraint, or
// has a NULL in a column with a DEFERRABLE NOT NULL (see
// Table.deferrable_not_nulls). It checks the DEFERRABLE NOT NULLs first,
// like the other NOT NULL constraints. The row has the values that the table
// gets, with the column names as keys (see Row.for_storage).
//
// The row violates a constraint only when its search condition is FALSE. Thus,
// UNKNOWN (such as when a column is NULL) satisfies the constraint. After an
// error, the statement fails, and none of its rows stay in the table. A
// deferred constraint is not checked (see defer_check).
//
// ISO/IEC 9075-2:2023, 11.9, <check constraint definition>, Syntax Rules, 9
// ISO/IEC 9075-2:2023, 11.9, <check constraint definition>, General Rules, 3
// ISO/IEC 9075-2:2023, 4.25.2, Checking of constraints
// ISO/IEC 9075-2:2023, 4.25.3.4, Table check constraints
fn (c CheckConstraints) verify(mut conn Connection, row Row) ! {
	if c.constraints.len == 0 && c.table.deferrable_not_nulls.len == 0 {
		return
	}

	mut catalog := conn.catalog_for(c.table.name)
	for column in c.table.columns {
		column_name := column.name.sub_entity_name
		characteristics := c.table.deferrable_not_nulls[column_name] or { continue }
		if row.data.value(column_name).is_null
			&& !catalog.storage.defer_check(c.table, c.table.not_null_names[column_name], characteristics) {
			return sqlstate_23502(c.table, column_name)
		}
	}

	// The search condition uses the full column names, like a row from the
	// table.
	mut data := map[string]Value{}
	for column in c.table.columns {
		data[column.name.id()] = row.data.value(column.name.sub_entity_name)
	}
	full_row := new_row(data)

	for i, constraint in c.constraints {
		definition := c.table.check_constraints[i]
		if catalog.storage.defer_check(c.table, definition.name.entity_name, definition.characteristics) {
			continue
		}

		result := constraint.eval(mut conn, full_row, map[string]Value{})!
		if !result.is_null && result.bool_value() == .is_false {
			return sqlstate_23514('${definition} on ${c.table.name}', c.table.constraint_identifier(definition.name.entity_name), c.table.name)
		}
	}
}

// check_constraint_definition is a <check constraint definition>.
fn (mut p Parser) check_constraint_definition() !CheckConstraintDefinition {
	p.expect(token_check)!
	p.expect(token_operator_left_paren)!
	condition := p.search_condition()!
	p.expect(token_operator_right_paren)!

	return CheckConstraintDefinition{
		search_condition: condition
	}
}
