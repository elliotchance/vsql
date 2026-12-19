module vsql

import math
import math.big
import math.bits

// ISO/IEC 9075-2:2023, 10.9, <aggregate function>
//
// This file contains the aggregate functions, such as COUNT and SUM, which
// calculate one value from a group of rows.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.18 (Data analysis operations involving tables)

type AggregateFunction = AggregateFunctionCount
	| JsonArrayAggregate
	| JsonObjectAggregate
	| ListaggSetFunction
	| OrderedSetFunction
	| RoutineInvocation

fn (e AggregateFunction) pstr(params map[string]Value) string {
	return match e {
		AggregateFunctionCount { 'COUNT(*)${filter_pstr(e.filter, params)}' }
		JsonArrayAggregate { e.pstr(params) }
		JsonObjectAggregate { e.pstr(params) }
		ListaggSetFunction { e.pstr(params) }
		OrderedSetFunction { e.pstr(params) }
		RoutineInvocation { e.pstr(params) }
	}
}

fn (e AggregateFunction) compile(mut c Compiler) !BoundExpr {
	match e {
		AggregateFunctionCount {
			// COUNT(*) has no argument, so its filter does not change the query
			// that it is an aggregate of (this query).
			aggregated_start := c.begin_aggregated_columns()
			// A local, because -autofree does not free a call result that is an
			// argument.
			filter_text := e.pstr(c.params)
			filter := compile_filter(mut c, e.filter, filter_text) or {
				c.end_aggregated_columns(aggregated_start)
				return err
			}
			c.end_aggregated_columns(aggregated_start)
			// Locals, because -autofree does not free a call result or a
			// struct literal that is an argument or a receiver.
			no_args := []BoundExpr{}
			text := e.pstr(c.params)
			key := aggregate_key('COUNT(*)', no_args, filter, text)
			identifier := Identifier{
				custom_id:  key.clone()
				custom_typ: new_type('INTEGER', 0, 0)
			}
			compiled := identifier.compile(mut c)!

			// The outer query calculates an aggregate function of the outer
			// query (see Subquery.plan), and the result is a value of its row.
			scope := c.aggregation_scope()!
			if scope >= 0 {
				// An aggregate function that contains this one does not see it
				// as an aggregate function, because it is a value of this
				// query.
				//
				// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 1
				if c.in_aggregate {
					return sqlstate_42601('nested set function: ${e.pstr(c.params)}')
				}

				c.conn.subquery_scopes[scope].aggregates << GroupAggregate{e, key.clone()}

				return BoundExpr{
					eval_fn:      eval_outer_aggregate
					args:         [compiled]
					data:         OuterAggregateData{scope}
					typ:          new_type('INTEGER', 0, 0)
					contains_agg: false
				}
			}

			c.aggregates << GroupAggregate{e, key.clone()}

			return BoundExpr{
				eval_fn:      eval_count_star
				args:         [compiled]
				typ:          new_type('INTEGER', 0, 0)
				contains_agg: true
			}
		}
		JsonArrayAggregate {
			return e.compile(mut c)!
		}
		JsonObjectAggregate {
			return e.compile(mut c)!
		}
		ListaggSetFunction {
			return e.compile(mut c)!
		}
		OrderedSetFunction {
			return e.compile(mut c)!
		}
		RoutineInvocation {
			return e.compile(mut c)!
		}
	}
}

// The ops of the aggregate functions are empty.
fn eval_count_star(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	return e.args[0].eval(mut conn, data, params)!
}

// OuterAggregateData is the BoundData of an aggregate function of an outer
// query (at scope). Its value is in the row of that query.
struct OuterAggregateData {
	scope int
}

fn eval_outer_aggregate(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	scope := (e.data as OuterAggregateData).scope
	return e.args[0].eval(mut conn, conn.subquery_scopes[scope].row, params)!
}

struct AggregateFunctionCount {
	filter ?&BooleanValueExpression
}

// with_filter adds the <search condition> of a <filter clause> to a general set
// function or an ordered set function. The filter is a node of the statement
// (see Parser.box), so that vsql frees it with the statement. Each result is a
// copy of e, and not a struct update of e, because the caller frees e.
fn (mut p Parser) with_filter(e AggregateFunction, filter BooleanValueExpression) AggregateFunction {
	if e is JsonArrayAggregate {
		mut f := own_value(e)
		unsafe {
			f.filter = p.box(filter)
		}
		return f
	}
	if e is JsonObjectAggregate {
		mut f := own_value(e)
		unsafe {
			f.filter = p.box(filter)
		}
		return f
	}
	if e is ListaggSetFunction {
		mut f := own_value(e)
		unsafe {
			f.filter = p.box(filter)
		}
		return f
	}
	if e is OrderedSetFunction {
		mut f := own_value(e)
		unsafe {
			f.filter = p.box(filter)
		}
		return f
	}

	f := e as RoutineInvocation
	return RoutineInvocation{
		function_name: own_string(f.function_name)
		args:          own_array(f.args)
		distinct:      f.distinct
		filter:        p.box(filter)
	}
}

// A GroupAggregate is an aggregate function that GroupOperation calculates for
// each group. key is the name of its result in the row of the group (see
// aggregate_key).
struct GroupAggregate {
	func AggregateFunction
	key  string
}

// aggregate_key is the name of the result of an aggregate function in the row
// of its group. name is the function (such as "SUM" or "SUM DISTINCT"), args
// are its compiled arguments and filter is its compiled FILTER. Two aggregate
// functions have the same key when they are the same function of the same
// values (see same_expr), such as SUM(x) and SUM(t.x). Thus, vsql calculates
// the result one time. If vsql cannot compare a part (see BoundExpr.key), the
// key is the text of the function (text).
fn aggregate_key(name string, args []BoundExpr, filter []BoundExpr, text string) string {
	mut parts := []string{cap: args.len}
	for arg in args {
		parts << arg.key() or { return text }
	}
	mut key := 'AGG ${name}(${parts.join(', ')})'
	for f in filter {
		key += ' FILTER ${f.key() or { return text }}'
	}

	return key
}

// sorted_aggregate_key is aggregate_key for an aggregate function that also
// has sort keys, such as LISTAGG or PERCENTILE_CONT. keys are the compiled sort
// keys of order. name must also contain each option that changes the result,
// such as the separator of LISTAGG. Thus:
//
// - Two functions have the same key when each sort key is the same expression,
//   with the same direction and the same position of NULLs.
// - If vsql cannot compare a sort key, the key is the text of the function.
fn sorted_aggregate_key(name string, args []BoundExpr, order []SortSpecification, keys []BoundExpr, filter []BoundExpr, text string) string {
	mut parts := []string{cap: keys.len}
	for i, spec in order {
		direction := if spec.is_asc { 'ASC' } else { 'DESC' }
		nulls := if spec.nulls_first { 'FIRST' } else { 'LAST' }
		// Locals, as in aggregate_key. The result is always a new string.
		key := keys[i].key() or { return text.clone() }
		part := '${key} ${direction} NULLS ${nulls}'
		parts << part
	}
	joined := parts.join(', ')
	ordered_name := '${name} ORDER BY (${joined})'

	return aggregate_key(ordered_name, args, filter, text)
}

// aggregate_result returns the result of the aggregate function e, after the
// compiler compiles its arguments (and filter) with in_aggregate set. typ is
// its declared type, and in_aggregate tells if it is in the argument of another
// aggregate function. GroupOperation calculates the result for each group, and
// keeps it in the row with the name of the function.
fn aggregate_result(mut c Compiler, e AggregateFunction, typ Type, in_aggregate bool, key string) !BoundExpr {
	// A local, because -autofree does not free a struct literal that is a
	// receiver.
	identifier := Identifier{
		custom_id:  key.clone()
		custom_typ: typ
	}
	mut compiled := identifier.compile(mut c)!

	// The outer query calculates an aggregate function of the outer query (see
	// Subquery.plan), and the result is a value of its row.
	scope := c.aggregation_scope()!
	if scope >= 0 {
		// An aggregate function that contains this one does not see it as an
		// aggregate function, because it is a value of this query.
		//
		// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 1
		if in_aggregate {
			return sqlstate_42601('nested set function: ${e.pstr(c.params)}')
		}

		c.conn.subquery_scopes[scope].aggregates << GroupAggregate{e, key}

		return BoundExpr{
			eval_fn:      eval_outer_aggregate
			args:         [compiled]
			data:         OuterAggregateData{scope}
			typ:          compiled.typ
			contains_agg: false
		}
	}

	c.aggregates << GroupAggregate{e, key}

	// Set in place, because -autofree frees compiled, and a struct update of
	// compiled would share its fields.
	unsafe {
		compiled.contains_agg = true
	}
	return compiled
}

fn filter_pstr(filter ?&BooleanValueExpression, params map[string]Value) string {
	if f := filter {
		return ' FILTER (WHERE ${f.pstr(params)})'
	}

	return ''
}

// compile_filter checks the <search condition> of the <filter clause> of the
// aggregate function agg. Like the argument of an aggregate function, it can
// use all of the columns of a grouped query. It cannot contain an aggregate
// function or a subquery (see Subquery.plan). vsql has no window functions.
// Call compile_filter after the compiler compiles the arguments.
//
// Only the columns of the arguments are aggregated column references, so the
// filter does not change the query that agg is an aggregate of. vsql evaluates
// the filter on the rows of that query, so the filter can use only its
// columns.
//
// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 4 and 5
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 8
fn compile_filter(mut c Compiler, filter ?&BooleanValueExpression, agg string) ![]BoundExpr {
	f := filter or { return [] }

	in_aggregate := c.in_aggregate
	c.in_aggregate = true
	columns := c.aggregated_columns.len
	defer {
		c.in_aggregate = in_aggregate
		c.truncate_aggregated_columns(columns)
	}

	scope := c.aggregation_scope()!
	compiled := f.compile(mut c)!
	if compiled.contains_agg {
		return sqlstate_42601('nested set function: ${agg}')
	}

	// An index, because -autofree copies each value of a for loop.
	for i in columns .. c.aggregated_columns.len {
		column_scope := c.aggregated_columns[i].scope
		if column_scope == scope {
			continue
		}

		// Outer queries have lower scopes, and this query is -1.
		if scope < 0 || (column_scope >= 0 && column_scope < scope) {
			return sqlstate_42601('outer reference in FILTER: ${c.aggregated_columns[i].name}')
		}

		return sqlstate_42601('inner reference in FILTER: ${c.aggregated_columns[i].name}')
	}

	if compiled.typ.typ != .is_boolean {
		return sqlstate_42804('in FILTER', 'BOOLEAN', compiled.typ.str())
	}

	return [compiled]
}

