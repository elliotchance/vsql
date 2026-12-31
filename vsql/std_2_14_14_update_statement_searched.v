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
fn (stmt UpdateStatementSearched) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	check_set_columns(stmt.set)!

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	count := stmt.update(mut conn, params)!

	// The count is all of the rows that the UPDATE identified, also when their
	// values did not change.
	//
	// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.f.iii
	return new_result_msg('UPDATE ${count}', elapsed_parse, t.elapsed())
}

// check_set_columns returns an error if the SET changes a column more than one
// time.
//
// ISO/IEC 9075-2:2023, 14.15, <set clause list>, Syntax Rules, 8
fn check_set_columns(set []SetClause) ! {
	mut set_columns := map[string]bool{}
	for clause in set {
		if clause.column_name in set_columns {
			return sqlstate_42601('column ${clause.column_name} is set more than once')
		}
		set_columns[clause.column_name] = true
	}
}

// update updates the rows and returns the number of rows that it identified. The
// caller must have the write connection open.
fn (stmt UpdateStatementSearched) update(mut conn Connection, params map[string]Value) !int {
	outer_running := conn.kept_plan_scope()
	defer {
		conn.end_kept_plan_scope(outer_running)
	}
	mut plan := conn.plan(conn.cached_plan(stmt, params)!)
	conn.set_last_explain(plan)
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
	table := catalog.storage.table(table_name.storage_id())
	base_rows := if is_view { conn.base_rows(target, rows)! } else { rows }
	mut set := stmt.new_update_set(mut conn, params, table, target, is_view, plan.columns())!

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
	// The plan has no step for the SET. Thus, the work of the SET (such as
	// the work of a subquery) is added to the last step of the plan.
	mut set_step := conn.step
	if plan.operations.len > 0 {
		set_step = plan.operations.last().step_stats()
	}
	previous_step := conn.enter_step(set_step)
	mut in_set_step := true
	defer {
		if in_set_step {
			conn.leave_step(previous_step)
		}
	}
	for r, row in rows {
		conn.begin_row()
		change, did_modify := set.change(mut conn, row, base_rows[r], generated_columns, check_constraints)!
		// vsql does not write a row that does not change, but it counts the
		// row.
		if did_modify {
			changes << change
		}
	}
	conn.leave_step(previous_step)
	in_set_step = false

	// Replace each row with its new row.
	//
	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 14.a
	// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 17.a
	// ISO/IEC 9075-2:2023, 15.14, Effect of replacing rows in base tables, General Rules, 10.b
	catalog.storage.replace_rows(table, changes)!
	apply_referential_actions(mut conn, mut catalog.storage, table, changes)!

	// ISO/IEC 9075-2:2023, 14.14, <update statement: searched>, General Rules, 14.b.ii
	// ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 17.b.ii
	if is_view {
		conn.check_view_option(target, changes.map(it.new))!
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

		empty_row := new_empty_row(set.row_columns, set.row_table_id)
		for i, clause in stmt.set {
			column_name := set.column_names[i]
			table_column := table.column(column_name)!
			if table_column.generated != none {
				continue
			}
			set_value := set.compile(table_column, clause)!.eval(mut conn, empty_row, params)!
			raw_value := assignable_value(mut conn, set_value, table_column.typ)!
			cast(mut conn, 'for column ${column_name}', raw_value, table_column.typ)!
		}
	}

	conn.note_row_changes(table, base_rows, changes, stmt.current_of)!

	return rows.len
}

