// explain.v turns a Plan into numbered steps, in the order that they run, for
// the EXPLAIN() table function and the EXPLAIN statement. A step that reads the result of another step names it
// by its number, so a plan with subplans (joins, derived tables, set
// operations) is still a flat list.
module vsql

import math
import time

// A PlanStep is one step of a plan. The fields other than description have a
// fixed meaning, so that programs can read them (see the EXPLAIN() table function). description is
// for people, and can change in any version.
struct PlanStep {
mut:
	step int
	// operator is one of a fixed set, such as SCAN, PK_RANGE, INDEX_RANGE,
	// FILTER, PROJECT, NL_JOIN, AGGREGATE, SORT, LIMIT, DISTINCT, VALUES and
	// UNION.
	operator string
	// input_1 and input_2 are the steps that this step reads (0 is none).
	input_1 int
	input_2 int
	// join_type is INNER, LEFT, RIGHT or FULL for a join.
	join_type string
	// object_name is the table or index that the step reads.
	object_name string
	// predicate is the condition of the step, as SQL.
	predicate string
	// blocking is true when the step reads all of its input before it gives
	// its first row.
	blocking    bool
	description string
	// estimate is the rows that the planner expects the step to give, each
	// time that it runs (see estimate_step).
	estimate StepEstimate
	// estimated_loops is the number of times that the step is expected to
	// run. estimated_work is the work that it is expected to do each time (see
	// estimate_work). They are none when vsql does not know them.
	estimated_loops ?f64
	estimated_work  ?EstimatedWork
	// optimizations are the codes of the query optimizations of the step (see
	// query_optimizations.v).
	optimizations []string
	// stats are what happened when the step ran.
	stats StepStats
}

// StepStats are what happened when a step of a plan ran, for the ACTUAL_
// columns of VSQL.LAST_EXPLAIN. Each step (PlanOperation) has its own, and
// vsql adds to them each time that the step runs. Thus, they must be fast to
// count: only additions, and a reading of the clock when a step starts and
// ends (see add). They are all 0 for a step that did not run.
struct StepStats {
mut:
	// loops is the number of times that the step ran. The lookup of the inner
	// side of a join runs one time for each row of the outer side.
	loops u64
	// rows is the number of rows that the step gave, in all of its loops.
	rows u64
	// time_ns is the time of the step in nanoseconds, in all of its loops.
	// It includes nested_ns, which is the time of the other steps that it
	// ran, such as the two sides of a join.
	time_ns   u64
	nested_ns u64
	// wait_ns is the part of the time of the step itself (time_ns without
	// nested_ns) that it waited for locks, the disk or SLEEP (see WaitTimes).
	wait_ns u64
	// work is the work that the step did itself, not including the other
	// steps that it ran (see StepWork).
	work StepWork
}

// StepWork is the work that a step did, in all of its loops. Unlike the time,
// it is the same each time that the step runs on the same rows, so a test can
// check it. Each count is a different kind of work, which takes a different
// time. Connection.step is the step that vsql adds the work to.
struct StepWork {
mut:
	// rows_read is the number of rows that vsql read from a table or an
	// index, including the rows that a condition then left out.
	rows_read u64
	// pages_read is the number of times that vsql read a page of the
	// database. A page that it reads again counts again.
	pages_read u64
	// evaluations is the number of times that vsql calculated an expression
	// for a row. Examples are a condition, a column of the select list and a
	// sort key. An expression with other expressions in it counts one time.
	evaluations u64
	// hash_probes is the number of times that vsql looked for a value in a
	// hash table, such as for a join or a GROUP BY.
	hash_probes u64
	// allocated_bytes is the memory that vsql allocated. Other connections in
	// the same process can add to it, and it can be different for a different
	// version of V.
	allocated_bytes u64
}

// CostWeights are the weights of the work of a step, for ACTUAL_COST. The cost
// of a step is the sum of each count of its work (and its rows and loops)
// times its weight. Thus it is like the time of the step, but it is the same
// each time that the step runs on the same rows. The weights are relative: a
// row that a step read is 1. Each catalog has its own weights, which SET COSTS
// changes (see v018_set_costs.v). The defaults are in cost_weights.v.
struct CostWeights {
	rows        f64
	loops       f64
	rows_read   f64
	pages_read  f64
	evaluations f64
	hash_probes f64
	// sort_comparisons is the weight of each comparison of a sort (see
	// sort_comparisons).
	sort_comparisons f64
}

// new_cost_weights makes the weights from their values, in the order of
// cost_weight_names.
fn new_cost_weights(values []f64) CostWeights {
	return CostWeights{
		rows:             values[0]
		loops:            values[1]
		rows_read:        values[2]
		pages_read:       values[3]
		evaluations:      values[4]
		hash_probes:      values[5]
		sort_comparisons: values[6]
	}
}

// values are the weights, in the order of cost_weight_names.
fn (w CostWeights) values() []f64 {
	return [w.rows, w.loops, w.rows_read, w.pages_read, w.evaluations, w.hash_probes,
		w.sort_comparisons]
}

// cost is the cost of a step with stats (see CostWeights). operator is the
// OPERATOR of the step. It does not use the memory that the step allocated,
// because that is not the same each time.
fn (w CostWeights) cost(operator string, stats StepStats) f64 {
	work := stats.work
	return w.work_cost(operator, f64(stats.rows), f64(stats.loops), EstimatedWork{
		rows_read:   f64(work.rows_read)
		pages_read:  f64(work.pages_read)
		evaluations: f64(work.evaluations)
		hash_probes: f64(work.hash_probes)
	})
}

// work_cost is the cost of a step that gave rows in loops, and did the work.
// It is the same for ACTUAL_COST (see cost) and ESTIMATED_COST.
fn (w CostWeights) work_cost(operator string, rows f64, loops f64, work EstimatedWork) f64 {
	return w.rows * rows + w.loops * loops + w.rows_read * work.rows_read +
		w.pages_read * work.pages_read + w.evaluations * work.evaluations +
		w.hash_probes * work.hash_probes +
		w.sort_comparisons * sort_comparisons(operator, rows, loops)
}

