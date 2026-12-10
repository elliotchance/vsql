module vsql

import arrays

// ISO/IEC 9075-2:2023, 6.10, <window function>
//
// This file contains the window functions, which calculate a value for each row
// from the rows of its window. ROW_NUMBER is the only one.
//
// The concepts are in:
//
// ISO/IEC 9075-2:2023, 4.17.15, Windowed tables
// ISO/IEC 9075-2:2023, 4.18.3, Window functions

// A WindowFunction is a <window function>. Its <window function type> is
// always ROW_NUMBER, and its window is always an <in-line window
// specification>. There is no WINDOW clause, so a window cannot have a name.
struct WindowFunction {
	window WindowSpecification
}

// A WindowSpecification is a <window specification>, which has a
// <window partition clause> and a <window order clause>. Each one can be
// empty. A <window partition clause> has only column references. There is no
// <existing window name> or <window frame clause>. ROW_NUMBER cannot have a
// <window frame clause>.
//
// ISO/IEC 9075-2:2023, 7.15, <window clause>
// ISO/IEC 9075-2:2023, 9.23, Evaluation and transformation of <window function>, Syntax Rules, 5.b
struct WindowSpecification {
	partition []Identifier
	order     []SortSpecification
}

fn (e WindowFunction) pstr(params map[string]Value) string {
	return 'ROW_NUMBER() OVER (${e.window.pstr(params)})'
}

fn (e WindowSpecification) pstr(params map[string]Value) string {
	mut parts := []string{}
	if e.partition.len > 0 {
		parts << 'PARTITION BY ${e.partition.map(it.pstr(params)).join(', ')}'
	}
	if e.order.len > 0 {
		parts << 'ORDER BY ${e.order.map(it.pstr(params)).join(', ')}'
	}

	return parts.join(' ')
}

// window_function is a <window function>. It is flagged with T611.
//
// ISO/IEC 9075-2:2023, 6.10, <window function>, Conformance Rules, 2
fn (mut p Parser) window_function() !WindowFunction {
	p.expect(token_row_number)!
	p.expect(token_operator_left_paren)!
	p.expect(token_operator_right_paren)!
	p.expect(token_over)!
	p.flag('T611')

	return WindowFunction{p.window_specification()!}
}

// window_specification is a <window specification> (see WindowSpecification).
fn (mut p Parser) window_specification() !WindowSpecification {
	p.expect(token_operator_left_paren)!
	mut partition := []Identifier{}
	if p.accept(token_partition) {
		p.expect(token_by)!
		partition << p.column_reference()!
		for p.accept(token_operator_comma) {
			partition << p.column_reference()!
		}
	}
	// The sort keys of a window are not flagged as the sort keys of a query
	// (see flag_sort_key). They can be any value expression, including an
	// aggregate function.
	mut order := []SortSpecification{}
	if p.accept(token_order) {
		p.expect(token_by)!
		order << p.sort_specification(false)!
		for p.accept(token_operator_comma) {
			order << p.sort_specification(false)!
		}
	}
	p.expect(token_operator_right_paren)!

	return WindowSpecification{partition, order}
}

// A QueryWindow is a window function that WindowOperation calculates for each
// row. key is the name of its result in the row (see window_key).
struct QueryWindow {
	func WindowFunction
	key  string
}

// window_place is the name of the clause (such as "WHERE") in the error, when
// the clause cannot contain a window function. It is '' when it can. A window
// function can only be in the select list or the ORDER BY of a query. A
// subquery in another clause can have one, because it has its own Compiler.
//
// ISO/IEC 9075-2:2023, 6.10, <window function>, Syntax Rules, 2
// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 7
// ISO/IEC 9075-2:2023, 7.12, <where clause>, Syntax Rules, 2
// ISO/IEC 9075-2:2023, 7.14, <having clause>, Syntax Rules, 5
fn (c Compiler) window_place() string {
	if c.statement != '' {
		return c.statement
	}

	return match c.clause {
		.unrestricted, .distinct_select_list, .order_by, .nullif, .coalesce,
		.case_expression {
			''
		}
		else {
			c.clause.next_value_place()
		}
	}
}

