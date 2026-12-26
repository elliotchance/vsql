module vsql

// ISO/IEC 9075-11:2006, 5.76, VIEWS view
//
// The VIEWS view has a row for each view in the TABLES view (where TABLE_TYPE
// is VIEW), in the same order (Function of ISO/IEC 9075-11:2006, 6.65, VIEWS
// base table). These are the views that CREATE VIEW made, and the views of the
// INFORMATION_SCHEMA. The INFORMATION_SCHEMA describes a view directly after
// CREATE VIEW makes it:
//
// ISO/IEC 9075-2:2023, 11.32, <view definition>, General Rules, 12
//
// VIEW_DEFINITION is the text of the <query expression> of the view
// (Description, 2). The standard shows it only to the owner of the schema of
// the view (5.76, VIEWS view). There are no owners (#732), so vsql always
// shows it. vsql makes the views of the INFORMATION_SCHEMA when you read them,
// not from a <query expression>. Thus, they have no text, and their
// VIEW_DEFINITION is NULL. The standard would also hide it, because the
// INFORMATION_SCHEMA is its own owner (ISO/IEC 9075-11:2006, 5.1,
// INFORMATION_SCHEMA Schema).
//
// CHECK_OPTION is CASCADED or LOCAL for a view with CHECK OPTION. If not, it
// is NONE. You can update and insert into a view that CREATE VIEW made if it
// is simply updatable (see updatable_view), but not the views of the
// INFORMATION_SCHEMA (Description, 3 and 4). INSERTABLE_INTO is the same as
// the IS_INSERTABLE_INTO of the TABLES view.
fn (mut catalog CatalogConnection) register_views_view() ! {
	c := &catalog
	id := information_schema_sql_identifier
	cd := information_schema_character_data
	yn := information_schema_yes_or_no
	catalog.add_information_schema_table('CREATE TABLE VIEWS (
		TABLE_CATALOG ${id} NOT NULL,
		TABLE_SCHEMA ${id} NOT NULL,
		TABLE_NAME ${id} NOT NULL,
		VIEW_DEFINITION ${cd},
		CHECK_OPTION ${cd} NOT NULL,
		IS_UPDATABLE ${yn} NOT NULL,
		INSERTABLE_INTO ${yn} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			for table in c.information_schema_tables(mut t.conn)! {
				if table.is_virtual {
					// A local, because -autofree does not free an array literal that is
					// an argument (https://github.com/vlang/v/issues/33491).
					row_values := [
						new_varchar_value(c.catalog_name), // TABLE_CATALOG
						new_varchar_value(table.name.schema_name), // TABLE_SCHEMA
						new_varchar_value(table.name.entity_name), // TABLE_NAME
						view_definition(c, table)!, // VIEW_DEFINITION
						view_check_option(c, table)!, // CHECK_OPTION
						yes_or_no(table.updatable), // IS_UPDATABLE
						yes_or_no(table.updatable), // INSERTABLE_INTO
					]
					t.next_values(row_values)
				}
			}
			t.done()
		})!
}

// view_check_option is the CHECK_OPTION of the VIEWS view.
fn view_check_option(c &CatalogConnection, table Table) !Value {
	// A local, because -autofree does not free a call result that is an
	// argument of a call that returns an error.
	view_id := table.name.storage_id()
	view, found := c.storage.find_view(view_id)!
	if !found {
		return new_varchar_value('NONE')
	}

	return new_varchar_value(if view.check_option != '' { view.check_option } else { 'NONE' })
}

// view_definition is the VIEW_DEFINITION of the VIEWS view, which is NULL for
// the views of the INFORMATION_SCHEMA.
fn view_definition(c &CatalogConnection, table Table) !Value {
	// A local, because -autofree does not free a call result that is an
	// argument of a call that returns an error.
	view_id := table.name.storage_id()
	view, found := c.storage.find_view(view_id)!
	if !found {
		return new_null_value(.is_varchar)
	}

	text := escape_definition_strings(view.query)
	return new_varchar_value(text)
}