// sort_comparisons is about the number of comparisons of a step that sorts its
// rows (SORT, and HASH_AGGREGATE, which sorts its groups). A sort of n rows
// compares about n * log2(n) times. The comparisons are not counted as work,
// because each kind of value takes a different time to compare. rows are the
// rows of the step in all of its loops, so each loop sorts rows / loops rows.
fn sort_comparisons(operator string, rows f64, loops f64) f64 {
	// A sort of 0 or 1 rows does not compare.
	if operator !in ['SORT', 'HASH_AGGREGATE'] || rows < 2 * loops {
		return 0
	}
	n := rows / loops

	return loops * n * math.log2(n)
}

// add adds a loop of a step, which gave rows in the time since start (from
// time.sys_mono_now). It returns the time now, which is the start of the next
// step.
fn (mut s StepStats) add(rows int, start u64) u64 {
	now := time.sys_mono_now()
	s.loops++
	s.rows += u64(rows)
	s.time_ns += now - start

	return now
}

// add_batch is add, for one batch of a step that runs a batch at a time. The
// step adds its loop before the first batch.
fn (mut s StepStats) add_batch(rows int, start u64) u64 {
	now := time.sys_mono_now()
	s.rows += u64(rows)
	s.time_ns += now - start

	return now
}

// add_evaluations adds n evaluations to the step that runs (see StepWork).
@[inline]
fn (conn &Connection) add_evaluations(n int) {
	unsafe {
		conn.step.work.evaluations += u64(n)
	}
}

// add_hash_probe adds a hash probe to the step that runs (see StepWork).
@[inline]
fn (conn &Connection) add_hash_probe() {
	unsafe {
		conn.step.work.hash_probes++
	}
}

// enter_step makes step the step that vsql adds work to (see StepWork), and
// returns the step before it, for leave_step.
fn (mut conn Connection) enter_step(step &StepStats) &StepStats {
	if conn.subquery_depth > 0 {
		return conn.step
	}
	conn.add_storage_work()
	previous := conn.step
	conn.step = unsafe { step }

	return previous
}

// leave_step makes previous (from enter_step) the step that vsql adds work to
// again.
fn (mut conn Connection) leave_step(previous &StepStats) {
	conn.add_storage_work()
	conn.step = unsafe { previous }
}

// add_storage_work adds the work since the last time to conn.step. That is
// the pages and rows that the storage read, the memory that vsql allocated,
// and the time that vsql waited. The storage counts them, because it does not
// know the step.
fn (mut conn Connection) add_storage_work() {
	mut pages_read := u64(0)
	mut rows_read := u64(0)
	for _, catalog in conn.catalogs {
		pages_read += catalog.storage.btree.pager.total_pages_read()
		rows_read += catalog.storage.rows_read
	}
	allocated := u32(gc_heap_usage().total_bytes)
	wait_ns := conn.wait_times().total()
	mut step := conn.step
	// A catalog that the statement detached takes its counts with it, so a
	// total can be less than before.
	if pages_read > conn.pages_read {
		step.work.pages_read += pages_read - conn.pages_read
	}
	if rows_read > conn.rows_read {
		step.work.rows_read += rows_read - conn.rows_read
	}
	step.work.allocated_bytes += u64(allocated - conn.allocated_bytes)
	step.wait_ns += ns_since(wait_ns, conn.wait_ns)
	conn.wait_ns = wait_ns
	conn.pages_read = pages_read
	conn.rows_read = rows_read
	conn.allocated_bytes = allocated
}

// execute_subquery runs p, which is the plan of a subquery, and adds all of
// its work to the step that runs now (see Connection.subquery_depth).
fn (mut p Plan) execute_subquery(mut conn Connection) ![]Row {
	conn.subquery_depth++
	defer {
		conn.subquery_depth--
	}

	return p.execute([]Row{})
}

// execute_nested runs the plan p in a step, and adds its time to the
// nested_ns of the step (see StepStats).
fn (mut p Plan) execute_nested(mut stats StepStats) ![]Row {
	start := time.sys_mono_now()
	defer {
		stats.nested_ns += time.sys_mono_now() - start
	}

	return p.execute([]Row{})
}

fn (p Plan) plan_steps() []PlanStep {
	mut steps := []PlanStep{}
	p.add_steps(mut steps)

	// The inner side of an INDEX_NL_JOIN runs one time for each row of its
	// outer side. The inputs of a step are before it. Thus, vsql sets the loops
	// of a join before a join in its inner side. That join then sets the loops
	// of its own inner side again.
	for i := steps.len - 1; i >= 0; i-- {
		if steps[i].operator == 'INDEX_NL_JOIN' {
			set_estimated_loops(mut steps, steps[i].input_2, inner_loops(steps[i],
				steps[steps[i].input_1 - 1]))
		}
	}

	return steps
}

// inner_loops is the number of times that the inner side of a join runs. It
// runs one time for each row of the outer step, each time that the join runs.
fn inner_loops(join PlanStep, outer PlanStep) ?f64 {
	return join.estimated_loops? * outer.estimate.rows?
}

// set_estimated_loops sets the loops of a step, and of the steps that it reads.
fn set_estimated_loops(mut steps []PlanStep, step int, loops ?f64) {
	if step == 0 {
		return
	}
	steps[step - 1].estimated_loops = loops
	set_estimated_loops(mut steps, steps[step - 1].input_1, loops)
	set_estimated_loops(mut steps, steps[step - 1].input_2, loops)
}

