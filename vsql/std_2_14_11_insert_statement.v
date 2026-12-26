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
}

fn (stmt InsertStatement) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	t := start_timer()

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

	conn.open_write_connection()!
	defer {
		conn.release_write_connection()
	}

	count := stmt.insert(mut conn, params)!

	return new_result_msg('INSERT ${count}', elapsed_parse, t.elapsed())
}

// insert inserts the rows and returns the number of rows. The write connection
// of the caller must be open.
fn (stmt InsertStatement) insert(mut conn Connection, params map[string]Value) !int {
	// The rows are a local, because -autofree does not free the result of
	// "call()!" when it reads a field of it. The count is also a local,
	// because -autofree does not free a local that the return reads.
	rows := stmt.insert_rows(mut conn, params)!
	count := rows.len
	return count
}

// insert_rows inserts the rows and returns them, with the values that it wrote
// to the base table.
fn (stmt InsertStatement) insert_rows(mut conn Connection, params map[string]Value) ![]Row {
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
		// An index, because -autofree does not free the copy of a for-in loop.
		for i in 0 .. view_columns.len {
			columns << Identifier{
				sub_entity_name: target.base_column(view_columns[i])!
			}
		}

		// A local, because -autofree does not free a struct literal that is a
		// receiver. It is a deep copy, and not a struct update, because the
		// caller frees stmt, and target and columns free their own values.
		// Each assignment frees the field that it replaces.
		mut base_insert := own_value(stmt)
		unsafe {
			base_insert.table_name = target.table.clone()
			base_insert.columns = columns.clone()
		}
		rows := base_insert.insert_rows(mut conn, params)!

		// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 8.b.ii
		conn.check_view_option(target, rows)!

		return rows
	}

	mut table_name := conn.resolve_table_identifier(stmt.table_name, false)!
	mut catalog := conn.catalog_for(table_name)
	table := catalog.storage.table_named(table_name)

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
		value_rows(stmt.values)
	}
	mut rows := []Row{}
	stmt.make_rows(mut conn, params, table, columns, row_values, generated_columns, check_constraints, mut
		rows)!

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

	return rows
}

// make_rows appends to rows the new row of each of row_values, with its
// generated columns, after it checks the constraints of the row.
fn (stmt InsertStatement) make_rows(mut conn Connection, params map[string]Value, table Table, columns []Identifier, row_values [][]ContextuallyTypedRowValueConstructorElement, generated_columns GeneratedColumns, check_constraints CheckConstraints, mut rows []Row) ! {
	// The capacity, so that the array never grows again (-autofree does not
	// free the buffer that it outgrows).
	rows.grow_cap(row_values.len)
	for values in row_values {
		conn.begin_row()
		// new_row copies the values. -autofree does not free an argument that
		// is the result of a call with "!", so they are a local.
		values_of_row := stmt.insert_row(mut conn, params, table, columns, values)!
		mut row := new_row(values_of_row)
		generated_columns.apply(mut conn, mut row)!
		check_constraints.verify(mut conn, row)!
		rows << row
	}
}

// value_rows is row_elements of each row of the VALUES. It is not a map of
// row_elements, because -autofree clones each result of row_elements in the
// map, and never frees the result.
fn value_rows(values []ContextuallyTypedRowValueConstructor) [][]ContextuallyTypedRowValueConstructorElement {
	mut rows := [][]ContextuallyTypedRowValueConstructorElement{cap: values.len}
	// A pointer to each row, because -autofree does not free a copy of it
	// (from "for x in") at the end of each iteration.
	for i in 0 .. values.len {
		row_value := unsafe { &values[i] }
		match row_value {
			// Copies, because -autofree frees the rows, and the statement owns
			// the values.
			[]ContextuallyTypedRowValueConstructorElement {
				rows << row_value.clone()
			}
			CommonValueExpression {
				rows << [
					ContextuallyTypedRowValueConstructorElement(ValueExpression(own_value(row_value))),
				]
			}
			BooleanValueExpression {
				rows << [
					ContextuallyTypedRowValueConstructorElement(ValueExpression(own_value(row_value))),
				]
			}
			ContextuallyTypedValueSpecification {
				rows << [ContextuallyTypedRowValueConstructorElement(own_value(row_value))]
			}
		}
	}

	return rows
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
	// The check is first, because -autofree does not free the lists below
	// when the function returns an error.
	for row in rows {
		if !is_value_row(row) {
			return sqlstate_42601('NULL and DEFAULT cannot be used in the VALUES of a query')
		}
	}

	// The lists have room for all the items, because -autofree does not free
	// the buffer that a list outgrows.
	mut constructors := []RowValueConstructor{cap: rows.len}
	for i in 0 .. rows.len {
		constructor := row_value_constructor(rows[i])
		constructors << constructor
	}

	return constructors
}

// row_value_constructor is row as a <row value constructor>. The row does not
// have NULL or DEFAULT (see is_value_row). It is a function, because -autofree
// does not free the copy of the row that a loop makes.
fn row_value_constructor(row ContextuallyTypedRowValueConstructor) RowValueConstructor {
	mut exprs := []ValueExpression{}
	match row {
		CommonValueExpression, BooleanValueExpression {
			return RowValueConstructor(row)
		}
		[]ContextuallyTypedRowValueConstructorElement {
			exprs = []ValueExpression{cap: row.len}
			for element in row {
				if element is ValueExpression {
					exprs << element
				}
			}
		}
		ContextuallyTypedValueSpecification {}
	}

	return RowValueConstructor(ExplicitRowValueConstructor{exprs})
}

