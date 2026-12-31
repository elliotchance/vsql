module vsql

// ISO/IEC 9075-2:2023, 7.6, <table reference>
//
// This file contains the table references in FROM.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.17.11, Range variables

struct Correlation {
	name    Identifier
	columns []Identifier
	// degree is the number of columns of a view, when it is not zero. The query
	// of the view can have more columns than at CREATE VIEW (see
	// create_view_plan). vsql leaves out these columns.
	degree int
}

struct TablePrimary {
	body        TablePrimaryBody
	correlation Correlation
	// with_query is set when the table primary is a <query name> that vsql
	// reads like a derived table (see table_or_query_name_primary). It
	// identifies its <with list element>, so that each read of it has the same
	// result (see WithResult).
	with_query voidptr
}

type TableReference = QualifiedJoin | TablePrimary

fn (e TableReference) pstr(params map[string]Value) string {
	match e {
		QualifiedJoin {
			natural := if e.specification is NaturalJoin { 'NATURAL ' } else { '' }
			return '${e.left_table.pstr(params)} ${natural}${e.join_type} JOIN ${e.right_table.pstr(params)} ${e.specification.pstr(params)}'.trim_right(' ')
		}
		TablePrimary {
			mut s := match e.body {
				Identifier { e.body.str() }
				QueryExpression { '(${e.body.pstr(params)})' }
				TableFunction { e.body.pstr(params) }
				JsonTable { e.body.pstr(params) }
				RecursiveQueryReference { e.body.query.name.str() }
			}

			if e.correlation.name.sub_entity_name != '' {
				s += ' AS ${e.correlation.name}'
			}

			if e.correlation.columns.len > 0 {
				mut columns := []string{}
				for column in e.correlation.columns {
					columns << column.str()
				}
				s += ' (${columns.join(', ')})'
			}

			return s
		}
	}
}

enum JoinType {
	inner
	left
	right
	full
}

fn (t JoinType) str() string {
	return match t {
		.inner { 'INNER' }
		.left { 'LEFT' }
		.right { 'RIGHT' }
		.full { 'FULL' }
	}
}

// left_table and right_table are references because a TableReference can be a
// QualifiedJoin, and V stores a sum type's value inline.
struct QualifiedJoin {
	left_table    &TableReference
	join_type     JoinType
	right_table   &TableReference
	specification JoinSpecification
	// cross is true for a comma or CROSS JOIN. Its specification is always
	// TRUE, so the planner can also add a WHERE condition to it (see
	// add_where_join_condition).
	cross bool
}

// A JoinSpecification is an ON condition, the columns of a USING, or NATURAL.
type JoinSpecification = BooleanValueExpression | NaturalJoin | []Identifier

// NaturalJoin is a NATURAL join, which has no ON or USING.
struct NaturalJoin {}

fn (e JoinSpecification) pstr(params map[string]Value) string {
	return match e {
		BooleanValueExpression {
			'ON ${e.pstr(params)}'
		}
		NaturalJoin {
			''
		}
		[]Identifier {
			columns := e.map(it.str())
			'USING (${columns.join(', ')})'
		}
	}
}

fn new_qualified_join(left_table &TableReference, join_type JoinType, right_table &TableReference, specification JoinSpecification) QualifiedJoin {
	return QualifiedJoin{left_table, join_type, right_table, specification, false}
}

// new_cross_join is a comma in FROM: the same as an inner join with a condition
// that is always true.
//
// ISO/IEC 9075-2:2023, 7.5, <from clause>, General Rules, 1.b
fn (mut p Parser) new_cross_join(left_table &TableReference, right_table &TableReference) QualifiedJoin {
	return QualifiedJoin{left_table, .inner, right_table, true_condition(p.box(true_primary())), true}
}

// new_cross_join is Parser.new_cross_join for a join that the planner makes
// (see comma_join_order). The statement owns the TRUE (see Connection.plan_ref).
fn (mut conn Connection) new_cross_join(left_table &TableReference, right_table &TableReference) QualifiedJoin {
	return QualifiedJoin{left_table, .inner, right_table, true_condition(conn.plan_ref(true_primary())), true}
}

// true_primary is the TRUE of true_condition. The caller puts it on the heap
// (see Parser.box and Connection.plan_ref).
fn true_primary() BooleanPrimary {
	return BooleanPrimary(BooleanPredicand(NonparenthesizedValueExpressionPrimary(ValueSpecification(new_boolean_value(true)))))
}

// true_condition is a search condition that is always TRUE. primary is a
// true_primary.
fn true_condition(primary &BooleanPrimary) BooleanValueExpression {
	return BooleanValueExpression{
		term: BooleanTerm{
			factor: new_boolean_test(primary, false, none, false)
		}
	}
}

// column_name_list is a <column name list>: column names separated by commas.
fn (mut p Parser) column_name_list() ![]Identifier {
	mut columns := []Identifier{}
	columns << p.column_name()!
	for p.accept(token_operator_comma) {
		columns << p.column_name()!
	}

	return columns
}

