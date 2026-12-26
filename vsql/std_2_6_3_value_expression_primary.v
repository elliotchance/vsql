module vsql

// ISO/IEC 9075-2:2023, 6.3, <value expression primary>
//
// This file contains the value expressions that have their own delimiters, such
// as a column reference or an expression in parentheses.

type ValueExpressionPrimary = NonparenthesizedValueExpressionPrimary
	| ParenthesizedValueExpression

fn (e ValueExpressionPrimary) pstr(params map[string]Value) string {
	return fold_text(e.pstr_unfolded(params), params)
}

fn (e ValueExpressionPrimary) pstr_unfolded(params map[string]Value) string {
	return match e {
		ParenthesizedValueExpression, NonparenthesizedValueExpressionPrimary {
			e.pstr(params)
		}
	}
}

fn (e ValueExpressionPrimary) compile(mut c Compiler) !BoundExpr {
	return c.keep_fold(e, e.compile_unfolded(mut c)!)
}

fn (e ValueExpressionPrimary) compile_unfolded(mut c Compiler) !BoundExpr {
	match e {
		ParenthesizedValueExpression, NonparenthesizedValueExpressionPrimary {
			return e.compile(mut c)!
		}
	}
}

// e is a reference because a ValueExpression can contain a
// ParenthesizedValueExpression, and V stores a sum type's value inline.
struct ParenthesizedValueExpression {
	e &ValueExpression
}

// parenthesized_value_expression boxes e (see Parser.box), so that the
// AstBoxes of the statement own it.
fn (mut p Parser) parenthesized_value_expression(e ValueExpression) ParenthesizedValueExpression {
	return ParenthesizedValueExpression{p.box(e)}
}

fn (e ParenthesizedValueExpression) pstr(params map[string]Value) string {
	return '(${e.e.pstr(params)})'
}

fn (e ParenthesizedValueExpression) compile(mut c Compiler) !BoundExpr {
	return e.e.compile(mut c)!
}

// new_ref copies v to the heap. Put a new_ref of a sum type in a local variable
// before you give it to a function. If you give it directly to a parameter that
// is a reference, V gives the address of the reference instead
// (https://github.com/vlang/v/issues/33103).
//
// With -autofree it is a deep copy (see own_copy). The cause is that v is
// frequently part of a different value that frees it, for example the name of
// a column.
// It is not copied with "*p = v", because -autofree then frees what the
// parameter has (no small repro yet).
fn new_ref[T](v T) &T {
	mut p := unsafe { &T(voidptr(vcalloc(int(sizeof(T))))) }
	$if autofree {
		unsafe {
			*p = own_copy(&v)
		}
	} $else {
		unsafe {
			*p = v
		}
	}
	return p
}

// The biggest types are references, so that this type (and each expression
// that contains it) is small. The parser copies each node of the syntax tree
// many times while it builds the tree.
type NonparenthesizedValueExpressionPrimary = &AggregateFunction
	| &CollateExpression
	| &CurrentCollationSpecification
	| &DiagnosticsFunction
	| &GreatestOrLeastFunction
	| &Identifier
	| &JsonArrayConstructor
	| &JsonObjectConstructor
	| &JsonParse
	| &JsonQuery
	| &JsonScalar
	| &JsonSerialize
	| &JsonSimplifiedAccessor
	| &JsonValueFunction
	| &NextValueExpression
	| &RoutineInvocation
	| CaseExpression
	| CaseOperand
	| CastSpecification
	| Subquery
	| ValueSpecification

fn (e NonparenthesizedValueExpressionPrimary) pstr(params map[string]Value) string {
	return fold_text(e.pstr_unfolded(params), params)
}

fn (e NonparenthesizedValueExpressionPrimary) pstr_unfolded(params map[string]Value) string {
	return match e {
		ValueSpecification, &Identifier, &AggregateFunction, &RoutineInvocation, CaseExpression,
		CaseOperand, CastSpecification, &GreatestOrLeastFunction, &NextValueExpression, Subquery,
		&DiagnosticsFunction, &JsonArrayConstructor, &JsonObjectConstructor, &JsonParse, &JsonQuery,
		&JsonScalar, &JsonSerialize, &JsonSimplifiedAccessor, &JsonValueFunction,
		&CollateExpression, &CurrentCollationSpecification {
			e.pstr(params)
		}
	}
}

