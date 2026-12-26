module vsql

import time

// ISO/IEC 9075-2:2023, 7.10, <joined table>
//
// This file contains the joins: INNER JOIN and the outer joins (LEFT, RIGHT and
// FULL).

struct JoinOperation {
	left_columns  Columns
	join_type     JoinType
	right_columns Columns
	specification BooleanValueExpression
	// common_columns are the columns of a named columns join ("USING").
	common_columns []CommonColumn
	params         map[string]Value
	tables         map[string]&Table
	// names are the names of the columns of the rows that lookup reads, when
	// the table has a correlation name (see JoinLookup).
	names map[string]string
	// outer_is_right is true when vsql reads the right side first, and finds
	// the rows of the left side for each of its rows. A RIGHT join always does
	// this. An INNER join does it when it is faster (see create_join_plan).
	outer_is_right bool
	// inner_table is the table of the lookup (see JoinLookup.table), with the
	// names that the query uses. It is empty without a lookup.
	inner_table Table
mut:
	conn &Connection
	// subplans are the plans of the two sides ($1 and $2), by name. The
	// operation borrows them from the subplans of its plan, but has its own
	// copy of the map, which -autofree frees with the operation.
	subplans map[string]&Plan
	// lookup reads the rows of the inner side that can match a row of the
	// outer side. vsql uses it when the inner side is a table with an index (or
	// PRIMARY KEY) that the join condition can use.
	lookup ?&KeyOperation
	// lateral is true when the right side has a JSON_TABLE, which can refer
	// to the left side. vsql then reads the right side again for each row of
	// the left side (see Connection.lateral_rows).
	lateral bool
	// hash_keys are the parts of the join condition that a hash table of the
	// inner rows can use, when there is no lookup (see hash_join.v).
	hash_keys []JoinHashKey
	// scan_plan reads all of the rows of the inner table, when lookup is a
	// PRIMARY KEY lookup. With many outer rows, a hash table of a small inner
	// table is faster than a lookup for each outer row. scan_hash_keys are the
	// hash_keys for it.
	scan_plan      ?&Plan
	scan_hash_keys []JoinHashKey
	// stats are counted when the step runs, see StepStats.
	stats StepStats
	// build_stats are the stats of the HASH_BUILD step of a hash join. Its
	// time is in the nested_ns of stats.
	build_stats StepStats
	// merger makes the rows that match (see RowMerger). null_merger makes a
	// row of the outer side with NULLs for the inner side. full_merger makes a
	// row of the inner side with NULLs for the left side.
	merger      RowMerger
	null_merger RowMerger
	full_merger RowMerger
	// drive runs the join in the order of the sort keys after it (see
	// JoinDrive).
	drive ?JoinDrive
	// fewer_rows_first is true when an INNER join reads the right side first
	// because the estimate of its rows is smaller (see Q305-02).
	fewer_rows_first bool
}

// null_row_data has a NULL value for each column.
fn null_row_data(columns Columns) RowData {
	mut data := RowData{
		values: []Value{cap: columns.len}
	}
	for column in columns {
		data.keys = data.keys.with(column.name.id())
		data.values << new_null_value(column.typ.typ)
	}

	return data
}

fn (o &JoinOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &JoinOperation) connection() &Connection {
	return o.conn
}

// build_step_stats are the stats of the HASH_BUILD step (see build_stats).
fn (o &JoinOperation) build_step_stats() &StepStats {
	return unsafe { &o.build_stats }
}

// join_scan_threshold is the fewest outer rows for which a join with a lookup
// finds if a hash table of the inner table is faster (see
// JoinOperation.scan_plan).
const join_scan_threshold = 256

