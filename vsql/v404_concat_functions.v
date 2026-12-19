module vsql

// CONCAT and CONCAT_WS (V404-08 and V404-09) join any number of character
// strings, like a chain of || (6.32, <string value expression>). But they do
// not use a NULL argument, so it does not make the result NULL. They are
// variadic functions (see Func.is_variadic). vsql registers them so that the
// routines describe them (see register_concat_funcs), but compile_concat
// compiles them.
//
// The result is a CHARACTER LARGE OBJECT if an argument is one. If not, it is
// a CHARACTER VARYING with the length of all of the arguments (and separators)
// together. It is never a CHARACTER, also if each argument is one, because the
// length of a result without a NULL argument is not fixed. A CHARACTER
// argument keeps its padding, as it does with ||.

// register_concat_funcs registers CONCAT(VARIADIC) and
// CONCAT_WS(SEPARATOR, VARIADIC). vsql calls them also with a NULL argument,
// which they do not use.
fn register_concat_funcs(mut conn Connection) ! {
	varchar := Type{SQLType.is_varchar, 0, 0, false, false}
	conn.register_func(Func{
		name:                 'CONCAT'
		func:                 func_concat
		return_type:          varchar
		called_on_null_input: true
		is_deterministic:     true
		features:             [vsql_concat]
		is_variadic:          true
	})!
	conn.register_func(Func{
		name:                 'CONCAT_WS'
		arg_types:            [varchar]
		func:                 func_concat_ws
		return_type:          varchar
		called_on_null_input: true
		is_deterministic:     true
		features:             [vsql_concat_ws]
		arg_names:            ['SEPARATOR']
		is_variadic:          true
	})!
}

fn is_concat_function(name string) bool {
	return name in ['CONCAT', 'CONCAT_WS']
}

fn compile_concat(mut c Compiler, e RoutineInvocation) !BoundExpr {
	func_name := e.function_name
	is_ws := func_name == 'CONCAT_WS'
	min_args := if is_ws { 2 } else { 1 }
	if e.args.len < min_args {
		return sqlstate_42883('${func_name} has ${e.args.len} ${pluralize(e.args.len, 'argument')} but needs at least ${min_args} ${pluralize(min_args, 'argument')}')
	}
	if e.distinct || e.filter != none {
		return sqlstate_42601('${func_name} is not an aggregate function')
	}

	// A dynamic parameter argument is a CHARACTER VARYING.
	varchar := Type{.is_varchar, max_character_length, 0, false, false}
	mut args := []BoundExpr{}
	for arg in e.args {
		mut compiled := arg.compile(mut c)!
		c.set_type(mut compiled, varchar)
		args << compiled
	}

	if !args.all(it.typ.typ in [.is_character, .is_varchar, .is_clob]) {
		// A local, because -autofree does not free a call result in an
		// interpolation.
		joined := join_strings(args.map(it.typ.str()), ', ')
		return sqlstate_42883('function does not exist: ${func_name}(${joined})')
	}

	if c.conn.flagging {
		c.conn.flag(if is_ws { vsql_concat_ws } else { vsql_concat })
	}

	typ := concat_type(args, is_ws)

	return bound_expr(func_name, typ, args, ConcatData{is_ws, typ}, eval_concat_function)
}

// ConcatData is the BoundData of CONCAT and CONCAT_WS.
struct ConcatData {
	is_ws bool
	typ   Type
}

fn eval_concat_function(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as ConcatData)
	mut values := []Value{}
	for i in 0 .. e.args.len {
		values << e.args[i].eval(mut conn, data, params)!
	}
	f := if d.is_ws { func_concat_ws } else { func_concat }
	joined := f(FunctionContext{ conn: conn }, values)!
	if joined.is_null {
		return new_null_value(d.typ.typ).with_type(d.typ)
	}

	s := limit_concatenation(joined.string_value(), d.typ)!
	if d.typ.typ == .is_clob {
		return new_typed_string_value(d.typ, s)
	}

	return new_typed_string_value(d.typ, s)
}

// concat_type is a CHARACTER LARGE OBJECT if an argument is one. If not, it is
// a CHARACTER VARYING with the length of the longest result: each value, and a
// separator between each two values. Like a concatenation, the length is
// unknown if the length of one of them is unknown. The length is not more than
// the maximum length.
fn concat_type(args []BoundExpr, is_ws bool) Type {
	if args.any(it.typ.typ == .is_clob) {
		return Type{.is_clob, 0, 0, false, false}
	}

	// With a separator, the values are the args after the first.
	first := if is_ws { 1 } else { 0 }
	mut size := 0
	for i in first .. args.len {
		if args[i].typ.size == 0 {
			return Type{.is_varchar, 0, 0, false, false}
		}
		size += args[i].typ.size
	}
	if is_ws {
		if args[0].typ.size == 0 {
			return Type{.is_varchar, 0, 0, false, false}
		}
		size += args[0].typ.size * (args.len - 2)
	}

	return Type{.is_varchar, if size > max_character_length {
		max_character_length
	} else {
		size
	}, 0, false, false}
}

// func_concat joins the arguments that are not NULL.
fn func_concat(_ FunctionContext, args []Value) !Value {
	return new_varchar_value(join_not_null(args, ''))
}

// func_concat_ws joins the arguments after the separator (the first argument)
// that are not NULL, with the separator between them. For a NULL separator,
// the result is NULL, as in all of the other databases, because there is
// nothing to put between the values.
fn func_concat_ws(_ FunctionContext, args []Value) !Value {
	if args[0].is_null {
		return new_null_value(.is_varchar)
	}

	return new_varchar_value(join_not_null(args[1..], args[0].string_value()))
}

fn join_not_null(values []Value, separator string) string {
	// A loop, because -autofree does not free the arrays that filter() and
	// map() make in a chain.
	mut parts := []string{cap: values.len}
	for i in 0 .. values.len {
		if !values[i].is_null {
			parts << values[i].string_value()
		}
	}
	return parts.join(separator)
}
