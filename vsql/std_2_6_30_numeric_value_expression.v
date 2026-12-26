module vsql

// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>
//
// This file contains the numeric value expressions: the operators +, -, * and
// /.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.5.3, Operations involving numbers

struct NumericValueExpression {
	n    ?&NumericValueExpression
	op   string
	term Term
}

fn (e NumericValueExpression) pstr(params map[string]Value) string {
	return fold_text(e.pstr_unfolded(params), params)
}

fn (e NumericValueExpression) pstr_unfolded(params map[string]Value) string {
	if n := e.n {
		return '${n.pstr(params)} ${e.op} ${e.term.pstr(params)}'
	}

	return e.term.pstr(params)
}

fn (e NumericValueExpression) compile(mut c Compiler) !BoundExpr {
	return c.keep_fold(e, e.compile_unfolded(mut c)!)
}

fn (e NumericValueExpression) compile_unfolded(mut c Compiler) !BoundExpr {
	mut compiled_term := e.term.compile(mut c)!

	if n := e.n {
		mut compiled_n := n.compile(mut c)!
		datetime_result, is_datetime := c.compile_datetime_arithmetic(compiled_n, e.op,
			compiled_term)!
		if is_datetime {
			return datetime_result
		}

		// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xi
		c.set_pair_types(mut compiled_n, mut compiled_term, same_type)

		return c.compile_arithmetic(e.op, compiled_n, compiled_term, true)!
	}

	return compiled_term
}

struct Term {
	term   ?&Term
	op     string
	factor NumericPrimary
}

fn (e Term) pstr(params map[string]Value) string {
	return fold_text(e.pstr_unfolded(params), params)
}

fn (e Term) pstr_unfolded(params map[string]Value) string {
	if term := e.term {
		return '${term.pstr(params)} ${e.op} ${e.factor.pstr(params)}'
	}

	return e.factor.pstr(params)
}

fn (e Term) compile(mut c Compiler) !BoundExpr {
	return c.keep_fold(e, e.compile_unfolded(mut c)!)
}

fn (e Term) compile_unfolded(mut c Compiler) !BoundExpr {
	mut compiled_factor := e.factor.compile(mut c)!

	if term := e.term {
		mut compiled_term := term.compile(mut c)!
		datetime_result, is_datetime := c.compile_datetime_arithmetic(compiled_term, e.op,
			compiled_factor)!
		if is_datetime {
			return datetime_result
		}

		// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.x
		c.set_pair_types(mut compiled_term, mut compiled_factor, same_type)

		return c.compile_arithmetic(e.op, compiled_term, compiled_factor, false)!
	}

	return compiled_factor
}

// e is a reference because NumericPrimary can be a SignedValueExpressionPrimary,
// and V stores a sum type's value inline.
struct SignedValueExpressionPrimary {
	sign string
	e    &NumericPrimary
}

fn (e SignedValueExpressionPrimary) pstr(params map[string]Value) string {
	return e.sign + e.e.pstr(params)
}

fn (e SignedValueExpressionPrimary) compile(mut c Compiler) !BoundExpr {
	compiled := e.e.compile(mut c)!

	return c.compile_operator('SIGN ${e.sign}', e.sign, [compiled], compiled.typ, compiled.typ,
		compiled.typ)!
}

type NumericPrimary = &TimeZoneExpression
	| DatetimeValueFunction
	| ExtractExpression
	| IntervalQualifiedPrimary
	| RegexFunction
	| RoutineInvocation
	| SignedValueExpressionPrimary
	| ValueExpressionPrimary

fn (e NumericPrimary) pstr(params map[string]Value) string {
	return fold_text(e.pstr_unfolded(params), params)
}

fn (e NumericPrimary) pstr_unfolded(params map[string]Value) string {
	return match e {
		SignedValueExpressionPrimary, ValueExpressionPrimary, RoutineInvocation, ExtractExpression,
		IntervalQualifiedPrimary, DatetimeValueFunction, &TimeZoneExpression, RegexFunction {
			e.pstr(params)
		}
	}
}

fn (e NumericPrimary) compile(mut c Compiler) !BoundExpr {
	return c.keep_fold(e, e.compile_unfolded(mut c)!)
}

