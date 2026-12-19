module vsql

// ISO/IEC 9075-2:2023, 6.29, <value expression>
//
// This file contains the value expressions, which calculate a value.

type ValueExpression = BooleanValueExpression | CommonValueExpression

fn (e ValueExpression) pstr(params map[string]Value) string {
	return match e {
		CommonValueExpression, BooleanValueExpression {
			e.pstr(params)
		}
	}
}

// value_expressions_pstr is the pstr of each expression, separated by commas.
// Use it instead of a map() and join(), because -autofree does not free the
// array of a map() that is a receiver. It is manualfree, so it frees the
// parts.
@[manualfree]
fn value_expressions_pstr(exprs []ValueExpression, params map[string]Value) string {
	mut parts := []string{cap: exprs.len}
	for i in 0 .. exprs.len {
		parts << exprs[i].pstr(params)
	}
	s := parts.join(', ')
	$if autofree {
		unsafe { parts.free() }
	}

	return s
}

fn (e ValueExpression) compile(mut c Compiler) !BoundExpr {
	match e {
		CommonValueExpression, BooleanValueExpression {
			return e.compile(mut c)!
		}
	}
}

type CommonValueExpression = CharacterValueExpression | DatetimePrimary | NumericValueExpression

fn (e CommonValueExpression) pstr(params map[string]Value) string {
	return fold_text(e.pstr_unfolded(params), params)
}

fn (e CommonValueExpression) pstr_unfolded(params map[string]Value) string {
	return match e {
		NumericValueExpression, CharacterValueExpression, DatetimePrimary {
			e.pstr(params)
		}
	}
}

fn (e CommonValueExpression) compile(mut c Compiler) !BoundExpr {
	return c.keep_fold(e, e.compile_unfolded(mut c)!)
}

fn (e CommonValueExpression) compile_unfolded(mut c Compiler) !BoundExpr {
	match e {
		NumericValueExpression, CharacterValueExpression, DatetimePrimary {
			return e.compile(mut c)!
		}
	}
}

// parenthesized_common_value_expression is the common_value_expression of a
// common_value_expression in parentheses, or none if e is not one.
fn parenthesized_common_value_expression(e ValueExpressionPrimary) ?CommonValueExpression {
	if e is ParenthesizedValueExpression {
		if e.e is CommonValueExpression {
			return CommonValueExpression(DatetimePrimary(ValueExpressionPrimary(e)))
		}
	}

	return none
}

// An Operand is an operand of a predicate or a boolean operator, before the
// parser knows which one. It is one of these, so only one field is set (see
// Parser.operand):
//
// - A common_value_expression (with an operator).
// - A value_expression_primary alone.
// - A row (an explicit_row_value_constructor).
//
// It is not a sum type, because a ValueExpressionPrimary can also be in a
// CommonValueExpression.
struct Operand {
	common  ?CommonValueExpression
	primary ?ValueExpressionPrimary
	row     ?ExplicitRowValueConstructor
}

// value_expression is a <value expression>. A boolean_value_expression with an
// operator (or a predicate) is flagged with T031.
//
// ISO/IEC 9075-2:2023, 6.29, <value expression>, Conformance Rules, 1
// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, Conformance Rules, 1
fn (mut p Parser) value_expression() !ValueExpression {
	e := p.common_or_boolean_value_expression()!
	if e is BooleanValueExpression && is_boolean_operation(e) {
		p.flag('T031')
	}

	return e
}

// common_or_boolean_value_expression is a common_value_expression or a
// boolean_value_expression, the same as value_expression, but without its flag
// (which a boolean_value_expression in parentheses does not have).
fn (mut p Parser) common_or_boolean_value_expression() !ValueExpression {
	if p.peek() in [token_not, token_exists, token_unique, token_json_exists] {
		return ValueExpression(p.boolean_value_expression()!)
	}

	operand := p.operand()!
	return p.common_or_boolean_from(operand)!
}

// common_or_boolean_from is a common_or_boolean_value_expression after the
// parser read its first operand.
//
// A value_expression_primary alone can be a numeric, string, datetime or
// boolean expression. Its type decides which. The parser cannot know the type.
// Thus, a common_value_expression must have an operator or a function that
// makes it one of these, and all other expressions are a
// boolean_value_expression (see boolean_predicand). But a
// common_value_expression in parentheses cannot be a boolean_value_expression.
// It is a DatetimePrimary, as in the earlier parser (all types work).
fn (mut p Parser) common_or_boolean_from(operand Operand) !ValueExpression {
	if !p.at_boolean_operator() {
		if common := operand.common {
			return ValueExpression(common)
		}
		if primary := operand.primary {
			if common := parenthesized_common_value_expression(primary) {
				return ValueExpression(common)
			}
		}
	}

	return ValueExpression(p.boolean_value_expression_from(operand)!)
}

// at_boolean_operator reports whether the next token continues an operand as a
// boolean_value_expression: a predicate, a boolean test, AND or OR.
fn (mut p Parser) at_boolean_operator() bool {
	return p.at_predicate()
		|| p.peek() in [token_is_true, token_is_false, token_is_unknown, token_is_not_true,
			token_is_not_false, token_is_not_unknown, token_and, token_or]
}

