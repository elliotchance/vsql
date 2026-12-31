module vsql

// ISO/IEC 9075-2:2023, 10.4, <routine invocation>
//
// This file contains the call of an SQL-invoked routine, such as a function in
// an expression.
//
// A RoutineInvocation is a standard function (such as ABS or SUM) with the same
// syntax as a routine, or a routine of the VSQL schema. The routines of the
// VSQL schema are the functions that are not in the standard, and the
// functions that create_function registers (see vsql_schema_name). Thus, a
// name can also have the schema name, such as VSQL.GCD (see
// find_function_in). A call can also use an SQL function that CREATE FUNCTION
// created in a schema (see compile_sql_function_call). vsql does not support
// procedures or overloading, so many of the rules of 10.4 do not apply.
//
// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.12, Routines
// ISO/IEC 9075-1:2023, 4.12.1, General routine information

struct RoutineInvocation {
	// catalog_name and schema_name are only set when the name of the function is
	// qualified, such as VSQL.GCD.
	catalog_name  string
	schema_name   string
	function_name string
	args          []ValueExpression
	// distinct is only for an aggregate function, such as COUNT(DISTINCT x),
	// see distinct_values.
	distinct bool
	// filter is the <search condition> of the <filter clause> of an aggregate
	// function, such as SUM(x) FILTER (WHERE x > 0).
	filter ?&BooleanValueExpression
	// using is the <char length units> of a <char length expression> or a
	// <character position expression>, such as CHAR_LENGTH(x USING OCTETS). It
	// is CHARACTERS or OCTETS, or '' without USING, which is CHARACTERS.
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 5
	using string
}

fn (e RoutineInvocation) pstr(params map[string]Value) string {
	// POSITION is the only built-in function that does not separate its
	// arguments with commas (see character_position_expression).
	using := if e.using != '' { ' USING ${e.using}' } else { '' }
	if e.function_name == 'POSITION' && e.args.len == 2 {
		return 'POSITION(${e.args[0].pstr(params)} IN ${e.args[1].pstr(params)}${using})'
	}

	args := e.args.map(it.pstr(params)).join(', ')
	quantifier := if e.distinct { 'DISTINCT ' } else { '' }
	return '${e.qualified_name()}(${quantifier}${args}${using})${filter_pstr(e.filter, params)}'
}

// qualified_name returns the name of the function, with its schema name and
// catalog name, if it has them.
fn (e RoutineInvocation) qualified_name() string {
	mut name := e.function_name
	if e.schema_name != '' {
		name = '${requote_identifier(e.schema_name)}.${name}'
	}
	if e.catalog_name != '' {
		name = '${requote_identifier(e.catalog_name)}.${name}'
	}

	return name
}

