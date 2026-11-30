module vsql

// ISO/IEC 9075-2:2023, 7.4, <table expression>
//
// Specify a table or a grouped table.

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

// table_expression is a <table expression>: a from_clause and a where_clause.
// A GROUP BY and HAVING are left to the LALR parser.
fn (mut p Parser) table_expression() !TableExpression {
	from_clause := p.from_clause()!
	if !p.accept(token_where) {
		return TableExpression{from_clause, none, []Identifier{}, none}
	}

	return TableExpression{from_clause, p.search_condition()!, []Identifier{}, none}
}
