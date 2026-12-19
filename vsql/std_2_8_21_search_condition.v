module vsql

// ISO/IEC 9075-2:2023, 8.21, <search condition>
//
// This file contains the search conditions, which are TRUE, FALSE or UNKNOWN.

// A WhereOperation evaluates a condition for each row, and keeps only the rows
// for which the condition is TRUE.
//
// ISO/IEC 9075-2:2023, 7.12, <where clause>, General Rules, 2
struct WhereOperation {
	condition BooleanValueExpression
	params    map[string]Value
	columns   Columns
	tables    map[string]&Table
mut:
	conn &Connection
	// compiled is the compiled condition. vsql compiles it when it makes the
	// plan for a WHERE (see add_where_plan), or for the first row (such as for
	// a HAVING). A kept plan uses the condition of the first row again only if
	// it does not depend on this run (see compiled_can_be_kept).
	compiled []BoundExpr
	// folds are the values of the constant expressions of compiled, for
	// EXPLAIN (see keep_fold).
	folds map[string]Value
	// stats are counted when the step runs, see StepStats.
	stats StepStats
	// pushed are the parts of condition (as SQL) that the view or derived
	// table that the rows come from already applied (see
	// Plan.pushed_factors). The estimate of the rows does not count them
	// again.
	pushed []string
}

fn (o &WhereOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &WhereOperation) connection() &Connection {
	return o.conn
}

fn new_where_operation(condition BooleanValueExpression, params map[string]Value, conn &Connection, columns Columns, tables map[string]&Table, compiled []BoundExpr, folds map[string]Value) &WhereOperation {
	return &WhereOperation{condition, params, columns, tables, conn, compiled, folds, StepStats{}, []}
}

fn (o &WhereOperation) str() string {
	return 'WHERE ${o.condition.pstr(o.params)}'
}

fn (o &WhereOperation) columns() Columns {
	// WHERE does not change the columns so pass through from the last
	// operation.
	return o.columns
}

fn (mut o WhereOperation) execute(rows []Row) ![]Row {
	mut new_rows := []Row{cap: rows.len}
	mut keep := true
	if o.compiled.len == 0 && rows.len > 0 {
		warnings := o.conn.warning_count
		mut c := Compiler{
			conn:   o.conn
			params: o.params
			tables: o.tables
		}
		o.compiled << o.condition.compile(mut c)!
		keep = c.compiled_can_be_kept(warnings)
	}
	defer {
		if !keep {
			// -autofree does not free the old value of a field that is
			// assigned through a reference.
			unsafe { drop_bound_exprs(&o.compiled) }
			o.compiled = []BoundExpr{}
		}
	}

	for row in rows {
		mut ok := eval_as_bool(mut o.conn, row, o.condition, o.params, o.tables, mut o.compiled)!
		if ok {
			new_rows << row
		}
	}

	return new_rows
}

// eval_as_bool compiles e on the first row (compiled is empty) and keeps it in
// compiled for the rows after it.
fn eval_as_bool(mut conn Connection, data Row, e BooleanValueExpression, params map[string]Value, tables map[string]&Table, mut compiled []BoundExpr) !bool {
	conn.check_canceled()!
	if compiled.len == 0 {
		mut c := Compiler{
			conn:   conn
			params: params
			tables: tables
		}
		compiled << e.compile(mut c)!
	}
	// ISO/IEC 9075-2:2023, 8.21, <search condition>, General Rules, 1
	conn.add_evaluations(1)
	v := compiled[0].eval(mut conn, data, params)!

	if v.typ.typ == .is_boolean {
		return v.is_true()
	}

	return sqlstate_42804('in expression', 'BOOLEAN', v.typ.str())
}

// search_condition is a <search condition>, which is a
// boolean_value_expression.
fn (mut p Parser) search_condition() !BooleanValueExpression {
	return p.boolean_value_expression()!
}