// is_value_row is true if each element of row is a value expression, and
// not a NULL or DEFAULT alone (see row_value_constructors).
fn is_value_row(row ContextuallyTypedRowValueConstructor) bool {
	// Not row_elements, because -autofree does not free its result here.
	if row is []ContextuallyTypedRowValueConstructorElement {
		// An index, because -autofree copies each value of a for-in loop, and
		// does not free the copy.
		for i in 0 .. row.len {
			if row[i] !is ValueExpression {
				return false
			}
		}
		return true
	}
	return row !is ContextuallyTypedValueSpecification
}

// query_rows returns the values for each new row from the result of a query.
// First, it checks the query against the columns. Thus, these errors occur
// also when the query has no rows. A query can give a value to a
// GENERATED ALWAYS identity column only with an <override clause>.
//
// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 13.b, 15 and 16
// It is manualfree because the connection keeps the plan (see set_last_explain).
@[manualfree]
fn (stmt InsertStatement) query_rows(mut conn Connection, params map[string]Value, table Table, columns []Identifier, query QueryExpression) ![][]ContextuallyTypedRowValueConstructorElement {
	mut plan := create_plan(query, params, mut conn)!
	conn.set_last_explain(plan)
	// A separate function, because V moves the plan to the heap (and never
	// frees it) when the rows of the plan are in the same function.
	return stmt.plan_rows(mut plan, table, columns)
}

// plan_rows is the rest of query_rows. It is manualfree, so it frees the
// columns and rows of the query.
@[manualfree]
fn (stmt InsertStatement) plan_rows(mut plan Plan, table Table, columns []Identifier) ![][]ContextuallyTypedRowValueConstructorElement {
	// The function is manualfree, so it frees the columns and rows of the
	// query. It reads the columns of the table by reference, and not as
	// copies.
	query_columns := plan.columns()
	defer {
		$if autofree {
			drop_columns(&query_columns)
		}
	}
	check_insert_degree(columns.len, query_columns.len)!

	// The field, not a local, because a local is a copy that the manualfree
	// function would have to free.
	for i in 0 .. columns.len {
		table_column := table.column_ref(columns[i].sub_entity_name)!
		if identity := table_column.identity {
			if identity.always && stmt.overriding == '' {
				return sqlstate_428c9(columns[i].sub_entity_name)
			}
		}

		check_assignable(query_columns[i].typ, table_column.typ)!
	}

	// Indexes, because -autofree copies each row and column of a for loop and
	// does not free the copies.
	query_rows := plan.execute([]Row{})!
	defer {
		$if autofree {
			drop_rows(&query_rows)
		}
	}
	// The capacities, so that the arrays never grow (-autofree does not free
	// the buffer that an array outgrows).
	mut rows := [][]ContextuallyTypedRowValueConstructorElement{cap: query_rows.len}
	for r in 0 .. query_rows.len {
		mut values := []ContextuallyTypedRowValueConstructorElement{cap: query_columns.len}
		for i in 0 .. query_columns.len {
			values << query_value(query_rows[r].get_column(query_columns[i])!)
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

// insert_row returns the values for a new row from one row of the source.
fn (stmt InsertStatement) insert_row(mut conn Connection, params map[string]Value, table Table, columns []Identifier, values []ContextuallyTypedRowValueConstructorElement) !map[string]Value {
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
		//
		// The DEFAULT is not assigned to the value, because -autofree does not
		// free the value that an assignment replaces.
		value := values[i]
		if identity := table_column.identity {
			if identity.always && stmt.overriding == '' && !is_default_specification(value) {
				return sqlstate_428c9(column.sub_entity_name)
			}
			if stmt.overriding == 'USER' {
				row[column.sub_entity_name] = insert_value(mut conn, params, table, table_column,
					ContextuallyTypedValueSpecification(DefaultSpecification{}))!
				continue
			}
		}

		row[column.sub_entity_name] = insert_value(mut conn, params, table, table_column,
			value)!
	}

	// A column that is not in the list gets its default.
	//
	// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 7.a
	for col in table.columns {
		if col.name.sub_entity_name !in row && col.generated == none {
			row[col.name.sub_entity_name] = insert_value(mut conn, params, table, col,
				ContextuallyTypedValueSpecification(DefaultSpecification{}))!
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
	identity := column.identity or { IdentityColumn{} }
	if !columns.any(it.sub_entity_name == column.name.sub_entity_name) {
		return sqlstate_42601('OVERRIDING ${stmt.overriding} VALUE cannot be used without an identity column')
	}

	if !identity.always && stmt.overriding == 'SYSTEM' {
		return sqlstate_42601('OVERRIDING SYSTEM VALUE cannot be used for identity column ${column.name.sub_entity_name}, which is GENERATED BY DEFAULT')
	}
}

// insert_value returns the value to keep in a column of the table. The element
// can be DEFAULT. The type of the value is the type of the column.
//
// ISO/IEC 9075-2:2023, 14.11, <insert statement>, Syntax Rules, 14 and 16
// ISO/IEC 9075-2:2023, 14.11, <insert statement>, General Rules, 7.c
fn insert_value(mut conn Connection, params map[string]Value, table Table, column Column, element ContextuallyTypedRowValueConstructorElement) !Value {
	column_name := column.name.sub_entity_name
	mut c := Compiler{
		conn:          conn
		params:        params
		null_type:     column.typ
		default_value: column.default_value
		identity:      identity_of(table, column)
	}

	// There is no query for an aggregate function, so an aggregate function
	// is not permitted.
	//
	// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
	compiled := element.compile(mut c)!
	defer {
		free_default_identity(&compiled)
	}
	check_no_aggregate(compiled.contains_agg, 'VALUES')!

	raw_value := compiled.eval(mut conn, Row{}, params)!

	check_store_assignment(raw_value, column.typ)!
	value := cast(mut conn, raw_value, column.typ)!

	if value.is_null && column.not_null {
		return sqlstate_23502(table, column_name)
	}

	return value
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
