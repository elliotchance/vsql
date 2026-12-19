module vsql

// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>
//
// This file contains the comparison operators, such as = and <.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.3.2, Comparison of character strings
struct ComparisonPredicate {
	left  RowValueConstructorPredicand
	op    ComparisonOperator
	right RowValueConstructorPredicand
}

enum ComparisonOperator {
	equal
	not_equal
	less_than
	greater_than
	less_than_or_equal
	greater_than_or_equal
}

// check_ordering_operands returns an error if a comparison other than = or <>
// (which is an ordering operation) has an operand (or a field of a row) that
// is a large object.
//
// ISO/IEC 9075-2:2023, 9.14, Ordering operations, Syntax Rules, 1.a, 1.b, 2.a and 2.b
fn (op ComparisonOperator) check_ordering_operands(mut conn Connection, types []Type) ! {
	if op in [.equal, .not_equal] {
		return
	}
	for typ in types {
		check_ordering_operand(mut conn, typ, 'operand of ${op}')!
	}
}

fn (op ComparisonOperator) str() string {
	return match op {
		.equal { '=' }
		.not_equal { '<>' }
		.less_than { '<' }
		.greater_than { '>' }
		.less_than_or_equal { '<=' }
		.greater_than_or_equal { '>=' }
	}
}

// truth is the result of "X <op> Y", given the comparison of X with Y. The
// operators other than = and < are defined in terms of those two by ISO/IEC
// 9075-2:2023, 8.2, <comparison predicate>, Syntax Rules, 6. For example,
// "X >= Y" is "Y < X OR Y = X".
fn (op ComparisonOperator) truth(cmp CompareResult) Truth {
	if cmp == .is_unknown {
		return .is_unknown
	}

	result := match op {
		.equal { cmp == .is_equal }
		.not_equal { cmp != .is_equal }
		.greater_than { cmp == .is_greater }
		.less_than { cmp == .is_less }
		.greater_than_or_equal { cmp == .is_greater || cmp == .is_equal }
		.less_than_or_equal { cmp == .is_less || cmp == .is_equal }
	}

	return if result { Truth.is_true } else { Truth.is_false }
}

// row_truth returns the result of "X <op> Y" for two rows (of the same degree),
// from the comparison of each pair of fields in the same position. A value that
// is not a row is the same as a row with one field.
//
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 1.b.i
fn (op ComparisonOperator) row_truth(cmps []CompareResult) Truth {
	// 1) X = Y is True if every Xi = Yi is True, and 3) False if any of them is
	// False.
	mut equal := Truth.is_true
	for cmp in cmps {
		if cmp == .is_less || cmp == .is_greater {
			equal = .is_false
			break
		}
		if cmp == .is_unknown {
			equal = .is_unknown
		}
	}

	// 2) X < Y is True if the fields before the first field that is not equal
	// are equal, and that field is less. Thus, the first field for which Xi =
	// Yi is not True decides the result.
	mut first := CompareResult.is_equal
	for cmp in cmps {
		if cmp != .is_equal {
			first = cmp
			break
		}
	}

	// 4) X < Y is False if X = Y is True or Y < X is True, and 5) otherwise
	// it is Unknown. Y < X is the same, with the opposite order.
	less := if first == .is_less {
		Truth.is_true
	} else if equal == .is_true || first == .is_greater {
		Truth.is_false
	} else {
		Truth.is_unknown
	}
	greater := if first == .is_greater {
		Truth.is_true
	} else if equal == .is_true || first == .is_less {
		Truth.is_false
	} else {
		Truth.is_unknown
	}

	// The other operators are defined in terms of = and < by Syntax Rules, 6.
	return match op {
		.equal { equal }
		.not_equal { truth_not(equal) }
		.less_than { less }
		.greater_than { greater }
		.less_than_or_equal { truth_or(less, equal) }
		.greater_than_or_equal { truth_or(greater, equal) }
	}
}

