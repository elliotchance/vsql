module vsql

// A grouping or ordering operation cannot use a CHARACTER LARGE OBJECT or
// BINARY LARGE OBJECT. vsql can keep these values outside of their row (see
// large_value.v), and reads them only when it must. A JSON can be in a
// grouping operation (Feature T880) or an ordering operation (Feature T881).

// check_grouping_operand returns an error if the declared type of an operand
// of a grouping operation (such as GROUP BY, DISTINCT or UNION) is a large
// object. what describes the operand, such as "column X in GROUP BY". A JSON
// is Feature T880.
//
// ISO/IEC 9075-2:2023, 9.12, Grouping operations, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 9.12, Grouping operations, Conformance Rules, 2
fn check_grouping_operand(mut conn Connection, typ Type, what string) ! {
	if typ.typ in [.is_clob, .is_blob] {
		return sqlstate_42601('${what} cannot be a ${typ.typ}')
	}
	if conn.flagging && typ.typ == .is_json {
		conn.flag('T880')
	}
}

// check_ordering_operand returns an error if the declared type of an operand
// of an ordering operation (such as ORDER BY, MAX or <) is a large object. what
// describes the operand, such as "expression in ORDER BY". A JSON is Feature
// T881.
//
// ISO/IEC 9075-2:2023, 9.14, Ordering operations, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 9.14, Ordering operations, Conformance Rules, 2
fn check_ordering_operand(mut conn Connection, typ Type, what string) ! {
	if typ.typ in [.is_clob, .is_blob] {
		return sqlstate_42601('${what} cannot be a ${typ.typ}')
	}
	if conn.flagging && typ.typ == .is_json {
		conn.flag('T881')
	}
}
