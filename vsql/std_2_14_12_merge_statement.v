module vsql

import time

// ISO/IEC 9075-2:2023, 14.12, <merge statement>
//
// This file contains MERGE, which updates, deletes and inserts the rows of a
// table (the target) from the rows of a different table or query (the source).

// MergeStatement is a <merge statement>.
struct MergeStatement {
	table_name Identifier
	// correlation_name is empty if there is no correlation name.
	correlation_name Identifier
	source           TablePrimary
	condition        BooleanValueExpression
	clauses          []MergeWhenClause
}

// MergeAction is what a <merge when clause> does.
enum MergeAction {
	update
	delete
	insert
}

// A MergeWhenClause is a <merge when matched clause> (an update or delete), or a
// <merge when not matched clause> (an insert):
//
// - condition is the <search condition> after AND.
// - set is for an update.
// - columns, overriding and values are for an insert, and are the same as in an
//   InsertStatement.
struct MergeWhenClause {
	action     MergeAction
	condition  ?BooleanValueExpression
	set        []SetClause
	columns    []Identifier
	overriding string
	values     []ContextuallyTypedRowValueConstructorElement
}

fn (clause MergeWhenClause) is_matched() bool {
	return clause.action != .insert
}

// BoundMerge is a MERGE with the tables and columns that its names identify (see
// MergeStatement.bind).
struct BoundMerge {
	plan_id PlanId
	// table is the base table. If the target is a view, target is the view.
	table   Table
	target  UpdatableView
	is_view bool
	// target_id is the name that the columns of the target have in a row of the
	// plan.
	target_id string
mut:
	clauses []BoundMergeClause
}

// BoundMergeClause is a MergeWhenClause with compiled expressions.
struct BoundMergeClause {
	action MergeAction
mut:
	// condition is empty if the clause has no <search condition>.
	condition []BoundExpr
	// set is for an update.
	set ?&UpdateSet
	// values are for an insert. They are the columns that are not generated.
	values []BoundMergeValue
}

struct BoundMergeValue {
	column Column
mut:
	value BoundExpr
}

// MergeSubject is a row of the target that a <merge when matched clause>
// changes. row is the row of the source that it matches, together with the
// row of the target.
struct MergeSubject {
	clause int
	row    Row
}

// MergeChanges are the changes of a MERGE, which vsql finds before it writes a
// row.
struct MergeChanges {
	// rows are the rows of the base table that the MERGE identified, also when
	// their values do not change.
	rows    []Row
	changes []RowChange
mut:
	inserted []Row
}

fn (stmt MergeStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	count := stmt.merge(mut conn, params)!

	return new_result_msg('MERGE ${count}', elapsed_parse, t.elapsed())
}

// merge changes the rows of the target and returns the row count (see
// row_count). The caller must have the write connection open.
fn (stmt MergeStatement) merge(mut conn Connection, params map[string]Value) !int {
	mut bound := stmt.bind(mut conn, params, unsafe { nil })!

	// vsql reads all of the source, with the rows of the target that match,
	// before it changes a row.
	//
	// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 5
	mut plan := conn.plan(bound.plan_id)
	conn.set_last_explain(plan)
	rows := plan.execute([]Row{})!

	// The plan has no step for the clauses. Thus, their work (such as the work
	// of a subquery) is added to the last step of the plan.
	previous_step := conn.enter_step(plan.operations.last().step_stats())
	mut merged := bound.find_changes(mut conn, rows, params) or {
		conn.leave_step(previous_step)
		return err
	}
	conn.leave_step(previous_step)

	// The changes are made as if each <merge when matched clause> came first.
	// The order of the clauses would be visible only in the referential actions
	// of a table that references itself.
	//
	// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 6.a.i.5, 6.a.i.7 and 6.a.ii.8
	// ISO/IEC 9075-2:2023, 15.8, Effect of deleting rows from base tables, General Rules, 8
	// ISO/IEC 9075-2:2023, 15.14, Effect of replacing rows in base tables, General Rules, 10.b
	mut catalog := conn.catalog_for(bound.table.name)
	catalog.storage.replace_rows(bound.table, merged.changes)!
	insert_after_referential_actions(mut conn, mut catalog.storage, bound.table, merged.changes, mut
		merged.inserted)!

	// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 7
	// ISO/IEC 9075-2:2023, 15.17, Checking of views that specify CHECK OPTION, General Rules, 3 and 4.e.iii
	if bound.is_view {
		mut written := merged.changes.filter(!it.is_delete).map(it.new)
		written << merged.inserted
		conn.check_view_option(bound.target, written)!
	}
	conn.note_row_changes(bound.table, merged.rows, merged.changes, none)!

	// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 8
	if rows.len == 0 {
		conn.add_warning(sqlstate_02000())
	}

	return stmt.row_count(rows)
}