// table_reference is a <table reference>: a table_factor, or a joined table. The
// joins are left associative, except that the right of a JOIN (with a
// join_specification) is a whole table_reference, so "a JOIN b JOIN c ON x ON
// y" is "a JOIN (b JOIN c ON x) ON y".
fn (mut p Parser) table_reference() !TableReference {
	mut left := p.table_factor_or_parenthesized_joined_table()!
	for {
		match p.peek() {
			token_cross {
				p.pos++
				p.expect(token_join)!
				// ISO/IEC 9075-2:2023, 7.10, <joined table>, Conformance Rules, 1
				p.flag('F407')
				right := p.box_result[TableReference](p.table_factor_or_parenthesized_joined_table()!)
				left = TableReference(p.new_cross_join(p.box[TableReference](left), right))
			}
			token_natural {
				p.pos++
				join_type := p.join_type() or { JoinType.inner }
				p.expect(token_join)!
				// ISO/IEC 9075-2:2023, 7.10, <joined table>, Conformance Rules, 2
				p.flag('F405')
				right := p.box_result[TableReference](p.table_factor_or_parenthesized_joined_table()!)
				left = TableReference(new_qualified_join(p.box[TableReference](left), join_type, right,
					NaturalJoin{}))
			}
			token_join, token_inner, token_left, token_right, token_full {
				join_type := p.join_type() or { JoinType.inner }
				p.expect(token_join)!
				right := p.box_result[TableReference](p.table_reference()!)
				left = TableReference(new_qualified_join(p.box[TableReference](left), join_type, right,
					p.join_specification()!))
			}
			else {
				return left
			}
		}
	}
}

// table_factor_or_parenthesized_joined_table is a table_factor, or a joined
// table in parentheses. The parser tries a <derived table> first (see
// parenthesized). If that is not possible, it is a joined table in
// parentheses, such as "((SELECT 1) AS t JOIN u ON TRUE)".
fn (mut p Parser) table_factor_or_parenthesized_joined_table() !TableReference {
	if p.peek() != token_operator_left_paren {
		return TableReference(p.table_primary()!)
	}
	if p.at_subquery(0) {
		mark := p.mark()
		if primary := p.table_primary() {
			return TableReference(primary)
		} else {
			if err !is ParseUnhandled {
				return err
			}
		}
		p.reset(mark)
	}

	return TableReference(p.parenthesized_joined_table()!)
}

// parenthesized_joined_table is a joined table in parentheses (it cannot be
// only a table_factor), with one or more parentheses.
fn (mut p Parser) parenthesized_joined_table() !QualifiedJoin {
	p.expect(token_operator_left_paren)!
	reference := p.table_reference()!
	p.expect(token_operator_right_paren)!
	if reference is QualifiedJoin {
		return reference
	}

	return unhandled()
}

// table_primary is a <table primary>: a table (or query name), a table function
// or a derived table, with a correlation name or not. A derived table without
// a name is not in the standard (V201-02).
fn (mut p Parser) table_primary() !TablePrimary {
	if p.peek() == token_operator_left_paren {
		// ISO/IEC 9075-2:2023, 7.6, <table reference>, Conformance Rules, 6
		subquery := p.table_subquery()!
		p.flag('F591')
		correlation := p.correlation_or_recognition()!
		if correlation.name.sub_entity_name == '' {
			// ISO/IEC 9075-2:2023, 7.6, <table reference>, Format
			p.flag(vsql_derived_table_without_name)
			return subquery
		}
		return TablePrimary{
			body:        subquery.body
			correlation: correlation
		}
	}

	// A JSON_TABLE must have a correlation name.
	//
	// ISO/IEC 9075-2:2023, 7.6, <table reference>, Format
	if p.peek() == token_json_table {
		table := p.json_table()!
		correlation := p.correlation_or_recognition()!
		if correlation.name.sub_entity_name == '' {
			return sqlstate_42601('JSON_TABLE needs a correlation name')
		}
		return TablePrimary{
			body:        table
			correlation: correlation
		}
	}

	// A function call in FROM, such as GENERATE_SERIES(1, 3), is a vsql
	// extension (see TableFunction). Its name cannot have a qualifier, because
	// "FROM a.b" is a table until the "(" after it.
	if p.peek_at(1) == token_operator_left_paren {
		name := new_function_identifier(p.identifier()!.identifier)!
		function := TableFunction{
			name: name
			args: p.sql_argument_list()!
		}
		return TablePrimary{
			body:        function
			correlation: p.correlation_or_recognition()!
		}
	}

	name := p.table_name()!
	correlation := p.correlation_or_recognition()!

	return p.table_or_query_name_primary(name, correlation)
}

// correlation_or_recognition is the correlation name of a table (if there is
// one), and its column names. When a left parenthesis comes after ILIKE, the
// lexer cannot know that ILIKE is a name (see is_ilike_operator). But here, it
// cannot be an operator.
fn (mut p Parser) correlation_or_recognition() !Correlation {
	mut name := Identifier{}
	if p.peek() == token_operator_ilike && p.peek_at(1) == token_operator_left_paren {
		p.pos++
		name = new_column_identifier('ILIKE')!
	} else if p.accept(token_as) || p.at_identifier() {
		name = p.correlation_name()!
	} else {
		return Correlation{}
	}

	if !p.accept(token_operator_left_paren) {
		return Correlation{
			name: name
		}
	}
	columns := p.column_name_list()!
	p.expect(token_operator_right_paren)!

	return Correlation{
		name:    name
		columns: columns
	}
}