// compile checks the window function. WindowOperation calculates its value for
// each row, and keeps it in the row with the name of the function (see
// window_key). The expression then reads it from the row, like the result of
// an aggregate function (see aggregate_result).
fn (e WindowFunction) compile(mut c Compiler) !BoundExpr {
	place := c.window_place()
	if place != '' {
		return sqlstate_42601('a window function cannot be used in ${place}')
	}

	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 7.a and 9.a
	if c.in_aggregate {
		return sqlstate_42601('a window function cannot be used in an aggregate function')
	}

	// A window function in a window function is T619, which vsql does not
	// have.
	//
	// ISO/IEC 9075-2:2023, 7.15, <window clause>, Syntax Rules, 7
	if c.in_window {
		return sqlstate_42601('a window function cannot be used in a window function')
	}

	// ROW_NUMBER gives each peer (a row that is equal to another row for the
	// window ordering) a different number.
	//
	// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.c
	c.check_deterministic('ROW_NUMBER')!

	// A name in the window is a column of the table of the query, never a
	// column of the result (as in ORDER BY).
	//
	// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 6
	result_columns := c.result_columns
	only_result_columns := c.only_result_columns
	outer_references := c.outer_references
	c.result_columns = map[string][]ValueExpression{}
	c.only_result_columns = false
	c.in_window = true
	partition, order := e.window.compile(mut c) or {
		c.result_columns = result_columns
		c.only_result_columns = only_result_columns
		c.in_window = false
		return err
	}
	c.result_columns = result_columns
	c.only_result_columns = only_result_columns
	c.in_window = false

	// ISO/IEC 9075-2:2023, 9.23, Evaluation and transformation of <window function>, Syntax Rules, 3
	if c.outer_references > outer_references {
		return sqlstate_42601('an outer reference cannot be used in a window function')
	}

	key := window_key(e, partition, order, c.params)
	c.windows << QueryWindow{e, key}

	// The result is the same as COUNT(*), which is an INTEGER.
	//
	// ISO/IEC 9075-2:2023, 9.23, Evaluation and transformation of <window function>, Syntax Rules, 5.f
	compiled := Identifier{
		custom_id:  key
		custom_typ: new_type('INTEGER', 0, 0)
	}.compile(mut c)!

	return compiled.with_agg(partition.any(it.contains_agg) || order.any(it.contains_agg))
}

// compile compiles the columns of the <window partition clause> and the sort
// keys of the <window order clause>. A query can only read the rows of the
// window as the columns of its table.
//
// ISO/IEC 9075-2:2023, 7.15, <window clause>, Syntax Rules, 4
fn (e WindowSpecification) compile(mut c Compiler) !([]BoundExpr, []BoundExpr) {
	mut partition := []BoundExpr{cap: e.partition.len}
	for column in e.partition {
		compiled := column.compile(mut c)!
		check_grouping_operand(mut c.conn, compiled.typ, 'column ${requote_identifier(column.sub_entity_name)} in PARTITION BY')!
		partition << compiled
	}
	mut order := []BoundExpr{cap: e.order.len}
	for spec in e.order {
		compiled := spec.expr.compile(mut c)!
		check_ordering_operand(mut c.conn, compiled.typ, '${spec.expr.pstr(c.params)} in the ORDER BY of a window')!
		order << compiled
	}

	return partition, order
}

// window_key is the name of the result of a window function in its row. Two
// window functions have the same key when they have the same window (see
// aggregate_key). Then vsql calculates them one time. If vsql cannot compare a
// part (see BoundExpr.key), the key is the text of the function.
fn window_key(e WindowFunction, partition []BoundExpr, order []BoundExpr, params map[string]Value) string {
	mut parts := []string{}
	for i, part in arrays.concat(partition, ...order) {
		key := part.key() or { return 'WINDOW ${e.pstr(params)}' }
		if i < partition.len {
			parts << key
		} else {
			spec := e.window.order[i - partition.len]
			parts << '${key} ${spec.is_asc} ${spec.nulls_first}'
		}
	}

	return 'WINDOW ROW_NUMBER(${parts[..partition.len].join(', ')}; ${parts[partition.len..].join(', ')})'
}