fn (e NonparenthesizedValueExpressionPrimary) compile(mut c Compiler) !BoundExpr {
	return c.keep_fold(e, e.compile_unfolded(mut c)!)
}

fn (e NonparenthesizedValueExpressionPrimary) compile_unfolded(mut c Compiler) !BoundExpr {
	match e {
		ValueSpecification, &Identifier, &AggregateFunction, CaseExpression, CaseOperand,
		CastSpecification, &GreatestOrLeastFunction, &NextValueExpression, &RoutineInvocation,
		Subquery, &DiagnosticsFunction, &JsonArrayConstructor, &JsonObjectConstructor, &JsonParse,
		&JsonQuery, &JsonScalar, &JsonSerialize, &JsonSimplifiedAccessor, &JsonValueFunction,
		&CollateExpression, &CurrentCollationSpecification {
			return e.compile(mut c)!
		}
	}
}

// value_expression_primary is a <value expression primary>: a
// nonparenthesized_value_expression_primary, a value expression in parentheses
// or a subquery. Casts can come after each of these (see cast_suffixes).
//
// The tokens after it decide what it is a part of, and the caller decides this
// (see Operand). A nonparenthesized one, or a boolean_value_expression in
// parentheses, is a boolean_predicand alone.
fn (mut p Parser) value_expression_primary() !ValueExpressionPrimary {
	if p.peek() != token_operator_left_paren {
		// Locals, because -autofree does not free a call result that is an
		// argument. The call result is a local before the cast, because
		// -autofree does not free a cast of a call result that is passed to
		// cast_suffixes (https://github.com/vlang/v/issues/35100).
		primary := p.nonparenthesized_value_expression_primary()!
		nonparenthesized := ValueExpressionPrimary(primary)
		result := p.cast_suffixes(nonparenthesized)!
		return result
	}

	item := p.parenthesized(false)!
	primary := item.primary or { return unhandled() }

	return p.cast_suffixes(primary)!
}

// A ParenItem is the item in parentheses where the parser expects a value (see
// Parser.parenthesized). Only one field is set.
struct ParenItem {
	// primary is a value expression in parentheses, or a subquery.
	primary ?ValueExpressionPrimary
	// elements are the elements of a row, which has more than one.
	elements []ContextuallyTypedRowValueConstructorElement
	// specification is a NULL or DEFAULT alone, which is permitted only in a
	// row of VALUES.
	specification ?ContextuallyTypedValueSpecification
}

// parenthesized is the value, row or subquery in parentheses where the parser
// expects a value (see ParenItem).
//
// A query in parentheses, also in more parentheses, is a subquery. "((SELECT
// 1))" is a subquery of the parenthesized query "(SELECT 1)", not the scalar
// subquery "(SELECT 1)" in parentheses. Thus, the parser tries a subquery first
// when the first token after the parentheses starts a query. If it is not a
// subquery, such as "((SELECT 1) + 1)", the parser reads it again as a value.
//
// The parser reads a row with the elements of a row of VALUES (which permit
// NULL and DEFAULT), see new_explicit_row_value_constructor. It reads the first
// element without the T031 of a value_expression, because it can be the
// boolean_value_expression of a parenthesized_boolean_value_expression.
//
// The parser reads a NULL or DEFAULT alone in parentheses only when
// allow_specification is true (in a row of VALUES). If not, it does not try a
// ")" after it, so that the ")" is not in the expected tokens of the syntax
// error.
fn (mut p Parser) parenthesized(allow_specification bool) !ParenItem {
	if p.at_subquery(0) {
		mark := p.mark()
		if subquery := p.table_subquery() {
			return ParenItem{
				primary: ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(p.new_subquery(subquery.body as QueryExpression)))
			}
		} else {
			if err !is ParseUnhandled {
				return err
			}
		}
		p.reset(mark)
	}

	p.expect(token_operator_left_paren)!
	mut elements := []ContextuallyTypedRowValueConstructorElement{}
	if p.at_contextually_typed_value_specification() {
		specification := p.contextually_typed_value_specification()
		if allow_specification && p.accept(token_operator_right_paren) {
			return ParenItem{
				specification: specification
			}
		}
		elements << ContextuallyTypedRowValueConstructorElement(specification)
	} else {
		e := p.common_or_boolean_value_expression()!
		if p.accept(token_operator_right_paren) {
			return ParenItem{
				primary: ValueExpressionPrimary(p.parenthesized_value_expression(e))
			}
		}
		if e is BooleanValueExpression && is_boolean_operation(e) {
			p.flag('T031')
		}
		elements << ContextuallyTypedRowValueConstructorElement(e)
	}
	p.expect(token_operator_comma)!
	p.add_contextually_typed_row_value_constructor_elements(mut elements)!
	p.expect(token_operator_right_paren)!

	return ParenItem{
		elements: elements
	}
}