fn (e RoutineInvocation) compile(mut c Compiler) !BoundExpr {
	// A qualified name must be of a schema that exists, and only finds the
	// routines of that schema.
	//
	// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, Syntax Rules, 9.c.ii
	mut schema_name := ''
	if e.schema_name != '' {
		schema_name = c.routine_schema(e)!
	}

	// CONCAT and CONCAT_WS take zero or more arguments (V404-08 and V404-09),
	// so they have their own compile. They are routines of the VSQL schema, so
	// a name with a different schema name does not find them.
	if is_concat_function(e.function_name) && schema_name in ['', vsql_schema_name] {
		return compile_concat(mut c, e)
	}
	// FORMAT (V404-28) is also variadic, and its arguments can be of any type.
	if e.function_name == 'FORMAT' && schema_name in ['', vsql_schema_name] {
		return compile_format(mut c, e)
	}
	// ERROR (V414-01) raises an error only when vsql evaluates it, and it gets
	// its type from its position. Thus, it also has its own compile.
	if e.function_name == 'ERROR' && schema_name in ['', vsql_schema_name] {
		return compile_error(mut c, e)
	}
	// TYPEOF (V414-03) accepts an argument of any type, and its result is the
	// type of that argument. Thus, it also has its own compile.
	if e.function_name == 'TYPEOF' && schema_name in ['', vsql_schema_name] {
		return compile_typeof(mut c, e)
	}

	// The arguments of an aggregate function may use any column of a grouped
	// query.
	in_aggregate := c.in_aggregate
	is_agg := schema_name in ['', vsql_schema_name]
		&& c.conn.funcs.any(it.name == e.function_name && it.is_agg)
	c.in_aggregate = in_aggregate || is_agg
	aggregated_columns := c.aggregated_columns
	if is_agg {
		c.aggregated_columns = []
	}
	defer {
		c.in_aggregate = in_aggregate
		if is_agg {
			c.aggregated_columns = aggregated_columns
		}
	}

	// The column references of each argument are kept for the flagger.
	mut args := []BoundExpr{}
	mut arg_columns := [][]AggregatedColumn{}
	for arg in e.args {
		columns := c.aggregated_columns.len
		args << arg.compile(mut c)!
		arg_columns << c.aggregated_columns[columns..].clone()
	}
	arg_types := c.argument_types(schema_name, e.function_name, args)!
	if is_agg {
		c.flag_set_function(e, arg_columns)
		if arg_types.len > 0 {
			// A DISTINCT argument is an operand of a grouping operation, and MAX or
			// MIN is an ordering operation.
			//
			// ISO/IEC 9075-2:2023, 9.12, Grouping operations, Syntax Rules, 1.c
			// ISO/IEC 9075-2:2023, 9.14, Ordering operations, Syntax Rules, 1.d
			if e.distinct {
				check_grouping_operand(mut c.conn, arg_types[0], 'DISTINCT argument of ${e.function_name}')!
			}
			if e.function_name in ['MAX', 'MIN'] {
				check_ordering_operand(mut c.conn, arg_types[0], 'argument of ${e.function_name}')!
			}
			// The key of ARG_MIN or ARG_MAX is compared like MAX and MIN.
			if e.function_name in arg_extreme_functions && arg_types.len == 2 {
				check_ordering_operand(mut c.conn, arg_types[1], 'key of ${e.function_name}')!
			}
		}
	}

	func_name := e.function_name

	// ABS of an interval is an <interval absolute value function>.
	if func_name == 'ABS' && schema_name == '' && arg_types.len == 1 && arg_types[0].typ.is_interval() {
		return c.compile_interval_abs(args[0])
	}

	mut found_func, sql_function, is_sql_function := c.find_function(schema_name,
		func_name, arg_types)!
	if is_sql_function {
		return c.compile_sql_function_call(e, found_func, sql_function, args, arg_types)
	}
	if !isnil(c.conn.view_usage) && c.conn.external_function(found_func) != none {
		c.conn.view_usage.add_routine(vsql_schema_name, c.conn.vsql_routine_specific_name(found_func))
	}
	if e.using != '' {
		found_func = using_function(found_func, e.using, arg_types)!
	}
	if c.conn.flagging {
		c.conn.flag(...found_func.features)

		// A DATE argument of a TIMESTAMP parameter needs TIMESTAMP in the type
		// precedence list of DATE.
		//
		// ISO/IEC 9075-2:2023, 9.7, Type precedence list determination, Conformance Rules, 1
		for i, t in arg_types {
			if t.typ == .is_date && found_func.arg_types[i].typ != .is_date {
				c.conn.flag('F054')
			}
		}
	}
	// Only an aggregate function can have DISTINCT or a <filter clause>, such as
	// PRODUCT(DISTINCT x).
	if !found_func.is_agg && (e.distinct || e.filter != none) {
		return sqlstate_42601('${func_name} is not an aggregate function')
	}
	// The median of the distinct values is not permitted, like in Oracle
	// (V405-03).
	if found_func.name == 'MEDIAN' && e.distinct {
		return sqlstate_42601('MEDIAN cannot be used with DISTINCT')
	}
	if !found_func.is_deterministic && !found_func.is_agg {
		c.check_deterministic('non-deterministic function ${func_name}')!
		c.conn.nondeterministic_subqueries()
	}

	if found_func.is_agg {
		// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 1
		if args.any(it.contains_agg) {
			return sqlstate_42601('nested set function: ${e.pstr(c.params)}')
		}

		filter := compile_filter(mut c, e.filter, e.pstr(c.params))!
		name := if e.distinct { '${func_name} DISTINCT' } else { func_name }
		key := aggregate_key(name, args, filter, e.pstr(c.params))

		mut typ := if func_name in binary_set_functions {
			binary_set_function_type(func_name, arg_types)
		} else {
			set_function_type(func_name, arg_types[0])
		}
		// A character string, such as MAX of a column, has the collation of
		// the argument.
		if typ.typ.is_string() && arg_types[0].typ.is_string() {
			typ.collation = arg_types[0].collation
		}
		return aggregate_result(mut c, AggregateFunction(e), typ, in_aggregate, key)!
	}

	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 21
	if func_name == 'WIDTH_BUCKET' && arg_types[3].scale != 0 {
		return sqlstate_42883('function does not exist: ${func_name}(${arg_types.map(it.str()).join(', ')})')
	}

	if e.args.len != found_func.arg_types.len {
		return sqlstate_42883('${func_name} has ${e.args.len} ${pluralize(e.args.len, 'argument')} but needs ${found_func.arg_types.len} ${pluralize(found_func.arg_types.len, 'argument')}')
	}

	// The arguments are compiled only once (above). A second compile of each
	// argument would double the time of each nested function call, such as
	// REPLACE(REPLACE(...)).
	compiled_args := args

	// UPPER and LOWER have the declared type of their operand (see fold_result).
	// So does INITCAP (V404-04).
	//
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 9
	is_fold := func_name in ['UPPER', 'LOWER', 'INITCAP'] && arg_types[0].typ.is_string()
	// SPLIT_PART (V404-07) is a CHARACTER VARYING with the length of the string,
	// like SUBSTRING, and CHR (V404-05) is a CHARACTER VARYING(1). REVERSE
	// (V404-11) has the same type as its argument, which is always the same
	// length. MAKE_INTERVAL (V402-21) has the interval type of its arguments.
	// TRANSLATE (V404-18) is never longer than its string, like SPLIT_PART.
	// LEFT and RIGHT (V404-16 and V404-17) are a varying string with the length
	// of their argument, like SUBSTRING. SOUNDEX (V404-27) is a CHARACTER
	// VARYING(4).
	is_text := func_name in ['SPLIT_PART', 'CHR', 'REVERSE', 'MAKE_INTERVAL', 'TRANSLATE', 'LEFT',
		'RIGHT', 'SOUNDEX']
	mut return_type := if is_fold || func_name == 'REVERSE' {
		Type{ typ: arg_types[0].typ, size: arg_types[0].size }
	} else if func_name in ['SPLIT_PART', 'TRANSLATE'] {
		Type{ typ: .is_varchar, size: arg_types[0].size }
	} else if func_name in ['LEFT', 'RIGHT'] {
		Type{ typ: found_func.return_type.typ, size: arg_types[0].size }
	} else if func_name == 'RANDOM' && arg_types.len == 2 {
		random_range_type(arg_types[0], arg_types[1])
	} else {
		numeric_function_type(func_name, found_func.return_type, arg_types)
	}

	// The scale of ROUND or TRUNC of a NUMERIC is the number of decimal places,
	// when it is a constant (V403-02 and V403-03).
	if func_name in ['ROUND', 'TRUNC'] && e.args.len == 2
		&& return_type.typ in [.is_numeric, .is_decimal] && compiled_args[1].constant {
		places := compiled_args[1].eval(mut c.conn, Row{}, c.params)!
		if !places.is_null {
			return_type = rounding_function_type(func_name, arg_types[0], places.as_int())
		}
	}
	// DATE_TRUNC (V402-20) has the type of its source, and vsql checks its
	// field when it compiles it.
	if func_name == 'DATE_TRUNC' && found_func.features == [vsql_date_trunc] {
		return_type = date_trunc_type(mut c, compiled_args[0], arg_types[1])!
	}
	// MAKE_INTERVAL (V402-21) is a year-month or day-time interval. Its
	// arguments decide which.
	if func_name == 'MAKE_INTERVAL' && found_func.features == [vsql_make_interval] {
		return_type = make_interval_type(mut c, compiled_args)!
	}
	// RANDOM_BINARY(n) is a BINARY VARYING(n) when n is a constant (V403-26).
	if func_name == 'RANDOM_BINARY' && compiled_args[0].constant {
		n := compiled_args[0].eval(mut c.conn, Row{}, c.params)!
		if !n.is_null && n.int_value() >= 0 && n.int_value() <= max_binary_length {
			return_type = Type{ typ: .is_varbinary, size: int(n.int_value()) }
		}
	}
	is_exact := func_name in ['ABS', 'MOD', 'FLOOR', 'CEIL', 'CEILING', 'ROUND', 'TRUNC', 'SIGN']
		&& return_type.typ in [.is_numeric, .is_decimal]
	external := c.conn.external_function(found_func)
	is_external := external != none

	// A function that is not deterministic, or that can add a warning, has no
	// op. A function that create_function registers has its specific name in
	// the VSQL schema, which no built-in function has. vsql trusts its
	// DETERMINISTIC.
	op := if !found_func.is_deterministic || is_fold {
		''
	} else if is_external {
		'FUNCTION VSQL.${c.conn.vsql_routine_specific_name(found_func)}(${arg_types.map(it.str()).join(', ')})'
	} else {
		'FUNCTION ${func_name}(${arg_types.map(it.str()).join(', ')}) USING ${e.using}'
	}

	return operand_collation(BoundExpr{
		...bound_expr(op, return_type, compiled_args, RoutineData{
			func:          found_func
			func_name:     func_name
			arg_types:     arg_types
			is_fold:       is_fold
			is_text:       is_text
			is_exact:      is_exact
			is_external:   is_external
			external:      external
			return_type:   return_type
			// See FunctionResults.
			keeps_results: is_external && found_func.is_deterministic
				&& c.conn.optimization_enabled(optimization_function_results)
		}, eval_routine)
		// UPPER and LOWER can add a warning. fold adds it again for each row.
		// vsql trusts the DETERMINISTIC of a function that create_function
		// registered, so its call can be a constant too (see
		// custom_function_folds).
		constant: found_func.is_deterministic && compiled_args.all(it.constant)
			&& (!is_external || c.conn.custom_function_folds())
	}.fold(mut c))!
}

