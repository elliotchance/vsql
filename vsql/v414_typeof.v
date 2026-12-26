module vsql

// TYPEOF(expression) (V414-03) returns the declared type of an expression as
// a CHARACTER VARYING, such as 'INTEGER' or 'DECIMAL(10, 2)'. It is Type.str,
// the form that CAST and error messages use, which has the modifiers of the
// type: TYPEOF(CAST(x AS VARCHAR(10))) is 'CHARACTER VARYING(10)'. (The
// DATA_TYPE column of INFORMATION_SCHEMA.COLUMNS has no modifiers.)
//
// The type of an expression is static: vsql knows it when it compiles the
// expression. Thus, the result is the same for each row, and TYPEOF does not
// evaluate its argument. For example, TYPEOF(1 / 0) is 'INTEGER', not a
// division by zero error.
//
// It is not in SQL:2023, like the other functions that vsql adds (see
// functions-utility.rst).

// TYPEOF is a VSQL function like ERROR: it is registered, so that
// VSQL.FUNCTIONS describes it, but compile_typeof compiles its argument (which
// can have any type) itself.
fn compile_typeof(mut c Compiler, e RoutineInvocation) !BoundExpr {
	if e.args.len != 1 {
		return sqlstate_42883('TYPEOF has ${e.args.len} ${pluralize(e.args.len, 'argument')} but needs 1 argument')
	}
	if e.distinct || e.filter != none {
		return sqlstate_42601('TYPEOF is not an aggregate function')
	}

	// The argument is compiled to find its type, but it is never evaluated.
	// Thus, a column in it does not have to be a grouping column (see
	// Compiler.in_unevaluated_argument). A bare NULL has no type, so it is an
	// error here, as anywhere else that has no type for it (see
	// NullSpecification.compile). The parser already rejects it in an argument
	// list, which needs a cast after NULL.
	in_unevaluated := c.in_unevaluated_argument
	c.in_unevaluated_argument = true
	arg := e.args[0].compile(mut c)!
	c.in_unevaluated_argument = in_unevaluated

	if c.conn.flagging {
		c.conn.flag(vsql_typeof)
	}

	text := arg.typ.str()

	// The type is known now, so the result is a constant, also if the argument
	// is not. fold calculates it one time, and the argument is kept as an
	// operand only for its aggregates and columns (which the planner uses).
	// Locals and an assignment, and not a struct update of the call. -autofree
	// does not free an argument, or a call result that is a receiver.
	op := 'TYPEOF ${text}'
	args := [arg]
	mut bound := bound_expr(op, Type{
		typ:  SQLType.is_varchar
		size: text.len
	}, args, TypeofData{arg.typ}, eval_typeof)
	unsafe {
		bound.constant = true
	}
	// The check of fold, then fold_always, because -autofree does not free
	// the receiver of fold (fold can return it).
	return if c.folds_expr(bound) { bound.fold_always(mut c) } else { bound }
}

// register_typeof_funcs registers TYPEOF, so that VSQL.FUNCTIONS shows it as a
// routine of the VSQL schema with its result type. It accepts any type, so it
// has no parameter type: compile_typeof checks the argument.
fn register_typeof_funcs(mut conn Connection) ! {
	varchar := Type{
		typ: SQLType.is_varchar
	}
	conn.register_func(Func{
		name:                 'TYPEOF'
		func:                 func_typeof
		return_type:          varchar
		called_on_null_input: true
		is_deterministic:     true
		features:             [vsql_typeof]
	})!
}

// func_typeof is the function of the VSQL.FUNCTIONS row of TYPEOF. Only the
// type of the argument is used, so eval_typeof gives it a NULL of the declared
// type of the argument.
fn func_typeof(_ FunctionContext, args []Value) !Value {
	if args.len != 1 {
		return sqlstate_42883('TYPEOF has ${args.len} ${pluralize(args.len, 'argument')} but needs 1 argument')
	}

	return new_varchar_value(args[0].typ.str())
}

// TypeofData is the BoundData of TYPEOF: the declared type of its argument,
// which is the result.
struct TypeofData {
	typ Type
}

fn eval_typeof(mut conn Connection, e &BoundExpr, _ Row, _ map[string]Value) !Value {
	typ := (e.data as TypeofData).typ
	return func_typeof(FunctionContext{ conn: conn }, [
		new_null_value(typ.typ).with_type(typ),
	])
}
