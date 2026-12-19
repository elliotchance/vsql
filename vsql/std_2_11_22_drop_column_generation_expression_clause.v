module vsql

// ISO/IEC 9075-2:2023, 11.22, <drop column generation expression clause>
//
// This file contains DROP EXPRESSION, which changes a generated column into a
// base column.

struct DropColumnGenerationExpressionClause {}

// execute returns the column without its generation expression. Thus, vsql
// does not generate its values, and a statement can set them. The rows keep
// their generated values. The column keeps its data type (also when the data
// type came from the expression) and its constraints.
//
// ISO/IEC 9075-2:2023, 11.12, <alter column definition>, Syntax Rules, 8
// ISO/IEC 9075-2:2023, 11.22, <drop column generation expression clause>, General Rules, 1 and 2
fn (c DropColumnGenerationExpressionClause) execute(column Column) !Column {
	_ := column.generated or {
		return sqlstate_42601('column ${column.name.sub_entity_name} is not a generated column')
	}

	// A deep copy, and not a struct update, because with -autofree a struct
	// update shares the fields of column, and both free them. Each assignment
	// frees the field that it replaces.
	mut new_column := column.clone()
	unsafe {
		new_column.generated = none
	}
	return new_column
}