// routine_schema returns the schema of the qualified name of a function (see
// enter_definition_schema).
fn (mut c Compiler) routine_schema(e RoutineInvocation) !string {
	scope := c.enter_definition_schema()
	defer {
		c.leave_definition_schema(scope)
	}

	return c.conn.resolve_schema_identifier(Identifier{
		catalog_name: e.catalog_name
		schema_name:  e.schema_name
	})!.schema_name
}

// find_function finds the function that a call uses, see
// Connection.find_function_in and enter_definition_schema.
fn (mut c Compiler) find_function(schema_name string, func_name string, arg_types []Type) !(&Func, SqlFunction, bool) {
	scope := c.enter_definition_schema()
	defer {
		c.leave_definition_schema(scope)
	}

	return c.conn.find_function_in(schema_name, func_name, arg_types)
}

// DefinitionScope is how the connection resolved names before
// enter_definition_schema.
struct DefinitionScope {
	catalog             string
	schema              string
	in_saved_definition bool
}

// enter_definition_schema makes the schema of the table the current schema for
// a CHECK constraint or a generation expression, until leave_definition_schema.
// This is the same as for the body of an SQL function. Thus, the name of a
// function without a schema does not depend on the statement that writes to the
// table. A name in a permanent table also does not find a temporary object.
fn (mut c Compiler) enter_definition_schema() DefinitionScope {
	scope := DefinitionScope{c.conn.current_catalog, c.conn.current_schema, c.conn.in_saved_definition}
	if c.clause in [.check_condition, .check_constraint, .retrospective_comparand,
		.generation_expression] {
		c.conn.current_catalog = permanent_catalog_name(c.context.catalog_name)
		c.conn.current_schema = c.context.schema_name
		c.conn.in_saved_definition = !c.context.is_temporary()
	}

	return scope
}

