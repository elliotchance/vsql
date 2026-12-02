module vsql

// ISO/IEC 9075-2:2023, 11.21, <drop identity property clause>
//
// This file contains DROP IDENTITY, which changes an identity column into a
// usual column.

struct DropIdentityPropertyClause {}

// execute returns the column without its identity (ALWAYS or BY DEFAULT) and
// its sequence. AlterColumnDefinition drops the current value of the sequence.
// The column keeps its values and its NOT NULL. After this, you can drop that
// NOT NULL like all other NOT NULLs.
//
// ISO/IEC 9075-2:2023, 11.21, <drop identity property clause>, General Rules, 1 and 2
fn (c DropIdentityPropertyClause) execute(column Column) Column {
	return Column{
		...column
		identity: none
	}
}
