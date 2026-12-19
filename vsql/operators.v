// operators.v has the operators of expressions, such as + and =, in one table
// (see Operator). It also has the functions of the arithmetic operators, for
// each numeric type (and intervals for the unary minus).
//
// A divisor of zero raises 22012 (division by zero). An exact result that
// does not fit in its type raises 22003 (numeric value out of range), and a
// division of integers is truncated.
//
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, General Rules, 3, 4 and 5

module vsql

import math.big

// OperatorFn calculates the result of an operator from the values of its
// operands. typ is the declared type of the result. The operand of a unary
// operator is left, and right is the same value.
type OperatorFn = fn (mut conn Connection, typ Type, left Value, right Value) !Value

// An Operator is an entry of the table of operators (see operators). It is one
// operator for a family of operand types, such as + for two numbers. It is for
// operators what Func is for functions:
//
// - name is the op of the expression (see BoundExpr.op), such as
//   "ARITHMETIC +".
// - symbol is the operator, such as "+" or "||".
// - unary is true for an operator with one operand, such as "-x".
// - accepts is true for the declared types of the operands that the entry is
//   for. A unary operator gets its operand as left and right.
// - result_type returns the declared type of the result. It returns an error
//   if vsql cannot make that type.
// - eval calculates the result, see OperatorFn.
// - null_in_null_out is true when the result is NULL if an operand is NULL.
//   Then vsql does not call eval.
// - deterministic is false when the result can change with the session, such
//   as with its time zone.
struct Operator {
	name             string
	symbol           string
	unary            bool
	accepts          fn (left Type, right Type) bool                 @[required]
	result_type      fn (left Type, right Type, symbol string) !Type @[required]
	eval             OperatorFn @[required]
	null_in_null_out bool
	deterministic    bool
}

// operators are all of the operators. find_operator uses the first entry that
// accepts the types. Thus, an entry for some of the types of a family is
// before the entry for all of them.
//
// Datetime arithmetic is not in the table, see compile_datetime_arithmetic.
const operators = [
	// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>
	numeric_operator('+', add_numbers),
	numeric_operator('-', subtract_numbers),
	numeric_operator('*', multiply_numbers),
	numeric_operator('/', divide_numbers),
	sign_operator('+', unary_plus),
	sign_operator('-', unary_minus),
	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>
	//
	// A comparison of a datetime with a time zone and one without a time zone
	// uses the time zone of the session (see compare_datetimes).
	comparison_operator(.equal, compare_equal, mixed_time_zones, false),
	comparison_operator(.not_equal, compare_not_equal, mixed_time_zones, false),
	comparison_operator(.less_than, compare_less_than, mixed_time_zones, false),
	comparison_operator(.greater_than, compare_greater_than, mixed_time_zones, false),
	comparison_operator(.less_than_or_equal, compare_less_than_or_equal, mixed_time_zones,
		false),
	comparison_operator(.greater_than_or_equal, compare_greater_than_or_equal, mixed_time_zones,
		false),
	comparison_operator(.equal, compare_equal, comparable, true),
	comparison_operator(.not_equal, compare_not_equal, comparable, true),
	comparison_operator(.less_than, compare_less_than, comparable, true),
	comparison_operator(.greater_than, compare_greater_than, comparable, true),
	comparison_operator(.less_than_or_equal, compare_less_than_or_equal, comparable, true),
	comparison_operator(.greater_than_or_equal, compare_greater_than_or_equal, comparable,
		true),
	// ISO/IEC 9075-2:2023, 6.32, <string value expression>
	//
	// The result is NULL if an operand is NULL.
	//
	// ISO/IEC 9075-2:2023, 6.32, <string value expression>, General Rules, 1, 2.b.i and 3.a
	Operator{
		name:             'CONCATENATION'
		symbol:           '||'
		accepts:          both_character_strings
		result_type:      concatenation_result_type
		eval:             concatenate_character_strings
		null_in_null_out: true
		deterministic:    true
	},
	Operator{
		name:             'BINARY CONCATENATION'
		symbol:           '||'
		accepts:          both_binary_strings
		result_type:      binary_concatenation_result_type
		eval:             concatenate_binary_strings
		null_in_null_out: true
		deterministic:    true
	},
]

