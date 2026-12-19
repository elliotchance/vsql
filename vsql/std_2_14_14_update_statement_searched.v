module vsql

import time

// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>
//
// This file contains UPDATE ... WHERE, which changes the rows of a table.

// UpdateStatementSearched is an <update statement: searched>, or a positioned
// UPDATE when current_of is set.
struct UpdateStatementSearched {
	table_name Identifier
	// correlation_name is empty if there is no correlation name.
	correlation_name Identifier
	set              []SetClause
	where            ?BooleanValueExpression
	// current_of is the cursor of a positioned UPDATE, which updates only the
	// current row of the cursor (see UpdateStatementPositioned).
	current_of ?&Cursor
}

// With MVCC, an UPDATE of a row expires the visible version of the row and
// adds a new version. This is the same as a DELETE and an INSERT (see
// Btree.update):
//
// - If a different active transaction has a version of the row, the UPDATE
//   returns SQLSTATE 40001 (serialization failure). Thus, two active
//   transactions cannot have different new versions of the same row. A client
//   that gets this error must try the full transaction again.
// - If the current transaction created the version, the UPDATE replaces only
//   that version, and does not expire it.
// It is manualfree because the connection keeps the plan (see set_last_explain).
// execute_plan does the rest of the work, and frees its values.
@[manualfree]
fn (stmt UpdateStatementSearched) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()
	stmt.check_set_columns()!

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut plan := create_plan(stmt, params, mut conn)!
	conn.set_last_explain(plan)
	return stmt.execute_plan(mut conn, params, mut plan, t, elapsed_parse)
}

fn (stmt UpdateStatementSearched) check_set_columns() ! {
	// The SET can change a column only one time.
	//
	// ISO/IEC 9075-2:2023, 14.15, <set clause list>, Syntax Rules, 8
	mut set_columns := map[string]bool{}
	for clause in stmt.set {
		if clause.column_name in set_columns {
			return sqlstate_42601('column ${clause.column_name} is set more than once')
		}
		set_columns[clause.column_name] = true
	}
}

