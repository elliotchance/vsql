// estimate.v estimates the number of rows of each step of a plan, for the
// ESTIMATED_ROWS column of EXPLAIN() and VSQL.LAST_EXPLAIN. The estimates come
// from the statistics that VACUUM ANALYZE collects (see TableStatistics).

module vsql

import math

// These are the selectivities (the part of the rows that a condition keeps)
// when there are no statistics for a column, or the value is not known before
// the rows are read. They are the same as the defaults of PostgreSQL.
const default_equal_selectivity = 0.005
const default_range_selectivity = 1.0 / 3.0
const default_selectivity = 1.0 / 3.0

// StepEstimate is the estimate of the rows of a step. columns are the
// statistics of the columns that it gives (in the order of its columns), when
// they come from a table with statistics. They follow the columns through the
// steps, such as to a derived table or a correlation name.
//
// A step that reads a range of a key has conditions for some columns. These
// are range_columns (by their id). The FILTER after it does not count the same
// conditions again. For the same reason, applied are the conditions (as SQL)
// that the step or a step before it already applied. conditions are the same,
// for each "column op number". They follow the columns to their new names,
// such as when the FILTER of a derived table is also before its SUBPLAN.
struct StepEstimate {
mut:
	rows ?f64
	// guessed is true when the estimator used a default for the rows of the
	// step, or of a step before it (see Estimator.guess).
	guessed bool
	// uses_statistics is true when the rows come from the statistics of a
	// table, for the step or a step before it. Without them, only the rows of
	// some steps are known, such as VALUES.
	uses_statistics bool
	columns         []ColumnEstimate
	range_columns   []string
	applied         []string
	conditions      []AppliedCondition
}

// column_index is the position of the column name in s, or -1.
fn (s StepEstimate) column_index(name string) int {
	for i in 0 .. s.columns.len {
		if s.columns[i].name == name {
			return i
		}
	}
	return -1
}

// An AppliedCondition is "column op value" that a step already applied to its
// rows. column is the name of a column of the step.
struct AppliedCondition {
	column string
	op     ComparisonOperator
	value  f64
}

// A ColumnEstimate is the statistics of a column of a step, if it has them,
// and the rows of its table.
struct ColumnEstimate {
	name  string
	known bool
	stats ColumnStatistics
	rows  i64
}

// An Estimator estimates the rows of a step. steps are the steps before it,
// with their estimates.
//
// seen are the conditions that the FILTER of the step applies to each row.
// nested is more than 0 inside an OR or a NOT, where a condition does not
// apply to each row.
struct Estimator {
mut:
	conn   &Connection
	steps  []PlanStep
	seen   []AppliedCondition
	nested int
	// guessed is true after the estimator used a default, rather than the
	// statistics (see guess). uses_statistics is true after it found the
	// statistics of a table.
	guessed         bool
	uses_statistics bool
}

// guess is a default that the estimator uses without the statistics that it
// needs. An example is a condition that it cannot estimate. The estimate of the step is then a guess (see StepEstimate.guessed).
fn (mut e Estimator) guess(n f64) f64 {
	e.guessed = true
	return n
}

// estimate_step estimates the rows that a step gives each time that it runs.
// steps are the steps before it, with their estimates. The rows are none when
// vsql does not know, such as for a table without statistics.
fn estimate_step(operation PlanOperation, step PlanStep, steps []PlanStep) StepEstimate {
	mut e := Estimator{
		conn:  operation.connection()
		steps: steps
	}
	estimate := e.step_estimate(operation, step)
	// A step that uses the rows of a guess is also a guess.
	input_1 := e.input(step.input_1)
	input_2 := e.input(step.input_2)
	return StepEstimate{
		...estimate
		guessed:         e.guessed || input_1.guessed || input_2.guessed
		uses_statistics: e.uses_statistics || input_1.uses_statistics
			|| input_2.uses_statistics
	}
}

