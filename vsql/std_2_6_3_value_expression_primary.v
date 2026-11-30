module vsql

// ISO/IEC 9075-2:2023, 6.3, <value expression primary>
//
// Specify a value that is syntactically self-delimited.

type ValueExpressionPrimary = NonparenthesizedValueExpressionPrimary
	| ParenthesizedValueExpression

fn (e ValueExpressionPrimary) pstr(params map[string]Value) string {
	return match e {
		ParenthesizedValueExpression, NonparenthesizedValueExpressionPrimary {
			e.pstr(params)
		}
	}
}

fn (e ValueExpressionPrimary) compile(mut c Compiler) !CompileResult {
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

fn new_parenthesized_value_expression(e ValueExpression) ParenthesizedValueExpression {
	return ParenthesizedValueExpression{&e}
}

fn (e ParenthesizedValueExpression) pstr(params map[string]Value) string {
	return '(${e.e.pstr(params)})'
}

fn (e ParenthesizedValueExpression) compile(mut c Compiler) !CompileResult {
	return e.e.compile(mut c)!
}

// new_ref copies v to the heap. A new_ref of a sum type that's passed to a
// function is put in a local first: passed straight to a parameter that's a
// reference, V passes the address of the reference instead
// (https://github.com/vlang/v/issues/33103).
fn new_ref[T](v T) &T {
	mut ptr := unsafe { &T(voidptr(malloc(int(sizeof(T))))) }
	unsafe {
		*ptr = v
	}
	return ptr
}

// The biggest types are references, so that this (and every expression that
// contains it) is small. The parser copies each node of the syntax tree several
// times as it's built.
type NonparenthesizedValueExpressionPrimary = &AggregateFunction
	| &GreatestOrLeastFunction
	| &Identifier
	| &NextValueExpression
	| &RoutineInvocation
	| CaseExpression
	| CaseOperand
	| CastSpecification
	| Subquery
	| ValueSpecification

fn (e NonparenthesizedValueExpressionPrimary) pstr(params map[string]Value) string {
	return match e {
		ValueSpecification, &Identifier, &AggregateFunction, &RoutineInvocation, CaseExpression,
		CaseOperand, CastSpecification, &GreatestOrLeastFunction, &NextValueExpression, Subquery {
			e.pstr(params)
		}
	}
}

fn (e NonparenthesizedValueExpressionPrimary) compile(mut c Compiler) !CompileResult {
	match e {
		ValueSpecification, &Identifier, &AggregateFunction, CaseExpression, CaseOperand,
		CastSpecification, &GreatestOrLeastFunction, &NextValueExpression, &RoutineInvocation,
		Subquery {
			return e.compile(mut c)!
		}
	}
}

// value_expression_primary is a <value expression primary>: a
// nonparenthesized_value_expression_primary, or a value expression in
// parentheses. A query in parentheses (a subquery) or a row isn't handled yet.
//
// What it is part of depends on what follows it, which the caller decides (see
// Operand): a nonparenthesized one, or a boolean_value_expression in
// parentheses, on its own is a boolean_predicand.
fn (mut p Parser) value_expression_primary() !ValueExpressionPrimary {
	if p.peek() != token_operator_left_paren {
		return ValueExpressionPrimary(p.nonparenthesized_value_expression_primary()!)
	}

	if p.peek_at(1) in [token_select, token_values, token_table, token_with] {
		return unhandled()
	}
	p.pos++
	e := p.common_or_boolean_value_expression()!
	p.expect(token_operator_right_paren)!

	return ValueExpressionPrimary(new_parenthesized_value_expression(e))
}

// nonparenthesized_value_expression_primary is a <nonparenthesized value
// expression primary>. Only an <unsigned value specification> and a <column
// reference> are handled so far.
fn (mut p Parser) nonparenthesized_value_expression_primary() !NonparenthesizedValueExpressionPrimary {
	token := p.peek()
	if token == token_literal_identifier || is_non_reserved_word(token) {
		// A name followed by "(" is a <routine invocation>.
		if p.peek_at(1) == token_operator_left_paren {
			return unhandled()
		}
		return NonparenthesizedValueExpressionPrimary(new_ref(p.column_reference()!))
	}

	return NonparenthesizedValueExpressionPrimary(p.unsigned_value_specification()!)
}
