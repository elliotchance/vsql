module vsql

// Without -autofree (or -d ownership), V does not declare IClone, and copies of
// a Table, Index or Column can share memory, because the garbage collector
// frees it. With -autofree, IClone gives Table, Index and Column a deep clone()
// (see Storage.find_table and Table.column).
//
// A struct update copies from table.clone() and not from table ("Table{
// ...table.clone() }"). The cause is that -autofree copies the fields of table
// into the new struct, but does not move them, and then frees table (no small
// repro yet).
interface IClone {}

// The copy of a Table has its own arrays and maps, because the caller can
// change an element of the copy (for example "new_table.columns[i] = column").
// The elements are shared.
fn (t Table) clone() Table {
	return Table{
		...t
		check_constraints:    t.check_constraints.clone()
		unique_constraints:   t.unique_constraints.clone()
		not_null_names:       t.not_null_names.clone()
		deferrable_not_nulls: t.deferrable_not_nulls.clone()
		foreign_keys:         t.foreign_keys.clone()
		columns:              t.columns.clone()
		primary_key:          t.primary_key.clone()
	}
}

fn (c Column) clone() Column {
	return c
}