// ISO/IEC 9075-11:2006, 5.73, VIEW_COLUMN_USAGE view
// ISO/IEC 9075-11:2006, 5.74, VIEW_ROUTINE_USAGE view
// ISO/IEC 9075-11:2006, 5.75, VIEW_TABLE_USAGE view
//
// These views have a row for each column, routine or table that the query of
// a view that CREATE VIEW made uses. vsql finds them when it plans the query
// (see Connection.view_usage_of):
//
//   ISO/IEC 9075-11:2006, 6.62, VIEW_COLUMN_USAGE base table
//   ISO/IEC 9075-11:2006, 6.63, VIEW_ROUTINE_USAGE base table
//   ISO/IEC 9075-11:2006, 6.64, VIEW_TABLE_USAGE base table
//
// A table is a base table or a view that the query reads (also a view of the
// INFORMATION_SCHEMA). It is not a table that a different view reads for the
// query. A column is a column of one of those tables that the query references,
// also with *. A routine is a function that create_function registered (see
// vsql_routines), or an SQL function (see SqlFunction), that the query
// invokes. The views of the INFORMATION_SCHEMA do not use the things that
// these views describe.
//
// The standard has only the views of the schemas that the current user owns.
// There are no owners (#732), so these views have all of the views. A
// view that vsql cannot read (such as when a table that it reads was dropped)
// uses nothing.
fn (mut catalog CatalogConnection) register_view_usage_views() ! {
	c := &catalog
	id := information_schema_sql_identifier

	catalog.add_information_schema_table('CREATE TABLE VIEW_COLUMN_USAGE (
		VIEW_CATALOG ${id} NOT NULL,
		VIEW_SCHEMA ${id} NOT NULL,
		VIEW_NAME ${id} NOT NULL,
		TABLE_CATALOG ${id} NOT NULL,
		TABLE_SCHEMA ${id} NOT NULL,
		TABLE_NAME ${id} NOT NULL,
		COLUMN_NAME ${id} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			// Locals and indexes, because -autofree does not free a call result
			// in a for-in loop, or the copy of each element. It also does not
			// free an array literal that is an argument.
			views := c.sorted_views()!
			for i in 0 .. views.len {
				usage := t.conn.view_usage_of(c.catalog_name, views[i]) or { continue }
				for j in 0 .. usage.columns.len {
					column := unsafe { &usage.columns[j] }
					used := [column.schema_name, column.entity_name, column.sub_entity_name]
					row := view_usage_row(c.catalog_name, views[i], used)
					t.next_values(row)
				}
			}
			t.done()
		})!

	catalog.add_information_schema_table('CREATE TABLE VIEW_ROUTINE_USAGE (
		TABLE_CATALOG ${id} NOT NULL,
		TABLE_SCHEMA ${id} NOT NULL,
		TABLE_NAME ${id} NOT NULL,
		SPECIFIC_CATALOG ${id} NOT NULL,
		SPECIFIC_SCHEMA ${id} NOT NULL,
		SPECIFIC_NAME ${id} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			// See VIEW_COLUMN_USAGE.
			views := c.sorted_views()!
			for i in 0 .. views.len {
				usage := t.conn.view_usage_of(c.catalog_name, views[i]) or { continue }
				for j in 0 .. usage.routines.len {
					used := [usage.routines[j].schema_name, usage.routines[j].entity_name]
					row := view_usage_row(c.catalog_name, views[i], used)
					t.next_values(row)
				}
			}
			t.done()
		})!

	catalog.add_information_schema_table('CREATE TABLE VIEW_TABLE_USAGE (
		VIEW_CATALOG ${id} NOT NULL,
		VIEW_SCHEMA ${id} NOT NULL,
		VIEW_NAME ${id} NOT NULL,
		TABLE_CATALOG ${id} NOT NULL,
		TABLE_SCHEMA ${id} NOT NULL,
		TABLE_NAME ${id} NOT NULL
	)',
		fn [c] (mut t VirtualTable) ! {
			// See VIEW_COLUMN_USAGE.
			views := c.sorted_views()!
			for i in 0 .. views.len {
				usage := t.conn.view_usage_of(c.catalog_name, views[i]) or { continue }
				for j in 0 .. usage.tables.len {
					table := unsafe { &usage.tables[j] }
					used := [table.schema_name, table.entity_name]
					row := view_usage_row(c.catalog_name, views[i], used)
					t.next_values(row)
				}
			}
			t.done()
		})!
}

