module vsql

// A JoinDrive runs a join with ORDER BY and FETCH FIRST in the order of the
// sort keys (Q306-01). Then the join makes only the rows that FETCH FIRST
// keeps, and not all of the rows before the sort.
//
// The join (top) reads all of the outer side, and finds the rows of the inner
// table with a lookup. The first sort keys use only the columns of the inner
// table. The other sort keys are the columns of the PRIMARY KEY of the first
// table of the outer side (the driven table). For example:
//
//   SELECT ... FROM x JOIN t ON t.id = x.track_id
//   LEFT JOIN m ON m.path = x.mix_path
//   ORDER BY m.grouping, x.mix_path, x.track_number FETCH FIRST 100 ROWS ONLY
//
// The PRIMARY KEY of x is (mix_path, track_number), and the PRIMARY KEY of m
// is (path). The JoinDrive reads all of m, and sorts its rows by the first
// sort keys (m.grouping). The sort is stable, and it reads the rows of m in
// the order of the PRIMARY KEY of m. Thus, the rows with the same values for
// those sort keys stay in the order of m.path.
//
// For each row of m, the lookup reads the rows of x where x.mix_path = m.path,
// in the order of the PRIMARY KEY of x. The JoinDrive joins them to the other
// tables of the outer side (t), and then to the row of m. Thus, the rows are
// in the order of the sort keys. The JoinDrive stops when it has the rows that
// FETCH FIRST (and OFFSET) keep.
//
// A LEFT join also has the rows of x that have no row of m. Their values for
// the first sort keys are the values for a row of m with only NULLs. The
// JoinDrive stops before a row of m that is not before such a row in the
// order. If it does not have all of the rows then, the join runs again in the
// usual way. Then the sort uses all of the rows.
struct JoinDrive {
mut:
	// order sorts the rows of the inner table by the first sort keys.
	order &OrderOperation
	// lookup reads the rows of the driven table for a row of the inner table.
	// names are the names of the columns of its rows when the driven table has
	// a correlation name.
	lookup &KeyOperation
	names  map[string]string
	// limit is the LimitOperation after the sort. It has the number of rows.
	limit &LimitOperation
}

// join_drive_sample is the number of inner rows after which a JoinDrive
// finds if it is faster than the usual join (see execute_drive).
const join_drive_sample = 64

// execute_drive returns the rows of the join (see JoinDrive), with true. It
// returns false when the join must run in the usual way.
fn (mut o JoinOperation) execute_drive(mut drive JoinDrive) !([]Row, bool) {
	needed := drive.limit.max_rows()!
	mut scan := o.scan_plan or { return []Row{}, false }
	mut outer_plan := o.subplans['\$1'] or { return []Row{}, false }
	if needed == max_int {
		return []Row{}, false
	}

	// Locals, because -autofree does not free a call result that is an argument.
	no_rows := []Row{}
	scanned := scan.execute(no_rows)!
	inner_rows := drive.order.execute(scanned)!
	mut c := Compiler{
		conn:           o.conn
		params:         drive.order.params
		tables:         drive.order.tables
		result_columns: drive.order.result_columns
	}
	mut compiled := []BoundExpr{cap: drive.order.order.len}
	for spec in drive.order.order {
		compiled << spec.expr.compile(mut c)!
	}
	nulls := if o.join_type == .left {
		// A local, because -autofree does not free a struct literal that is an
		// argument.
		null_row := Row{
			data: null_row_data(o.right_columns)
		}
		sort_key_values(mut o.conn, compiled, null_row, o.params)!
	} else {
		[]Value{}
	}

	mut rows := []Row{}
	mut condition := []BoundExpr{cap: 1}
	mut inner_matched := []bool{}
	for i, inner_row in inner_rows {
		o.conn.check_canceled()!

		// A JoinDrive makes each row slower than the usual join. Thus, it
		// checks the first inner rows (join_drive_sample). If they show that
		// it needs more than half of the inner rows, the join runs in the
		// usual way.
		if i == join_drive_sample && rows.len > 0
			&& i64(needed) * i > i64(rows.len) * inner_rows.len / 2 {
			return []Row{}, false
		}
		if o.join_type == .left {
			key := sort_key_values(mut o.conn, compiled, inner_row, o.params)!
			if sort_keys_cmp(o.conn, key, nulls, drive.order.order)! >= 0 {
				return []Row{}, false
			}
		}

		mut driven_rows := drive.lookup.read(inner_row)!
		if drive.names.len > 0 {
			for mut row in driven_rows {
				mut keys := empty_row_keys
				for name in row.data.keys.names {
					keys = keys.with(drive.names[name] or { name })
				}
				row.data = RowData{
					keys:   keys
					values: row.data.values
				}
			}
		}
		// A local, because -autofree does not free the call result of a for-in
		// loop.
		outer_rows := outer_plan.drive_rows(driven_rows)!
		for outer_row in outer_rows {
			// A local, because -autofree does not free an array literal that is an
			// argument.
			candidates := [inner_row]
			rows << o.match_inner_rows(outer_row, candidates, [], mut inner_matched, mut
				condition)!
		}
		if rows.len >= needed {
			return rows, true
		}
	}

	// The rows of the driven table without a row of the inner table are not
	// in rows.
	if o.join_type == .left {
		return []Row{}, false
	}

	return rows, true
}