// UpdateSet compiles the <set clause list> of an UPDATE, or of a <merge update
// specification> (see MergeStatement).
struct UpdateSet {
	set []SetClause
	// table is the base table.
	table Table
	// column_names has the column of the base table for each <set clause>.
	column_names []string
	// has_correlation is true if the columns in the set clauses do not have the
	// name of the base table (see new_update_set).
	has_correlation bool
	// row_columns are the columns of the rows that the plan read, which have the
	// name row_table_id.
	row_columns  []Column
	row_table_id string
	// is_view is true if the columns of a base row have the full names of the
	// columns of the base table. If not, they have the name row_table_id.
	is_view bool
mut:
	c Compiler
	// compiled has the value of each <set clause>, by its position. vsql
	// compiles it for the first row, and keeps it for the rows after it.
	compiled map[int]BoundExpr
}

// new_update_set checks the columns of the <set clause list>. An UPDATE of a view
// changes the columns of its base table. read_columns are the columns of the
// plan that reads the rows.
fn (stmt UpdateStatementSearched) new_update_set(mut conn Connection, params map[string]Value, table Table, target UpdatableView, is_view bool, read_columns []Column) !UpdateSet {
	column_names := set_column_names(stmt.set, table, target, is_view)!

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
	row_columns := if has_correlation { read_columns } else { table.columns }
	row_table_id := if has_correlation { range_name.id() } else { table.name.id() }
	mut tables := map[string]&Table{}
	if has_correlation {
		tables[row_table_id] = &Table{
			name:    range_name
			columns: row_columns
		}
	}

	return UpdateSet{
		table:           table
		column_names:    column_names
		has_correlation: has_correlation
		row_columns:     row_columns
		row_table_id:    row_table_id
		is_view:         is_view
		set:             stmt.set
		c:               Compiler{
			conn:   conn
			params: params
			tables: tables
		}
	}
}

// set_column_names returns the column of the base table for each <set clause>.
// The only permitted value for a generated column, or a GENERATED ALWAYS
// identity column, is DEFAULT.
//
// ISO/IEC 9075-2:2023, 14.15, <set clause list>, Syntax Rules, 5
fn set_column_names(set []SetClause, table Table, target UpdatableView, is_view bool) ![]string {
	mut column_names := []string{cap: set.len}
	for clause in set {
		column_name := if is_view {
			target.base_column(clause.column_name)!
		} else {
			clause.column_name
		}
		is_default := if clause.source is ContextuallyTypedValueSpecification {
			clause.source is DefaultSpecification
		} else {
			false
		}
		if table.column(column_name)!.is_generated_always() && !is_default {
			return sqlstate_428c9(column_name)
		}
		column_names << column_name
	}

	return column_names
}

// change returns the old row and the new row of the table. base is the row of the
// base table that row came from. The new row is a copy of the old row,
// with the value of each <set clause>. The result is false if no value changed.
//
// ISO/IEC 9075-2:2023, 15.5, Evaluating a <set clause list>, General Rules, 3.b.ii
fn (mut s UpdateSet) change(mut conn Connection, row Row, base Row, generated_columns GeneratedColumns, check_constraints CheckConstraints) !(RowChange, bool) {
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

	for i, clause in s.set {
		column_name := s.column_names[i]
		table_column := s.table.column(column_name)!

		// vsql sets a generated column when it knows the other columns
		// (see GeneratedColumns.apply).
		if table_column.generated != none {
			continue
		}

		if i !in s.compiled {
			s.compiled[i] = s.compile(table_column, clause)!
		}
		set_value := s.compiled[i] or { return error('not compiled') }.eval(mut conn, row,
			s.c.params)!
		raw_value := assignable_value(mut conn, set_value, table_column.typ)!

		if table_column.not_null && raw_value.is_null {
			return sqlstate_23502(s.table, column_name)
		}

		// Here, NULL is like a known value (but not in most comparisons).
		// A change from a value that is not NULL to NULL is a change, and a
		// NULL that stays NULL is not a change.
		column_id := if s.is_view {
			table_column.name.id()
		} else {
			'${s.row_table_id}.${column_name}'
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
			row2.data.set(column_id, cast(mut conn, 'for column ${column_name}', raw_value,
				table_column.typ)!)
		}
	}

	if !did_modify {
		return RowChange{}, false
	}

	// Remove the table names from the column names, so that the storage can
	// write the row.
	mut after := row2.for_storage()
	generated_columns.apply(mut conn, mut after)!
	check_constraints.verify(mut conn, after)!

	return RowChange{
		old: base.for_storage()
		new: after
	}, true
}