fn (e ComparisonPredicate) pstr(params map[string]Value) string {
	return '${e.left.pstr(params)} ${e.op} ${e.right.pstr(params)}'
}

// check_row_comparison checks that vsql can compare the fields of two
// predicands (see compile_fields), from their types (see check_comparison).
// They must have the same number of fields. null_parameter tells, for each
// pair, if it has a dynamic parameter with the value NULL (see
// null_parameters). equality is true for an equality operation (see
// check_comparison).
//
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, Syntax Rules, 1 and 3
fn (mut c Compiler) check_row_comparison(left []Type, right []Type, null_parameter []bool, equality bool) ! {
	if left.len != right.len {
		return sqlstate_42601('cannot compare a row of degree ${left.len} with a row of degree ${right.len}')
	}

	for i, typ in left {
		c.check_comparison(typ, right[i], null_parameter[i], equality)!
	}
}

// null_parameters returns, for each position, if the field of left or right is
// a dynamic parameter with the value NULL. right can be empty (or shorter) when
// vsql did not compile its fields, such as the columns of a subquery.
// check_expr_comparison is check_row_comparison for two rows of expressions.
// It is a function, because -autofree does not free a call result that is an
// argument.
fn (mut c Compiler) check_expr_comparison(left []BoundExpr, right []BoundExpr, equality bool) ! {
	left_types := expr_types(left)
	right_types := expr_types(right)
	nulls := null_parameters(left, right)
	c.check_row_comparison(left_types, right_types, nulls, equality)!
}

// expr_types is the type of each expression. It is a loop, because
// -autofree does not free the result of map
// (https://github.com/vlang/v/issues/33831).
fn expr_types(exprs []BoundExpr) []Type {
	mut types := []Type{cap: exprs.len}
	for i in 0 .. exprs.len {
		types << exprs[i].typ
	}

	return types
}

// null_parameters returns, for each position, if the field of left or right is
// a dynamic parameter with the value NULL. right can be empty (or shorter) when
// vsql did not compile its fields, such as the columns of a subquery.
fn null_parameters(left []BoundExpr, right []BoundExpr) []bool {
	mut nulls := []bool{len: left.len}
	for i, field in left {
		nulls[i] = field.null_parameter || (i < right.len && right[i].null_parameter)
	}

	return nulls
}

// run_fields evaluates each field of a predicand (see compile_fields).
fn run_fields(mut conn Connection, fields []BoundExpr, data Row, params map[string]Value) ![]Value {
	mut values := []Value{cap: fields.len}
	for i in 0 .. fields.len {
		values << fields[i].eval(mut conn, data, params)!
	}

	return values
}

// compare_rows compares each pair of fields in the same position of two rows of
// the same degree (see row_truth). It compares all of the pairs, so fields
// that vsql cannot compare are always an error.
fn compare_rows(conn &Connection, x []Value, y []Value) ![]CompareResult {
	mut cmps := []CompareResult{cap: x.len}
	for i, value in x {
		cmps << compare(conn, value, y[i])!
	}

	return cmps
}

// compare_fields returns the comparison "left op right". left and right are
// the fields of two rows of the same degree, or two values (one field each).
// vsql already checked that it can compare them.
fn compare_fields(op ComparisonOperator, left []BoundExpr, right []BoundExpr) BoundExpr {
	if left.len == 1 {
		// The last entry for the operator is for all of the types that vsql
		// can compare (see operators).
		name := 'COMPARE ${op}'
		entry := operators.filter(it.name == name).last()
		return bound_expr(name, new_type('BOOLEAN', 0, 0), [left[0], right[0]], entry,
			eval_operator)
	}

	mut args := left.clone()
	args << right
	return bound_expr('COMPARE ROW ${op}', new_type('BOOLEAN', 0, 0), args, ComparisonData{op, left.len},
		eval_row_comparison)
}