// add_steps adds the steps of p after steps, and returns the number of its last
// step (0 when it has none).
fn (p Plan) add_steps(mut steps []PlanStep) int {
	mut named := map[string]int{}
	for name, subplan in p.subplans {
		named[name] = subplan.add_steps(mut steps)
	}

	mut last := 0
	for i, operation in p.operations {
		codes := p.optimizations[i] or { []string{} }
		mut operation_steps := operation_steps(operation, last, named, steps.len + 1)
		// Only the last step of a hash join stops early. The hash table has all
		// of the rows of the other side.
		if i == 0 && p.stops_early() {
			operation_steps[operation_steps.len - 1].optimizations << if operation is JoinOperation {
				optimization_join_stops_early
			} else {
				optimization_scan_stops_early
			}
		}
		// The codes of the plan are for the operation, so they are on its last
		// step. For a hash join, that is the HASH_JOIN step, not the HASH_BUILD.
		for code in codes {
			if code !in operation_steps[operation_steps.len - 1].optimizations {
				operation_steps[operation_steps.len - 1].optimizations << code
			}
		}
		for mut step in operation_steps {
			step.step = steps.len + 1
			step.estimate = estimate_step(operation, step, steps)
			step.estimated_loops = 1.0
			step.estimated_work = estimate_work(operation, step, steps, operation_steps.last().input_1)
			steps << step
			last = step.step
		}
	}

	return last
}

// PlanStepsBox has an array of steps, so that -autofree frees them (see
// drop_columns).
struct PlanStepsBox {
	steps []PlanStep
}

// operation_steps are the steps of operation, with their stats. Most
// operations have one step, but a hash join has two (see JoinHashKey). input is
// the step that it reads. named are the last steps of the subplans, by name.
// next is the number of the first step.
fn operation_steps(operation PlanOperation, input int, named map[string]int, next int) []PlanStep {
	if operation is JoinOperation {
		// A lookup join can read the whole inner table and make a hash table
		// instead, when the table is small (see JoinOperation.scan_plan). Its
		// build_stats then have the rows, so it shows what ran rather than the
		// lookup that did not.
		hash_keys := if operation.lookup == none {
			operation.hash_keys
		} else if operation.build_stats.loops > 0 {
			operation.scan_hash_keys
		} else {
			[]JoinHashKey{}
		}
		if hash_keys.len > 0 {
			outer, inner := if operation.outer_is_right {
				named['\$2'], named['\$1']
			} else {
				named['\$1'], named['\$2']
			}
			keys := hash_keys.map(it.inner.pstr(operation.params)).join(', ')
			predicate := operation.specification.pstr(no_params)
			join_type := operation.join_type.str()
			return [
				PlanStep{
					operator:      'HASH_BUILD'
					input_1:       inner
					predicate:     keys
					blocking:      true
					description:   'Build a hash table of step ${inner} by ${keys}'
					optimizations: [optimization_hash_join]
					stats:         operation.build_stats
				},
				PlanStep{
					operator:      'HASH_JOIN'
					input_1:       outer
					input_2:       next
					join_type:     join_type
					predicate:     predicate
					description:   '${join_type} join step ${outer} to the hash table of step ${next}: ${predicate}'
					optimizations: [optimization_hash_join]
					stats:         operation.stats
				},
			]
		}
	}
	mut step := operation_step(operation, input, named)
	// -autofree does not free the old value of a field that is assigned.
	codes := operation_optimizations(operation)
	$if autofree {
		unsafe { step.optimizations.free() }
	}
	step.optimizations = codes
	step.stats = *operation.step_stats()
	return [step]
}

