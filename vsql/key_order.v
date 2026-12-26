// key_order.v lets an ORDER BY use the order of the PRIMARY KEY or an index. If
// vsql reads the rows in that order already, it does not sort them.

module vsql

// Each function in key_order.v is manualfree. vsql makes a plan one time for
// each statement. The operations of the plan share values (tables, columns and
// expressions) with the syntax tree and with each other, without copies. Thus
// -autofree frees these values two times. For now, these functions leak memory
// with -autofree.

// A KeyOrderColumn is a column of a key (the PRIMARY KEY or an index), in the
// order that the rows are read in.
struct KeyOrderColumn {
	name string
	desc bool
}

// use_key_order is true when the rows of plan are already in the order of the
// sort keys, so vsql does not have to sort them. If the plan reads the full
// table, and an index has the order, use_key_order changes the plan to read
// the index.
//
// The rows are in the order of a key when each sort key:
//
// - Is a column of the table.
// - Is in the same position as in the columns of the key.
// - Has the same direction as its column in the key (a PRIMARY KEY is always
//   ASC).
//
// The rows can also be in the reverse order of the key, when each sort key
// has the other direction. Then vsql reads the key in reverse order (see
// PageIterator.prev).
//
// A column of the key that the WHERE clause compares with = has the same value
// in each row. Thus the sort keys can skip it, or it can be a sort key in
// either direction.
//
// The default <null ordering> is implementation-defined. In vsql, a NULL is
// before all other values, as in an index: NULLS FIRST for ASC and NULLS LAST
// for DESC. Thus a sort key with the other <null ordering> is not in the order
// of the key. In the reverse order of the key, the NULLs are at the other end.
// That is the default <null ordering> of the other direction.
//
// The order of peers (rows that are equal for each sort key) is
// implementation-dependent. Here it is the order (or the reverse order) of the
// remaining columns of the key (and then the row).
//
// ISO/IEC 9075-2:2023, 10.10, <sort specification list>, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 10.10, <sort specification list>, General Rules, 1.c and 1.i
@[manualfree]
fn use_key_order(mut plan Plan, order []SortSpecification, result_columns map[string][]ValueExpression, params map[string]Value, mut conn Connection) bool {
	// The plan must read the rows of only one table or join them, and the
	// sort must get the rows (not groups). A query specification always has an
	// operation that reads its rows, so operations[0] exists.
	// Indexes, and not a slice, because a slice of the operations keeps the
	// list from freeing the buffers that it outgrows.
	for i in 1 .. plan.operations.len {
		if plan.operations[i] !is WhereOperation && plan.operations[i] !is DistinctOperation {
			return false
		}
	}

	first := plan.first_operation()
	if first is JoinOperation {
		return use_join_key_order(first, order, result_columns, conn)
	}

	read := key_order_read(mut plan) or { return false }
	table := read.table
	key := read.key

	// The function is manualfree, so it frees the names.
	mut columns := []string{}
	defer {
		$if autofree {
			unsafe { columns.free() }
		}
	}
	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i_spec in 0 .. order.len {
		spec := unsafe { &order[i_spec] }
		columns << sort_key_column(spec, *table, result_columns, conn) or { return false }
	}

	// Each kind of key has its own code (see key_order_optimization), which can
	// be off.
	if k := key {
		// A local, because -autofree does not free a call result that is an
		// argument.
		code := key_operation_order_optimization(k)
		is_enabled := conn.optimization_enabled(code)
		// The function is manualfree.
		unsafe { free_unfreed_string(code) }
		if !is_enabled {
			return false
		}
		order_columns := k.order_columns()
		equal_columns := k.equal_columns()
		direction := key_order_direction(order, columns, order_columns, equal_columns)
		$if autofree {
			// free also frees each element.
			unsafe {
				order_columns.free()
				equal_columns.free()
			}
		}
		reverse := direction or { return false }
		set_key_order_reverse(mut plan, reverse)
		return true
	}

	if conn.optimization_enabled(optimization_primary_key_order) {
		// Locals, because -autofree does not free a call result (or the
		// result of map) that is an argument.
		key_columns := table.key_columns()
		mut key_order_columns := []KeyOrderColumn{cap: key_columns.len}
		for i in 0 .. key_columns.len {
			key_order_columns << KeyOrderColumn{key_columns[i].clone(), false}
		}
		// The function is manualfree.
		key_reverse := key_order_direction(order, columns, key_order_columns, []int{})
		$if autofree {
			// free also frees each element.
			unsafe {
				key_columns.free()
				key_order_columns.free()
			}
		}
		if reverse := key_reverse {
			set_key_order_reverse(mut plan, reverse)
			return true
		}
	}
	if !conn.optimization_enabled(optimization_index_order) {
		return false
	}

	catalog := conn.catalog_for(table.name)
	// An index that vsql cannot read is not used (the statement then fails
	// when it reads the table).
	// A local, because the function is manualfree, so it frees the indexes.
	indexes := catalog.storage.table_indexes(table.id) or {
		drop_error(err)
		[]Index{}
	}
	defer {
		drop_indexes(&indexes)
	}
	// A pointer to each index, because V copies the element of a for-in
	// loop, and does not free the copy in a manualfree function.
	for i_index in 0 .. indexes.len {
		index := unsafe { &indexes[i_index] }
		// Copies of the names, because free also frees each element.
		mut index_columns := []KeyOrderColumn{cap: index.columns.len}
		for i in 0 .. index.columns.len {
			index_columns << KeyOrderColumn{index.columns[i].name.clone(), index.columns[i].desc}
		}
		index_reverse := key_order_direction(order, columns, index_columns, []int{})
		$if autofree {
			unsafe { index_columns.free() }
		}
		if reverse := index_reverse {
			mut operation := new_index_operation(table, *index, [], params, conn)
			operation.reverse = reverse
			// The operation has its own copy of table, which is in the
			// operation that it replaces.
			free_operation(&plan.operations[0])
			plan.operations[0] = operation
			// The index is read for its order, so Q202-02 did not choose a scan
			// (see best_key_operation). Its code must not show on this step.
			// In place, because the plan owns the array (see Plan.free_owned).
			// A mut loop, because -autofree copies an array that is read from a
			// map, and does not free the copy.
			for k, mut codes in plan.optimizations {
				if k == 0 {
					i := codes.index(optimization_scan_instead_of_index)
					if i >= 0 {
						// With -autofree, delete also frees the plan's copy of the code
						// (see add_optimization).
						codes.delete(i)
					}
				}
			}
			return true
		}
	}

	return false
}