// sort_key_values are the values of the compiled sort keys for row.
fn sort_key_values(mut conn Connection, compiled []BoundExpr, row Row, params map[string]Value) ![]Value {
	mut values := []Value{cap: compiled.len}
	for e in compiled {
		values << e.eval(mut conn, row, params)!
	}

	return values
}

// drive_rows joins rows (the rows of the driven table) to the other tables of
// the plan, which is the outer side of a JoinDrive.
fn (mut o Plan) drive_rows(rows []Row) ![]Row {
	mut first := &o.operations[0]
	if mut first is JoinOperation {
		mut outer := first.subplans['\$1'] or { return rows.clone() }
		outer_rows := outer.drive_rows(rows)!
		mut after := []PlanOperation{}
		return first.join_rows(outer_rows, []Row{}, mut after, max_int)
	}

	// A copy, because -autofree does not free the result of a function that can
	// return its parameter.
	return rows.clone()
}

// use_join_drive adds a JoinDrive to the join at the start of plan, if it can
// (see join_drive). The plan must then sort the rows of the join, and keep the
// first rows with FETCH FIRST.
//
// The plan of the view or derived table that is the first operation of the
// plan can also be in a different plan. Thus, use_join_drive changes only a
// copy of the join.
fn use_join_drive(mut plan Plan, mut conn Connection) {
	if plan.operations.len < 3 || !conn.optimization_enabled(optimization_join_drive) {
		return
	}
	first := unsafe { plan.operations[0] }
	second := &plan.operations[1]
	third := &plan.operations[2]
	if first is JoinOperation && second is OrderOperation && third is LimitOperation {
		if drive := join_drive(first, second, third, mut conn) {
			plan.operations[0] = &JoinOperation{
				...first
				drive: drive
			}
			free_join_memory(first)
		}
	}
}

// join_drive is the JoinDrive of join, which is before the sort (order) and
// FETCH FIRST (limit). It is none if a JoinDrive cannot be used:
//
// - FETCH FIRST must have a number of rows (not a percentage), without WITH
//   TIES.
// - The join must be an INNER or LEFT join, with a lookup by the PRIMARY KEY
//   of its inner table. The PRIMARY KEY has one column.
// - The outer side is the driven table, or a join of the driven table (its
//   outer side) to another table with a lookup, and so on (see driven_table).
// - A join with common columns (USING or NATURAL) or a JSON_TABLE is not used.
// - The first sort keys use only the columns of the inner table. The other
//   sort keys (ASC) are the first columns of the PRIMARY KEY of the driven
//   table, in order.
// - The lookup of the driven table uses its PRIMARY KEY. The first column of
//   the key must be equal to the PRIMARY KEY of the inner table. Thus, each
//   row of the inner table has its own rows of the driven table.
// It is manualfree, because lookup, driven and base are copies of parts of
// join, which the caller owns.
@[manualfree]
fn join_drive(join JoinOperation, order OrderOperation, limit LimitOperation, mut conn Connection) ?JoinDrive {
	fetch := limit.fetch or { return none }
	lookup := join.lookup or { return none }
	driven, base := driven_table(join) or { return none }
	if fetch.percent || fetch.with_ties || !is_drive_join(join) || join.scan_plan == none
		|| lookup.index != none || lookup.table.primary_key.len != 1
		|| base.primary_key.len == 0 {
		return none
	}
	inner := &Table{
		...join.inner_table
	}
	key_names := lookup.table.columns.map(it.name.sub_entity_name)
	key_position := key_names.index(lookup.table.primary_key[0])
	inner_key := inner.columns[key_position].name.id()
	// The function is manualfree, so the defer frees its own strings. A map has
	// its own copy of a key.
	inner_id := inner.name.id()
	mut inner_tables := map[string]&Table{}
	mut is_used := false
	defer {
		$if autofree {
			unsafe {
				key_names.free()
				inner_key.free()
				inner_id.free()
				free_map(&inner_tables)
				// The fields of inner belong to the join.
				if !is_used {
					free(inner)
				}
			}
		}
	}

	// The first sort keys use only the columns of the inner table.
	inner_tables[inner_id] = inner
	mut prefix := 0
	for i in 0 .. order.order.len {
		// A slice, because it has no copy to free, and the function is
		// manualfree.
		keys := unsafe { order.order[i..i + 1] }
		if !can_push_down_sort_keys(keys, order.params, inner_tables, order.result_columns, false, mut
			conn)
		{
			break
		}
		prefix++
	}
	// A pointer to each element, because V copies the element of a for-in loop,
	// and the function is manualfree.
	for i in 0 .. order.order.len - prefix {
		spec := unsafe { &order.order[prefix + i] }
		if i >= base.primary_key.len || !is_key_sort_key(spec, order, driven, base, i, conn) {
			return none
		}
	}

	if prefix == 0 {
		return none
	}
	driven_lookup := driven_key_operation(join, base, driven.table, inner_tables, mut conn) or {
		return none
	}
	if driven_lookup.index != none || !driven_lookup.compares_first_column(inner_key) {
		old_lookup := PlanOperation(driven_lookup)
		free_operation(&old_lookup)
		return none
	}

	mut names := map[string]string{}
	if driven.table_is_subplan {
		// An index, because the function does not free the copy of a column.
		for i in 0 .. base.columns.len {
			names[base.columns[i].name.id()] = driven.table.columns[i].name.id()
		}
	}

	is_used = true
	return JoinDrive{
		order:  new_order_operation(order.order[..prefix], order.params, conn, order.columns,
			inner_tables, order.result_columns)
		lookup: driven_lookup
		names:  names
		limit:  &LimitOperation{
			...limit
		}
	}
}