fn (mut c Compiler) leave_definition_schema(scope DefinitionScope) {
	c.conn.current_catalog = scope.catalog
	c.conn.current_schema = scope.schema
	c.conn.in_saved_definition = scope.in_saved_definition
}

// RoutineData is a call of the function func (see RoutineInvocation.compile).
struct RoutineData {
	func        &Func
	func_name   string
	arg_types   []Type
	is_fold     bool
	is_text     bool
	is_exact    bool
	is_external bool
	return_type Type
	// external is the definition of a function that create_function registered
	// (see Connection.call_external).
	external ?&ExternalFunction
	// body is the compiled body of an SQL function (sql_function), which vsql
	// evaluates for the arguments, not func.
	body         ?&BoundExpr
	sql_function ?&SqlFunction
	// keeps_results is true for a DETERMINISTIC function that is not built-in,
	// when vsql keeps its results for the statement (see FunctionResults).
	keeps_results bool
	// is_implicit is true for an SQL function that vsql treats as
	// DETERMINISTIC, because its body is (see SqlFunction.compile_implicit).
	is_implicit bool
}

// FunctionResults are the results of a DETERMINISTIC function that is not
// built-in, in the statement that executes now, by the values of its arguments
// (optimization Q104-01). A call with the same values uses the result, so vsql
// does not calculate the function again. All of the calls of the function in
// the statement use the same results (see BoundExpr.op).
//
// vsql trusts the DETERMINISTIC of a function that create_function registered.
struct FunctionResults {
mut:
	results  map[string]Value
	octets   int
	calls    int
	hits     int
	disabled bool
}

