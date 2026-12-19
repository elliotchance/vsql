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
	aggregated_start := if is_agg { c.begin_aggregated_columns() } else { 0 }
	defer {
		c.in_aggregate = in_aggregate
		if is_agg {
			c.end_aggregated_columns(aggregated_start)
		}
	}

	// The column references of each argument are kept for the flagger.
	mut args := []BoundExpr{}
	mut arg_columns := [][]AggregatedColumn{}
	for arg in e.args {
		columns := c.aggregated_columns.len
		args << arg.compile(mut c)!
		arg_columns << c.aggregated_copy(columns)
	}
	arg_types := c.argument_types(e.function_name, args)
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

	// found_func is a borrow of a function of the connection, which lives
	// longer than the closure (see Func.free_heap).
	mut found_func, sql_function, is_sql_function := c.find_function(schema_name,
		func_name, arg_types)!
	if is_sql_function {
		return c.compile_sql_function_call(e, sql_function, args, arg_types)
	}
	if !isnil(c.conn.view_usage) && c.conn.has_external_function(found_func) {
		c.conn.view_usage.add_routine(vsql_schema_name, c.conn.vsql_routine_specific_name(found_func))
	}
	// USING changes only the function that vsql calls (see using_function).
	mut call := found_func.func
	if e.using != '' {
		call = using_function(found_func, e.using, arg_types)!
	}
	if c.conn.flagging {
		c.conn.flag_all(found_func.features)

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

		text := e.pstr(c.params)
		filter := compile_filter(mut c, e.filter, text)!
		// A copy, because -autofree then thinks that name is func_name, and
		// does not free func_name.
		name := if e.distinct { '${func_name} DISTINCT' } else { func_name.clone() }
		key := aggregate_key(name, args, filter, text)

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
		// -autofree frees arg_types only where RoutineData takes it (below),
		// so this return frees it.
		$if autofree {
			unsafe { arg_types.free() }
		}
		return aggregate_result(mut c, AggregateFunction(e), typ, in_aggregate, key)!
	}

	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, Syntax Rules, 21
	if func_name == 'WIDTH_BUCKET' && arg_types[3].scale != 0 {
		return sqlstate_42883('function does not exist: ${func_name}(${types_str(arg_types, ', ')})')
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
	if func_name == 'DATE_TRUNC' && found_func.has_only_feature(vsql_date_trunc) {
		return_type = date_trunc_type(mut c, compiled_args[0], arg_types[1])!
	}
	// MAKE_INTERVAL (V402-21) is a year-month or day-time interval. Its
	// arguments decide which.
	if func_name == 'MAKE_INTERVAL' && found_func.has_only_feature(vsql_make_interval) {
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
	is_external := c.conn.has_external_function(found_func)
	locators, returns_locator := c.conn.function_locators(found_func)

	// A function that is not deterministic, or that can add a warning, has no
	// op. A function that create_function registers has its specific name in
	// the VSQL schema, which no built-in function has. vsql trusts its
	// DETERMINISTIC.
	op := if !found_func.is_deterministic || is_fold {
		''
	} else if is_external {
		'FUNCTION VSQL.${c.conn.vsql_routine_specific_name(found_func)}(${types_str(arg_types, ', ')})'
	} else {
		'FUNCTION ${func_name}(${types_str(arg_types, ', ')}) USING ${e.using}'
	}

	// A local and an assignment, and not a struct update of the call. -autofree
	// frees the result of the call after a struct update copies its fields.
	mut bound := bound_expr(op, return_type, compiled_args, RoutineData{
		func:            found_func
		call:            call
		func_name:       func_name
		arg_types:       arg_types
		is_fold:         is_fold
		is_text:         is_text
		is_exact:        is_exact
		is_external:     is_external
		locators:        locators
		returns_locator: returns_locator
		return_type:     return_type
	}, eval_routine)
	unsafe {
		// UPPER and LOWER can add a warning. fold adds it again for each row.
		// vsql trusts the DETERMINISTIC of a function that create_function
		// registered, so its call can be a constant too (see
		// custom_function_folds).
		bound.constant = found_func.is_deterministic && compiled_args.all(it.constant)
			&& (!is_external || c.conn.custom_function_folds())
	}
	// The check of fold, then fold_always, because -autofree does not free
	// the receiver of fold (fold can return it).
	if !c.folds_expr(bound) {
		collation := operand_collation(bound)!
		if collation == bound.typ.collation {
			return bound
		}

		return with_collation(bound, collation)
	}

	// The operand of folded is bound, which has the collation already.
	folded := bound.fold_always(mut c)
	return folded
}

// routine_schema returns the schema of the qualified name of a function (see
// enter_definition_schema).
fn (mut c Compiler) routine_schema(e RoutineInvocation) !string {
	catalog, schema := c.enter_definition_schema()
	defer {
		c.conn.current_catalog = catalog
		c.conn.current_schema = schema
	}

	// Locals, because -autofree does not free a struct literal that is an
	// argument, or a call result whose field is read.
	qualified := Identifier{
		catalog_name: e.catalog_name
		schema_name:  e.schema_name
	}
	resolved := c.conn.resolve_schema_identifier(qualified)!
	return resolved.schema_name.clone()
}

// find_function finds the function that a call uses, see
// Connection.find_function_in and enter_definition_schema.
fn (mut c Compiler) find_function(schema_name string, func_name string, arg_types []Type) !(&Func, SqlFunction, bool) {
	catalog, schema := c.enter_definition_schema()
	defer {
		c.conn.current_catalog = catalog
		c.conn.current_schema = schema
	}

	return c.conn.find_function_in(schema_name, func_name, arg_types)
}

// enter_definition_schema makes the schema of the table the current schema for
// a CHECK constraint or a generation expression. This is the same as for the
// body of an SQL function. Thus, the name of a function without a schema does
// not depend on the statement that writes to the table. It returns the current
// catalog and schema, which the caller must set again.
fn (mut c Compiler) enter_definition_schema() (string, string) {
	catalog := c.conn.current_catalog
	schema := c.conn.current_schema
	if c.clause in [.check_condition, .check_constraint, .retrospective_comparand,
		.generation_expression] {
		c.conn.current_catalog = c.context.catalog_name
		c.conn.current_schema = c.context.schema_name
	}

	return catalog, schema
}

// RoutineData is a call of the function func (see RoutineInvocation.compile).
//
// func is a borrow of a function of the connection, which lives longer than
// the expression (see Func.free_heap). call is the function that vsql calls, which
// USING can change (see using_function).
struct RoutineData {
	func        &Func
	call        fn (FunctionContext, []Value) !Value = unsafe { nil }
	func_name   string
	arg_types   []Type
	is_fold     bool
	is_text     bool
	is_exact    bool
	is_external bool
	return_type Type
	// sql_call has the SQL function that the call evaluates, not func. It is
	// empty for a V function.
	sql_call SqlFunctionCallRef
	// locators are true for the parameters that are a locator, or empty when
	// there are none. returns_locator is true if the result is a locator (see
	// Connection.call_with_locators).
	locators        []bool
	returns_locator bool
}

fn eval_routine(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as RoutineData)
	// The capacity is known, because -autofree does not free the memory that
	// an array outgrows.
	mut args := []Value{cap: d.arg_types.len}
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

		args << cast(mut conn, arg, target)!
	}

	// See Func.called_on_null_input.
	if !d.func.called_on_null_input && has_null(args) {
		return Value{
			typ:     d.return_type
			is_null: true
		}
	}

	// The result of an SQL function is the value of its body, for a row that
	// has the arguments. vsql assigns it to the type of the result.
	//
	// ISO/IEC 9075-2:2023, 16.2, <return statement>, General Rules, 1
	// ISO/IEC 9075-2:2023, 9.18, Invoking an SQL-invoked routine, General Rules, 8.b.i and 8.b.ii
	if !isnil(d.sql_call.call) {
		call := d.sql_call.call
		// A local, because -autofree does not free a call result that is an
		// argument.
		row := call.function.parameter_row(args)
		value := call.body.eval(mut conn, row, no_params)!
		return cast(mut conn, value, d.return_type)
	}

	mut result := if d.returns_locator || d.locators.len > 0 {
		conn.call_with_locators(d, args)!
	} else {
		d.call(FunctionContext{ conn: conn }, args)!
	}
	// A custom function can return infinity or NaN, which are not SQL
	// values (see check_finite).
	check_finite(result)!
	// The bucket after the range (count + 1) may not fit in the type of
	// the count, which is a 22003 error.
	//
	// ISO/IEC 9075-2:2023, 6.31, <numeric value function>, General Rules, 17.d.ii and 17.e.ii
	if d.func_name == 'WIDTH_BUCKET' {
		return cast(mut conn, result, d.return_type)!
	}
	if d.is_fold {
		return fold_result(mut conn, result, d.return_type)
	}
	if d.is_exact {
		return with_numeric_type(result, d.return_type)
	}
	if d.is_text {
		// Set in place, because -autofree frees result, which a struct update
		// of it would share.
		result.set_type(d.return_type)
		return result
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
fn using_function(f &Func, using string, arg_types []Type) !fn (FunctionContext, []Value) !Value {
	if arg_types.any(it.typ.is_binary_string()) {
		return sqlstate_42601('${f.name} of ${types_str(arg_types, ' IN ')} cannot have USING ${using}')
	}

	if using != 'OCTETS' {
		return f.func
	}

	return if f.name == 'POSITION' { func_octet_position } else { func_octet_length }
}

// A Func is a built-in function, or a function that create_function registers.
// It has some of the characteristics of an SQL-invoked routine (ISO/IEC
// 9075-2:2023, 4.35, SQL-invoked routines).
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
	// - QUOTE, CONCAT, CONCAT_WS, FORMAT, ERROR and the PostgreSQL functions.
	// - The functions that create_function registers, except for RETURNS NULL
	//   ON NULL INPUT.
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
	called_on_null_input bool
	// is_deterministic is true when the function always returns the same result
	// for the same arguments, so a CHECK constraint can use it. Most built-in
	// functions are deterministic, but NOW, RANDOM, RANDOM_NORMAL,
	// RANDOM_BINARY and the PostgreSQL functions are not. The CREATE FUNCTION of
	// a custom function decides, and NOT DETERMINISTIC is the default (see
	// ISO/IEC 9075-2:2023, 4.24, Determinism).
	//
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
	is_deterministic bool
	// features are the features that the SQL Flagger flags when a statement
	// calls the function (see register_flagged_function).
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

// clone is a copy of f that has its own heap (see free_heap). It shares func. It
// does not use heap_clone, because -autofree clones a dereferenced value.
// has_only_feature is true when feature is the only feature of the function.
// It does not compare with an array literal, which -autofree does not free.
fn (f Func) has_only_feature(feature string) bool {
	return f.features.len == 1 && f.features[0] == feature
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
	// A local, because -autofree does not free a propagated call result that
	// is an argument (https://github.com/vlang/v/issues/34875).
	routine_name := p.routine_name()!
	name := new_function_identifier(routine_name)!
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
		parts << p.identifier_name()!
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