// numeric_operator is the entry of a binary arithmetic operator (+, -, * or /)
// for two numbers. The result is NULL if an operand is NULL. But eval gets the
// NULL, because the type of the result is the type of the values (see
// eval_numbers).
fn numeric_operator(symbol string, eval OperatorFn) Operator {
	return Operator{
		name:          'ARITHMETIC ${symbol}'
		symbol:        symbol
		accepts:       both_numbers
		result_type:   arithmetic_type
		eval:          eval
		deterministic: true
	}
}

// sign_operator is the entry of a unary + or - for a number or an interval.
// The result has the type of the operand. eval also gets a NULL (see
// unary_minus).
fn sign_operator(symbol string, eval OperatorFn) Operator {
	return Operator{
		name:          'SIGN ${symbol}'
		symbol:        symbol
		unary:         true
		accepts:       number_or_interval
		result_type:   operand_type
		eval:          eval
		deterministic: true
	}
}

// comparison_operator is the entry of the comparison op for the types that
// accepts is true for. The result is a BOOLEAN. It is UNKNOWN if an operand is
// NULL.
//
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 1.a
fn comparison_operator(op ComparisonOperator, eval OperatorFn, accepts fn (Type, Type) bool, deterministic bool) Operator {
	return Operator{
		name:             'COMPARE ${op}'
		symbol:           op.str()
		accepts:          accepts
		result_type:      boolean_type
		eval:             eval
		null_in_null_out: true
		deterministic:    deterministic
	}
}

fn both_numbers(left Type, right Type) bool {
	return left.typ.is_number() && right.typ.is_number()
}

fn number_or_interval(left Type, _ Type) bool {
	return left.typ.is_number() || left.typ.is_interval()
}

fn both_character_strings(left Type, right Type) bool {
	return left.typ.is_string() && right.typ.is_string()
}

fn both_binary_strings(left Type, right Type) bool {
	return left.typ.is_binary_string() && right.typ.is_binary_string()
}

// mixed_time_zones is true for two datetimes that vsql can compare, when only
// one of them has a time zone.
fn mixed_time_zones(left Type, right Type) bool {
	return comparable(left, right) && left.typ.is_datetime()
		&& left.has_time_zone() != right.has_time_zone()
}

fn operand_type(left Type, _ Type, _ string) !Type {
	return left
}

fn boolean_type(_ Type, _ Type, _ string) !Type {
	return Type{ typ: .is_boolean }
}

fn concatenation_result_type(left Type, right Type, _ string) !Type {
	return concatenation_type(left, right)!
}

fn binary_concatenation_result_type(left Type, right Type, _ string) !Type {
	return binary_concatenation_type(left, right)!
}

// find_operator returns the first entry of operators for the symbol and the
// declared types of the operands. A unary operator has one type.
fn find_operator(symbol string, left_type Type, right_type Type, unary bool) ?Operator {
	for op in operators {
		if op.symbol == symbol && op.unary == unary && op.accepts(left_type, right_type) {
			return op
		}
	}

	return none
}

// compile_operator compiles the operator symbol with the operands args.
// left_type and right_type are the declared types that vsql finds the entry
// with (see find_operator). Usually, they are the types of args. A unary
// operator has one operand, and both types are its type.
//
// The types are not in an array. -autofree counts an element that is an
// argument of a function value (such as Operator.accepts) as kept, and then
// does not free the array.
//
// The expression is constant when all of its operands are constant, and the
// entry is deterministic and cannot add a warning.
//
// If there is no entry, the operator does not exist. Then the expression has
// the name and the type missing_type, and it raises an error when it runs.
// Thus, as for an error of a constant expression, the error occurs only if
// there is a row.
fn (mut c Compiler) compile_operator(name string, symbol string, args []BoundExpr, left_type Type, right_type Type, missing_type Type) !BoundExpr {
	op := find_operator(symbol, left_type, right_type, args.len == 1) or {
		return bound_expr(name, missing_type, args, MissingOperator{symbol}, eval_missing_operator)
	}

	// A local, because -autofree does not free a call result that is the
	// receiver. A folded expression has its own copy of the local (see fold).
	// Not a struct update of the call result, because -autofree then copies
	// the data and does not free the call result.
	result_type := op.result_type(left_type, right_type, symbol)!
	mut expr := bound_expr(op.name, result_type, args, op, eval_operator)
	unsafe {
		expr.constant = op.deterministic && args.all(it.constant)
	}
	if !c.folds_expr(expr) {
		return expr
	}
	// The folded expression has its own copy of expr. -autofree frees expr.
	return expr.fold_always(mut c)
}

