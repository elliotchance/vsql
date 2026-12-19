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

// RoutineScope is the SQL function whose body is compiled, when it is the
// definition of the function (see Compiler.routine). A parameter reference
// that is qualified with the name of the routine uses Feature T325.
struct RoutineScope {
	name       Identifier
	parameters []string
}

// check_qualified_parameter flags T325 for a parameter reference that is
// qualified with the name of the routine, such as f.x or public.f.x. An
// unqualified parameter reference (x) is not flagged.
//
// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Conformance Rules, 1
fn check_qualified_parameter(mut c Compiler, e Identifier) {
	if c.routine.name.entity_name == '' {
		return
	}
	if e.entity_name != c.routine.name.entity_name || e.sub_entity_name !in c.routine.parameters {
		return
	}
	if e.schema_name != '' && e.schema_name != c.routine.name.schema_name {
		return
	}
	if e.catalog_name != '' && e.catalog_name != c.routine.name.catalog_name {
		return
	}

	c.conn.flag('T325')
}

// identifier_chain is an <identifier chain>: identifiers separated by periods,
// as one IdentifierChain.
fn (mut p Parser) identifier_chain() !IdentifierChain {
	mut parts := []string{}
	parts << p.identifier()!.identifier
	for p.accept(token_operator_period) {
		parts << p.identifier()!.identifier
	}

	return IdentifierChain{parts.join('.')}
}