// compile_comparison compiles the comparison. If it is retrospective (see
// Clause.check_condition), the greater comparand can be the current date or
// timestamp.
//
// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, Syntax Rules, 7.c.ii
fn (e ComparisonPredicate) compile_comparison(mut c Compiler, retrospective bool) !BoundExpr {
	// The case operand of a simple CASE (see CaseOperand) and a subquery (see
	// Subquery.compile_fields) can be a row.
	if e.left is ExplicitRowValueConstructor || e.right is ExplicitRowValueConstructor
		|| e.left.is_case_operand() || is_subquery(e.left) || is_subquery(e.right) {
		return e.compile_row_comparison(mut c)!
	}

	mut untyped_left := if retrospective && e.op in [.greater_than, .greater_than_or_equal] {
		c.compile_retrospective(e.left)!
	} else {
		e.left.compile(mut c)!
	}
	mut untyped_right := if retrospective && e.op in [.less_than, .less_than_or_equal] {
		c.compile_retrospective(e.right)!
	} else {
		e.right.compile(mut c)!
	}

	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxi
	// The operands are typed in place (see set_pair_types).
	c.set_pair_types(mut untyped_left, mut untyped_right, same_type)
	// A local, because -autofree does not free an array literal that is an
	// argument of a ! call.
	operand_types := [untyped_left.typ, untyped_right.typ]
	e.op.check_ordering_operands(mut c.conn, operand_types)!
	c.check_comparison(untyped_left.typ, untyped_right.typ, untyped_left.null_parameter
		|| untyped_right.null_parameter, e.op in [.equal, .not_equal])!

	// vsql can compare a dynamic parameter with the value NULL with all types
	// (see check_comparison). Thus, it finds the operator for the type of the
	// other operand.
	left_type := if untyped_left.null_parameter { untyped_right.typ } else { untyped_left.typ }
	right_type := if !untyped_left.null_parameter && untyped_right.null_parameter {
		untyped_left.typ
	} else {
		untyped_right.typ
	}

	// A local, because -autofree does not free an array literal that is an
	// argument of a ! call.
	literal_args := [untyped_left, untyped_right]
	return c.compile_operator('COMPARE ${e.op}', e.op.str(), literal_args, left_type,
		right_type, new_type('BOOLEAN', 0, 0))!
}

// ComparisonData is the BoundData of a comparison of rows. The first fields
// operands are one side, and the other operands are the other side.
struct ComparisonData {
	op     ComparisonOperator
	fields int
}

// compare_equal and the other functions below are the comparison operators
// of two values (see operators).
fn compare_equal(mut conn Connection, _ Type, left Value, right Value) !Value {
	return ComparisonOperator.equal.truth(compare(conn, left, right)!).value()
}

fn compare_not_equal(mut conn Connection, _ Type, left Value, right Value) !Value {
	return ComparisonOperator.not_equal.truth(compare(conn, left, right)!).value()
}

fn compare_less_than(mut conn Connection, _ Type, left Value, right Value) !Value {
	return ComparisonOperator.less_than.truth(compare(conn, left, right)!).value()
}

fn compare_greater_than(mut conn Connection, _ Type, left Value, right Value) !Value {
	return ComparisonOperator.greater_than.truth(compare(conn, left, right)!).value()
}

fn compare_less_than_or_equal(mut conn Connection, _ Type, left Value, right Value) !Value {
	return ComparisonOperator.less_than_or_equal.truth(compare(conn, left, right)!).value()
}

fn compare_greater_than_or_equal(mut conn Connection, _ Type, left Value, right Value) !Value {
	return ComparisonOperator.greater_than_or_equal.truth(compare(conn, left, right)!).value()
}

fn eval_row_comparison(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as ComparisonData)
	x := run_fields(mut conn, e.args[..d.fields], data, params)!
	y := run_fields(mut conn, e.args[d.fields..], data, params)!

	return d.op.row_truth(compare_rows(conn, x, y)!).value()
}