// step_estimate is estimate_step, before it knows if the estimate is a guess.
fn (mut e Estimator) step_estimate(operation PlanOperation, step PlanStep) StepEstimate {
	input := e.input(step.input_1)
	input_2 := e.input(step.input_2)
	// A loop, because -autofree does not free the result of map, or a call
	// result that is a receiver.
	operation_columns := operation.columns()
	mut names := []string{cap: operation_columns.len}
	for i in 0 .. operation_columns.len {
		names << operation_columns[i].name.id()
	}

	match step.operator {
		'SCAN' {
			if operation is TableOperation {
				s := e.table_statistics(operation.table) or { return StepEstimate{} }
				return StepEstimate{
					rows:    f64(s.rows)
					columns: table_column_estimates(s, operation.table, names)
				}
			}
		}
		'PK_RANGE', 'INDEX_RANGE' {
			if operation is KeyOperation {
				estimate := e.key_estimate(operation, names)
				// For MIN and MAX, vsql reads at most two rows (see
				// use_min_max_key).
				if operation.ends {
					if rows := estimate.rows {
						return StepEstimate{
							...estimate
							rows: if rows < 2 { rows } else { 2 }
						}
					}
				}
				return estimate
			}
		}
		'KEY_UNION' {
			// The rows of each key, but never more than the table.
			if operation is KeyUnionOperation {
				mut rows := f64(0)
				mut table_rows := i64(0)
				mut columns := []ColumnEstimate{}
				for key in operation.keys {
					result := e.key_estimate_with_table_rows(*key, names)
					rows += result.estimate.rows or { return StepEstimate{} }
					table_rows = result.table_rows
					columns = result.estimate.columns.clone()
				}
				return StepEstimate{
					rows:    if rows < f64(table_rows) { rows } else { f64(table_rows) }
					columns: columns
				}
			}
		}
		'SUBPLAN' {
			// The columns are the columns of the subplan, with new names.
			mut columns := []ColumnEstimate{}
			mut range_columns := []string{}
			mut new_names := map[string]string{}
			for i in 0 .. int_min(input.columns.len, names.len) {
				// Copies, because each list frees its own names, and the
				// caller frees names. The column is a reference, so that the
				// loop does not copy it.
				old := &input.columns[i]
				mut column := *old
				unsafe {
					column.name = names[i].clone()
				}
				columns << column
				if old.name in input.range_columns {
					range_columns << names[i].clone()
				}
				new_names[old.name] = names[i].clone()
			}
			return StepEstimate{
				rows:          input.rows
				columns:       columns
				range_columns: range_columns
				applied:       input.applied
				conditions:    renamed_conditions(input.conditions, new_names)
			}
		}
		'FILTER' {
			if operation is WhereOperation {
				rows := input.rows or { return StepEstimate{} }
				mut applied := input.applied.clone()
				// A local, because -autofree does not free a call result on the
				// right of <<.
				factors := factor_texts(operation.condition, operation.params)
				applied << factors
				// The parts that the view or derived table already applied
				// are not counted again.
				mut before := input.applied.clone()
				before << operation.pushed
				selectivity := e.selectivity(operation.condition, operation.tables, operation.params,
					StepEstimate{
						...input
						applied: before
					})
				mut conditions := input.conditions.clone()
				conditions << e.seen
				return StepEstimate{
					rows:          rows * selectivity
					columns:       input.columns
					range_columns: input.range_columns
					applied:       applied
					conditions:    conditions
				}
			}
		}
		'PROJECT' {
			// A column of the input that is not changed keeps its statistics,
			// also with a new name (such as "n AS m").
			mut columns := []ColumnEstimate{}
			mut new_names := map[string]string{}
			// Indexes and copies, because -autofree frees the copy of a for-in
			// item, a local, and the value that an assignment replaces. names
			// and input own their strings.
			for i in 0 .. names.len {
				mut source := names[i].clone()
				if operation is ExprOperation && i < operation.exprs.len {
					if reference := operation.exprs[i].column_reference() {
						id := e.column_id(reference, operation.tables)
						if id != '' {
							source = id.clone()
						}
						// -autofree does not free a call result that has a
						// field as an argument here
						// (https://github.com/vlang/v/issues/35803).
						$if autofree {
							unsafe { id.free() }
						}
					}
				}
				mut found := input.column_index(source)
				if found < 0 {
					found = input.column_index(names[i])
				}
				if found < 0 {
					columns << ColumnEstimate{
						name: names[i].clone()
					}
					continue
				}
				c := unsafe { &input.columns[found] }
				columns << ColumnEstimate{
					name:  names[i].clone()
					known: c.known
					stats: c.stats
					rows:  c.rows
				}
				new_names[c.name] = names[i].clone()
			}
			return StepEstimate{
				rows:       input.rows
				columns:    columns
				applied:    input.applied
				conditions: renamed_conditions(input.conditions, new_names)
			}
		}
		'SORT', 'DISTINCT', 'HASH_BUILD' {
			return StepEstimate{
				...input
			}
		}
		'AGGREGATE', 'SINGLE_ROW' {
			return StepEstimate{
				rows: 1
			}
		}
		'HASH_AGGREGATE' {
			if operation is GroupOperation {
				rows := input.rows or { return StepEstimate{} }
				return StepEstimate{
					rows: e.group_estimate(operation, rows)
				}
			}
		}
		'LIMIT' {
			if operation is LimitOperation {
				rows := input.rows or { return StepEstimate{} }
				return StepEstimate{
					...input
					rows: e.limit_estimate(operation, rows)
				}
			}
		}
		'NL_JOIN', 'HASH_JOIN' {
			if operation is JoinOperation {
				outer := input.rows or { return StepEstimate{} }
				// The second input of a HASH_JOIN is its HASH_BUILD, which has
				// the rows of the inner side.
				inner := input_2.rows or { return StepEstimate{} }
				// A local, because -autofree does not free a call result that
				// is an argument.
				mut both := joined(input, input_2)
				both.rows = e.join_estimate(operation, outer, inner, both)
				return both
			}
		}
		'INDEX_NL_JOIN' {
			if operation is JoinOperation {
				outer := input.rows or { return StepEstimate{} }
				lookup := operation.lookup or { return StepEstimate{} }
				// The lookup finds the rows of each outer row with its key.
				// The values are not known, so each condition with = finds
				// the rows of one value.
				// Locals, because -autofree does not free a call result that is
				// a receiver or an argument.
				lookup_columns := lookup.columns()
				mut lookup_names := []string{cap: lookup_columns.len}
				for column in lookup_columns {
					lookup_names << column.name.id()
				}
				inner_estimate := e.key_estimate(lookup, lookup_names)
				inner := inner_estimate.rows or { return StepEstimate{} }
				rows := outer * inner
				return StepEstimate{
					...joined(input, inner_estimate)
					rows: if operation.join_type in [.left, .right, .full] {
						math.max(rows, outer)
					} else {
						rows
					}
				}
			}
		}
		'UNION' {
			left := input.rows or { return StepEstimate{} }
			right := input_2.rows or { return StepEstimate{} }
			return StepEstimate{
				rows: left + right
			}
		}
		'INTERSECT' {
			left := input.rows or { return StepEstimate{} }
			right := input_2.rows or { return StepEstimate{} }
			return StepEstimate{
				rows: math.min(left, right)
			}
		}
		'VALUES' {
			if operation is ValuesOperation {
				return StepEstimate{
					rows: operation.rows.len
				}
			}
		}
		'EXCEPT' {
			return StepEstimate{
				rows: input.rows
			}
		}
		else {}
	}

	return StepEstimate{}
}

