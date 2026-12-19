module vsql

// ISO/IEC 9075-2:2023, 14.15, <set clause list>
//
// This file contains the SET clause of an UPDATE.

type UpdateSource = ContextuallyTypedValueSpecification | ValueExpression

// SetClause is a <set clause>: column_name is the <object column>, and source
// is the <update source>.
struct SetClause {
	column_name string
	source      UpdateSource
}

// compile compiles the value of a <set clause>. An aggregate function is not
// permitted, because an UPDATE is not a query, and thus has no group for the
// aggregate function. This is also true for an aggregate function in a
// subquery, if its arguments are only columns of the table of the UPDATE.
//
// ISO/IEC 9075-2:2023, 14.15, <set clause list>, Syntax Rules, 6
// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
fn (e UpdateSource) compile(mut c Compiler) !BoundExpr {
	compiled := match e {
		ValueExpression, ContextuallyTypedValueSpecification {
			e.compile(mut c)!
		}
	}

	if compiled.contains_agg {
		return sqlstate_42601('an aggregate function cannot be used in SET')
	}

	return compiled
}

// set_clause_list is a <set clause list>: <set clause>s separated by commas.
fn (mut p Parser) set_clause_list() ![]SetClause {
	mut clauses := []SetClause{}
	clauses << p.set_clause()!
	for p.accept(token_operator_comma) {
		clauses << p.set_clause()!
	}

	return clauses
}

// set_clause is a <set clause>: a column (an <object column>) and its
// <update source>.
fn (mut p Parser) set_clause() !SetClause {
	// Locals, because -autofree does not free a call result that has a field
	// read, or that is in a struct.
	column := p.column_name()!
	p.expect(token_operator_equals)!
	source := p.update_source()!

	return SetClause{column.sub_entity_name, source}
}

// update_source is an <update source>: a value_expression, NULL or DEFAULT.
fn (mut p Parser) update_source() !UpdateSource {
	if p.peek() in [token_null, token_default] {
		return UpdateSource(p.contextually_typed_value_specification())
	}

	return UpdateSource(p.value_expression()!)
}
