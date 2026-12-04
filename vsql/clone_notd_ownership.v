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

fn (t Table) clone() Table {
	return t
}

fn (i Index) clone() Index {
	return i
}

fn (c Column) clone() Column {
	return c
}