// joined are the columns and conditions of the two sides of a join.
fn joined(left StepEstimate, right StepEstimate) StepEstimate {
	mut columns := left.columns.clone()
	columns << right.columns
	mut range_columns := left.range_columns.clone()
	range_columns << right.range_columns
	mut applied := left.applied.clone()
	applied << right.applied
	mut conditions := left.conditions.clone()
	conditions << right.conditions

	return StepEstimate{
		columns:       columns
		range_columns: range_columns
		applied:       applied
		conditions:    conditions
	}
}

// renamed_conditions are the conditions of the columns that a step keeps, with
// their new names. new_names has the new name of each column that it keeps.
fn renamed_conditions(conditions []AppliedCondition, new_names map[string]string) []AppliedCondition {
	// Copies of the names, because the caller frees new_names. An index and a
	// reference, because -autofree frees the copy of a for-in loop.
	mut renamed := []AppliedCondition{}
	for i in 0 .. conditions.len {
		condition := unsafe { &conditions[i] }
		if condition.column in new_names {
			name := unsafe { &new_names[condition.column] }
			renamed << AppliedCondition{
				column: (*name).clone()
				op:     condition.op
				value:  condition.value
			}
		}
	}

	return renamed
}

// factor_texts are the parts of an AND (see and_factors) as SQL, or the
// whole condition if it is not an AND.
fn factor_texts(condition BooleanValueExpression, params map[string]Value) []string {
	factors := and_factors(condition)
	if factors.len == 0 {
		return [condition.pstr(params)]
	}

	return factors.map(it.pstr(params))
}

// input is the estimate of a step before (none for step 0).
fn (e &Estimator) input(step int) &StepEstimate {
	if step == 0 {
		return no_step_estimate
	}
	return unsafe { &e.steps[step - 1].estimate }
}

const no_step_estimate = &StepEstimate{}

