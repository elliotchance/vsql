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
// A column of the key that the WHERE clause compares with = has the same value
// in each row. Thus the sort keys can skip it, or it can be a sort key in
// either direction.
//
// The default <null ordering> is implementation-defined. In vsql, a NULL is
// before all other values, as in an index: NULLS FIRST for ASC and NULLS LAST
// for DESC. Thus a sort key with the other <null ordering> is not in the order
// of the key. The order of peers (rows that are equal for each sort key) is
// implementation-dependent. Here it is the order of the remaining columns of
// the key (and then the row).
//
// ISO/IEC 9075-2:2023, 10.10, <sort specification list>, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 10.10, <sort specification list>, General Rules, 1.c and 1.i
@[manualfree]
fn use_key_order(mut plan Plan, order []SortSpecification, result_columns map[string][]ValueExpression, params map[string]Value, mut conn Connection) bool {
	// The plan must read the rows of only one table, and the sort must get
	// the rows of the table (not groups). A query specification always has an
	// operation that reads its rows, so operations[0] exists.
	// Indexes, and not a slice, because a slice of the operations keeps the
	// list from freeing the buffers that it outgrows.
	for i in 1 .. plan.operations.len {
		if plan.operations[i] !is WhereOperation && plan.operations[i] !is DistinctOperation {
			return false
		}
	}

	read := key_order_read(mut plan) or { return false }
	table := read.table
	key := read.key

	// The function is manualfree, so it frees the names.
	mut columns := []string{}
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { columns.free() }
			}
		}
	}
	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i_spec in 0 .. order.len {
		spec := unsafe { &order[i_spec] }
		columns << sort_key_column(spec, *table, result_columns, conn) or { return false }
	}

	if k := key {
		return is_operation_key_order(order, columns, k)
	}

	if is_table_key_order(order, columns, *table) {
		return true
	}

	catalog := conn.catalog_for(table.name)
	// The function is manualfree, so it frees the indexes and the columns of
	// each one.
	mut indexes := catalog.storage.table_indexes(table.id)
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { indexes.free() }
			}
		}
	}
	for i in 0 .. indexes.len {
		index := unsafe { &indexes[i] }
		mut index_columns := index.columns.map(KeyOrderColumn{it.name, it.desc})
		found := is_key_order(order, columns, index_columns, []int{})
		$if autofree {
			$if !vsql_arena ? {
				unsafe { index_columns.free() }
			}
		}
		if found {
			// The new operation is made first, because table belongs to the
			// operation that it replaces.
			operation := new_index_operation(*table, *index, [], params, conn)
			free_operation(&plan.operations[0])
			plan.operations[0] = operation
			return true
		}
	}

	return false
}

// sort_key_column is the name of the column of table that is the sort key, if
// the sort key is only a column reference. If the name is a column of the
// result, it is the expression of that column (see set_result_columns). The
// name cannot be ambiguous, because the compiler already returns an error for
// that.
fn sort_key_column(spec SortSpecification, table Table, result_columns map[string][]ValueExpression, conn &Connection) ?string {
	// The name is returned by key_column_name, because -autofree does not
	// free a local when the function returns one of its fields, or the old
	// value of a reassigned local.
	column := value_column_reference(spec.expr)?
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
// reference, such as "a" or "t.a". A column reference is parsed as a
// BooleanValueExpression, and each column of "SELECT *" is a DatetimePrimary
// (see new_expr_operation).
fn value_column_reference(expr ValueExpression) ?Identifier {
	if expr is CommonValueExpression {
		return common_column_reference(expr)
	}

	return DerivedColumn{
		expr: expr
	}.column_reference()
}

// common_column_reference is value_column_reference for a
// CommonValueExpression. Each level is a smartcast in its own function,
// because a cast such as "DatetimePrimary(common)" copies the expression, and
// the functions of key_order.v are manualfree.
fn common_column_reference(common CommonValueExpression) ?Identifier {
	if common is DatetimePrimary {
		return datetime_column_reference(common)
	}
	return none
}

fn datetime_column_reference(datetime DatetimePrimary) ?Identifier {
	if datetime is ValueExpressionPrimary {
		return primary_column_reference(datetime)
	}
	return none
}

fn primary_column_reference(primary ValueExpressionPrimary) ?Identifier {
	if primary is NonparenthesizedValueExpressionPrimary {
		return nonparenthesized_column_reference(primary)
	}
	return none
}

fn nonparenthesized_column_reference(nonparenthesized NonparenthesizedValueExpressionPrimary) ?Identifier {
	if nonparenthesized is &Identifier {
		return *nonparenthesized
	}
	return none
}

// is_key_order is true when the rows in the order of key_columns are also in
// the order of the sort keys. columns are the columns of the sort keys.
// equal_columns are the positions of the key_columns that have the same value
// in each row.
// is_operation_key_order is is_key_order for the key of an operation. It is not
// manualfree (like use_key_order), so -autofree frees the lists.
fn is_operation_key_order(order []SortSpecification, columns []string, k &KeyOperation) bool {
	order_columns := k.order_columns()
	equal_columns := k.equal_columns()
	result := is_key_order(order, columns, order_columns, equal_columns)
	// -autofree does not free a local list of structs that have a string
	// (https://github.com/vlang/v/issues/34325). The names are copies, and the
	// free of a typed array also frees each element.
	$if autofree {
		$if !vsql_arena ? {
			unsafe { order_columns.free() }
		}
	}
	return result
}

// is_table_key_order is is_key_order for the key of a table, see
// is_operation_key_order.
fn is_table_key_order(order []SortSpecification, columns []string, table Table) bool {
	key_columns := table.key_columns()
	// A loop, because -autofree does not free a local that holds a map() of
	// structs (https://github.com/vlang/v/issues/34325).
	mut order_columns := []KeyOrderColumn{cap: key_columns.len}
	for i in 0 .. key_columns.len {
		order_columns << KeyOrderColumn{key_columns[i].clone(), false}
	}
	equal_columns := []int{}
	return is_key_order(order, columns, order_columns, equal_columns)
}

fn is_key_order(order []SortSpecification, columns []string, key_columns []KeyOrderColumn, equal_columns []int) bool {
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
			|| key_columns[next].desc == spec.is_asc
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
// clause compares with =. Each row has the same value for these columns.
@[manualfree]
fn (o &KeyOperation) equal_columns() []int {
	mut columns := []int{}
	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i_condition in 0 .. o.conditions.len {
		condition := unsafe { &o.conditions[i_condition] }
		if condition.op == .equal {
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
