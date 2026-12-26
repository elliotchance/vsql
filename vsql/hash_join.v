// hash_join.v finds the inner rows of a join with a hash table, when the join
// condition has "outer column = inner column" parts (see JoinHashKey). Without
// it, vsql compares each outer row with every inner row.
module vsql

// A JoinHashKey is an "outer = inner" part (an AND factor) of a join
// condition, where each side is a column of one side of the join. Only the
// rows with the same hash value can match. vsql still applies all of the join
// condition to them. Two values that are not equal can have the same hash
// value. But two equal values must always have the same hash value (see
// join_hash_value).
struct JoinHashKey {
	outer RowValueConstructorPredicand
	inner RowValueConstructorPredicand
	text  string
}

// join_hash_keys are the parts of specification that a hash join can use.
fn join_hash_keys(specification BooleanValueExpression, outer_columns Columns, inner_columns Columns, params map[string]Value) []JoinHashKey {
	mut keys := []JoinHashKey{}
	for test in and_factors(specification) {
		if _ := test.value {
			continue
		}
		if test.inverse {
			continue
		}
		primary := *test.expr
		if primary is Predicate {
			if primary is ComparisonPredicate {
				if primary.op != .equal {
					continue
				}
				left_side, left_type := join_side(primary.left, outer_columns, inner_columns,
					params)
				right_side, right_type := join_side(primary.right, outer_columns,
					inner_columns, params)
				if !hash_comparable(left_type, right_type) {
					continue
				}
				text := '${primary.left.pstr(params)} = ${primary.right.pstr(params)}'
				if left_side == 1 && right_side == 2 {
					keys << JoinHashKey{primary.left, primary.right, text}
				} else if left_side == 2 && right_side == 1 {
					keys << JoinHashKey{primary.right, primary.left, text}
				}
			}
		}
	}

	return keys
}

// join_side is 1 when p is a column of only the outer side. It is 2 when p is
// a column of only the inner side. Otherwise, it is 0. The type is the type of
// the column.
fn join_side(p RowValueConstructorPredicand, outer_columns Columns, inner_columns Columns, params map[string]Value) (int, Type) {
	// A local, because -autofree does not free the argument of new_*_identifier.
	// The other part is in join_side_of_text, because -autofree does not free
	// the local when an "or" returns.
	text := p.pstr(params)
	side, typ := join_side_of_text(text, outer_columns, inner_columns)
	// If V frees it later, this is a double free, which the leak test finds.
	$if autofree {
		unsafe { text.free() }
	}
	return side, typ
}

// join_side_of_text is join_side for the text of the predicand.
fn join_side_of_text(text string, outer_columns Columns, inner_columns Columns) (int, Type) {
	id := new_column_identifier(text) or {
		drop_error(err)
		return 0, Type{}
	}
	outer, outer_type := matching_join_columns(id, outer_columns)
	inner, inner_type := matching_join_columns(id, inner_columns)
	if outer == 1 && inner == 0 {
		return 1, outer_type
	}
	if inner == 1 && outer == 0 {
		return 2, inner_type
	}

	return 0, Type{}
}

// matching_join_columns is the number of columns that id can refer to, and the
// type of the first one. It counts, and does not filter, because -autofree
// does not free the array that filter returns.
fn matching_join_columns(id Identifier, columns Columns) (int, Type) {
	mut count := 0
	mut typ := Type{}
	for i in 0 .. columns.len {
		name := unsafe { &columns[i].name }
		if name.sub_entity_name == id.sub_entity_name
			&& (id.entity_name == '' || name.entity_name == id.entity_name) {
			if count == 0 {
				typ = columns[i].typ
			}
			count++
		}
	}
	return count, typ
}

// hash_comparable is true when equal values of the types always have the same
// join_hash_value.
fn hash_comparable(a Type, b Type) bool {
	if a.typ.is_number() && b.typ.is_number() {
		return true
	}
	if a.typ in [.is_character, .is_varchar] && b.typ in [.is_character, .is_varchar] {
		return true
	}
	return a.typ == b.typ && a.typ in [.is_date, .is_boolean]
}

// join_hash_value is the hash value of a value of a key. It is false for NULL,
// which never matches. Numbers use their DOUBLE PRECISION value. Strings
// ignore the case (see fold_case) and trailing spaces, so values that are
// equal with any collation have the same hash value. It is an error when it cannot make the hash value
// (such as a NUMERIC too large for a DOUBLE PRECISION). The hash join then
// compares each pair of rows.
//
// It returns a HashValue, and not a string and a bool, because -autofree does
// not free the values of a multi-return. The locals are for the same reason as
// the calls of a chain.
fn join_hash_value(v Value) !HashValue {
	if v.is_null {
		return HashValue{}
	}
	if v.typ.typ.is_number() {
		n := v.as_f64()!
		// 0 and -0 are equal, but they are not the same string. Not an if
		// expression in a local, because -autofree does not free it.
		if n == 0 {
			return HashValue{'0', true}
		}
		return HashValue{n.str(), true}
	}
	if v.typ.typ in [.is_character, .is_varchar] {
		text := v.string_value()
		trimmed := text.trim_right(' ')
		return HashValue{fold_case(trimmed), true}
	}
	return HashValue{v.str(), true}
}

