// key_order.v lets an ORDER BY use the order of the PRIMARY KEY or an index. If
// vsql reads the rows in that order already, it does not sort them.

module vsql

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
fn use_key_order(mut plan Plan, order []SortSpecification, result_columns map[string][]ValueExpression, params map[string]Value, mut conn Connection) bool {
	// The plan must read the rows of only one table or join them, and the
	// sort must get the rows (not groups). A query specification always has an
	// operation that reads its rows, so operations[0] exists.
	for operation in plan.operations[1..] {
		if operation !is WhereOperation && operation !is DistinctOperation {
			return false
		}
	}

	first := plan.operations[0]
	if first is JoinOperation {
		return use_join_key_order(first, order, result_columns, conn)
	}

	read := key_order_read(mut plan) or { return false }
	table := read.table
	key := read.key

	mut columns := []string{}
	for spec in order {
		columns << sort_key_column(spec, table, result_columns, conn) or { return false }
	}

	// Each kind of key has its own code (see key_order_optimization), which can
	// be off.
	if k := key {
		optimization := k.order_optimization()
		if !conn.optimization_enabled(optimization) {
			return false
		}
		reverse := key_order_direction(order, columns, k.order_columns(), k.equal_columns()) or {
			return false
		}
		set_key_order_reverse(mut plan, reverse)
		return true
	}

	if conn.optimization_enabled(optimization_primary_key_order) {
		if reverse := key_order_direction(order, columns, table.key_columns().map(KeyOrderColumn{it, false}),
			[]int{})
		{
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
	for index in catalog.storage.table_indexes(table.id) or { []Index{} } {
		if reverse := key_order_direction(order, columns, index.columns.map(KeyOrderColumn{it.name, it.desc}),
			[]int{})
		{
			mut operation := new_index_operation(table, index, [], params, mut conn)
			operation.reverse = reverse
			plan.operations[0] = operation
			// The index is read for its order, so Q202-02 did not choose a scan
			// (see best_key_operation). Its code must not show on this step.
			if codes := plan.optimizations[0] {
				plan.optimizations[0] = codes.filter(it != optimization_scan_instead_of_index)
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
	first := outer.operations[0]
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
		optimization := k.order_optimization()
		return keeps_order && conn.optimization_enabled(optimization)
			&& is_key_order(order, columns, k.order_columns(), k.equal_columns(), false)
	}

	// Without a key, the table is read in the order of its PRIMARY KEY. vsql
	// does not change the outer plan to read an index, so an index order does
	// not help here.
	return keeps_order && conn.optimization_enabled(optimization_primary_key_order)
		&& is_key_order(order, columns, table.key_columns().map(KeyOrderColumn{it, false}), []int{}, false)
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
			column = value_column_reference(exprs[0])?
		}
	}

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
fn (o &KeyOperation) equal_columns() []int {
	mut columns := []int{}
	for condition in o.conditions {
		if condition.op == .equal && condition.values.len == 0 {
			columns << condition.column
		}
	}

	return columns
}

// KeyOrderRead is the table that the first operation of a plan reads, and the
// key operation when it reads the rows of a key.
struct KeyOrderRead {
	table Table
	key   ?&KeyOperation
}

// key_order_read is none when the first operation does not read the rows of a
// table (or reads a subquery). It is a different function from use_key_order,
// so that use_key_order can replace the operation (V does not let a function
// replace a value that it borrowed).
fn key_order_read(mut plan Plan) ?KeyOrderRead {
	mut operation := &plan.operations[0]
	if mut operation is TableOperation {
		if operation.table_is_subplan {
			return none
		}
		return KeyOrderRead{
			table: operation.table
		}
	} else if mut operation is KeyOperation {
		return KeyOrderRead{
			table: operation.table
			key:   operation
		}
	}

	return none
}

// key_order_optimization is the code of the key order (see use_key_order) of
// the operation that reads the rows. The operation reads an index, or else
// the table in the order of its PRIMARY KEY. A join has the order of its outer
// side (see use_join_key_order).
fn key_order_optimization(operation PlanOperation) string {
	if operation is KeyOperation {
		return operation.order_optimization()
	} else if operation is JoinOperation {
		if outer := operation.subplans['\$1'] {
			if outer.operations.len > 0 {
				return key_order_optimization(outer.operations[0])
			}
		}
	}

	return optimization_primary_key_order
}

// order_optimization is the optimization code for an order that comes from the
// index that the operation reads, or else from the PRIMARY KEY.
fn (o KeyOperation) order_optimization() string {
	return if o.index == none { optimization_primary_key_order } else { optimization_index_order }
}