fn eval_operator(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	op := &(e.data as Operator)
	left := e.args[0].eval(mut conn, data, params)!
	right := if op.unary { left } else { e.args[1].eval(mut conn, data, params)! }

	if op.null_in_null_out && (left.is_null || right.is_null) {
		return Value{
			typ:     e.typ
			is_null: true
		}
	}

	return op.eval(mut conn, e.typ, left, right)!
}

// MissingOperator is the BoundData of an operator that has no entry for the
// types of its operands (see compile_operator).
struct MissingOperator {
	symbol string
}

fn eval_missing_operator(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	symbol := (e.data as MissingOperator).symbol
	left := e.args[0].eval(mut conn, data, params)!
	if e.args.len == 1 {
		return sqlstate_42883('operator does not exist: ${symbol} ${left.typ.typ}')
	}

	right := e.args[1].eval(mut conn, data, params)!
	return sqlstate_42883('operator does not exist: ${left.typ.typ} ${symbol} ${right.typ.typ}')
}

type BinaryOperatorFunc = fn (conn &Connection, a Value, b Value) !Value

// eval_numbers calculates a binary arithmetic operator for the numbers x and y.
// vsql casts them to their supertype (see arithmetic_supertype). Then func
// gives the function of the operator for that type.
//
// The supertype comes from the types of the values. They can be different from
// the declared types of the operands.
fn eval_numbers(mut conn Connection, x Value, y Value, func fn (SQLType) BinaryOperatorFunc) !Value {
	supertype := arithmetic_supertype(x.typ, y.typ)!
	a := cast(mut conn, x, implicit_cast_type(x, supertype))!
	b := cast(mut conn, y, implicit_cast_type(y, supertype))!

	// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, General Rules, 1
	if a.is_null || b.is_null {
		return Value{
			typ:     a.typ
			is_null: true
		}
	}

	return func(a.typ.typ)(conn, a, b)!
}

fn add_numbers(mut conn Connection, _ Type, x Value, y Value) !Value {
	return eval_numbers(mut conn, x, y, addition)!
}

fn subtract_numbers(mut conn Connection, _ Type, x Value, y Value) !Value {
	return eval_numbers(mut conn, x, y, subtraction)!
}

fn multiply_numbers(mut conn Connection, _ Type, x Value, y Value) !Value {
	return eval_numbers(mut conn, x, y, multiplication)!
}

fn divide_numbers(mut conn Connection, _ Type, x Value, y Value) !Value {
	return eval_numbers(mut conn, x, y, division)!
}

// addition and the other functions below give the function of an arithmetic
// operator for the numeric type t. The else branch is for a DECFLOAT, which is
// the only other numeric type.
fn addition(t SQLType) BinaryOperatorFunc {
	return match t {
		.is_smallint { binary_smallint_plus_smallint }
		.is_integer { binary_integer_plus_integer }
		.is_bigint { binary_bigint_plus_bigint }
		.is_numeric { binary_numeric_plus_numeric }
		.is_decimal { binary_decimal_plus_decimal }
		.is_real { binary_real_plus_real }
		.is_double_precision { binary_double_precision_plus_double_precision }
		else { binary_decfloat_plus_decfloat }
	}
}

fn subtraction(t SQLType) BinaryOperatorFunc {
	return match t {
		.is_smallint { binary_smallint_minus_smallint }
		.is_integer { binary_integer_minus_integer }
		.is_bigint { binary_bigint_minus_bigint }
		.is_numeric { binary_numeric_minus_numeric }
		.is_decimal { binary_decimal_minus_decimal }
		.is_real { binary_real_minus_real }
		.is_double_precision { binary_double_precision_minus_double_precision }
		else { binary_decfloat_minus_decfloat }
	}
}