fn (e NumericPrimary) compile_unfolded(mut c Compiler) !BoundExpr {
	match e {
		SignedValueExpressionPrimary, ValueExpressionPrimary, RoutineInvocation, ExtractExpression,
		IntervalQualifiedPrimary, DatetimeValueFunction, &TimeZoneExpression, RegexFunction {
			return e.compile(mut c)!
		}
	}
}

// numeric_primary_of_datetime returns the NumericPrimary of a datetime_factor
// that is an operand of datetime arithmetic. A datetime_factor is never only a
// ValueExpressionPrimary (that is already a numeric_primary), so it is a
// datetime value function or has a time zone.
fn numeric_primary_of_datetime(e DatetimePrimary) NumericPrimary {
	if e is DatetimeValueFunction {
		return NumericPrimary(e)
	}

	return NumericPrimary(e as &TimeZoneExpression)
}

fn (e NumericPrimary) value() ?Value {
	if e is ValueExpressionPrimary {
		if e is NonparenthesizedValueExpressionPrimary {
			if e is ValueSpecification {
				if e is Value {
					return e
				}
			}
		}
	}

	return none
}

fn parse_factor_2(sign string, expr &NumericPrimary) !NumericPrimary {
	// A <factor> reads the sign and the <unsigned numeric literal> of a
	// negative number separately. Usually, this is not a problem, because vsql
	// negates the value when it evaluates it. But a literal must get the
	// smallest exact type that can hold the value. A negative range has one
	// more value than its positive range.
	//
	// For example, the range of an INTEGER is -2147483648 to 2147483647. The
	// literal 2147483648 is a BIGINT (because an INTEGER cannot hold it), so
	// its negation is also a BIGINT. But -2147483648 must be an INTEGER. The
	// same is true for the smallest BIGINT.
	if v := expr.value() {
		if sign == '-' {
			if v.typ.typ == .is_bigint && v.int_value() == 2147483648 {
				return ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(ValueSpecification(new_integer_value(-2147483648))))
			}

			if v.typ.typ == .is_numeric
				&& v.numeric_value().equals(new_numeric_from_string('9223372036854775808')) {
				return ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(ValueSpecification(new_bigint_value(-9223372036854775808))))
			}
		}
	}

	return SignedValueExpressionPrimary{sign, expr}
}

// arithmetic_type returns the declared type of a binary arithmetic expression.
// Two numbers of the same category have the more general type. But an exact
// result with a NUMERIC or DECIMAL operand uses exact_arithmetic_type (see
// division_scale for a division). It is an error if its scale is more than the
// maximum (see check_derived_scale). See arithmetic_supertype for an
// exact and an approximate number.
//
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, Syntax Rules, 1
fn arithmetic_type(t1 Type, t2 Type, op string) !Type {
	// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, Syntax Rules, 1.a
	if t := decfloat_supertype(t1, t2) {
		return t
	}

	t1_category, _ := t1.typ.supertype()
	t2_category, _ := t2.typ.supertype()
	if t1_category == 2 && t2_category == 2
		&& (t1.typ in [.is_numeric, .is_decimal] || t2.typ in [.is_numeric, .is_decimal]) {
		return check_derived_scale(exact_arithmetic_type(t1, t2, op))!
	}

	// Two numbers always have a supertype.
	return arithmetic_supertype(t1, t2)!
}

// arithmetic_supertype returns the type that vsql casts the two operands to:
//
// - If one operand is a DECFLOAT, it is a DECFLOAT (see decfloat_supertype).
// - If one operand is approximate, the result is approximate (Syntax Rule
//   1b). Like the rows of a VALUES (9.5 Syntax Rule 3d), that is DOUBLE
//   PRECISION, but REAL if the two operands are REAL.
fn arithmetic_supertype(t1 Type, t2 Type) !Type {
	if t := decfloat_supertype(t1, t2) {
		return t
	}

	if (t1.typ in approximate_types) != (t2.typ in approximate_types) {
		return Type{ typ: .is_double_precision }
	}

	return most_specific_type(t1, t2)
}

