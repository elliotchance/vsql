// explain.v turns a Plan into numbered steps, in the order that they run, for
// the EXPLAIN() table function and the EXPLAIN statement. A step that reads the result of another step names it
// by its number, so a plan with subplans (joins, derived tables, set
// operations) is still a flat list.
module vsql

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
	return steps
}

// add_steps adds the steps of p after steps, and returns the number of its last
// step (0 when it has none).
fn (p Plan) add_steps(mut steps []PlanStep) int {
	mut named := map[string]int{}
	for name, subplan in p.subplans {
		named[name] = subplan.add_steps(mut steps)
	}

	mut last := 0
	// Indexes and a local, because -autofree copies each value of a for loop,
	// and does not free a call result in a for loop.
	for i in 0 .. p.operations.len {
		mut new_steps := operation_steps(p.operations[i], last, named, steps.len + 1)
		for j in 0 .. new_steps.len {
			new_steps[j].step = steps.len + 1
			steps << new_steps[j]
			last = new_steps[j].step
		}
		// -autofree does not free new_steps, and steps has copies of its steps.
		$if autofree {
			$if !vsql_arena ? {
				unsafe { new_steps.free() }
			}
		}
	}

	return last
}

// operation_steps are the steps of operation, with their stats. Most
// operations have one step, but a hash join has two (see JoinHashKey). input is
// the step that it reads. named are the last steps of the subplans, by name.
// next is the number of the first step.
fn operation_steps(operation PlanOperation, input int, named map[string]int, next int) []PlanStep {
	if operation is JoinOperation {
		if operation.lookup == none && operation.hash_keys.len > 0 {
			// Two ifs, because -autofree frees the wrong locals in the scopes of a
			// function after a multi-value if (https://github.com/vlang/v/issues/34808).
			is_right := operation.join_type == .right
			outer := if is_right { named['\$2'] } else { named['\$1'] }
			inner := if is_right { named['\$1'] } else { named['\$2'] }
			keys := join_strings(operation.hash_keys.map(it.inner.pstr(operation.params)), ', ')
			predicate := operation.specification.pstr(map[string]Value{})
			join_type := operation.join_type.str()
			return [
				PlanStep{
					operator:    'HASH_BUILD'
					input_1:     inner
					predicate:   keys
					blocking:    true
					description: 'Build a hash table of step ${inner} by ${keys}'
					stats:       operation.build_stats
				},
				PlanStep{
					operator:    'HASH_JOIN'
					input_1:     outer
					input_2:     next
					join_type:   join_type
					predicate:   predicate
					description: '${join_type} join step ${outer} to the hash table of step ${next}: ${predicate}'
					stats:       operation.stats
				},
			]
		}
	}
	mut step := operation_step(operation, input, named)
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
			return PlanStep{
				operator:    'SCAN'
				object_name: name
				description: 'Read all of ${short}'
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
			mut conditions := []string{cap: operation.conditions.len}
			for i in 0 .. operation.conditions.len {
				conditions << operation.conditions[i].text
			}
			range := conditions.join(' AND ')
			table_short := short_name(operation.table.name)
			where := if range != '' { ' where ${range}' } else { '' }
			if index := operation.index {
				index_name := index.name.str()
				index_short := short_name(index.name)
				return PlanStep{
					operator:    'INDEX_RANGE'
					object_name: index_name
					predicate:   range
					description: 'Read ${table_short} by index ${index_short}${where}'
				}
			}
			table_name := operation.table.name.str()
			return PlanStep{
				operator:    'PK_RANGE'
				object_name: table_name
				predicate:   range
				description: 'Read ${table_short} by its primary key${where}'
			}
		}
		WhereOperation {
			predicate := operation.condition.pstr(operation.params)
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
			return PlanStep{
				operator:    'PROJECT'
				input_1:     input
				description: 'Calculate ${names}${from}'
			}
		}
		GroupOperation {
			// The field, because -autofree does not free the copy that
			// columns() returns.
			names := column_names(operation.columns)
			if operation.group_exprs.len == 0 {
				return PlanStep{
					operator:    'AGGREGATE'
					input_1:     input
					blocking:    true
					description: 'Calculate ${names} for all of the rows${of}'
				}
			}
			mut exprs := []string{cap: operation.group_exprs.len}
			for i in 0 .. operation.group_exprs.len {
				exprs << operation.group_exprs[i].str()
			}
			by := exprs.join(', ')
			return PlanStep{
				operator:    'HASH_AGGREGATE'
				input_1:     input
				predicate:   by
				blocking:    true
				description: 'Group the rows${of} by ${by} with a hash table, then sort the groups: ${names}'
			}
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
				description: 'Keep ${limit}${of}'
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
			// Two ifs, because -autofree frees the wrong locals in the scopes of a
			// function after a multi-value if (https://github.com/vlang/v/issues/34808).
			is_right := operation.join_type == .right
			outer := if is_right { named['\$2'] } else { named['\$1'] }
			inner := if is_right { named['\$1'] } else { named['\$2'] }
			predicate := operation.specification.pstr(map[string]Value{})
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
				$if !vsql_arena ? {
					unsafe { full_text.free() }
				}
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
	// A local, because -autofree does not free a struct literal that is a
	// receiver.
	short := Identifier{
		entity_name: name.entity_name
	}
	return short.str()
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
		return 'no columns'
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
	explain_column('ACTUAL_ROWS', .is_bigint),
	explain_column('ACTUAL_LOOPS', .is_bigint),
	explain_column('ACTUAL_TIME_MS', .is_double_precision),
	explain_column('ERROR_CODE', .is_varchar),
	explain_column('ERROR_MESSAGE', .is_varchar),
]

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

fn (o &ExplainOperation) str() string {
	return 'EXPLAIN (${o.columns()}) = ${o.arg.pstr(o.params)}'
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
			$if !vsql_arena ? {
				unsafe { free_compiler(&c) }
			}
		}
		return err
	}
	sql := compiled_expr.eval(mut o.conn, Row{}, o.params) or {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { free_compiler(&c) }
			}
		}
		return err
	}
	$if autofree {
		$if !vsql_arena ? {
			unsafe { free_compiler(&c) }
		}
	}
	if sql.is_null {
		return []Row{}
	}
	parsed := parse_sql(sql.string_value())!
	// The function is manualfree. Only the features are freed, because the
	// plan (which LAST_EXPLAIN keeps) can use the nodes of the statement.
	$if autofree {
		$if !vsql_arena ? {
			for feature in parsed.features {
				unsafe { feature.free() }
			}
			unsafe { free_array_buffer(&parsed.features) }
		}
	}
	stmt := parsed.stmt
	if stmt !is QueryExpression && stmt !is DeleteStatementSearched
		&& stmt !is UpdateStatementSearched {
		return sqlstate_42601('EXPLAIN can only plan a query, UPDATE or DELETE')
	}
	// A local, because -autofree does not always free a map literal that
	// is an argument (as_table_elements leaked it).
	no_params := map[string]Value{}
	plan := create_plan(stmt, no_params, mut o.conn)!
	o.conn.set_last_explain(plan)

	return plan.explain_rows('', '')
}