// key_order_direction is false when the order of key_columns is the order of
// the sort keys (see is_key_order). It is true when the reverse order of
// key_columns is the order of the sort keys. It is none for neither.
fn key_order_direction(order []SortSpecification, columns []string, key_columns []KeyOrderColumn, equal_columns []int) ?bool {
	if is_key_order(order, columns, key_columns, equal_columns, false) {
		return false
	}
	if is_key_order(order, columns, key_columns, equal_columns, true) {
		return true
	}

	return none
}

// set_key_order_reverse sets the operation that reads the rows (see
// key_order_read) to read them in the reverse order of its key, or not.
fn set_key_order_reverse(mut plan Plan, reverse bool) {
	mut operation := &plan.operations[0]
	if mut operation is KeyOperation {
		operation.reverse = reverse
	} else if mut operation is TableOperation {
		operation.reverse = reverse
	}
}

// use_join_key_order is true when the rows of join are in the order of the
// sort keys. A nested loop join and a hash join give all of the joined rows of
// an outer row before the next outer row (see JoinOperation.execute). Thus, the
// rows are in the order of the outer side. If the sort keys are columns of the
// outer side, and the outer side reads them in that order, vsql does not sort
// the rows. vsql does not read the outer side in reverse order for a join.
//
// A FULL join is not in the order of the outer side. The inner rows that did
// not match are after all of the outer rows. This function also does not use a
// RIGHT join, which reads the right side first (see
// JoinOperation.outer_is_right).
fn use_join_key_order(join JoinOperation, order []SortSpecification, result_columns map[string][]ValueExpression, conn &Connection) bool {
	if join.outer_is_right || join.join_type == .full {
		return false
	}

	// The outer side is the left side.
	outer := join.subplans['\$1'] or { return false }
	// The outer side reads its rows first, so operations[0] exists. The
	// operations after the read must keep its order (see use_key_order).
	first := &outer.operations[0]
	keeps_order := outer.operations[1..].all(it is WhereOperation)
	mut table := Table{}
	mut key := ?KeyOperation(none)
	if first is TableOperation {
		if first.table_is_subplan {
			return false
		}
		table = first.table
	} else if first is KeyOperation {
		table = first.table
		key = first
	} else {
		return false
	}

	mut columns := []string{}
	for spec in order {
		columns << sort_key_column(spec, table, result_columns, conn) or { return false }
	}

	// Each kind of key has its own code (see key_order_optimization), which can
	// be off.
	if k := key {
		// A local, as in use_key_order.
		code := key_operation_order_optimization(k)
		order_columns := k.order_columns()
		equal_columns := k.equal_columns()
		return keeps_order && conn.optimization_enabled(code)
			&& is_key_order(order, columns, order_columns, equal_columns, false)
	}

	// Without a key, the table is read in the order of its PRIMARY KEY. vsql
	// does not change the outer plan to read an index, so an index order does
	// not help here.
	if !keeps_order || !conn.optimization_enabled(optimization_primary_key_order) {
		return false
	}
	// Locals, because -autofree does not free a call result or an array literal
	// that is an argument, or a call result that is a receiver.
	key_names := table.key_columns()
	key_columns := key_names.map(KeyOrderColumn{it, false})
	no_constants := []int{}
	return is_key_order(order, columns, key_columns, no_constants, false)
}