// resolve_binary gives e (a + or - of two numbers) a different eval, in place.
// That eval finds the function of the operator only when the types of the
// values change (see ResolvedBinary). A folded expression, and an operator
// that does not exist, are returned as they are.
fn (mut e BoundExpr) resolve_binary() {
	if e.op == fold_op || e.data !is Operator {
		return
	}

	// In place (the fields are not mut). The data of a BoundExpr is inline, and
	// operator is a copy of it (with its own strings). -autofree does not free
	// the old value of a field that is assigned through a reference. Thus, the
	// strings of the old data are freed here.
	old := unsafe { &(e.data as Operator) }
	operator := *old
	$if autofree {
		unsafe {
			old.name.free()
			old.symbol.free()
		}
	}
	unsafe {
		e.eval_fn = eval_resolved_operator
		e.data = ResolvedOperator{operator, ResolvedBinary{}}
	}
}

// compile_arithmetic compiles the binary operator op (such as "+") of a and b.
// If resolve is true, it can choose the operation one time for each pair of
// types (see resolve_binary).
//
// The name and the operands are locals, because -autofree does not free a call
// result or an array literal that is an argument. bound_expr has its own
// copies.
fn (mut c Compiler) compile_arithmetic(op string, a BoundExpr, b BoundExpr, resolve bool) !BoundExpr {
	name := 'ARITHMETIC ${op}'
	args := [a, b]
	mut compiled := c.compile_operator(name, op, args, a.typ, b.typ, a.typ)!
	if resolve {
		compiled.resolve_binary()
	}
	return compiled
}

// ResolvedOperator is the BoundData of a + or - of two numbers. It is the entry
// of the operator (see Operator), and the function that vsql found for the
// types of its last two values (see ResolvedBinary).
struct ResolvedOperator {
	op Operator
	// resolved is in the data (not a reference), because -autofree does not
	// free a reference in a struct. A copy of the expression has its own copy,
	// which is only a cache (see ResolvedBinary).
	resolved ResolvedBinary
}

fn eval_resolved_operator(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := unsafe { &(e.data as ResolvedOperator) }
	left := e.args[0].eval(mut conn, data, params)!
	right := e.args[1].eval(mut conn, data, params)!

	mut resolved := unsafe { &d.resolved }
	return resolved.eval(mut conn, d.op, e.typ, left, right)!
}

// A ResolvedBinary is the operator function that eval_numbers found for the
// types of the last two numbers of an expression. The values of an expression
// usually have the same types each time. Thus, vsql does not find the
// function, the supertype and the casts again for each row.
struct ResolvedBinary {
mut:
	ok         bool
	left       Type
	right      Type
	left_cast  Type
	right_cast Type
	fnc        BinaryOperatorFunc = unsafe { nil }
}

// eval calculates the operator op (+ or -) for the numbers x and y. typ is the
// declared type of the result (see OperatorFn).
fn (mut r ResolvedBinary) eval(mut conn Connection, op Operator, typ Type, x Value, y Value) !Value {
	if !r.ok || x.typ != r.left || y.typ != r.right {
		supertype := arithmetic_supertype(x.typ, y.typ) or { return op.eval(mut conn, typ, x, y)! }
		// The cast to a NUMERIC (or DECIMAL or DECFLOAT) depends on the value.
		if supertype.typ !in [.is_smallint, .is_integer, .is_bigint, .is_real, .is_double_precision] {
			return op.eval(mut conn, typ, x, y)!
		}
		r.left = x.typ
		r.right = y.typ
		r.left_cast = implicit_cast_type(x, supertype)
		r.right_cast = implicit_cast_type(y, supertype)
		r.fnc = if op.symbol == '+' { addition(supertype.typ) } else { subtraction(supertype.typ) }
		r.ok = true
	}

	left := if x.typ == r.left_cast { x } else { cast(mut conn, x, r.left_cast)! }
	right := if y.typ == r.right_cast { y } else { cast(mut conn, y, r.right_cast)! }
	// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, General Rules, 1
	if left.is_null || right.is_null {
		return Value{
			typ:     left.typ
			is_null: true
		}
	}

	return r.fnc(conn, left, right)
}

