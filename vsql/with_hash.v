// with_hash.v finds the rows of a WITH query that a subquery reads by an outer
// reference. It uses a hash table of the result of the query (Q103-06).

module vsql

// A WithLookup is a read of a <query name> in a subquery. The WHERE clause of
// the subquery compares columns of the query with outer references, such as
// "y.b = x.b" in "SELECT COUNT(*) FROM m AS y WHERE y.b = x.b". vsql runs the
// query of the WITH only one time (see WithResult). But the subquery runs
// again for each row of the query that contains it. Each time, it reads all
// of the rows of the result.
//
// Thus, vsql puts the rows of the result in a hash
// table by the values of those columns, one time. Each run of the subquery
// then reads only the rows with the hash value of the outer references.
//
// The WHERE clause is still applied to each of these rows, so the result is
// the same. A row that is not read has a different value, or a NULL, so "="
// is not true for it.
struct WithLookup {
	// columns are the columns of the result that the WHERE clause compares,
	// and values are the outer references that it compares them with.
	columns []Column
	values  []BoundExpr
	params  map[string]Value
	// key identifies the hash table in WithResult.hash_tables. Two reads that
	// compare the same columns use the same hash table.
	key string
mut:
	conn &Connection
}

// A WithHashTable has the positions of the rows of a WithResult, by their hash
// value (see join_hash_row). all is true when vsql cannot make the hash value
// of a row. The lookup then reads all of the rows.
struct WithHashTable {
mut:
	rows map[string][]int
	all  bool
}

// with_lookup is the WithLookup of a read of a <query name>, as the table
// table. The WHERE clause of body must compare a column of the table with an
// outer reference (see outer_key_value). Each of these comparisons is "=",
// and it is one of the parts of the AND of the WHERE clause. columns are the
// columns of the result of the query, in the order of the columns of table.
fn with_lookup(body QuerySpecification, table Table, columns []Column, params map[string]Value, mut conn Connection) ?WithLookup {
	where := body.table_expression.where_clause?
	from_names := from_clause_names(body.table_expression.from_clause)?

	// Remove the scopes of the queries that contain this query. Then a column
	// of a different query is an unknown column, not an outer reference (see
	// key_condition).
	// A move, because -autofree frees the scopes that an assignment
	// replaces (see take_subquery_scopes).
	mut subquery_scopes := conn.take_subquery_scopes()
	subquery_tables := conn.subquery_tables.clone()
	defer {
		conn.put_subquery_scopes(mut subquery_scopes)
		conn.subquery_tables = subquery_tables
	}

	mut lookup_columns := []Column{}
	mut values := []BoundExpr{}
	mut positions := []string{}
	for test in and_factors(where) {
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
				i, value := with_lookup_side(primary.left, primary.right, table, from_names,
					subquery_scopes, params, mut conn) or {
					with_lookup_side(primary.right, primary.left, table, from_names,
						subquery_scopes, params, mut conn) or { continue }
				}
				lookup_columns << columns[i]
				values << value
				positions << i.str()
			}
		}
	}
	if values.len == 0 {
		return none
	}

	return WithLookup{
		columns: lookup_columns
		values:  values
		params:  params
		key:     positions.join(',')
		conn:    conn
	}
}

// with_lookup_side is the position of the column of table that column_side is,
// and the value of value_side, which is an outer reference. Equal values of
// their types must have the same hash value (see hash_comparable).
fn with_lookup_side(column_side RowValueConstructorPredicand, value_side RowValueConstructorPredicand, table Table, from_names []string, scopes []SubqueryScope, params map[string]Value, mut conn Connection) ?(int, BoundExpr) {
	column := new_column_identifier(column_side.pstr(params)) or {
		drop_error(err)
		return none
	}
	if column.custom_id != '' || !column.is_column_of_table(conn, table) {
		return none
	}
	value := outer_key_value(value_side, from_names, scopes, params, mut conn)?
	for i, c in table.columns {
		if c.name.sub_entity_name == column.sub_entity_name && hash_comparable(c.typ, value.typ) {
			return i, value
		}
	}

	return none
}

// lookup is the rows of the result that can match the values of the outer
// references. vsql makes the hash table the first time that a read needs it.
// A NULL value matches no row. When vsql cannot make the hash value of the
// values, it returns all of the rows, and the WHERE clause compares them.
fn (mut r WithResult) lookup(mut lookup WithLookup) ![]Row {
	if lookup.key !in r.hash_tables {
		r.hash_tables[lookup.key] = r.build_hash_table(mut lookup)!
	}
	table := r.hash_tables[lookup.key] or { WithHashTable{} }
	// Copies, because the result keeps its rows and the caller frees the rows
	// that it gets (see Plan.execute_shared).
	if table.all {
		return clone_rows(r.rows)
	}

	lookup.conn.add_hash_probe()
	hash := join_hash_row(mut lookup.conn, Row{}, lookup.values, lookup.params) or {
		drop_error(err)
		return clone_rows(r.rows)
	}
	if !hash.ok {
		return []Row{}
	}
	positions := table.rows[hash.hash] or { return []Row{} }
	mut rows := []Row{cap: positions.len}
	for i in positions {
		rows << r.rows[i].clone()
	}

	return rows
}

// build_hash_table makes the hash table of the rows of the result, by the
// columns of lookup. A row that has a NULL in one of them is not in the hash
// table.
fn (r &WithResult) build_hash_table(mut lookup WithLookup) !WithHashTable {
	mut table := WithHashTable{}
	// Indexes and locals, because -autofree frees neither the copies of a
	// for-in loop nor a call result that is an argument or a map key.
	for i in 0 .. r.rows.len {
		mut parts := []string{cap: lookup.columns.len}
		for j in 0 .. lookup.columns.len {
			value := r.rows[i].get_column(lookup.columns[j])!
			part := join_hash_value(value) or {
				drop_error(err)
				return WithHashTable{
					all: true
				}
			}
			if !part.ok {
				break
			}
			parts << part.hash
		}
		if parts.len == lookup.columns.len {
			key := parts.join('\x00')
			table.rows[key] << i
		}
	}
	lookup.conn.add_evaluations(r.rows.len * lookup.columns.len)

	return table
}

// has_with_lookup is true when the plan, or one of its subplans, reads a WITH
// query with a WithLookup. EXPLAIN shows Q103-06 on the step that evaluates the
// subquery, because the steps of a subquery are not in the plan.
fn (p &Plan) has_with_lookup() bool {
	if _ := p.with_lookup {
		return true
	}
	for _, subplan in p.subplans {
		if subplan.has_with_lookup() {
			return true
		}
	}

	return false
}