// vsql keeps at most max_function_results results for each function, and at
// most max_function_result_octets octets of arguments and results. It
// calculates the function for different arguments after that, but it does not
// keep the result.
const max_function_results = 10000
const max_function_result_octets = 1000000

// vsql counts the first function_results_trial calls of a function. If less
// than 1 of each function_results_min_ratio of them found a result, vsql does
// not keep its results for the remaining part of the statement. Then most of
// the rows have different arguments, and a search for each row is only more
// work.
const function_results_trial = 1000
const function_results_min_ratio = 8

// function_result_key is the text that identifies the values of the arguments
// of a function. Each value has its type and its exact text, so that two
// calls with the same key always have the same result. NULL is a value here.
fn function_result_key(args []Value) string {
	mut key := []string{cap: args.len}
	for arg in args {
		text := '${arg.typ} ${arg.is_null} ${arg.str()}'
		key << '${text.len}:${text}'
	}

	return key.join('')
}

// find returns the result that r has for key, or none.
fn (mut r FunctionResults) find(key string) ?Value {
	r.calls++
	if value := r.results[key] {
		r.hits++
		return value
	}
	if r.calls == function_results_trial && r.hits * function_results_min_ratio < r.calls {
		r.disabled = true
		r.results = map[string]Value{}
	}

	return none
}

// keep adds the result for key, if r is not full.
fn (mut r FunctionResults) keep(key string, result Value) {
	octets := key.len + result.str().len
	if r.disabled || r.results.len >= max_function_results
		|| r.octets + octets > max_function_result_octets {
		return
	}
	r.results[key] = result
	r.octets += octets
}