// table_statistics are the statistics of a stored table (not a derived table
// or a correlation name, which is a SUBPLAN). They are none if VACUUM ANALYZE
// did not collect them. An error that reads them is also none, because the
// statement reports the error when it reads the table.
fn (mut e Estimator) table_statistics(table Table) ?TableStatistics {
	statistics, found := e.conn.catalog_for(table.name).storage.table_statistics(table.id) or {
		TableStatistics{}, false
	}
	if !found {
		return none
	}
	e.uses_statistics = true

	return statistics
}

// table_column_estimates are the statistics of each column of a stored table,
// with the names that a step gives them. The columns of a step that reads a
// table are the columns of the table, in the same order. A column that was
// added after VACUUM ANALYZE has no statistics.
fn table_column_estimates(s TableStatistics, table Table, names []string) []ColumnEstimate {
	mut columns := []ColumnEstimate{}
	for i, column in table.columns {
		name := names[i] or { column.name.id() }
		if c := s.columns[column.name.sub_entity_name] {
			columns << ColumnEstimate{
				name:  name
				known: true
				stats: c
				rows:  s.rows
			}
		} else {
			columns << ColumnEstimate{
				name: name
			}
		}
	}

	return columns
}

// column is the statistics of a column (by its id), from the last step before
// that gives it.
fn (e Estimator) column(name string) ?ColumnEstimate {
	for i := e.steps.len - 1; i >= 0; i-- {
		for c in e.steps[i].estimate.columns {
			if c.name == name && c.known {
				return c
			}
		}
	}

	return none
}

// key_estimate is the rows of a range of the PRIMARY KEY or an index. Its
// conditions have AND between them. names are the ids of the columns of the
// step.
fn (mut e Estimator) key_estimate(operation KeyOperation, names []string) StepEstimate {
	result := e.key_estimate_with_table_rows(operation, names)
	return result.estimate
}

// KeyEstimate is the result of key_estimate_with_table_rows. It is a struct,
// because -autofree does not free the values of a multiple return.
struct KeyEstimate {
	estimate   StepEstimate
	table_rows i64
}

// key_estimate_with_table_rows is key_estimate, and the rows of the table (0
// if it has no statistics). The estimate has rows when the table has them.
fn (mut e Estimator) key_estimate_with_table_rows(operation KeyOperation, names []string) KeyEstimate {
	s := e.table_statistics(operation.table) or { return KeyEstimate{} }
	columns := table_column_estimates(s, operation.table, names)
	key_columns := if index := operation.index {
		index.columns.map(it.name)
	} else {
		operation.table.key_columns()
	}

	// The conditions of each column, by its position.
	table_names := operation.table.columns.map(it.name.sub_entity_name)
	mut conditions := map[int][]ColumnCondition{}
	for condition in operation.conditions {
		position := table_names.index(key_columns[condition.column])
		mut value := ?f64(none)
		if condition.value.constant {
			if v := condition.value.eval(mut e.conn, Row{}, operation.params) {
				value = number_value(v)
			}
		}
		conditions[position] << ColumnCondition{
			op:    condition.op
			value: value
		}
	}

	mut rows := f64(s.rows)
	mut range_columns := []string{}
	for position, column_conditions in conditions {
		c := columns[position]
		range_columns << c.name
		rows *= if c.known {
			e.conditions_selectivity(c.stats, c.rows, column_conditions)
		} else if column_conditions.any(it.op == .equal) {
			e.guess(default_equal_selectivity)
		} else {
			e.guess(default_range_selectivity)
		}
	}

	applied := operation.conditions.map(it.text)
	return KeyEstimate{
		estimate:   StepEstimate{
			rows:          rows
			columns:       columns
			range_columns: range_columns
			applied:       applied
		}
		table_rows: s.rows
	}
}

// key_read_cost is the work of reading one row with an index: its index entry
// and then the row itself. A scan reads each row one time (scan_read_cost).
const key_read_cost = 2
const scan_read_cost = 1

// key_reads_more_than_scan is true when reading the rows of a KeyOperation is
// more work than scanning all of the rows of its table. Then the planner reads
// the table instead of the key (see best_key_operation). It is false when vsql
// does not know the rows, such as for a table without statistics.
fn key_reads_more_than_scan(operation &KeyOperation) bool {
	// The PRIMARY KEY is the row, so a read of it reads each row one time,
	// like a scan. Only an index reads a row two times.
	if operation.index == none {
		return false
	}

	mut e := Estimator{
		conn: operation.conn
	}
	// Locals, because -autofree does not free a call result that is an argument.
	column_keys := operation.table.column_keys()
	result := e.key_estimate_with_table_rows(*operation, column_keys.names)
	// The estimate has no rows only when the table has no statistics (see
	// key_estimate_with_table_rows), so there is nothing to compare.
	rows := result.estimate.rows or { return false }

	return key_read_cost * rows > scan_read_cost * f64(result.table_rows)
}

