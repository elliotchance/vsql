module vsql

// ISO/IEC 9075-2:2023, 8.8, <null predicate>
//
// This file contains IS NULL.

// NullPredicate for "IS NULL" and "IS NOT NULL". The expression can be a row
// (F481).
struct NullPredicate {
	expr RowValueConstructorPredicand
	not  bool
}

fn (e NullPredicate) pstr(params map[string]Value) string {
	if e.not {
		return '${e.expr.pstr(params)} IS NOT NULL'
	}

	return '${e.expr.pstr(params)} IS NULL'
}

fn (e NullPredicate) compile(mut c Compiler) !BoundExpr {
	// IS [NOT] NULL of only columns does not use their values (see
	// unloaded_columns).
	collected := if c.conn.skip_null_tested {
		c.conn.collected_columns.clone()
	} else {
		map[string]bool{}
	}
	compiled := e.expr.compile_fields(mut c)!
	if c.conn.skip_null_tested && compiled.all(it.data is ColumnRef) {
		c.conn.collected_columns = collected.clone()
	}

	not := if e.not { 'NOT ' } else { '' }
	// A local, because -autofree does not free a string that is an
	// argument (bound_expr copies it).
	bound_op := 'IS ${not}NULL'
	return bound_expr(bound_op, new_type('BOOLEAN', 0, 0), compiled, NullData{e.not},
		eval_null_predicate)
}

// NullData is the BoundData of IS [ NOT ] NULL. The args are the fields.
struct NullData {
	not bool
}

fn eval_null_predicate(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	// ISO/IEC 9075-2:2023, 8.8, <null predicate>, General Rules, 2:
	// for a row, IS NULL is true when every value is NULL and IS NOT
	// NULL is true when none are. So a row with some NULLs is neither
	// (Table 16, <null predicate> semantics).
	mut nulls := 0
	for i in 0 .. e.args.len {
		// A local, because -autofree does not free a call result that has a
		// field read.
		v := e.args[i].eval(mut conn, data, params)!
		if v.is_null {
			nulls++
		}
	}

	if (e.data as NullData).not {
		return new_boolean_value(nulls == 0)
	}

	return new_boolean_value(nulls == e.args.len)
}

// null_predicate_part_2 is the rest of a <null predicate>: IS NULL or IS NOT
// NULL.
fn (mut p Parser) null_predicate_part_2(left RowValueConstructorPredicand) !NullPredicate {
	p.expect(token_is)!
	not := p.accept(token_not)
	p.expect(token_null)!

	return NullPredicate{left, not}
}