fn (stmt UpdateStatementSearched) execute_plan(mut conn Connection, params map[string]Value, mut plan Plan, t Timer, elapsed_parse time.Duration) !Result {
	rows := current_rows(plan.execute([]Row{})!, stmt.current_of)

	// An UPDATE of a view replaces the rows in its base table. Each column in
	// the SET is a column of the table.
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
	table := catalog.storage.table_named(table_name)
	// Only a view has other base rows. Not "else { rows }", because then
	// -autofree frees rows in neither branch.
	view_rows := if is_view { conn.base_rows(target, rows)! } else { []Row{} }
	// The capacity, so that the list never grows (-autofree does not free the
	// buffer that it outgrows).
	mut column_names := []string{cap: stmt.set.len}
	for clause in stmt.set {
		column_names << if is_view {
			target.base_column(clause.column_name)!
		} else {
			clause.column_name
		}
	}

	// A correlation name is the only name of the table in the set clauses, as
	// in the search condition. The columns of the rows that the plan read have
	// that name (see create_update_plan).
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
	// The compilers borrow the table, and the function frees it, because
	// -autofree does not free a &Table in a map.
	mut row_table := &Table(unsafe { nil })
	if has_correlation {
		// Copies, because -autofree does not free a local that only one
		// branch moves (https://github.com/vlang/v/issues/33765).
		row_table = &Table{
			name:    range_name.clone()
			columns: row_columns.clone()
		}
		tables[row_table_id] = row_table
	}
	defer {
		if !isnil(row_table) {
			free_compiler_table(row_table)
		}
	}
	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
	}

	// The only permitted value for a generated column, or a GENERATED ALWAYS
	// identity column, is DEFAULT.
	//
	// ISO/IEC 9075-2:2023, 14.15, <set clause list>, Syntax Rules, 5
	for i, clause in stmt.set {
		// The column is a local, because -autofree does not free the result
		// of "call()!" when it calls a method of it.
		column := table.column(column_names[i])!
		if column.is_generated_always() {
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

	// vsql checks the PRIMARY KEY after all of the rows change, not after each
	// row. If not, "SET id = id + 1" fails on the old key of the next row.
	// Thus, vsql first deletes a row that gets a new key, and adds it again
	// after the update of all of the rows. vsql checks UNIQUE and FOREIGN KEY
	// constraints after that, and after the referential actions (see
	// apply_referential_actions).
	//
	// ISO/IEC 9075-2:2023, 4.25.2, Checking of constraints
	mut moved := []Row{}
	check_constraints := new_check_constraints(mut conn, table)!
	generated_columns := new_generated_columns(mut conn, table)!

	// vsql finds all of the new rows before it writes a row. If not, a
	// subquery (such as "SET x = (SELECT MAX(x) FROM t)") sees the rows that
	// the UPDATE changed before. Each new row is a copy of the old row, with
	// the value of each <set clause>.
	//
	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 5.b, 10, 11.b and 12
	// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 10, 11 and 13
	// ISO/IEC 9075-2:2023, 15.5, Evaluating a <set clause list>, General Rules, 3.b.ii
	mut changes := []RowChange{}
	// vsql compiles the value of each <set clause> for the first row. Then it
	// keeps the result for the rows after it. compiled_at is the position of
	// the result of each <set clause> in compiled_set, or -1. Arrays, not a
	// map, because a value of a map is a copy: the copy would fold its
	// constant (see BoundExpr.fold) again for each row, and -autofree would
	// not free it. The capacity is enough, so compiled_set never grows.
	mut compiled_set := []BoundExpr{cap: stmt.set.len}
	mut compiled_at := []int{len: stmt.set.len, init: -1}
	for r, row in rows {
		// A pointer, because -autofree does not free a copy of the row.
		base := if is_view { unsafe { &view_rows[r] } } else { unsafe { &rows[r] } }
		conn.begin_row()
		mut did_modify := false

		// The new row gets the internal id of the old row. Thus, the storage
		// knows that it is a different version of the same row. It also gets
		// the tid of the old row, so that the storage knows which version to
		// expire.
		mut row2 := Row{
			data: base.data.clone()
		}
		row2.id = base.id
		row2.tid = base.tid

		for i, clause in stmt.set {
			column_name := column_names[i]
			table_column := table.column(column_name)!

			// vsql sets a generated column when it knows the other columns
			// (see GeneratedColumns.apply).
			if table_column.generated != none {
				continue
			}

			// DEFAULT for an identity column is the next value of its sequence.
			//
			// ISO/IEC 9075-2:2023, 15.14, Effect of replacing rows in base tables, General Rules, 7.a
			if compiled_at[i] < 0 {
				c.set_column_target(table, table_column, !has_correlation)
				compiled_set << clause.source.compile(mut c)!
				compiled_at[i] = compiled_set.len - 1
			}
			raw_value := compiled_set[compiled_at[i]].eval(mut conn, row, params)!

			if table_column.not_null && raw_value.is_null {
				return sqlstate_23502(table, column_name)
			}

			// Here, NULL is like a known value (but not in most comparisons).
			// A change from a value that is not NULL to NULL is a change, and a
			// NULL that stays NULL is not a change.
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
			// Two JSON values can be equal and still be different, such as 1.5
			// and 1.50, or two objects with their members in a different
			// order. Thus, the UPDATE compares the encodings of JSON values, so
			// that it writes the new value.
			changed := if table_column.typ.typ == .is_json {
				old_value.is_null || raw_value.is_null
					|| old_value.string_value() != raw_value.string_value()
			} else {
				compare(conn, old_value, raw_value)! != .is_equal
			}
			if changed {
				did_modify = true
				// A local, because -autofree does not free an interpolated
				// string that is an argument of a ! call.
				msg := 'for column ${column_name}'
				row2.data.set(column_id, cast(mut conn, msg, raw_value, table_column.typ)!)
			}
		}

		// vsql does not write a row that does not change, but it counts the
		// row.
		if did_modify {
			// Remove the table names from the column names, so that the storage
			// can write the row.
			before := base.for_storage()
			mut after := row2.for_storage()
			generated_columns.apply(mut conn, mut after)!
			check_constraints.verify(mut conn, after)!
			changes << RowChange{
				old: before
				new: after
			}
		}
	}

	// Replace each row with its new row.
	//
	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 14.a
	// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 17.a
	// ISO/IEC 9075-2:2023, 15.14, Effect of replacing rows in base tables, General Rules, 10.b
	for change in changes {
		mut before := change.old
		mut after := change.new
		// Locals, because -autofree does not free a call result that is a part
		// of an expression.
		before_key := before.object_key(table)!
		after_key := after.object_key(table)!
		if before_key != after_key {
			catalog.storage.delete_row(table_name.storage_id(), mut before)!
			moved << after
		} else {
			catalog.storage.update_row(before, mut after, table)!
		}
	}

	for mut row in moved {
		catalog.storage.write_row(mut row, table)!
	}
	apply_referential_actions(mut conn, mut catalog.storage, table, changes)!

	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 14.b.ii
	// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 17.b.ii
	if is_view {
		new_rows := new_rows_of(changes)
		conn.check_view_option(target, new_rows)!
	}

	// When the UPDATE identifies no rows, vsql did not evaluate the set
	// clauses. Thus, it did not find errors in them. To find these errors, vsql
	// evaluates the set clauses with an empty row and does not write a row.
	//
	// vsql can do this before the UPDATE, to find the error earlier. But then
	// it evaluates a row that is possibly not necessary.
	//
	// vsql does not check NOT NULL, because there is no row. Each column of the
	// empty row is NULL. Thus, a value such as a correlated subquery can be
	// NULL, also when it is never NULL for a real row.
	//
	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 15
	if rows.len == 0 {
		// A positioned UPDATE of a deleted row is not "no data".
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
			c.set_column_target(table, table_column, !has_correlation)
			compiled_expr := clause.source.compile(mut c)!
			raw_value := compiled_expr.eval(mut conn, empty_row, params)!
			check_store_assignment(raw_value, table_column.typ)!
			cast(mut conn, 'for column ${column_name}', raw_value, table_column.typ)!
		}
	}

	if is_view {
		conn.note_row_changes(table, view_rows, changes, stmt.current_of)!
	} else {
		conn.note_row_changes(table, rows, changes, stmt.current_of)!
	}

	// The count is all of the rows that the UPDATE identified, also when their
	// values did not change.
	//
	// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.f.iii
	return new_result_msg('UPDATE ${rows.len}', elapsed_parse, t.elapsed())
}

