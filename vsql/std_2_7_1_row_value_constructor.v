module vsql

// ISO/IEC 9075-2:2023, 7.1, <row value constructor>
//
// Specify a value or list of values to be constructed into a row.

type ContextuallyTypedRowValueConstructor = BooleanValueExpression
	| CommonValueExpression
	| ContextuallyTypedValueSpecification
	| []ContextuallyTypedRowValueConstructorElement

type ContextuallyTypedRowValueConstructorElement = ContextuallyTypedValueSpecification
	| ValueExpression

fn (e ContextuallyTypedRowValueConstructorElement) compile(mut c Compiler) !CompileResult {
	match e {
		ValueExpression, ContextuallyTypedValueSpecification {
			return e.compile(mut c)!
		}
	}
}

type RowValueConstructorPredicand = BooleanPredicand
	| CommonValueExpression
	| ExplicitRowValueConstructor

fn (e RowValueConstructorPredicand) pstr(params map[string]Value) string {
	return match e {
		CommonValueExpression, BooleanPredicand {
			e.pstr(params)
		}
		ExplicitRowValueConstructor {
			'ROW(${e.pstr(params)})'
		}
	}
}

// compile is for a predicand that must be a single value. Only the predicates
// that are defined in terms of a comparison (and IS NULL) can have a row (see
// compile_fields).
fn (e RowValueConstructorPredicand) compile(mut c Compiler) !CompileResult {
	match e {
		CommonValueExpression, BooleanPredicand {
			return e.compile(mut c)!
		}
		ExplicitRowValueConstructor {
			return sqlstate_42601('a row value cannot be used here')
		}
	}
}

// compile_fields compiles each field of the predicand, so a row has one for
// each of its values and anything else is a single field.
fn (e RowValueConstructorPredicand) compile_fields(mut c Compiler) ![]CompileResult {
	return match e {
		ExplicitRowValueConstructor { e.exprs.map(it.compile(mut c)!) }
		CommonValueExpression, BooleanPredicand {
			if e.is_case_operand() {
				c.case_operands.last()
			} else if subquery := subquery_of(e) {
				subquery.compile_fields(mut c)!
			} else {
				[e.compile(mut c)!]
			}
		}
	}
}

// subquery_of returns the subquery that's an entire predicand, such as
// "(SELECT x, y FROM t)", which can be a <row subquery>.
fn subquery_of(e RowValueConstructorPredicand) ?Subquery {
	primary := primary_of(e) or { return none }
	if primary is Subquery {
		return primary
	}

	return none
}

// ExplicitRowValueConstructor is a "ROW (...)". A subquery in a row is a scalar
// subquery, so it must have one column. A <row subquery> is parsed as a
// subquery (see Subquery.compile_fields).
struct ExplicitRowValueConstructor {
	exprs []ValueExpression
}

// new_explicit_row_value_constructor is for a row in parentheses, which is
// parsed with contextually typed elements. NULL and DEFAULT aren't a
// <row value constructor element>, so they're rejected here.
fn new_explicit_row_value_constructor(elements []ContextuallyTypedRowValueConstructorElement) !ExplicitRowValueConstructor {
	mut exprs := []ValueExpression{}
	for element in elements {
		match element {
			ValueExpression { exprs << element }
			ContextuallyTypedValueSpecification {
				return match element {
					DefaultSpecification { sqlstate_42601('unexpected DEFAULT') }
					NullSpecification { sqlstate_42601('unexpected NULL') }
				}
			}
		}
	}

	return ExplicitRowValueConstructor{exprs}
}

fn (e ExplicitRowValueConstructor) pstr(params map[string]Value) string {
	mut values := []string{}
	for expr in e.exprs {
		values << expr.pstr(params)
	}

	return values.join(', ')
}

type RowValueConstructor = BooleanValueExpression
	| CommonValueExpression
	| ExplicitRowValueConstructor

