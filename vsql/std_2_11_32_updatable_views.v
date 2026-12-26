module vsql

// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 10 to 13
//
// INSERT, UPDATE and DELETE can change a view when its query is simply
// updatable (see updatable_view). The query must read the rows of one table (a
// base table, or a different view that is updatable). Each column of the view
// must be a different column of that table. Without Feature T111, a view that
// is simply updatable is also generally and effectively updatable, and
// insertable-into.
//
// ISO/IEC 9075-2:2023, 4.17.6, Table updatability
// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 22.b
//
// A change to the view is a change to the base table that it reads in the end
// (its leaf underlying table):
//
// ISO/IEC 9075-2:2023, 15.9, Effect of deleting some rows from a derived table
// ISO/IEC 9075-2:2023, 15.10, Effect of deleting some rows from a viewed table
// ISO/IEC 9075-2:2023, 15.12, Effect of inserting a table into a derived table
// ISO/IEC 9075-2:2023, 15.13, Effect of inserting a table into a viewed table
// ISO/IEC 9075-2:2023, 15.15, Effect of replacing some rows in a derived table
// ISO/IEC 9075-2:2023, 15.16, Effect of replacing some rows in a viewed table
//
// INSERT puts the new rows in the base table, and its other columns get their
// default (see InsertStatement.insert). A DEFAULT in an INSERT or UPDATE of the
// view is the default of the column of the base table:
//
// ISO/IEC 9075-2:2023, 11.5, <default clause>, General Rules, 3.d
//
// A new row does not have to satisfy the WHERE of the view, so the view can
// hide it. But a view with a CHECK OPTION does not permit this (see
// check_view_option). UPDATE and DELETE change only the rows that are visible
// through the view. Each row that vsql reads through the view keeps the id of
// its row in the base table (see ExprOperation.execute). vsql uses this id to
// find the row of the base table (see base_rows).

// UpdatableView is a view that a statement can change. table is its leaf
// underlying table, and columns has the column of table for each column of the
// view. checked_views has the full names of the view and the views that it
// reads that have a CHECK OPTION, outermost first (see check_view_option).
struct UpdatableView {
	view          View
	table         Identifier
	columns       map[string]string
	checked_views []Identifier
}

// updatable_view returns the view if it is simply updatable. If not, it returns
// an error. catalog_name is the catalog of the view.
fn (mut conn Connection) updatable_view(view View, catalog_name string, params map[string]Value) !UpdatableView {
	// A copy, because -autofree frees name, and the view owns its name. The
	// assignment frees the catalog name of the copy that it replaces.
	mut name := view.name.clone()
	unsafe {
		name.catalog_name = catalog_name.clone()
	}

	// The names in the query are resolved in the schema of the view.
	scope := conn.enter_view(name)
	defer {
		conn.leave_view(scope)
	}

	query, boxes := view.query_expression()!
	defer {
		free_ast_boxes(boxes)
	}
	updatable, ok := conn.updatable_query(query, view.columns, params)!
	if !ok {
		return sqlstate_42601('view ${name} is not updatable')
	}
	// The capacity, so that the list never grows (-autofree does not free the
	// buffer that it outgrows).
	mut checked_views := []Identifier{cap: updatable.checked_views.len + 1}
	if view.check_option != '' {
		checked_views << name
	}
	checked_views << updatable.checked_views

	return UpdatableView{view, updatable.table, updatable.columns, checked_views}
}

// check_updatable_view returns an error if view is not updatable (see
// updatable_view). -autofree does not free an unused call result, or a map
// literal that is an argument, so they are locals.
fn (mut conn Connection) check_updatable_view(view View, catalog_name string) ! {
	mut params := map[string]Value{}
	defer {
		$if autofree {
			unsafe { free_map(&params) }
		}
	}
	updatable := conn.updatable_view(view, catalog_name, params)!
	_ = updatable
}