// row_count is the ROW_COUNT of the MERGE. It counts each row of the source
// together with each row of the target that it matches, if there is a <merge
// when matched clause>. It also counts each row of the source that does not
// match, if there is a <merge when not matched clause>. The search conditions of
// the clauses do not change the count, so it can be more than the number of rows
// that changed.
//
// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.f.ii.1, 2.f.ii.2 and 2.f.ii.3
fn (stmt MergeStatement) row_count(rows []Row) int {
	counts_matched := stmt.clauses.any(it.is_matched())
	counts_unmatched := stmt.clauses.any(!it.is_matched())

	return rows.count((it.id.len > 0 && counts_matched) || (it.id.len == 0 && counts_unmatched))
}

// find_changes finds the change of each clause for rows, which are the rows of
// the plan (see create_merge_plan). Each value sees the table as it was before
// the MERGE, and a row that the MERGE inserts cannot match.
fn (mut m BoundMerge) find_changes(mut conn Connection, rows []Row, params map[string]Value) !MergeChanges {
	mut matched := map[string][]Row{}
	mut unmatched := []Row{}
	for row in rows {
		if row.id.len > 0 {
			unsafe {
				matched[row.id.bytestr()] << row
			}
		} else {
			unmatched << row
		}
	}

	mut subjects := []MergeSubject{}
	for _, matching in matched {
		subjects << m.subject(mut conn, matching, params)!
	}

	check_constraints := new_check_constraints(mut conn, m.table)!
	generated_columns := new_generated_columns(mut conn, m.table)!

	base_rows := if m.is_view {
		conn.base_rows(m.target, subjects.map(it.row))!
	} else {
		subjects.map(m.target_row(it.row))
	}
	mut changes := []RowChange{}
	for i, subject in subjects {
		mut set := m.clauses[subject.clause].set or {
			changes << RowChange{
				old:       base_rows[i].for_storage()
				is_delete: true
			}
			continue
		}
		conn.begin_row()
		change, did_modify := set.change(mut conn, subject.row, base_rows[i], generated_columns, check_constraints)!
		if did_modify {
			changes << change
		}
	}

	mut inserted := []Row{}
	for row in unmatched {
		conn.begin_row()
		values, has_clause := m.insert_values(mut conn, row, params)!
		if !has_clause {
			continue
		}
		mut new := new_row(values)
		generated_columns.apply(mut conn, mut new)!
		check_constraints.verify(mut conn, new)!
		inserted << new
	}

	return MergeChanges{base_rows, changes, inserted}
}

// subject finds the <merge when matched clause> that changes a row of the
// target. matching has the row of the target with each row of the source that it
// matches. The clause is the first one whose condition is true for a row of the
// source. If it is true for more than one, vsql cannot know which row to use. The
// result is empty if there is no clause.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 6.a.i.1.A.II
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 6.a.i.1.B.I and 6.a.i.1.B.II
fn (mut m BoundMerge) subject(mut conn Connection, matching []Row, params map[string]Value) ![]MergeSubject {
	for i, mut clause in m.clauses {
		if clause.action == .insert {
			continue
		}

		mut subjects := []MergeSubject{}
		for row in matching {
			conn.begin_row()
			if clause.is_true(mut conn, row, params)! {
				subjects << MergeSubject{i, row}
			}
		}
		if subjects.len > 1 {
			return sqlstate_21000('more than one row of the source matches the same row of ${m.table.name}')
		}
		if subjects.len == 1 {
			return subjects
		}
	}

	return []MergeSubject{}
}