// sort_key_column is the name of the column of table that is the sort key, if
// the sort key is only a column reference. If the name is a column of the
// result, it is the expression of that column (see set_result_columns). The
// name cannot be ambiguous, because the compiler already returns an error for
// that.
fn sort_key_column(spec SortSpecification, table Table, result_columns map[string][]ValueExpression, conn &Connection) ?string {
	mut column := value_column_reference(spec.expr)?
	if column.entity_name == '' && column.custom_id == '' {
		if exprs := result_columns[column.sub_entity_name] {
			result_column := value_column_reference(exprs[0])?
			return key_column_name(result_column, table, conn)
		}
	}

	return key_column_name(column, table, conn)
}

// key_column_name is the name of column, if it is a column of table (see
// sort_key_column).
fn key_column_name(column Identifier, table Table, conn &Connection) ?string {
	if column.custom_id != '' || !column.is_column_of_table(conn, table) {
		return none
	}

	return column.sub_entity_name
}

// value_column_reference is the column if the expression is only a column
// reference, such as "a" or "t.a" (see DerivedColumn.column_reference).
fn value_column_reference(expr ValueExpression) ?Identifier {
	return DerivedColumn{
		expr: expr
	}.column_reference()
}

// is_key_order is true when the rows in the order of key_columns are also in
// the order of the sort keys. columns are the columns of the sort keys.
// equal_columns are the positions of the key_columns that have the same value
// in each row. If reverse is true, the rows are in the reverse order of
// key_columns. Then each column has the other direction, and its NULLs are at
// the other end.
fn is_key_order(order []SortSpecification, columns []string, key_columns []KeyOrderColumn, equal_columns []int, reverse bool) bool {
	if key_columns.len == 0 {
		return false
	}

	mut next := 0
	for i, spec in order {
		mut is_equal := false
		for j in equal_columns {
			if key_columns[j].name == columns[i] {
				is_equal = true
			}
		}
		if is_equal {
			continue
		}

		for next < key_columns.len && next in equal_columns {
			next++
		}
		if next >= key_columns.len || key_columns[next].name != columns[i]
			|| (key_columns[next].desc != reverse) == spec.is_asc
			|| spec.nulls_first != spec.is_asc {
			return false
		}
		next++
	}

	return true
}

// order_columns are the columns of the key, in the order that the rows are read
// in.
@[manualfree]
fn (o &KeyOperation) order_columns() []KeyOrderColumn {
	if index := o.index {
		return index.columns.map(KeyOrderColumn{it.name, it.desc})
	}

	return o.table.primary_key.map(KeyOrderColumn{it, false})
}

// equal_columns are the positions of the columns of the key that the WHERE
// clause compares with =. Each row has the same value for these columns. An
// IN list (see key_in_condition) is not one of them, because the rows can
// have each of its values.
@[manualfree]
fn (o &KeyOperation) equal_columns() []int {
	mut columns := []int{}
	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i_condition in 0 .. o.conditions.len {
		condition := unsafe { &o.conditions[i_condition] }
		if condition.op == .equal && condition.values.len == 0 {
			columns << condition.column
		}
	}

	return columns
}

// KeyOrderRead is the table that the first operation of a plan reads, and the
// key operation when it reads the rows of a key.
struct KeyOrderRead {
	// table is borrowed from the operation.
	table &Table
	key   ?&KeyOperation
}

// key_order_read is none when the first operation does not read the rows of a
// table (or reads a subquery). It is a different function from use_key_order,
// so that use_key_order can replace the operation (V does not let a function
// replace a value that it borrowed).
@[manualfree]
fn key_order_read(mut plan Plan) ?KeyOrderRead {
	mut operation := &plan.operations[0]
	if mut operation is TableOperation {
		if operation.table_is_subplan {
			return none
		}
		return KeyOrderRead{
			table: unsafe { &operation.table }
		}
	} else if mut operation is KeyOperation {
		return KeyOrderRead{
			table: unsafe { &operation.table }
			key:   operation
		}
	}

	return none
}

// key_order_optimization is the code of the key order (see use_key_order) of
// the operation that reads the rows. The operation reads an index, or else
// the table in the order of its PRIMARY KEY. A join has the order of its outer
// side (see use_join_key_order). It has a reference, because -autofree
// copies an operation that is an argument, and does not free the copy.
fn key_order_optimization(operation &PlanOperation) string {
	if operation is KeyOperation {
		return key_operation_order_optimization(operation)
	} else if operation is JoinOperation {
		if outer := operation.subplans['\$1'] {
			if outer.operations.len > 0 {
				return key_order_optimization(outer.first_operation())
			}
		}
	}

	return optimization_primary_key_order
}

// key_operation_order_optimization is key_order_optimization for a key.
fn key_operation_order_optimization(k &KeyOperation) string {
	if k.index != none {
		return optimization_index_order
	}
	return optimization_primary_key_order
}