// replace_rows replaces each row of the table with its new row, or deletes it.
//
// vsql checks the PRIMARY KEY after all of the rows change, not after each row.
// If not, "SET id = id + 1" fails on the old key of the next row. Thus, vsql
// first deletes a row that gets a new key, and adds it again after the update
// of all of the rows. vsql checks UNIQUE and FOREIGN KEY constraints after
// that, and after the referential actions (see apply_referential_actions).
//
// ISO/IEC 9075-2:2023, 4.25.2, Checking of constraints
fn (mut f Storage) replace_rows(table Table, changes []RowChange) ! {
	mut moved := []Row{}
	for change in changes {
		mut before := change.old
		if change.is_delete {
			f.delete_row(table.name.storage_id(), mut before)!
			continue
		}

		mut after := change.new
		if before.object_key(table)! != after.object_key(table)! {
			f.delete_row(table.name.storage_id(), mut before)!
			moved << after
		} else {
			f.update_row(before, mut after, table)!
		}
	}

	for mut row in moved {
		f.write_row(mut row, table)!
	}
}

// compile compiles the value of a <set clause> for the column. DEFAULT for an
// identity column is the next value of its sequence.
//
// ISO/IEC 9075-2:2023, 15.14, Effect of replacing rows in base tables, General Rules, 7.a
fn (mut s UpdateSet) compile(column Column, clause SetClause) !BoundExpr {
	if !s.has_correlation {
		s.c.context = Identifier{
			catalog_name: column.name.catalog_name
			schema_name:  column.name.schema_name
			entity_name:  s.table.name.entity_name
		}
	}
	s.c.null_type = column.typ
	s.c.default_value = column.default_value
	s.c.identity = identity_of(s.table, column)

	return clause.source.compile(mut s.c)!
}

// check_update checks an UPDATE that is the body of a procedure, without running
// it. It checks the target, the search condition, and the columns of the SET with
// the types of their values. usage gets the objects that the UPDATE uses, unless it is nil
// (see ViewUsage).
fn (stmt UpdateStatementSearched) check_update(mut conn Connection, usage &ViewUsage) ! {
	check_set_columns(stmt.set)!
	params := map[string]Value{}
	target, is_view := conn.view_target(stmt.table_name, params)!
	conn.check_search_condition(stmt.table_name, stmt.correlation_name, stmt.where, usage)!

	view_usage := conn.view_usage
	defer {
		conn.view_usage = view_usage
	}

	// This plan reads each column of the table, which is not a use of the
	// column (see check_search_condition).
	conn.view_usage = unsafe { nil }
	plan := conn.plan(create_plan(stmt, params, mut conn)!)
	conn.view_usage = usage

	target_name := conn.resolve_target_identifier(stmt.table_name)!
	table_name := if is_view { target.table } else { target_name }
	table := conn.catalog_for(table_name).storage.table(table_name.storage_id())
	mut set := stmt.new_update_set(mut conn, params, table, target, is_view, plan.columns())!
	for i, clause in stmt.set {
		if !isnil(usage) {
			usage.add_column(target_name, clause.column_name)
			usage.add_column(table_name, set.column_names[i])
		}
		column := table.column(set.column_names[i])!
		if column.generated != none {
			continue
		}
		conn.check_body_assignment(set.compile(column, clause)!.typ, column.typ)!
	}
}

fn (stmt UpdateStatementSearched) explain(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut plan := conn.plan(create_plan(stmt, params, mut conn)!)
	conn.set_last_explain(plan)

	return plan.explain(elapsed_parse, conn.cost_weights()!)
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
