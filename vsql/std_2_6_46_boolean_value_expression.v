module vsql

// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>
//
// This file contains the boolean value expressions: AND, OR, NOT and IS.
//
// ISO/IEC 9075-1:2023, 4.6.3.4, Boolean type
//
// The concept is also in:
//
// ISO/IEC 9075-2:2023, 4.6, Boolean types

type BooleanPrimary = BooleanPredicand | Predicate

fn (e BooleanPrimary) pstr(params map[string]Value) string {
	return match e {
		Predicate, BooleanPredicand {
			e.pstr(params)
		}
	}
}

fn (e BooleanPrimary) compile(mut c Compiler) !BoundExpr {
	match e {
		Predicate, BooleanPredicand {
			return e.compile(mut c)!
		}
	}
}

type BooleanPredicand = BooleanValueExpression | NonparenthesizedValueExpressionPrimary

fn (e BooleanPredicand) pstr(params map[string]Value) string {
	return match e {
		// The parentheses are necessary. Without them, "NOT (a AND b)" becomes
		// "NOT a AND b".
		BooleanValueExpression { '(${e.pstr(params)})' }
		NonparenthesizedValueExpressionPrimary { e.pstr(params) }
	}
}

fn (e BooleanPredicand) compile(mut c Compiler) !BoundExpr {
	match e {
		BooleanValueExpression {
			return e.compile(mut c)!
		}
		NonparenthesizedValueExpressionPrimary {
			// A predicate in it (such as in a CASE) cannot be retrospectively
			// deterministic.
			clause := c.leave_check_condition()
			defer {
				c.clause = clause
			}

			return e.compile(mut c)!
		}
	}
}

struct BooleanValueExpression {
	expr ?&BooleanValueExpression
	term BooleanTerm
}

fn (e BooleanValueExpression) pstr(params map[string]Value) string {
	if expr := e.expr {
		return '${expr.pstr(params)} OR ${e.term.pstr(params)}'
	}

	return e.term.pstr(params)
}

// check_boolean_operand returns an error if an operand of a boolean operator
// is not a boolean.
//
// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, Syntax Rules, 3
fn check_boolean_operand(op string, operand BoundExpr) ! {
	if operand.typ.typ != .is_boolean {
		return sqlstate_42804('in ${op}', 'BOOLEAN', operand.typ.str())
	}
}

fn (e BooleanValueExpression) compile(mut c Compiler) !BoundExpr {
	if expr := e.expr {
		mut compiled_a := expr.compile(mut c)!
		c.set_boolean_type(mut compiled_a)
		mut compiled_b := e.term.compile(mut c)!
		c.set_boolean_type(mut compiled_b)
		check_boolean_operand('OR', compiled_a)!
		check_boolean_operand('OR', compiled_b)!

		// A local, because -autofree does not free an array literal that is
		// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
		literal_args := [compiled_a, compiled_b]
		return bound_expr('OR', new_type('BOOLEAN', 0, 0), literal_args, NoData{},
			eval_or)
	}

	return e.term.compile(mut c)!
}

fn eval_or(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	// When the left side is TRUE, vsql does not evaluate the right
	// side, so the right side cannot cause an error (such as ERROR,
	// V414-01). The standard lets each implementation decide if it
	// evaluates the right side.
	//
	// ISO/IEC 9075-1:2023, 6.3.3.3, Rule evaluation order
	a := e.args[0].eval(mut conn, data, params)!
	if a.is_true() {
		return new_boolean_value(true)
	}
	b := e.args[1].eval(mut conn, data, params)!

	// The truth table for OR (Table 14).
	//
	// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, General Rules, 3

	if a.is_null {
		if b.is_true() {
			return new_boolean_value(true)
		}

		return new_unknown_value()
	}

	return b
}

struct BooleanTerm {
	term   ?&BooleanTerm
	factor BooleanTest
}

fn (e BooleanTerm) pstr(params map[string]Value) string {
	if term := e.term {
		return '${term.pstr(params)} AND ${e.factor.pstr(params)}'
	}

	return e.factor.pstr(params)
}

fn (e BooleanTerm) compile(mut c Compiler) !BoundExpr {
	if term := e.term {
		mut compiled_a := term.compile(mut c)!
		c.set_boolean_type(mut compiled_a)
		mut compiled_b := e.factor.compile(mut c)!
		c.set_boolean_type(mut compiled_b)
		check_boolean_operand('AND', compiled_a)!
		check_boolean_operand('AND', compiled_b)!

		// A local, because -autofree does not free an array literal that is
		// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
		literal_args := [compiled_a, compiled_b]
		return bound_expr('AND', new_type('BOOLEAN', 0, 0), literal_args, NoData{},
			eval_and)
	}

	return e.factor.compile(mut c)!
}