// A ColumnCondition is "column op value". value is none when it is not a
// number, or is not known before the rows are read (such as a column of the
// other side of a join).
struct ColumnCondition {
	op    ComparisonOperator
	value ?f64
}

// conditions_selectivity is the selectivity of conditions of the same column,
// with AND between them, such as the two sides of a BETWEEN. total is the
// number of rows of the table. A condition with = or <> gives the selectivity
// on its own. The other conditions are ranges, which make the range of values
// that are kept smaller.
fn (mut e Estimator) conditions_selectivity(c ColumnStatistics, total i64, conditions []ColumnCondition) f64 {
	if total <= 0 {
		return 0
	}
	not_null := f64(total - c.nulls) / f64(total)
	// The distinct values are an estimate (see DistinctSketch), which can be
	// more than the rows.
	distinct := f64(math.max(math.min(c.distinct, total - c.nulls), 1))

	mut low := 0.0
	mut high := 1.0
	for condition in conditions {
		match condition.op {
			.equal {
				// When the value is known and is outside the range of the
				// column, no row can be equal to it. distinct is only an
				// estimate, so this also avoids a full index read for a value
				// that is not in the column (Q202-02).
				if value := condition.value {
					if c.has_range && (value < c.min || value > c.max) {
						return 0
					}
				}
				return not_null / distinct
			}
			.not_equal {
				return not_null * (1.0 - 1.0 / distinct)
			}
			else {
				fraction := range_fraction(c, condition) or {
					if condition.op in [.less_than, .less_than_or_equal] {
						high = math.min(high, low + e.guess(default_range_selectivity))
					} else {
						low = math.max(low, high - e.guess(default_range_selectivity))
					}
					continue
				}
				if condition.op in [.less_than, .less_than_or_equal] {
					high = math.min(high, fraction)
				} else {
					low = math.max(low, fraction)
				}
			}
		}
	}
	return not_null * math.max(high - low, 0)
}

// range_fraction is the part of the values of a column that are less than the
// value. It assumes that the values are spread evenly between the smallest and
// largest values. It is none without the smallest and largest values.
fn range_fraction(c ColumnStatistics, condition ColumnCondition) ?f64 {
	value := condition.value?
	if !c.has_range {
		return none
	}
	if c.max <= c.min {
		return if value < c.min {
			0.0
		} else if value > c.min {
			1.0
		} else if condition.op in [.less_than, .greater_than_or_equal] {
			0.0
		} else {
			1.0
		}
	}

	return math.min(math.max((value - c.min) / (c.max - c.min), 0), 1)
}

// number_value is the value as a number, if it is one.
fn number_value(v Value) ?f64 {
	if v.is_null || v.typ.typ !in statistics_range_types {
		return none
	}

	return v.as_f64() or { return none }
}

// selectivity is the part of the rows that a condition keeps. tables are the
// tables that its columns can be in. range_columns are the columns that the
// step before already has a range of (see StepEstimate).
fn (mut e Estimator) selectivity(condition BooleanValueExpression, tables map[string]&Table, params map[string]Value, input StepEstimate) f64 {
	if expr := condition.expr {
		e.nested++
		term := e.term_selectivity(condition.term, tables, params, input)
		other := e.selectivity(expr, tables, params, input)
		e.nested--
		return other + term - other * term
	}

	return e.term_selectivity(condition.term, tables, params, input)
}

fn (mut e Estimator) term_selectivity(term BooleanTerm, tables map[string]&Table, params map[string]Value, input StepEstimate) f64 {
	factor := if term.factor.pstr(params) in input.applied {
		1.0
	} else {
		e.test_selectivity(term.factor, tables, params, input)
	}
	if other := term.term {
		return factor * e.term_selectivity(other, tables, params, input)
	}

	return factor
}

fn (mut e Estimator) test_selectivity(test BooleanTest, tables map[string]&Table, params map[string]Value, input StepEstimate) f64 {
	if _ := test.value {
		return e.guess(default_selectivity)
	}

	mut s := 0.0
	primary := *test.expr
	if test.inverse {
		e.nested++
	}
	match primary {
		Predicate {
			s = e.predicate_selectivity(primary, tables, params, input)
		}
		BooleanPredicand {
			s = if primary is BooleanValueExpression {
				e.selectivity(primary, tables, params, input)
			} else {
				e.guess(default_selectivity)
			}
		}
	}

	if test.inverse {
		e.nested--
		return 1.0 - s
	}

	return s
}