// A WindowOperation calculates the window functions of a query (see
// QueryWindow) for each row, after the WHERE, GROUP BY and HAVING. The rows
// stay in the same order.
//
// ISO/IEC 9075-2:2023, 7.15, <window clause>, General Rules, 1.b
struct WindowOperation {
	params map[string]Value
	tables map[string]&Table
mut:
	columns Columns
	windows []QueryWindow
	conn    &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &WindowOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &WindowOperation) connection() &Connection {
	return o.conn
}

fn (o &WindowOperation) str() string {
	return 'WINDOW ${o.windows.map(it.func.pstr(o.params)).join(', ')}'
}

fn (o &WindowOperation) columns() Columns {
	return o.columns
}

// add_window_plan adds a WindowOperation for the window functions that the
// compiler c found. It adds only the ones that are not already in a
// WindowOperation of the plan.
fn add_window_plan(mut plan Plan, c Compiler, params map[string]Value, tables map[string]&Table) {
	mut known := map[string]bool{}
	for operation in plan.operations {
		if operation is WindowOperation {
			for window in operation.windows {
				known[window.key] = true
			}
		}
	}

	mut windows := []QueryWindow{}
	for window in c.windows {
		if window.key !in known {
			known[window.key] = true
			windows << window
		}
	}
	if windows.len == 0 {
		return
	}

	mut columns := plan.columns().clone()
	for window in windows {
		columns << Column{
			name: Identifier{
				custom_id:  window.key
				custom_typ: new_type('INTEGER', 0, 0)
			}
			typ:  new_type('INTEGER', 0, 0)
		}
	}
	plan.operations << &WindowOperation{
		params:  params
		tables:  tables
		columns: columns
		windows: windows
		conn:    c.conn
	}
}

// execute numbers the rows of each window partition in the window ordering,
// from 1. The rows of a partition are the rows that are not distinct in each
// partitioning column, or all of the rows without a PARTITION BY. Without an
// ORDER BY, the rows are in the order that vsql has them. Peers are also in
// that order (see sort_positions).
//
// ISO/IEC 9075-2:2023, 7.15, <window clause>, General Rules, 3 and 4
// ISO/IEC 9075-2:2023, 9.23, Evaluation and transformation of <window function>, Syntax Rules, 5.f
fn (mut o WindowOperation) execute(rows []Row) ![]Row {
	// The rows can be the rows of another step (such as a WITH query that is
	// read more than once), so vsql changes only copies.
	mut result := []Row{cap: rows.len}
	for row in rows {
		result << Row{
			...row
			data: row.data.clone()
		}
	}

	for window in o.windows {
		mut c := Compiler{
			conn:   o.conn
			params: o.params
			tables: o.tables
		}
		partition, order := window.func.window.compile(mut c)!

		mut partitions := [][]int{}
		mut found := RowSet{}
		mut keys := [][]Value{cap: rows.len}
		o.conn.add_evaluations(rows.len * (partition.len + order.len))
		for i, row in rows {
			mut values := []Value{cap: partition.len}
			for e in partition {
				values << e.eval(mut o.conn, row, o.params)!
			}
			mut p := found.find(o.conn, values)!
			if p < 0 {
				p = partitions.len
				partitions << []int{}
				found.add(values)
			}
			partitions[p] << i

			mut key := []Value{cap: order.len}
			for e in order {
				key << e.eval(mut o.conn, row, o.params)!
			}
			keys << key
		}

		for positions in partitions {
			sorted := sort_positions(o.conn, positions.map(keys[it]), window.func.window.order)!
			for number, i in sorted {
				result[positions[i]].data.set(window.key, new_integer_value(number + 1))
			}
		}
	}

	return result
}
