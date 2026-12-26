// min_max_key.v lets MIN and MAX of the first column of a key read only the
// first and the last rows of the key (Q402-01 and Q402-02). They do not read
// all of the rows of the table.

module vsql

// use_min_max_key changes the read of the table to a read of only the ends of
// a key. The query must be only MIN and MAX of the first column of that key.
// The query must read one table, without a correlation name, WHERE, GROUP BY
// or HAVING. Each aggregate function must be MIN or MAX of the column, without
// FILTER, and the select list cannot have a subquery.
//
// The key has the values of the column in order. Thus, the first and the last
// rows have the smallest and the largest values. MIN and MAX of these rows are
// the same as for all of the rows (see read_ends).
fn use_min_max_key(mut plan Plan, body QuerySpecification, select_exprs []DerivedColumn, params map[string]Value, mut conn Connection, tables map[string]&Table) ! {
	table_expression := body.table_expression
	if plan.operations.len != 2 || plan.operations[1] !is GroupOperation
		|| table_expression.where_clause != none || table_expression.group_clause.len > 0
		|| table_expression.having_clause != none {
		return
	}
	operation := unsafe { plan.operations[0] }
	table := if operation is TableOperation && !operation.table_is_subplan {
		operation.table
	} else {
		return
	}

	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
	}
	for e in select_exprs {
		compiled := e.expr.compile(mut c)!
		if has_subquery(compiled) {
			return
		}
	}

	// The names are in a list, because -autofree does not free a string that a
	// loop assigns, when the function returns from the loop.
	mut names := []string{cap: c.aggregates.len}
	for aggregate in c.aggregates {
		f := aggregate.func
		if f !is RoutineInvocation {
			return
		}
		invocation := f as RoutineInvocation
		if invocation.function_name !in ['MIN', 'MAX'] || invocation.catalog_name != ''
			|| invocation.schema_name != '' || invocation.args.len != 1
			|| invocation.filter != none {
			return
		}
		// Locals, because -autofree does not free them as arguments.
		specification := SortSpecification{
			expr: invocation.args[0]
		}
		no_columns := map[string][]ValueExpression{}
		name := sort_key_column(specification, table, no_columns, conn) or { return }
		if names.len > 0 && name != names[0] {
			return
		}
		names << name
	}
	column := if names.len > 0 { names[0].clone() } else { '' }
	if table.primary_key.len > 0 && table.primary_key[0] == column {
		if conn.optimization_enabled(optimization_primary_key_ends) {
			mut key := new_primary_key_operation(table, [], params, conn)
			key.ends = true
			// The key has its own copy of the table.
			free_operation(&plan.operations[0])
			plan.operations[0] = key
		}
		return
	}

	if !conn.optimization_enabled(optimization_index_ends) {
		return
	}
	catalog := conn.catalog_for(table.name)
	// A local, because -autofree does not free the array of a for-in over a
	// call.
	indexes := catalog.storage.table_indexes(table.id) or { []Index{} }
	for index in indexes {
		if index.columns.len > 0 && index.columns[0].name == column {
			mut key := new_index_operation(table, index, [], params, conn)
			key.ends = true
			free_operation(&plan.operations[0])
			plan.operations[0] = key
			return
		}
	}
}

// has_subquery is true when the compiled expression e has a subquery.
fn has_subquery(e BoundExpr) bool {
	if _ := bound_subquery_plan(e.data) {
		return true
	}

	return e.args.any(has_subquery(it))
}

// read_ends reads the first and the last visible rows of the key that starts
// with prefix. For an index, these are the first and the last entries that are
// not NULL, and then their rows. The result has no row for an empty key, and
// one row when the key has only one.
//
// An index also has the NULL values of its first column, at one end. Then vsql
// also reads one row with a NULL value. Thus, MIN and MAX still raise the
// warning for a NULL value in a set function (01003).
fn (mut o KeyOperation) read_ends(mut catalog CatalogConnection, prefix []u8, key_columns []KeyColumn) ![]Row {
	mut min := prefix.clone()
	mut objects := []PageObject{}
	if o.index != none {
		// A NULL is the byte 0, and each bit of a DESC column is inverted (see
		// KeyColumn). part is the start of the keys that are not NULL.
		mut null_key := prefix.clone()
		null_key << if key_columns[0].desc { u8(255) } else { u8(0) }
		null_object, found := catalog.storage.first_visible(null_key, next_key(null_key))!
		if found {
			objects << null_object
		}
		// Locals, because -autofree does not free an array that is a call
		// result and is appended.
		no_value := []u8{}
		not_null := key_columns[0].part(no_value)
		min << not_null
	}
	max := next_key(min)

	last, found := catalog.storage.last_visible(catalog.storage.btree.pager.root_page(),
		min, max)!
	if found {
		first, _ := catalog.storage.first_visible(min, max)!
		objects << first
		if last.key != first.key {
			objects << last
		}
	}

	mut rows := []Row{}
	for object in objects {
		if index := o.index {
			mut key := row_key_prefix(o.table.id)
			// A local, because -autofree does not free an array that is a call
			// result and is appended.
			row_id := index.entry_row_id(o.table, object.key)!
			key << row_id
			rows << o.read_rows(mut catalog, key, key, true, false, 0)!
		} else {
			mut row := new_row_from_bytes_needed(o.table, o.ids, o.needed, object.value,
				object.tid)
			catalog.storage.resolve_row(mut row)!
			rows << row
		}
	}

	return rows
}

// first_visible is the first visible object from min to max (but not max).
// found is false when there is no such object. Each key in the range is longer
// than max (see read_ends), so no key is max.
fn (mut s Storage) first_visible(min []u8, max []u8) !(PageObject, bool) {
	mut objects := s.btree.new_range_iterator(min, max)
	for {
		object := objects.next() or { break }
		s.rows_read++
		if s.is_visible(object.tid, object.xid) {
			return object, true
		}
	}
	if err := objects.err {
		return err
	}

	return PageObject{}, false
}

// last_visible is the last visible object from min to max (but not max) in the
// page and the pages under it. found is false when there is no such object.
// vsql reads the pages from the end, so it stops at the first visible object
// that it finds.
//
// The key of each pointer (after the first) of a page that is not a leaf is not
// after the keys of its page. Thus, vsql does not read a page with a key at or
// after max, and it stops after a pointer with a key before min.
fn (mut s Storage) last_visible(page_number int, min []u8, max []u8) !(PageObject, bool) {
	page := s.btree.pager.read_page(page_number)!
	mut objects := []PageObject{}
	page.objects_in_place(mut objects)
	for i := objects.len - 1; i >= 0; i-- {
		object := objects[i]
		if page.kind == kind_leaf {
			if compare_bytes(object.key, min) < 0 {
				break
			}
			if compare_bytes(object.key, max) >= 0 {
				continue
			}
			s.rows_read++
			if s.is_visible(object.tid, object.xid) {
				if object.is_blob_ref {
					return s.btree.read_blob(object)!, true
				}
				return object, true
			}
			continue
		}

		if i > 0 && compare_bytes(object.key, max) >= 0 {
			continue
		}
		mut buf := new_bytes(object.value)
		last, found := s.last_visible(buf.read_i32(), min, max)!
		if found {
			return last, true
		}
		if compare_bytes(object.key, min) < 0 {
			break
		}
	}

	return PageObject{}, false
}
