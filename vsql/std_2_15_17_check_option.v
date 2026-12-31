module vsql

// ISO/IEC 9075-2:2023, 15.17, Checking of views that specify CHECK OPTION
//
// After an INSERT or UPDATE through a view, each new or changed row of the base
// table must be visible through some views. These are the views with CHECK
// OPTION that the statement went through (the view, or a view that the view
// reads). If not, it is a with check option violation (44000), and the
// statement fails.
//
// ISO/IEC 9075-2:2023, 15.13, Effect of inserting a table into a viewed table, General Rules, 3.b.i
// ISO/IEC 9075-2:2023, 15.16, Effect of replacing some rows in a viewed table, General Rules, 3.b.i
//
// The check of a view with CASCADED CHECK OPTION uses the WHERE of each view
// that it reads. Thus, it also covers each view with CHECK OPTION that it
// reads. The check of a view with LOCAL CHECK OPTION does not use the WHERE of
// the views that it reads (also in a subquery). Thus, vsql also checks the
// next view with CHECK OPTION that it reads. There are no subviews (S081).
//
// ISO/IEC 9075-2:2023, 15.17, Checking of views that specify CHECK OPTION, General Rules, 4.b.iii.5
//
// To check the rows, vsql reads the view and finds each new row by its id. A
// row that vsql reads through the view keeps its id (see
// ExprOperation.execute).
// The result is the same as a comparison of the number of new rows in the view
// with the number of new rows.
//
// ISO/IEC 9075-2:2023, 15.17, Checking of views that specify CHECK OPTION, General Rules, 4, 4.c, 4.d, 4.e.i, 4.e.ii and 4.f
//
// vsql checks only the rows that the INSERT or UPDATE wrote, and not the rows
// that a referential action (such as ON UPDATE CASCADE) changed after it.
//
// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 18

// check_view_option returns a with check option violation (44000) if a row (of
// the base table of target, after the INSERT or UPDATE) is not visible through
// the views with CHECK OPTION of target.
fn (mut conn Connection) check_view_option(target UpdatableView, rows []Row) ! {
	if target.checked_views.len == 0 || rows.len == 0 {
		return
	}

	// The names in checked_views are of views that exist, see updatable_view.
	mut seen := []map[string]bool{}
	for name in target.checked_views {
		view, _ := conn.catalog_for(name).storage.find_view(name.storage_id())!
		seen << conn.view_row_ids(name, view)!
		if view.check_option == 'CASCADED' {
			break
		}
	}

	table := conn.catalog_for(target.table).storage.table(target.table.storage_id())
	for row in rows {
		// The id of a row of a table with a PRIMARY KEY is its key, which the
		// statement can change.
		mut new_row := row
		new_row.object_key(table)!
		for i, ids in seen {
			if new_row.id.hex() !in ids {
				return sqlstate_44000(target.checked_views[i])
			}
		}
	}
}

// view_row_ids are the ids of the rows of the view called name, see
// check_view_option.
fn (mut conn Connection) view_row_ids(name Identifier, view View) !map[string]bool {
	without_view_where := conn.without_view_where
	conn.without_view_where = view.check_option == 'LOCAL'
	defer {
		conn.without_view_where = without_view_where
	}

	mut plan := conn.plan(view_query_plan(mut conn, name, view.query_expression(mut conn)!, map[string]Value{})!)
	mut ids := map[string]bool{}
	for row in plan.execute([]Row{})! {
		ids[row.id.hex()] = true
	}

	return ids
}
