module vsql

import time

// ISO/IEC 9075-2:2023, 14.12, <merge statement>
//
// Conditionally update rows of a table, or insert new rows into a table.

struct MergeStatement {
	table_name Identifier
	// correlation_name is empty if there is no correlation name.
	correlation_name Identifier
	source           TablePrimary
	condition        BooleanValueExpression
	clauses          []MergeWhenClause
}

// A MergeWhenClause is one of these:
//
// - A <merge when matched clause> (matched is true). It updates the target row
//   with set.
// - A <merge when not matched clause>. It inserts a row of values into columns
//   (all of the columns if columns is empty). It can have an <override clause>,
//   as for an INSERT (see InsertStatement).
struct MergeWhenClause {
	matched    bool
	set        []SetClause
	columns    []Identifier
	overriding string
	values     []ContextuallyTypedRowValueConstructorElement
}

// A MergeContext is what each row of a MERGE needs to work out its change.
struct MergeContext {
	table     Table
	target_id string
	// tables are the source and the target, and source_tables is only the source,
	// which is all that the VALUES of an INSERT can reference.
	tables        map[string]&Table
	source_tables map[string]&Table
	params        map[string]Value
	check         CheckConstraints
	generated     GeneratedColumns
mut:
	// compiled is the value of each <set clause>, by the position of the clause
	// and of the <set clause>. vsql compiles the value for the first row. Then
	// it keeps the result for the rows after it.
	compiled map[string]BoundExpr
}

// check returns an error when a <set clause> sets a column more than once, or
// an <insert column list> has a column more than once.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 17
// ISO/IEC 9075-2:2023, 14.15, <set clause list>, Syntax Rules, 8
fn (stmt MergeStatement) check() ! {
	for clause in stmt.clauses {
		mut set_columns := map[string]bool{}
		for set in clause.set {
			if set.column_name in set_columns {
				return sqlstate_42601('column ${set.column_name} is set more than once')
			}
			set_columns[set.column_name] = true
		}

		mut insert_columns := map[string]bool{}
		for column in clause.columns {
			if column.sub_entity_name in insert_columns {
				return sqlstate_42601('column ${column.sub_entity_name} is specified more than once')
			}
			insert_columns[column.sub_entity_name] = true
		}
	}
}