// join_hash_row is the hash value of the keys of a row (one side of keys). It
// is not ok when a key is NULL.
fn join_hash_row(mut conn Connection, row Row, keys []BoundExpr, params map[string]Value) !HashValue {
	mut parts := []string{}
	conn.add_evaluations(keys.len)
	for i in 0 .. keys.len {
		value := keys[i].eval(mut conn, row, params)!
		part := join_hash_value(value)!
		if !part.ok {
			return HashValue{}
		}
		parts << part.hash.clone()
	}
	return HashValue{parts.join('\x00'), true}
}

// A HashValue is the hash value of a row, when ok (no key is NULL).
struct HashValue {
	hash string
	ok   bool
}

// HashTable has the indexes of the inner rows, by their hash value. When
// vsql hashes the outer rows (see build_outer_hash_table), it has the indexes
// of the inner rows that each outer row matches instead.
struct HashTable {
mut:
	rows  HashChains
	outer []BoundExpr
	// per_outer has the indexes of the inner rows (in their order) for each
	// outer row, when vsql hashed the outer rows. unhashed is true for an outer
	// row that vsql could not hash, which must be compared with each inner
	// row.
	per_outer [][]int
	unhashed  []bool
	by_outer  bool
}

// HashChains has the indexes of the rows (in their order) for each hash value.
// It is not a map of lists, because -autofree copies the list for "m[key] <<
// i", and does not free the copy. Each row is in the chain of its hash value.
// first and last are the first and last row of each chain. next is the next row
// in the chain of each row (or -1).
struct HashChains {
mut:
	first map[string]int
	last  map[string]int
	next  []int
}

// new_hash_chains has no chains, for rows rows.
fn new_hash_chains(rows int) HashChains {
	return HashChains{
		next: []int{len: rows, init: -1}
	}
}

// add puts row i in the chain of hash. The rows must be added in their order.
fn (mut h HashChains) add(hash string, i int) {
	if last := h.last[hash] {
		h.next[last] = i
	} else {
		h.first[hash] = i
	}
	h.last[hash] = i
}

// indexes are the rows of the chain of hash, in their order.
fn (h &HashChains) indexes(hash string) []int {
	mut found := []int{}
	mut i := h.first[hash] or { -1 }
	for i >= 0 {
		found << i
		i = h.next[i]
	}
	return found
}

// build_hash_table makes the hash table of the inner rows. It returns an error
// when it cannot (see join_hash_value). It fills table, which the caller owns.
fn (mut o JoinOperation) build_hash_table(mut table HashTable, keys []JoinHashKey, inner_rows []Row) !bool {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}
	mut inner := []BoundExpr{}
	for key in keys {
		inner << key.inner.compile(mut c)!
		table.outer << key.outer.compile(mut c)!
	}
	// Only next, because -autofree does not free the maps that an assignment
	// of rows replaces.
	table.rows.next = []int{len: inner_rows.len, init: -1}
	// Indexes, because -autofree does not free the copy of each row of a
	// for-in loop.
	for i in 0 .. inner_rows.len {
		value := join_hash_row(mut o.conn, inner_rows[i], inner, o.params)!
		if value.ok {
			table.rows.add(value.hash, i)
		}
	}
	return true
}

// build_outer_hash_table hashes the outer rows instead of the inner rows. It
// is used when there are fewer outer rows, because the hash table is smaller.
// Each inner row (in their order) finds the outer rows that it matches. Thus,
// each outer row gets the same inner rows in the same order as with
// build_hash_table. It returns true, or an error when it cannot hash an
// inner row.
fn (mut o JoinOperation) build_outer_hash_table(mut table HashTable, keys []JoinHashKey, outer_rows []Row, inner_rows []Row) !bool {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}
	mut inner := []BoundExpr{}
	mut outer := []BoundExpr{}
	for key in keys {
		inner << key.inner.compile(mut c)!
		outer << key.outer.compile(mut c)!
	}

	table.by_outer = true
	table.per_outer = [][]int{len: outer_rows.len}
	table.unhashed = []bool{len: outer_rows.len}
	mut outer_of := new_hash_chains(outer_rows.len)
	// Indexes, because -autofree does not free the copy of each row of a
	// for-in loop.
	for i in 0 .. outer_rows.len {
		value := join_hash_row(mut o.conn, outer_rows[i], outer, o.params) or {
			drop_error(err)
			table.unhashed[i] = true
			continue
		}
		if value.ok {
			outer_of.add(value.hash, i)
		}
	}
	for j in 0 .. inner_rows.len {
		value := join_hash_row(mut o.conn, inner_rows[j], inner, o.params)!
		if value.ok {
			o.conn.add_hash_probe()
			matched := outer_of.indexes(value.hash)
			for k in 0 .. matched.len {
				table.per_outer[matched[k]] << j
			}
		}
	}
	return true
}