// insert_values returns the values of the columns that are not generated, for a
// row of the source that does not match. They come from the first <merge when not
// matched clause> whose condition is true. The result is false if there is no
// such clause.
//
// The General Rules find the rows with a join of the target and the source.
// Read exactly, they also insert a row whose condition is unknown, and they
// ignore the condition if the target is empty. vsql does not do this. It uses the
// condition in the same way as WHEN MATCHED, as all other databases do.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 6.a.ii.1 to 6.a.ii.5
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 6.a.ii.7.A, 6.a.ii.7.C and 6.a.ii.7.D
fn (mut m BoundMerge) insert_values(mut conn Connection, row Row, params map[string]Value) !(map[string]Value, bool) {
	mut values := map[string]Value{}
	for mut clause in m.clauses {
		if clause.action != .insert || !clause.is_true(mut conn, row, params)! {
			continue
		}

		for bound in clause.values {
			value := bound.value.eval(mut conn, row, params)!
			values[bound.column.name.sub_entity_name] = stored_value(mut conn, m.table,
				bound.column, value)!
		}
		return values, true
	}

	return values, false
}

// is_true evaluates the <search condition> of the clause for a row of the plan.
fn (mut clause BoundMergeClause) is_true(mut conn Connection, row Row, params map[string]Value) !bool {
	if clause.condition.len == 0 {
		return true
	}
	conn.add_evaluations(1)

	return clause.condition[0].eval(mut conn, row, params)!.is_true()
}

// target_row is the part of a row of the plan that is the row of the target.
fn (m BoundMerge) target_row(row Row) Row {
	mut target := Row{
		id:  row.id
		tid: row.tid
	}
	for column in m.table.columns {
		key := '${m.target_id}.${column.name.sub_entity_name}'
		target.data.set(key, row.data.value(key))
	}

	return target
}

// create_merge_plan reads all of the rows of the source, with each row of the
// target that matches. For a row of the source that does not match, the columns
// of the target are NULL. This is a LEFT join, so that it can find the rows of
// the target by a key. Each row has the id of its row of the target, or no id if
// it does not match (see JoinOperation.match_inner_rows).
//
// As in all joins, the two tables cannot have the same name.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 8.a, 8.b, 9, 10 and 12
fn create_merge_plan(stmt MergeStatement, exprs SelectList, params map[string]Value, mut conn Connection) !(PlanId, map[string]&Table) {
	return create_select_plan(QuerySpecification{
		exprs:            exprs
		table_expression: &TableExpression{
			from_clause: QualifiedJoin{
				left_table:    &TableReference(stmt.source)
				join_type:     .left
				right_table:   &TableReference(TablePrimary{
					body:        stmt.table_name
					correlation: Correlation{
						name: stmt.correlation_name
					}
				})
				specification: stmt.condition
			}
		}
	}, params, mut conn, false)
}

