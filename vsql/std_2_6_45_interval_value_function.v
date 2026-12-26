module vsql

// ISO/IEC 9075-2:2023, 6.45, <interval value function>
//
// This file contains ABS of an interval.
//
// The <interval absolute value function> is ABS of an interval, which is a
// RoutineInvocation like ABS of a number (see compile_interval_abs).

// compile_interval_abs is ABS(x) for an interval x, which has the type of x.
//
// ISO/IEC 9075-2:2023, 6.45, <interval value function>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 6.45, <interval value function>, General Rules, 1, 1.a, 1.b and 1.c
// ISO/IEC 9075-2:2023, 6.45, <interval value function>, Conformance Rules, 1
fn (mut c Compiler) compile_interval_abs(x BoundExpr) BoundExpr {
	if c.conn.flagging {
		c.conn.flag('F052')
	}

	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [x]
	// A local and assignments, and not a struct update of the call. -autofree
	// frees the result of the call after a struct update copies its fields.
	mut bound := bound_expr('ABS INTERVAL', x.typ, literal_args, NoData{}, eval_interval_abs)
	unsafe {
		bound.constant = x.constant
	}
	// The check of fold, then fold_always, because -autofree does not free
	// the receiver of fold (fold can return it).
	if c.folds_expr(bound) {
		return bound.fold_always(mut c)
	}

	return bound
}

fn eval_interval_abs(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	value := e.args[0].eval(mut conn, data, params)!
	if value.is_null || value.int_value() >= 0 {
		return value
	}

	return new_interval_value(value.typ, -value.int_value())
}
