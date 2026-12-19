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
	// Indexes and locals, because -autofree copies each value of a for loop,
	// and does not free a call result in an expression.
	mut compiled := []BoundExpr{cap: o.group_exprs.len}
	for i in 0 .. o.group_exprs.len {
		compiled << o.group_exprs[i].compile(mut c)!
	}

	// The values of a column all have the same type, so the keys of RowSet
	// (see duplicate_key) are the same for equal values.
	mut sets := [][]Row{}
	mut groups := RowSet{}
	for i in 0 .. rows.len {
		mut values := []Value{cap: compiled.len}
		for j in 0 .. compiled.len {
			values << compiled[j].eval(mut o.conn, rows[i], o.params)!
		}
		mut found := groups.find(o.conn, values)!
		if found < 0 {
			found = sets.len
			sets << []Row{}
			groups.add(values)
		}
		sets[found] << rows[i]
	}

	// Sort the groups by their first rows. Row.id has the number of the group,
	// so that the group of each sorted row is known.
	mut order := o.order or { return sets }
	mut firsts := []Row{cap: sets.len}
	for i in 0 .. sets.len {
		firsts << Row{
			id:   group_number_id(i)
			data: sets[i][0].data
		}
	}
	sorted_firsts := order.execute(firsts)!
	mut sorted := [][]Row{cap: sets.len}
	for i in 0 .. sorted_firsts.len {
		number := sorted_firsts[i].id.bytestr()
		sorted << sets[number.int()]
	}

	return sorted
}

// group_number_id is the id of the first row of group i (see
// GroupOperation.group_rows). It is manualfree, because -autofree does not
// free a string when the function returns its bytes
// (https://github.com/vlang/v/issues/33890).
@[manualfree]
fn group_number_id(i int) []u8 {
	number := i.str()
	id := number.bytes()
	unsafe { number.free() }
	return id
}