// filter_rows returns the rows of a group that an aggregate function uses. If
// there is a <filter clause>, they are only the rows where its search condition
// is True.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 4
fn filter_rows(mut c Compiler, filter ?&BooleanValueExpression, rows []Row) !FilteredRows {
	mut result := FilteredRows{
		rows: []Row{cap: rows.len}
	}
	f := filter or {
		for i in 0 .. rows.len {
			result.add(&rows[i])
		}
		return result
	}

	compiled := f.compile(mut c)!
	for i in 0 .. rows.len {
		if compiled.eval(mut c.conn, rows[i], c.params)!.is_true() {
			result.add(&rows[i])
		}
	}

	return result
}

// FilteredRows is the rows that a set function reads (see filter_rows). It
// shares the rows with the group, so free frees only the array. With
// -autofree, V calls only that free when it frees a FilteredRows.
struct FilteredRows {
mut:
	rows []Row
}

// add adds a row that the set shares. The array has the capacity for all of
// the rows of the group, so it never grows.
fn (mut s FilteredRows) add(row &Row) {
	unsafe {
		vmemcpy(&u8(s.rows.data) + s.rows.len * int(sizeof(Row)), row, int(sizeof(Row)))
		s.rows.len++
	}
}

// non_null_values removes NULLs before a general set function is applied. If
// all values are NULL (or there are no values) the result will be NULL.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 7.a
fn non_null_values(values []Value) []Value {
	return values.filter(!it.is_null)
}

// distinct_values removes NULLs and duplicates for a general set function with
// DISTINCT, such as COUNT(DISTINCT x). Values are duplicates if they are equal
// with =, so 1.5 and 1.50 (or 'a' and 'a ') are the same value. The function
// keeps the first value of each set of duplicates.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 7.b
//
// Values that are equal with = have the same key (as in a PRIMARY KEY), and
// values that are not equal have different keys. Thus, the function finds each
// value by its key, and does not compare it with each value that it kept. The
// key depends on the type, so the function first casts each value to the
// declared type of the argument (typ).
fn distinct_values(mut conn Connection, values []Value, typ Type) ![]Value {
	mut seen := map[string]bool{}
	mut result := []Value{}
	// Locals and an index, because -autofree does not free a call result that
	// is an argument. It also does not free the copy of each value of a for
	// loop.
	non_null := non_null_values(values)
	for i in 0 .. non_null.len {
		mut key := new_empty_bytes()
		key_value := cast(mut conn, non_null[i], typ)!
		write_key_value(mut key, key_value, typ)
		k := key.data.bytestr()
		if k !in seen {
			seen[k] = true
			result << non_null[i]
		}
	}

	return result
}

// set_function_type is the declared type of the result of a general set
// function with an argument of type t.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 4, 7 and 9
fn set_function_type(name string, t Type) Type {
	// The implementation-defined type of COUNT (SR 4), and of REGR_COUNT, which
	// also counts rows (SR 9.c.i).
	if name in ['COUNT', 'REGR_COUNT'] {
		return new_type('INTEGER', 0, 0)
	}

	// SUM, AVG and the variance and standard deviation of a DECFLOAT have the
	// same precision (SR 7.g.v and 7.h.i).
	if t.typ == .is_decfloat && name in ['SUM', 'AVG', 'STDDEV_POP', 'STDDEV_SAMP', 'VAR_POP',
		'VAR_SAMP'] {
		return Type{ typ: .is_decfloat, size: decfloat_precision([t]) }
	}

	// The standard lets each implementation decide the approximate numeric type
	// of the variance and standard deviation (SR 7.h.ii, 7.i and 7.j), and of
	// the other binary set functions (SR 9.c.ii.2). A DOUBLE PRECISION is
	// at least as precise as all arguments. MEDIAN is a DOUBLE PRECISION, like
	// PERCENTILE_CONT (V405-03).
	if name in ['STDDEV_POP', 'STDDEV_SAMP', 'VAR_POP', 'VAR_SAMP', 'MEDIAN']
		|| name in binary_set_functions {
		return new_type('DOUBLE PRECISION', 0, 0)
	}

	// The product of integers is a BIGINT, like their sum. The product of exact
	// numbers cannot keep their scale, because its scale is the sum of the
	// scales of all of the values. Thus, it is a DOUBLE PRECISION, like the
	// product of approximate numbers (V405-02).
	if name == 'PRODUCT' {
		return match t.typ {
			.is_smallint, .is_integer, .is_bigint { new_type('BIGINT', 0, 0) }
			else { new_type('DOUBLE PRECISION', 0, 0) }
		}
	}

	// The sum of exact numbers keeps the scale (SR 7.g.ii). It has no limit on
	// the precision, because the sum can need more digits than each of the
	// values. The sum of integers is a BIGINT, so that an overflow is less
	// probable.
	if name == 'SUM' {
		return match t.typ {
			.is_smallint, .is_integer, .is_bigint { new_type('BIGINT', 0, 0) }
			.is_numeric, .is_decimal { Type{ typ: t.typ, scale: t.scale } }
			// The sum of intervals has the same fields, and the leading field
			// precision is the maximum (SR 7.g.vi). vsql uses an interval type
			// with a size of 0 only to register the function.
			.is_interval_year_month, .is_interval_day_time {
				if t.size == 0 {
					t
				} else {
					with_leading_precision(t, max_interval_leading_precision)
				}
			}
			else { Type{ typ: t.typ } }
		}
	}

	// The average of exact numbers is a NUMERIC (or a DECIMAL for a DECIMAL)
	// with the scale of a division (see division_scale). It has at least the
	// same number of digits before the decimal point (SR 7.g.iii). An integer
	// has a scale of 0, so its average is also a NUMERIC. vsql truncates the
	// average to that scale.
	if name == 'AVG' && t.typ in [.is_smallint, .is_integer, .is_bigint, .is_numeric, .is_decimal] {
		p := t.exact_precision()
		scale := division_scale(t.scale, 0)
		size := if p == 0 { 0 } else { math.min(p - t.scale + scale, max_numeric_precision) }
		typ := if t.typ == .is_decimal { SQLType.is_decimal } else { SQLType.is_numeric }
		return Type{ typ: typ, size: size, scale: scale }
	}

	// MAX, MIN and ANY_VALUE have the type of their argument (SR 7.f). EVERY,
	// ANY and SOME are a BOOLEAN, like their argument (SR 7.e). AVG of an
	// approximate numeric also has the type of its argument, because it needs
	// only at least the same precision (SR 7.g.iv).
	return Type{ typ: t.typ, size: t.size, scale: t.scale, collation: t.collation }
}

// sum_f64 is the sum of values as DOUBLE PRECISION.
fn sum_f64(values []Value) f64 {
	mut sum := 0.0
	for value in values {
		sum += value.f64_value()
	}

	return sum
}

