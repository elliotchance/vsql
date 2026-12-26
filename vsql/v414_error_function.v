module vsql

// ERROR(message) (V414-01) fails the statement with the message, as SQLSTATE
// 45000 (unhandled user-defined exception, see ISO/IEC 9075-2:2023, 24.1,
// SQLSTATE). It fails only when vsql evaluates it, so
// "CASE WHEN FALSE THEN ERROR('x') END" does not fail. For this reason, it is
// never a constant (see fold), and has its own compile.
//
// It never has a value. Thus, like an untyped NULL, it has the type of the
// other results of a CASE or COALESCE (see BoundExpr.is_error). If it is
// the value of a column, it has the type of the column. In other locations, it
// is a CHARACTER VARYING.
//
// It is DETERMINISTIC, so you can use it in a CHECK constraint. vsql does not
// evaluate the right side of an OR when the left side is TRUE (see
// BooleanValueExpression.compile). Thus,
// "CHECK (x > 0 OR ERROR('...') IS NULL)" fails only for a value that is not
// positive.

fn register_error_funcs(mut conn Connection) ! {
	varchar := Type{ typ: SQLType.is_varchar }
	conn.register_func(Func{
		name:                 'ERROR'
		arg_types:            [varchar]
		func:                 func_error
		return_type:          varchar
		called_on_null_input: true
		is_deterministic:     true
		features:             [vsql_error]
		arg_names:            ['MESSAGE']
	})!
}

fn compile_error(mut c Compiler, e RoutineInvocation) !BoundExpr {
	if e.args.len != 1 {
		return sqlstate_42883('ERROR has ${e.args.len} ${pluralize(e.args.len, 'argument')} but needs 1 argument')
	}
	if e.distinct || e.filter != none {
		return sqlstate_42601('ERROR is not an aggregate function')
	}

	mut message := e.args[0].compile(mut c)!
	c.set_type(mut message, Type{ typ: .is_varchar, size: max_character_length })
	if !message.typ.typ.is_string() {
		return sqlstate_42883('function does not exist: ERROR(${message.typ})')
	}

	if c.conn.flagging {
		c.conn.flag(vsql_error)
	}

	null_type := c.null_type or { Type{ typ: .is_varchar } }
	typ := Type{ typ: null_type.typ, size: null_type.size, scale: null_type.scale }

	return BoundExpr{
		eval_fn:      eval_error
		args:         [message]
		data:         typ
		typ:          typ
		contains_agg: message.contains_agg
		is_error:     true
	}
}

fn eval_error(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	value := e.args[0].eval(mut conn, data, params)!

	// It does not fail when vsql only checks the expression, such as
	// for an UPDATE that matched no rows.
	if conn.dry_run {
		typ := e.data as Type
		return new_null_value(typ.typ).with_type(typ)
	}

	// A local, because -autofree does not free an array literal that is an
	// argument.
	args := [value]
	return func_error(FunctionContext{ conn: conn }, args)
}

// func_error always fails. ERROR(NULL) has the name of the condition as its
// message.
fn func_error(_ FunctionContext, args []Value) !Value {
	if args[0].is_null {
		return sqlstate_45000('unhandled user-defined exception')
	}

	return sqlstate_45000(args[0].string_value())
}
