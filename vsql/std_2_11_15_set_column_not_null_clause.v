module vsql

// ISO/IEC 9075-2:2023, 11.15, <set column not null clause>
//
// This file contains SET NOT NULL, which adds a NOT NULL constraint to a
// column.

struct SetColumnNotNullClause {}

// execute returns the column with NOT NULL. Its constraint gets a name like the
// NOT NULL of a CREATE TABLE, and all of the rows must satisfy it (see
// AlterColumnDefinition.execute). A column that is already NOT NULL does not
// change.
//
// ISO/IEC 9075-2:2023, 11.15, <set column not null clause>, General Rules, 1
fn (c SetColumnNotNullClause) execute(column Column) Column {
	// A deep copy, and not a struct update, because with -autofree a struct
	// update shares the fields of column, and both free them. Each assignment
	// frees the field that it replaces.
	mut new_column := column.clone()
	new_column.not_null = true
	return new_column
}