// bind finds the target and the source, makes the plan and compiles the clauses.
// It does not read a row. Thus, an error in a clause does not depend on the rows.
// vsql also uses it to prepare a MERGE and to check the body of a procedure.
// usage gets the objects that the clauses use, unless it is nil (see ViewUsage).
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 2, 3, 4 and 7
fn (stmt MergeStatement) bind(mut conn Connection, params map[string]Value, usage &ViewUsage) !BoundMerge {
	view_usage := conn.view_usage
	defer {
		conn.view_usage = view_usage
	}

	// This plan reads each column of the tables, which is not a use of the
	// column (see check_merge).
	conn.view_usage = unsafe { nil }
	plan_id, tables := create_merge_plan(stmt, AsteriskExpr(true), params, mut conn)!
	conn.view_usage = usage

	target, is_view := conn.view_target(stmt.table_name, params)!
	target_name := conn.resolve_target_identifier(stmt.table_name)!
	table_name := if is_view { target.table } else { target_name }
	table := conn.catalog_for(table_name).storage.table(table_name.storage_id())
	target_id := if stmt.correlation_name.sub_entity_name != '' {
		stmt.correlation_name.id()
	} else {
		target_name.id()
	}

	mut bound := BoundMerge{
		plan_id:   plan_id
		table:     table
		target:    target
		is_view:   is_view
		target_id: target_id
	}

	// The condition and values of a <merge when not matched clause> can use only
	// the source, because there is no row of the target. The scope of the target
	// includes that condition, but not the values.
	//
	// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 9
	// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 20.b
	mut source_tables := tables.clone()
	source_tables.delete(target_id)

	for clause in stmt.clauses {
		mut c := Compiler{
			conn:   conn
			params: params
			tables: if clause.is_matched() { tables } else { source_tables }
		}
		mut bound_clause := BoundMergeClause{
			action: clause.action
		}
		if condition := clause.condition {
			// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 1
			not_allowed := conn.next_value_not_allowed
			conn.next_value_not_allowed = 'WHEN'
			value := condition.compile(mut c) or {
				conn.next_value_not_allowed = not_allowed
				return err
			}
			conn.next_value_not_allowed = not_allowed
			compiled := c.with_boolean_type(value)
			check_no_aggregate(compiled.contains_agg, 'WHEN')!
			if compiled.typ.typ != .is_boolean {
				return sqlstate_42804('in expression', 'BOOLEAN', compiled.typ.str())
			}
			bound_clause.condition << compiled
		}

		match clause.action {
			.update { bound_clause.set = bound.bind_set(mut conn, clause, c, target_name, usage)! }
			.insert {
				bound_clause.values = bound.bind_values(mut conn, clause, mut c, target_name, usage)!
			}
			.delete {}
		}
		bound.clauses << bound_clause
	}

	return bound
}

// bind_set compiles the <set clause list> of a <merge update specification>.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 16
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 6.a.i.1.B.III.2
fn (m BoundMerge) bind_set(mut conn Connection, clause MergeWhenClause, c Compiler, target_name Identifier, usage &ViewUsage) !&UpdateSet {
	check_set_columns(clause.set)!
	mut set := &UpdateSet{
		set:             clause.set
		table:           m.table
		column_names:    set_column_names(clause.set, m.table, m.target, m.is_view)!
		has_correlation: true
		row_table_id:    m.target_id
		is_view:         m.is_view
		c:               c
	}
	for i, set_clause in clause.set {
		column := m.table.column(set.column_names[i])!
		if !isnil(usage) {
			usage.add_column(target_name, set_clause.column_name)
			usage.add_column(m.table.name, set.column_names[i])
		}
		if column.generated != none {
			continue
		}
		parameters := set.c.parameters
		compiled := set.c.with_type(set.compile(column, set_clause)!, column.typ)
		if set.c.parameters == parameters {
			conn.check_body_assignment(compiled.typ, column.typ)!
		}
		set.compiled[i] = compiled
	}

	return set
}

// bind_values compiles the value of each column of a <merge insert
// specification>. Without an <insert column list>, the list is all of the
// columns of the target. A column that is not in the list gets its default.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 15 and 17
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 18.a, 18.d, 18.e, 18.f and 18.g
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 18.h.ii and 18.h.iii
fn (m BoundMerge) bind_values(mut conn Connection, clause MergeWhenClause, mut c Compiler, target_name Identifier, usage &ViewUsage) ![]BoundMergeValue {
	check_insert_columns(clause.columns)!
	mut names := clause.columns.map(it.sub_entity_name)
	if names.len == 0 {
		names = if m.is_view {
			m.target.view.columns
		} else {
			m.table.columns.map(it.name.sub_entity_name)
		}
	}
	mut columns := []Identifier{cap: names.len}
	for name in names {
		base_name := if m.is_view { m.target.base_column(name)! } else { name }
		if !isnil(usage) {
			usage.add_column(target_name, name)
			usage.add_column(m.table.name, base_name)
		}
		columns << m.table.column(base_name)!.name
	}

	// The rules for the values are the same as the rules of an INSERT.
	insert := InsertStatement{
		overriding: clause.overriding
	}
	insert.check_override_clause(m.table, columns)!
	check_insert_degree(columns.len, clause.values.len)!

	// A subquery of these values can read the target without Feature F781 (see
	// flag_self_reference).
	flagged_tables := conn.flagged_tables.len
	mut values := []BoundMergeValue{cap: m.table.columns.len}
	for i, name in columns {
		column := m.table.column(name.sub_entity_name)!
		element := insert.column_element(column, clause.values[i])!
		if column.generated != none {
			continue
		}
		parameters := c.parameters
		value := compile_insert_value(mut c, m.table, column, element)!
		if c.parameters == parameters {
			conn.check_body_assignment(value.typ, column.typ)!
		}
		values << BoundMergeValue{column, value}
	}
	for column in m.table.columns {
		if column.generated == none
			&& !columns.any(it.sub_entity_name == column.name.sub_entity_name) {
			values << BoundMergeValue{column, compile_insert_value(mut c, m.table, column,
				ContextuallyTypedValueSpecification(DefaultSpecification{}))!}
		}
	}
	conn.flagged_tables.trim(flagged_tables)

	return values
}