fn eval_routine(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as RoutineData)
	mut args := []Value{}
	for i, typ in d.arg_types {
		// The argument can need an implicit cast to the parameter type,
		// such as a SMALLINT to a DOUBLE PRECISION. The target has no
		// size, so that the cast does not truncate the value (see
		// implicit_cast_type).
		arg := e.args[i].eval(mut conn, data, params)!
		mut target := typ
		param_typ := d.func.arg_types[i]
		if d.is_external {
			// vsql assigns each argument of a function that create_function
			// registers to the type of its parameter. Thus, a CHARACTER(3)
			// parameter gets 'a' with two spaces, and a VARCHAR(2) parameter
			// with 'abc' is a 22001 error.
			//
			// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, General Rules, 4.c.i
			target = param_typ
		} else if param_typ.typ == .is_decfloat && d.return_type.typ == .is_decfloat {
			// Every argument of a DECFLOAT function has the precision of the
			// result (see register_decfloat_funcs).
			target = d.return_type
		} else if d.func_name == 'RANDOM' {
			// Both arguments have the type of the result (V403-24).
			target = d.return_type
		} else if typ.typ != param_typ.typ && typ.typ.is_number() {
			target = implicit_cast_type(arg, param_typ)
		} else if typ.typ == .is_date && param_typ.typ != .is_date {
			// A DATE argument of a TIMESTAMP parameter (see implicit_cast_cost)
			// is cast to the TIMESTAMP.
			//
			// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, General Rules, 4.b
			target = param_typ
		}

		args << cast(mut conn, 'argument ${i + 1} in ${d.func_name}', arg, target)!
	}

	// See Func.called_on_null_input.
	if !d.func.called_on_null_input && args.any(it.is_null) {
		return Value{
			typ:     d.return_type
			is_null: true
		}
	}

	if !d.keeps_results {
		return call_routine(mut conn, d, args)
	}

	// A result that added a warning is not kept, because each row must add the
	// warning again.
	mut results := conn.function_results[e.op] or {
		created := &FunctionResults{}
		conn.function_results[e.op] = created
		created
	}
	if results.disabled {
		return call_routine(mut conn, d, args)
	}
	key := function_result_key(args)
	if result := results.find(key) {
		return result
	}
	warning_count := conn.warning_count
	result := call_routine(mut conn, d, args)!
	if conn.warning_count == warning_count {
		results.keep(key, result)
	}

	return result
}

// call_routine returns the result of the function of d for args, which are the
// values of its parameters (see eval_routine).
fn call_routine(mut conn Connection, d &RoutineData, args []Value) !Value {
	// The result of an SQL function is the value of its body, for a row that
	// has the arguments. vsql assigns it to the type of the result.
	//
	// ISO/IEC 9075-2:2023, 16.2, <return statement>, General Rules, 1
	// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, General Rules, 8.b.i and 8.b.ii
	if body := d.body {
		function := d.sql_function or { return error('${d.func_name} has no SQL function') }
		value := body.eval(mut conn, function.parameter_row(args), map[string]Value{})!
		return cast(mut conn, 'RETURN of ${d.func_name}', value, d.return_type)
	}

	result := if external := d.external {
		conn.call_external(external, d.func, args)!
	} else {
		d.func.func(FunctionContext{ conn: conn }, args)!
	}
	// A custom function can return infinity or NaN, which are not SQL
	// values (see check_finite).
	check_finite(result)!
	// The bucket after the range (count + 1) may not fit in the type of
	// the count, which is a 22003 error.
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 17.d.ii and 17.e.ii
	if d.func_name == 'WIDTH_BUCKET' {
		return cast(mut conn, 'WIDTH_BUCKET', result, d.return_type)!
	}
	if d.is_fold {
		return fold_result(mut conn, result, d.return_type)
	}
	if d.is_exact {
		return with_numeric_type(result, d.return_type)
	}
	if d.is_text {
		return result.with_type(d.return_type)
	}

	return result
}

// fold_result gives the result of UPPER or LOWER the declared type of its
// operand:
//
// - vsql pads a CHARACTER result.
// - vsql truncates a result that is longer than the maximum length. If one of
//   the removed characters is not <truncating whitespace>, there is a warning.
// - vsql never truncates a type that does not have a length.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 7.g.i
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 7.g.ii
fn fold_result(mut conn Connection, result Value, typ Type) Value {
	if typ.size == 0 {
		return result.with_type(typ)
	}

	return cast_character_to_character(mut conn, result, typ)
}

