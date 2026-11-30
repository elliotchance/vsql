// ISO/IEC 9075-2:2023, 14.3, <cursor specification>

module vsql

// cursor_specification is a <cursor specification>: a query_expression, which
// is the statement of a query. An <updatability clause> is left to the LALR
// parser. OFFSET and FETCH would be flagged here (see flag_query_expression),
// but query_expression doesn't handle them yet.
fn (mut p Parser) cursor_specification() !Stmt {
	return Stmt(p.query_expression()!)
}
