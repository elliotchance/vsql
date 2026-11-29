module vsql

import time

// ISO/IEC 9075-2:2023, 14.11, <insert statement>
//
// This file contains INSERT.
//
// The concepts are in:
//
// ISO/IEC 9075-2:2023, 4.17.6, Table updatability
// ISO/IEC 9075-2:2023, 4.17.10, Operations involving tables

// InsertStatement is an <insert statement>:
//
// - overriding is the <override clause>: 'USER' (OVERRIDING USER VALUE),
//   'SYSTEM' (OVERRIDING SYSTEM VALUE), or empty without an <override clause>.
// - The rows are values (a <from constructor>) or query (a <from subquery>).
// - columns is empty when there is no <insert column list>.
// - from_default is DEFAULT VALUES (a <from default>), which has no columns or
//   rows.
struct InsertStatement {
	table_name   Identifier
	columns      []Identifier
	overriding   string
	values       []ContextuallyTypedRowValueConstructor
	query        ?QueryExpression
	from_default bool
	// returning is the select list of a RETURNING, see returning_query.
	returning ?SelectList
	// on_conflict is the ON CONFLICT (a vsql extension), if there is one.
	on_conflict ?OnConflict
}

fn (stmt InsertStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	if query := returning_query(stmt) {
		return query.execute(mut conn, params, elapsed_parse, true)
	}

	t := start_timer()

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	change := stmt.change(mut conn, params)!

	return new_result_msg('INSERT ${change.new.len}', elapsed_parse, t.elapsed())
}

// change inserts the rows, and returns them as new rows, with the values that
// it wrote to the base table. The write connection of the caller must be open.
fn (stmt InsertStatement) change(mut conn Connection, params map[string]Value) !DataChange {
	// A column can be in the list only one time.
	//
	// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 8
	mut insert_columns := map[string]bool{}
	for column in stmt.columns {
		if column.sub_entity_name in insert_columns {
			return sqlstate_42601('column ${column.sub_entity_name} is specified more than once')
		}
		insert_columns[column.sub_entity_name] = true
	}

	// An INSERT into a view inserts the rows into its base table. Each column
	// of the view is a column of the table, and the other columns of the table
	// get their default.
	//
	// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 3 and 7
	// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 8.b
	// ISO/IEC 9075-2:2023, 15.13, Effect of inserting a table into a viewed table
	target, is_view := conn.view_target(stmt.table_name, params)!
	if is_view {
		view_columns := if stmt.columns.len > 0 {
			stmt.columns.map(it.sub_entity_name)
		} else {
			target.view.columns
		}
		mut columns := []Identifier{}
		for column in view_columns {
			columns << Identifier{
				sub_entity_name: target.base_column(column)!
			}
		}

		change := InsertStatement{
			...stmt
			table_name: target.table
			columns:    columns
		}.change(mut conn, params)!

		// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 8.b.ii
		conn.check_view_option(target, change.new)!

		return change
	}

	mut table_name := conn.resolve_table_identifier(stmt.table_name, false)!
	mut catalog := conn.catalog_for(table_name)
	table := catalog.storage.table(table_name.storage_id())

	// Without an <insert column list>, the list is all of the columns, in the
	// order of the table.
	//
	// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 7
	columns := if stmt.columns.len > 0 { stmt.columns } else { table.columns.map(it.name) }
	stmt.check_override_clause(table, columns)!

	// Each element of the VALUES is a row, and each row of a query is a row.
	// vsql makes and checks all of the rows before it writes a row. Thus, an
	// error in one row does not leave the rows before it in the table. For the
	// same reason, a query that reads from the table does not see the new rows.
	// vsql sets a generated column from the other columns of its row.
	//
	// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 5, 6, 7 and 8.a
	// ISO/IEC 9075-2:2023, 15.11, Effect of inserting tables into base tables, General Rules, 6.a and 8
	check_constraints := new_check_constraints(mut conn, table)!
	generated_columns := new_generated_columns(mut conn, table)!
	// DEFAULT VALUES is the same as a VALUES of one row that has DEFAULT for
	// each column of the table.
	//
	// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 6
	row_values := if query := stmt.query {
		stmt.query_rows(mut conn, params, table, columns, query)!
	} else if stmt.from_default {
		[
			columns.map(ContextuallyTypedRowValueConstructorElement(ContextuallyTypedValueSpecification(DefaultSpecification{}))),
		]
	} else {
		stmt.values.map(row_elements(it))
	}
	mut rows := []Row{}
	for values in row_values {
		conn.begin_row()
		mut row := new_row(stmt.insert_row(mut conn, params, table, columns, values, map[string]&Table{},
			Row{})!)
		generated_columns.apply(mut conn, mut row)!
		check_constraints.verify(mut conn, row)!
		rows << row
	}

	if on_conflict := stmt.on_conflict {
		return on_conflict.change(mut conn, params, table_name, table, rows)
	}

	for mut row in rows {
		catalog.storage.write_row(mut row, table)!
	}
	catalog.storage.check_unique_indexes(table, rows)!
	catalog.storage.check_unique_constraints(table, rows)!
	catalog.storage.check_foreign_keys(mut conn, table, rows)!

	// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 9
	if rows.len == 0 {
		conn.add_warning(sqlstate_02000())
	}

	return DataChange{
		new: rows
	}
}

