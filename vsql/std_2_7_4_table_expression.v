module vsql

// ISO/IEC 9075-2:2023, 7.4, <table expression>
//
// This file contains the table expressions: FROM, WHERE, GROUP BY and HAVING.

struct TableExpression {
	from_clause   TableReference
	where_clause  ?BooleanValueExpression
	group_clause  []Identifier
	having_clause ?BooleanValueExpression
}

fn (e TableExpression) pstr(params map[string]Value) string {
	mut s := 'FROM ${e.from_clause.pstr(params)}'

	if where := e.where_clause {
		s += ' WHERE ${where.pstr(params)}'
	}

	if e.group_clause.len > 0 {
		mut columns := []string{}
		for column in e.group_clause {
			columns << column.str()
		}
		s += ' GROUP BY ${columns.join(', ')}'
	}

	if having := e.having_clause {
		s += ' HAVING ${having.pstr(params)}'
	}

	return s
}

// table_expression is a <table expression>: a from_clause, and a where_clause,
// group_by_clause and having_clause if the SQL has them.
//
// ISO/IEC 9075-2:2023, 7.12, <where clause>
// ISO/IEC 9075-2:2023, 7.14, <having clause>
fn (mut p Parser) table_expression() !TableExpression {
	from_clause := p.from_clause()!
	mut where_clause := ?BooleanValueExpression(none)
	if p.accept(token_where) {
		where_clause = p.search_condition()!
	}
	mut group_by := []Identifier{}
	if p.accept(token_group) {
		p.expect(token_by)!
		group_by = p.grouping_element_list()!
	}
	mut having := ?BooleanValueExpression(none)
	if p.accept(token_having) {
		having = p.search_condition()!
	}

	return TableExpression{from_clause, where_clause, group_by, having}
}