fn (mut e Estimator) predicate_selectivity(predicate Predicate, tables map[string]&Table, params map[string]Value, input StepEstimate) f64 {
	match predicate {
		ComparisonPredicate {
			return e.comparison_selectivity(predicate.left, predicate.op, predicate.right,
				tables, params, input)
		}
		BetweenPredicate {
			name := e.find_column(predicate.expr, tables, params) or {
				return e.guess(default_equal_selectivity)
			}
			if name in input.range_columns {
				return 1
			}
			c := e.column(name) or { return e.guess(default_equal_selectivity) }
			// A local, because -autofree does not free an array literal that is
			// an argument.
			bounds := [
				ColumnCondition{
					op:    .greater_than_or_equal
					value: e.constant_number(predicate.left, params)
				},
				ColumnCondition{
					op:    .less_than_or_equal
					value: e.constant_number(predicate.right, params)
				},
			]
			s := e.conditions_selectivity(c.stats, c.rows, bounds)
			return if predicate.not { 1.0 - s } else { s }
		}
		NullPredicate {
			name := e.find_column(predicate.expr, tables, params) or {
				return e.guess(default_equal_selectivity)
			}
			c := e.column(name) or { return e.guess(default_equal_selectivity) }
			if c.rows <= 0 {
				return 0
			}
			s := f64(c.stats.nulls) / f64(c.rows)
			return if predicate.not { 1.0 - s } else { s }
		}
		else {}
	}

	return e.guess(default_selectivity)
}

// comparison_selectivity is the selectivity of "left op right". When both
// sides are columns (such as the condition of a join), each value of the side
// with fewer distinct values matches one value of the other side.
fn (mut e Estimator) comparison_selectivity(left RowValueConstructorPredicand, op ComparisonOperator, right RowValueConstructorPredicand, tables map[string]&Table, params map[string]Value, input StepEstimate) f64 {
	default := match op {
		.equal { default_equal_selectivity }
		.not_equal { 1.0 - default_equal_selectivity }
		else { default_range_selectivity }
	}

	left_column := e.find_column(left, tables, params)
	right_column := e.find_column(right, tables, params)
	if l := left_column {
		if r := right_column {
			if op != .equal {
				return e.guess(default)
			}
			lc := e.column(l) or { return e.guess(default) }
			rc := e.column(r) or { return e.guess(default) }
			return 1.0 / f64(math.max(math.max(lc.stats.distinct, rc.stats.distinct), 1))
		}
	}

	mut name := ''
	mut column_op := op
	mut value := ?f64(none)
	if l := left_column {
		name = l
		value = e.constant_number(right, params)
	} else if r := right_column {
		name = r
		column_op = op.reverse()
		value = e.constant_number(left, params)
	} else {
		return e.guess(default)
	}
	if name in input.range_columns {
		return 1
	}
	if v := value {
		condition := AppliedCondition{
			column: name
			op:     column_op
			value:  v
		}
		if condition in input.conditions {
			return 1
		}
		if e.nested == 0 {
			e.seen << condition
		}
	}

	c := e.column(name) or { return e.guess(default) }
	// A local, because -autofree does not free an array literal that is an
	// argument.
	conditions := [
		ColumnCondition{
			op:    column_op
			value: value
		},
	]
	return e.conditions_selectivity(c.stats, c.rows, conditions)
}

// find_column is the id of the column that an expression is, if it is only a
// column of one of the tables.
fn (mut e Estimator) find_column(expr RowValueConstructorPredicand, tables map[string]&Table, params map[string]Value) ?string {
	// A local, because -autofree does not free a call result that is an
	// argument.
	text := expr.pstr(params)
	column := new_column_identifier(text) or { return no_value[string](err) }
	name := e.column_id(column, tables)
	if name == '' {
		return none
	}

	return name
}

// column_id is the id of a column of one of the tables, or empty if it is not
// one.
fn (mut e Estimator) column_id(column Identifier, tables map[string]&Table) string {
	for _, table in tables {
		if column.custom_id == '' && column.is_column_of_table(e.conn, table) {
			for c in table.columns {
				if c.name.sub_entity_name == column.sub_entity_name {
					return c.name.id()
				}
			}
		}
	}

	return ''
}