// operation_step is the step of an operation (see operation_steps). The parts
// of each description are locals, because -autofree does not free a call
// result in an interpolation, or the receiver of a call.
fn operation_step(operation PlanOperation, input int, named map[string]int) PlanStep {
	of := if input > 0 { ' of step ${input}' } else { '' }
	match operation {
		TableOperation {
			name := operation.table_name.str()
			short := short_name(operation.table_name)
			if operation.table_is_subplan {
				id := operation.table_name.id()
				from := named[id]
				return PlanStep{
					operator:    'SUBPLAN'
					input_1:     from
					object_name: name
					description: 'Use the rows of step ${from} as ${short}'
				}
			}
			if operation.count_only {
				return PlanStep{
					operator:    'SCAN'
					object_name: operation.table_name.str()
					description: 'Count the rows of ${short_name(operation.table_name)}'
				}
			}
			reverse := if operation.reverse { ' in reverse order' } else { '' }
			return PlanStep{
				operator:    'SCAN'
				object_name: operation.table_name.str()
				description: 'Read all of ${short_name(operation.table_name)}${reverse}'
			}
		}
		VirtualTableOperation {
			name := operation.table.create_table_stmt.table_name
			text := name.str()
			short := short_name(name)
			return PlanStep{
				operator:    'VIRTUAL_TABLE'
				object_name: text
				description: 'Read all of virtual table ${short}'
			}
		}
		KeyOperation {
			// Locals, because -autofree does not free a call result that is an
			// argument or part of an expression.
			mut conditions := []string{cap: operation.conditions.len}
			for i in 0 .. operation.conditions.len {
				conditions << operation.conditions[i].text
			}
			range := conditions.join(' AND ')
			table_short := short_name(operation.table.name)
			mut step := PlanStep{
				operator:    'PK_RANGE'
				object_name: operation.table.name.str()
				predicate:   range
				description: 'Read ${table_short} by its primary key'
			}
			if index := operation.index {
				index_short := short_name(index.name)
				step.operator = 'INDEX_RANGE'
				step.object_name = index.name.str()
				step.description = 'Read ${table_short} by index ${index_short}'
			}
			// append_string, and not +=, because -autofree does not free the string
			// of a field that += replaces.
			if operation.reverse {
				step.description = append_string(step.description, ' in reverse order', '')
			}
			if range != '' {
				step.description = append_string(step.description, ' where ', range)
			}
			if operation.ends {
				step.description = append_string(step.description, ', only the first and last rows',
					'')
			}
			return step
		}
		KeyUnionOperation {
			mut reads := []string{}
			for key in operation.keys {
				range := key.conditions.map(it.text).join(' AND ')
				reads << if index := key.index {
					'by index ${short_name(index.name)} where ${range}'
				} else {
					'by its primary key where ${range}'
				}
			}
			return PlanStep{
				operator:    'KEY_UNION'
				object_name: operation.table.name.str()
				predicate:   operation.text
				description: 'Read ${short_name(operation.table.name)} ${reads.join(', then ')}, without a row that was already read'
			}
		}
		WhereOperation {
			folded_params := with_folds(operation.params, operation.folds)
			predicate := operation.condition.pstr(folded_params)
			unsafe { free_map(&folded_params) }
			return PlanStep{
				operator:    'FILTER'
				input_1:     input
				predicate:   predicate
				description: 'Keep the rows${of} where ${predicate}'
			}
		}
		ExprOperation {
			names := operation.used_column_names()
			from := if input > 0 { ' from step ${input}' } else { '' }
			step := PlanStep{
				operator:    'PROJECT'
				input_1:     input
				description: 'Calculate ${names}${from}'
			}
			return step
		}
		GroupOperation {
			// The field, because -autofree does not free the copy that
			// columns() returns.
			names := column_names(operation.columns)
			if operation.group_exprs.len == 0 {
				step := PlanStep{
					operator:    'AGGREGATE'
					input_1:     input
					blocking:    true
					description: 'Calculate ${names} for all of the rows${of}'
				}
				return step
			}
			mut exprs := []string{cap: operation.group_exprs.len}
			for i in 0 .. operation.group_exprs.len {
				exprs << operation.group_exprs[i].str()
			}
			by := exprs.join(', ')
			step := PlanStep{
				operator:    'HASH_AGGREGATE'
				input_1:     input
				predicate:   by
				blocking:    true
				description: 'Group the rows${of} by ${by} with a hash table, then sort the groups: ${names}'
			}
			return step
		}
		OrderOperation {
			text := operation.str()
			order := text.all_after('ORDER BY ')
			return PlanStep{
				operator:    'SORT'
				input_1:     input
				blocking:    true
				description: 'Sort the rows${of} by ${order}'
			}
		}
		LimitOperation {
			text := operation.str()
			limit := text.trim_left('&')
			return PlanStep{
				operator:    'LIMIT'
				input_1:     input
				description: if operation.keep_offset && operation.offset != none {
					'Keep ${limit}${of}, and the rows that OFFSET skips'
				} else {
					'Keep ${limit}${of}'
				}
			}
		}
		DistinctOperation {
			return PlanStep{
				operator:    'DISTINCT'
				input_1:     input
				blocking:    true
				description: 'Remove the duplicate rows${of}'
			}
		}
		SingleRowOperation {
			return PlanStep{
				operator:    'SINGLE_ROW'
				description: 'Make one row without columns'
			}
		}
		JoinOperation {
			outer, inner := if operation.outer_is_right {
				named['\$2'], named['\$1']
			} else {
				named['\$1'], named['\$2']
			}
			predicate := operation.specification.pstr(no_params)
			join_type := operation.join_type.str()
			if lookup := operation.lookup {
				table_name := lookup.table.name.str()
				table_short := short_name(lookup.table.name)
				found_by := if index := lookup.index {
					index_short := short_name(index.name)
					'index ${index_short}'
				} else {
					'its primary key'
				}
				return PlanStep{
					operator:    'INDEX_NL_JOIN'
					input_1:     outer
					input_2:     inner
					join_type:   join_type
					object_name: table_name
					predicate:   predicate
					description: '${join_type} join each row of step ${outer} to the rows of ${table_short} found by ${found_by} where ${predicate}'
				}
			}
			return PlanStep{
				operator:    'NL_JOIN'
				input_1:     outer
				input_2:     inner
				join_type:   join_type
				predicate:   predicate
				description: '${join_type} join step ${outer} to step ${inner} on ${predicate}'
			}
		}
		SetOperationOperation {
			left, right := named['\$1'], named['\$2']
			all := if operation.all { 'ALL' } else { 'DISTINCT' }
			return PlanStep{
				operator:    operation.op
				input_1:     left
				input_2:     right
				blocking:    !operation.all
				description: '${operation.op} ${all} of step ${left} and step ${right}'
			}
		}
		else {
			// An interpolation, because operation.str() leaks a copy of the
			// interface (https://github.com/vlang/v/issues/34312).
			full_text := '${operation}'
			text := full_text.trim_left('&')
			// -autofree does not free full_text, and trim_left returns a copy.
			$if autofree {
				unsafe { full_text.free() }
			}
			mut from := of
			if input == 0 && named.len > 0 {
				mut inputs := named.values()
				inputs.sort()
				mut numbers := []string{cap: inputs.len}
				for i in 0 .. inputs.len {
					numbers << inputs[i].str()
				}
				list := numbers.join(', ')
				from = ' of steps ${list}'
			}
			before_paren := text.all_before(' (')
			before_eq := before_paren.all_before(' =')
			operator := before_eq.replace(' ', '_')
			return PlanStep{
				operator:    operator
				input_1:     input
				description: text + from
			}
		}
	}
}

// short_name is the name of a table or index without its catalog and schema,
// for the description of a step.
fn short_name(name Identifier) string {
	if name.entity_name == '' {
		return name.str()
	}
	return Identifier{
		entity_name: name.entity_name
	}.str()
}

// column_names are the names of columns, for the description of a step. A
// name is quoted if it must be (see requote_identifier), such as " RANGE ".
// used_column_names are the names of the columns that the select list
// calculates (see ExprOperation.unused).
fn (o ExprOperation) used_column_names() string {
	mut columns := []Column{}
	for i, column in o.columns {
		if o.unused.len == 0 || !o.unused[i] {
			columns << column
		}
	}
	if columns.len == 0 {
		// A copy, because operation_step frees the result.
		return 'no columns'.clone()
	}

	return column_names(columns)
}

// column_names has an index loop and locals, because -autofree does not free
// the array of a map() that is a receiver.
fn column_names(columns Columns) string {
	mut names := []string{cap: columns.len}
	for i in 0 .. columns.len {
		name := if columns[i].name.sub_entity_name != '' {
			requote_identifier(columns[i].name.sub_entity_name)
		} else {
			columns[i].name.str()
		}
		names << name
	}
	s := names.join(', ')

	return s
}