// eval_set_function returns the result of the general set function (such as
// SUM) for the values of one group, where t is the declared type of the
// argument.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 3.e
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 7
fn eval_set_function(mut conn Connection, name string, all_values []Value, t Type) !Value {
	values := non_null_values(all_values)
	typ := set_function_type(name, t)

	if name == 'COUNT' {
		return new_integer_value(values.len)
	}

	if values.len == 0 {
		return Value{
			typ:     typ
			is_null: true
		}
	}

	// EVERY is TRUE if all of the values are TRUE, and ANY (or SOME) is TRUE if
	// one or more values are TRUE. Unknown values are NULLs, and
	// non_null_values removed them.
	//
	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 7.d.vii and 7.d.viii
	if name == 'EVERY' {
		return new_boolean_value(values.all(it.bool_value() == .is_true))
	}
	if name in ['ANY', 'SOME'] {
		return new_boolean_value(values.any(it.bool_value() == .is_true))
	}

	if name == 'MEDIAN' {
		return eval_median(mut conn, values)!
	}

	if typ.typ == .is_decfloat && name != 'MAX' && name != 'MIN' {
		return eval_decfloat_set_function(name, values, typ)!
	}

	if name in ['STDDEV_POP', 'STDDEV_SAMP', 'VAR_POP', 'VAR_SAMP'] {
		return eval_variance(name, values)!
	}

	// ANY_VALUE is an implementation-dependent value of the group. In vsql, it
	// is the first value that is not NULL. The order in which vsql reads the
	// rows decides which value is first, so it is possibly non-deterministic.
	// But an aggregate cannot be in a CHECK constraint or a generated column.
	//
	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 7.d.v
	// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.ap
	if name == 'ANY_VALUE' {
		return values[0]
	}

	if name in ['MAX', 'MIN'] {
		// The comparison rules are the same as the comparison predicate (GR 7.d.iv).
		want := if name == 'MAX' { CompareResult.is_greater } else { CompareResult.is_less }
		mut result := values[0]
		for value in values[1..] {
			if compare(conn, value, result)! == want {
				result = value
			}
		}

		return result
	}

	if name == 'PRODUCT' {
		return eval_product(values, typ)!
	}

	if name in ['BIT_AND', 'BIT_OR', 'BIT_XOR'] {
		return eval_bitwise(name, values, typ)
	}

	// SUM or AVG of intervals. If the sum does not fit in the result type, the
	// result is 2200P (interval value out of range). vsql truncates the average
	// to the least significant field.
	//
	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 3.a
	if typ.typ.is_interval() {
		// add_integer and locals, because -autofree does not free the old
		// value of a sum or the operands of an operator.
		mut total := big.zero_int
		for i in 0 .. values.len {
			// A local, because -autofree does not free a call result that is
			// an argument.
			x := big.integer_from_i64(values[i].int_value())
			add_integer(mut total, x)
		}
		count := big.integer_from_int(values.len)
		sum := if name == 'AVG' { total / count } else { total * big.one_int }
		q := typ.interval_qualifier()
		x := interval_from_big(sum, q) or {
			drop_error(err)
			return sqlstate_2200p()
		}
		q.check_leading(x) or {
			drop_error(err)
			return sqlstate_2200p()
		}

		return new_interval_value(typ, x)
	}

	// SUM or AVG. vsql adds approximate numerics as DOUBLE PRECISION values. It
	// adds exact numerics exactly, and then casts the sum to the result type.
	// The cast raises 22003 when the sum does not fit (GR 3.e and 7.d.v).
	if typ.typ in approximate_types {
		mut result := sum_f64(values)
		if name == 'AVG' {
			result /= values.len
		}

		return approximate_value(result, typ.typ)
	}

	// Integers are added as 64-bit integers, unless the sum overflows. This
	// does not make a NUMERIC for each value.
	if values.all(it.typ.typ in [.is_smallint, .is_integer, .is_bigint]) {
		mut total := i64(0)
		mut overflow := false
		for value in values {
			n := value.int_value()
			if (n > 0 && total > max_i64 - n) || (n < 0 && total < min_i64 - n) {
				overflow = true
				break
			}
			total += n
		}
		if !overflow {
			mut exact := new_numeric_from_string(total.str())
			if name == 'AVG' {
				exact = exact.divide(new_numeric_from_string(values.len.str()))!
			}

			value := new_numeric_value_from_numeric(exact)
			return cast(mut conn, value, typ)!
		}
	}

	mut sum := values[0].as_numeric()!
	for value in values[1..] {
		sum = sum.add(value.as_numeric()!)
	}
	if name == 'AVG' {
		count := new_numeric_from_string(values.len.str())
		sum = sum.divide(count)!
	}

	value := new_numeric_value_from_numeric(sum)
	return cast(mut conn, value, typ)!
}

// named_aggregate_functions are the general set functions that have an
// identifier as their name, not a reserved word. Thus, they are a
// routine_invocation.
const named_aggregate_functions = ['PRODUCT', 'MEDIAN', 'BIT_AND', 'BIT_OR', 'BIT_XOR', 'ARG_MIN',
	'ARG_MAX']

// named_aggregate_features are the vsql extensions that flag each of the
// named_aggregate_functions.
const named_aggregate_features = {
	'PRODUCT': [vsql_product]
	'MEDIAN':  [vsql_median]
	'BIT_AND': [vsql_bit_and]
	'BIT_OR':  [vsql_bit_or]
	'BIT_XOR': [vsql_bit_xor]
	'ARG_MIN': [vsql_arg_min]
	'ARG_MAX': [vsql_arg_max]
}

// arg_extreme_functions are ARG_MIN and ARG_MAX (V405-07 and V405-08), which
// have a value and a key of any type (see best_function).
const arg_extreme_functions = ['ARG_MIN', 'ARG_MAX']

// eval_arg_extreme returns ARG_MIN or ARG_MAX of the values and keys of one
// group (the rows where the key is not NULL). typ is the type of the value. The
// result is the value of the row with the lowest (or highest) key, also if
// that value is NULL. When many rows have that key, the result is from the
// first of these rows. Like for ANY_VALUE, the order in which vsql reads the
// rows decides which row is first.
fn eval_arg_extreme(conn &Connection, name string, values []Value, keys []Value, typ Type) !Value {
	if keys.len == 0 {
		return Value{
			typ:     set_function_type(name, typ)
			is_null: true
		}
	}

	// The keys are compared like MAX and MIN.
	want := if name == 'ARG_MAX' { CompareResult.is_greater } else { CompareResult.is_less }
	mut best := 0
	for i in 1 .. keys.len {
		if compare(conn, keys[i], keys[best])! == want {
			best = i
		}
	}

	return values[best]
}

// eval_bitwise returns BIT_AND, BIT_OR or BIT_XOR of the (non-null) integer
// values. typ is the type of the argument, and also the type of the result. A
// negative value is in two's complement. The bits of a value of a smaller type
// do not change when vsql widens it to an i64 (the sign is extended). Thus,
// the result of the i64s is always in the range of typ.
fn eval_bitwise(name string, values []Value, typ Type) Value {
	mut result := values[0].int_value()
	for value in values[1..] {
		x := value.int_value()
		result = match name {
			'BIT_AND' { result & x }
			'BIT_OR' { result | x }
			else { result ^ x }
		}
	}

	return match typ.typ {
		.is_smallint { new_smallint_value(i16(result)) }
		.is_integer { new_integer_value(int(result)) }
		else { new_bigint_value(result) }
	}
}

// eval_median returns the median of the (non-null) values of MEDIAN, which is
// the same as PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY CAST(x AS DOUBLE
// PRECISION)). vsql casts the values to DOUBLE PRECISION before it sorts them,
// so that it does not truncate the median of an even number of integers. For
// example, the median of 1 and 2 is 1.5.
fn eval_median(mut conn Connection, values []Value) !Value {
	mut xs := []f64{cap: values.len}
	for value in values {
		xs << value.as_f64()!
	}
	xs.sort()

	// A loop, and not map(), because -autofree does not free the array of a
	// map() that is an argument.
	mut doubles := []Value{cap: xs.len}
	for x in xs {
		doubles << new_double_precision_value(x)
	}
	half := new_numeric_value('0.5')
	result, _ := inverse_distribution_function(mut conn, 'MEDIAN', half, doubles, new_type('DOUBLE PRECISION',
		0, 0))!

	return result
}

// eval_product returns the product of the (non-null) values of PRODUCT. typ is
// the result type (see set_function_type). A product of integers is exact, and
// it is a 22003 error when it is out of the range of a BIGINT.
//
// The order of the values does not change this. A value of zero makes the
// product zero. If there is no zero, the magnitude can only increase. Thus,
// the product is out of range when the magnitude of a partial product is out
// of range.
fn eval_product(values []Value, typ Type) !Value {
	if typ.typ in approximate_types {
		mut product := 1.0
		for value in values {
			product *= value.as_f64()!
		}

		// A product of zero and a negative number is -0, but zero has no sign
		// here, like the product of integers.
		if product == 0 {
			product = 0
		}

		return approximate_value(product, typ.typ)!
	}

	if values.any(it.int_value() == 0) {
		return new_bigint_value(0)
	}

	mut negative := false
	mut magnitude := u64(1)
	for value in values {
		x := value.int_value()
		negative = negative != (x < 0)
		// The magnitude of the smallest BIGINT does not fit in a BIGINT.
		abs_x := if x < 0 { u64(-(x + 1)) + 1 } else { u64(x) }
		hi, lo := bits.mul_64(magnitude, abs_x)
		if hi != 0 || lo > u64(1) << 63 {
			return sqlstate_22003()
		}
		magnitude = lo
	}

	if negative {
		return new_bigint_value(-i64(magnitude - 1) - 1)
	}
	if magnitude > u64(max_i64) {
		return sqlstate_22003()
	}

	return new_bigint_value(i64(magnitude))
}

// binary_set_functions are the names of every <binary set function type>.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Format
const binary_set_functions = ['COVAR_POP', 'COVAR_SAMP', 'CORR', 'REGR_SLOPE', 'REGR_INTERCEPT',
	'REGR_COUNT', 'REGR_R2', 'REGR_AVGX', 'REGR_AVGY', 'REGR_SXX', 'REGR_SYY', 'REGR_SXY']

// Moments are the means, and the sums of squared deviations from the means, of
// the pairs of values of a set function. They give the same results as the
// sums that the standard uses (such as S2-S1*S1/N for the sum of squares of a
// variance). But they do not lose all of their precision when the values are
// large and near each other:
//
// - vsql first divides the values of each column by a power of two (sx and sy,
//   see power_of_two_scale). Thus, the squares cannot overflow or underflow.
//   vsql multiplies the results by the same powers at the end.
// - vsql calculates the sums with the corrected two-pass algorithm, which
//   subtracts the error of the mean.
// - A sum of squares is exactly zero when all of the values are the same. If
//   not, it is positive.
struct Moments {
mut:
	n      int
	sx     f64
	sy     f64
	mean_x f64 // of x / sx
	mean_y f64 // of y / sy
	sxx    f64 // sum of (x / sx - mean_x)^2
	syy    f64 // sum of (y / sy - mean_y)^2
	sxy    f64 // sum of (x / sx - mean_x) * (y / sy - mean_y)
}

fn new_moments(xs []f64, ys []f64) Moments {
	mut m := Moments{
		n: xs.len
	}
	mut same_x := true
	mut same_y := true
	for i, x in xs {
		m.sx = math.max(m.sx, math.abs(x))
		m.sy = math.max(m.sy, math.abs(ys[i]))
		same_x = same_x && x == xs[0]
		same_y = same_y && ys[i] == ys[0]
	}
	m.sx = power_of_two_scale(m.sx)
	m.sy = power_of_two_scale(m.sy)
	if m.n == 0 {
		return m
	}

	for i, x in xs {
		m.mean_x += x / m.sx
		m.mean_y += ys[i] / m.sy
	}
	m.mean_x /= m.n
	m.mean_y /= m.n

	mut dx_sum := 0.0
	mut dy_sum := 0.0
	for i, x in xs {
		dx := x / m.sx - m.mean_x
		dy := ys[i] / m.sy - m.mean_y
		dx_sum += dx
		dy_sum += dy
		m.sxx += dx * dx
		m.syy += dy * dy
		m.sxy += dx * dy
	}
	m.sxx = if same_x { 0.0 } else { m.sxx - dx_sum * dx_sum / m.n }
	m.syy = if same_y { 0.0 } else { m.syy - dy_sum * dy_sum / m.n }
	m.sxy -= dx_sum * dy_sum / m.n
	m.mean_x += dx_sum / m.n
	m.mean_y += dy_sum / m.n

	return m
}

