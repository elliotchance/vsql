module vsql

// ISO/IEC 9075-2:2023, 11.9, <check constraint definition>
//
// Specify a condition for the SQL-data.
//
// The concept is described by ISO/IEC 9075-1:2023, 4.9, Integrity
// constraints and constraint checking.
//
// The concept is also described by:
//
// ISO/IEC 9075-2:2023, 4.25, Integrity constraints

struct CheckConstraintDefinition {
	search_condition BooleanValueExpression
	// column_name is set for a CHECK on a column, which can only use that
	// column. It's not in the file, so a CHECK that's read from the file is
	// always a table constraint.
	//
	// ISO/IEC 9075-2:2023, 11.4, <column definition>, Syntax Rules, 17.d
	column_name string
	// name is empty when the constraint doesn't have a <constraint name
	// definition> (see Table.name_constraints).
	name            Identifier
	characteristics ConstraintCharacteristics
}

// str is the SQL of the constraint, which is how it's stored in the file as part
// of the CREATE TABLE (see Table.bytes).
fn (e CheckConstraintDefinition) str() string {
	return 'CHECK (${e.search_condition.pstr(map[string]Value{})})${e.characteristics}'
}

// compile returns the search condition to be evaluated for a row of the table,
// or an error if it can't be used in a CHECK constraint: it can't contain a
// parameter, an aggregate function (that isn't in a subquery, but a subquery
// can't be used either) or anything that's possibly non-deterministic (see
// Compiler.restricted). The table doesn't need to exist yet, so it can be
// checked by the CREATE TABLE. stored is false for a new constraint, whose names
// are resolved with the current schema and catalog (see
// Compiler.stored_definition).
//
// ISO/IEC 9075-2:2023, 11.9, <check constraint definition>, Syntax Rules, 1, 2 and 5
fn (e CheckConstraintDefinition) compile(mut conn Connection, table Table, stored bool) !CompileResult {
	mut c := Compiler{
		conn:                   conn
		params:                 map[string]Value{}
		tables:                 {
			table.name.id(): &Table{
				...table
			}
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
	mut c := Compiler{
		conn:              conn
		params:            map[string]Value{}
		tables:            {
			table.name.id(): &Table{
				...table
			}
		}
		context:           table.name
		restricted:        'a CHECK constraint'
		stored_definition: true
	}
	e.compile_with(mut c)!

	return c.check_columns.keys()
}

fn (e CheckConstraintDefinition) compile_with(mut c Compiler) !CompileResult {
	compiled := e.search_condition.compile(mut c)!

	if compiled.contains_agg {
		return sqlstate_42601('an aggregate function cannot be used in a CHECK constraint')
	}

	if compiled.typ.typ != .is_boolean {
		return sqlstate_42804('in CHECK constraint', 'BOOLEAN', compiled.typ.str())
	}

	return compiled
}

// CheckConstraints are the compiled CHECK constraints of a table, so they're
// only compiled once for a statement that writes many rows.
struct CheckConstraints {
	table       Table
	constraints []CompileResult
}

fn new_check_constraints(mut conn Connection, table Table) !CheckConstraints {
	mut constraints := []CompileResult{}
	for constraint in table.check_constraints {
		constraints << constraint.compile(mut conn, table, true)!
	}

	return CheckConstraints{table, constraints}
}

// check_new_check_constraints checks the new CHECK constraints of a definition,
// which are the ones from the index first. The others are already stored.
fn check_new_check_constraints(mut conn Connection, table Table, first int) ! {
	for constraint in table.check_constraints[first..] {
		constraint.compile(mut conn, table, false)!
	}
}

// verify returns an error if a new row doesn't satisfy one of the CHECK
// constraints, or has a NULL in a column with a DEFERRABLE NOT NULL (see
// Table.deferrable_not_nulls), which is checked first, like the other NOT NULL
// constraints. The row is how it's written to the table, keyed by the column
// names (see Row.for_storage). A constraint is only violated when its search
// condition is FALSE, so UNKNOWN (such as when a column is NULL) satisfies it.
// The whole statement then fails, so none of its rows are written. A deferred
// constraint isn't checked (see defer_check).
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

	// The search condition uses the full column names, like a row that's read
	// from the table.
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

		result := constraint.run(mut conn, full_row, map[string]Value{})!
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