// explain_columns are the columns of the EXPLAIN() table function. Their names, types and meanings
// do not change (see PlanStep), so that programs can read them.
const explain_columns = [
	explain_column('STEP', .is_integer),
	explain_column('OPERATOR', .is_varchar),
	explain_column('INPUT_1', .is_integer),
	explain_column('INPUT_2', .is_integer),
	explain_column('JOIN_TYPE', .is_varchar),
	explain_column('OBJECT_NAME', .is_varchar),
	explain_column('PREDICATE', .is_varchar),
	explain_column('BLOCKING', .is_boolean),
	explain_column('DESCRIPTION', .is_varchar),
	explain_column('ESTIMATED_ROWS', .is_bigint),
	explain_column('ESTIMATED_LOOPS', .is_bigint),
	explain_column('ESTIMATED_ROWS_READ', .is_bigint),
	explain_column('ESTIMATED_PAGES_READ', .is_bigint),
	explain_column('ESTIMATED_EVALUATIONS', .is_bigint),
	explain_column('ESTIMATED_HASH_PROBES', .is_bigint),
	explain_column('ESTIMATED_COST', .is_double_precision),
	explain_column('ESTIMATE_SOURCE', .is_varchar),
	explain_column('ESTIMATE_ERROR', .is_double_precision),
	explain_column('OPTIMIZATIONS', .is_varchar),
	explain_column('ACTUAL_ROWS', .is_bigint),
	explain_column('ACTUAL_LOOPS', .is_bigint),
	explain_column('ACTUAL_TIME', .is_double_precision),
	explain_column('ACTUAL_WAIT_TIME', .is_double_precision),
	explain_column('ACTUAL_ROWS_READ', .is_bigint),
	explain_column('ACTUAL_PAGES_READ', .is_bigint),
	explain_column('ACTUAL_EVALUATIONS', .is_bigint),
	explain_column('ACTUAL_HASH_PROBES', .is_bigint),
	explain_column('ACTUAL_ALLOCATED_BYTES', .is_bigint),
	explain_column('ACTUAL_COST', .is_double_precision),
	explain_column('STATEMENT_TIME', .is_double_precision),
	explain_column('PLAN_TIME', .is_double_precision),
	explain_column('LOCK_WAIT_TIME', .is_double_precision),
	explain_column('IO_WAIT_TIME', .is_double_precision),
	explain_column('SLEEP_TIME', .is_double_precision),
	explain_column('ERROR_CODE', .is_varchar),
	explain_column('ERROR_MESSAGE', .is_varchar),
]

// work_column_names are the ACTUAL_ columns of StepWork, in the order of its
// fields.
const work_column_names = ['ACTUAL_ROWS_READ', 'ACTUAL_PAGES_READ', 'ACTUAL_EVALUATIONS',
	'ACTUAL_HASH_PROBES', 'ACTUAL_ALLOCATED_BYTES']

fn explain_column(name string, typ SQLType) Column {
	return Column{
		name: Identifier{
			sub_entity_name: name
		}
		typ:  Type{
			typ: typ
		}
	}
}

// An ExplainOperation is the table function EXPLAIN(sql), which has a row for
// each step of the plan of the statement sql (see PlanStep). The EXPLAIN
// statement is the same as "SELECT step, description FROM EXPLAIN('...')
// ORDER BY step" (see Plan.explain).
struct ExplainOperation {
	arg    ValueExpression
	params map[string]Value
mut:
	conn &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

// new_explain_operation returns an ExplainOperation that has its own copy of
// arg and params, so that Plan.free can free them.
fn new_explain_operation(arg ValueExpression, params map[string]Value, conn &Connection) &ExplainOperation {
	return &ExplainOperation{arg, params, conn, StepStats{}}
}

fn (o &ExplainOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &ExplainOperation) connection() &Connection {
	return o.conn
}

fn (o &ExplainOperation) str() string {
	// Locals, because -autofree does not free a call result in an interpolation.
	columns := o.columns()
	arg := o.arg.pstr(o.params)
	return 'EXPLAIN (${columns}) = ${arg}'
}

fn (o &ExplainOperation) columns() Columns {
	// A clone, so that -autofree knows that the caller owns the result.
	return explain_columns.clone()
}

// It is manualfree because the connection keeps the plan (see set_last_explain).
@[manualfree]
fn (mut o ExplainOperation) execute(_ []Row) ![]Row {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
	}
	// The function is manualfree, so it frees the compiler, which has a copy of
	// the params. The compiled expression can use it until it is evaluated.
	compiled_expr := o.arg.compile(mut c) or {
		$if autofree {
			unsafe { free_compiler(&c) }
		}
		return err
	}
	sql := compiled_expr.eval(mut o.conn, Row{}, o.params) or {
		$if autofree {
			unsafe { drop_bound_expr(&compiled_expr) }
			unsafe { free_compiler(&c) }
		}
		return err
	}
	$if autofree {
		unsafe { drop_bound_expr(&compiled_expr) }
		unsafe { free_compiler(&c) }
	}
	if sql.is_null {
		return []Row{}
	}
	// The function is manualfree, so it frees the text itself. No node keeps
	// it: a node has its own copy of each part of the text that it needs.
	text := sql.string_value()
	$if autofree {
		unsafe { sql.free() }
	}
	parsed := parse_sql_boxes(text, '', true) or {
		$if autofree {
			unsafe { text.free() }
		}
		return err
	}
	$if autofree {
		unsafe { text.free() }
	}
	// The function is manualfree, so it frees the features and the tokens. The
	// plan owns the statement (see explain), because LAST_EXPLAIN keeps the
	// plan, which can use the nodes of the statement.
	$if autofree {
		// An index, because -autofree copies the value of a for-in loop.
		for i in 0 .. parsed.features.len {
			unsafe { parsed.features[i].free() }
		}
		unsafe {
			free_array_buffer(&parsed.features)
			parsed.tokens.free()
		}
	}
	mut boxes := unsafe { &AstBoxes(voidptr(parsed.ast_boxes)) }
	stmt := box_result_in(mut boxes, parsed.stmt)
	if stmt !is QueryExpression && stmt !is DeleteStatementSearched
		&& stmt !is UpdateStatementSearched {
		free_ast_boxes(boxes)
		return sqlstate_42601('EXPLAIN can only plan a query, UPDATE or DELETE')
	}
	return o.explain(stmt, boxes)
}

