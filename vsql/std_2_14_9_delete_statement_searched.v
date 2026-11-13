module vsql

import time

// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>
//
// This file contains DELETE ... WHERE, which deletes the rows of a table.

// DeleteStatementSearched is a <delete statement: searched>, or a positioned
// DELETE when current_of is set.
struct DeleteStatementSearched {
	table_name Identifier
	// correlation_name is empty if there is no correlation name.
	correlation_name Identifier
	where            ?BooleanValueExpression
	// current_of is the cursor of a positioned DELETE, which deletes only the
	// current row of the cursor (see DeleteStatementPositioned).
	current_of ?&Cursor
	// returning is the select list of a RETURNING, see returning_query.
	returning ?SelectList
}

fn (stmt DeleteStatementSearched) explain(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut plan := conn.plan(create_plan(stmt, params, mut conn)!)
	conn.set_last_explain(plan)

	return plan.explain(elapsed_parse, conn.cost_weights()!)
}

fn (stmt DeleteStatementSearched) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	if query := returning_query(stmt) {
		return query.execute(mut conn, params, elapsed_parse, true)
	}

	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	change := stmt.change(mut conn, params)!

	return new_result_msg('DELETE ${change.old.len}', elapsed_parse, t.elapsed())
}

// change deletes the rows, and returns them as old rows. The write connection
// of the caller must be open.
fn (stmt DeleteStatementSearched) change(mut conn Connection, params map[string]Value) !DataChange {
	// A DELETE from a view deletes the rows from its base table.
	//
	// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>, General Rules, 8.b
	// ISO/IEC 9075-2:2023, 15.10, Effect of deleting some rows from a viewed table
	target, is_view := conn.view_target(stmt.table_name, params)!
	mut table_name := if is_view {
		target.table
	} else {
		conn.resolve_table_identifier(stmt.table_name, false)!
	}
	mut catalog := conn.catalog_for(table_name)
	outer_running := conn.kept_plan_scope()
	defer {
		conn.end_kept_plan_scope(outer_running)
	}
	mut plan := conn.plan(conn.cached_plan(stmt, params)!)
	conn.set_last_explain(plan)
	mut rows := current_rows(plan.execute([]Row{})!, stmt.current_of)
	if is_view {
		rows = conn.base_rows(target, rows)!
	}

	// Delete the rows where the search condition is true. A positioned DELETE
	// deletes only the current row of its cursor.
	//
	// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>, General Rules, 5, 6.b and 8.a
	// ISO/IEC 9075-2:2023, 15.8, Effect of deleting rows from base tables, General Rules, 8
	// ISO/IEC 9075-2:2023, 15.6, Effect of a positioned delete, General Rules, 11.a
	// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 16.b
	mut deleted := []Row{}
	for row in rows {
		// for_storage() is necessary here, because it removes the table names
		// from the column names. The storage uses only the column names.
		mut before := row.for_storage()
		catalog.storage.delete_row(table_name.storage_id(), mut before)!
		deleted << before
	}

	// vsql checks a FOREIGN KEY after it deletes all of the rows. Thus, a
	// DELETE can delete rows that reference each other.
	table := catalog.storage.table(table_name.storage_id())
	changes := deleted.map(RowChange{ old: it, is_delete: true })
	apply_referential_actions(mut conn, mut catalog.storage, table, changes)!
	conn.note_row_changes(table, rows, changes, stmt.current_of)!

	// A positioned DELETE of a deleted row is not "no data".
	//
	// ISO/IEC 9075-2:2023, 14.9, <delete statement: searched>, General Rules, 10
	if rows.len == 0 && stmt.current_of == none {
		conn.add_warning(sqlstate_02000())
	}

	return DataChange{
		old: deleted
	}
}

// check_delete checks the target and the search condition of a DELETE that is
// the body of a procedure, without running it. usage gets the objects that the
// DELETE uses, unless it is nil (see ViewUsage).
fn (stmt DeleteStatementSearched) check_delete(mut conn Connection, usage &ViewUsage) ! {
	conn.view_target(stmt.table_name, map[string]Value{})!
	conn.check_search_condition(stmt.table_name, stmt.correlation_name, stmt.where, usage)!
}

// check_search_condition plans the read of the rows that an UPDATE or DELETE
// changes. The plan reads no column, because only the columns of the search
// condition are dependencies of the statement, not each column of the table.
fn (mut conn Connection) check_search_condition(table_name Identifier, correlation_name Identifier, where ?BooleanValueExpression, usage &ViewUsage) ! {
	view_usage := conn.view_usage
	conn.view_usage = usage
	defer {
		conn.view_usage = view_usage
	}

	create_select_plan(QuerySpecification{
		exprs:            SelectList([
			SelectSublist(DerivedColumn{
				expr: ValueExpression(CommonValueExpression(DatetimePrimary(ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(ValueSpecification(new_integer_value(1)))))))
			}),
		])
		table_expression: &TableExpression{
			from_clause:  TablePrimary{
				body:        table_name
				correlation: Correlation{
					name: correlation_name
				}
			}
			where_clause: where
		}
	}, map[string]Value{}, mut conn, false)!
}

// delete_statement_searched is a <delete statement: searched>, or a
// <delete statement: positioned> (V112-01) if its WHERE is CURRENT OF a cursor.
fn (mut p Parser) delete_statement_searched() !Stmt {
	p.expect(token_delete)!
	p.expect(token_from)!
	table_name := p.table_name()!
	correlation_name := p.target_correlation_name()!
	if !p.accept(token_where) {
		return Stmt(DeleteStatementSearched{table_name, correlation_name, none, none, none})
	}
	if p.accept(token_current) {
		p.expect(token_of)!
		p.flag(vsql_delete_positioned)
		return Stmt(DeleteStatementPositioned{table_name, correlation_name, p.cursor_name()!})
	}

	return Stmt(DeleteStatementSearched{table_name, correlation_name, p.search_condition()!, none, none})
}