fn new_join_operation(left_columns Columns, join_type JoinType, right_columns Columns, specification BooleanValueExpression, common_columns []CommonColumn, params map[string]Value, conn &Connection, plan Plan, tables map[string]&Table, lookup ?JoinLookup, lateral bool, outer_is_right bool) &JoinOperation {
	mut names := map[string]string{}
	mut operation := ?&KeyOperation(none)
	mut inner_table := Table{}
	if l := lookup {
		inner_table = l.table
		if l.table.name.id() != l.base_table.name.id() {
			for i, column in l.base_table.columns {
				names[column.name.id()] = l.table.columns[i].name.id()
			}
		}
		operation = l.operation
	}

	outer_columns, inner_columns := if outer_is_right {
		right_columns, left_columns
	} else {
		left_columns, right_columns
	}
	// A lateral right side is read again for each outer row, so it has no
	// hash table.
	keys := if lateral || !conn.optimization_enabled(optimization_hash_join) {
		[]JoinHashKey{}
	} else {
		join_hash_keys(specification, outer_columns, inner_columns, params)
	}

	return &JoinOperation{
		left_columns:   left_columns
		join_type:      join_type
		right_columns:  right_columns
		specification:  specification
		common_columns: common_columns
		params:         params
		tables:         tables
		names:          names
		outer_is_right: outer_is_right
		inner_table:    inner_table
		conn:           conn
		subplans:       plan.subplans.clone()
		lookup:         operation
		lateral:        lateral
		hash_keys:      if operation == none { keys } else { [] }
		scan_hash_keys: if operation == none { [] } else { keys }
	}
}

// A JoinLookup finds the rows of the inner side of a join (the right side, or
// the left side when JoinOperation.outer_is_right) for each row of the outer
// side. It uses the
// PRIMARY KEY or an index of a table (base_table). table has the names that the
// query uses, which are different with a correlation name, such as
// "t AS x (a, b)".
struct JoinLookup {
	base_table Table
	table      Table
	operation  &KeyOperation
}

fn (o &JoinOperation) str() string {
	return '${o.join_type} JOIN ON ${o.specification.pstr(no_params)} (${o.columns()})'
}

// columns are the common columns (if any), then the other columns of each side.
// A column of the side that an outer join does not preserve can be NULL (both
// sides of a FULL join). A NOT NULL column of the preserved side stays NOT
// NULL. The standard lets each implementation decide this rule (without T101,
// all columns of an outer join are possibly nullable).
//
// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 8, 10.i, 13 and 14
fn (o &JoinOperation) columns() Columns {
	mut hidden := map[string]bool{}
	mut columns := []Column{}
	for common in o.common_columns {
		columns << common.column
		hidden[common.left.name.id()] = true
		hidden[common.right.name.id()] = true
	}

	left_columns := if o.join_type in [.right, .full] {
		possibly_nullable_columns(o.left_columns)
	} else {
		o.left_columns
	}
	right_columns := if o.join_type in [.left, .full] {
		possibly_nullable_columns(o.right_columns)
	} else {
		o.right_columns
	}
	for column in left_columns {
		if column.name.id() !in hidden {
			columns << column
		}
	}
	for column in right_columns {
		if column.name.id() !in hidden {
			columns << column
		}
	}

	return columns
}

// possibly_nullable_columns are the same columns, without their NOT NULL.
fn possibly_nullable_columns(columns Columns) Columns {
	mut nullable := []Column{}
	for column in columns {
		nullable << Column{
			...column
			not_null: false
		}
	}

	return nullable
}

// execute joins the rows of the two sides. A LEFT join also keeps the rows of
// the left side that did not match, with NULLs for the right side. A RIGHT
// join does the same for the right side, and a FULL join for the two sides.
//
// ISO/IEC 9075-2:2023, 7.10, <joined table>, General Rules, 3-5
//
// The rows are in the order of the outer side (the left side, or the right side
// when outer_is_right), then the inner side. vsql compares each row of the outer
// side with all of the rows of the inner side. If there is a lookup, it
// compares only with the rows that lookup finds. It still applies all of the
// join condition to these rows. The rows of the right side of a FULL join that
// did not match are last, in the order that vsql read them.
fn (mut o JoinOperation) execute(_ []Row) ![]Row {
	mut after := []PlanOperation{}
	return o.execute_limited(mut after, max_int)
}

// execute_limited joins the rows. It sends the joined rows of each outer row
// through the operations in after (the WHERE and the select list after the
// join, see Plan.execute_rows), and stops when it has max_rows rows. Thus, a
// FETCH FIRST of a join does not join all of the rows.
fn (mut o JoinOperation) execute_limited(mut after []PlanOperation, max_rows int) ![]Row {
	if mut drive := o.drive {
		if after.len == 0 && o.conn.optimization_enabled(optimization_join_drive) {
			rows, done := o.execute_drive(mut drive)!
			if done {
				return rows
			}
		}
	}

	outer, inner := if o.outer_is_right { '\$2', '\$1' } else { '\$1', '\$2' }
	// The steps of the two sides, the lookup and the steps in after run in
	// this step, so their time is in nested_ns (see StepStats).
	mut outer_plan := o.subplans[outer] or { &Plan{} }
	outer_rows := outer_plan.execute_nested(mut o.stats)!
	mut all_inner_rows := []Row{}
	if o.lookup == none && !o.lateral {
		mut inner_plan := o.subplans[inner] or { &Plan{} }
		all_inner_rows = inner_plan.execute_nested(mut o.stats)!
	}

	return o.join_rows(outer_rows, all_inner_rows, mut after, max_rows)
}