// at_subquery reports whether the token n tokens after the next one is a left
// parenthesis that can start a subquery. A token that starts a query must come
// after it, after zero or more left parentheses.
fn (mut p Parser) at_subquery(n int) bool {
	if p.peek_at(n) != token_operator_left_paren {
		return false
	}
	mut i := n + 1
	for p.peek_at(i) == token_operator_left_paren {
		i++
	}

	return p.peek_at(i) in [token_select, token_values, token_table, token_with]
}

// cast_suffixes is the primary e, followed by any number of suffixes. A suffix
// is a PostgreSQL cast (V303-01) such as "x::INT", a JSON simplified accessor
// (see json_simplified_accessor) such as "x[0]", or a <collate clause> (see
// CollateExpression).
fn (mut p Parser) cast_suffixes(e ValueExpressionPrimary) !ValueExpressionPrimary {
	mut primary := e
	for {
		if p.at_json_simplified_accessor_op() {
			primary = p.json_simplified_accessor(primary)!
			continue
		}
		if p.peek() == token_collate {
			// Locals, because -autofree does not free a call result or a struct
			// literal that is an argument.
			collation := p.collate_clause(true)!
			collate := CollateExpression{
				expr:      p.box(primary)
				collation: collation
			}
			primary = ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(p.box(collate)))
			continue
		}
		if !p.accept(token_operator_double_colon) {
			break
		}
		p.flag(vsql_double_colon_cast)
		operand := p.box[CastOperand](CastOperand(ValueExpression(CommonValueExpression(DatetimePrimary(primary)))))
		primary = ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(new_cast_specification(operand, p.predefined_type_and_character_set()!)))
	}

	return primary
}