// row_elements returns each value of one row of the VALUES. A row with more than
// one value is in parentheses. If not, the row has one value.
fn row_elements(row_value ContextuallyTypedRowValueConstructor) []ContextuallyTypedRowValueConstructorElement {
	return match row_value {
		[]ContextuallyTypedRowValueConstructorElement {
			row_value
		}
		CommonValueExpression {
			[ContextuallyTypedRowValueConstructorElement(ValueExpression(row_value))]
		}
		BooleanValueExpression {
			[ContextuallyTypedRowValueConstructorElement(ValueExpression(row_value))]
		}
		ContextuallyTypedValueSpecification {
			[ContextuallyTypedRowValueConstructorElement(row_value)]
		}
	}
}

// row_value_constructors returns the rows of a VALUES that is the start of a
// query (see insert_statement). Only a <from constructor> can contain a NULL or
// DEFAULT alone, because they get their type from the column.
//
// ISO/IEC 9075-2:2023, 7.3, <table value constructor>, Format
fn row_value_constructors(rows []ContextuallyTypedRowValueConstructor) ![]RowValueConstructor {
	mut constructors := []RowValueConstructor{}
	for row in rows {
		match row {
			CommonValueExpression, BooleanValueExpression {
				constructors << RowValueConstructor(row)
			}
			ContextuallyTypedValueSpecification, []ContextuallyTypedRowValueConstructorElement {
				mut exprs := []ValueExpression{}
				for element in row_elements(row) {
					if element is ValueExpression {
						exprs << element
					} else {
						return sqlstate_42601('NULL and DEFAULT cannot be used in the VALUES of a query')
					}
				}
				constructors << RowValueConstructor(ExplicitRowValueConstructor{exprs})
			}
		}
	}

	return constructors
}

// query_rows returns the values for each new row from the result of a query.
// First, it checks the query against the columns. Thus, these errors occur
// also when the query has no rows. A query can give a value to a
// GENERATED ALWAYS identity column only with an <override clause>.
//
// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 13.b, 15 and 16
fn (stmt InsertStatement) query_rows(mut conn Connection, params map[string]Value, table Table, columns []Identifier, query QueryExpression) ![][]ContextuallyTypedRowValueConstructorElement {
	mut plan := conn.plan(create_query_expression_plan(query, params, mut conn, Correlation{})!)
	conn.set_last_explain(plan)
	query_columns := plan.columns()
	check_insert_degree(columns.len, query_columns.len)!

	for i, column in columns {
		table_column := table.column(column.sub_entity_name)!
		if identity := table_column.identity {
			if identity.always && stmt.overriding == '' {
				return sqlstate_428c9(column.sub_entity_name)
			}
		}

		// insert_value uses a user-defined cast.
		if conn.assignment_cast(query_columns[i].typ, table_column.typ) == none {
			check_assignable(query_columns[i].typ, table_column.typ)!
		}
	}

	mut rows := [][]ContextuallyTypedRowValueConstructorElement{}
	for row in plan.execute([]Row{})! {
		mut values := []ContextuallyTypedRowValueConstructorElement{}
		for column in query_columns {
			values << query_value(row.get_column(column)!)
		}
		rows << values
	}

	return rows
}