// using_function returns the function that counts in the <char length units>
// of a CHAR_LENGTH or POSITION. vsql finds (and flags) it like the function
// without USING:
//
// - CHAR_LENGTH(x USING OCTETS) is the same as OCTET_LENGTH(x).
// - POSITION(a IN b USING OCTETS) is the position in octets.
// - A <binary position expression> is always in octets, so it cannot have
//   USING (like SUBSTRING).
//
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 5.b
// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 2.b
fn using_function(f &Func, using string, arg_types []Type) !&Func {
	if arg_types.any(it.typ.is_binary_string()) {
		return sqlstate_42601('${f.name} of ${arg_types.map(it.str()).join(' IN ')} cannot have USING ${using}')
	}

	if using != 'OCTETS' {
		return unsafe { f }
	}

	return &Func{
		...*f
		func: if f.name == 'POSITION' { func_octet_position } else { func_octet_length }
	}
}

// A Func is a built-in function, or a function that create_function registers.
// It has some of the characteristics of an SQL-invoked routine (ISO/IEC
// 9075-2:2023, 4.35, SQL-invoked routines).
@[heap]
struct Func {
	name      string
	arg_types []Type
	is_agg    bool
	// func is nil for an aggregate function, see eval_set_function.
	func        fn (FunctionContext, []Value) !Value = unsafe { nil }
	return_type Type
	// called_on_null_input means that vsql calls the function also when an
	// argument is NULL. If not, the result is NULL, and vsql does not call the
	// function. called_on_null_input is false for most built-in functions. It
	// is true for:
	//
	// - QUOTE, CONCAT, CONCAT_WS, FORMAT and ERROR.
	// - The functions that create_function registers. For RETURNS NULL ON NULL
	//   INPUT, call_external returns the NULL.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
	called_on_null_input bool
	// is_deterministic is true when the function always returns the same result
	// for the same arguments, so a CHECK constraint can use it. Most built-in
	// functions are deterministic, but NOW, RANDOM, RANDOM_NORMAL and
	// RANDOM_BINARY are not. The CREATE FUNCTION of a custom function decides,
	// and NOT DETERMINISTIC is the default (see ISO/IEC 9075-2:2023, 4.24,
	// Determinism).
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
	is_deterministic bool
	// features are the features that the SQL Flagger flags when a statement
	// calls the function (see register_pg_functions).
	features []string
	// arg_names are the names of the parameters, in the same order as
	// arg_types. The PARAMETERS view shows them. They are empty when the
	// parameters do not have names. builtin_arg_names has the names of the
	// parameters of a built-in function.
	arg_names []string
	// is_variadic means that the function takes zero or more arguments after
	// the arg_types, such as CONCAT. The PARAMETERS view shows them as a
	// parameter with the name VARIADIC that is an ARRAY. Only a built-in
	// function can be variadic, and it has its own compile (see
	// RoutineInvocation.compile).
	is_variadic bool
}

// variadic_parameter_name is the name of the parameter that has the arguments
// of a variadic function (see Func.is_variadic).
const variadic_parameter_name = 'VARIADIC'

// builtin_arg_names returns the names of the parameters of a built-in function
// that is a routine of the VSQL schema:
//
// - An overload with fewer parameters has the first names, such as ROUND(X)
//   and ROUND(X, PLACES).
// - The names are not reserved words, so they never need quotes.
// - The names are the same as in the documentation of each function.
// - Each file of functions has its own names, such as math_arg_names.
fn builtin_arg_names(name string) ?[]string {
	if names := datetime_arg_names[name] {
		return names
	}
	if names := date_trunc_arg_names[name] {
		return names
	}
	if names := make_interval_arg_names[name] {
		return names
	}
	if names := random_arg_names[name] {
		return names
	}
	if names := string_arg_names[name] {
		return names
	}
	if names := binary_arg_names[name] {
		return names
	}
	if names := uuid_arg_names[name] {
		return names
	}
	if names := ip_arg_names[name] {
		return names
	}
	if names := size_arg_names[name] {
		return names
	}
	if names := base_arg_names[name] {
		return names
	}
	if names := currval_lastval_arg_names[name] {
		return names
	}
	if names := math_arg_names[name] {
		return names
	}
	if names := diagnostics_arg_names[name] {
		return names
	}
	return none
}