// compile_row_comparison compiles a comparison where either side is a row.
fn (e ComparisonPredicate) compile_row_comparison(mut c Compiler) !BoundExpr {
	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxi
	// A local, because -autofree leaks the array when the call fails (vlang/v#34160).
	left_fields := e.left.compile_fields(mut c)!
	right_fields := e.right.compile_fields(mut c)!
	mut rows := [left_fields, right_fields]
	c.set_row_types(mut rows)
	left_types := expr_types(rows[0])
	right_types := expr_types(rows[1])
	mut types := left_types.clone()
	// One at a time, because -autofree does not free an array that is
	// appended (moved) to another array.
	for t in right_types {
		types << t
	}
	e.op.check_ordering_operands(mut c.conn, types)!
	nulls := null_parameters(rows[0], rows[1])
	c.check_row_comparison(left_types, right_types, nulls, e.op in [.equal, .not_equal])!

	fields := left_types.len
	args := flatten(mut rows)
	// A local, because -autofree does not free a string that is an
	// argument (bound_expr copies it).
	bound_op := 'COMPARE ROW ${e.op}'
	return bound_expr(bound_op, new_type('BOOLEAN', 0, 0), args, ComparisonData{e.op, fields},
		eval_row_comparison)
}

// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, Format,
// <comparison predicate part 2>
struct ComparisonPredicatePart2 {
	op   ComparisonOperator
	expr RowValueConstructorPredicand
}

enum CompareResult as i8 {
	is_unknown = 0 // same as NULL
	is_less    = 1
	is_equal   = 2
	is_greater = 3
}

// compare compares two values like a <comparison predicate>. The result is
// is_unknown if one value is NULL. ORDER BY, MAX, MIN and the grouping
// operations also use compare, and they decide what a NULL means for them.
//
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 1-9
fn compare(conn &Connection, xv Value, yv Value) !CompareResult {
	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 1.a:
	// If either value is NULL the comparison is Unknown.
	if xv.is_null || yv.is_null {
		return .is_unknown
	}

	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules,
	// 1.b.i-1b.iv describe the comparisons of rows, arrays, multisets and
	// user-defined types. vsql compares a row one field at a time (see
	// row_truth), and does not support the other types. Thus, rule 1b.v
	// applies to each comparison of two values. X = Y is True when XV is equal
	// to YV, and X < Y is True when XV is less than YV. If not, they are
	// False. The other
	// General Rules define "equal" and "less than" for each type.

	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 2
	if xv.typ.typ.is_number() && yv.typ.typ.is_number() {
		return compare_numbers(xv, yv)
	}

	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 3
	if xv.typ.typ.is_string() && yv.typ.typ.is_string() {
		return compare_strings(xv, yv, conn.session_collation)
	}

	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 4 and 5
	if xv.typ.typ.is_binary_string() && yv.typ.typ.is_binary_string() {
		return compare_binary_strings(xv.string_value(), yv.string_value())
	}

	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 6
	//
	// Datetimes are comparable only if they have the same primary fields
	// (ISO/IEC 9075-2:2023, 4.7.2, Datetimes). Thus, vsql cannot compare
	// a DATE with a TIME or TIMESTAMP without a CAST.
	if xv.typ.typ.is_datetime() && yv.typ.typ.is_datetime()
		&& datetime_fields(xv.typ.typ) == datetime_fields(yv.typ.typ) {
		return compare_datetimes(conn, xv, yv)
	}

	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 7,
	// 7.a and 7.b: vsql compares intervals of the same class as integers of
	// their least significant field. Each value is already a number of months
	// or microseconds.
	if xv.typ.typ.is_interval() && xv.typ.typ == yv.typ.typ {
		x := xv.int_value()
		y := yv.int_value()
		return if x < y {
			CompareResult.is_less
		} else if x > y {
			CompareResult.is_greater
		} else {
			CompareResult.is_equal
		}
	}

	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 8
	if xv.typ.typ == .is_boolean && yv.typ.typ == .is_boolean {
		return compare_booleans(xv, yv)
	}

	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 9
	// compares REF values octet by octet. Reference types are not supported.

	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 10
	if xv.typ.typ == .is_json && yv.typ.typ == .is_json {
		// Locals, because -autofree does not free a call result that is an
		// argument.
		x_text := xv.string_value()
		y_text := yv.string_value()
		x_root := jsonb_root(x_text)
		y_root := jsonb_root(y_text)
		return compare_json(x_root, y_root)
	}

	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, Syntax Rules, 3:
	// the operands must be comparable.
	return sqlstate_42883('cannot compare ${xv.typ} and ${yv.typ}')
}