// query_value returns a value from the result of a query as a value of a row. A
// null value gets the type of the column, like a NULL in VALUES.
fn query_value(value Value) ContextuallyTypedRowValueConstructorElement {
	if value.is_null {
		return ContextuallyTypedValueSpecification(NullSpecification{})
	}

	return ValueExpression(CommonValueExpression(DatetimePrimary(ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(ValueSpecification(value))))))
}

// check_insert_degree returns an error if a row does not have one value for
// each column.
//
// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 15
fn check_insert_degree(columns int, values int) ! {
	if columns < values {
		return sqlstate_42601('INSERT has more values than columns')
	}

	if columns > values {
		return sqlstate_42601('INSERT has less values than columns')
	}
}

// insert_row returns the values for a new row from one row of the source. The
// values can refer to the columns of source, which has the tables (only a
// MERGE has tables, see MergeStatement).
fn (stmt InsertStatement) insert_row(mut conn Connection, params map[string]Value, table Table, columns []Identifier, values []ContextuallyTypedRowValueConstructorElement, tables map[string]&Table, source Row) !map[string]Value {
	// Each row must have a value for each column, so all of the rows have the
	// same degree.
	//
	// ISO/IEC 9075-2:2023, 7.3, <table value constructor>, Syntax Rules, 2
	check_insert_degree(columns.len, values.len)!

	mut row := map[string]Value{}
	for i, column in columns {
		table_column := table.column(column.sub_entity_name)!

		// The value of a generated column must be DEFAULT in VALUES. In a
		// query, it can be any value that vsql can assign to the column, but
		// vsql does not use the value. In the two cases, vsql sets the column
		// when it knows the other columns (see GeneratedColumns.apply).
		//
		// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 11.b.ii
		// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 7.c
		// ISO/IEC 9075-2:2023, 11.5, <default clause>, General Rules, 3.a
		if table_column.generated != none {
			if stmt.query == none && !is_default_specification(values[i]) {
				return sqlstate_428c9(column.sub_entity_name)
			}
			continue
		}

		// The value of a GENERATED ALWAYS identity column must be DEFAULT if
		// there is no <override clause>. OVERRIDING USER VALUE ignores the
		// value, so the column gets the next value (4.15.12).
		//
		// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 13.b
		// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 7.e
		// ISO/IEC 9075-2:2023, 15.11, Effect of inserting tables into base tables, General Rules, 3.a
		mut value := values[i]
		if identity := table_column.identity {
			if identity.always && stmt.overriding == '' && !is_default_specification(value) {
				return sqlstate_428c9(column.sub_entity_name)
			}
			if stmt.overriding == 'USER' {
				value = ContextuallyTypedValueSpecification(DefaultSpecification{})
			}
		}

		row[column.sub_entity_name] = insert_value(mut conn, params, table, table_column,
			value, tables, source)!
	}

	// A column that is not in the list gets its default.
	//
	// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 7.a
	for col in table.columns {
		if col.name.sub_entity_name !in row && col.generated == none {
			row[col.name.sub_entity_name] = insert_value(mut conn, params, table, col,
				ContextuallyTypedValueSpecification(DefaultSpecification{}), tables, source)!
		}
	}

	return row
}