// view_usage_row is a row of one of the usage views: the view, then the catalog
// and the rest of the name of what it uses.
fn view_usage_row(catalog_name string, view View, used []string) []Value {
	mut row := [new_varchar_value(catalog_name), new_varchar_value(view.name.schema_name),
		new_varchar_value(view.name.entity_name), new_varchar_value(catalog_name)]
	// One at a time, because -autofree does not free an array on the right
	// of <<.
	for i in 0 .. used.len {
		row << new_varchar_value(used[i])
	}

	return row
}

// sorted_views are the views of the catalog, ordered by schema and name.
fn (catalog &CatalogConnection) sorted_views() ![]View {
	mut views := catalog.storage.all_views()!.values()
	views.sort_with_compare(fn (a &View, b &View) int {
		if a.name.schema_name != b.name.schema_name {
			return a.name.schema_name.compare(b.name.schema_name)
		}
		return a.name.entity_name.compare(b.name.entity_name)
	})

	return views
}

// ViewUsage is what the query of a view uses (see Connection.view_usage_of).
// Each is in the order of their names.
@[heap]
struct ViewUsage {
mut:
	// tables are the base tables and views that the query reads.
	tables []Identifier
	// columns are the columns of the tables that the query references. The
	// sub_entity_name is the name of the column.
	columns []Identifier
	// routines are the routines that the query invokes. The schema_name is the
	// schema of the routine, and the entity_name is its specific name.
	routines []Identifier
	// correlations are the tables that a table with a correlation name (such
	// as "t AS x (a, b)") reads, by the id of the correlation name. Thus, the
	// columns of the correlation name are the columns of the table.
	correlations map[string]ViewUsageCorrelation
}

// ViewUsageCorrelation is a table with a correlation name, see
// ViewUsage.correlations.
struct ViewUsageCorrelation {
	table Identifier
	// columns are the names of the columns of the table, in the same order as
	// names, the names of the columns with the correlation name.
	columns []string
	names   []string
}

fn (mut u ViewUsage) add_table(name Identifier) {
	table := Identifier{
		schema_name: name.schema_name
		entity_name: name.entity_name
	}
	// A loop with locals, because -autofree does not free a call result that
	// is an operand of a comparison in any().
	table_id := table.storage_id()
	for i in 0 .. u.tables.len {
		id := u.tables[i].storage_id()
		if id == table_id {
			return
		}
	}
	u.tables << table
	u.tables.sort_with_compare(compare_view_usage)
}

fn (mut u ViewUsage) add_correlation(table Table, base_table Identifier, columns []string) {
	// Copies, because the caller owns base_table and columns.
	u.correlations[table.name.id()] = ViewUsageCorrelation{base_table.clone(), columns.clone(), table.column_names()}
}

// add_column adds a column of a table that is in scope, which can be a table
// with a correlation name. It adds only the columns of the tables that the
// query reads, not the columns of a derived table.
fn (mut u ViewUsage) add_column(table_name Identifier, column_name string) {
	// A local, because -autofree does not free a call result that is a map
	// key.
	table_id := table_name.id()
	if table_id in u.correlations {
		// A reference, because -autofree frees a copy, and the map owns the
		// correlation. The correlation has the same columns as its table.
		correlation := unsafe { &u.correlations[table_id] }
		i := correlation.names.index(column_name)
		if i >= 0 && i < correlation.columns.len {
			u.add_table_column(correlation.table, correlation.columns[i])
		}
		return
	}
	u.add_table_column(table_name, column_name)
}