// at_predicate reports whether the next token is the start of the rest of a
// predicate, after its row_value_predicand (see predicate_part_2).
fn (mut p Parser) at_predicate() bool {
	return match p.peek() {
		token_operator_equals, token_operator_not_equals, token_operator_bang_equals,
		token_operator_less_than, token_operator_greater_than, token_operator_less_equals,
		token_operator_greater_equals, token_is, token_between, token_in, token_like,
		token_operator_ilike, token_similar, token_like_regex, token_match, token_overlaps {
			true
		}
		token_not {
			p.peek_at(1) in [token_between, token_in, token_like, token_operator_ilike, token_similar,
				token_like_regex]
		}
		token_format {
			p.at_json_predicate()
		}
		else {
			false
		}
	}
}

// operand is an operand of a predicate or a boolean operator (see Operand).
//
// The kind of operand depends on what it has:
//
// - With an arithmetic operator (or a <numeric value function>, or an
//   <interval qualifier>), it is a numeric_value_expression.
// - With a concatenation_operator (or a <string value function>), it is a
//   character_value_expression. An expression cannot mix these two kinds
//   without parentheses, because an operand of one is a primary.
// - A <datetime value function>, or an expression with a time zone, is a
//   datetime_value_expression alone. With an arithmetic operator, it is a
//   numeric_primary (see numeric_primary_of_datetime).
fn (mut p Parser) operand() !Operand {
	token := p.peek()
	if token in [token_operator_plus, token_operator_minus] {
		factor := p.factor()!
		return Operand{
			common: CommonValueExpression(p.numeric_value_expression_from(factor)!)
		}
	}
	if is_numeric_value_function(token) {
		function := p.numeric_value_function()!
		return Operand{
			common: CommonValueExpression(p.numeric_value_expression_from(function)!)
		}
	}
	if is_string_value_function(token) {
		// A local, because -autofree does not free a call result that becomes a
		// sum type.
		function := p.string_value_function()!
		first := CharacterPrimary(function)
		if p.peek() == token_operator_double_pipe {
			return Operand{
				common: CommonValueExpression(CharacterValueExpression(p.concatenation(first)!))
			}
		}
		return Operand{
			common: CommonValueExpression(CharacterValueExpression(first))
		}
	}
	if is_datetime_value_function(token) {
		mut e := DatetimePrimary(p.datetime_value_function()!)
		if p.peek() == token_at {
			e = p.time_zone(e)!
		}
		return p.datetime_operand(e)!
	}
	if token == token_row {
		return Operand{
			row: p.explicit_row_value_constructor()!
		}
	}
	if token == token_operator_left_paren {
		item := p.parenthesized(false)!
		if primary := item.primary {
			return p.operand_after_primary(primary)!
		}
		return Operand{
			row: new_explicit_row_value_constructor(item.elements)!
		}
	}

	primary := p.value_expression_primary()!
	return p.operand_after_primary(primary)!
}

// operand_after_primary is the operand that starts with the primary. An
// operator can come after the primary (see operand).
fn (mut p Parser) operand_after_primary(primary ValueExpressionPrimary) !Operand {
	e := p.cast_suffixes(primary)!
	match p.peek() {
		token_year, token_month, token_day, token_hour, token_minute, token_second {
			interval := p.interval_qualified_primary(e)!
			return Operand{
				common: CommonValueExpression(p.numeric_value_expression_from(interval)!)
			}
		}
		token_at {
			return p.datetime_operand(p.time_zone(DatetimePrimary(e))!)!
		}
		token_operator_plus, token_operator_minus, token_operator_asterisk, token_operator_solidus {
			return Operand{
				common: CommonValueExpression(p.numeric_value_expression_from(NumericPrimary(e))!)
			}
		}
		token_operator_double_pipe {
			return Operand{
				common: CommonValueExpression(CharacterValueExpression(p.concatenation(CharacterPrimary(e))!))
			}
		}
		else {
			return Operand{
				primary: e
			}
		}
	}
}

// datetime_operand is the operand that starts with a datetime_factor that is
// not only a value_expression_primary (see operand).
fn (mut p Parser) datetime_operand(e DatetimePrimary) !Operand {
	if p.peek() in [token_operator_plus, token_operator_minus, token_operator_asterisk,
		token_operator_solidus] {
		return Operand{
			common: CommonValueExpression(p.numeric_value_expression_from(numeric_primary_of_datetime(e))!)
		}
	}

	return Operand{
		common: CommonValueExpression(e)
	}
}

// value_expression_list is value expressions separated by commas.
fn (mut p Parser) value_expression_list() ![]ValueExpression {
	mut list := []ValueExpression{}
	list << p.value_expression()!
	for p.accept(token_operator_comma) {
		list << p.value_expression()!
	}

	return list
}

// value_expression_list_of is a list of one value expression.
fn value_expression_list_of(e ValueExpression) []ValueExpression {
	mut list := []ValueExpression{cap: 1}
	list << e

	return list
}
