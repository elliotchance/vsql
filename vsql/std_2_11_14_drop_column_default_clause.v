module vsql

// ISO/IEC 9075-2:2023, 11.14, <drop column default clause>
//
// This file contains DROP DEFAULT, which removes the default of a column.

struct DropColumnDefaultClause {}

// execute returns the column without its default, so the default is NULL. The
// column must have a default, which can be an explicit DEFAULT NULL.
//
// ISO/IEC 9075-2:2023, 11.14, <drop column default clause>, Syntax Rules, 2
// ISO/IEC 9075-2:2023, 11.14, <drop column default clause>, General Rules, 1
fn (c DropColumnDefaultClause) execute(column Column) !Column {
	_ := column.default_value or {
		return sqlstate_42601('column ${column.name.sub_entity_name} has no DEFAULT')
	}

	// A deep copy, and not a struct update, because with -autofree a struct
	// update shares the fields of column, and both free them. Each assignment
	// frees the field that it replaces.
	mut new_column := column.clone()
	unsafe {
		new_column.default_value = none
		new_column.default_text = ''
	}
	return new_column
}
