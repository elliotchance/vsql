module vsql

// ISO/IEC 9075-2:2023, 11.16, <drop column not null clause>
//
// This file contains DROP NOT NULL, which removes the NOT NULL constraint of a
// column.

struct DropColumnNotNullClause {}

// execute returns the column without NOT NULL, which drops its constraint (see
// AlterColumnDefinition.execute). A column of the PRIMARY KEY is always NOT
// NULL, so it is an error. A column that is not NOT NULL does not change.
//
// ISO/IEC 9075-2:2023, 11.16, <drop column not null clause>, Syntax Rules, 1 and 4
// ISO/IEC 9075-2:2023, 11.16, <drop column not null clause>, General Rules, 1
fn (c DropColumnNotNullClause) execute(table Table, column Column) !Column {
	if column.name.sub_entity_name in table.primary_key {
		return sqlstate_42601('column ${column.name.sub_entity_name} is in the PRIMARY KEY, so its NOT NULL cannot be dropped')
	}

	// A deep copy, and not a struct update, because with -autofree a struct
	// update shares the fields of column, and both free them. Each assignment
	// frees the field that it replaces.
	mut new_column := column.clone()
	new_column.not_null = false
	return new_column
}