// join_rows joins outer_rows (the rows of the outer side) to the rows of the
// inner side. all_inner_rows are the rows of the inner side when there is no
// lookup.
fn (mut o JoinOperation) join_rows(outer_rows []Row, all_inner_rows_ []Row, mut after []PlanOperation, max_rows int) ![]Row {
	mut all_inner_rows := unsafe { all_inner_rows_ }
	inner_columns := if o.outer_is_right { o.left_columns } else { o.right_columns }
	// A row of an outer join without a match has NULLs for the inner side.
	inner_nulls := if o.join_type == .inner { RowData{} } else { null_row_data(inner_columns) }
	for mut step in after {
		step.step_stats().loops++
	}

	// A table with fewer rows than the outer rows is read and hashed, instead
	// of a lookup for each outer row. If it has more rows, vsql stops reading
	// it, and uses the lookup.
	mut hash_keys := unsafe { o.hash_keys }
	mut use_lookup := o.lookup != none
	// scanned is in the scope of the function, because all_inner_rows can
	// borrow it, and -autofree frees it at the end of its scope.
	mut scanned := []Row{}
	if mut scan := o.scan_plan {
		if use_lookup && o.scan_hash_keys.len > 0 && outer_rows.len >= join_scan_threshold {
			scan.set_row_limit(outer_rows.len)
			scanned = scan.execute([]Row{})!
			scan.set_row_limit(0)
			if scanned.len < outer_rows.len {
				all_inner_rows = unsafe { scanned }
				hash_keys = unsafe { o.scan_hash_keys }
				use_lookup = false
			}
		}
	}

	// ISO/IEC 9075-2:2023, 7.10, <joined table>, General Rules, 6.a
	mut c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}
	// The compiled values do not keep the nodes of the coalesced columns.
	boxes_mark := c.conn.plan_boxes.len
	mut common := []BoundExpr{cap: o.common_columns.len}
	// An index and a local, because -autofree does not free a call result
	// that is a receiver.
	for i in 0 .. o.common_columns.len {
		value := o.common_columns[i].value(mut c.conn)
		common << value.compile(mut c)!
	}
	c.conn.free_plan_boxes(boxes_mark)

	mut rows := []Row{}
	mut condition := []BoundExpr{cap: 1}
	// inner_matched is only for a FULL join, which never has a lookup, so the
	// inner rows are always all_inner_rows.
	mut inner_matched := []bool{len: all_inner_rows.len}
	// The hash table is a local, and not an option, so that -autofree frees
	// it.
	mut hash_table := HashTable{}
	mut has_hash_table := false
	if !use_lookup && hash_keys.len > 0 {
		// The hash table is of the side with fewer rows. The time of
		// HASH_BUILD is in the time of this step too, as the time of a step
		// that it runs.
		start := time.sys_mono_now()
		previous := o.conn.enter_step(&o.build_stats)
		hashed := if outer_rows.len < all_inner_rows.len {
			has_hash_table = o.build_outer_hash_table(mut hash_table, hash_keys, outer_rows, all_inner_rows) or { ignored(err, false) }
			outer_rows.len
		} else {
			has_hash_table = o.build_hash_table(mut hash_table, hash_keys, all_inner_rows) or { ignored(err, false) }
			all_inner_rows.len
		}
		o.conn.leave_step(previous)
		o.stats.nested_ns += o.build_stats.add(hashed, start) - start
	}
	for outer_index, outer_row in outer_rows {
		if rows.len >= max_rows {
			return rows
		}
		o.conn.check_canceled()!

		mut indexes := []int{}
		mut inner_rows := []Row{}
		mut hashed := false
		if has_hash_table {
			if hash_table.by_outer {
				if !hash_table.unhashed[outer_index] {
					hashed = true
					// The hash table keeps its list, so this is a copy.
					indexes = hash_table.per_outer[outer_index].clone()
					inner_rows = indexes.map(all_inner_rows[it])
				}
			} else if value := join_hash_row(mut o.conn, outer_row, hash_table.outer, o.params) {
				hashed = true
				if value.ok {
					o.conn.add_hash_probe()
					indexes = hash_table.rows.indexes(value.hash)
					inner_rows = indexes.map(all_inner_rows[it])
				}
			} else {
				// The row is joined without the hash table. V never frees an
				// error (https://github.com/vlang/v/issues/33843).
				drop_error(err)
			}
		}
		// all_inner_rows is passed to match_inner_rows directly. If inner_rows
		// was set to all_inner_rows, it would be freed at the end of this loop.
		mut all := false
		if !hashed {
			// A lateral right side is read again for each outer row (see
			// inner_rows).
			if use_lookup || o.lateral {
				inner_rows = o.inner_rows(outer_row, all_inner_rows)!
			} else {
				all = true
			}
		} else if inner_rows.len == 0 && o.join_type == .inner {
			// The hash table found no inner rows, so the outer row has no
			// joined rows.
			continue
		}
		mut matches := if all {
			o.match_inner_rows(outer_row, all_inner_rows, indexes, mut inner_matched, mut
				condition)!
		} else {
			o.match_inner_rows(outer_row, inner_rows, indexes, mut inner_matched, mut
				condition)!
		}

		if matches.len == 0 && o.join_type != .inner {
			matches << Row{
				data: o.null_merger.merge(outer_row.data, inner_nulls)
			}
		}

		// A local, because -autofree does not free a call result that is
		// appended.
		finished := o.finish_rows(mut matches, mut after, common)!
		rows << finished
	}

	// ISO/IEC 9075-2:2023, 7.10, <joined table>, General Rules, 5.d
	if o.join_type == .full {
		mut unmatched := []Row{}
		left_nulls := null_row_data(o.left_columns)
		for i, inner_row in all_inner_rows {
			if !inner_matched[i] {
				unmatched << Row{
					data: o.full_merger.merge(left_nulls, inner_row.data)
				}
			}
		}
		// A local, because -autofree does not free a call result that is
		// appended.
		finished := o.finish_rows(mut unmatched, mut after, common)!
		rows << finished
	}

	return rows
}

