module vsql

// A NameScope is how the connection resolves the names that it reads now. A
// part of a statement (such as the query of a view) can have its own NameScope,
// see enter_names. A NameScope never changes. SET CATALOG and SET SCHEMA
// replace the NameScope of the connection.
struct NameScope {
	// catalog is the CURRENT_CATALOG (also known as the database). Its first
	// value is the catalog of the first database that the connection opens.
	catalog string
	// schema is the schema of a table name that has no schema (the
	// CURRENT_SCHEMA). Its first value is 'PUBLIC'.
	schema string
	// next_value_not_allowed is set (to a name such as "UNION" or "a derived
	// table") while vsql plans a query that cannot contain a NEXT VALUE FOR,
	// see Compiler.
	next_value_not_allowed string
	// in_derived_table is set while vsql plans a derived table, but not a
	// subquery in it, see values_aggregation_query.
	in_derived_table bool
	// in_saved_definition is true while vsql uses the definition of a permanent
	// object, such as a view. Its names do not find temporary objects (see
	// temporary_catalog).
	in_saved_definition bool
}

// not_allowed_in is the next_value_not_allowed of a query that object contains.
// The object that contains all of the others stays in the error.
fn (s &NameScope) not_allowed_in(object string) string {
	return if s.next_value_not_allowed == '' { object } else { s.next_value_not_allowed }
}

// enter_names makes the connection use names, until leave_names. It returns the
// NameScope that the connection used before, which leave_names needs.
fn (mut conn Connection) enter_names(names NameScope) &NameScope {
	before := conn.name_scope
	conn.name_scope = &NameScope{
		...names
	}

	return before
}

// leave_names makes the connection use the NameScope that enter_names returned.
fn (mut conn Connection) leave_names(before &NameScope) {
	conn.name_scope = before
}