// nonparenthesized_value_expression_primary is a
// <nonparenthesized value expression primary>. cast_suffixes reads a cast
// after it, but not "NULL::type", because NULL alone is not a value.
fn (mut p Parser) nonparenthesized_value_expression_primary() !NonparenthesizedValueExpressionPrimary {
	token := p.peek()
	match token {
		token_literal_identifier {
			return p.column_reference_or_routine_invocation()!
		}
		token_count, token_avg, token_max, token_min, token_sum, token_every, token_any_value,
		token_some, token_any, token_stddev_pop, token_stddev_samp, token_var_samp, token_var_pop,
		token_covar_pop, token_covar_samp, token_corr, token_regr_slope, token_regr_intercept,
		token_regr_count, token_regr_r2, token_regr_avgx, token_regr_avgy, token_regr_sxx,
		token_regr_syy, token_regr_sxy, token_listagg, token_rank, token_dense_rank,
		token_percent_rank, token_cume_dist, token_percentile_cont, token_percentile_disc,
		token_json_arrayagg, token_json_objectagg {
			node := p.aggregate_function()!
			return NonparenthesizedValueExpressionPrimary(p.box[AggregateFunction](node))
		}
		token_case, token_nullif, token_coalesce {
			return NonparenthesizedValueExpressionPrimary(p.case_expression()!)
		}
		token_if {
			if p.peek_at(1) == token_operator_left_paren {
				return NonparenthesizedValueExpressionPrimary(p.case_expression()!)
			}
			return p.column_reference_or_routine_invocation()!
		}
		token_cast {
			return NonparenthesizedValueExpressionPrimary(p.cast_specification()!)
		}
		token_collation {
			return NonparenthesizedValueExpressionPrimary(p.box_result(p.current_collation_specification()!))
		}
		token_json {
			node := p.json_parse()!
			return NonparenthesizedValueExpressionPrimary(p.box(node))
		}
		token_json_array {
			node := p.json_array_constructor()!
			return NonparenthesizedValueExpressionPrimary(p.box(node))
		}
		token_json_object {
			node := p.json_object_constructor()!
			return NonparenthesizedValueExpressionPrimary(p.box(node))
		}
		token_json_query {
			node := p.json_query()!
			return NonparenthesizedValueExpressionPrimary(p.box(node))
		}
		token_json_scalar {
			node := p.json_scalar()!
			return NonparenthesizedValueExpressionPrimary(p.box(node))
		}
		token_json_serialize {
			node := p.json_serialize()!
			return NonparenthesizedValueExpressionPrimary(p.box(node))
		}
		token_json_value {
			node := p.json_value_function()!
			return NonparenthesizedValueExpressionPrimary(p.box(node))
		}
		token_greatest, token_least {
			node := p.greatest_or_least_function()!
			return NonparenthesizedValueExpressionPrimary(p.box(node))
		}
		token_next {
			if p.peek_at(1) == token_value {
				node := p.next_value_expression()!
				return NonparenthesizedValueExpressionPrimary(p.box(node))
			}
			return p.column_reference_or_routine_invocation()!
		}
		token_left, token_right {
			// LEFT and RIGHT (V404-16 and V404-17) are functions and also
			// joins (see routine_name). Without a "(", they are a syntax
			// error.
			node := p.routine_invocation()!
			return NonparenthesizedValueExpressionPrimary(p.box(node))
		}
		token_diagnostics {
			// "DIAGNOSTICS (" is always the DIAGNOSTICS function, rather than a
			// routine named DIAGNOSTICS, which is a <non-reserved word>.
			if p.peek_at(1) == token_operator_left_paren {
				node := p.diagnostics_function()!
				return NonparenthesizedValueExpressionPrimary(p.box(node))
			}
			return p.column_reference_or_routine_invocation()!
		}
		token_null {
			// ISO/IEC 9075-2:2023, 6.13, <cast specification> (V303-01)
			p.pos++
			p.expect(token_operator_double_colon)!
			p.flag(vsql_double_colon_cast)
			operand := p.box[CastOperand](CastOperand(NullSpecification{}))
			return NonparenthesizedValueExpressionPrimary(new_cast_specification(operand, p.predefined_type_and_character_set()!))
		}
		else {
			if is_non_reserved_word(token) {
				return p.column_reference_or_routine_invocation()!
			}
			// A local, because -autofree does not free the result of a call
			// with "!" in a sum type cast.
			specification := p.unsigned_value_specification()!
			return NonparenthesizedValueExpressionPrimary(specification)
		}
	}
}

// column_reference_or_routine_invocation is a <column reference>, or a
// <routine invocation> if "(" comes after the identifier chain. A routine
// invocation can also be an <aggregate function>, with a FILTER or WITHIN
// GROUP after it.
fn (mut p Parser) column_reference_or_routine_invocation() !NonparenthesizedValueExpressionPrimary {
	mut i := 1
	for p.peek_at(i) == token_operator_period {
		i += 2
	}
	if p.peek_at(i) != token_operator_left_paren {
		if p.at_json_column_accessor(i) {
			return p.json_column_accessor(i)!
		}
		node := p.column_reference()!
		return NonparenthesizedValueExpressionPrimary(p.box(node))
	}

	routine := p.routine_invocation()!
	if p.peek() == token_filter || p.peek() == token_within {
		node := p.routine_aggregate_function(routine)!
		return NonparenthesizedValueExpressionPrimary(p.box[AggregateFunction](node))
	}

	return NonparenthesizedValueExpressionPrimary(p.box(routine))
}
