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
	if n := e.n {
		return '${n.pstr(params)} ${e.op} ${e.term.pstr(params)}'
	}

	return e.term.pstr(params)
}

fn (e NumericValueExpression) compile(mut c Compiler) !BoundExpr {
	mut compiled_term := e.term.compile(mut c)!

	if n := e.n {
		mut compiled_n := n.compile(mut c)!
		if c.is_datetime_arithmetic(compiled_n, compiled_term) {
			return c.compile_datetime_arithmetic(compiled_n, e.op, compiled_term)!
		}

		// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xi
		//
		// The operands are typed in place (see set_pair_types).
		c.set_pair_types(mut compiled_n, mut compiled_term, same_type)
		// A local, because -autofree does not free a string that is an
		// argument (bound_expr copies it).
		op := 'ARITHMETIC ${e.op}'

		// A local, because -autofree does not free an array literal that is
		// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
		literal_args := [compiled_n, compiled_term]
		// A local with a clone, because -autofree does not free the copy of e.op
		// in a sum type literal that is an argument, and frees a local that
		// borrows it (https://github.com/vlang/v/issues/35009).
		data := BoundData(ResolvedArithmeticData{e.op.clone(), ResolvedBinary{}})
		mut unfolded := BoundExpr{
			...bound_expr(op, arithmetic_type(compiled_n.typ, compiled_term.typ,
				e.op)!, literal_args, data, eval_resolved_arithmetic)
			constant: compiled_n.constant && compiled_term.constant
		}
		unfolded.fold()
		return unfolded
	}

	return compiled_term
}

// ArithmeticData is the operator (+, -, * or /) of a binary operation.
struct ArithmeticData {
	op string
}

fn eval_arithmetic(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as ArithmeticData)
	mut left := e.args[0].eval(mut conn, data, params)!
	mut right := e.args[1].eval(mut conn, data, params)!

	return eval_binary(mut conn, left, d.op, right)!
}

// ResolvedArithmeticData is the operator (+ or -) of a binary operation, and
// the operator function that vsql found for the types of its last two values
// (see ResolvedBinary). resolved is not a reference, because -autofree does
// not free a reference.
struct ResolvedArithmeticData {
	op       string
	resolved ResolvedBinary
}

fn eval_resolved_arithmetic(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as ResolvedArithmeticData)
	mut left := e.args[0].eval(mut conn, data, params)!
	mut right := e.args[1].eval(mut conn, data, params)!

	// eval keeps the function that it found in the expression.
	mut resolved := unsafe { &ResolvedBinary(&d.resolved) }
	return resolved.eval(mut conn, left, d.op, right)!
}

struct Term {
	term   ?&Term
	op     string
	factor NumericPrimary
}

fn (e Term) pstr(params map[string]Value) string {
	if term := e.term {
		return '${term.pstr(params)} ${e.op} ${e.factor.pstr(params)}'
	}

	return e.factor.pstr(params)
}

fn (e Term) compile(mut c Compiler) !BoundExpr {
	mut compiled_factor := e.factor.compile(mut c)!

	if term := e.term {
		mut compiled_term := term.compile(mut c)!
		if c.is_datetime_arithmetic(compiled_term, compiled_factor) {
			return c.compile_datetime_arithmetic(compiled_term, e.op, compiled_factor)!
		}

		// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.x
		//
		// The operands are typed in place (see set_pair_types).
		c.set_pair_types(mut compiled_term, mut compiled_factor, same_type)
		// A local, because -autofree does not free a string that is an
		// argument (bound_expr copies it).
		op := 'ARITHMETIC ${e.op}'

		// A local, because -autofree does not free an array literal that is
		// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
		literal_args := [compiled_term, compiled_factor]
		// A local with a clone, because -autofree does not free the copy of e.op
		// in a sum type literal that is an argument, and frees a local that
		// borrows it (https://github.com/vlang/v/issues/35009).
		data := BoundData(ArithmeticData{e.op.clone()})
		mut unfolded := BoundExpr{
			...bound_expr(op, arithmetic_type(compiled_term.typ, compiled_factor.typ,
				e.op)!, literal_args, data, eval_arithmetic)
			constant: compiled_term.constant && compiled_factor.constant
		}
		unfolded.fold()
		return unfolded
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

	// A local, because -autofree does not free a string that is an
	// argument (bound_expr copies it).
	bound_op := 'SIGN ${e.sign}'
	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [compiled]
	mut unfolded := BoundExpr{
		...bound_expr(bound_op, compiled.typ, literal_args, SignData{e.sign}, eval_sign)
		constant: compiled.constant
	}
	unfolded.fold()
	return unfolded
}

struct SignData {
	sign string
}

fn eval_sign(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as SignData)
	value := e.args[0].eval(mut conn, data, params)!

	key := '${d.sign} ${value.typ.typ}'
	if fnc := conn.unary_operators[key] {
		if value.is_null {
			return value
		}

		unary_fn := fnc as UnaryOperatorFunc
		return unary_fn(conn, value)!
	}

	return sqlstate_42883('operator does not exist: ${key}')
}

