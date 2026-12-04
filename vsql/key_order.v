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
	for operation in plan.operations[1..] {
		if operation !is WhereOperation && operation !is DistinctOperation {
			return false
		}
	}

	read := key_order_read(mut plan) or { return false }
	table := read.table
	key := read.key

	mut columns := []string{}
	for spec in order {
		columns << sort_key_column(spec, table, result_columns, conn) or { return false }
	}

	if k := key {
		return is_key_order(order, columns, k.order_columns(), k.equal_columns())
	}

	if is_key_order(order, columns, table.key_columns().map(KeyOrderColumn{it, false}),
		[]int{})
	{
		return true
	}

	catalog := conn.catalog_for(table.name)
	for index in catalog.storage.table_indexes(table.id) {
		if is_key_order(order, columns, index.columns.map(KeyOrderColumn{it.name, it.desc}),
			[]int{})
		{
			plan.operations[0] = new_index_operation(table, index, [], params, conn)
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
@[manualfree]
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
// reference, such as "a" or "t.a". A column reference is parsed as a
// BooleanValueExpression, and each column of "SELECT *" is a DatetimePrimary
// (see new_expr_operation).
@[manualfree]
fn value_column_reference(expr ValueExpression) ?Identifier {
	if expr is CommonValueExpression {
		common := CommonValueExpression(expr)
		if common is DatetimePrimary {
			datetime := DatetimePrimary(common)
			if datetime is ValueExpressionPrimary {
				primary := ValueExpressionPrimary(datetime)
				if primary is NonparenthesizedValueExpressionPrimary {
					nonparenthesized := NonparenthesizedValueExpressionPrimary(primary)
					if nonparenthesized is &Identifier {
						return *nonparenthesized
					}
				}
			}
		}

		return none
	}

	return DerivedColumn{
		expr: expr
	}.column_reference()
}

// is_key_order is true when the rows in the order of key_columns are also in
// the order of the sort keys. columns are the columns of the sort keys.
// equal_columns are the positions of the key_columns that have the same value
// in each row.
@[manualfree]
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
	for condition in o.conditions {
		if condition.op == .equal {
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
@[manualfree]
fn key_order_read(mut plan Plan) ?KeyOrderRead {
	mut operation := &plan.operations[0]
	if mut operation is TableOperation {
		if operation.table_is_subplan {
			return none
		}
		// Use a copy, because the caller frees it with -autofree.
		return KeyOrderRead{
			table: operation.table.clone()
		}
	} else if mut operation is KeyOperation {
		return KeyOrderRead{
			table: operation.table.clone()
			key:   operation
		}
	}

	return none
}