// register_builtin_funcs registers every built-in function: the standard ones,
// then the vsql extensions.
fn register_builtin_funcs(mut conn Connection) ! {
	register_numeric_value_funcs(mut conn)!
	register_string_value_funcs(mut conn)!
	register_aggregate_funcs(mut conn)!
	register_datetime_funcs(mut conn)!
	register_date_trunc_funcs(mut conn)!
	register_make_interval_funcs(mut conn)!
	register_math_funcs(mut conn)!
	register_base_funcs(mut conn)!
	register_string_funcs(mut conn)!
	register_decfloat_funcs(mut conn)!
	register_binary_funcs(mut conn)!
	register_uuid_funcs(mut conn)!
	register_size_funcs(mut conn)!
	register_build_funcs(mut conn)!
	register_diagnostics_funcs(mut conn)!
	register_utility_funcs(mut conn)!
	register_currval_lastval_funcs(mut conn)!
	register_error_funcs(mut conn)!
	register_typeof_funcs(mut conn)!
	register_file_funcs(mut conn)!
	register_ip_funcs(mut conn)!
	register_unit_funcs(mut conn)!
}

// routine_invocation is a <routine invocation>. A dynamic parameter in its
// arguments is flagged with B033, and NOW is not in the standard (V402-01). A
// function with a set quantifier (such as PRODUCT(DISTINCT x)) can have only
// one argument.
fn (mut p Parser) routine_invocation() !RoutineInvocation {
	name := new_function_identifier(p.routine_name()!)!
	if p.peek_at(1) !in [token_distinct, token_all] {
		args := p.sql_argument_list()!
		if any_dynamic_parameter(args) {
			p.flag('B033')
		}
		if name.entity_name == 'NOW' {
			p.flag(vsql_now)
		}
		p.parsed_routine_name(name.entity_name)
		return RoutineInvocation{
			catalog_name:  name.catalog_name
			schema_name:   name.schema_name
			function_name: name.entity_name
			args:          args
		}
	}

	p.expect(token_operator_left_paren)!
	distinct := p.set_quantifier() or { false }
	arg := p.value_expression()!
	p.expect(token_operator_right_paren)!
	p.parsed_routine_name(name.entity_name)

	return RoutineInvocation{
		catalog_name:  name.catalog_name
		schema_name:   name.schema_name
		function_name: name.entity_name
		args:          value_expression_list_of(arg)
		distinct:      distinct
	}
}

// routine_name is a <routine name>, which can have a schema name (and catalog
// name), such as VSQL.GCD. LEFT and RIGHT (V404-16 and V404-17) are reserved
// words for joins, but routine_name also accepts them as the last part of the
// name. A "(" never comes after a join keyword, so this is not ambiguous.
fn (mut p Parser) routine_name() !string {
	mut parts := []string{}
	for {
		if p.peek() in [token_left, token_right] && p.peek_at(1) == token_operator_left_paren {
			parts << if p.peek() == token_left { 'LEFT' } else { 'RIGHT' }
			p.pos++
			break
		}
		parts << p.identifier()!.identifier
		if !p.accept(token_operator_period) {
			break
		}
	}

	return parts.join('.')
}

// sql_argument_list is an <SQL argument list>: value expressions in
// parentheses, separated by commas.
fn (mut p Parser) sql_argument_list() ![]ValueExpression {
	p.expect(token_operator_left_paren)!
	if p.accept(token_operator_right_paren) {
		return []ValueExpression{}
	}
	args := p.value_expression_list()!
	p.expect(token_operator_right_paren)!

	return args
}