// decfloat_supertype returns the type of an operation on two numbers when one
// is a DECFLOAT, or none if neither is a DECFLOAT. The standard lets each
// implementation decide its precision. In vsql, it is the larger precision of
// the DECFLOATs, and vsql casts the other number (an exact or approximate
// number) to it.
//
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, Syntax Rules, 1.a
fn decfloat_supertype(t1 Type, t2 Type) ?Type {
	if !t1.typ.is_number() || !t2.typ.is_number()
		|| (t1.typ != .is_decfloat && t2.typ != .is_decfloat) {
		return none
	}

	return Type{ typ: .is_decfloat, size: decfloat_precision([t1, t2]) }
}

// decfloat_precision is the largest precision of the DECFLOATs in types. A
// DECFLOAT without a precision has the maximum precision.
fn decfloat_precision(types []Type) int {
	mut p := 0
	for t in types {
		if t.typ == .is_decfloat {
			p = int_max(p, if t.size == 0 { max_decfloat_precision } else { t.size })
		}
	}

	return if p == 0 { max_decfloat_precision } else { p }
}

// term is a <term> that starts with the factor first. The factors are left
// associative, so each one has the term before it.
fn (mut p Parser) term(first NumericPrimary) !Term {
	mut left := ?&Term(none)
	mut op := ''
	mut factor := first
	for p.peek() in [token_operator_asterisk, token_operator_solidus] {
		left = p.box(Term{left, op, factor})
		op = if p.peek() == token_operator_asterisk { '*' } else { '/' }
		p.pos++
		factor = p.factor()!
	}

	return Term{left, op, factor}
}

// factor is a <factor>: a numeric_primary, with a sign before it or not.
fn (mut p Parser) factor() !NumericPrimary {
	if p.peek() in [token_operator_plus, token_operator_minus] {
		sign := if p.peek() == token_operator_plus { '+' } else { '-' }
		p.pos++
		return parse_factor_2(sign, p.box_result[NumericPrimary](p.numeric_primary()!))!
	}

	return p.numeric_primary()!
}

// numeric_value_expression is a <numeric value expression>.
fn (mut p Parser) numeric_value_expression() !NumericValueExpression {
	// A local, because -autofree does not free a call result that is an
	// argument.
	first := p.factor()!
	return p.numeric_value_expression_from(first)!
}

// numeric_value_expression_from is a <numeric value expression> that starts
// with the factor first. The terms are left associative, so each one has the
// expression before it.
fn (mut p Parser) numeric_value_expression_from(first NumericPrimary) !NumericValueExpression {
	mut left := ?&NumericValueExpression(none)
	mut op := ''
	mut term := p.term(first)!
	for p.peek() in [token_operator_plus, token_operator_minus] {
		left = p.box(NumericValueExpression{left, op, term})
		op = if p.peek() == token_operator_plus { '+' } else { '-' }
		p.pos++
		next_factor := p.factor()!
		term = p.term(next_factor)!
	}

	return NumericValueExpression{left, op, term}
}

// numeric_primary is a <numeric primary>: a value_expression_primary, a
// numeric_value_function, an interval_qualified_primary, or a datetime_factor
// that is not only a value_expression_primary (a datetime value function, or
// an expression with a time zone). A datetime_factor is an operand of datetime
// arithmetic (see numeric_primary_of_datetime and
// compile_datetime_arithmetic).
//
// ISO/IEC 9075-2:2023, 6.42, <datetime value expression>, Format
fn (mut p Parser) numeric_primary() !NumericPrimary {
	token := p.peek()
	if is_numeric_value_function(token) {
		return p.numeric_value_function()!
	}
	if is_datetime_value_function(token) {
		mut e := DatetimePrimary(p.datetime_value_function()!)
		if p.peek() == token_at {
			e = p.time_zone(e)!
		}
		return numeric_primary_of_datetime(e)
	}

	primary := p.value_expression_primary()!
	match p.peek() {
		token_year, token_month, token_day, token_hour, token_minute, token_second {
			return p.interval_qualified_primary(primary)!
		}
		token_at {
			return numeric_primary_of_datetime(p.time_zone(DatetimePrimary(primary))!)
		}
		else {
			return NumericPrimary(primary)
		}
	}
}