// updatable_query returns the leaf underlying table of query, and the column of
// that table for each of column_names (the names of the columns of query). It
// returns false if query is not simply updatable.
//
// ISO/IEC 9075-2:2023, 7.16, <query specification>, Syntax Rules, 22 to 29
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 7, 9 and 11
//
// The FROM can also be a derived table whose query is simply updatable. (vsql
// reads a WITH query name as a derived table, see Lexer.with_scopes.) Then the
// leaf underlying table of the derived table is the leaf underlying table of
// query. A JSON_TABLE is not updatable.
//
// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 21.a, 21.b and 22.c
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 10 and 12
fn (mut conn Connection) updatable_query(query QueryExpression, column_names []string, params map[string]Value) !(UpdatableView, bool) {
	body := query.body
	if body !is QuerySpecification || query.offset != none || query.fetch != none {
		return UpdatableView{}, false
	}
	spec := body as QuerySpecification
	from_clause := spec.table_expression.from_clause
	if from_clause !is TablePrimary {
		return UpdatableView{}, false
	}
	table_primary := from_clause as TablePrimary
	if table_primary.body is RecursiveQueryReference || table_primary.body is TableFunction
		|| table_primary.body is JsonTable
		|| !spec.has_only_distinct_columns() {
		return UpdatableView{}, false
	}

	plan := create_query_expression_plan(query, params, mut conn, Correlation{})!
	for operation in plan.operations {
		if operation is GroupOperation || operation is DistinctOperation
			|| operation is VirtualTableOperation {
			return UpdatableView{}, false
		}
	}

	// The columns of the table that the query reads, and the column of the base
	// table that each one is.
	mut table := Identifier{}
	mut from_columns := []string{}
	mut base_columns := map[string]string{}
	mut checked_views := []Identifier{}
	match table_primary.body {
		Identifier {
			if inner, inner_catalog := conn.find_view(table_primary.body) {
				// -autofree does not free the second value of an if guard
				// (updatable_view copies it).
				defer {
					$if autofree {
						unsafe { inner_catalog.free() }
					}
				}
				updatable := conn.updatable_view(inner, inner_catalog, params) or {
					drop_error(err)
					return UpdatableView{}, false
				}
				// Copies, because -autofree frees updatable and inner.
				table = updatable.table.clone()
				from_columns = inner.columns.clone()
				base_columns = updatable.columns.clone()
				for checked_view in updatable.checked_views {
					checked_views << checked_view.clone()
				}
			} else {
				// The query was planned, so the table exists.
				table = conn.resolve_table_identifier(table_primary.body, false)!
				// Locals and indexes, because -autofree does not free a call
				// result that is a receiver, and copies each value of a for
				// loop.
				table_id := table.storage_id()
				base_table := conn.catalog_for(table).storage.table(table_id)
				for i in 0 .. base_table.columns.len {
					name := base_table.columns[i].name.sub_entity_name
					// Copies, because -autofree frees the table, from_columns
					// and base_columns.
					from_columns << name.clone()
					base_columns[name] = name.clone()
				}
			}
		}
		QueryExpression {
			derived := table_primary.body
			// Locals, because -autofree does not free the results of a chain
			// of calls.
			derived_plan := create_query_expression_plan(derived, params, mut conn, Correlation{})!
			derived_columns := plan_columns(derived_plan.operations)
			from_columns = derived_columns.map(it.name.sub_entity_name.clone())
			updatable, ok := conn.updatable_query(derived, from_columns, params)!
			if !ok {
				return UpdatableView{}, false
			}
			table = updatable.table
			base_columns = updatable.columns.clone()
			checked_views << updatable.checked_views
		}
		RecursiveQueryReference, TableFunction, JsonTable {}
	}

	// A derived column list renames the columns.
	correlation_columns := table_primary.correlation.columns
	if correlation_columns.len > 0 {
		mut renamed := map[string]string{}
		for i, column in correlation_columns {
			renamed[column.sub_entity_name] = base_columns[from_columns[i]].clone()
		}
		from_columns = correlation_columns.map(it.sub_entity_name.clone())
		base_columns = renamed.clone()
	}

	// A subquery in the WHERE cannot read the base table.
	// Locals, because -autofree does not free the call results of an "in".
	if spec.table_expression.where_clause != none {
		subquery_tables := conn.tables_of_subqueries(spec, params)!
		table_id := table.id()
		if table_id in subquery_tables {
			return UpdatableView{}, false
		}
	}

	// Each column of the query is a column of the table, in the order of the
	// table for an asterisk.
	mut columns := map[string]string{}
	for i, column in column_names {
		// Copies, because -autofree frees from_column, and the assignment frees
		// its old value.
		mut from_column := from_columns[i].clone()
		if spec.exprs is []SelectSublist {
			// A reference, because -autofree frees a copy, and spec owns the
			// item.
			item := unsafe { &spec.exprs[if i < spec.exprs.len { i } else { 0 }] }
			if item is DerivedColumn {
				reference := item.column_reference() or { return UpdatableView{}, false }
				from_column = reference.sub_entity_name.clone()
			}
		}
		// A copy, because -autofree frees both maps.
		columns[column] = base_columns[from_column].clone()
	}

	return UpdatableView{
		table:         table
		columns:       columns
		checked_views: checked_views
	}, true
}

// view_target is the view that an INSERT, UPDATE or DELETE changes, or none
// when name is a table.
fn (mut conn Connection) view_target(name Identifier, params map[string]Value) !(UpdatableView, bool) {
	view, catalog_name := conn.find_view(name) or { return UpdatableView{}, false }
	// -autofree does not free the second value (updatable_view copies it).
	defer {
		$if autofree {
			unsafe { catalog_name.free() }
		}
	}

	return conn.updatable_view(view, catalog_name, params)!, true
}

// resolve_target_identifier is the full name of the table or view that an
// INSERT, UPDATE or DELETE changes.
fn (mut conn Connection) resolve_target_identifier(name Identifier) !Identifier {
	// The full name of a view is the same as the name of its schema (see
	// find_view).
	if conn.is_view(name) {
		return conn.resolve_schema_identifier(name)!
	}

	return conn.resolve_table_identifier(name, false)
}

// base_column is the column of the base table for a column of the view.
fn (v UpdatableView) base_column(column_name string) !string {
	return v.columns[column_name] or {
		return sqlstate_42703(v.view.name, column_name) // column does not exist
	}
}

// base_rows returns the row of the base table that each row read through the
// view came from.
fn (mut conn Connection) base_rows(target UpdatableView, rows []Row) ![]Row {
	if rows.len == 0 {
		return []Row{}
	}

	// Indexes and locals, because -autofree does not free the copy of each row
	// of a for-in loop, or a call result in an expression. It never frees a
	// local map (https://github.com/vlang/v/issues/33839), so by_id has the
	// positions of the rows.
	all_rows := conn.catalog_for(target.table).storage.read_rows(target.table)!
	mut by_id := map[string]int{}
	defer {
		drop_map(mut by_id)
	}
	for i in 0 .. all_rows.len {
		key := all_rows[i].id.hex()
		by_id[key] = i
		// -autofree does not free a local that is only a key (the map has a
		// copy).
		$if autofree {
			unsafe { key.free() }
		}
	}

	mut base_rows := []Row{cap: rows.len}
	for i in 0 .. rows.len {
		key := rows[i].id.hex()
		j := by_id[key] or { return error('row of view ${target.view.name} not found') }
		// -autofree does not free a local that is only a key.
		$if autofree {
			unsafe { key.free() }
		}
		base_rows << all_rows[j]
	}

	return base_rows
}