// power_of_two_scale returns the largest power of two that is not more than the
// largest magnitude x, or 1 if x is zero. A division by it is exact, and the
// results are less than 2. A power of two that is more than x can be infinity
// for a value near the largest DOUBLE PRECISION.
fn power_of_two_scale(x f64) f64 {
	if x == 0 {
		return 1
	}
	_, exp := math.frexp(x)

	return math.ldexp(1, exp - 1)
}

// scaled_value multiplies x by the factors. x is a result that vsql calculated
// from the values divided by sx or sy, and the factors undo that division. If
// the result is out of the range of a DOUBLE PRECISION, it is the null value
// for REGR_SLOPE and REGR_INTERCEPT (or_null is true). If not, it is an
// exception.
//
// ISO/IEC 9075-2:2023, 6.30, <numeric value expression>, General Rules, 6
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 8.c.x.3, 8.c.xi.3, 8.c.xii.2 and 8.c.xiii.2
fn scaled_value(x f64, factors []f64, or_null bool) !Value {
	mut result := x
	for factor in factors {
		result *= factor
	}

	if math.is_inf(result, 0) || math.is_nan(result) || (result == 0 && x != 0) {
		if or_null {
			return null_double_precision()
		}

		return sqlstate_22003()
	}

	return new_double_precision_value(result)
}

fn null_double_precision() Value {
	return Value{
		typ:     new_type('DOUBLE PRECISION', 0, 0)
		is_null: true
	}
}

// eval_variance is the result of STDDEV_POP, STDDEV_SAMP, VAR_POP or VAR_SAMP
// for the (non-null) values of one group. STDDEV_POP and STDDEV_SAMP are the
// square roots of VAR_POP and VAR_SAMP.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 7.i and 7.j
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 7.d.ix
fn eval_variance(name string, values []Value) !Value {
	mut xs := []f64{}
	for i in 0 .. values.len {
		xs << values[i].as_f64()!
	}
	m := new_moments(xs, xs)

	if name.ends_with('_SAMP') && m.n == 1 {
		return null_double_precision()
	}

	variance := m.sxx / if name.ends_with('_POP') { m.n } else { m.n - 1 }
	if name.starts_with('STDDEV') {
		return scaled_value(math.sqrt(variance), [m.sx], false)!
	}

	return scaled_value(variance, [m.sx, m.sx], false)!
}

// binary_set_function_type returns the declared type of the result of a binary
// set function with arguments of the types. If an argument is a DECFLOAT, it is
// a DECFLOAT with the larger precision of the arguments (SR 9.c.ii.1). But
// REGR_COUNT counts rows, so it is always an INTEGER (SR 9.c.i).
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 9.c
fn binary_set_function_type(name string, types []Type) Type {
	if name != 'REGR_COUNT' && types.any(it.typ == .is_decfloat) {
		return Type{ typ: .is_decfloat, size: decfloat_precision(types) }
	}

	return set_function_type(name, types[0])
}

// eval_binary_set_function returns the result of a binary set function, such
// as REGR_SLOPE(Y, X), for the pairs of (non-null) values of one group. ys are
// the values of the <dependent variable expression>, and xs are the values of
// the <independent variable expression>. typ is the type of the result (see
// binary_set_function_type).
//
// CORR is the correlation coefficient, which has the same sign as the
// covariance. The standard defines it as the square root of REGR_R2, which
// cannot be negative. But that is not the correlation that the standard
// describes, and other databases do not return it.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 8.b and 8.c
fn eval_binary_set_function(mut conn Connection, name string, ys []Value, xs []Value, typ Type) !Value {
	if typ.typ == .is_decfloat {
		return eval_decfloat_binary_set_function(mut conn, name, ys, xs, typ)!
	}

	mut fxs := []f64{}
	mut fys := []f64{}
	// Indexes, because -autofree does not free the copy of each value of a
	// for-in loop.
	for i in 0 .. ys.len {
		fxs << xs[i].as_f64()!
		fys << ys[i].as_f64()!
	}
	m := new_moments(fxs, fys)

	if name == 'REGR_COUNT' {
		return new_integer_value(m.n)
	}

	if m.n == 0 || (name == 'COVAR_SAMP' && m.n == 1) {
		return null_double_precision()
	}

	// All of the x values (or y values) are the same, so no line fits.
	if m.sxx == 0 && name in ['CORR', 'REGR_R2', 'REGR_SLOPE', 'REGR_INTERCEPT'] {
		return null_double_precision()
	}
	if m.syy == 0 && name == 'CORR' {
		return null_double_precision()
	}

	slope := m.sxy / m.sxx

	// The product is a separate statement, so that a C compiler cannot fuse it
	// with the subtraction (into an fma). Clang does that on ARM64, and then
	// REGR_INTERCEPT is a very small number that is not zero, when it must be
	// zero.
	slope_x := slope * m.mean_x
	return match name {
		'REGR_SXX' { scaled_value(m.sxx, [m.sx, m.sx], false)! }
		'REGR_SYY' { scaled_value(m.syy, [m.sy, m.sy], false)! }
		'REGR_SXY' { scaled_value(m.sxy, [m.sx, m.sy], false)! }
		'REGR_AVGX' { scaled_value(m.mean_x, [m.sx], false)! }
		'REGR_AVGY' { scaled_value(m.mean_y, [m.sy], false)! }
		'COVAR_POP' { scaled_value(m.sxy / m.n, [m.sx, m.sy], false)! }
		'COVAR_SAMP' { scaled_value(m.sxy / (m.n - 1), [m.sx, m.sy], false)! }
		'CORR' { new_double_precision_value(m.sxy / (math.sqrt(m.sxx) * math.sqrt(m.syy))) }
		// REGR_R2 is 1 when all of the y values are the same, because the line
		// that fits is horizontal (GR 8.c.xi.2).
		'REGR_R2' {
			new_double_precision_value(if m.syy == 0 { 1.0 } else { slope * (m.sxy / m.syy) })
		}
		'REGR_SLOPE' { scaled_value(slope, [m.sy, 1 / m.sx], true)! }
		// REGR_INTERCEPT
		else { scaled_value(m.mean_y - slope_x, [m.sy], true)! }
	}
}

// eval_decfloat_binary_set_function is eval_binary_set_function when an
// argument is a DECFLOAT. Then the result is a DECFLOAT of the type typ (SR
// 9.c.ii.1). vsql casts the values to DECFLOAT, and the sums are exact. Thus,
// vsql rounds only the result, like eval_decfloat_set_function. This is why
// the function uses the formulas of the standard. They lose precision in a
// DOUBLE PRECISION (see Moments), but not when they are exact.
//
// CORR has the sign of the covariance (see eval_binary_set_function). A
// REGR_SLOPE or REGR_INTERCEPT that is out of the range of typ is the null
// value. Other results that are out of range are an exception. CORR and
// REGR_R2 are always in the range.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 9.c.ii.1
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 8.c
fn eval_decfloat_binary_set_function(mut conn Connection, name string, ys []Value, xs []Value, typ Type) !Value {
	null := Value{
		typ:     typ
		is_null: true
	}
	if ys.len == 0 || (name == 'COVAR_SAMP' && ys.len == 1) {
		return null
	}

	cy, ey := decfloat_coefficients(mut conn, ys)!
	cx, ex := decfloat_coefficients(mut conn, xs)!
	mut sx := big.zero_int
	mut sy := big.zero_int
	mut sxx := big.zero_int
	mut syy := big.zero_int
	mut sxy := big.zero_int
	// Indexes, and helpers instead of +=, because -autofree frees neither the
	// copy of each element nor the old value of a sum.
	for i in 0 .. cx.len {
		add_integer(mut sx, cx[i])
		add_integer(mut sy, cy[i])
		add_product(mut sxx, cx[i], cx[i])
		add_product(mut syy, cy[i], cy[i])
		add_product(mut sxy, cx[i], cy[i])
	}

	// N times REGR_SXX, REGR_SYY and REGR_SXY, which are exact integers.
	n := big.integer_from_int(ys.len)
	dxx := cross_difference(n, sxx, sx, sx)
	dyy := cross_difference(n, syy, sy, sy)
	dxy := cross_difference(n, sxy, sx, sy)

	// All of the x values (or y values) are the same, so no line fits.
	if dxx.signum == 0 && name in ['CORR', 'REGR_R2', 'REGR_SLOPE', 'REGR_INTERCEPT'] {
		return null
	}
	if dyy.signum == 0 && name == 'CORR' {
		return null
	}

	p := typ.size
	// Each DecFloat has a copy of a sum (and of n), because -autofree does
	// not free a value that only some branches move.
	result := match name {
		'REGR_SXX' {
			DecFloat{dxx + big.zero_int, 2 * ex}.divide(DecFloat{n + big.zero_int, 0}, p)!
		}
		'REGR_SYY' {
			DecFloat{dyy + big.zero_int, 2 * ey}.divide(DecFloat{n + big.zero_int, 0}, p)!
		}
		'REGR_SXY' {
			DecFloat{dxy + big.zero_int, ex + ey}.divide(DecFloat{n + big.zero_int, 0}, p)!
		}
		// Copies of the sums, because -autofree does not free a sum that only
		// some branches move.
		'REGR_AVGX' {
			DecFloat{sx + big.zero_int, ex}.divide(DecFloat{n + big.zero_int, 0}, p)!
		}
		'REGR_AVGY' {
			DecFloat{sy + big.zero_int, ey}.divide(DecFloat{n + big.zero_int, 0}, p)!
		}
		'COVAR_POP' {
			DecFloat{dxy + big.zero_int, ex + ey}.divide(DecFloat{n * n, 0}, p)!
		}
		'COVAR_SAMP' {
			DecFloat{dxy + big.zero_int, ex + ey}.divide(DecFloat{n * (n - big.one_int), 0}, p)!
		}
		// The square root of REGR_R2, with a few more digits, and the sign of
		// the covariance.
		'CORR' {
			r := DecFloat{dxy * dxy, 0}.divide(DecFloat{dxx * dyy, 0}, p + 5)!.sqrt(p)!
			if dxy.signum < 0 { r.neg() } else { r }
		}
		// REGR_R2 is 1 when every y is the same (GR 8.c.xi.2).
		'REGR_R2' {
			if dyy.signum == 0 {
				DecFloat{big.one_int, 0}
			} else {
				DecFloat{dxy * dxy, 0}.divide(DecFloat{dxx * dyy, 0}, p)!
			}
		}
		'REGR_SLOPE' {
			DecFloat{dxy + big.zero_int, ex + ey}.divide(DecFloat{dxx + big.zero_int, 2 * ex}, p) or {
				drop_error(err)
				return null
			}
		}
		// REGR_INTERCEPT is AVG(y) - REGR_SLOPE * AVG(x), which is
		// (Sy * Sxx - Sx * Sxy) / (N * Sxx - Sx * Sx).
		else {
			DecFloat{sy * sxx - sx * sxy, ey + 2 * ex}.divide(DecFloat{dxx + big.zero_int, 2 * ex}, p) or {
				drop_error(err)
				return null
			}
		}
	}

	return new_decfloat_value(typ, result)
}