// plan reads all of the rows of the source, each with the row of the target
// that it matches. If a row does not match a row of the target, the columns of
// the target are NULL. This is a LEFT JOIN. Thus, an index (or PRIMARY KEY) of
// the target can find the row that each row of the source matches. Each joined
// row has the id of its target row (see JoinOperation). A row that does not
// match has no id.
//
// The source and the target cannot have the same name, as for all two tables
// of a join.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 8, 9, 10 and 12
fn (stmt MergeStatement) plan(params map[string]Value, mut conn Connection) !(PlanId, map[string]&Table) {
	return create_select_plan(QuerySpecification{
		exprs:            AsteriskExpr(true)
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

// resolve finds the target table, its columns and the source. Thus, a name that
// does not exist is an error when vsql prepares the statement.
fn (stmt MergeStatement) resolve(params map[string]Value, mut conn Connection) ! {
	table := conn.resolved_table(stmt.table_name)!
	for clause in stmt.clauses {
		for set in clause.set {
			table.column(set.column_name)!
		}
		for column in clause.columns {
			table.column(column.sub_entity_name)!
		}
	}
	stmt.plan(params, mut conn)!
}

// check_columns returns an error in these cases:
//
// - A generated column, or a GENERATED ALWAYS identity column, gets a value
//   that is not DEFAULT. Only the identity column of an INSERT with an
//   <override clause> can get a different value.
// - An INSERT does not have one value for each column.
//
// These errors do not change with the rows (they are Syntax Rules). Thus, vsql
// checks them before it reads a row.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 18.a, 18.d, 18.f and 18.h
// ISO/IEC 9075-2:2023, 14.15, <set clause list>, Syntax Rules, 5
fn (stmt MergeStatement) check_columns(table Table) ! {
	for clause in stmt.clauses {
		if clause.matched {
			for set in clause.set {
				if table.column(set.column_name)!.is_generated_always() && !is_default_update(set.source) {
					return sqlstate_428c9(set.column_name)
				}
			}
			continue
		}

		columns := clause.insert_columns(table)
		clause.insert_statement(stmt.table_name).check_override_clause(table, columns)!
		check_insert_degree(columns.len, clause.values.len)!
		for i, column in columns {
			table_column := table.column(column.sub_entity_name)!
			mut always := table_column.generated != none
			if identity := table_column.identity {
				always = identity.always && clause.overriding == ''
			}
			if always && !is_default_specification(clause.values[i]) {
				return sqlstate_428c9(column.sub_entity_name)
			}
		}
	}
}

// is_default_update is true when the value of a <set clause> is DEFAULT.
fn is_default_update(source UpdateSource) bool {
	return if source is ContextuallyTypedValueSpecification {
		source is DefaultSpecification
	} else {
		false
	}
}

fn (stmt MergeStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

	stmt.check()!

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	mut table_name := conn.resolve_table_identifier(stmt.table_name, false)!
	mut catalog := conn.catalog_for(table_name)
	table := catalog.storage.table(table_name.storage_id())

	stmt.check_columns(table)!

	// The source (and the target row each of its rows matches) is read before
	// any row is changed.
	//
	// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 5
	plan_id, tables := stmt.plan(params, mut conn)!
	mut plan := conn.plan(plan_id)
	conn.set_last_explain(plan)
	rows := plan.execute([]Row{})!

	target_id := if stmt.correlation_name.sub_entity_name != '' {
		stmt.correlation_name.id()
	} else {
		table_name.id()
	}
	mut source_tables := tables.clone()
	source_tables.delete(target_id)
	mut ctx := MergeContext{
		table:         table
		target_id:     target_id
		tables:        tables
		source_tables: source_tables
		params:        params
		check:         new_check_constraints(mut conn, table)!
		generated:     new_generated_columns(mut conn, table)!
	}

	// vsql finds all of the changes before it makes a change. Thus, a row that
	// the MERGE inserts cannot match, and each value sees the table as it was
	// before the MERGE. The first <merge when matched clause> updates each row
	// of the target that a row of the source matches. The first <merge when not
	// matched clause> inserts a row for each row of the source that does not
	// match a row of the target.
	//
	// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 6.a.i.1, 6.a.ii.5 and 6.a.ii.6
	mut subjects := map[string]bool{}
	mut subject_rows := []Row{}
	mut changes := []RowChange{}
	mut inserts := []Row{}
	for row in rows {
		conn.begin_row()
		for i, clause in stmt.clauses {
			if clause.matched != (row.id.len > 0) {
				continue
			}

			if clause.matched {
				// A row of the target can only be changed by one row of the
				// source.
				//
				// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 6.a.i.1.B.II
				key := row.id.bytestr()
				if key in subjects {
					return sqlstate_21000('more than one row of the source matches the same row of ${table.name}')
				}
				subjects[key] = true
				subject_rows << row
				change, did_modify := ctx.update(mut conn, row, i, clause)!
				if did_modify {
					changes << change
				}
			} else {
				inserts << ctx.insert(mut conn, row, stmt.table_name, clause)!
			}
			break
		}
	}

	// Each subject row is replaced by its new row, like an UPDATE (a row that
	// gets a new key is deleted first, and added back once the other rows have
	// been replaced), and then the new rows are inserted. The constraints are
	// checked once every row has been written.
	//
	// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 6.a.i.5 and 6.a.ii.8
	mut moved := []Row{}
	for change in changes {
		mut before := change.old
		mut after := change.new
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
	for mut row in inserts {
		catalog.storage.write_row(mut row, table)!
	}
	apply_referential_actions(mut conn, mut catalog.storage, table, changes)!
	catalog.storage.check_unique_indexes(table, inserts)!
	catalog.storage.check_unique_constraints(table, inserts)!
	catalog.storage.check_foreign_keys(mut conn, table, inserts)!
	conn.note_row_changes(table, subject_rows, changes, none)!

	// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 8
	if rows.len == 0 {
		conn.add_warning(sqlstate_02000())
	}

	// The count is all of the rows that the MERGE updated (also when their
	// values did not change) or inserted.
	//
	// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.f.iii
	return new_result_msg('MERGE ${subject_rows.len + inserts.len}', elapsed_parse, t.elapsed())
}

// update returns the target row of row, and its candidate new row with the
// value of each <set clause>. row is a row of the source, with the target row
// that it matched. The value of a <set clause> can refer to the source and to
// the target. The result is false if none of the values changed.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 6.a.i.1.B.III
// ISO/IEC 9075-2:2023, 15.5, Evaluating a <set clause list>, General Rules, 3.b.ii
fn (mut ctx MergeContext) update(mut conn Connection, row Row, n int, clause MergeWhenClause) !(RowChange, bool) {
	mut before := Row{
		id:  row.id
		tid: row.tid
	}
	for column in ctx.table.columns {
		before.data.set(column.name.sub_entity_name, row.data.value('${ctx.target_id}.${column.name.sub_entity_name}'))
	}
	mut after := Row{
		id:   row.id
		tid:  row.tid
		data: before.data.clone()
	}

	mut c := Compiler{
		conn:   conn
		params: ctx.params
		tables: ctx.tables
	}
	mut did_modify := false
	for i, set in clause.set {
		column := ctx.table.column(set.column_name)!

		// A generated column is set once the other columns are known (see
		// GeneratedColumns.apply).
		if column.generated != none {
			continue
		}

		c.null_type = column.typ
		c.default_value = column.default_value
		c.identity = identity_of(ctx.table, column)
		key := '${n}.${i}'
		if key !in ctx.compiled {
			ctx.compiled[key] = set.source.compile(mut c)!
		}
		set_value := ctx.compiled[key] or { return error('not compiled') }.eval(mut conn,
			row, ctx.params)!
		raw_value := assignable_value(mut conn, set_value, column.typ)!
		if column.not_null && raw_value.is_null {
			return sqlstate_23502(ctx.table, set.column_name)
		}

		// As for an UPDATE, a NULL that stays NULL is not a change.
		old_value := before.data.value(set.column_name)
		if old_value.is_null && raw_value.is_null {
			continue
		}
		if compare(conn, old_value, raw_value)! != .is_equal {
			did_modify = true
			after.data.set(set.column_name, cast(mut conn, 'for column ${set.column_name}',
				raw_value, column.typ)!)
		}
	}

	// vsql does not write a row that does not change, but it counts the row.
	if !did_modify {
		return RowChange{}, false
	}

	ctx.generated.apply(mut conn, mut after)!
	ctx.check.verify(mut conn, after)!

	return RowChange{
		old: before
		new: after
	}, true
}

// insert returns the new row of a <merge when not matched clause> for a row of
// the source that did not match a row of the target. Its values can refer only
// to the source.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 9 and 18
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, General Rules, 6.a.ii.7
fn (ctx MergeContext) insert(mut conn Connection, row Row, table_name Identifier, clause MergeWhenClause) !Row {
	insert := clause.insert_statement(table_name)
	mut inserted := new_row(insert.insert_row(mut conn, ctx.params, ctx.table, clause.insert_columns(ctx.table),
		clause.values, ctx.source_tables, row)!)
	ctx.generated.apply(mut conn, mut inserted)!
	ctx.check.verify(mut conn, inserted)!

	return inserted
}

// insert_statement is the INSERT of a <merge when not matched clause>, for its
// rules.
fn (clause MergeWhenClause) insert_statement(table_name Identifier) InsertStatement {
	return InsertStatement{
		table_name: table_name
		columns:    clause.columns
		overriding: clause.overriding
	}
}

// insert_columns are the columns of a <merge insert specification>, which are
// all of the columns of the table without an <insert column list>.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 18.a
fn (clause MergeWhenClause) insert_columns(table Table) []Identifier {
	if clause.columns.len > 0 {
		return clause.columns
	}

	return table.columns.map(it.name)
}

fn (stmt MergeStatement) explain(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	plan_id, _ := stmt.plan(params, mut conn)!
	mut plan := conn.plan(plan_id)
	conn.set_last_explain(plan)

	return plan.explain(elapsed_parse, conn.cost_weights()!)
}

// merge_statement is a <merge statement>. The source cannot be a <joined
// table>, so it is a table_primary.
//
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Syntax Rules, 11
// ISO/IEC 9075-2:2023, 14.12, <merge statement>, Conformance Rules, 4 and 5
fn (mut p Parser) merge_statement() !Stmt {
	p.expect(token_merge)!
	p.expect(token_into)!
	table_name := p.table_name()!
	correlation_name := p.target_correlation_name()!
	p.expect(token_using)!
	source := p.table_primary()!
	p.expect(token_on)!
	condition := p.search_condition()!
	mut clauses := []MergeWhenClause{}
	clauses << p.merge_when_clause()!
	for p.peek() == token_when {
		clauses << p.merge_when_clause()!
	}
	p.flag('F312')
	if clauses.filter(it.matched).len > 1 || clauses.filter(!it.matched).len > 1 {
		p.flag('F313')
	}

	return Stmt(MergeStatement{
		table_name:       table_name
		correlation_name: correlation_name
		source:           source
		condition:        condition
		clauses:          clauses
	})
}

// merge_when_clause is a <merge when matched clause> (WHEN MATCHED THEN UPDATE
// SET), or a <merge when not matched clause> (WHEN NOT MATCHED THEN INSERT).
fn (mut p Parser) merge_when_clause() !MergeWhenClause {
	p.expect(token_when)!
	if p.accept(token_matched) {
		p.expect(token_then)!
		p.expect(token_update)!
		p.expect(token_set)!
		return MergeWhenClause{
			matched: true
			set:     p.set_clause_list()!
		}
	}
	p.expect(token_not)!
	p.expect(token_matched)!
	p.expect(token_then)!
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
		columns:    columns
		overriding: overriding
		values:     values
	}
}