fn multiplication(t SQLType) BinaryOperatorFunc {
	return match t {
		.is_smallint { binary_smallint_multiply_smallint }
		.is_integer { binary_integer_multiply_integer }
		.is_bigint { binary_bigint_multiply_bigint }
		.is_numeric { binary_numeric_multiply_numeric }
		.is_decimal { binary_decimal_multiply_decimal }
		.is_real { binary_real_multiply_real }
		.is_double_precision { binary_double_precision_multiply_double_precision }
		else { binary_decfloat_multiply_decfloat }
	}
}

fn division(t SQLType) BinaryOperatorFunc {
	return match t {
		.is_smallint { binary_smallint_divide_smallint }
		.is_integer { binary_integer_divide_integer }
		.is_bigint { binary_bigint_divide_bigint }
		.is_numeric { binary_numeric_divide_numeric }
		.is_decimal { binary_decimal_divide_decimal }
		.is_real { binary_real_divide_real }
		.is_double_precision { binary_double_precision_divide_double_precision }
		else { binary_decfloat_divide_decfloat }
	}
}

// It is a copy, because the caller frees x and the result.
fn unary_plus(mut _ Connection, _ Type, x Value, _ Value) !Value {
	return x.clone()
}

// unary_minus is the negative of a number or an interval. A NULL keeps its
// type, which is not always the declared type (see eval_numbers).
fn unary_minus(mut conn Connection, _ Type, x Value, _ Value) !Value {
	if x.is_null {
		// A copy, because the caller frees x and the result.
		return x.clone()
	}

	return match x.typ.typ {
		.is_smallint { unary_negate_smallint(conn, x)! }
		.is_integer { unary_negate_integer(conn, x)! }
		.is_bigint { unary_negate_bigint(conn, x)! }
		.is_numeric { unary_negate_numeric(conn, x)! }
		.is_decimal { unary_negate_decimal(conn, x)! }
		.is_real { unary_negate_real(conn, x)! }
		.is_double_precision { unary_negate_double_precision(conn, x)! }
		.is_decfloat { unary_negate_decfloat(conn, x)! }
		else { unary_negate_interval(conn, x)! }
	}
}

fn unary_negate_numeric(_ &Connection, v Value) !Value {
	return new_numeric_value_from_numeric(v.numeric_value().neg())
}

fn unary_negate_decimal(_ &Connection, v Value) !Value {
	return new_decimal_value_from_numeric(v.numeric_in_place().neg())
}

fn unary_negate_bigint(_ &Connection, v Value) !Value {
	// The smallest BIGINT has no positive equivalent.
	if v.int_value() == min_i64 {
		return sqlstate_22003()
	}

	return new_bigint_value(-v.int_value())
}

fn unary_negate_smallint(_ &Connection, v Value) !Value {
	x := -v.int_value()
	check_integer_range(x, .is_smallint)!

	return new_smallint_value(i16(x))
}

fn unary_negate_integer(_ &Connection, v Value) !Value {
	x := -v.int_value()
	check_integer_range(x, .is_integer)!

	return new_integer_value(int(x))
}

// unary_negate_interval is the negative of an interval, which has the same
// type.
//
// ISO/IEC 9075-2:2023, 6.44, <interval value expression>, General Rules, 4
fn unary_negate_interval(_ &Connection, v Value) !Value {
	return new_interval_value(v.typ, -v.int_value())
}

fn unary_negate_double_precision(_ &Connection, v Value) !Value {
	return new_double_precision_value(-v.f64_value())
}

fn unary_negate_real(_ &Connection, v Value) !Value {
	return new_real_value(f32(-v.f64_value()))
}

fn binary_double_precision_plus_double_precision(_ &Connection, a Value, b Value) !Value {
	return approximate_value(a.f64_value() + b.f64_value(), .is_double_precision)
}

fn binary_integer_plus_integer(_ &Connection, a Value, b Value) !Value {
	x := i64(a.int_value() + b.int_value())
	check_integer_range(x, .is_integer)!

	return new_integer_value(int(x))
}

fn binary_bigint_plus_bigint(_ &Connection, a Value, b Value) !Value {
	// Without an overflow, the sum is a 64-bit integer.
	p, q := a.as_int(), b.as_int()
	if (q >= 0 && p <= max_i64 - q) || (q < 0 && p >= min_i64 - q) {
		return new_bigint_value(p + q)
	}

	// Otherwise, the sum is out of the range of a BIGINT.
	return sqlstate_22003()
}