// decfloat_coefficients is the values cast to DECFLOAT, as coefficients that
// all have the same exponent (the smallest one), which is also returned.
fn decfloat_coefficients(mut conn Connection, values []Value) !([]big.Integer, int) {
	decfloat := Type{ typ: .is_decfloat, size: max_decfloat_precision }
	mut ds := []DecFloat{}
	for value in values {
		// A local, because -autofree does not free a call result that is a
		// receiver.
		typed := cast(mut conn, value, decfloat)!
		ds << typed.decfloat_value()
	}

	mut e := ds[0].exponent
	for d in ds {
		e = int_min(e, d.exponent)
	}

	// A loop with a local, because -autofree does not free the result of
	// pow10 in map().
	mut coefficients := []big.Integer{cap: ds.len}
	for d in ds {
		scale := pow10(d.exponent - e)
		coefficients << d.coefficient * scale
	}
	return coefficients, e
}

// ListaggSetFunction is a <listagg set function>, such as
// "LISTAGG(x, ', ') WITHIN GROUP (ORDER BY x)". value is a reference because
// a CharacterValueExpression can contain an AggregateFunction.
struct ListaggSetFunction {
	distinct  bool
	value     &CharacterValueExpression
	separator Value
	overflow  ListaggOverflow
	order     []SortSpecification
	filter    ?&BooleanValueExpression
}

// ListaggOverflow is the <listagg overflow clause>. Without one, it is ON
// OVERFLOW ERROR (truncate is false). Without a filler, the filler is
// '...'.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 11.f and 11.g
struct ListaggOverflow {
	truncate   bool
	filler     Value = new_varchar_value('...')
	with_count bool
}

fn new_listagg_set_function(distinct bool, value &CharacterValueExpression, separator Value, overflow ListaggOverflow, order []SortSpecification) ListaggSetFunction {
	return ListaggSetFunction{
		distinct:  distinct
		value:     value
		separator: separator
		overflow:  overflow
		order:     order
	}
}

fn (e ListaggSetFunction) pstr(params map[string]Value) string {
	quantifier := if e.distinct { 'DISTINCT ' } else { '' }
	mut overflow := ''
	if e.overflow.truncate {
		count := if e.overflow.with_count { 'WITH' } else { 'WITHOUT' }
		overflow = ' ON OVERFLOW TRUNCATE ${e.overflow.filler.pstr(params)} ${count} COUNT'
	}
	order := e.order.map(it.pstr(params)).join(', ')

	return 'LISTAGG(${quantifier}${e.value.pstr(params)}, ${e.separator.pstr(params)}${overflow}) WITHIN GROUP (ORDER BY ${order})${filter_pstr(e.filter, params)}'
}

// listagg_type returns the declared type of the result of LISTAGG. The
// standard lets each implementation decide if it is a CHARACTER VARYING or a
// CHARACTER LARGE OBJECT. In vsql, it is a CHARACTER VARYING with the maximum
// length (MLRT).
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 11.d
fn listagg_type() Type {
	return new_type('CHARACTER VARYING', max_character_length, 0)
}

fn (e ListaggSetFunction) compile(mut c Compiler) !BoundExpr {
	// Like the argument of a general set function, the argument and the sort
	// keys can use all of the columns of a grouped query. The columns that they
	// use decide the query that the function is an aggregate of (see
	// aggregation_scope). They cannot contain a subquery (see Subquery.plan).
	// vsql has no window functions.
	//
	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 11.a
	in_aggregate := c.in_aggregate
	aggregated_start := c.begin_aggregated_columns()
	c.in_aggregate = true
	defer {
		c.in_aggregate = in_aggregate
		c.end_aggregated_columns(aggregated_start)
	}

	name := e.pstr(c.params)
	value := e.value.compile(mut c)!
	mut contains_agg := value.contains_agg
	mut keys := []BoundExpr{cap: e.order.len}
	for spec in e.order {
		key := spec.expr.compile(mut c)!
		keys << key
		if key.contains_agg {
			contains_agg = true
		}
	}
	if contains_agg {
		return sqlstate_42601('nested set function: ${name}')
	}

	if !value.typ.typ.is_string() {
		return sqlstate_42883('function does not exist: LISTAGG(${value.typ})')
	}

	// ISO/IEC 9075-2:2023, 9.12, Grouping operations, Syntax Rules, 1.c
	// ISO/IEC 9075-2:2023, 9.14, Ordering operations, Syntax Rules, 1.e
	if e.distinct {
		check_grouping_operand(mut c.conn, value.typ, 'DISTINCT argument of LISTAGG')!
	}
	for i, spec in e.order {
		check_ordering_operand(mut c.conn, keys[i].typ, '${spec.expr.pstr(c.params)} in WITHIN GROUP')!
	}

	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 11.e and 11.g
	check_listagg_literal(e.separator)!
	check_listagg_literal(e.overflow.filler)!

	filter := compile_filter(mut c, e.filter, name)!

	// The key has each option that changes the result.
	quantifier := if e.distinct { ' DISTINCT' } else { '' }
	mut options := ' SEPARATOR ${e.separator.pstr(c.params)}'
	if e.overflow.truncate {
		options += ' TRUNCATE ${e.overflow.filler.pstr(c.params)} WITH COUNT ${e.overflow.with_count}'
	}
	// Locals, because -autofree does not free them as arguments.
	key_name := 'LISTAGG${quantifier}${options}'
	key_args := [value]
	key := sorted_aggregate_key(key_name, key_args, e.order, keys, filter, name)

	return aggregate_result(mut c, AggregateFunction(e), listagg_type(), in_aggregate, key)!
}

// check_listagg_literal checks that the separator or the filler of a LISTAGG
// is not longer than the maximum length of the result.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 11.e and 11.g
fn check_listagg_literal(literal Value) ! {
	if literal.string_value().runes().len > max_character_length {
		return sqlstate_42601('LISTAGG literal is longer than the maximum length of ${max_character_length}')
	}
}

// eval returns the result of the LISTAGG for the rows of a group (after its
// filter), and whether it removed a null value (for the warning 01003).
//
// eval first sorts the rows by the <within group specification>, and then each
// value is in the order of its row:
//
// - With DISTINCT, eval keeps the first of the duplicate values (in that
//   order). Thus, the position of each value is its first position.
// - Rows that are equal for all of the sort keys stay in the order in which
//   vsql read them (see OrderOperation.execute).
// - A large object cannot be an operand of the grouping operation for DISTINCT
//   (see compile).
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 11.b
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 11
//
// null_eliminated is set when a value is NULL. It is not a second result,
// because -autofree copies a value of a multi-return and does not free the
// original.
fn (e ListaggSetFunction) eval(mut c Compiler, rows []Row, null_eliminated &bool) !Value {
	mut order := new_aggregate_order_operation(e.order, mut c)
	// -autofree does not free a reference, so the defer frees it.
	defer {
		$if autofree {
			free_order_operation(order)
		}
	}
	sorted := order.execute(rows)!

	compiled := e.value.compile(mut c)!
	// The capacity, so that the array never grows (-autofree does not free the
	// buffer that it outgrows).
	mut values := []Value{cap: sorted.len}
	for row in sorted {
		value := compiled.eval(mut c.conn, row, c.params)!
		if value.is_null {
			unsafe {
				*null_eliminated = true
			}
		}
		values << value
	}

	values = if e.distinct {
		distinct_values(mut c.conn, values, compiled.typ)!
	} else {
		non_null_values(values)
	}

	if values.len == 0 {
		return Value{
			typ:     listagg_type()
			is_null: true
		}
	}

	// Locals and a loop, because -autofree does not free a call result that
	// is an argument, or the result of map
	// (https://github.com/vlang/v/issues/33831).
	mut strings := []string{cap: values.len}
	for i in 0 .. values.len {
		strings << values[i].string_value()
	}
	separator := e.separator.string_value()
	result := listagg_result(strings, separator, e.overflow, max_character_length)!
	// Set in place, because -autofree frees value, which a struct update of
	// it would share.
	mut value := new_varchar_value(result)
	value.set_type(listagg_type())
	return value
}

