module vsql

// A grouping or ordering operation cannot use a CHARACTER LARGE OBJECT or
// BINARY LARGE OBJECT. vsql can keep these values outside of their row (see
// large_value.v), and reads them only when it must. vsql does not support a
// JSON in a grouping operation (Feature T880) or an ordering operation
// (Feature T881) yet.

// check_grouping_operand returns an error if the declared type of an operand
// of a grouping operation (such as GROUP BY, DISTINCT or UNION) is a large
// object. what describes the operand, such as "column X in GROUP BY".
//
// ISO/IEC 9075-2:2023, 9.12, Grouping operations, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 9.12, Grouping operations, Conformance Rules, 2
fn check_grouping_operand(typ Type, what string) ! {
	if typ.typ in [.is_clob, .is_blob, .is_json] {
		return sqlstate_42601('${what} cannot be a ${typ.typ}')
	}
}

// check_ordering_operand returns an error if the declared type of an operand
// of an ordering operation (such as ORDER BY, MAX or <) is a large object. what
// describes the operand, such as "expression in ORDER BY".
//
// ISO/IEC 9075-2:2023, 9.14, Ordering operations, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 9.14, Ordering operations, Conformance Rules, 2
fn check_ordering_operand(typ Type, what string) ! {
	if typ.typ in [.is_clob, .is_blob, .is_json] {
		return sqlstate_42601('${what} cannot be a ${typ.typ}')
	}
}
