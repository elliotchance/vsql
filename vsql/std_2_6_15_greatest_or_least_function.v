module vsql

// ISO/IEC 9075-2:2023, 6.15, <greatest or least function>
//
// This file contains GREATEST and LEAST, which return the largest or smallest
// of their arguments.

// GreatestOrLeastFunction is GREATEST(...) or LEAST(...), with at least two
// arguments.
struct GreatestOrLeastFunction {
	greatest bool
	exprs    []ValueExpression
}

fn (e GreatestOrLeastFunction) name() string {
	return if e.greatest { 'GREATEST' } else { 'LEAST' }
}

fn (e GreatestOrLeastFunction) pstr(params map[string]Value) string {
	exprs := value_expressions_pstr(e.exprs, params)
	s := '${e.name()}(${exprs})'
	// -autofree does not free the result of value_expressions_pstr, because it
	// is in a later file (https://github.com/vlang/v/issues/33647).
	$if autofree {
		$if !vsql_arena ? {
			unsafe { exprs.free() }
		}
	}

	return s
}

// compile gives the result the combined type of the arguments (9.5), and each
// argument is cast to it. The arguments must be comparable with each other, and
// each one is an operand of an ordering operation. The result is the NULL value
// if any of them is NULL.
//
// Two values can be equal but not the same, such as 'a' and 'a ' (the
// collation has PAD SPACE), or the same time in two different time zones.
// Thus, the result is possibly non-deterministic when an argument is a
// character string or a datetime with a time zone. The result is the first of
// the equal greatest (or least) values.
//
// ISO/IEC 9075-2:2023, 6.15, <greatest or least function>, Syntax Rules, 1 to 7
// ISO/IEC 9075-2:2023, 6.15, <greatest or least function>, General Rules, 1 to 4
// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.f
// ISO/IEC 9075-2:2023, 9.14, Ordering operations, Syntax Rules, 2.i
fn (e GreatestOrLeastFunction) compile(mut c Compiler) !BoundExpr {
	name := e.name()

	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xvi
	mut compiled := compile_all(e.exprs, mut c)!
	c.set_types(mut compiled, same_type)

	mut typ := Type{compiled[0].typ.typ, compiled[0].typ.size, compiled[0].typ.scale, false, false}
	mut contains_agg := false
	for i, a in compiled {
		check_ordering_operand(mut c.conn, a.typ, 'argument ${i + 1} of ${name}')!
		for b in compiled[i + 1..] {
			if !comparable_types(a.typ.typ, b.typ.typ) || (a.typ.typ.is_datetime()
				&& b.typ.typ.is_datetime() && datetime_fields(a.typ.typ) != datetime_fields(b.typ.typ)) {
				return sqlstate_42883('cannot compare ${a.typ} and ${b.typ} in ${name}')
			}
		}
		if a.typ.typ in [.is_character, .is_varchar] || a.typ.has_time_zone() {
			c.check_deterministic('${name} of ${a.typ}')!
		}
		if i > 0 {
			typ = combine_types(typ, a.typ) or {
				return sqlstate_42804('in argument ${i + 1} of ${name}', typ.str(), a.typ.str())
			}
		}
		contains_agg = contains_agg || a.contains_agg
	}

	// It has no op, because a cast of an argument can add a warning, and the
	// result can be non-deterministic (see above).
	return BoundExpr{
		eval_fn:      eval_greatest_or_least
		args:         compiled
		data:         GreatestOrLeastData{typ, e.greatest, name}
		typ:          typ
		contains_agg: contains_agg
	}
}

struct GreatestOrLeastData {
	typ      Type
	greatest bool
	name     string
}

fn eval_greatest_or_least(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as GreatestOrLeastData)
	mut values := []Value{cap: e.args.len}
	for i in 0 .. e.args.len {
		value := e.args[i].eval(mut conn, data, params)!
		if value.is_null {
			return new_null_value(d.typ.typ)
		}
		values << convert_to_combined_type(mut conn, 'in ${d.name}', value, d.typ)!
	}

	mut result := values[0]
	for value in values[1..] {
		cmp := compare(conn, value, result)!
		if (d.greatest && cmp == .is_greater) || (!d.greatest && cmp == .is_less) {
			result = value
		}
	}

	return result
}

// greatest_or_least_function is a <greatest or least function>, which is
// flagged with T054.
fn (mut p Parser) greatest_or_least_function() !GreatestOrLeastFunction {
	greatest := p.peek() == token_greatest
	p.pos++
	p.expect(token_operator_left_paren)!
	first := p.value_expression()!
	p.expect(token_operator_comma)!
	rest := p.value_expression_list()!
	p.expect(token_operator_right_paren)!
	p.flag('T054')

	return GreatestOrLeastFunction{
		greatest: greatest
		exprs:    prepend_list(first, rest)
	}
}
