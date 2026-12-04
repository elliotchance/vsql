// hash_aggregate.v finds the groups of a GROUP BY with a hash table, instead of
// sorting all of the rows first. Only the groups (one row each) are sorted, so
// that they are in the same order as before.
module vsql

// group_rows puts the rows into their groups, in the order of the grouping
// columns. Without a GROUP BY, all of the rows are one group, even when there
// are none (such as "SELECT COUNT(*) FROM t" of an empty table).
//
// Two rows are in the same group when each grouping column is equal, or both
// are NULL. The hash value of a row (see join_hash_value) only selects the
// groups that it can be in.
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
	mut compiled := []CompileResult{}
	for expr in o.group_exprs {
		compiled << expr.compile(mut c)!
	}

	mut sets := [][]Row{}
	mut set_keys := [][]Value{}
	mut buckets := map[string][]int{}
	for row in rows {
		mut keys := []Value{}
		mut parts := []string{}
		for key in compiled {
			value := key.run(mut o.conn, row, o.params)!
			keys << value
			// A value without a hash value (see join_hash_value) uses the same
			// one as every other value.
			part, ok := join_hash_value(value) or { '', true }
			parts << if ok { part } else { '\x01' }
		}
		hash := parts.join('\x00')

		mut found := -1
		for i in buckets[hash] or { []int{} } {
			if same_group(o.conn, set_keys[i], keys)! {
				found = i
				break
			}
		}
		if found < 0 {
			found = sets.len
			sets << []Row{}
			set_keys << keys
			buckets[hash] << found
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

// same_group is true when each value of a is equal to the same value of b, or
// both are NULL.
fn same_group(conn &Connection, a []Value, b []Value) !bool {
	for i, x in a {
		y := b[i]
		if x.is_null || y.is_null {
			if x.is_null != y.is_null {
				return false
			}
			continue
		}
		if compare(conn, x, y)! != .is_equal {
			return false
		}
	}
	return true
}
