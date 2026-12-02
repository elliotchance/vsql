// ISO/IEC 9075-2:2023, 6.7, <column reference>

module vsql

// column_reference is a <column reference>, which is a
// <basic identifier chain>. It is a part of a sort key (see flag_sort_key).
fn (mut p Parser) column_reference() !Identifier {
	chain := p.identifier_chain()!
	p.sort_key_parts << .column_reference

	return new_column_identifier(chain.identifier)!
}