fn (e RowValueConstructor) pstr(params map[string]Value) string {
	return match e {
		CommonValueExpression, BooleanValueExpression, ExplicitRowValueConstructor {
			'ROW(' + e.pstr(params) + ')'
		}
	}
}

fn (e RowValueConstructor) compile(mut c Compiler) !CompileResult {
	match e {
		CommonValueExpression, BooleanValueExpression, ExplicitRowValueConstructor {
			return e.compile(mut c)!
		}
	}
}

// compile_elements compiles each value in the row, so a ROW (or a parenthesized
// list) has one for each column and anything else is a single column.
fn (r RowValueConstructor) compile_elements(mut c Compiler) ![]CompileResult {
	match r {
		ExplicitRowValueConstructor {
			return r.exprs.map(it.compile(mut c)!)
		}
		CommonValueExpression {
			if subquery := subquery_of(RowValueConstructorPredicand(r)) {
				return subquery.compile_fields(mut c)!
			}

			return [r.compile(mut c)!]
		}
		BooleanValueExpression {
			if predicand := boolean_predicand_of(r) {
				if subquery := subquery_of(RowValueConstructorPredicand(predicand)) {
					return subquery.compile_fields(mut c)!
				}
			}

			return [r.compile(mut c)!]
		}
	}
}

fn (r RowValueConstructor) eval_row(mut conn Connection, data Row, params map[string]Value) !Row {
	mut c := Compiler{
		conn:              conn
		params:            params
		aggregation_query: values_aggregation_query(conn)
	}
	mut row := map[string]Value{}
	for i, element in r.compile_elements(mut c)! {
		row['COL${i + 1}'] = element.run(mut conn, data, params)!
	}

	return Row{
		data: new_row_data_from_map(row)
	}
}

fn (e ExplicitRowValueConstructor) compile(mut _ Compiler) !CompileResult {
	// ExplicitRowValueConstructor should never make it to eval because it will
	// be reformatted into a ValuesOperation.
	return sqlstate_42601('missing or invalid expression provided')
}

// row_value_predicand is a <row value predicand> (a <row value constructor
// predicand>) of an operand. An <explicit row value constructor> isn't handled
// yet.
//
// ISO/IEC 9075-2:2023, 7.1, <row value constructor>, Conformance Rules, 5
fn (mut p Parser) row_value_predicand(operand Operand) !RowValueConstructorPredicand {
	if common := operand.common {
		return RowValueConstructorPredicand(common)
	}
	if primary := operand.primary {
		if common := parenthesized_common_value_expression(primary) {
			return RowValueConstructorPredicand(common)
		}
	}
	predicand := boolean_predicand(operand)!
	if is_boolean_operation_predicand(predicand) {
		p.flag('T031')
	}

	return RowValueConstructorPredicand(predicand)
}

