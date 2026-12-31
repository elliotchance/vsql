module vsql

// ISO/IEC 9075-2:2023, 11.13, <set column default clause>
//
// This file contains SET DEFAULT, which sets the default of a column.

struct SetColumnDefaultClause {
	default_clause DefaultClause
}

// execute returns the column with the new default, which is checked the same
// way as the default of a column of a CREATE TABLE. The default goes into
// boxes, which the catalog owns.
//
// ISO/IEC 9075-2:2023, 11.13, <set column default clause>, General Rules, 2
fn (c SetColumnDefaultClause) execute(mut conn Connection, mut boxes AstBoxes, column Column) !Column {
	new_column := Column{
		...column
		default_value: box_in(mut boxes, c.default_clause.option)
		default_text:  c.default_clause.text
	}
	check_default_clause(mut conn, new_column)!

	return new_column
}