// driven_table is the TableOperation that reads the driven table of a
// JoinDrive (see join_drive), and its stored table. It is the first table of
// the outer side of join. A join on the way to it must be an INNER or LEFT join
// with a lookup. The TableOperation reads the stored table, or reads it in its
// subplan with a correlation name.
// It is manualfree, because outer, driven and base are copies of parts of
// join, which the caller owns.
@[manualfree]
fn driven_table(join JoinOperation) ?(TableOperation, Table) {
	mut outer := join.subplans['\$1'] or { return none }
	for outer.operations.len > 0 && outer.operations[0] is JoinOperation {
		outer_join := outer.operations[0] as JoinOperation
		if !is_drive_join(outer_join) || outer_join.lookup == none {
			return none
		}
		outer = outer_join.subplans['\$1'] or { return none }
	}
	if outer.operations.len == 1 && outer.operations[0] is TableOperation {
		driven := outer.operations[0] as TableOperation
		if !driven.table_is_subplan {
			return driven, driven.table
		}
		subplan := driven.subplans[driven.table_name.id()] or { return none }
		if subplan.operations.len == 1 && subplan.operations[0] is TableOperation {
			base := subplan.operations[0] as TableOperation
			if !base.table_is_subplan && base.table.columns.len == driven.table.columns.len {
				return driven, base.table
			}
		}
	}

	return none
}

// driven_key_operation is the lookup of the driven table (see join_drive), which
// has the values of tables.
fn driven_key_operation(join JoinOperation, base Table, driven Table, tables map[string]&Table, mut conn Connection) ?&KeyOperation {
	// Locals, because -autofree does not free a call result that is an argument.
	factors := and_factors(join.specification)
	choice := best_key_operation(factors, base, driven, tables, none, join.params, KeyChoice{
		primary_key: true
	}, mut conn)
	return choice.operation
}

// compares_first_column is true when a condition of the key is that its first
// column is equal to the column with the id.
fn (o &KeyOperation) compares_first_column(id string) bool {
	for i in 0 .. o.conditions.len {
		condition := unsafe { &o.conditions[i] }
		if condition.column == 0 && condition.op == .equal {
			// A local, because -autofree does not free a call result that is an
			// operand.
			value_id := condition.value.column_id()
			if value_id == id {
				return true
			}
		}
	}

	return false
}

// is_key_sort_key is true when spec is the column (ASC) at position i of the
// PRIMARY KEY of the driven table (see join_drive). base is its stored table.
// A name of a column of the result is the column of its select list item.
fn is_key_sort_key(spec SortSpecification, order OrderOperation, driven TableOperation, base Table, i int, conn &Connection) bool {
	mut reference := DerivedColumn{
		expr: spec.expr
	}.column_reference() or { return false }
	if reference.entity_name == '' && reference.custom_id == '' {
		if exprs := order.result_columns[reference.sub_entity_name] {
			reference = DerivedColumn{
				expr: exprs[0]
			}.column_reference() or { return false }
		}
	}
	key_column := base.column(base.primary_key[i]) or { return ignored(err, false) }
	// Locals, because -autofree does not free a call result that is a receiver
	// or an argument.
	keys := base.column_keys()
	key_id := key_column.name.id()
	position := keys.names.index(key_id)

	return spec.is_asc && reference.custom_id == '' && reference.is_column_of_table(conn, driven.table)
		&& driven.table.columns[position].name.sub_entity_name == reference.sub_entity_name
}

// is_drive_join is true when a JoinDrive can use the join (see join_drive),
// without its lookup.
fn is_drive_join(join JoinOperation) bool {
	return join.join_type in [.inner, .left] && !join.outer_is_right && !join.lateral
		&& join.common_columns.len == 0
}