// explain plans stmt, and returns the rows of the plan. The plan then owns
// boxes, which has the nodes of stmt and stmt itself (boxes can be nil, see
// AstBoxes). It is not part of execute, because execute is manualfree.
fn (mut o ExplainOperation) explain(stmt &Stmt, boxes &AstBoxes) ![]Row {
	// A local, because -autofree does not always free a map literal that
	// is an argument (as_table_elements leaked it).
	empty_params := map[string]Value{}
	mut plan := create_plan(*stmt, empty_params, mut o.conn)!
	plan.adopt_ast_boxes(boxes)
	o.conn.set_last_explain(plan)
	// The connection owns the plan now (see set_last_explain). Then
	// -autofree does not free the local copy.
	plan.borrowed = true

	last := LastExplain{
		weights: o.conn.cost_weights()!
	}
	return plan.explain_rows(last)
}

// A LastExplain is the plan of the rows of VSQL.LAST_EXPLAIN (see
// Connection.set_last_explain). vsql makes the rows only when they are read,
// because they are almost never read.
struct LastExplain {
	plan Plan
	// weights are the weights of ACTUAL_COST and ESTIMATED_COST. vsql reads
	// them from the current catalog only when it makes the rows (see
	// register_vsql_schema).
	weights CostWeights
mut:
	// error_code and error_message are the SQLSTATE and the message of the
	// error of the statement, when it failed after it planned.
	error_code    string
	error_message string
	// times are the times of the statement. They are none until the
	// statement ends (see Connection.end_statement_clock).
	times ?StatementTimes
}

// StatementTimes are the times of a statement, in nanoseconds, for the
// statement columns of VSQL.LAST_EXPLAIN:
//
// - statement_ns is the time of all of the statement.
// - waits are the times that the statement waited (see WaitTimes).
// - plan_ns is the time from the start of the statement until it planned,
//   without the time that it waited in that period.
struct StatementTimes {
	statement_ns u64
	waits        WaitTimes
	plan_ns      u64
}

// WaitTimes are times that a connection waited, in nanoseconds. vsql cannot
// make a statement faster in these times, because it waits for something else:
//
// - lock_ns is the wait for locks (see Connection.lock_wait_ns).
// - io_ns is the wait for the database files (see Storage.io_wait_ns). That is
//   the reads of pages that are not in memory, and the writes and syncs of a
//   commit.
// - sleep_ns is the wait of SLEEP.
//
// Each wait is two readings of the clock, around the call that waits. Thus
// io_ns includes a read that the operating system has in memory.
struct WaitTimes {
	lock_ns  u64
	io_ns    u64
	sleep_ns u64
}

// total is the sum of the times.
fn (w WaitTimes) total() u64 {
	return w.lock_ns + w.io_ns + w.sleep_ns
}

// since is each time of w minus the same time of start, or 0 if it is less.
// A catalog that a statement removed takes its times out of the totals of the
// connection, so a total can be less than before.
fn (w WaitTimes) since(start WaitTimes) WaitTimes {
	return WaitTimes{
		lock_ns:  ns_since(w.lock_ns, start.lock_ns)
		io_ns:    ns_since(w.io_ns, start.io_ns)
		sleep_ns: ns_since(w.sleep_ns, start.sleep_ns)
	}
}

// wait_times are the total times that the connection waited (see WaitTimes).
fn (conn &Connection) wait_times() WaitTimes {
	mut io_ns := u64(0)
	for _, catalog in conn.catalogs {
		io_ns += catalog.storage.io_wait_ns()
	}

	return WaitTimes{
		lock_ns:  conn.lock_wait_ns()
		io_ns:    io_ns
		sleep_ns: conn.sleep_ns
	}
}

// A StatementClock times the outermost statement (see StatementTimes). The
// times are from time.sys_mono_now.
struct StatementClock {
	// start_ns is when the statement started, and start_waits are
	// Connection.wait_times then.
	start_ns    u64
	start_waits WaitTimes
mut:
	// planned_ns is when the statement first set the plan of
	// VSQL.LAST_EXPLAIN, and planned_waits are Connection.wait_times then.
	// planned_ns is 0 until then.
	planned_ns    u64
	planned_waits WaitTimes
}

// lock_wait_ns is the total time that the connection waited for locks, in
// nanoseconds. That is the mutex and the lock of each file (see
// Storage.lock_wait_ns), and the isolation lock and the deferral lock (see
// IsolationLock).
fn (conn &Connection) lock_wait_ns() u64 {
	mut total := u64(0)
	for _, catalog in conn.catalogs {
		total += catalog.storage.lock_wait_ns + catalog.storage.isolation.wait_ns +
			catalog.storage.deferral.wait_ns
	}

	return total
}

// start_statement_clock starts the clock of the outermost statement (see
// StatementClock). It returns false if the clock already runs, because
// Connection.direct starts it before PreparedStmt.query. Only the function that
// started the clock ends it (see end_statement_clock).
fn (mut conn Connection) start_statement_clock() bool {
	if conn.statement_clock != none {
		return false
	}

	conn.statement_clock = StatementClock{
		start_ns:    time.sys_mono_now()
		start_waits: conn.wait_times()
	}
	return true
}

// end_statement_clock stops the clock of the outermost statement, if started
// is the result of start_statement_clock. It adds the times of the statement
// to the plan of VSQL.LAST_EXPLAIN (see StatementTimes), and it returns the
// times that the statement waited. If started is false, a different function
// ends the clock, and the times are 0.
fn (mut conn Connection) end_statement_clock(started bool) WaitTimes {
	if !started {
		return WaitTimes{}
	}
	clock := conn.statement_clock or { return WaitTimes{} }
	conn.statement_clock = none

	waits := conn.wait_times().since(clock.start_waits)
	if mut last := conn.last_explain {
		mut plan_ns := u64(0)
		if clock.planned_ns > 0 {
			plan_ns = ns_since(ns_since(clock.planned_ns, clock.start_ns), clock.planned_waits.since(clock.start_waits).total())
		}
		last.times = StatementTimes{
			statement_ns: ns_since(time.sys_mono_now(), clock.start_ns)
			waits:        waits
			plan_ns:      plan_ns
		}
		conn.last_explain = last
	}

	return waits
}

