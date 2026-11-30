// ISO/IEC 9075-2:2023, 14.3, <cursor specification>

module vsql

// cursor_specification is a <cursor specification>: a query_expression, which
// is the statement of a query, with an updatability_clause or not.
fn (mut p Parser) cursor_specification() !Stmt {
	query := p.query_expression()!
	p.flag_query_expression(query, .cursor)
	if p.peek() != token_for {
		return Stmt(query)
	}

	updatability := p.updatability_clause()!
	p.flag_updatability_clause(query, CursorProperties{}, updatability)

	return Stmt(new_cursor_specification(query, updatability))
}

// updatability_clause is an <updatability clause>.
fn (mut p Parser) updatability_clause() !UpdatabilityClause {
	p.expect(token_for)!
	if p.accept(token_read) {
		p.expect(token_only)!
		return UpdatabilityClause{}
	}
	p.expect(token_update)!
	if !p.accept(token_of) {
		return UpdatabilityClause{
			for_update: true
		}
	}

	return UpdatabilityClause{true, p.column_name_list()!}
}