fn eval_and(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	// When the left side is FALSE, vsql does not evaluate the right
	// side, like OR.
	//
	// ISO/IEC 9075-1:2023, 6.3.3.3, Rule evaluation order
	a := e.args[0].eval(mut conn, data, params)!
	if a.is_false() {
		return new_boolean_value(false)
	}
	b := e.args[1].eval(mut conn, data, params)!

	// The truth table for AND (Table 13).
	//
	// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, General Rules, 3

	if a.is_null {
		if b.is_false() {
			return new_boolean_value(false)
		}

		return new_unknown_value()
	}

	return b
}

// BooleanTest for "IS [ NOT ] { TRUE | FALSE | UNKNOWN }".
// expr is a reference because a BooleanPrimary can contain another BooleanTest
// (such as in parentheses), and V stores a sum type's value inline.
struct BooleanTest {
	expr  &BooleanPrimary
	not   bool
	value ?Value
	// inverse is true if a unary NOT comes before the test. More than one NOT
	// inverts this value again, so vsql does not keep each NOT.
	inverse bool
}

fn new_boolean_test(expr &BooleanPrimary, not bool, value ?Value, inverse bool) BooleanTest {
	return BooleanTest{expr, not, value, inverse}
}

fn (e BooleanTest) pstr(params map[string]Value) string {
	prefix := if e.inverse { 'NOT ' } else { '' }
	// Locals, because -autofree does not free a call result in an
	// interpolation.
	expr := e.expr.pstr(params)
	// -autofree does not free expr, because it does not know that pstr
	// returns a new string. Each pstr does.
	defer {
		$if autofree {
			unsafe { expr.free() }
		}
	}
	if v := e.value {
		value := v.str()
		text := if e.not {
			'${prefix}${expr} IS NOT ${value}'
		} else {
			'${prefix}${expr} IS ${value}'
		}
		// -autofree does not free value, because the text uses it. Not a
		// defer, because -autofree then makes C that does not compile
		// (https://github.com/vlang/v/issues/35322).
		$if autofree {
			unsafe { value.free() }
		}
		return text
	}

	return '${prefix}${expr}'
}

// unary_not inverts v when a NOT comes before the test (see inverse). v is the
// result of the test, which is TRUE or FALSE.
fn (e BooleanTest) unary_not(v Value) !Value {
	if e.inverse {
		return match v.bool_value() {
			.is_true { new_boolean_value(false) }
			.is_false { new_boolean_value(true) }
		}
	}

	return v
}

// is_negative is true for a negative <boolean factor>: NOT BP, BP IS FALSE, BP IS
// NOT TRUE, NOT BP IS NOT FALSE and NOT BP IS TRUE.
//
// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, Syntax Rules, 7.e.i
fn (e BooleanTest) is_negative() bool {
	if v := e.value {
		return !v.is_null && ((v.bool_value() == .is_false) != e.not) != e.inverse
	}

	return e.inverse
}

fn (e BooleanTest) compile(mut c Compiler) !BoundExpr {
	// A negative boolean factor cannot contain a possible source of
	// non-determinism.
	//
	// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, Syntax Rules, 7.e.ii
	clause := if e.is_negative() { c.leave_check_condition() } else { c.clause }
	mut compiled := e.expr.compile(mut c)!
	c.clause = clause
	if e.value != none || e.inverse {
		// This is in place, because V does not free compiled when it gets a new value
		// from a call that reads it.
		c.set_type(mut compiled, Type{ typ: .is_boolean })
	}

	if v := e.value {
		check_boolean_operand('IS', compiled)!
		// A local, because -autofree does not free an array literal that is
		// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
		literal_args := [compiled]
		return bound_expr(e.pstr_op(v), new_type('BOOLEAN', 0, 0), literal_args, BooleanTestData{e, v},
			eval_boolean_test)
	}

	if e.inverse {
		check_boolean_operand('NOT', compiled)!
		// A local, because -autofree does not free an array literal that is
		// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
		literal_args := [compiled]
		return bound_expr('NOT', compiled.typ, literal_args, NoData{}, eval_boolean_not)
	}

	return compiled
}

// BooleanTestData is the BoundData of IS. value is the truth value after IS.
struct BooleanTestData {
	test  BooleanTest
	value Value
}

// pstr_op is the op (see BoundExpr) of "IS [ NOT ] v", with a NOT before it
// if the test is inverted.
fn (e BooleanTest) pstr_op(v Value) string {
	prefix := if e.inverse { 'NOT ' } else { '' }
	not := if e.not { 'NOT ' } else { '' }
	return '${prefix}IS ${not}${v.str()}'
}

fn eval_boolean_test(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as BooleanTestData)

	// The truth table for IS (Table 15).
	//
	// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, General Rules, 3

	value := e.args[0].eval(mut conn, data, params)!
	mut result := new_boolean_value(false)

	if value.is_null {
		result = new_boolean_value(d.value.is_null)
	} else if value.bool_value() == .is_true {
		result = new_boolean_value(d.value.is_true())
	} else {
		result = new_boolean_value(d.value.is_false())
	}

	if d.test.not {
		result = match result.bool_value() {
			.is_true { new_boolean_value(false) }
			.is_false { new_boolean_value(true) }
		}
	}

	return d.test.unary_not(result)!
}