// check_merge checks a MERGE that is the body of a procedure, without running it.
// usage gets the objects that the MERGE uses, unless it is nil (see ViewUsage).
fn (stmt MergeStatement) check_merge(mut conn Connection, usage &ViewUsage) ! {
	params := map[string]Value{}
	view_usage := conn.view_usage
	conn.view_usage = usage
	defer {
		conn.view_usage = view_usage
	}

	// The plan reads no column, because only the columns of the search condition
	// are dependencies of the statement.
	create_merge_plan(stmt, one_expression(), params, mut conn)!
	stmt.bind(mut conn, params, usage)!
}

fn (stmt MergeStatement) explain(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut plan := conn.plan(create_plan(stmt, params, mut conn)!)
	conn.set_last_explain(plan)

	return plan.explain(elapsed_parse, conn.cost_weights()!)
}

// merge_statement is a <merge statement>. The source cannot be a <joined table>,
// so it is a table_primary.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 11
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Conformance Rules, 4 and 5
fn (mut p Parser) merge_statement() !Stmt {
	p.expect(token_merge)!
	p.expect(token_into)!
	p.flag('F312')
	table_name := p.table_name()!
	correlation_name := p.target_correlation_name()!
	p.expect(token_using)!
	source := p.table_primary()!
	p.expect(token_on)!
	condition := p.search_condition()!

	mut clauses := [p.merge_when_clause()!]
	for p.peek() == token_when {
		clauses << p.merge_when_clause()!
	}
	matched := clauses.count(it.is_matched())
	if matched > 1 || clauses.len - matched > 1 {
		p.flag('F313')
	}

	return Stmt(MergeStatement{table_name, correlation_name, source, condition, clauses})
}

// merge_when_clause is a <merge when clause>.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Conformance Rules, 6 and 7
fn (mut p Parser) merge_when_clause() !MergeWhenClause {
	p.expect(token_when)!
	is_matched := !p.accept(token_not)
	p.expect(token_matched)!
	mut condition := ?BooleanValueExpression(none)
	if p.accept(token_and) {
		p.flag('F313')
		condition = p.search_condition()!
	}
	p.expect(token_then)!

	if is_matched && p.accept(token_delete) {
		p.flag('F314')
		return MergeWhenClause{
			action:    .delete
			condition: condition
		}
	}
	if is_matched {
		p.expect(token_update)!
		p.expect(token_set)!
		return MergeWhenClause{
			action:    .update
			condition: condition
			set:       p.set_clause_list()!
		}
	}

	p.expect(token_insert)!
	columns := if p.peek() == token_operator_left_paren {
		p.insert_column_list()!
	} else {
		[]Identifier{}
	}
	overriding := if p.peek() == token_overriding { p.override_clause()! } else { '' }
	p.expect(token_values)!
	p.expect(token_operator_left_paren)!
	values := p.contextually_typed_row_value_constructor_element_list()!
	p.expect(token_operator_right_paren)!

	return MergeWhenClause{
		action:     .insert
		condition:  condition
		columns:    columns
		overriding: overriding
		values:     values
	}
}