fn binary_double_precision_minus_double_precision(_ &Connection, a Value, b Value) !Value {
	return approximate_value(a.f64_value() - b.f64_value(), .is_double_precision)
}

fn binary_integer_minus_integer(_ &Connection, a Value, b Value) !Value {
	x := a.int_value() - b.int_value()
	check_integer_range(x, .is_integer)!

	return new_integer_value(int(x))
}

fn binary_bigint_minus_bigint(_ &Connection, a Value, b Value) !Value {
	// Without an overflow, the difference is a 64-bit integer.
	p, q := a.as_int(), b.as_int()
	if (q <= 0 && p <= max_i64 + q) || (q > 0 && p >= min_i64 + q) {
		return new_bigint_value(p - q)
	}

	// Otherwise, the difference is out of the range of a BIGINT.
	return sqlstate_22003()
}

fn binary_double_precision_multiply_double_precision(_ &Connection, a Value, b Value) !Value {
	if a.f64_value() != 0 && b.f64_value() != 0 {
		return approximate_nonzero_value(a.f64_value() * b.f64_value(), .is_double_precision)
	}

	return approximate_value(a.f64_value() * b.f64_value(), .is_double_precision)
}

fn binary_integer_multiply_integer(_ &Connection, a Value, b Value) !Value {
	x := a.int_value() * b.int_value()
	check_integer_range(x, .is_integer)!

	return new_integer_value(int(x))
}

fn binary_bigint_multiply_bigint(_ &Connection, a Value, b Value) !Value {
	// Two numbers with at most 31 bits have a product that fits in 64 bits.
	p, q := a.as_int(), b.as_int()
	if p >= -2147483648 && p <= 2147483647 && q >= -2147483648 && q <= 2147483647 {
		return new_bigint_value(p * q)
	}

	x := big.integer_from_i64(a.as_int())
	y := big.integer_from_i64(b.as_int())
	z := x * y
	check_numeric_range(new_numeric_from_string(z.str()), .is_bigint)!
	return new_bigint_value(big_integer_to_i64(z))
}

fn binary_double_precision_divide_double_precision(_ &Connection, a Value, b Value) !Value {
	if b.f64_value() == 0 {
		return sqlstate_22012() // division by zero
	}

	if a.f64_value() != 0 {
		return approximate_nonzero_value(a.f64_value() / b.f64_value(), .is_double_precision)
	}

	return approximate_value(a.f64_value() / b.f64_value(), .is_double_precision)
}

fn binary_integer_divide_integer(_ &Connection, a Value, b Value) !Value {
	if b.int_value() == 0 {
		return sqlstate_22012() // division by zero
	}

	// The smallest INTEGER divided by -1 is out of range.
	x := a.int_value() / b.int_value()
	check_integer_range(x, .is_integer)!

	return new_integer_value(int(x))
}

fn binary_bigint_divide_bigint(_ &Connection, a Value, b Value) !Value {
	if b.int_value() == 0 {
		return sqlstate_22012() // division by zero
	}

	// The smallest BIGINT divided by -1 is out of range.
	if a.int_value() == min_i64 && b.int_value() == -1 {
		return sqlstate_22003()
	}

	return new_bigint_value(a.int_value() / b.int_value())
}

fn binary_numeric_plus_numeric(_ &Connection, a Value, b Value) !Value {
	return new_numeric_value_from_numeric(check_numeric_precision(a.numeric_value().add(b.numeric_value()))!)
}

fn binary_numeric_minus_numeric(_ &Connection, a Value, b Value) !Value {
	return new_numeric_value_from_numeric(check_numeric_precision(a.numeric_value().subtract(b.numeric_value()))!)
}

fn binary_numeric_multiply_numeric(_ &Connection, a Value, b Value) !Value {
	return new_numeric_value_from_numeric(check_numeric_precision(a.numeric_value().multiply(b.numeric_value()))!)
}

fn binary_numeric_divide_numeric(_ &Connection, a Value, b Value) !Value {
	if b.as_f64()! == 0 {
		return sqlstate_22012() // division by zero
	}

	return new_numeric_value_from_numeric(check_numeric_precision(a.numeric_value().divide(b.numeric_value())!)!)
}

