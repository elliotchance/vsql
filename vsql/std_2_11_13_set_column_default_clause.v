module vsql

// ISO/IEC 9075-2:2023, 11.13, <set column default clause>
//
// This file contains SET DEFAULT, which sets the default of a column.

struct SetColumnDefaultClause {
	default_clause DefaultClause
}

// execute returns the column with the new default, which is checked the same
// way as the default of a column of a CREATE TABLE. The default is in boxes,
// the definition boxes of the catalog, like the default of a table that vsql
// reads from the file. Thus the catalog frees it.
//
// ISO/IEC 9075-2:2023, 11.13, <set column default clause>, General Rules, 2
fn (c SetColumnDefaultClause) execute(mut conn Connection, mut boxes AstBoxes, column Column) !Column {
	// A deep copy, and not a struct update, because with -autofree a struct
	// update shares the fields of column, and both free them. Each assignment
	// frees the field that it replaces.
	mut new_column := column.clone()
	unsafe {
		new_column.default_value = box_in(mut boxes, c.default_clause.option)
		new_column.default_text = c.default_clause.text.clone()
	}
	check_default_clause(mut conn, new_column)!

	return new_column
}
