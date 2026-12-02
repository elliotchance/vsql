module vsql

import time

// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>
//
// This file contains UPDATE ... WHERE, which changes the rows of a table.

struct UpdateStatementSearched {
	table_name Identifier
	// correlation_name is empty if there isn't one.
	correlation_name Identifier
	set              []SetClause
	where            ?BooleanValueExpression
	// current_of is the cursor of a positioned UPDATE, which only updates its
	// current row (see UpdateStatementPositioned).
	current_of ?&Cursor
}

// UPDATE under MVCC works by actually executing a DELETE and an INSERT on the
// record to be updated. There are two important caveats for this:
//
// 1. If there is already two versions that exist for the record, UPDATE will
// return a SQLSTATE 40001 serialization failure to prevent multiple in-flight
// transactions form holding different modified version of the same semantic
// row. Clients that receive this error should retry the entire transaction.
//
// 2. If there are two versions that exist for a record but the in-flight
// version that exists belongs to this transaction we must avoid the
// DELETE/INSERT and only update the specific version that belongs to this
// transaction.
fn (stmt UpdateStatementSearched) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	// A column can't be set more than once.
	//
	// ISO/IEC 9075-2:2023, 14.15, <set clause list>, Syntax Rules, 8
	mut set_columns := map[string]bool{}
	for clause in stmt.set {
		if clause.column_name in set_columns {
			return sqlstate_42601('column ${clause.column_name} is set more than once')
		}
		set_columns[clause.column_name] = true
	}

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut plan := create_plan(stmt, params, mut conn)!
	rows := current_rows(plan.execute([]Row{})!, stmt.current_of)

	// The rows of a view are replaced in its base table. Each column that's set
	// is a column of the table.
	//
	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 14.b
	// ISO/IEC 9075-2:2023, 15.16, Effect of replacing some rows in a viewed table
	target, is_view := conn.view_target(stmt.table_name, params)!
	mut table_name := if is_view {
		target.table
	} else {
		conn.resolve_table_identifier(stmt.table_name, false)!
	}
	mut catalog := conn.catalog_for(table_name)
	table := catalog.storage.table(table_name.storage_id())
	base_rows := if is_view { conn.base_rows(target, rows)! } else { rows }
	mut column_names := []string{}
	for clause in stmt.set {
		column_names << if is_view {
			target.base_column(clause.column_name)!
		} else {
			clause.column_name
		}
	}

	// A correlation name is the only name of the table in the set clauses, as it
	// is in the search condition. The rows that were read have columns with that
	// name (see create_update_plan).
	//
	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, Syntax Rules, 9.a and 10
	// ISO/IEC 9075-2:2023, 14.13, <update statement: positioned>, Syntax Rules, 11.a
	// The rows of a view have the names of the view (or its correlation name).
	has_correlation := stmt.correlation_name.sub_entity_name != '' || is_view
	range_name := if stmt.correlation_name.sub_entity_name != '' {
		stmt.correlation_name
	} else {
		target.view.name
	}
	row_columns := if has_correlation { plan.columns() } else { table.columns }
	row_table_id := if has_correlation { range_name.id() } else { table_name.id() }
	mut tables := map[string]&Table{}
	if has_correlation {
		tables[row_table_id] = &Table{
			name:    range_name
			columns: row_columns
		}
	}
	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
	}

	// A generated column, or a GENERATED ALWAYS identity column, can only be
	// set to DEFAULT.
	//
	// ISO/IEC 9075-2:2023, 14.15, <set clause list>, Syntax Rules, 5
	for i, clause in stmt.set {
		if table.column(column_names[i])!.is_generated_always() {
			is_default := if clause.source is ContextuallyTypedValueSpecification {
				clause.source is DefaultSpecification
			} else {
				false
			}
			if !is_default {
				return sqlstate_428c9(column_names[i])
			}
		}
	}

	// The PRIMARY KEY is checked once all of the rows have changed, not after
	// each row. Otherwise, "SET id = id + 1" would fail on the old key of the
	// next row. So a row that gets a new key is deleted first, and only added
	// back after every row has been updated. UNIQUE and FOREIGN KEY constraints
	// are checked after that, and after the referential actions (see
	// apply_referential_actions).
	//
	// ISO/IEC 9075-2:2023, 4.25.2, Checking of constraints
	mut moved := []Row{}
	check_constraints := new_check_constraints(mut conn, table)!
	generated_columns := new_generated_columns(mut conn, table)!

	// Every new row is found before any of them are written. Otherwise, a
	// subquery (such as "SET x = (SELECT MAX(x) FROM t)") would see the rows that
	// have already been updated. Each new row is a copy of the old row, with the
	// value of each <set clause>.
	//
	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 5.b, 10, 11.b and 12
	// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 10, 11 and 13
	// ISO/IEC 9075-2:2023, 15.5, Evaluating a <set clause list>, General Rules, 3.b.ii
	mut changes := [][]Row{}
	// The value of each <set clause> is compiled for the first row, then kept
	// (by its position) for the rows after it.
	mut compiled_set := map[int]CompileResult{}
	for r, row in rows {
		base := base_rows[r]
		conn.begin_row()
		mut did_modify := false

		// When creating a new row make sure we also carry across the internal
		// ID. This allows the underlying storage to indentify it as a different
		// version of the same semantic row. We also need to maintain the
		// original tid for the storage to know which version is frozen.
		mut row2 := Row{
			data: base.data.clone()
		}
		row2.id = base.id
		row2.tid = base.tid

		for i, clause in stmt.set {
			column_name := column_names[i]
			table_column := table.column(column_name)!

			// A generated column is set once the other columns are known (see
			// GeneratedColumns.apply).
			if table_column.generated != none {
				continue
			}

			if !has_correlation {
				c.context = Identifier{
					catalog_name: table_column.name.catalog_name
					schema_name:  table_column.name.schema_name
					entity_name:  table.name.entity_name
				}
			}
			// DEFAULT for an identity column is the next value of its sequence.
			//
			// ISO/IEC 9075-2:2023, 15.14, Effect of replacing rows in base tables, General Rules, 7.a
			c.null_type = table_column.typ
			c.default_value = table_column.default_value
			c.identity = identity_of(table, table_column)

			if i !in compiled_set {
				compiled_set[i] = clause.source.compile(mut c)!
			}
			raw_value := compiled_set[i] or { return error('not compiled') }.run(mut conn, row,
				params)!

			if table_column.not_null && raw_value.is_null {
				return sqlstate_23502(table, column_name)
			}

			// Unlike most comparisons we have to treat NULL like a known value
			// for this particular case because we want NULL to be set in cases
			// where the value wasn't NULL, and a NULL that stays NULL isn't a
			// change.
			check_store_assignment(raw_value, table_column.typ)!
			column_id := if is_view {
				table_column.name.id()
			} else {
				'${row_table_id}.${column_name}'
			}
			old_value := base.data.value(column_id)
			if old_value.is_null && raw_value.is_null {
				continue
			}
			cmp := compare(conn, old_value, raw_value)!
			if cmp != .is_equal {
				did_modify = true
				row2.data.set(column_id, cast(mut conn, 'for column ${column_name}', raw_value,
					table_column.typ)!)
			}
		}

		// A row that doesn't change isn't written, but it's still counted.
		if did_modify {
			// To be able to write the row back we need to clean the column names.
			before := base.for_storage()
			mut after := row2.for_storage()
			generated_columns.apply(mut conn, mut after)!
			check_constraints.verify(mut conn, after)!
			changes << [before, after]
		}
	}

	// Each row is replaced by its new row.
	//
	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 14.a
	// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 17.a
	// ISO/IEC 9075-2:2023, 15.14, Effect of replacing rows in base tables, General Rules, 10.b
	for change in changes {
		mut before := change[0]
		mut after := change[1]
		if before.object_key(table)! != after.object_key(table)! {
			catalog.storage.delete_row(table_name.storage_id(), mut before)!
			moved << after
		} else {
			catalog.storage.update_row(before, mut after, table)!
		}
	}

	for mut row in moved {
		catalog.storage.write_row(mut row, table)!
	}
	row_changes := changes.map(RowChange{
		old: it[0]
		new: it[1]
	})
	apply_referential_actions(mut conn, mut catalog.storage, table, row_changes)!

	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 14.b.ii
	// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 17.b.ii
	if is_view {
		conn.check_view_option(target, changes.map(it[1]))!
	}

	// There is a case where no records were updated. The potential problem is
	// that the field assignments might be wrong, but we never knew they were
	// wrong (because we never actually evaluated them for any rows). So if
	// nothing was match, we do a dummy match just to catch errors that would
	// otherwise not be caught.
	//
	// We could do this before the UPDATE to catch the error earlier, but that
	// comes at the cost of evaulating the row when we might not need to.
	//
	// NOT NULL isn't checked, since there's no row that could break it. Every
	// column of the dummy row is NULL, so a value such as a correlated subquery
	// would be NULL even though it never would be for a real row.
	//
	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 15
	if rows.len == 0 {
		// A positioned UPDATE of a row that has been deleted isn't no data.
		//
		// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 15
		if stmt.current_of == none {
			conn.add_warning(sqlstate_02000())
		}

		conn.dry_run = true
		defer {
			conn.dry_run = false
		}

		empty_row := new_empty_row(row_columns, row_table_id)
		for i, clause in stmt.set {
			column_name := column_names[i]
			table_column := table.column(column_name)!
			if table_column.generated != none {
				continue
			}
			if !has_correlation {
				c.context = Identifier{
					catalog_name: table_column.name.catalog_name
					schema_name:  table_column.name.schema_name
					entity_name:  table.name.entity_name
				}
			}
			c.null_type = table_column.typ
			c.default_value = table_column.default_value
			c.identity = identity_of(table, table_column)
			raw_value := clause.source.compile(mut c)!.run(mut conn, empty_row, params)!
			check_store_assignment(raw_value, table_column.typ)!
			cast(mut conn, 'for column ${column_name}', raw_value, table_column.typ)!
		}
	}

	conn.note_row_changes(table, base_rows, row_changes, stmt.current_of)!

	// The count is every row identified by the UPDATE, even if its values didn't
	// change.
	//
	// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.f.iii
	return new_result_msg('UPDATE ${rows.len}', elapsed_parse, t.elapsed())
}

fn (stmt UpdateStatementSearched) explain(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut plan := create_plan(stmt, params, mut conn)!

	return plan.explain(elapsed_parse)
}

// update_statement_searched is an <update statement: searched>, or an <update
// statement: positioned> (V102-02) if its WHERE is CURRENT OF a cursor.
fn (mut p Parser) update_statement_searched() !Stmt {
	p.expect(token_update)!
	table_name := p.table_name()!
	correlation_name := p.target_correlation_name()!
	p.expect(token_set)!
	set := p.set_clause_list()!
	if !p.accept(token_where) {
		return Stmt(UpdateStatementSearched{table_name, correlation_name, set, none, none})
	}
	if p.accept(token_current) {
		p.expect(token_of)!
		p.flag(vsql_update_positioned)
		return Stmt(UpdateStatementPositioned{table_name, correlation_name, set, p.cursor_name()!})
	}

	return Stmt(UpdateStatementSearched{table_name, correlation_name, set, p.search_condition()!, none})
}
