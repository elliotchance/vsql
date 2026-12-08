// hash_aggregate.v finds the groups of a GROUP BY with a hash table, instead of
// sorting all of the rows first. Only the groups (one row each) are sorted, so
// that they are in the same order as before.
module vsql

// group_rows puts the rows into their groups, in the order of the grouping
// columns. Without a GROUP BY, all of the rows are one group, even when there
// are none (such as "SELECT COUNT(*) FROM t" of an empty table).
//
// Two rows are in the same group when each grouping column is equal, or both
// are NULL (see is_duplicate_row), the same as DISTINCT.
fn (mut o GroupOperation) group_rows(rows []Row) ![][]Row {
	if o.group_exprs.len == 0 {
		return [rows]
	}
	if rows.len == 0 {
		return [][]Row{}
	}

	mut c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}
	mut compiled := []BoundExpr{}
	for expr in o.group_exprs {
		compiled << expr.compile(mut c)!
	}

	// The values of a column all have the same type, so the keys of RowSet
	// (see duplicate_key) are the same for equal values.
	mut sets := [][]Row{}
	mut groups := RowSet{}
	for row in rows {
		mut values := []Value{cap: compiled.len}
		o.conn.add_evaluations(compiled.len)
		for key in compiled {
			values << key.eval(mut o.conn, row, o.params)!
		}
		mut found := groups.find(o.conn, values)!
		if found < 0 {
			found = sets.len
			sets << []Row{}
			groups.add(values)
		}
		sets[found] << row
	}

	// Sort the groups by their first rows. Row.id has the number of the group,
	// so that the group of each sorted row is known.
	mut order := o.order or { return sets }
	mut firsts := []Row{cap: sets.len}
	for i, set in sets {
		firsts << Row{
			id:   i.str().bytes()
			data: set[0].data
		}
	}
	mut sorted := [][]Row{cap: sets.len}
	for row in order.execute(firsts)! {
		sorted << sets[row.id.bytestr().int()]
	}

	return sorted
}