// contextually_typed_row_value_constructor is a <contextually typed row value
// constructor>: a row of VALUES. Without F641, a VALUES of an INSERT can only
// have one row, in parentheses.
//
// ISO/IEC 9075-2:2023, 7.3, <table value constructor>, Conformance Rules, 1
fn (mut p Parser) contextually_typed_row_value_constructor() !ContextuallyTypedRowValueConstructor {
	if p.accept(token_row) {
		// ISO/IEC 9075-2:2023, 7.1, <row value constructor>, Conformance Rules, 1
		p.flag('T051')
		p.expect(token_operator_left_paren)!
		elements := p.contextually_typed_row_value_constructor_element_list()!
		p.expect(token_operator_right_paren)!
		return ContextuallyTypedRowValueConstructor(elements)
	}

	if p.peek() in [token_null, token_default] {
		p.flag('F641')
		return ContextuallyTypedRowValueConstructor(p.contextually_typed_value_specification())
	}

	if p.peek() != token_operator_left_paren {
		return p.contextually_typed_row_value_constructor_expression(p.common_or_boolean_value_expression()!)
	}

	// A row in parentheses, or a value in parentheses. Anything after the ")"
	// (such as an operator) isn't handled.
	if p.peek_at(1) in [token_select, token_values, token_table, token_with] {
		return unhandled()
	}
	p.pos++
	if p.peek() in [token_null, token_default] {
		specification := p.contextually_typed_value_specification()
		if p.accept(token_operator_right_paren) {
			p.expect_end_of_row()!
			return ContextuallyTypedRowValueConstructor(specification)
		}
		p.expect(token_operator_comma)!
		mut elements := []ContextuallyTypedRowValueConstructorElement{}
		elements << ContextuallyTypedRowValueConstructorElement(specification)
		elements << p.contextually_typed_row_value_constructor_element_list()!
		p.expect(token_operator_right_paren)!
		p.expect_end_of_row()!
		return ContextuallyTypedRowValueConstructor(elements)
	}

	e := p.value_expression()!
	if p.accept(token_operator_right_paren) {
		p.expect_end_of_row()!
		primary := ValueExpressionPrimary(new_parenthesized_value_expression(e))
		if common := parenthesized_common_value_expression(primary) {
			return p.contextually_typed_row_value_constructor_expression(ValueExpression(common))
		}
		return p.contextually_typed_row_value_constructor_expression(ValueExpression(p.boolean_value_expression_from(Operand{
			primary: primary
		})!))
	}
	p.expect(token_operator_comma)!
	mut elements := []ContextuallyTypedRowValueConstructorElement{}
	elements << ContextuallyTypedRowValueConstructorElement(e)
	elements << p.contextually_typed_row_value_constructor_element_list()!
	p.expect(token_operator_right_paren)!
	p.expect_end_of_row()!

	return ContextuallyTypedRowValueConstructor(elements)
}

// expect_end_of_row checks that a row in parentheses is followed by the next row
// or the end of the statement.
fn (p &Parser) expect_end_of_row() ! {
	if p.pos < p.tokens.len && p.peek() != token_operator_comma {
		return unhandled()
	}
}

// contextually_typed_row_value_constructor_expression is a row of VALUES that's
// a common_value_expression or a boolean_value_expression, which is flagged
// with F641 unless it's in parentheses.
fn (mut p Parser) contextually_typed_row_value_constructor_expression(e ValueExpression) !ContextuallyTypedRowValueConstructor {
	match e {
		CommonValueExpression {
			if !is_parenthesized(e) {
				p.flag('F641')
			}
			return ContextuallyTypedRowValueConstructor(e)
		}
		BooleanValueExpression {
			if !is_parenthesized_boolean(e) {
				p.flag('F641')
			}
			// It's equivalent to ROW ( X ) (7.1, Syntax Rules, 5.a), so X is a <value
			// expression> that's a <boolean value expression>.
			//
			// ISO/IEC 9075-2:2023, 6.29, <value expression>, Conformance Rules, 1
			if is_boolean_operation(e) {
				p.flag('T031')
			}
			return ContextuallyTypedRowValueConstructor(e)
		}
	}
}

// contextually_typed_row_value_constructor_element_list is the elements of a
// row, separated by commas.
fn (mut p Parser) contextually_typed_row_value_constructor_element_list() ![]ContextuallyTypedRowValueConstructorElement {
	mut elements := []ContextuallyTypedRowValueConstructorElement{}
	elements << p.contextually_typed_row_value_constructor_element()!
	for p.accept(token_operator_comma) {
		elements << p.contextually_typed_row_value_constructor_element()!
	}

	return elements
}

// contextually_typed_row_value_constructor_element is an element of a row: a
// value_expression, NULL or DEFAULT.
fn (mut p Parser) contextually_typed_row_value_constructor_element() !ContextuallyTypedRowValueConstructorElement {
	if p.peek() in [token_null, token_default] {
		return ContextuallyTypedRowValueConstructorElement(p.contextually_typed_value_specification())
	}

	return ContextuallyTypedRowValueConstructorElement(p.value_expression()!)
}