// new_aggregate_order_operation is the sort of the rows of an aggregate
// function with an ORDER BY, such as LISTAGG. Its columns and result columns
// are empty, and they are made here. -autofree does not free a literal that is
// an argument which the function keeps.
fn new_aggregate_order_operation(order []SortSpecification, mut c Compiler) &OrderOperation {
	return &OrderOperation{
		order:          order
		params:         c.params
		conn:           c.conn
		columns:        []Column{}
		tables:         c.tables
		result_columns: map[string][]ValueExpression{}
	}
}

// listagg_result joins the values with the separator. If the result is longer
// than mlrt characters, it is an error. Or, with ON OVERFLOW TRUNCATE, the
// result is the largest number of values that fit with the filler after them
// (and, WITH COUNT, the number of values that it removed).
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 3.d, 11.f and 11.g
fn listagg_result(values []string, separator string, overflow ListaggOverflow, mlrt int) !string {
	result := values.join(separator)
	// The number of characters cannot be more than the number of bytes.
	if result.len <= mlrt || result.runes().len <= mlrt {
		return result
	}

	if !overflow.truncate {
		return sqlstate_22001(new_type('CHARACTER VARYING', mlrt, 0))
	}

	// LTFP1 is the separator and the filler.
	ltfp1 := separator + overflow.filler.string_value()
	ltfp1_len := ltfp1.runes().len
	n := values.len

	// The greatest i (1 <= i < N) where the first i values (LIRPi) fit, or 0 if
	// there is no such i. With a count, the space for the count depends on i.
	separator_len := separator.runes().len
	mut i := 0
	mut prefix_len := 0
	for j in 1 .. n {
		prefix_len += values[j - 1].runes().len
		if j > 1 {
			prefix_len += separator_len
		}
		if prefix_len > mlrt {
			break
		}

		limit := if overflow.with_count {
			mlrt - ltfp1_len - (n - j).str().len - 2
		} else {
			mlrt - ltfp1_len
		}
		if prefix_len <= limit {
			i = j
		}
	}

	if overflow.with_count {
		if i == 0 {
			lir2 := '${ltfp1}(${n})'
			return if lir2.runes().len > mlrt { '...(${n})' } else { lir2 }
		}

		return '${values[..i].join(separator)}${ltfp1}(${n - i})'
	}

	if i == 0 {
		return if ltfp1_len > mlrt { '...' } else { ltfp1 }
	}

	return values[..i].join(separator) + ltfp1
}

// OrderedSetFunction is a <hypothetical set function>, such as
// "RANK(5) WITHIN GROUP (ORDER BY x)", an <inverse distribution function>,
// such as "PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY x)", or the vsql
// extension "MODE() WITHIN GROUP (ORDER BY x)" (V405-01). name is the <rank
// function type>, the <inverse distribution function type> or MODE.
//
// The args are non-aggregated arguments. vsql evaluates them one time for each
// group, like an expression of the select list. Thus, a column must be a
// grouping column (or an outer reference). Only the sort keys (and the filter)
// are aggregated.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 14
struct OrderedSetFunction {
	name   string
	args   []ValueExpression
	order  []SortSpecification
	filter ?&BooleanValueExpression
}

// new_named_ordered_set_function returns an ordered set function that has an
// identifier as its name, such as MODE, not a reserved word. The parser accepts
// all names, but the compiler accepts only MODE (or the name of another
// ordered set function).
fn (mut p Parser) new_named_ordered_set_function(e RoutineInvocation, order []SortSpecification) OrderedSetFunction {
	p.flag_if(e.function_name == 'MODE', vsql_mode)

	return OrderedSetFunction{
		name:  e.function_name
		args:  e.args
		order: order
	}
}

fn (e OrderedSetFunction) pstr(params map[string]Value) string {
	args := e.args.map(it.pstr(params)).join(', ')
	order := e.order.map(it.pstr(params)).join(', ')

	return '${e.name}(${args}) WITHIN GROUP (ORDER BY ${order})${filter_pstr(e.filter, params)}'
}

fn (e OrderedSetFunction) is_hypothetical() bool {
	return e.name in ['RANK', 'DENSE_RANK', 'PERCENT_RANK', 'CUME_DIST']
}

// ordered_set_function_type returns the declared type of the result:
//
// - RANK and DENSE_RANK are an INTEGER, like COUNT.
// - PERCENT_RANK and CUME_DIST are a DOUBLE PRECISION. The standard lets each
//   implementation decide between an approximate numeric and a DECFLOAT.
// - PERCENTILE_CONT and PERCENTILE_DISC are a DOUBLE PRECISION, also for a
//   DECFLOAT sort key (the standard gives a DECFLOAT for it, SR 12.e.ii). vsql
//   does not support an interval sort key (SR 12.e.iii).
// - compile gives MODE the type of its sort key.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 10.d and 12.e
fn ordered_set_function_type(name string) Type {
	if name in ['RANK', 'DENSE_RANK'] {
		return new_type('INTEGER', 0, 0)
	}

	return new_type('DOUBLE PRECISION', 0, 0)
}

// ordered_set_not_found is the error 42883 of an ordered set function that
// does not exist for its types. It is a function, so that vsql makes the error
// only when it returns it, because -autofree does not free an error
// (https://github.com/vlang/v/issues/33843).
fn ordered_set_not_found(name string, arg_types []Type, key_types []Type) IError {
	args := types_str(arg_types, ', ')
	keys := types_str(key_types, ', ')
	return sqlstate_42883('function does not exist: ${name}(${args}) WITHIN GROUP (ORDER BY ${keys})')
}

fn (e OrderedSetFunction) compile(mut c Compiler) !BoundExpr {
	name := e.pstr(c.params)

	// compile compiles the non-aggregated arguments before the sort keys, so
	// that their columns do not decide the query that the function is an
	// aggregate of.
	mut args := []BoundExpr{cap: e.args.len}
	mut arg_types := []Type{}
	mut contains_agg := false
	for arg in e.args {
		compiled := arg.compile(mut c)!
		args << compiled
		arg_types << compiled.typ
		if compiled.contains_agg {
			contains_agg = true
		}
	}

	// Like the argument of a general set function, the sort keys can use any
	// column of a grouped query. Nothing in the function can contain a subquery
	// (see Subquery.plan) or an aggregate function, and there are no window
	// functions.
	//
	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 10.a and 12.b
	in_aggregate := c.in_aggregate
	aggregated_start := c.begin_aggregated_columns()
	c.in_aggregate = true
	defer {
		c.in_aggregate = in_aggregate
		c.end_aggregated_columns(aggregated_start)
	}

	mut keys := []BoundExpr{cap: e.order.len}
	mut key_types := []Type{}
	for spec in e.order {
		compiled := spec.expr.compile(mut c)!
		keys << compiled
		key_types << compiled.typ
		if compiled.contains_agg {
			contains_agg = true
		}
	}
	if contains_agg {
		return sqlstate_42601('nested set function: ${name}')
	}

	mut typ := ordered_set_function_type(e.name)
	if e.is_hypothetical() {
		// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 10.b and 10.c
		if arg_types.len != key_types.len {
			return sqlstate_42601('${e.name} has ${arg_types.len} ${pluralize(arg_types.len, 'argument')} but ${key_types.len} ${pluralize(key_types.len, 'sort key')}')
		}
		for i, arg_type in arg_types {
			if !comparable_types(arg_type.typ, key_types[i].typ) {
				return ordered_set_not_found(e.name, arg_types, key_types)
			}
		}
	} else if e.name in ['PERCENTILE_CONT', 'PERCENTILE_DISC', 'MODE'] {
		// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 12.a, 12.c and 12.d
		if key_types.len != 1 {
			return sqlstate_42601('${e.name} must have one sort key')
		}

		// MODE has no arguments, and its sort key can have any type, which is the
		// type of the result, like MAX.
		if e.name == 'MODE' {
			if arg_types.len != 0 {
				return ordered_set_not_found(e.name, arg_types, key_types)
			}
			typ = Type{ typ: key_types[0].typ, size: key_types[0].size, scale: key_types[0].scale, octets: key_types[0].octets }
		} else if arg_types.len != 1 || !arg_types[0].typ.is_number()
			|| !key_types[0].typ.is_number() {
			return ordered_set_not_found(e.name, arg_types, key_types)
		}
	} else {
		return ordered_set_not_found(e.name, arg_types, key_types)
	}

	filter := compile_filter(mut c, e.filter, name)!
	c.flag_ordered_set_function(e)
	key := sorted_aggregate_key(e.name, args, e.order, keys, filter, name)

	return aggregate_result(mut c, AggregateFunction(e), typ, in_aggregate, key)!
}

// eval returns the result for the rows of a group (after its filter), and
// whether it removed a null value (for the warning 01003). eval evaluates the
// arguments on group_row, which has the grouping columns of the group.
fn (e OrderedSetFunction) eval(mut c Compiler, group_row Row, rows []Row) !(Value, bool) {
	mut args := []Value{}
	for arg in e.args {
		compiled_expr := arg.compile(mut c)!
		args << compiled_expr.eval(mut c.conn, group_row, c.params)!
	}

	// The rows are sorted first, so their sort keys are in order. Rows that are
	// equal for every sort key are peers.
	mut order := new_aggregate_order_operation(e.order, mut c)
	// -autofree does not free a reference, so the defer frees it.
	defer {
		$if autofree {
			free_order_operation(order)
		}
	}
	sorted := order.execute(rows)!
	// Enough capacity, because -autofree does not free the old buffer of an
	// array that grows.
	mut compiled := []BoundExpr{cap: e.order.len}
	for spec in e.order {
		compiled << spec.expr.compile(mut c)!
	}
	mut keys := [][]Value{cap: sorted.len}
	for row in sorted {
		mut key := []Value{cap: compiled.len}
		for k in compiled {
			key << k.eval(mut c.conn, row, c.params)!
		}
		keys << key
	}

	if e.is_hypothetical() {
		return hypothetical_set_function(c.conn, e.name, args, keys, e.order)!, false
	}

	// A loop, because -autofree does not free the result of a map().
	mut first_keys := []Value{cap: keys.len}
	for i in 0 .. keys.len {
		first_keys << keys[i][0]
	}
	if e.name == 'MODE' {
		return mode_function(c.conn, first_keys, compiled[0].typ)!
	}

	return inverse_distribution_function(mut c.conn, e.name, args[0], first_keys,
		compiled[0].typ)!
}