// ns_since is end - start, or 0 if end is before start.
fn ns_since(end u64, start u64) u64 {
	return if end > start { end - start } else { 0 }
}

// set_last_explain replaces the plan of VSQL.LAST_EXPLAIN with plan. A
// statement that runs plan must set it before it runs, and the stats of the
// steps are then counted as it runs. Each statement clears it when it starts
// (see PreparedStmt.query), but vsql shows the plan of the statement before
// it during the statement (see shown_explain).
fn (mut conn Connection) set_last_explain(plan Plan) {
	conn.last_explain = LastExplain{
		plan: plan
	}
	conn.stop_plan_clock()
	conn.plan_cache.explain_operations = unsafe { nil }
	$if autofree {
		conn.explain_plans << heap_plan(plan)
	}
}

// stop_plan_clock ends the plan time of the statement when it first sets the
// plan. A plan that it sets after that (such as of an EXPLAIN() that it runs) is
// part of the time that it runs.
fn (mut conn Connection) stop_plan_clock() {
	if mut clock := conn.statement_clock {
		if clock.planned_ns == 0 {
			clock.planned_ns = time.sys_mono_now()
			clock.planned_waits = conn.wait_times()
			conn.statement_clock = clock
		}
	}
}

// set_explain_error adds the error of the statement to LastExplain. It is
// manualfree, because the last explain keeps the copy (with its plan) that
// "if mut" makes.
@[manualfree]
fn (mut c Connection) set_explain_error(err IError) {
	if mut last := c.last_explain {
		last.error_code = sqlstate_from_int(err.code())
		last.error_message = explain_error_message(err)
		c.last_explain = last
	}
}

// explain_error_message is the message of err for LastExplain. It is a copy,
// because the caller frees err (see free_explain_error). msg() of a vsql error
// is a copy, but msg() of MessageError is the message of err itself.
@[manualfree]
fn explain_error_message(err IError) string {
	msg := err.msg()
	$if autofree {
		if is_error_message(err, msg) {
			return msg.clone()
		}
	}
	return msg
}

// set_borrowed_last_explain is set_last_explain for a plan that a different
// owner keeps, such as the plan cache (see cached_plan).
fn (mut conn Connection) set_borrowed_last_explain(plan Plan) {
	conn.last_explain = LastExplain{
		plan: plan
	}
	conn.stop_plan_clock()
	conn.plan_cache.explain_operations = plan.operations.data
	$if autofree {
		conn.explain_plans << unsafe { &Plan(nil) }
	}
}

// explain_rows are the rows of the EXPLAIN() table function and
// VSQL.LAST_EXPLAIN for the plan, in the order of their steps. The ACTUAL_
// columns are NULL for a step that did not run (see StepStats), and the ERROR_
// columns are NULL if the statement did not fail. The columns of the times of
// the statement (see StatementTimes) are the same in each row, and are NULL
// for EXPLAIN().
fn (plan Plan) explain_rows(last LastExplain) []Row {
	mut statement_time := new_null_value(.is_double_precision)
	mut plan_time := new_null_value(.is_double_precision)
	mut lock_wait_time := new_null_value(.is_double_precision)
	mut io_wait_time := new_null_value(.is_double_precision)
	mut sleep_time := new_null_value(.is_double_precision)
	if times := last.times {
		statement_time = new_double_precision_value(f64(times.statement_ns) / 1e9)
		plan_time = new_double_precision_value(f64(times.plan_ns) / 1e9)
		lock_wait_time = new_double_precision_value(f64(times.waits.lock_ns) / 1e9)
		io_wait_time = new_double_precision_value(f64(times.waits.io_ns) / 1e9)
		sleep_time = new_double_precision_value(f64(times.waits.sleep_ns) / 1e9)
	}

	mut rows := []Row{}
	for step in plan.plan_steps() {
		mut actual_rows := new_null_value(.is_bigint)
		mut actual_loops := new_null_value(.is_bigint)
		mut actual_time := new_null_value(.is_double_precision)
		mut actual_wait_time := new_null_value(.is_double_precision)
		mut actual_cost := new_null_value(.is_double_precision)
		mut estimate_error := new_null_value(.is_double_precision)
		mut work := map[string]Value{}
		for name in work_column_names {
			work[name] = new_null_value(.is_bigint)
		}
		if step.stats.loops > 0 {
			w := step.stats.work
			for i, value in [w.rows_read, w.pages_read, w.evaluations, w.hash_probes,
				w.allocated_bytes] {
				work[work_column_names[i]] = new_bigint_value(i64(value))
			}
			actual_rows = new_bigint_value(i64(step.stats.rows))
			actual_loops = new_bigint_value(i64(step.stats.loops))
			self_ns := if step.stats.time_ns > step.stats.nested_ns {
				step.stats.time_ns - step.stats.nested_ns
			} else {
				0
			}
			actual_time = new_double_precision_value(f64(self_ns) / 1e9)
			actual_wait_time = new_double_precision_value(f64(step.stats.wait_ns) / 1e9)
			actual_cost = new_double_precision_value(last.weights.cost(step.operator, step.stats))
			estimate_error = step.estimate_error()
		}
		// Locals, because -autofree does not free a call result that is an
		// argument.
		estimate_text := step.estimate_text(last.weights)
		description := step.description + estimate_text
		optimizations := step_optimizations(step, plan.kept)
		optimizations_value := optional_varchar(optimizations)
		// -autofree does not free optimizations (it seems to think that the
		// value borrows it, but the value has a copy). If V frees it later,
		// this is a double free, which the leak test finds.
		$if autofree {
			unsafe { optimizations.free() }
		}
		mut values := {
			'STEP':             new_integer_value(step.step)
			'OPERATOR':         new_varchar_value(step.operator)
			'INPUT_1':          optional_step(step.input_1)
			'INPUT_2':          optional_step(step.input_2)
			'JOIN_TYPE':        optional_varchar(step.join_type)
			'OBJECT_NAME':      optional_varchar(step.object_name)
			'PREDICATE':        optional_varchar(step.predicate)
			'BLOCKING':         new_boolean_value(step.blocking)
			'DESCRIPTION':      new_varchar_value(description)
			'ESTIMATED_ROWS':   step.estimate.value()
			'ESTIMATE_SOURCE':  step.estimate.source()
			'ESTIMATE_ERROR':   estimate_error
			'OPTIMIZATIONS':    optimizations_value
			'ACTUAL_ROWS':      actual_rows
			'ACTUAL_LOOPS':     actual_loops
			'ACTUAL_TIME':      actual_time
			'ACTUAL_WAIT_TIME': actual_wait_time
			'ACTUAL_COST':      actual_cost
			'STATEMENT_TIME':   statement_time
			'PLAN_TIME':        plan_time
			'LOCK_WAIT_TIME':   lock_wait_time
			'IO_WAIT_TIME':     io_wait_time
			'SLEEP_TIME':       sleep_time
			'ERROR_CODE':       optional_varchar(last.error_code)
			'ERROR_MESSAGE':    optional_varchar(last.error_message)
		}
		for name, value in work {
			values[name] = value
		}
		for name, value in step.estimated_values(last.weights) {
			values[name] = value
		}
		rows << new_row(values)
	}

	return rows
}

