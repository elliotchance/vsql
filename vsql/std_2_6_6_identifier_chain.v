module vsql

// ISO/IEC 9075-2:2023, 6.6, <identifier chain>
//
// This file contains an identifier chain (names with periods between them), and
// finds what it refers to.

// IdentifierChain wraps a single string that contains the chain of one or more
// identifiers, such as: "Foo".bar."BAZ"
struct IdentifierChain {
	identifier string
}

// identifier_chain is an <identifier chain>: identifiers separated by periods,
// as one IdentifierChain.
fn (mut p Parser) identifier_chain() !IdentifierChain {
	// Locals, because -autofree does not free a call result whose field is
	// appended (https://github.com/vlang/v/issues/34967).
	mut parts := []string{}
	first := p.identifier_name()!
	parts << first
	for p.accept(token_operator_period) {
		name := p.identifier_name()!
		parts << name
	}

	return IdentifierChain{parts.join('.')}
}
