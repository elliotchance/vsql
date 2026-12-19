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

//
// v is the copy of the table that a scan owns (see read_rows). -autofree does
// not free what an assignment to a field replaces, so reset frees the old rows
// and names. The rows free their old memory each time they grow.
fn (mut v VirtualTable) reset() {
	$if autofree {
		unsafe {
			v.rows.free()
			v.column_names.free()
		}
	}
	v.is_done = false
	v.rows = []Row{}
	v.wrong_values = -1
	v.column_names = v.create_table_stmt.columns().map(it.name.sub_entity_name)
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
	return Table{
		name:       v.create_table_stmt.table_name
		columns:    v.table_columns()
		is_virtual: true
	}
}

// table_columns are the columns of table(). Like a table from the file, each
// column is fully qualified (see TableDefinition.table).
fn (v VirtualTable) table_columns() []Column {
	table_name := v.create_table_stmt.table_name
	mut columns := []Column{}
	// A local, because -autofree does not free a call result that is the
	// array of a for-in loop.
	definition_columns := v.create_table_stmt.columns()
	for column in definition_columns {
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

	return columns
}

// A VirtualTableOperation reads all rows from a virtual table.
struct VirtualTableOperation {
	table_name string
mut:
	// table is changed in place when the rows are read (see read_rows).
	table VirtualTable
	conn  &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

// new_virtual_table_operation reads the rows of a virtual table. The operation
// has its own copy of the table, so that Plan.free can free it.
fn new_virtual_table_operation(table_name string, table VirtualTable, conn &Connection) VirtualTableOperation {
	return VirtualTableOperation{table_name, table, conn, StepStats{}}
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
	return o.table.table_columns()
}

// execute reads the rows of the virtual table.
fn (mut o VirtualTableOperation) execute(_ []Row) ![]Row {
	rows := o.read_rows() or {
		e := copy_error(err)
		// vsql frees err after the copy, because V never frees an error
		// (https://github.com/vlang/v/issues/33843).
		drop_error(err)
		return e
	}

	return rows
}

fn (mut o VirtualTableOperation) read_rows() ![]Row {
	// A reference, because the operation owns the table, and -autofree frees
	// a copy of it (with the strings that the copy shares) at the end.
	mut vt := &o.table
	vt.reset()
	vt.conn = o.conn
	for !vt.is_done {
		vt.data(mut vt)!
	}

	// V does not free a result that it thinks is part of o, so this frees it.
	mut columns := o.columns()
	defer {
		$if autofree {
			unsafe { columns.free() }
		}
	}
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
			// A local, because -autofree does not free a call result that is
			// the key of a map.
			id := column.name.id()
			data[id] = Value{
				...cast(mut o.conn, value, column.typ)!
				typ: column.typ
			}
		}

		new_rows << new_row(data)
	}

	return new_rows
}

// rows_provider returns the function of a virtual table that has the rows. Each
// call adds the next row. The closure has its own copy of the rows.
fn rows_provider(rows [][]Value) VirtualTableProviderFn {
	return fn [rows] (mut t VirtualTable) ! {
		if t.rows.len < rows.len {
			// A local, because -autofree does not free the copy of an element
			// of a captured array that is an argument.
			values := rows[t.rows.len]
			t.next_values(values)
		} else {
			t.done()
		}
	}
}
