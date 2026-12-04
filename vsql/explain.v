// explain.v turns a Plan into numbered steps, in the order that they run, for
// the EXPLAIN() table function and the EXPLAIN statement. A step that reads the result of another step names it
// by its number, so a plan with subplans (joins, derived tables, set
// operations) is still a flat list.
module vsql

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
	for operation in p.operations {
		for mut step in operation_steps(operation, last, named, steps.len + 1) {
			step.step = steps.len + 1
			steps << step
			last = step.step
		}
	}

	return last
}

// operation_step is the step of operation, which reads the result of the step
// input. named are the last steps of the subplans, by name.
// operation_steps are the steps of operation. Most operations have one step,
// but a hash join has two (see JoinHashKey). next is the number of the first
// one.
fn operation_steps(operation PlanOperation, input int, named map[string]int, next int) []PlanStep {
	if operation is JoinOperation {
		if operation.lookup == none && operation.hash_keys.len > 0 {
			outer, inner := if operation.join_type == .right {
				named['\$2'], named['\$1']
			} else {
				named['\$1'], named['\$2']
			}
			keys := operation.hash_keys.map(it.inner.pstr(operation.params)).join(', ')
			predicate := operation.specification.pstr(map[string]Value{})
			join_type := operation.join_type.str()
			return [
				PlanStep{
					operator:    'HASH_BUILD'
					input_1:     inner
					predicate:   keys
					blocking:    true
					description: 'Build a hash table of step ${inner} by ${keys}'
				},
				PlanStep{
					operator:    'HASH_JOIN'
					input_1:     outer
					input_2:     next
					join_type:   join_type
					predicate:   predicate
					description: '${join_type} join step ${outer} to the hash table of step ${next}: ${predicate}'
				},
			]
		}
	}
	return [operation_step(operation, input, named)]
}

fn operation_step(operation PlanOperation, input int, named map[string]int) PlanStep {
	of := if input > 0 { ' of step ${input}' } else { '' }
	match operation {
		TableOperation {
			if operation.table_is_subplan {
				from := named[operation.table_name.id()]
				return PlanStep{
					operator:    'SUBPLAN'
					input_1:     from
					object_name: operation.table_name.str()
					description: 'Use the rows of step ${from} as ${short_name(operation.table_name)}'
				}
			}
			return PlanStep{
				operator:    'SCAN'
				object_name: operation.table_name.str()
				description: 'Read all of ${short_name(operation.table_name)}'
			}
		}
		KeyOperation {
			range := operation.conditions.map(it.text).join(' AND ')
			mut step := PlanStep{
				operator:    'PK_RANGE'
				object_name: operation.table.name.str()
				predicate:   range
				description: 'Read ${short_name(operation.table.name)} by its primary key'
			}
			if index := operation.index {
				step.operator = 'INDEX_RANGE'
				step.object_name = index.name.str()
				step.description = 'Read ${short_name(operation.table.name)} by index ${short_name(index.name)}'
			}
			if range != '' {
				step.description += ' where ${range}'
			}
			return step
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
			return PlanStep{
				operator:    'PROJECT'
				input_1:     input
				description: 'Calculate ${column_names(operation.columns())}${if input > 0 {
					' from step ${input}'
				} else {
					''
				}}'
			}
		}
		GroupOperation {
			if operation.group_exprs.len == 0 {
				return PlanStep{
					operator:    'AGGREGATE'
					input_1:     input
					blocking:    true
					description: 'Calculate ${column_names(operation.columns())} for all of the rows${of}'
				}
			}
			by := operation.group_exprs.map(it.str()).join(', ')
			return PlanStep{
				operator:    'HASH_AGGREGATE'
				input_1:     input
				predicate:   by
				blocking:    true
				description: 'Group the rows${of} by ${by} with a hash table, then sort the groups: ${column_names(operation.columns())}'
			}
		}
		OrderOperation {
			return PlanStep{
				operator:    'SORT'
				input_1:     input
				blocking:    true
				description: 'Sort the rows${of} by ${operation.str().all_after('ORDER BY ')}'
			}
		}
		LimitOperation {
			return PlanStep{
				operator:    'LIMIT'
				input_1:     input
				description: 'Keep ${operation.str().trim_left('&')}${of}'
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
			outer, inner := if operation.join_type == .right {
				named['\$2'], named['\$1']
			} else {
				named['\$1'], named['\$2']
			}
			predicate := operation.specification.pstr(map[string]Value{})
			join_type := operation.join_type.str()
			if lookup := operation.lookup {
				return PlanStep{
					operator:    'INDEX_NL_JOIN'
					input_1:     outer
					input_2:     inner
					join_type:   join_type
					object_name: lookup.table.name.str()
					predicate:   predicate
					description: '${join_type} join each row of step ${outer} to the rows of ${short_name(lookup.table.name)} found by ${if index := lookup.index {
						'index ${short_name(index.name)}'
					} else {
						'its primary key'
					}} where ${predicate}'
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
			name := '${operation.op} ${if operation.all { 'ALL' } else { 'DISTINCT' }}'
			return PlanStep{
				operator:    operation.op
				input_1:     left
				input_2:     right
				blocking:    !operation.all
				description: '${name} of step ${left} and step ${right}'
			}
		}
		else {
			text := operation.str().trim_left('&')
			mut from := of
			if input == 0 && named.len > 0 {
				mut inputs := named.values()
				inputs.sort()
				from = ' of steps ${inputs.map(it.str()).join(', ')}'
			}
			return PlanStep{
				operator:    text.all_before(' (').all_before(' =').replace(' ', '_')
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
fn column_names(columns Columns) string {
	return columns.map(if it.name.sub_entity_name != '' {
		requote_identifier(it.name.sub_entity_name)
	} else {
		it.name.str()
	}).join(', ')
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
}

fn (o &ExplainOperation) str() string {
	return 'EXPLAIN (${o.columns()}) = ${o.arg.pstr(o.params)}'
}

fn (o &ExplainOperation) columns() Columns {
	return explain_columns
}

fn (mut o ExplainOperation) execute(_ []Row) ![]Row {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
	}
	sql := o.arg.compile(mut c)!.run(mut o.conn, Row{}, o.params)!
	if sql.is_null {
		return []Row{}
	}
	stmt, _, _, _ := parse_sql(sql.string_value())!
	if stmt !is QueryExpression && stmt !is DeleteStatementSearched
		&& stmt !is UpdateStatementSearched {
		return sqlstate_42601('EXPLAIN can only plan a query, UPDATE or DELETE')
	}
	plan := create_plan(stmt, map[string]Value{}, mut o.conn)!

	return plan.explain_rows()
}

// explain_rows are the rows of the EXPLAIN() table function for the plan, in
// the order of their steps.
fn (plan Plan) explain_rows() []Row {
	mut rows := []Row{}
	for step in plan.plan_steps() {
		rows << new_row({
			'STEP':        new_integer_value(step.step)
			'OPERATOR':    new_varchar_value(step.operator)
			'INPUT_1':     optional_step(step.input_1)
			'INPUT_2':     optional_step(step.input_2)
			'JOIN_TYPE':   optional_varchar(step.join_type)
			'OBJECT_NAME': optional_varchar(step.object_name)
			'PREDICATE':   optional_varchar(step.predicate)
			'BLOCKING':    new_boolean_value(step.blocking)
			'DESCRIPTION': new_varchar_value(step.description)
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