// check_override_clause returns an error if the <override clause> is not
// permitted for the columns of the INSERT:
//
// - One of the columns must be the identity column.
// - For a GENERATED BY DEFAULT identity column, only OVERRIDING USER VALUE is
//   permitted.
//
// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 13.c and 13
fn (stmt InsertStatement) check_override_clause(table Table, columns []Identifier) ! {
	if stmt.overriding == '' {
		return
	}

	column := table.identity_column() or {
		return sqlstate_42601('OVERRIDING ${stmt.overriding} VALUE cannot be used without an identity column')
	}
	identity := column.identity or { &IdentityColumn{} }
	if !columns.any(it.sub_entity_name == column.name.sub_entity_name) {
		return sqlstate_42601('OVERRIDING ${stmt.overriding} VALUE cannot be used without an identity column')
	}

	if !identity.always && stmt.overriding == 'SYSTEM' {
		return sqlstate_42601('OVERRIDING SYSTEM VALUE cannot be used for identity column ${column.name.sub_entity_name}, which is GENERATED BY DEFAULT')
	}
}

// check_insert checks the target table, its columns and the types of the values
// of an INSERT. It compiles the values but does not evaluate them. Thus, it does
// not read rows or take a value of a sequence, and it does not find an error
// that depends on a value. vsql uses it for the body of a procedure (see
// SqlProcedure.check_body). usage gets the objects that the INSERT uses, unless
// it is nil (see ViewUsage).
fn (stmt InsertStatement) check_insert(mut conn Connection, usage &ViewUsage) ! {
	// A column can be in the list only one time.
	//
	// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 8
	mut insert_columns := map[string]bool{}
	for column in stmt.columns {
		if column.sub_entity_name in insert_columns {
			return sqlstate_42601('column ${column.sub_entity_name} is specified more than once')
		}
		insert_columns[column.sub_entity_name] = true
	}

	view_usage := conn.view_usage
	conn.view_usage = usage
	defer {
		conn.view_usage = view_usage
	}

	// The target is a table or an updatable view. The target and its columns
	// are dependencies of the body.
	target_name := conn.resolve_target_identifier(stmt.table_name)!
	if !isnil(usage) {
		usage.add_table(target_name)
	}
	target, is_view := conn.view_target(stmt.table_name, map[string]Value{})!
	mut table_name := target_name
	mut table := Table{}
	mut columns := []Identifier{}
	if is_view {
		view_columns := if stmt.columns.len > 0 {
			stmt.columns.map(it.sub_entity_name)
		} else {
			target.view.columns
		}
		for column in view_columns {
			base := target.base_column(column)!
			if !isnil(usage) {
				usage.add_column(target_name, column)
				usage.add_column(target.table, base)
			}
			columns << Identifier{
				sub_entity_name: base
			}
		}
		table_name = target.table
		table = conn.catalog_for(target.table).storage.table(target.table.storage_id())
	} else {
		table = conn.catalog_for(table_name).storage.table(table_name.storage_id())
		columns = if stmt.columns.len > 0 { stmt.columns } else { table.columns.map(it.name) }
	}
	for column in columns {
		table.column(column.sub_entity_name)!
		if !isnil(usage) {
			usage.add_column(table_name, column.sub_entity_name)
		}
	}
	stmt.check_override_clause(table, columns)!

	if query := stmt.query {
		plan := conn.plan(create_plan(query, map[string]Value{}, mut conn)!)
		query_columns := plan.columns()
		check_insert_degree(columns.len, query_columns.len)!
		for i, column in columns {
			table_column := table.column(column.sub_entity_name)!
			if identity := table_column.identity {
				if identity.always && stmt.overriding == '' {
					return sqlstate_428c9(column.sub_entity_name)
				}
			}
			conn.check_body_assignment(query_columns[i].typ, table_column.typ)!
		}
	} else if !stmt.from_default {
		for values in stmt.values {
			stmt.check_insert_values(mut conn, table, columns, row_elements(values))!
		}
	}
}

