module vsql

import strings

// ISO/IEC 9075-2:2023, 7.4, <table expression>
//
// This file contains the table expressions: FROM, WHERE, GROUP BY and HAVING.

struct TableExpression {
	from_clause   TableReference
	where_clause  ?BooleanValueExpression
	group_clause  []Identifier
	having_clause ?BooleanValueExpression
}

// pstr uses a builder and a local for each part, because -autofree frees
// neither the old value of "s +=" nor a call result in an interpolation.
fn (e TableExpression) pstr(params map[string]Value) string {
	mut sb := strings.new_builder(64)
	from := e.from_clause.pstr(params)
	sb.write_string('FROM ')
	sb.write_string(from)

	if where := e.where_clause {
		condition := where.pstr(params)
		sb.write_string(' WHERE ')
		sb.write_string(condition)
	}

	if e.group_clause.len > 0 {
		sb.write_string(' GROUP BY ')
		for i in 0 .. e.group_clause.len {
			if i > 0 {
				sb.write_string(', ')
			}
			column := e.group_clause[i].str()
			sb.write_string(column)
		}
	}

	if having := e.having_clause {
		condition := having.pstr(params)
		sb.write_string(' HAVING ')
		sb.write_string(condition)
	}

	return sb.str()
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
