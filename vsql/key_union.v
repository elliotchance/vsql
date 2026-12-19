// key_union.v reads the rows of a table for an OR with a key for each side
// (Q202-03). The sides can use different keys.

module vsql

// A KeyUnionOperation reads the rows of a table for a part of the WHERE clause
// that is an OR, such as "b = 42 OR a = 77". Each side of the OR uses a key
// (the PRIMARY KEY or an index). An OR of = on the same column of a key
// is one range of that key (see key_or_condition), so it does not need this.
//
// It reads the rows of the key of each side, one side after the other. A row
// that a side before it already read is left out, so each row is there one
// time. The rows are not in the order of a key. The WHERE clause checks each
// row again, because the key of a side only finds the rows that the side can
// be true for.
struct KeyUnionOperation {
	table Table
	// keys are the key operations of the sides of the OR, in the order of the
	// SQL.
	keys []&KeyOperation
	// text is how EXPLAIN shows the OR.
	text string
mut:
	conn &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &KeyUnionOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &KeyUnionOperation) connection() &Connection {
	return o.conn
}

fn (o &KeyUnionOperation) str() string {
	return o.keys.map(it.str()).join(' UNION ')
}

fn (o &KeyUnionOperation) columns() Columns {
	return key_operation_columns(o.table, false)
}

// execute reads the rows of each key. A row has the same id when two keys read
// it (see Row.id), so the id finds the rows that were already read.
fn (mut o KeyUnionOperation) execute(_ []Row) ![]Row {
	mut rows := []Row{}
	mut read := map[string]bool{}
	for mut key in o.keys {
		for row in key.read(Row{})! {
			id := row.id.bytestr()
			if id !in read {
				read[id] = true
				rows << row
			}
		}
	}

	return rows
}

// key_union_operation is the KeyUnionOperation of the first factor that is an
// OR (in parentheses, or all of the WHERE clause), when each side of the OR
// has a key (see best_key_operation). A side can have AND, such as "a = 1 AND
// c > 5 OR b = 2", and it then uses the best key of its parts. It is none when
// a side has no key. It is also none when reading the keys is more work than
// reading all of the rows (see key_union_reads_more_than_scan).
//
// best_key_operation finds the key of a side. Thus, a side only uses a key
// that the optimizations let vsql use (see KeyChoice).
fn key_union_operation(factors []BooleanTest, base_table Table, table Table, from_names ?[]string, params map[string]Value, keys KeyChoice, mut conn Connection) ?&KeyUnionOperation {
	if !conn.optimization_enabled(optimization_key_union) {
		return none
	}

	// A local, because -autofree does not free a map literal that is an
	// argument.
	no_tables := map[string]&Table{}
	for factor in factors {
		sides := or_sides(factor) or { continue }
		mut operations := []&KeyOperation{}
		for side in sides {
			choice := best_key_operation(side, base_table, table, no_tables,
				from_names, params, keys, mut conn)
			operation := choice.operation or { break }
			operations << operation
		}
		if operations.len != sides.len || key_union_reads_more_than_scan(operations) {
			// No plan has the operations.
			for operation in operations {
				free_key_operation(operation)
			}
			continue
		}

		return &KeyUnionOperation{
			table: base_table
			keys:  operations
			text:  factor.pstr(params)
			conn:  conn
		}
	}

	return none
}

// or_sides are the sides of an OR, when the factor is an OR in parentheses.
// Each side is the parts of its AND (see and_factors), and the sides are in
// the order of the SQL. A side that is NOT, or IS TRUE (and the others), is
// one part.
fn or_sides(test BooleanTest) ?[][]BooleanTest {
	if _ := test.value {
		return none
	}
	if test.inverse {
		return none
	}
	primary := *test.expr
	if primary is BooleanPredicand {
		if primary is BooleanValueExpression {
			if primary.expr != none {
				return or_expression_sides(primary)
			}
		}
	}

	return none
}

// or_expression_sides are the sides of e, which is an OR (see or_sides).
fn or_expression_sides(e BooleanValueExpression) [][]BooleanTest {
	mut next := e
	// next.term is the last side of the OR, and next.expr has the other sides.
	mut sides := [][]BooleanTest{}
	for {
		sides.prepend(and_factors(BooleanValueExpression{
			term: next.term
		}))
		next = *(next.expr or { break })
	}

	return sides
}

// key_union_reads_more_than_scan is true when reading the rows of the keys is
// more work than scanning all of the rows of the table (see
// key_reads_more_than_scan). A row of an index is read two times. It is false
// when vsql does not know the rows of the table (it has no statistics).
fn key_union_reads_more_than_scan(operations []&KeyOperation) bool {
	mut work := f64(0)
	mut table_rows := i64(0)
	for operation in operations {
		mut e := Estimator{
			conn: operation.conn
		}
		// Locals, because -autofree does not free a call result that is an
		// argument.
		column_keys := operation.table.column_keys()
		result := e.key_estimate_with_table_rows(*operation, column_keys.names)
		table_rows = result.table_rows
		// The PRIMARY KEY is the row, so it reads each row one time.
		cost := if operation.index == none { scan_read_cost } else { key_read_cost }
		work += cost * (result.estimate.rows or { return false })
	}

	return work > scan_read_cost * f64(table_rows)
}

// free_key_operation frees a KeyOperation that no plan has.
fn free_key_operation(operation &KeyOperation) {
	owned := PlanOperation(operation)
	free_operation(&owned)
}