fn binary_smallint_plus_smallint(_ &Connection, a Value, b Value) !Value {
	x := i64(a.int_value() + b.int_value())
	check_integer_range(x, .is_smallint)!

	return new_smallint_value(i16(x))
}

fn binary_smallint_minus_smallint(_ &Connection, a Value, b Value) !Value {
	x := i64(a.int_value() - b.int_value())
	check_integer_range(x, .is_smallint)!

	return new_smallint_value(i16(x))
}

fn binary_smallint_multiply_smallint(_ &Connection, a Value, b Value) !Value {
	x := i64(a.int_value() * b.int_value())
	check_integer_range(x, .is_smallint)!

	return new_smallint_value(i16(x))
}

fn binary_smallint_divide_smallint(_ &Connection, a Value, b Value) !Value {
	if b.int_value() == 0 {
		return sqlstate_22012() // division by zero
	}

	// The smallest SMALLINT divided by -1 is out of range.
	x := a.int_value() / b.int_value()
	check_integer_range(x, .is_smallint)!

	return new_smallint_value(i16(x))
}

fn binary_real_plus_real(_ &Connection, a Value, b Value) !Value {
	return approximate_value(a.f64_value() + b.f64_value(), .is_real)
}

fn binary_real_minus_real(_ &Connection, a Value, b Value) !Value {
	return approximate_value(a.f64_value() - b.f64_value(), .is_real)
}

fn binary_real_multiply_real(_ &Connection, a Value, b Value) !Value {
	return approximate_value(a.f64_value() * b.f64_value(), .is_real)
}

fn binary_real_divide_real(_ &Connection, a Value, b Value) !Value {
	if b.f64_value() == 0 {
		return sqlstate_22012() // division by zero
	}

	return approximate_value(a.f64_value() / b.f64_value(), .is_real)
}

fn binary_decimal_plus_decimal(_ &Connection, a Value, b Value) !Value {
	return new_decimal_value_from_numeric(check_numeric_precision(a.numeric_in_place().add(b.numeric_in_place()))!)
}

fn binary_decimal_minus_decimal(_ &Connection, a Value, b Value) !Value {
	return new_decimal_value_from_numeric(check_numeric_precision(a.numeric_in_place().subtract(b.numeric_in_place()))!)
}

fn binary_decimal_multiply_decimal(_ &Connection, a Value, b Value) !Value {
	return new_decimal_value_from_numeric(check_numeric_precision(a.numeric_in_place().multiply(b.numeric_in_place()))!)
}

fn binary_decimal_divide_decimal(_ &Connection, a Value, b Value) !Value {
	if b.as_f64()! == 0 {
		return sqlstate_22012() // division by zero
	}

	return new_decimal_value_from_numeric(check_numeric_precision(a.numeric_in_place().divide(b.numeric_in_place())!)!)
}

// Before a DECFLOAT operator, vsql casts the operands to the same DECFLOAT
// type (see arithmetic_supertype). The result is rounded to the precision of
// that type.
//
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, General Rules, 7

fn unary_negate_decfloat(_ &Connection, v Value) !Value {
	return new_decfloat_value(v.typ, v.decfloat_in_place().neg())
}

fn binary_decfloat_plus_decfloat(_ &Connection, a Value, b Value) !Value {
	return new_decfloat_value(a.typ, a.decfloat_in_place().add(b.decfloat_in_place(), a.typ.size)!)
}

fn binary_decfloat_minus_decfloat(_ &Connection, a Value, b Value) !Value {
	return new_decfloat_value(a.typ, a.decfloat_in_place().subtract(b.decfloat_in_place(),
		a.typ.size)!)
}

fn binary_decfloat_multiply_decfloat(_ &Connection, a Value, b Value) !Value {
	return new_decfloat_value(a.typ, a.decfloat_in_place().multiply(b.decfloat_in_place(),
		a.typ.size)!)
}

fn binary_decfloat_divide_decfloat(_ &Connection, a Value, b Value) !Value {
	return new_decfloat_value(a.typ, a.decfloat_in_place().divide(b.decfloat_in_place(), a.typ.size)!)
}