// estimated_values are the ESTIMATED_ columns of a step, other than
// ESTIMATED_ROWS. The work and cost are for all of the loops of the step, like
// the ACTUAL_ columns. Each is NULL when vsql does not know it (see
// estimate_work).
fn (step PlanStep) estimated_values(weights CostWeights) map[string]Value {
	mut values := {
		'ESTIMATED_LOOPS':       new_null_value(.is_bigint)
		'ESTIMATED_ROWS_READ':   new_null_value(.is_bigint)
		'ESTIMATED_PAGES_READ':  new_null_value(.is_bigint)
		'ESTIMATED_EVALUATIONS': new_null_value(.is_bigint)
		'ESTIMATED_HASH_PROBES': new_null_value(.is_bigint)
		'ESTIMATED_COST':        new_null_value(.is_double_precision)
	}
	loops := step.estimated_loops or { return values }
	values['ESTIMATED_LOOPS'] = rounded_bigint(loops)
	work := step.total_estimated_work() or { return values }
	values['ESTIMATED_ROWS_READ'] = rounded_bigint(work.rows_read)
	values['ESTIMATED_PAGES_READ'] = rounded_bigint(work.pages_read)
	values['ESTIMATED_EVALUATIONS'] = rounded_bigint(work.evaluations)
	values['ESTIMATED_HASH_PROBES'] = rounded_bigint(work.hash_probes)
	if cost := step.estimated_cost(weights) {
		values['ESTIMATED_COST'] = new_double_precision_value(cost)
	}

	return values
}

// total_estimated_work is the estimated work of a step in all of its loops.
// There is no work without an estimate of the rows (see estimate_work).
fn (step PlanStep) total_estimated_work() ?EstimatedWork {
	loops := step.estimated_loops?
	w := step.estimated_work?
	return EstimatedWork{
		rows_read:   w.rows_read * loops
		pages_read:  w.pages_read * loops
		evaluations: w.evaluations * loops
		hash_probes: w.hash_probes * loops
	}
}

// estimated_cost is the ESTIMATED_COST of a step, in all of its loops.
fn (step PlanStep) estimated_cost(weights CostWeights) ?f64 {
	loops := step.estimated_loops?
	work := step.total_estimated_work()?
	return weights.work_cost(step.operator, step.estimate.rows? * loops, loops, work)
}

// rounded_bigint is an estimate rounded to a BIGINT.
fn rounded_bigint(n f64) Value {
	return new_bigint_value(i64(math.round(n)))
}

// cost_weights are the weights of the current catalog, for the ESTIMATED_COST
// of EXPLAIN() and the EXPLAIN statement.
fn (mut conn Connection) cost_weights() !CostWeights {
	return conn.catalog().storage.cost_weights()!.weights()
}

// estimate_text is the estimate of a step, for its DESCRIPTION. It is empty
// when the estimate does not use the statistics of a table, such as for
// VALUES. The rows are "guessed" when a part of them is a guess
// (see ESTIMATE_SOURCE).
fn (step PlanStep) estimate_text(weights CostWeights) string {
	rows := step.estimate.rows or { return '' }
	if !step.estimate.uses_statistics {
		return ''
	}
	mut text := if step.estimate.guessed { ' (guessed ' } else { ' (estimated ' }
	n := i64(math.round(rows))
	text += if n == 1 { '1 row' } else { '${n} rows' }
	if loops := step.estimated_loops {
		if loops != 1 {
			loops_text := '${i64(math.round(loops))} loops'
			text = append_string(text, ' in each of ', loops_text)
		}
	}
	if cost := step.estimated_cost(weights) {
		cost_text := '${cost:.1f}'
		text = append_string(text, ', cost ', cost_text)
	}

	return text + ')'
}

// estimate_error is the ESTIMATE_ERROR of a step that ran: how many times more
// or fewer rows each loop gave than ESTIMATED_ROWS. Each is at least 1, so
// that a step without rows does not divide by 0. It is NULL without an
// estimate.
fn (step PlanStep) estimate_error() Value {
	rows := step.estimate.rows or { return new_null_value(.is_double_precision) }
	estimated := math.max(rows, 1)
	actual := math.max(f64(step.stats.rows) / f64(step.stats.loops), 1)

	return new_double_precision_value(math.max(estimated / actual, actual / estimated))
}

// step_optimizations are the codes of the optimizations of step, sorted and
// separated by ", " (see query_optimizations.v). A step of a plan that vsql
// kept (see Plan.kept) also has the code of a kept plan.
fn step_optimizations(step PlanStep, kept bool) string {
	mut codes := step.optimizations.clone()
	if kept {
		codes << optimization_kept_plan
	}
	codes.sort()

	return codes.join(', ')
}

fn optional_step(step int) Value {
	return if step == 0 { new_null_value(.is_integer) } else { new_integer_value(step) }
}

fn optional_varchar(s string) Value {
	return if s == '' { new_null_value(.is_varchar) } else { new_varchar_value(s) }
}