// datetime_fields describes the primary datetime fields of a datetime type,
// which is the same with or without a time zone.
fn datetime_fields(t SQLType) string {
	return match t {
		.is_date { 'DATE' }
		.is_time_with_time_zone, .is_time_without_time_zone { 'TIME' }
		else { 'TIMESTAMP' }
	}
}

// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 6: the
// comparison of two datetimes uses the sign of their difference, in units of
// their least significant field (also fractional seconds).
fn compare_datetimes(conn &Connection, xv Value, yv Value) CompareResult {
	// compare_strings is only invoked when both sides are known to use
	// time_value.
	mut x := xv.time_value().i64()
	mut y := yv.time_value().i64()

	// vsql compares datetimes with time zones in UTC (General Rule 6). If only
	// one of them has a time zone, the other one is in the time zone of the
	// session.
	if xv.typ.has_time_zone() || yv.typ.has_time_zone() {
		_, session_time_zone := conn.session_now()
		x = xv.time_value().utc_micros(if xv.typ.has_time_zone() {
			xv.time_value().time_zone
		} else {
			session_time_zone
		})
		y = yv.time_value().utc_micros(if yv.typ.has_time_zone() {
			yv.time_value().time_zone
		} else {
			session_time_zone
		})
	}

	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 6.a:
	// equal when the difference is zero.
	diff := x - y
	if diff == 0 {
		return .is_equal
	}

	// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 6.b:
	// less than when the difference is negative.
	if diff < 0 {
		return .is_less
	}

	return .is_greater
}

// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 2: vsql
// compares numbers by their algebraic value.
fn compare_numbers(xv Value, yv Value) !CompareResult {
	// A DECFLOAT is compared exactly, with any other number.
	if xv.typ.typ == .is_decfloat && yv.typ.typ == .is_decfloat {
		return compare_decfloat(xv.decfloat_in_place(), yv.decfloat_in_place())
	}
	if xv.typ.typ == .is_decfloat || yv.typ.typ == .is_decfloat {
		return xv.as_numeric()!.compare(yv.as_numeric()!)
	}

	if (xv.typ.typ == .is_decimal || xv.typ.typ == .is_numeric)
		&& (yv.typ.typ == .is_decimal || yv.typ.typ == .is_numeric) {
		return xv.numeric_in_place().compare(yv.numeric_in_place())
	}

	// An exact number compared with an integer is compared exactly, rather than
	// as an approximate number.
	if (xv.typ.typ in [.is_decimal, .is_numeric] && yv.typ.uses_int())
		|| (xv.typ.uses_int() && yv.typ.typ in [.is_decimal, .is_numeric]) {
		return xv.as_numeric()!.compare(yv.as_numeric()!)
	}

	if (xv.typ.typ == .is_smallint || xv.typ.typ == .is_integer || xv.typ.typ == .is_bigint)
		&& (yv.typ.typ == .is_smallint || yv.typ.typ == .is_integer || yv.typ.typ == .is_bigint) {
		x := xv.int_value()
		y := yv.int_value()

		if x < y {
			return .is_less
		}

		if x > y {
			return .is_greater
		}

		return .is_equal
	}

	x := xv.as_f64()!
	y := yv.as_f64()!

	if x < y {
		return .is_less
	}

	if x > y {
		return .is_greater
	}

	return .is_equal
}

