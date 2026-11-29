module vsql

// ROW_COUNT() (V413-03) is the number of rows that the previous statement of
// the connection inserted, updated or deleted, like ROW_COUNT() in MySQL and
// changes() in SQLite. It's the same value as SQLRowCount in libvsql, and
// ROW_COUNT of GET DIAGNOSTICS, so it's 0 (zero) after any other statement,
// such as a query, and after a statement that fails.
//
// It depends on the connection, so it's NOT DETERMINISTIC.

fn register_row_count_funcs(mut conn Connection) ! {
	conn.register_func(Func{'ROW_COUNT', [], false, func_row_count, Type{SQLType.is_bigint, 0, 0, false, false}, false, false, [
		vsql_row_count,
	], [], false})!
}

// ROW_COUNT() BIGINT
fn func_row_count(ctx FunctionContext, _ []Value) !Value {
	return new_bigint_value(ctx.conn.row_count)
}