type NumericPrimary = &TimeZoneExpression
	| DatetimeValueFunction
	| ExtractExpression
	| IntervalQualifiedPrimary
	| RoutineInvocation
	| SignedValueExpressionPrimary
	| ValueExpressionPrimary

fn (e NumericPrimary) pstr(params map[string]Value) string {
	return match e {
		SignedValueExpressionPrimary, ValueExpressionPrimary, RoutineInvocation, ExtractExpression,
		IntervalQualifiedPrimary, DatetimeValueFunction, &TimeZoneExpression {
			e.pstr(params)
		}
	}
}

fn (e NumericPrimary) compile(mut c Compiler) !BoundExpr {
	match e {
		SignedValueExpressionPrimary, ValueExpressionPrimary, RoutineInvocation, ExtractExpression,
		IntervalQualifiedPrimary, DatetimeValueFunction, &TimeZoneExpression {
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

	// Two numbers always have a supertype. For other types, the operator does
	// not exist, and eval_binary returns that error.
	return arithmetic_supertype(t1, t2) or { t1 }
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
		return Type{.is_double_precision, 0, 0, false, false}
	}

	return most_specific_type(t1, t2)
}

// A ResolvedBinary is the operator function that eval_binary found for the
// types of the last two numbers of an expression. The values of an expression
// usually have the same types each time, so vsql does not find the function
// again for each row.
struct ResolvedBinary {
mut:
	ok         bool
	left       Type
	right      Type
	left_cast  Type
	right_cast Type
	fnc        BinaryOperatorFunc = unsafe { nil }
}

fn (mut r ResolvedBinary) eval(mut conn Connection, x Value, op string, y Value) !Value {
	if !r.ok || x.typ != r.left || y.typ != r.right {
		if !x.typ.typ.is_number() || !y.typ.typ.is_number() {
			return eval_binary(mut conn, x, op, y)!
		}
		supertype := arithmetic_supertype(x.typ, y.typ) or {
			return eval_binary(mut conn, x, op, y)!
		}
		// The cast to a NUMERIC (or DECIMAL or DECFLOAT) depends on the value.
		if supertype.typ !in [.is_smallint, .is_integer, .is_bigint, .is_real, .is_double_precision] {
			return eval_binary(mut conn, x, op, y)!
		}
		fnc := conn.binary_operators['${supertype.typ} ${op} ${supertype.typ}'] or {
			return eval_binary(mut conn, x, op, y)!
		}
		r.left = x.typ
		r.right = y.typ
		r.left_cast = implicit_cast_type(x, supertype)
		r.right_cast = implicit_cast_type(y, supertype)
		r.fnc = fnc
		r.ok = true
	}

	left := if x.typ == r.left_cast { x } else { cast(mut conn, '', x, r.left_cast)! }
	right := if y.typ == r.right_cast { y } else { cast(mut conn, '', y, r.right_cast)! }
	if left.is_null || right.is_null {
		return Value{
			typ:     left.typ
			is_null: true
		}
	}

	return r.fnc(conn, left, right)
}

fn eval_binary(mut conn Connection, x Value, op string, y Value) !Value {
	mut left := x
	mut right := y

	mut key := '${left.typ.typ} ${op} ${right.typ.typ}'
	if left.typ.typ.is_number() && right.typ.typ.is_number() {
		supertype := arithmetic_supertype(left.typ, right.typ) or {
			return sqlstate_42883('operator does not exist: ${key}')
		}
		left = cast(mut conn, '', left, implicit_cast_type(left, supertype))!
		right = cast(mut conn, '', right, implicit_cast_type(right, supertype))!
		key = '${supertype.typ} ${op} ${supertype.typ}'
	}

	if fnc := conn.binary_operators[key] {
		// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, General
		// Rules, 1
		if left.is_null || right.is_null {
			return Value{
				typ:     left.typ
				is_null: true
			}
		}

		op_fn := fnc as BinaryOperatorFunc
		return op_fn(conn, left, right)
	}

	return sqlstate_42883('operator does not exist: ${key}')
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

	return Type{.is_decfloat, decfloat_precision([t1, t2]), 0, false, false}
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
		primary := p.numeric_primary()!
		return parse_factor_2(sign, p.box[NumericPrimary](primary))!
	}

	return p.numeric_primary()!
}

// numeric_value_expression is a <numeric value expression>.
fn (mut p Parser) numeric_value_expression() !NumericValueExpression {
	factor := p.factor()!
	return p.numeric_value_expression_from(factor)!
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