// eval_boolean_not is NOT, which inverts TRUE and FALSE. NOT UNKNOWN is
// UNKNOWN.
fn eval_boolean_not(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	value := e.args[0].eval(mut conn, data, params)!
	if value.is_null {
		return new_unknown_value()
	}

	return new_boolean_value(value.bool_value() == .is_false)
}

// boolean_value_expression is a <boolean value expression>.
fn (mut p Parser) boolean_value_expression() !BooleanValueExpression {
	return p.boolean_value_expression_from(none)!
}

// boolean_value_expression_from is a <boolean value expression>. first is its
// first operand, if the parser already read it. The boolean terms are left
// associative (and the boolean factors in each term). Thus, each term has the
// expression (or term) before it.
fn (mut p Parser) boolean_value_expression_from(first ?Operand) !BooleanValueExpression {
	mut left := ?&BooleanValueExpression(none)
	mut term := p.boolean_term(first)!
	for p.accept(token_or) {
		left = p.box(BooleanValueExpression{left, term})
		term = p.boolean_term(none)!
	}

	return BooleanValueExpression{left, term}
}

// boolean_term is a <boolean term>. first is its first operand, if the parser
// already read it (see boolean_value_expression_from).
fn (mut p Parser) boolean_term(first ?Operand) !BooleanTerm {
	mut left := ?&BooleanTerm(none)
	mut factor := p.boolean_factor(first)!
	for p.accept(token_and) {
		left = p.box(BooleanTerm{left, factor})
		factor = p.boolean_factor(none)!
	}

	return BooleanTerm{left, factor}
}

// boolean_predicand is a <boolean predicand>: a boolean_value_expression in
// parentheses, or a nonparenthesized_value_expression_primary.
fn boolean_predicand(operand Operand) !BooleanPredicand {
	if primary := operand.primary {
		match primary {
			NonparenthesizedValueExpressionPrimary {
				return BooleanPredicand(primary)
			}
			ParenthesizedValueExpression {
				if primary.e is BooleanValueExpression {
					return BooleanPredicand(primary.e)
				}
			}
		}
	}

	return unhandled()
}

// boolean_factor is a <boolean factor>: a boolean_test, with or without NOT
// before it. first is its operand, if the parser already read it (then it
// cannot have NOT).
fn (mut p Parser) boolean_factor(first ?Operand) !BooleanTest {
	if operand := first {
		return p.boolean_test(operand)!
	}
	if !p.accept(token_not) {
		return p.boolean_test(none)!
	}

	b := p.boolean_test(none)!

	return BooleanTest{b.expr, b.not, b.value, !b.inverse}
}

// boolean_test is a <boolean test>, with the operand of its boolean_primary if
// the parser already read it. "BP IS NOT TV" is "NOT (BP IS TV)". A truth value
// is flagged with F571.
//
// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, Syntax Rules, 4
// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, Conformance Rules, 2
fn (mut p Parser) boolean_test(first ?Operand) !BooleanTest {
	primary_node := p.boolean_primary(first)!
	primary := p.box[BooleanPrimary](primary_node)
	match p.peek() {
		token_is_true {
			p.pos++
			p.flag('F571')
			return new_boolean_test(primary, false, new_boolean_value(true), false)
		}
		token_is_false {
			p.pos++
			p.flag('F571')
			return new_boolean_test(primary, false, new_boolean_value(false), false)
		}
		token_is_unknown {
			p.pos++
			p.flag('F571')
			return new_boolean_test(primary, false, new_unknown_value(), false)
		}
		token_is_not_true {
			p.pos++
			p.flag('F571')
			return new_boolean_test(primary, true, new_boolean_value(true), false)
		}
		token_is_not_false {
			p.pos++
			p.flag('F571')
			return new_boolean_test(primary, true, new_boolean_value(false), false)
		}
		token_is_not_unknown {
			p.pos++
			p.flag('F571')
			return new_boolean_test(primary, true, new_unknown_value(), false)
		}
		else {
			return new_boolean_test(primary, false, none, false)
		}
	}
}

// boolean_primary is a <boolean primary>: a predicate (if one comes after the
// operand), or a boolean_predicand. An EXISTS or UNIQUE predicate does not
// have an operand before it, so first is none.
fn (mut p Parser) boolean_primary(first ?Operand) !BooleanPrimary {
	mut operand := Operand{}
	if o := first {
		operand = o
	} else {
		match p.peek() {
			token_exists {
				return BooleanPrimary(Predicate(p.exists_predicate()!))
			}
			token_unique {
				return BooleanPrimary(Predicate(p.unique_predicate()!))
			}
			token_json_exists {
				return BooleanPrimary(Predicate(p.json_exists_predicate()!))
			}
			else {
				operand = p.operand()!
			}
		}
	}
	if p.at_predicate() {
		left := p.row_value_predicand(operand)!
		predicate := p.predicate_part_2(left, true)!
		return BooleanPrimary(predicate)
	}

	predicand := boolean_predicand(operand)!
	return BooleanPrimary(predicand)
}
