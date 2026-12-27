module vsql

// A VirtualTableProviderFn is the function that gives the rows of a virtual
// table (see Connection.create_virtual_table). Each time that a statement reads
// the table, vsql calls the function until the function calls VirtualTable.done.
pub type VirtualTableProviderFn = fn (mut t VirtualTable) !

// A VirtualTable is the argument of the function that gives the rows of a
// virtual table (see Connection.create_virtual_table). It adds the rows with
// next_values, and ends the table with done().
pub struct VirtualTable {
	create_table_sql  string
	create_table_stmt TableDefinition
	data              VirtualTableProviderFn @[required]
	// features are the features that the SQL Flagger flags when a statement
	// reads the table (see create_flagged_virtual_table).
	features []string
mut:
	// conn is the connection that reads the table. vsql sets it before it
	// calls data (see VirtualTableOperation).
	conn    &Connection = unsafe { nil }
	is_done bool
	rows    []Row
	// wrong_values is the number of values of a row that does not have one
	// value for each column, or -1.
	wrong_values int = -1
	// column_names are the names of the columns, in order. vsql finds them one
	// time for each scan (see reset), not for each row.
	column_names []string
}

fn (mut v VirtualTable) reset() {
	v.is_done = false
	v.rows = []Row{}
	v.wrong_values = -1
	v.column_names = v.create_table_stmt.columns().map(it.name.sub_entity_name)
}

// read calls data until the table has all of its rows.
fn (mut v VirtualTable) read(mut conn Connection) ! {
	v.reset()
	v.conn = conn
	for !v.is_done {
		v.data(mut v)!
	}
}

// add_temporary_rows adds the rows of the same view of the temporary objects (see
// Connection.temporary_view). Some rows are the same in each catalog, such as the
// rows about the INFORMATION_SCHEMA, so it does not add them again.
fn (mut v VirtualTable) add_temporary_rows(temporary VirtualTable) {
	mut seen := map[string]bool{}
	for row in v.rows {
		seen[v.row_key(row)] = true
	}
	for row in temporary.rows {
		mut data := map[string]Value{}
		for name in v.column_names {
			value := row.data.get(name) or { continue }
			data[name] = if !value.is_null && value.typ.typ.is_string()
				&& is_temporary_catalog(value.string_value()) {
				new_varchar_value(permanent_catalog_name(value.string_value()))
			} else {
				value
			}
		}
		new := new_row(data)
		if v.row_key(new) !in seen {
			v.rows << new
		}
	}
}

// row_key is different for rows that have different values.
fn (v &VirtualTable) row_key(row Row) string {
	return v.column_names.map(fn [row] (name string) string {
		value := row.data.get(name) or { return '' }
		text := value.str()

		return '${text.len}:${text}'
	}).join(',')
}

// next_values adds a row, with a value for each column, in order. vsql casts
// each value to the type of its column, like an INSERT (see
// VirtualTableOperation). If the number of values is not the number of
// columns, the table ends, and the statement that reads it fails.
pub fn (mut v VirtualTable) next_values(values []Value) {
	// vsql cannot use the rows, so the table ends. VirtualTableOperation
	// returns the error.
	if values.len != v.column_names.len {
		v.wrong_values = values.len
		v.is_done = true
		return
	}

	mut row := map[string]Value{}
	for i, name in v.column_names {
		row[name] = values[i]
	}
	v.rows << new_row(row)
}

// done ends the table, so vsql does not call the function again until the
// table is read again. The rows that it added are still used.
pub fn (mut v VirtualTable) done() {
	v.is_done = true
}

// table is the definition of the virtual table (from its CREATE TABLE), with
// each column fully qualified.
pub fn (v VirtualTable) table() Table {
	// Like a table from the file, each column is fully qualified (see
	// TableDefinition.table).
	table_name := v.create_table_stmt.table_name
	mut columns := []Column{}
	for column in v.create_table_stmt.columns() {
		columns << Column{
			...column
			name:     Identifier{
				catalog_name:    table_name.catalog_name
				schema_name:     table_name.schema_name
				entity_name:     table_name.entity_name
				sub_entity_name: column.name.sub_entity_name
			}
			features: information_schema_column_features(table_name, column.name.sub_entity_name)
		}
	}

	return Table{
		name:       table_name
		columns:    columns
		is_virtual: true
	}
}

// A VirtualTableOperation reads all rows from a virtual table.
struct VirtualTableOperation {
	table_name string
	table      VirtualTable
	// temporary is the same view of the temporary objects, see
	// Connection.temporary_view.
	temporary ?VirtualTable
mut:
	conn &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &VirtualTableOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &VirtualTableOperation) connection() &Connection {
	return o.conn
}

fn (o VirtualTableOperation) str() string {
	return 'VIRTUAL TABLE ${o.table_name} (${o.table.create_table_stmt.columns()})'
}

fn (o VirtualTableOperation) columns() Columns {
	return o.table.table().columns
}

fn (mut o VirtualTableOperation) execute(_ []Row) ![]Row {
	mut vt := o.table
	vt.read(mut o.conn)!
	if view := o.temporary {
		mut temporary := view
		temporary.read(mut o.conn)!
		vt.add_temporary_rows(temporary)
	}

	columns := o.columns()
	if vt.wrong_values >= 0 {
		return sqlstate_42601('virtual table ${o.table_name} has ${columns.len} ${pluralize(columns.len, 'column')}, but a row has ${vt.wrong_values} ${pluralize(vt.wrong_values, 'value')}')
	}

	mut new_rows := []Row{}
	for row in vt.rows {
		mut data := map[string]Value{}
		for column in columns {
			name := column.name.sub_entity_name
			value := row.data.get(name) or { return sqlstate_xx000('missing value for ${name}') }
			check_store_assignment(value, column.typ)!
			// A value has the type of its column, as in a row of a base table.
			data[column.name.id()] = Value{
				...cast(mut o.conn, 'for column ${name}', value, column.typ)!
				typ: column.typ
			}
		}

		new_rows << new_row(data)
	}

	return new_rows
}