// mode_function returns the most frequent of the sorted values of the sort key
// (with the type typ), after it removes null values. When many values are the
// most frequent, the result is the first of them in the order of the sort key.
// This is the smallest with ASC, and the largest with DESC. Values are the
// same when they are equal with =, and the result is the first of them.
fn mode_function(conn &Connection, all_values []Value, typ Type) !(Value, bool) {
	values := non_null_values(all_values)
	null_eliminated := values.len < all_values.len
	if values.len == 0 {
		return Value{
			typ:     Type{ typ: typ.typ, size: typ.size, scale: typ.scale, octets: typ.octets, collation: typ.collation }
			is_null: true
		}, null_eliminated
	}

	// Equal values are next to each other, so each run of them is counted.
	mut result := values[0]
	mut result_count := 0
	mut start := 0
	for i in 1 .. values.len + 1 {
		if i < values.len && compare(conn, values[i], values[start])! == .is_equal {
			continue
		}
		if i - start > result_count {
			result = values[start]
			result_count = i - start
		}
		start = i
	}

	return result, null_eliminated
}

// hypothetical_set_function returns the rank of a hypothetical row with the
// values of args (for each sort key), if vsql adds it to the rows of the
// group. keys are the sorted sort keys of the rows. The function does not
// remove rows for null values:
//
// - RANK is one more than the number of rows before the hypothetical row.
// - DENSE_RANK is one more than the number of distinct rows (that are not
//   peers) before it.
// - PERCENT_RANK is (RANK - 1) / N, where N is the number of rows of the
//   group, or 0 when the hypothetical row is the only row.
// - CUME_DIST is the number of rows before it or that are its peers (also
//   itself), divided by N + 1.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 9
fn hypothetical_set_function(conn &Connection, name string, args []Value, keys [][]Value, order []SortSpecification) !Value {
	mut before := 0
	mut distinct_before := 0
	mut peers := 0
	for i, key in keys {
		cmp := sort_keys_cmp(conn, key, args, order)!
		if cmp < 0 {
			before++
			if i == 0 || sort_keys_cmp(conn, keys[i - 1], key, order)! != 0 {
				distinct_before++
			}
		} else if cmp == 0 {
			peers++
		} else {
			break
		}
	}

	n := keys.len
	return match name {
		'RANK' {
			new_integer_value(before + 1)
		}
		'DENSE_RANK' {
			new_integer_value(distinct_before + 1)
		}
		'PERCENT_RANK' {
			new_double_precision_value(if n == 0 { 0.0 } else { f64(before) / n })
		}
		else {
			// CUME_DIST
			new_double_precision_value(f64(before + peers + 1) / (n + 1))
		}
	}
}

// inverse_distribution_function is the value at the fraction p of the sorted
// values of the sort key (with the type typ), after it removes null values.
// p must be from 0 to 1.
//
// - PERCENTILE_DISC is the first value where the values that are the same or
//   before it are at least that fraction of the values (its cumulative
//   distribution).
// - PERCENTILE_CONT is the value that is p * (N - 1) positions after the
//   first value. When the position is not a whole number, the function
//   interpolates between the values before and after it. The function casts
//   the interpolation to the type of the sort key before it returns it as a
//   DOUBLE PRECISION. Thus, a percentile of integers is an integer. The
//   function calculates the position exactly.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 10
fn inverse_distribution_function(mut conn Connection, name string, p Value, all_values []Value, typ Type) !(Value, bool) {
	result_type := new_type('DOUBLE PRECISION', 0, 0)
	null := Value{
		typ:     result_type
		is_null: true
	}
	if p.is_null {
		return null, false
	}

	fraction := p.as_numeric()!
	one := new_numeric_from_string('1')
	if fraction.is_negative() || fraction.greater_than(one) {
		return sqlstate_22003()
	}

	values := non_null_values(all_values)
	null_eliminated := values.len < all_values.len
	if values.len == 0 {
		return null, null_eliminated
	}

	n := values.len
	if name == 'PERCENTILE_DISC' {
		// The cumulative distribution of a value is the number of values up to
		// its last peer, divided by N. It is at least the fraction when that
		// number is at least fraction * N.
		at_least := fraction.multiply(new_numeric_from_string(n.str()))
		for i, value in values {
			if i + 1 < n && compare(conn, value, values[i + 1])! == .is_equal {
				continue
			}
			if !new_numeric_from_string((i + 1).str()).less_than(at_least) {
				return cast(mut conn, value, result_type)!, null_eliminated
			}
		}
	}

	// PERCENTILE_CONT. The position is not negative, so its truncation is the
	// same as its floor.
	position := fraction.multiply(new_numeric_from_string((n - 1).str()))
	row0 := position.trunc()
	factor := position.subtract(row0).f64()
	y0 := values[row0.i64()]
	if factor == 0 {
		return cast(mut conn, y0, result_type)!, null_eliminated
	}

	// The difference of two values can be too large for a DOUBLE PRECISION,
	// also when the result is not too large. Then the function multiplies each
	// value by its weight.
	y1 := values[row0.i64() + 1]
	f0 := y0.as_f64()!
	f1 := y1.as_f64()!
	diff := f1 - f0
	interpolated := if math.is_inf(diff, 0) {
		(1 - factor) * f0 + factor * f1
	} else {
		f0 + factor * diff
	}
	exact := cast(mut conn, new_double_precision_value(interpolated), typ)!

	return cast(mut conn, exact, result_type)!, null_eliminated
}

// eval_decfloat_set_function returns SUM, AVG, STDDEV_POP, STDDEV_SAMP,
// VAR_POP or VAR_SAMP of the (non-null) DECFLOAT values of one group. The sums
// are exact, and the function rounds only the result to the precision of typ.
// Thus, the order of the values is not important. A standard deviation is the
// square root of the variance with some more digits.
//
// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 7.d.v, 7.d.vi and 7.d.ix
fn eval_decfloat_set_function(name string, values []Value, typ Type) !Value {
	p := typ.size
	// A local for each value, because -autofree does not free a call result
	// that only gives a field.
	mut e := max_int
	for i in 0 .. values.len {
		d := values[i].decfloat_value()
		e = int_min(e, d.exponent)
	}

	// Each value is a coefficient with the exponent e.
	mut s1 := big.zero_int
	mut s2 := big.zero_int
	for i in 0 .. values.len {
		d := values[i].decfloat_value()
		scale := pow10(d.exponent - e)
		c := d.coefficient * scale
		add_integer(mut s1, c)
		add_product(mut s2, c, c)
	}

	n := big.integer_from_int(values.len)
	// Each DecFloat has a copy of a value, because -autofree does not free a
	// value that only some branches move.
	result := match name {
		'SUM' {
			round_decfloat(s1, e, false, p)!
		}
		'AVG' {
			DecFloat{s1 + big.zero_int, e}.divide(DecFloat{n + big.zero_int, 0}, p)!
		}
		else {
			if name.ends_with('_SAMP') && values.len == 1 {
				return Value{
					typ:     typ
					is_null: true
				}
			}

			// The variance is (n * s2 - s1^2) / (n * n) for the population, or
			// divided by n * (n - 1) for a sample. Its exponent is 2e.
			m := if name.ends_with('_POP') { n * big.one_int } else { n - big.one_int }
			d := n * m
			variance := cross_difference(n, s2, s1, s1)
			if name.starts_with('VAR') {
				DecFloat{variance + big.zero_int, 2 * e}.divide(DecFloat{d + big.zero_int, 0}, p)!
			} else {
				squared := DecFloat{variance + big.zero_int, 2 * e}.divide(DecFloat{d + big.zero_int, 0}, p + 5)!
				squared.sqrt(p)!
			}
		}
	}

	return new_decfloat_value(typ, result)
}

// register_all_general_set_functions registers the general set functions for
// each SQLType (see register_aggregate_funcs). The $for is in its own function,
// because -autofree frees the wrong locals in the scopes of a function after a
// $for (https://github.com/vlang/v/issues/34803). Each $for body is a function
// call, because V does not free the locals of a $for body under -autofree.
fn register_all_general_set_functions(mut conn Connection) ! {
	$for typ in SQLType.values {
		if typ.value !in [SQLType.is_character, .is_binary] {
			register_general_set_functions(mut conn, typ.value)!
		}
	}
}

