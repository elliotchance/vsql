// ISO/IEC 9075-2:2023, 6.7, <column reference>

module vsql

// column_reference is a <column reference>, which is a <basic identifier
// chain>.
fn (mut p Parser) column_reference() !Identifier {
	return new_column_identifier(p.identifier_chain()!.identifier)!
}