// A LastExplain is the plan of the rows of VSQL.LAST_EXPLAIN (see
// Connection.set_last_explain). vsql makes the rows only when they are read,
// because they are almost never read.
struct LastExplain {
	plan Plan
mut:
	// error_code and error_message are the SQLSTATE and the message of the
	// error of the statement, when it failed after it planned.
	error_code    string
	error_message string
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
	conn.plan_cache.explain_operations = unsafe { nil }
	$if autofree {
		$if !vsql_arena ? {
			conn.explain_plans << heap_plan(plan)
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
	if is_error_message(err, msg) {
		return msg.clone()
	}
	return msg
}

// free_explain_error frees the error of a statement that failed (see
// PreparedStmt.query), but not the plan, which has a different owner (see
// explain_plans). It is manualfree, so that -autofree does not free the plan of
// the copy.
@[manualfree]
fn free_explain_error(e ?LastExplain) {
	$if autofree {
		$if !vsql_arena ? {
			if last := e {
				unsafe {
					last.error_code.free()
					last.error_message.free()
				}
			}
		}
	}
}

// set_borrowed_last_explain is set_last_explain for a plan that a different
// owner keeps, such as the plan cache (see cached_plan).
fn (mut conn Connection) set_borrowed_last_explain(plan Plan) {
	conn.last_explain = LastExplain{
		plan: plan
	}
	conn.plan_cache.explain_operations = plan.operations.data
	$if autofree {
		$if !vsql_arena ? {
			conn.explain_plans << unsafe { &Plan(nil) }
		}
	}
}

// free_explain_plans frees the plans of set_last_explain when the outermost
// statement ends. A plan can run until then. The plan of last_explain stays,
// because the next statement shows it. drop_connection frees the list.
@[manualfree]
fn (mut conn Connection) free_explain_plans() {
	$if autofree {
		$if !vsql_arena ? {
			mut keep := unsafe { &Plan(nil) }
			if conn.last_explain != none && conn.explain_plans.len > 0 {
				keep = conn.explain_plans.last()
			}
			for plan in conn.explain_plans {
				// Compare the pointers. "plan != keep" compares the plans.
				if !isnil(plan) && voidptr(plan) != voidptr(keep) {
					free_plan(plan)
				}
			}
			conn.explain_plans.clear()
			if !isnil(keep) {
				conn.explain_plans << keep
			}
		}
	}
}

// explain_rows are the rows of the EXPLAIN() table function and
// VSQL.LAST_EXPLAIN for the plan, in the order of their steps. The ACTUAL_
// columns are NULL for a step that did not run (see StepStats), and the ERROR_
// columns are NULL if the statement did not fail (error_code is empty). They
// are strings and not a LastExplain, because a LastExplain{} argument has an
// empty plan that -autofree does not free.
fn (plan Plan) explain_rows(error_code string, error_message string) []Row {
	// The capacity, so that rows never grows (-autofree does not free the
	// buffer that it outgrows).
	steps := plan.plan_steps()
	mut rows := []Row{cap: steps.len}
	for step in steps {
		mut actual_rows := new_null_value(.is_bigint)
		mut actual_loops := new_null_value(.is_bigint)
		mut actual_time := new_null_value(.is_double_precision)
		if step.stats.loops > 0 {
			actual_rows = new_bigint_value(i64(step.stats.rows))
			actual_loops = new_bigint_value(i64(step.stats.loops))
			self_ns := if step.stats.time_ns > step.stats.nested_ns {
				step.stats.time_ns - step.stats.nested_ns
			} else {
				0
			}
			actual_time = new_double_precision_value(f64(self_ns) / 1e6)
		}
		rows << new_row({
			'STEP':           new_integer_value(step.step)
			'OPERATOR':       new_varchar_value(step.operator)
			'INPUT_1':        optional_step(step.input_1)
			'INPUT_2':        optional_step(step.input_2)
			'JOIN_TYPE':      optional_varchar(step.join_type)
			'OBJECT_NAME':    optional_varchar(step.object_name)
			'PREDICATE':      optional_varchar(step.predicate)
			'BLOCKING':       new_boolean_value(step.blocking)
			'DESCRIPTION':    new_varchar_value(step.description)
			'ACTUAL_ROWS':    actual_rows
			'ACTUAL_LOOPS':   actual_loops
			'ACTUAL_TIME_MS': actual_time
			'ERROR_CODE':     optional_varchar(error_code)
			'ERROR_MESSAGE':  optional_varchar(error_message)
		})
	}

	return rows
}

fn optional_step(step int) Value {
	return if step == 0 { new_null_value(.is_integer) } else { new_integer_value(step) }
}

fn optional_varchar(s string) Value {
	return if s == '' { new_null_value(.is_varchar) } else { new_varchar_value(s) }
}