// register_aggregate_funcs registers the aggregate functions, and also the
// vsql extensions PRODUCT, MEDIAN, BIT_AND, BIT_OR, BIT_XOR, ARG_MIN and
// ARG_MAX (V405).
fn register_aggregate_funcs(mut conn Connection) ! {
	double_precision := Type{ typ: SQLType.is_double_precision }

	// The general set functions, for each SQLType, so that vsql supports a new
	// type automatically. CHARACTER uses the CHARACTER VARYING functions, and
	// BINARY uses the BINARY VARYING functions (see find_function):
	//
	// - ANY_VALUE and COUNT accept a value of all types. COUNT counts only the
	//   values that are not NULL (GR 7.d.i).
	// - MAX and MIN are for all types except a large object, because it cannot
	//   be an operand of an ordering operation (SR 7.d). Compile rejects it
	//   before it finds the function (see check_ordering_operand).
	// - SUM and AVG accept a number or an interval (SR 7.g.i).
	// - STDDEV_POP, STDDEV_SAMP, VAR_POP and VAR_SAMP accept a number (SR 7.h).
	// - EVERY, ANY and SOME accept a BOOLEAN (SR 7.e).
	// - PRODUCT and MEDIAN are vsql extensions (V405-02 and V405-03) that
	//   accept a number, like SUM.
	// - BIT_AND, BIT_OR and BIT_XOR are vsql extensions (V405-04 to V405-06)
	//   that accept only an integer.
	//
	// The argument decides the result type (see set_function_type), and
	// eval_set_function calculates the result.
	//
	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Syntax Rules, 7.d, 7.e, 7.g.i and 7.h
	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, General Rules, 7.d.i
	register_all_general_set_functions(mut conn)!

	// The binary set functions accept two numbers of all types. vsql uses them
	// as DOUBLE PRECISION values, or as DECFLOAT values if one of them is a
	// DECFLOAT (see binary_set_function_type and eval_binary_set_function).
	// Thus, they are the only aggregate functions with arguments that vsql
	// casts implicitly (see find_function).
	//
	// ISO/IEC 9075-2:2023, 10.9, <aggregate function>, Format
	for name in binary_set_functions {
		// A local, because -autofree does not free a struct literal that is an
		// argument of a ! call.
		func := Func{
			name:        name
			arg_types:   [double_precision, double_precision]
			is_agg:      true
			return_type: set_function_type(name, double_precision)
		}
		conn.register_func(func)!
	}

	// ARG_MIN and ARG_MAX accept a value and a key of all types. Thus, vsql
	// registers each of them one time with two arguments, and uses the
	// arguments only for the number of arguments (see best_function). The
	// result has the type of the value (see set_function_type).
	for name in arg_extreme_functions {
		conn.register_func(Func{
			name:        name
			arg_types:   [double_precision, double_precision]
			is_agg:      true
			return_type: double_precision
			features:    named_aggregate_features[name]
		})!
	}
}

// register_general_set_functions registers the general set functions for an
// argument of type typ (see register_aggregate_funcs).
fn register_general_set_functions(mut conn Connection, typ SQLType) ! {
	arg := Type{
		typ: typ
	}
	mut names := ['ANY_VALUE', 'COUNT']
	if typ !in [SQLType.is_clob, .is_blob] {
		names << ['MAX', 'MIN']
	}
	if typ.is_number() {
		names << ['AVG', 'SUM', 'STDDEV_POP', 'STDDEV_SAMP', 'VAR_POP', 'VAR_SAMP', 'PRODUCT',
			'MEDIAN']
	}
	if typ in [SQLType.is_smallint, .is_integer, .is_bigint] {
		names << ['BIT_AND', 'BIT_OR', 'BIT_XOR']
	}
	if typ == SQLType.is_boolean {
		names << ['EVERY', 'ANY', 'SOME']
	}
	if typ.is_interval() {
		names << ['AVG', 'SUM']
	}
	for name in names {
		// A local, because -autofree does not free a struct literal argument
		// with a loop variable field (https://github.com/vlang/v/issues/34979).
		func := Func{
			name:        name
			arg_types:   [arg]
			is_agg:      true
			return_type: set_function_type(name, arg)
			features:    named_aggregate_features[name] or { []string{} }
		}
		conn.register_func(func)!
	}
}

// aggregate_function is an <aggregate function> that starts with a reserved
// word (see routine_aggregate_function for the others), which is the only <set
// function specification>.
//
// ISO/IEC 9075-2:2023, 6.9, <set function specification>
fn (mut p Parser) aggregate_function() !AggregateFunction {
	token := p.peek()
	name := p.keyword()
	if token == token_count && p.peek_at(1) == token_operator_left_paren_asterisk {
		p.pos += 2
		p.expect(token_operator_right_paren)!
		p.sort_key_parts << .set_function
		if p.peek() == token_filter {
			filter := p.filter_clause()!
			return AggregateFunction(AggregateFunctionCount{
				filter: p.box(filter)
			})
		}
		return AggregateFunction(AggregateFunctionCount{})
	}
	p.pos++
	p.expect(token_operator_left_paren)!

	mut e := AggregateFunction(AggregateFunctionCount{})
	match token {
		token_listagg {
			distinct := p.set_quantifier() or { false }
			value_node := p.character_value_expression()!
			value := p.box[CharacterValueExpression](value_node)
			p.expect(token_operator_comma)!
			separator := p.character_string_literal()!
			mut overflow := ListaggOverflow{}
			if p.accept(token_on) {
				overflow = p.listagg_overflow_clause()!
			}
			p.expect(token_operator_right_paren)!
			order := p.within_group_specification()!
			p.flag('T625')
			e = AggregateFunction(new_listagg_set_function(distinct, value, separator,
				overflow, order))
		}
		token_json_arrayagg {
			e = AggregateFunction(p.json_array_aggregate()!)
		}
		token_json_objectagg {
			e = AggregateFunction(p.json_object_aggregate()!)
		}
		token_rank, token_dense_rank, token_percent_rank, token_cume_dist {
			args := p.value_expression_list()!
			p.expect(token_operator_right_paren)!
			order := p.within_group_specification()!
			p.flag('T612')
			e = AggregateFunction(OrderedSetFunction{
				name:  name
				args:  args
				order: order
			})
		}
		token_percentile_cont, token_percentile_disc {
			arg := p.numeric_value_expression()!
			p.expect(token_operator_right_paren)!
			order := p.within_group_specification()!
			p.flag('T612')
			e = AggregateFunction(OrderedSetFunction{
				name:  name
				args:  value_expression_list_of(ValueExpression(CommonValueExpression(arg)))
				order: order
			})
		}
		token_covar_pop, token_covar_samp, token_corr, token_regr_slope, token_regr_intercept,
		token_regr_count, token_regr_r2, token_regr_avgx, token_regr_avgy, token_regr_sxx,
		token_regr_syy, token_regr_sxy {
			dependent := p.numeric_value_expression()!
			p.expect(token_operator_comma)!
			independent := p.numeric_value_expression()!
			p.expect(token_operator_right_paren)!
			p.flag('T621')
			p.sort_key_parts << .set_function
			return AggregateFunction(RoutineInvocation{
				function_name: name
				args:          [
					ValueExpression(CommonValueExpression(dependent)),
					ValueExpression(CommonValueExpression(independent)),
				]
			})
		}
		token_stddev_pop, token_stddev_samp, token_var_samp, token_var_pop {
			arg := p.value_expression()!
			p.expect(token_operator_right_paren)!
			p.flag('T621')
			e = AggregateFunction(RoutineInvocation{
				function_name: name
				args:          value_expression_list_of(arg)
			})
		}
		else {
			// A general set function. EVERY, SOME and ANY are flagged with T031,
			// ANY_VALUE with T626 and COUNT(x) with F441.
			if token in [token_every, token_some, token_any] {
				p.flag('T031')
			}
			if token == token_any_value {
				p.flag('T626')
			}
			if distinct := p.set_quantifier() {
				arg := p.value_expression()!
				p.expect(token_operator_right_paren)!
				p.flag_set_quantifier(name, distinct, arg)
				e = AggregateFunction(RoutineInvocation{
					function_name: name
					args:          value_expression_list_of(arg)
					distinct:      distinct
				})
			} else {
				arg := p.value_expression()!
				p.expect(token_operator_right_paren)!
				if token == token_count {
					p.flag('F441')
				}
				e = AggregateFunction(RoutineInvocation{
					function_name: name
					args:          value_expression_list_of(arg)
				})
			}
		}
	}
	p.sort_key_parts << .set_function
	if p.peek() == token_filter {
		return p.with_filter(e, p.filter_clause()!)
	}

	return e
}

// new_routine_aggregate is a copy of routine as an AggregateFunction.
fn new_routine_aggregate(routine RoutineInvocation) AggregateFunction {
	return AggregateFunction(own_value(routine))
}

// routine_aggregate_function is a routine_invocation that is an
// <aggregate function>, because a FILTER or a WITHIN GROUP comes after it (see
// new_named_ordered_set_function).
fn (mut p Parser) routine_aggregate_function(routine RoutineInvocation) !AggregateFunction {
	// A call, because -autofree does not free the copy of routine that a cast in
	// a local makes.
	mut e := new_routine_aggregate(routine)
	if p.peek() == token_within {
		order := p.within_group_specification()!
		e = AggregateFunction(p.new_named_ordered_set_function(routine, order))
	}
	p.sort_key_parts << .set_function
	if p.peek() == token_filter {
		return p.with_filter(e, p.filter_clause()!)
	}

	return e
}

// filter_clause is a <filter clause>, which is flagged with T612.
fn (mut p Parser) filter_clause() !BooleanValueExpression {
	p.expect(token_filter)!
	p.expect(token_operator_left_paren)!
	p.expect(token_where)!
	condition := p.search_condition()!
	p.expect(token_operator_right_paren)!
	p.flag('T612')

	return condition
}

// within_group_specification is a <within group specification>.
fn (mut p Parser) within_group_specification() ![]SortSpecification {
	p.expect(token_within)!
	p.expect(token_group)!
	p.expect(token_operator_left_paren)!
	p.expect(token_order)!
	p.expect(token_by)!
	mut list := []SortSpecification{}
	list << p.sort_specification(false)!
	for p.accept(token_operator_comma) {
		list << p.sort_specification(false)!
	}
	p.expect(token_operator_right_paren)!

	return list
}

// listagg_overflow_clause is a <listagg overflow clause>, after its ON.
fn (mut p Parser) listagg_overflow_clause() !ListaggOverflow {
	p.expect(token_overflow)!
	if p.accept(token_error) {
		return ListaggOverflow{}
	}
	p.expect(token_truncate)!
	mut filler := new_varchar_value('...')
	if p.peek() == token_literal_string {
		filler = p.character_string_literal()!
	}
	mut with_count := false
	if p.accept(token_with) {
		with_count = true
	} else {
		p.expect(token_without)!
	}
	p.expect(token_count)!

	return ListaggOverflow{
		truncate:   true
		filler:     filler
		with_count: with_count
	}
}