// constant_number is the value of an expression that does not use a column,
// if it is a number.
fn (mut e Estimator) constant_number(expr RowValueConstructorPredicand, params map[string]Value) ?f64 {
	mut c := Compiler{
		conn:   e.conn
		params: params
		tables: {
			'': no_columns_table
		}
	}
	value := expr.compile(mut c) or { return no_value[f64](err) }
	// A local, because -autofree does not free a call result that is an
	// argument.
	number := value.eval(mut e.conn, Row{}, params) or { return no_value[f64](err) }
	return number_value(number)
}

// group_estimate is the number of groups of a GROUP BY: the product of the
// distinct values of its columns (and NULL, which is a group of its own), but
// not more than the rows.
fn (mut e Estimator) group_estimate(operation GroupOperation, rows f64) f64 {
	mut groups := 1.0
	for column in operation.group_exprs {
		// A local, because -autofree does not free a call result that is an
		// argument of a call with an or block.
		id := e.column_id(column, operation.tables)
		c := e.column(id) or { return e.guess(rows) }
		groups *= f64(c.stats.distinct + if c.stats.nulls > 0 { 1 } else { 0 })
	}

	return math.min(groups, rows)
}

// limit_estimate is the rows after OFFSET and FETCH FIRST, when their values
// are known before the rows are read.
fn (mut e Estimator) limit_estimate(operation LimitOperation, rows f64) f64 {
	mut result := rows
	if offset := operation.offset {
		if n := e.value_specification_number(offset, operation.params) {
			result = math.max(result - n, 0)
		}
	}
	if fetch := operation.fetch {
		if !fetch.percent {
			if n := e.value_specification_number(fetch.count, operation.params) {
				result = math.min(result, n)
			}
		}
	}

	return result
}

fn (mut e Estimator) value_specification_number(spec ValueSpecification, params map[string]Value) !f64 {
	mut c := Compiler{
		conn:   e.conn
		params: params
	}
	// Locals, because -autofree does not free a call result that is a
	// receiver.
	compiled := spec.compile(mut c)!
	value := compiled.eval(mut e.conn, Row{}, params)!
	return value.as_f64()
}

// join_estimate is the rows of a join of outer rows to inner rows. An outer
// join gives each row of its outer side at least one time.
fn (mut e Estimator) join_estimate(operation JoinOperation, outer f64, inner f64, input StepEstimate) f64 {
	rows := outer * inner * e.selectivity(operation.specification, operation.tables,
		operation.params, input)

	return match operation.join_type {
		.left, .right { math.max(rows, outer) }
		.full { math.max(rows, outer + inner) }
		else { rows }
	}
}

// source is the ESTIMATE_SOURCE of a step. It is STATISTICS when the rows
// come only from the statistics, and DEFAULT when they are partly a guess. It
// is NULL without an estimate.
fn (e StepEstimate) source() Value {
	if e.rows == none {
		return new_null_value(.is_varchar)
	}

	return new_varchar_value(if e.guessed { 'DEFAULT' } else { 'STATISTICS' })
}

// value is the ESTIMATED_ROWS of a step: the rows rounded, but at
// least one when there can be any.
fn (e StepEstimate) value() Value {
	rows := e.rows or { return new_null_value(.is_bigint) }
	if rows <= 0 {
		return new_bigint_value(0)
	}

	return new_bigint_value(math.max(i64(math.round(rows)), 1))
}

// EstimatedWork is the work that a step is expected to do each time that it
// runs, for the ESTIMATED_ columns of EXPLAIN() and VSQL.LAST_EXPLAIN. Each
// count is the same kind of work as in StepWork, so that it can be compared
// with the ACTUAL_ columns.
struct EstimatedWork {
	rows_read   f64
	pages_read  f64
	evaluations f64
	hash_probes f64
}