// add_table_column adds the column name of table (see add_column).
fn (mut u ViewUsage) add_table_column(table Identifier, name string) {
	if !u.tables.any(it.schema_name == table.schema_name && it.entity_name == table.entity_name) {
		return
	}

	// Copies, because -autofree frees column, and the caller owns the names.
	column := Identifier{
		schema_name:     table.schema_name.clone()
		entity_name:     table.entity_name.clone()
		sub_entity_name: name.clone()
	}
	if !u.has_column(column) {
		u.columns << column.clone()
		u.columns.sort_with_compare(compare_view_usage)
	}
}

// has_column is true if columns has column. The ids are locals, because
// -autofree does not free a call result in an expression.
fn (u ViewUsage) has_column(column Identifier) bool {
	column_id := column.storage_id()
	for i in 0 .. u.columns.len {
		id := u.columns[i].storage_id()
		if id == column_id {
			return true
		}
	}
	return false
}

fn (mut u ViewUsage) add_routine(schema_name string, specific_name string) {
	routine := Identifier{
		schema_name: schema_name
		entity_name: specific_name
	}
	// A loop with locals, because -autofree does not free a call result that
	// is an operand of a comparison in any().
	routine_id := routine.storage_id()
	for i in 0 .. u.routines.len {
		id := u.routines[i].storage_id()
		if id == routine_id {
			return
		}
	}
	u.routines << routine
	u.routines.sort_with_compare(compare_view_usage)
}

// compare_view_usage has no array literals, because -autofree does not free
// them in a for loop.
fn compare_view_usage(a &Identifier, b &Identifier) int {
	if a.schema_name != b.schema_name {
		return a.schema_name.compare(b.schema_name)
	}
	if a.entity_name != b.entity_name {
		return a.entity_name.compare(b.entity_name)
	}

	return a.sub_entity_name.compare(b.sub_entity_name)
}

// record_column_usage adds a column reference to the usage of the view that
// vsql plans now (see ViewUsage). vsql calls it only after it compiles the
// reference, so the reference is valid.
fn (mut c Compiler) record_column_usage(e Identifier) {
	if isnil(c.conn.view_usage) || e.custom_id != '' {
		return
	}

	// The same order that Identifier.compile_column finds the column.
	tables := c.column_tables(e)

	for _, table in tables {
		if e.is_column_of_table(c.conn, table) {
			c.conn.view_usage.add_column(table.name, e.sub_entity_name)
		}
	}
}

// view_usage_of returns what the query of a view uses, which vsql finds when
// it plans the query. It returns none if vsql cannot plan the query (such as
// when a table that it reads was dropped).
fn (mut conn Connection) view_usage_of(catalog_name string, view View) ?ViewUsage {
	name := view.name.with_catalog_name(catalog_name)
	query, boxes := view.query_expression() or { return no_value[ViewUsage](err) }
	defer {
		free_ast_boxes(boxes)
	}
	previous := conn.view_usage
	mut usage := &ViewUsage{}
	conn.view_usage = usage
	defer {
		conn.view_usage = previous
	}
	// A local, because -autofree does not free an unused call result (it
	// frees the local plan).
	plan := view_query_plan(mut conn, name, query, no_params) or {
		drop_error(err)
		free_view_usage(usage)
		return none
	}
	_ = plan

	return take_view_usage(usage)
}

// ViewUsageBox holds a ViewUsage, so that free_view_usage can free it.
struct ViewUsageBox {
	usage ViewUsage
}

// take_view_usage returns a copy of the values of u, and frees u (but not
// its values). It has no local, because ViewUsage is @[heap].
fn take_view_usage(u &ViewUsage) ViewUsage {
	defer {
		$if autofree {
			unsafe { free(u) }
		}
	}
	return unsafe { *u }
}