// check_insert_values checks one row of the VALUES (see check_insert).
fn (stmt InsertStatement) check_insert_values(mut conn Connection, table Table, columns []Identifier, values []ContextuallyTypedRowValueConstructorElement) ! {
	check_insert_degree(columns.len, values.len)!
	for i, column in columns {
		table_column := table.column(column.sub_entity_name)!
		if table_column.generated != none {
			if !is_default_specification(values[i]) {
				return sqlstate_428c9(column.sub_entity_name)
			}
			continue
		}
		mut value := values[i]
		if identity := table_column.identity {
			if identity.always && stmt.overriding == '' && !is_default_specification(value) {
				return sqlstate_428c9(column.sub_entity_name)
			}
			if stmt.overriding == 'USER' {
				value = ContextuallyTypedValueSpecification(DefaultSpecification{})
			}
		}
		compiled := compile_insert_value(mut conn, map[string]Value{}, table, table_column,
			value, map[string]&Table{})!
		conn.check_body_assignment(compiled.typ, table_column.typ)!
	}
}

// check_body_assignment checks an assignment in the body of a procedure. It
// returns an error if vsql cannot assign a value of type from to type to (see
// assignable_value). A user-defined cast that it uses is a dependency of the
// body.
fn (mut conn Connection) check_body_assignment(from Type, to Type) ! {
	if cast := conn.assignment_cast(from, to) {
		if !isnil(conn.view_usage) {
			conn.view_usage.add_cast(cast_name(cast))
		}
		return
	}
	check_assignable(from, to)!
}

// insert_value returns the value to keep in a column of the table. The element
// can be DEFAULT. The type of the value is the type of the column.
//
// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 14 and 16
// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 7.c
fn insert_value(mut conn Connection, params map[string]Value, table Table, column Column, element ContextuallyTypedRowValueConstructorElement, tables map[string]&Table, source Row) !Value {
	column_name := column.name.sub_entity_name
	compiled := compile_insert_value(mut conn, params, table, column, element, tables)!
	raw_value := assignable_value(mut conn, compiled.eval(mut conn, source, params)!, column.typ)!
	value := cast(mut conn, 'for column ${column_name}', raw_value, column.typ)!

	if value.is_null && column.not_null {
		return sqlstate_23502(table, column_name)
	}

	return value
}

// compile_insert_value compiles an element of the VALUES for a column of the
// table.
fn compile_insert_value(mut conn Connection, params map[string]Value, table Table, column Column, element ContextuallyTypedRowValueConstructorElement, tables map[string]&Table) !BoundExpr {
	mut c := Compiler{
		conn:          conn
		params:        params
		tables:        tables
		null_type:     column.typ
		default_value: column.default_value
		identity:      identity_of(table, column)
	}

	// There is no query for an aggregate function, so an aggregate function
	// is not permitted.
	//
	// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
	compiled := element.compile(mut c)!
	check_no_aggregate(compiled.contains_agg, 'VALUES')!

	return compiled
}

fn (stmt InsertStatement) explain(mut _ Connection, _ map[string]Value, _ time.Duration) !Result {
	return sqlstate_42601('Cannot EXPLAIN INSERT')
}

// insert_column_list is the <insert column list>, in parentheses.
fn (mut p Parser) insert_column_list() ![]Identifier {
	p.expect(token_operator_left_paren)!
	columns := p.column_name_list()!
	p.expect(token_operator_right_paren)!

	return columns
}

// override_clause is the USER or SYSTEM of an <override clause>.
fn (mut p Parser) override_clause() !string {
	p.expect(token_overriding)!
	user := p.accept(token_user)
	if !user {
		p.expect(token_system)!
	}
	p.expect(token_value)!
	p.flag('S043')

	return if user { 'USER' } else { 'SYSTEM' }
}

