module vsql

// ISO/IEC 9075-2:2023, 7.1, <row value constructor>
//
// This file contains the row value constructors, which make a row from one or
// more values.

type ContextuallyTypedRowValueConstructor = BooleanValueExpression
	| CommonValueExpression
	| ContextuallyTypedValueSpecification
	| []ContextuallyTypedRowValueConstructorElement

type ContextuallyTypedRowValueConstructorElement = ContextuallyTypedValueSpecification
	| ValueExpression

fn (e ContextuallyTypedRowValueConstructorElement) compile(mut c Compiler) !BoundExpr {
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
fn (e RowValueConstructorPredicand) compile(mut c Compiler) !BoundExpr {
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
fn (e RowValueConstructorPredicand) compile_fields(mut c Compiler) ![]BoundExpr {
	match e {
		ExplicitRowValueConstructor {
			return compile_all(e.exprs, mut c)!
		}
		CommonValueExpression, BooleanPredicand {
			if e.is_case_operand() {
				// Each use gets its own copy of the fields (see Let).
				// An index, because -autofree does not free the copy of last().
				return c.case_operands[c.case_operands.len - 1].clone()
			}
			if subquery := subquery_of(e) {
				return subquery.compile_fields(mut c)!
			}
			// A local, because -autofree leaks the array when the call fails (vlang/v#34160).
			element := e.compile(mut c)!
			return [element]
		}
	}
}

// is_subquery is true if subquery_of returns a subquery. The subquery is a
// local, because -autofree does not free an option that is compared to none.
fn is_subquery(e RowValueConstructorPredicand) bool {
	// A check without primary_of, because -autofree does not free the copy of
	// the primary that it returns when it is not a subquery.
	if e is BooleanPredicand {
		if e is NonparenthesizedValueExpressionPrimary {
			return e is Subquery
		}
		return false
	}
	return if _ := subquery_of(e) { true } else { false }
}

// subquery_of returns the subquery that is all of a predicand, such as
// "(SELECT x, y FROM t)", which can be a <row subquery>.
// boolean_subquery_of is the subquery that is an entire <boolean value
// expression>, or none. A function with locals, because -autofree does not
// free the value of an if unwrap.
fn boolean_subquery_of(e BooleanValueExpression) ?Subquery {
	predicand := boolean_predicand_of(e) or { return none }
	row_predicand := RowValueConstructorPredicand(predicand)
	return subquery_of(row_predicand)
}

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

// new_explicit_row_value_constructor makes the row of a ROW (...) or of a row
// in parentheses. The parser reads the elements as contextually typed
// elements. NULL and DEFAULT are not a <row value constructor element>, so
// they are errors here.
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

fn (e RowValueConstructor) compile(mut c Compiler) !BoundExpr {
	match e {
		CommonValueExpression, BooleanValueExpression, ExplicitRowValueConstructor {
			return e.compile(mut c)!
		}
	}
}

// compile_elements compiles each value in the row, so a ROW (or a parenthesized
// list) has one for each column and anything else is a single column.
fn (r RowValueConstructor) compile_elements(mut c Compiler) ![]BoundExpr {
	match r {
		ExplicitRowValueConstructor {
			return compile_all(r.exprs, mut c)!
		}
		CommonValueExpression {
			if subquery := subquery_of(RowValueConstructorPredicand(r)) {
				return subquery.compile_fields(mut c)!
			}

			// A local, because -autofree leaks the array when the call fails (vlang/v#34160).
			element := r.compile(mut c)!
			return [element]
		}
		BooleanValueExpression {
			if subquery := boolean_subquery_of(r) {
				return subquery.compile_fields(mut c)!
			}

			// A local, because -autofree leaks the array when the call fails (vlang/v#34160).
			element := r.compile(mut c)!
			return [element]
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
	elements := r.compile_elements(mut c)!
	for i in 0 .. elements.len {
		// A local, because -autofree does not free a key that is an
		// interpolation (the map copies it).
		key := 'COL${i + 1}'
		row[key] = elements[i].eval(mut conn, data, params)!
	}

	return Row{
		data: new_row_data_from_map(row)
	}
}

fn (e ExplicitRowValueConstructor) compile(mut _ Compiler) !BoundExpr {
	// vsql changes an ExplicitRowValueConstructor in a VALUES into a
	// ValuesOperation. In other positions, compile returns an error.
	return sqlstate_42601('missing or invalid expression provided')
}

// contextually_typed_row_value_constructor_expression is a row of VALUES that
// is a common_value_expression or a boolean_value_expression. It is flagged
// with F641 if it is not in parentheses.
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
			// It is equivalent to ROW ( X ) (7.1, Syntax Rules, 5.a), so X is a
			// <value expression> that is a <boolean value expression>.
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
	p.add_contextually_typed_row_value_constructor_elements(mut elements)!

	return elements
}

// add_contextually_typed_row_value_constructor_elements appends the elements
// of contextually_typed_row_value_constructor_element_list to elements. It
// does not return an array, because -autofree does not free the array that
// `elements << list` appends.
fn (mut p Parser) add_contextually_typed_row_value_constructor_elements(mut elements []ContextuallyTypedRowValueConstructorElement) ! {
	elements << p.contextually_typed_row_value_constructor_element()!
	for p.accept(token_operator_comma) {
		elements << p.contextually_typed_row_value_constructor_element()!
	}
}

// row_value_predicand is a <row value predicand> (a <row value constructor
// predicand>) of an operand. Each kind of <row value expression> is the <row
// value constructor> of the same kind (ISO/IEC 9075-2:2023, 7.2, <row value
// expression>). A row with more than one value needs F641, and a
// boolean_predicand with an operator needs T031.
//
// ISO/IEC 9075-2:2023, 7.1, <row value constructor>, Conformance Rules, 3 and 5
fn (mut p Parser) row_value_predicand(operand Operand) !RowValueConstructorPredicand {
	if row := operand.row {
		if row.exprs.len > 1 {
			p.flag('F641')
		}
		return RowValueConstructorPredicand(row)
	}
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

// explicit_row_value_constructor is an <explicit row value constructor> that
// starts with ROW, which is flagged with T051. parenthesized reads a row in
// parentheses.
//
// ISO/IEC 9075-2:2023, 7.1, <row value constructor>, Conformance Rules, 1
fn (mut p Parser) explicit_row_value_constructor() !ExplicitRowValueConstructor {
	p.expect(token_row)!
	p.flag('T051')
	p.expect(token_operator_left_paren)!
	elements := p.contextually_typed_row_value_constructor_element_list()!
	p.expect(token_operator_right_paren)!

	return new_explicit_row_value_constructor(elements)!
}

// row_value_constructor is a <row value constructor>, a row of a VALUES that is
// a query: a common_value_expression, a boolean_value_expression, or an
// explicit_row_value_constructor.
fn (mut p Parser) row_value_constructor() !RowValueConstructor {
	if p.peek() in [token_not, token_exists, token_unique, token_json_exists] {
		return RowValueConstructor(p.boolean_value_expression()!)
	}
	operand := p.operand()!
	if row := operand.row {
		if !p.at_boolean_operator() {
			// The row is a copy, because -autofree frees operand at the end,
			// also when the function returns its row.
			return RowValueConstructor(own_value(row))
		}
	}

	e := p.common_or_boolean_from(operand)!

	return match e {
		CommonValueExpression { RowValueConstructor(e) }
		BooleanValueExpression { RowValueConstructor(e) }
	}
}

// contextually_typed_row_value_constructor is a <contextually typed row value
// constructor>: a row of the VALUES of an INSERT, which can have NULL and
// DEFAULT. Without F641, it can only have one row, in parentheses.
//
// ISO/IEC 9075-2:2023, 7.1, <row value constructor>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 7.3, <table value constructor>, Conformance Rules, 1
fn (mut p Parser) contextually_typed_row_value_constructor() !ContextuallyTypedRowValueConstructor {
	if p.accept(token_row) {
		p.flag('T051')
		p.expect(token_operator_left_paren)!
		elements := p.contextually_typed_row_value_constructor_element_list()!
		p.expect(token_operator_right_paren)!
		return ContextuallyTypedRowValueConstructor(elements)
	}

	if p.at_contextually_typed_value_specification() {
		p.flag('F641')
		return ContextuallyTypedRowValueConstructor(p.contextually_typed_value_specification())
	}

	if p.peek() == token_operator_left_paren {
		item := p.parenthesized(true)!
		if specification := item.specification {
			return ContextuallyTypedRowValueConstructor(specification)
		}
		if item.elements.len > 0 {
			return ContextuallyTypedRowValueConstructor(item.elements)
		}
		primary := item.primary or { return unhandled() }
		return p.contextually_typed_row_value_constructor_expression(p.common_or_boolean_from(p.operand_after_primary(primary)!)!)
	}

	expression := p.common_or_boolean_value_expression()!
	return p.contextually_typed_row_value_constructor_expression(expression)
}

// at_contextually_typed_value_specification reports whether the next token is
// a NULL or DEFAULT on its own, which is not a "NULL::type" cast.
fn (mut p Parser) at_contextually_typed_value_specification() bool {
	return p.peek() == token_default
		|| (p.peek() == token_null && p.peek_at(1) != token_operator_double_colon)
}

// contextually_typed_row_value_constructor_element is an element of a row: a
// value_expression, NULL or DEFAULT.
fn (mut p Parser) contextually_typed_row_value_constructor_element() !ContextuallyTypedRowValueConstructorElement {
	if p.at_contextually_typed_value_specification() {
		return ContextuallyTypedRowValueConstructorElement(p.contextually_typed_value_specification())
	}

	return ContextuallyTypedRowValueConstructorElement(p.value_expression()!)
}