// compare_strings compares two character strings with their collation (see
// runtime_collation), or the SQL-session collation (see
// session_compare_collation).
//
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 3
// ISO/IEC 9075-2:2023, 9.11, Equality operations, Syntax Rules, 4
// ISO/IEC 9075-2:2023, 9.12, Grouping operations, Syntax Rules, 4
// ISO/IEC 9075-2:2023, 9.14, Ordering operations, Syntax Rules, 4
fn compare_strings(xv Value, yv Value, session Collation) CompareResult {
	return compare_collated(xv.string_value(), yv.string_value(), session_compare_collation(runtime_collation(xv.typ.collation,
		yv.typ.collation), session))
}

// compare_binary_strings compares two binary strings octet by octet. When one
// is the start of the other, the shorter one is less. This is also true if the
// remaining octets of the longer one are all X'00' (the standard lets each
// implementation decide this). This is the same order as their keys (see
// write_key_binary).
//
// ISO/IEC 9075-2:2023, 4.4.2, Binary string comparison
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 5.a-5.e
fn compare_binary_strings(x string, y string) CompareResult {
	if x < y {
		return .is_less
	}

	if x > y {
		return .is_greater
	}

	return .is_equal
}

// compare_json compares the JSON nodes x and y by their keys (see
// write_key_json). Two JSON values are equal if they are equivalent, which is
// when they have the same key.
//
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 10.a
fn compare_json(x []u8, y []u8) CompareResult {
	mut x_key := new_empty_bytes()
	write_key_json(mut x_key, x)
	mut y_key := new_empty_bytes()
	write_key_json(mut y_key, y)

	// The buffers, not copies from bytes(), because -autofree does not free a
	// call result that is a receiver.
	cmp := compare_bytes(x_key.data, y_key.data)
	if cmp < 0 {
		return .is_less
	}
	if cmp > 0 {
		return .is_greater
	}

	return .is_equal
}

// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, General Rules, 8: True
// is greater than False.
fn compare_booleans(xv Value, yv Value) CompareResult {
	// compare_booleans is only invoked when both sides are known to use
	// bool_value.
	x := xv.bool_value()
	y := yv.bool_value()

	if x == .is_true && y == .is_false {
		return .is_greater
	}

	if x == .is_false && y == .is_true {
		return .is_less
	}

	return .is_equal
}

// comparison_predicate_part_2 is the remaining part of a
// <comparison predicate>. If ALL, SOME or ANY and a subquery come after the
// comp_op, it is a <quantified comparison predicate>. "x = ANY ((SELECT 1) +
// 1)" is a comparison with the aggregate function ANY (see parenthesized).
fn (mut p Parser) comparison_predicate_part_2(left RowValueConstructorPredicand) !Predicate {
	op := p.comp_op()!
	if p.peek() == token_all || (p.peek() in [token_some, token_any] && p.at_subquery(1)) {
		mark := p.mark()
		all := p.peek() == token_all
		p.pos++
		if subquery := p.table_subquery() {
			return Predicate(QuantifiedComparisonPredicate{
				expr:     left
				op:       op
				all:      all
				subquery: p.new_subquery(subquery.body as QueryExpression)
			})
		} else {
			if err !is ParseUnhandled || all {
				return err
			}
		}
		p.reset(mark)
	}

	right_operand := p.operand()!
	right := p.row_value_predicand(right_operand)!
	return Predicate(ComparisonPredicate{left, op, right})
}

// comp_op is a <comp op>. "!=" is not in the standard (V301-01).
fn (mut p Parser) comp_op() !ComparisonOperator {
	op := match p.peek() {
		token_operator_equals {
			ComparisonOperator.equal
		}
		token_operator_not_equals {
			ComparisonOperator.not_equal
		}
		token_operator_bang_equals {
			p.flag(vsql_bang_equals)
			ComparisonOperator.not_equal
		}
		token_operator_less_than {
			ComparisonOperator.less_than
		}
		token_operator_greater_than {
			ComparisonOperator.greater_than
		}
		token_operator_less_equals {
			ComparisonOperator.less_than_or_equal
		}
		token_operator_greater_equals {
			ComparisonOperator.greater_than_or_equal
		}
		else {
			return unhandled()
		}
	}
	p.pos++

	return op
}
