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
// - A possible source of non-determinism (see Compiler.restricted), other than
//   a retrospectively deterministic comparison (see compile_retrospective).
//
// The table does not have to exist, so the CREATE TABLE can check the
// constraint before it creates the table. stored is false for a new
// constraint, which resolves its names with the current schema and catalog
// (see Compiler.stored_definition).
//
// ISO/IEC 9075-2:2023, 11.9, <check constraint definition>, Syntax Rules, 1, 2 and 5
fn (e CheckConstraintDefinition) compile(mut conn Connection, table Table, stored bool) !BoundExpr {
	// The compiler borrows a copy of the table. The function frees it,
	// because -autofree does not free a &Table in a map.
	table_copy := &Table{
		...table.clone()
	}
	defer {
		free_compiler_table(table_copy)
	}
	mut c := Compiler{
		conn:                   conn
		params:                 map[string]Value{}
		tables:                 {
			table.name.id(): table_copy
		}
		context:                table.name
		next_value_not_allowed: 'a CHECK constraint'
		restricted:             'a CHECK constraint'
		retrospective:          true
		check_column:           e.column_name
		stored_definition:      stored
	}
	return e.compile_with(mut c)
}

// columns are the names of the columns of the table that the constraint uses.
fn (e CheckConstraintDefinition) columns(mut conn Connection, table Table) ![]string {
	// The compiler borrows a copy of the table. The function frees it,
	// because -autofree does not free a &Table in a map.
	table_copy := &Table{
		...table.clone()
	}
	defer {
		free_compiler_table(table_copy)
	}
	mut c := Compiler{
		conn:              conn
		params:            map[string]Value{}
		tables:            {
			table.name.id(): table_copy
		}
		context:           table.name
		restricted:        'a CHECK constraint'
		stored_definition: true
	}
	e.compile_with(mut c)!

	return c.check_columns.keys()
}

fn (e CheckConstraintDefinition) compile_with(mut c Compiler) !BoundExpr {
	compiled := e.search_condition.compile(mut c)!

	if compiled.contains_agg {
		return sqlstate_42601('an aggregate function cannot be used in a CHECK constraint')
	}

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
	// An index loop and a local, because -autofree does not free the copy of
	// a for-in loop over a slice, or a call result that is not used.
	for i in first .. table.check_constraints.len {
		compiled := table.check_constraints[i].compile(mut conn, table, false)!
		_ = compiled
	}
}

// drop_check_constraints frees the values of c, but not the value at c, for a
// manualfree function. owned is a copy that the function owns, so -autofree
// frees it at the end.
fn drop_check_constraints(c &CheckConstraints) {
	owned := unsafe { *c }
	_ = owned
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
		if row.data.is_null(column_name)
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

		// A local, because -autofree does not always free a map literal that
		// is an argument (as_table_elements leaked it).
		no_params := map[string]Value{}
		result := constraint.eval(mut conn, full_row, no_params)!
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