// estimate_work is the work that a step is expected to do each time that it
// runs. It uses the estimate of the step and of the steps before it (see
// estimate_step). It is none when vsql does not know the rows of the step or
// of its inputs. A step that only passes on its rows (such as LIMIT) does no
// work. hash_outer is the outer step of a HASH_BUILD (see operation_steps).
fn estimate_work(operation PlanOperation, step PlanStep, steps []PlanStep, hash_outer int) ?EstimatedWork {
	rows := step.estimate.rows?
	mut e := Estimator{
		conn:  operation.connection()
		steps: steps
	}
	input := e.input(step.input_1).rows
	match step.operator {
		'SCAN' {
			if operation is TableOperation {
				s := e.table_statistics(operation.table)?
				layout := s.layout?
				return EstimatedWork{
					rows_read:  rows
					pages_read: f64(layout.depth + layout.pages)
				}
			}
		}
		'PK_RANGE', 'INDEX_RANGE' {
			if operation is KeyOperation {
				return e.key_work(operation, rows)
			}
		}
		'KEY_UNION' {
			// Each key reads its rows, also a row that a key before it read.
			if operation is KeyUnionOperation {
				mut rows_read := 0.0
				mut pages_read := 0.0
				for key in operation.keys {
					// A loop, because -autofree does not free the result of
					// map, or a call result that is an argument.
					mut key_names := []string{cap: key.table.columns.len}
					for i in 0 .. key.table.columns.len {
						key_names << key.table.columns[i].name.id()
					}
					// A local, because -autofree does not free a call result that
					// only one field of is used.
					key_estimate := e.key_estimate(*key, key_names)
					key_rows := key_estimate.rows?
					work := e.key_work(*key, key_rows)?
					rows_read += work.rows_read
					pages_read += work.pages_read
				}
				return EstimatedWork{
					rows_read:  rows_read
					pages_read: pages_read
				}
			}
		}
		'FILTER' {
			// The whole condition is one evaluation (see StepWork).
			return EstimatedWork{
				evaluations: input?
			}
		}
		'PROJECT' {
			if operation is ExprOperation {
				used := operation.exprs.len - operation.unused.filter(it).len
				return EstimatedWork{
					evaluations: input? * used
				}
			}
		}
		'SORT' {
			if operation is OrderOperation {
				return EstimatedWork{
					evaluations: input? * operation.order.len
				}
			}
		}
		'DISTINCT' {
			if operation is DistinctOperation {
				return EstimatedWork{
					evaluations: input? * operation.exprs.len
					hash_probes: input?
				}
			}
		}
		'HASH_AGGREGATE' {
			if operation is GroupOperation {
				return EstimatedWork{
					evaluations: input? * operation.group_exprs.len
					hash_probes: input?
				}
			}
		}
		'NL_JOIN' {
			// The condition is evaluated for each pair of rows.
			return EstimatedWork{
				evaluations: input? * e.input(step.input_2).rows?
			}
		}
		'INDEX_NL_JOIN' {
			// The condition is evaluated for each pair of rows that the lookup
			// finds.
			return EstimatedWork{
				evaluations: rows
			}
		}
		'HASH_BUILD' {
			// The hash table is of the side with fewer rows (see join_rows).
			// When that is the outer side, this step also calculates the keys
			// of each inner row, and looks for them in the hash table.
			if operation is JoinOperation {
				keys := hash_table_keys(operation).len
				inner := input?
				outer := e.input(hash_outer).rows?
				if outer < inner {
					return EstimatedWork{
						evaluations: (outer + inner) * keys
						hash_probes: inner
					}
				}
				return EstimatedWork{
					evaluations: inner * keys
				}
			}
		}
		'HASH_JOIN' {
			// When the hash table is of the inner side, each outer row
			// calculates its keys and looks for them in the hash table. The
			// condition is evaluated for each pair of rows with the same hash
			// value.
			if operation is JoinOperation {
				outer := input?
				if outer < e.input(step.input_2).rows? {
					return EstimatedWork{
						evaluations: rows
					}
				}
				return EstimatedWork{
					evaluations: outer * hash_table_keys(operation).len + rows
					hash_probes: outer
				}
			}
		}
		else {}
	}

	return EstimatedWork{}
}

// hash_table_keys are the keys of the hash table of a hash join (see
// operation_steps).
fn hash_table_keys(operation JoinOperation) []JoinHashKey {
	return if operation.lookup == none { operation.hash_keys } else { operation.scan_hash_keys }
}

// key_work is the work of reading rows by a range of the PRIMARY KEY or an
// index. The read goes from the root of the B-tree to the first leaf page, and
// then reads the leaf pages that the rows are in. An index reads its entry of
// each row, and then the row by its primary key. Thus, it reads each row two
// times, and it goes from the root again for each row.
fn (mut e Estimator) key_work(operation KeyOperation, rows f64) ?EstimatedWork {
	s := e.table_statistics(operation.table)?
	layout := s.layout?
	depth := f64(layout.depth)
	if operation.index != none {
		return EstimatedWork{
			rows_read:  2 * rows
			pages_read: depth * (1 + rows)
		}
	}

	return EstimatedWork{
		rows_read:  rows
		pages_read: depth + math.ceil(rows * f64(layout.pages) / f64(math.max(s.rows, 1)))
	}
}
