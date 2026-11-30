module vsql

// ISO/IEC 9075-2:2023, 6.29, <value expression>
//
// Specify a value.

type ValueExpression = BooleanValueExpression | CommonValueExpression

fn (e ValueExpression) pstr(params map[string]Value) string {
	return match e {
		CommonValueExpression, BooleanValueExpression {
			e.pstr(params)
		}
	}
}

fn (e ValueExpression) compile(mut c Compiler) !CompileResult {
	match e {
		CommonValueExpression, BooleanValueExpression {
			return e.compile(mut c)!
		}
	}
}

type CommonValueExpression = CharacterValueExpression | DatetimePrimary | NumericValueExpression

fn (e CommonValueExpression) pstr(params map[string]Value) string {
	return match e {
		NumericValueExpression, CharacterValueExpression, DatetimePrimary {
			e.pstr(params)
		}
	}
}

fn (e CommonValueExpression) compile(mut c Compiler) !CompileResult {
	match e {
		NumericValueExpression, CharacterValueExpression, DatetimePrimary {
			return e.compile(mut c)!
		}
	}
}

// An Operand is an operand of a predicate or a boolean operator, before it's
// known which: a common_value_expression (with an operator), or a
// value_expression_primary on its own, so only one of them is set. See
// Parser.operand. It isn't a sum type, because a ValueExpressionPrimary can
// also be inside a CommonValueExpression.
struct Operand {
	common  ?CommonValueExpression
	primary ?ValueExpressionPrimary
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
// (which a boolean_value_expression in parentheses doesn't have).
//
// A value_expression_primary on its own could be a numeric, string, datetime
// or boolean expression, its type decides which. The parser can't know the
// type, so a common_value_expression must have an operator that makes it one
// of these, and anything else is a boolean_value_expression (see
// boolean_predicand). The exception is a common_value_expression in
// parentheses, which can't be a boolean_value_expression. It's a
// DatetimePrimary because that's how it was parsed before (any type works).
fn (mut p Parser) common_or_boolean_value_expression() !ValueExpression {
	if p.peek() == token_not {
		return ValueExpression(p.boolean_value_expression()!)
	}

	operand := p.operand()!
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

// parenthesized_common_value_expression is the common_value_expression of a
// common_value_expression in parentheses, or none if e isn't one.
fn parenthesized_common_value_expression(e ValueExpressionPrimary) ?CommonValueExpression {
	if e is ParenthesizedValueExpression {
		if e.e is CommonValueExpression {
			return CommonValueExpression(DatetimePrimary(ValueExpressionPrimary(e)))
		}
	}

	return none
}

// at_boolean_operator reports whether the next token continues an operand as a
// boolean_value_expression: a predicate, a boolean test, AND or OR.
fn (p &Parser) at_boolean_operator() bool {
	return p.peek() in [token_operator_equals, token_operator_not_equals, token_operator_bang_equals,
		token_operator_less_than, token_operator_greater_than, token_operator_less_equals,
		token_operator_greater_equals, token_is, token_is_true, token_is_false, token_is_unknown,
		token_is_not_true, token_is_not_false, token_is_not_unknown, token_and, token_or]
}

// operand is an operand of a predicate or a boolean operator (see Operand). An
// operand with an arithmetic operator is a numeric_value_expression, and with a
// concatenation_operator it's a character_value_expression. They can't be
// mixed without parentheses, since an operand of one is a primary.
fn (mut p Parser) operand() !Operand {
	if p.peek() in [token_operator_plus, token_operator_minus] {
		return Operand{
			common: CommonValueExpression(p.numeric_value_expression(p.factor()!)!)
		}
	}

	// A <datetime value function> on its own is a datetime_value_expression,
	// and with an arithmetic operator it's a numeric_primary (see
	// numeric_primary_of_datetime).
	if is_datetime_value_function(p.peek()) {
		f := p.datetime_value_function()!
		if p.peek() in [token_operator_plus, token_operator_minus, token_operator_asterisk,
			token_operator_solidus] {
			return Operand{
				common: CommonValueExpression(p.numeric_value_expression(NumericPrimary(f))!)
			}
		}
		return Operand{
			common: CommonValueExpression(DatetimePrimary(f))
		}
	}

	primary := p.value_expression_primary()!
	match p.peek() {
		token_operator_plus, token_operator_minus, token_operator_asterisk, token_operator_solidus {
			return Operand{
				common: CommonValueExpression(p.numeric_value_expression(NumericPrimary(primary))!)
			}
		}
		token_operator_double_pipe {
			return Operand{
				common: CommonValueExpression(CharacterValueExpression(p.concatenation(primary)!))
			}
		}
		else {
			return Operand{
				primary: primary
			}
		}
	}
}
