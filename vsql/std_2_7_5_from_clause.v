// ISO/IEC 9075-2:2023, 7.5, <from clause>

module vsql

// from_clause is a <from clause>. Its table references, separated by commas,
// are cross joins, which are left associative.
fn (mut p Parser) from_clause() !TableReference {
	p.expect(token_from)!
	mut left := new_ref[TableReference](p.table_reference()!)
	for p.accept(token_operator_comma) {
		right := new_ref[TableReference](p.table_reference()!)
		left = new_ref[TableReference](TableReference(new_cross_join(left, right)))
	}

	return *left
}
