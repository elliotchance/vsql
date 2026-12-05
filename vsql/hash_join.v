// hash_join.v finds the inner rows of a join with a hash table, when the join
// condition has "outer column = inner column" parts (see JoinHashKey). Without
// it, vsql compares each outer row with every inner row.
module vsql

// A JoinHashKey is an "outer = inner" part (an AND factor) of a join
// condition, where each side is a column of one side of the join. Only the
// rows with the same hash value can match. vsql still applies all of the join
// condition to them, so two values that are not equal can have the same hash
// value, but two equal values must always have the same hash value (see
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

// join_side is 1 when p is a column of only the outer side, 2 when it is a
// column of only the inner side, and 0 otherwise. The type is the type of the
// column.
fn join_side(p RowValueConstructorPredicand, outer_columns Columns, inner_columns Columns, params map[string]Value) (int, Type) {
	id := new_column_identifier(p.pstr(params)) or { return 0, Type{} }
	if id.custom_id != '' || id.sub_entity_name == '' {
		return 0, Type{}
	}
	outer := matching_join_columns(id, outer_columns)
	inner := matching_join_columns(id, inner_columns)
	if outer.len == 1 && inner.len == 0 {
		return 1, outer[0].typ
	}
	if inner.len == 1 && outer.len == 0 {
		return 2, inner[0].typ
	}

	return 0, Type{}
}

fn matching_join_columns(id Identifier, columns Columns) []Column {
	return columns.filter(it.name.sub_entity_name == id.sub_entity_name
		&& (id.entity_name == '' || it.name.entity_name == id.entity_name))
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
// which never matches. Numbers use their DOUBLE PRECISION value, and strings
// ignore the case and trailing spaces, so that values that compare as equal
// have the same hash value. It is an error when it cannot make the hash value
// (such as a NUMERIC too large for a DOUBLE PRECISION). The hash join then
// compares each pair of rows.
fn join_hash_value(v Value) !(string, bool) {
	if v.is_null {
		return '', false
	}
	if v.typ.typ.is_number() {
		n := v.as_f64()!
		// 0 and -0 are equal, but they are not the same string.
		return if n == 0 { '0' } else { n.str() }, true
	}
	if v.typ.typ in [.is_character, .is_varchar] {
		return v.string_value().trim_right(' ').to_upper(), true
	}
	return v.str(), true
}

// join_hash_row is the hash value of the keys of a row (one side of keys). It
// is not ok when a key is NULL.
fn join_hash_row(mut conn Connection, row Row, keys []CompileResult, params map[string]Value) !HashValue {
	mut parts := []string{}
	for key in keys {
		value := key.run(mut conn, row, params)!
		part, ok := join_hash_value(value)!
		if !ok {
			return HashValue{}
		}
		parts << part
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
	rows  map[string][]int
	outer []CompileResult
	// per_outer has the indexes of the inner rows (in their order) for each
	// outer row, when vsql hashed the outer rows. unhashed is true for an outer
	// row that vsql could not hash, which must be compared with each inner
	// row.
	per_outer [][]int
	unhashed  []bool
	by_outer  bool
}

// build_hash_table makes the hash table of the inner rows. It returns none when
// it cannot (see join_hash_value).
fn (mut o JoinOperation) build_hash_table(keys []JoinHashKey, inner_rows []Row) ?HashTable {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}
	mut table := HashTable{}
	mut inner := []CompileResult{}
	for key in keys {
		inner << key.inner.compile(mut c) or { return none }
		table.outer << key.outer.compile(mut c) or { return none }
	}
	for i, row in inner_rows {
		value := join_hash_row(mut o.conn, row, inner, o.params) or { return none }
		if value.ok {
			table.rows[value.hash] << i
		}
	}

	return table
}

// build_outer_hash_table hashes the outer rows instead of the inner rows. It
// is used when there are fewer outer rows, because the hash table is smaller.
// Each inner row (in their order) finds the outer rows that it matches. Thus,
// each outer row gets the same inner rows in the same order as with
// build_hash_table. It returns none when it cannot hash an inner row.
fn (mut o JoinOperation) build_outer_hash_table(keys []JoinHashKey, outer_rows []Row, inner_rows []Row) ?HashTable {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}
	mut inner := []CompileResult{}
	mut outer := []CompileResult{}
	for key in keys {
		inner << key.inner.compile(mut c) or { return none }
		outer << key.outer.compile(mut c) or { return none }
	}

	mut table := HashTable{
		by_outer:  true
		per_outer: [][]int{len: outer_rows.len}
		unhashed:  []bool{len: outer_rows.len}
	}
	mut outer_of := map[string][]int{}
	for i, row in outer_rows {
		value := join_hash_row(mut o.conn, row, outer, o.params) or {
			table.unhashed[i] = true
			continue
		}
		if value.ok {
			outer_of[value.hash] << i
		}
	}
	for j, row in inner_rows {
		value := join_hash_row(mut o.conn, row, inner, o.params) or { return none }
		if value.ok {
			for i in outer_of[value.hash] or { continue } {
				table.per_outer[i] << j
			}
		}
	}

	return table
}
