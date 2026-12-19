module vsql

// set_result_key sets Column.key_type of the columns of the result of a query
// specification. Key type 1 is the primary key of the result. Key type 2 is the
// preferred candidate key, if the result has no primary key. The caller does
// not call set_result_key for a grouped query.
//
// vsql does not support functional dependencies (T301), so it knows the keys
// only for a query of one base table. The counterpart of a column of the table
// is the first column of the result that refers to it (also with an asterisk):
//
// - The primary key is the PRIMARY KEY of the table (a BPK-set), if each of
//   its columns has a counterpart.
// - Otherwise, the preferred candidate key comes from the UNIQUE constraints
//   (BUC-sets) of the table. Each one must not be deferrable, vsql must know
//   that its columns are not null, and each of its columns must have a
//   counterpart. A UNIQUE constraint that has all of the columns of another one
//   is not a candidate key. Of the other UNIQUE constraints, the preferred
//   candidate key is the "left-most" (see is_preferred_key).
// - vsql does not know other candidate keys (such as all of the columns of a
//   result without duplicate rows), so then the result has no key.
//
// ISO/IEC 9075-2:2023, 4.26.3, Known functional dependencies in a base table
// ISO/IEC 9075-2:2023, 4.27, Candidate keys
fn set_result_key(mut columns []Column, body QuerySpecification, tables map[string]&Table, mut conn Connection) {
	mut table := Table{}
	mut base := Table{}
	from_clause := body.table_expression.from_clause
	if from_clause is TablePrimary && !body.without_from {
		name := from_clause.body
		if name is Identifier {
			// The plan found the table before this. If the table is not in the
			// storage, it is a virtual table, which has no constraints.
			if table_name := conn.resolve_table_identifier(name, true) {
				if catalog := conn.catalogs[table_name.catalog_name] {
					base = catalog.storage.table_named(table_name)
				}
			} else {
				// V never frees an error (https://github.com/vlang/v/issues/33843).
				unsafe { free_error(err) }
			}

			// The columns of the range variable are the columns of the base
			// table in the same order, but they can have different names (such
			// as "t AS x (a, b)").
			for _, t in tables {
				table = *t
			}
		}
	}

	// sources has the position in the table of the counterpart of each column
	// of the result. It is -1 for a column of the result that is not a
	// counterpart.
	// The loops push each position, because -autofree does not free an array
	// that is pushed.
	mut sources := []int{}
	match body.exprs {
		AsteriskExpr {
			for j in 0 .. table.columns.len {
				sources << j
			}
		}
		[]SelectSublist {
			for item in body.exprs {
				match item {
					QualifiedAsteriskExpr {
						for j in 0 .. table.columns.len {
							sources << j
						}
					}
					DerivedColumn {
						mut source := -1
						if reference := item.column_reference() {
							if reference.is_column_of_table(conn, table) {
								// A local, because -autofree does not free a call
								// result that is a part of an expression.
								names := table.column_names()
								source = names.index(reference.sub_entity_name)
							}
						}
						sources << source
					}
				}
			}
		}
	}

	// A local, because -autofree does not free a call result that is an
	// argument of a call.
	key_columns := base.key_columns()
	mut key := key_counterparts(base, key_columns, sources)
	mut key_type := 1
	if key.len == 0 {
		key_type = 2
		for unique in base.unique_constraints {
			if unique.characteristics.is_deferrable()
				|| base.columns.any(it.name.sub_entity_name in unique.columns
					&& !is_known_not_nullable(base, it)) {
				continue
			}
			numbers := key_counterparts(base, unique.columns, sources)
			if numbers.len > 0 && (key.len == 0 || is_preferred_key(numbers, key)) {
				key = numbers.clone()
			}
		}
	}

	for number in key {
		column := Column{
			...columns[number - 1]
			key_type: key_type
		}
		// -autofree does not free the element that an assignment through a
		// reference replaces, so the function frees it first.
		$if autofree {
			$if !vsql_arena ? {
				drop_column(unsafe { &columns[number - 1] })
			}
		}
		columns[number - 1] = column
	}
}

// key_counterparts returns the numbers of the columns of the result (from 1, in
// order) that are the counterparts of the named columns of the table. If a
// named column does not have a counterpart, the result is empty.
fn key_counterparts(table Table, names []string, sources []int) []int {
	mut numbers := []int{}
	// A local, because -autofree does not free a call result that is a part
	// of an expression.
	column_names := table.column_names()
	for name in names {
		number := sources.index(column_names.index(name)) + 1
		if number == 0 {
			return []int{}
		}
		numbers << number
	}
	numbers.sort()

	return numbers
}

// is_preferred_key is true if vsql prefers the candidate key a (as column
// numbers in order) to b. If one key is a subset of the other, the larger key
// is not a candidate key, so vsql prefers the subset. Otherwise, the
// "left-most" rule compares the column numbers in order. vsql prefers the key
// that has the smaller number at the first difference.
//
// ISO/IEC 9075-2:2023, 4.27, Candidate keys
fn is_preferred_key(a []int, b []int) bool {
	if a.all(it in b) {
		return true
	}
	if b.all(it in a) {
		return false
	}

	// Neither key is a subset of the other, so the keys are different before
	// the end of the shorter key. Thus, the "left-most" rule does not need the
	// zeros that it adds to the end of the shorter key.
	mut i := 0
	for a[i] == b[i] {
		i++
	}

	return a[i] < b[i]
}