// finish_rows sets the common columns of a named columns join (common is their
// compiled values) of the joined rows, and sends them through after.
fn (mut o JoinOperation) finish_rows(mut rows []Row, mut after []PlanOperation, common []BoundExpr) ![]Row {
	if rows.len == 0 {
		return rows
	}

	// Locals, because -autofree does not free a call result that is an
	// argument. set makes its own copy of the value.
	for i in 0 .. o.common_columns.len {
		key := o.common_columns[i].column.name.id()
		for mut row in rows {
			value := common[i].eval(mut o.conn, row, o.params)!
			row.data.set(key, value)
		}
	}

	if after.len == 0 {
		return rows
	}

	// result starts with the rows of the first operation, and not with rows,
	// so that -autofree frees each result that the next operation replaces.
	// It cannot free a variable that starts as a copy of a mut parameter.
	mut start := time.sys_mono_now()
	first := start
	mut result := []Row{}
	for i in 0 .. after.len {
		previous := o.conn.enter_step(after[i].step_stats())
		result = execute_after(mut after[i], i == 0, rows, result) or {
			o.conn.leave_step(previous)
			after[i].step_stats().add_batch(0, start)
			return err
		}
		o.conn.leave_step(previous)
		start = after[i].step_stats().add_batch(result.len, start)
	}
	o.stats.nested_ns += start - first

	return result
}

// execute_after executes one of the operations after a join. The first one
// reads the rows of the join, and each other one reads the result of the
// operation before it.
fn execute_after(mut operation PlanOperation, is_first bool, rows []Row, result []Row) ![]Row {
	return if is_first { operation.execute(rows)! } else { operation.execute(result)! }
}

