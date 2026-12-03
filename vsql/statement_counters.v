module vsql

// StatementCounters count the work of a statement, such as the rows that it
// reads. Connection.counters returns them for the last statement, and the
// "counters" directive of the SQL tests shows them. A statement that a
// different statement runs (such as a statement of a routine) adds to the
// counters of the outermost statement.
pub struct StatementCounters {
pub mut:
	// rows_read is the number of rows that vsql read from tables without a key.
	rows_read u64
	// key_rows_read is the number of rows that vsql read with a PRIMARY KEY or
	// an index.
	key_rows_read u64
	// join_pairs is the number of pairs of rows that a join evaluated its
	// condition for.
	join_pairs u64
	// filtered_rows is the number of rows that a WHERE evaluated its condition
	// for, and kept_rows is the number of them that it kept.
	filtered_rows u64
	kept_rows     u64
	// sorted_rows is the number of rows that an ORDER BY sorted.
	sorted_rows u64
}

// str lists the counters that are not zero, such as "rows_read=6
// join_pairs=4". It is empty when all of them are zero.
pub fn (c StatementCounters) str() string {
	mut parts := []string{}
	for name, value in {
		'rows_read':     c.rows_read
		'key_rows_read': c.key_rows_read
		'join_pairs':    c.join_pairs
		'filtered_rows': c.filtered_rows
		'kept_rows':     c.kept_rows
		'sorted_rows':   c.sorted_rows
	} {
		if value > 0 {
			parts << '${name}=${value}'
		}
	}

	return parts.join(' ')
}

// counters returns the counters of the work of the last statement that the
// connection ran, or of the statement that runs now (see StatementCounters).
pub fn (conn &Connection) counters() StatementCounters {
	return conn.counters
}