// insert_statement is an <insert statement>. Its source is one of these:
//
// - DEFAULT VALUES (F222).
// - The rows of a VALUES (which can have NULL and DEFAULT).
// - A query (a <from subquery>).
//
// If a set operator or a clause comes after a VALUES, the VALUES is the first
// query_primary of the query (F661).
fn (mut p Parser) insert_statement() !Stmt {
	stmt := p.insert_statement_without_on_conflict()!
	if p.peek() != token_operator_on_conflict {
		return stmt
	}
	insert := stmt as InsertStatement
	if insert.from_default {
		return unhandled()
	}
	p.flag(vsql_insert_on_conflict)

	return Stmt(InsertStatement{
		...insert
		on_conflict: p.on_conflict_clause()!
	})
}

// on_conflict_clause is the ON CONFLICT of an INSERT, which is a vsql extension
// (V129-02, see OnConflict). DO UPDATE must have a conflict target.
fn (mut p Parser) on_conflict_clause() !OnConflict {
	p.expect(token_operator_on_conflict)!
	mut on_conflict := OnConflict{}
	if p.accept(token_operator_left_paren) {
		on_conflict = OnConflict{
			columns: p.column_name_list()!
		}
		p.expect(token_operator_right_paren)!
	} else if p.accept(token_on) {
		p.expect(token_constraint)!
		on_conflict = OnConflict{
			constraint_name: new_table_identifier(p.identifier()!.identifier)!.entity_name
		}
	}
	p.expect(token_operator_do)!
	if p.accept(token_operator_nothing) {
		return on_conflict
	}
	if on_conflict.columns.len == 0 && on_conflict.constraint_name == '' {
		return unhandled()
	}
	p.expect(token_update)!
	p.expect(token_set)!
	set := p.set_clause_list()!
	if !p.accept(token_where) {
		return OnConflict{
			...on_conflict
			do_update: true
			set:       set
		}
	}

	return OnConflict{
		...on_conflict
		do_update: true
		set:       set
		condition: p.search_condition()!
	}
}

// insert_statement_without_on_conflict is an insert_statement, without its ON
// CONFLICT.
fn (mut p Parser) insert_statement_without_on_conflict() !Stmt {
	p.expect(token_insert)!
	p.expect(token_into)!
	table_name := p.table_name()!
	if p.accept(token_default) {
		p.expect(token_values)!
		// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Conformance Rules, 2
		p.flag('F222')
		return Stmt(InsertStatement{
			table_name:   table_name
			from_default: true
		})
	}

	// A "(" that starts a query is a <from subquery>.
	mut columns := []Identifier{}
	if p.peek() == token_operator_left_paren && p.peek_at(1) !in [token_select, token_values,
		token_table, token_with, token_operator_left_paren] {
		columns = p.insert_column_list()!
	}
	overriding := if p.peek() == token_overriding { p.override_clause()! } else { '' }

	if p.peek() == token_values {
		rows := p.contextually_typed_table_value_constructor()!
		if !p.at_query_expression_continuation() {
			return Stmt(InsertStatement{
				table_name: table_name
				columns:    columns
				overriding: overriding
				values:     rows
			})
		}
		p.flag('F661')
		body := p.query_expression_body(SimpleTable(row_value_constructors(rows)!))!
		query := p.query_expression_clauses(body)!
		p.flag_query_expression(query, .from_subquery)
		return Stmt(InsertStatement{
			table_name: table_name
			columns:    columns
			overriding: overriding
			query:      query
		})
	}

	query := p.insert_query_expression()!
	p.flag_query_expression(query, .from_subquery)

	return Stmt(InsertStatement{
		table_name: table_name
		columns:    columns
		overriding: overriding
		query:      query
	})
}

// insert_query_expression is the query of a <from subquery>. It cannot be a
// query in parentheses after a WITH.
fn (mut p Parser) insert_query_expression() !QueryExpression {
	if p.peek() != token_with {
		query, _ := p.query_expression_without_with()!
		return query
	}

	list := p.with_clause()!
	query, parenthesized := p.query_expression_without_with()!
	if parenthesized {
		return unhandled()
	}

	return p.with_query_expression(list, query)
}