// match_inner_rows joins outer_row with each of inner_rows, and returns the
// rows that match the join condition. inner_matched is set for each one that
// matches (for a FULL join).
fn (mut o JoinOperation) match_inner_rows(outer_row Row, inner_rows []Row, indexes []int, mut inner_matched []bool, mut condition []BoundExpr) ![]Row {
	mut rows := []Row{}
	// An index, because -autofree copies each row of a for loop and does not
	// free the copies.
	for i in 0 .. inner_rows.len {
		mut row := Row{
			data: o.merger.merge(outer_row.data, inner_rows[i].data)
		}

		if eval_as_bool(mut o.conn, row, o.specification, o.params, o.tables, mut condition)! {
			rows << row
			if o.join_type == .full {
				inner_matched[if indexes.len > 0 { indexes[i] } else { i }] = true
			}
		}
	}

	return rows
}

// inner_rows are the rows of the inner side that might match outer_row, which
// is all of them without a lookup.
fn (mut o JoinOperation) inner_rows(outer_row Row, all_inner_rows []Row) ![]Row {
	if o.lateral {
		o.conn.lateral_rows << outer_row
		defer {
			o.conn.lateral_rows.pop()
		}
		mut inner_plan := o.subplans['\$2'] or { &Plan{} }
		return inner_plan.execute_nested(mut o.stats)!
	}

	mut lookup := o.lookup or { return all_inner_rows }
	// The loop of the lookup is also counted when it fails.
	start := time.sys_mono_now()
	mut found := 0
	previous := o.conn.enter_step(lookup.step_stats())
	defer {
		o.conn.leave_step(previous)
		o.stats.nested_ns += lookup.step_stats().add(found, start) - start
	}
	mut rows := lookup.read(outer_row)!
	found = rows.len
	if o.names.len == 0 {
		return rows
	}

	for mut row in rows {
		mut keys := empty_row_keys
		for i in 0 .. row.data.keys.names.len {
			name := row.data.keys.names[i]
			keys = keys.with(o.names[name] or { name })
		}
		row.data = RowData{
			keys:   keys
			values: row.data.values
		}
	}

	return rows
}

// A CommonColumn is a column of the result of a named columns join, the
// coalesced pair of the columns with that name on each side.
struct CommonColumn {
	column Column
	left   Column
	right  Column
}

// CommonColumnsBox holds columns, so that drop_common_columns can free them.
struct CommonColumnsBox {
	columns []CommonColumn
}

// value is the coalesced column. conn owns its nodes (see plan_ref).
@[manualfree]
fn (c CommonColumn) value(mut conn Connection) ValueExpression {
	left := column_derived_column(mut conn, c.left)
	right := column_derived_column(mut conn, c.right)
	// The function is manualfree, so it frees the names that it does not use.
	$if autofree {
		drop_identifier(&left.as_clause)
		drop_identifier(&right.as_clause)
	}
	return ValueExpression(CommonValueExpression(DatetimePrimary(ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(CaseExpression(CaseExpressionCoalesce{[
		left.expr,
		right.expr,
	]}))))))
}

// equality is the condition that the two columns are equal. conn owns its
// nodes (see plan_ref).
fn (c CommonColumn) equality(mut conn Connection) BooleanTest {
	primary := conn.plan_ref(BooleanPrimary(Predicate(ComparisonPredicate{RowValueConstructorPredicand(BooleanPredicand(NonparenthesizedValueExpressionPrimary(conn.plan_ref(c.left.name)))), ComparisonOperator.equal, RowValueConstructorPredicand(BooleanPredicand(NonparenthesizedValueExpressionPrimary(conn.plan_ref(c.right.name))))})))
	return new_boolean_test(primary, false, none, false)
}

// new_common_columns finds the columns of a named columns join (or a NATURAL
// join). They are always in the order of the left side, not the order of the
// list. A column is known not null when the join cannot make a NULL for it. In
// a matched row, the two sides are equal (so not NULL). Thus, it depends only
// on the side that the join keeps for a row that did not match (the two sides
// of a FULL join). This is the same for NATURAL, but there the column is not
// "readily" known not null.
//
// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 10.c, 10.e, 10.f, 13.b and 14.c
fn new_common_columns(names []Identifier, join_type JoinType, left_columns Columns, right_columns Columns, range_variable string) ![]CommonColumn {
	mut seen := map[string]bool{}
	for name in names {
		if name.sub_entity_name in seen {
			return sqlstate_42601('column ${name.sub_entity_name} is specified more than once')
		}
		seen[name.sub_entity_name] = true
		join_column_index(left_columns, name.sub_entity_name)!
		join_column_index(right_columns, name.sub_entity_name)!
	}

	// The capacity, so that the array never grows (-autofree does not free the
	// buffer that it outgrows).
	mut common_columns := []CommonColumn{cap: names.len}
	for left in left_columns {
		name := left.name.sub_entity_name
		if name !in seen {
			continue
		}

		right := join_column(right_columns, name)!
		typ := combine_types(left.typ, right.typ) or {
			return sqlstate_42804('in USING column ${name}', left.typ.str(), right.typ.str())
		}
		common_columns << CommonColumn{
			column: Column{
				name:     Identifier{
					entity_name:     range_variable
					sub_entity_name: name
				}
				typ:      typ
				not_null: match join_type {
					.inner { true }
					.left { left.not_null }
					.right { right.not_null }
					.full { left.not_null && right.not_null }
				}
			}
			left:   left
			right:  right
		}
	}

	return common_columns
}