// It is manualfree because the connection keeps the plan (see set_last_explain).
@[manualfree]
fn (stmt UpdateStatementSearched) explain(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut plan := create_plan(stmt, params, mut conn)!
	conn.set_last_explain(plan)

	return plan.explain(elapsed_parse)
}

// update_statement_searched is an <update statement: searched>, or an
// <update statement: positioned> (V113-01) if its WHERE is CURRENT OF a cursor.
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

// set_column_target sets the Compiler for the value of a column of table: the
// type of an untyped NULL, and the meaning of DEFAULT. With set_context, the
// table is also the context. Only a compile uses them, and not the evaluation.
//
// -autofree does not free what an assignment to a field replaces, so this
// frees the old context. Only set_column_target sets it on this Compiler, so it
// owns it. It does not free the old identity, because the DEFAULT of an
// identity column that it compiled uses that table (see DefaultIdentity).
fn (mut c Compiler) set_column_target(table Table, column Column, set_context bool) {
	if set_context {
		$if autofree {
			$if !vsql_arena ? {
				drop_identifier(&c.context)
			}
		}
		c.context = Identifier{
			catalog_name: column.name.catalog_name
			schema_name:  column.name.schema_name
			entity_name:  table.name.entity_name
		}
	}
	c.null_type = column.typ
	c.default_value = column.default_value
	c.identity = identity_of(table, column)
}