// join_column is the only column with the name on one side of a named columns
// join.
//
// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 10.c
fn join_column(columns Columns, name string) !Column {
	return columns[join_column_index(columns, name)!]
}

// join_column_index is the index of the column of join_column. It does not
// copy the columns, so it also checks a name without a copy of its column.
fn join_column_index(columns Columns, name string) !int {
	mut found := -1
	for i in 0 .. columns.len {
		if columns[i].name.sub_entity_name == name {
			if found >= 0 {
				return sqlstate_42702(name)
			}
			found = i
		}
	}
	if found < 0 {
		return sqlstate_42703(Identifier{}, name)
	}

	return found
}

// natural_join_columns returns the names of the columns of the left side of a
// NATURAL join that are also on the right side, one time each. A name that is
// on one side more than one time is an error later (see join_column), but only
// when it is on the two sides.
//
// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 10.b
fn natural_join_columns(left_columns Columns, right_columns Columns) []Identifier {
	mut names := []Identifier{}
	mut seen := map[string]bool{}
	for left in left_columns {
		name := left.name.sub_entity_name
		if name !in seen && right_columns.any(it.name.sub_entity_name == name) {
			names << Identifier{
				sub_entity_name: name
			}
		}
		seen[name] = true
	}

	return names
}

// join_equalities returns the join condition of a named columns join, or a
// NATURAL join. Without common columns, it is TRUE (the join is the same as a
// CROSS JOIN).
//
// ISO/IEC 9075-2:2023, 7.10, <joined table>, General Rules, 1.c
fn join_equalities(mut conn Connection, common_columns []CommonColumn) BooleanValueExpression {
	if common_columns.len == 0 {
		// ISO/IEC 9075-2:2023, 7.10, <joined table>, General Rules, 1.c.ii
		return true_condition(conn.plan_ref(true_primary()))
	}

	mut term := BooleanTerm{
		factor: common_columns[0].equality(mut conn)
	}
	// An index, and not a slice. A slice of the array marks its buffer as
	// shared, and then -autofree does not free the elements of the array (see
	// create_join_plan).
	for i in 1 .. common_columns.len {
		term = new_boolean_and(conn.plan_ref(term), common_columns[i].equality(mut conn))
	}

	return BooleanValueExpression{
		term: term
	}
}

fn new_boolean_and(term &BooleanTerm, factor BooleanTest) BooleanTerm {
	return BooleanTerm{term, factor}
}

// join_type is a <join type>, or none if the SQL does not have one (which is
// INNER).
// FULL is flagged with F406.
//
// ISO/IEC 9075-2:2023, 7.10, <joined table>, Syntax Rules, 5
// ISO/IEC 9075-2:2023, 7.10, <joined table>, Conformance Rules, 3
fn (mut p Parser) join_type() ?JoinType {
	join_type := match p.peek() {
		token_inner {
			p.pos++
			return JoinType.inner
		}
		token_left {
			JoinType.left
		}
		token_right {
			JoinType.right
		}
		token_full {
			p.flag('F406')
			JoinType.full
		}
		else {
			return none
		}
	}
	p.pos++
	p.accept(token_outer)

	return join_type
}

// join_specification is a <join specification>: ON and a search condition, or
// USING and column names.
fn (mut p Parser) join_specification() !JoinSpecification {
	if p.accept(token_on) {
		return JoinSpecification(p.search_condition()!)
	}
	p.expect(token_using)!
	p.expect(token_operator_left_paren)!
	columns := p.column_name_list()!
	p.expect(token_operator_right_paren)!

	return JoinSpecification(columns)
}
