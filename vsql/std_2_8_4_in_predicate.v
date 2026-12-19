module vsql

// ISO/IEC 9075-2:2023, 8.4, <in predicate>
//
// This file contains IN.

// InPredicate is "x IN (a, b, ...)" or, with a subquery, "x IN (SELECT ...)".
struct InPredicate {
	not      bool
	expr     RowValueConstructorPredicand
	values   []RowValueConstructorPredicand
	subquery ?Subquery
}

fn (e InPredicate) pstr(params map[string]Value) string {
	mut values := ''
	if subquery := e.subquery {
		values = subquery.pstr(params)
	} else {
		// The capacity, because -autofree does not free the buffer that a list
		// outgrows.
		mut list := []string{cap: e.values.len}
		for value in e.values {
			list << value.pstr(params)
		}
		// A local, because -autofree does not free a call result in an
		// interpolation.
		joined := list.join(', ')
		values = '(${joined})'
	}

	// A local, because -autofree does not free a call result in an
	// interpolation.
	expr := e.expr.pstr(params)
	not := if e.not { 'NOT ' } else { '' }
	return '${expr} ${not}IN ${values}'
}

fn (e InPredicate) compile(mut c Compiler) !BoundExpr {
	// The capacity is known, because -autofree does not free the memory that
	// an array outgrows.
	mut rows := [][]BoundExpr{cap: e.values.len + 1}
	rows << e.expr.compile_fields(mut c)!
	for value in e.values {
		rows << value.compile_fields(mut c)!
	}

	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxiii
	c.set_row_types(mut rows)
	mut contains_agg := rows[0].any(it.contains_agg)
	for i in 1 .. rows.len {
		c.check_expr_comparison(rows[0], rows[i], true)!
		contains_agg = contains_agg || rows[i].any(it.contains_agg)
	}

	mut plan := ?&SubqueryPlan(none)
	mut hash := &InHash(unsafe { nil })
	if subquery := e.subquery {
		subquery_plan := plan_compared_subquery(mut c, subquery, mut rows[0], true)!
		contains_agg = contains_agg || subquery_plan.contains_agg
		plan = box_subquery_plan(subquery_plan)
		columns := subquery_plan.plan.columns()
		mut hashable := subquery_plan.query != unsafe { nil }
			&& c.conn.optimization_enabled(optimization_in_hash) && columns.len == rows[0].len
		for i, column in columns {
			hashable = hashable && i < rows[0].len && hash_comparable(rows[0][i].typ, column.typ)
		}
		if hashable {
			hash = &InHash{}
		}
	}

	// The args are the fields of the expression, then the fields of each
	// value. The op is empty for a subquery.
	fields := rows[0].len
	values := rows.len - 1
	args := flatten(mut rows)
	not := if e.not { 'NOT ' } else { '' }
	op := if plan == none { '${not}IN ${values}' } else { '' }
	// A local and assignments, and not a struct update of the call. -autofree
	// frees the result of the call after a struct update copies its fields.
	mut bound := bound_expr(op, new_type('BOOLEAN', 0, 0), args, InData{e.not, plan, fields, hash},
		eval_in)
	unsafe {
		bound.contains_agg = contains_agg
	}
	return bound
}

// InData is the BoundData of IN. fields is the degree of the expression
// (and of each value). hash is nil, unless vsql looks for the expression in a
// hash table of the rows of the subquery (see InHash).
struct InData {
	not    bool
	plan   ?&SubqueryPlan
	fields int
mut:
	hash &InHash
}

// InHash is a hash table of the rows of an IN subquery that vsql evaluates one
// time for each statement (see run_subquery). vsql makes it again for each
// statement (see statement_number). The expression then compares only with
// the rows that have its hash value (see decorrelated_hash), not with all of
// the rows. Equal values have the same hash value, and compare_rows checks
// each candidate. A row that has a NULL has no hash value. vsql compares it
// each time, because it can make the result UNKNOWN.
@[heap]
struct InHash {
mut:
	statement u64
	built     bool
	rows      [][]Value
	buckets   map[string][]int
	nulls     []int
	// refs is the number of InData that share the table. Only -autofree uses it.
	refs int
}

// build puts rows in the hash table.
fn (mut h InHash) build(conn &Connection, rows [][]Value) ! {
	h.statement = conn.statement_number
	h.built = true
	// -autofree does not free the array that an assignment to a field
	// replaces.
	$if autofree {
		for i in 0 .. h.rows.len {
			unsafe { h.rows[i].free() }
		}
		unsafe { h.rows.free() }
	}
	h.rows = rows
	h.buckets = map[string][]int{}
	h.nulls = []int{}
	for i, row in rows {
		hashed := decorrelated_hash(row)!
		if hashed.ok {
			h.buckets[hashed.hash] << i
		} else {
			h.nulls << i
		}
	}
}

// truth is the result of "expr = ANY" the rows of the subquery (see
// quantified_comparison), with the hash table.
fn (mut h InHash) truth(mut conn Connection, plan SubqueryPlan, data Row, expr []Value) !Truth {
	rows := run_subquery(mut conn, plan, data)!
	result := conn.subquery_results[plan.query] or { SubqueryResult{} }
	if result.varies {
		return quantified_comparison(conn, expr, .equal, false, row_values(plan, rows)!)
	}
	if !h.built || h.statement != conn.statement_number {
		// A local (see above).
		values := row_values(plan, rows)!
		h.build(conn, values)!
	}
	hashed := decorrelated_hash(expr)!
	key := hashed.hash
	if !hashed.ok {
		return quantified_comparison(conn, expr, .equal, false, h.rows)
	}

	conn.add_hash_probe()
	mut truth := Truth.is_false
	for i in h.buckets[key] or { []int{} } {
		truth = truth_or(truth, ComparisonOperator.equal.row_truth(compare_rows(conn,
			expr, h.rows[i])!))
		if truth == .is_true {
			return truth
		}
	}
	// A row that has a NULL is never equal (the NULL makes "=" UNKNOWN), but
	// it can make the result UNKNOWN.
	for i in h.nulls {
		truth = truth_or(truth, ComparisonOperator.equal.row_truth(compare_rows(conn,
			expr, h.rows[i])!))
	}

	return truth
}

fn eval_in(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as InData)
	expr := run_fields(mut conn, e.args[..d.fields], data, params)!

	// ISO/IEC 9075-2:2023, 8.4, <in predicate>, Syntax Rules, 2, 4 and
	// 5:
	//
	//   RVC IN (A, B, C) is RVC = ANY (VALUES A, B, C)
	//   RVC NOT IN IPV is NOT (RVC IN IPV)
	//   RVC IN IPV is RVC = ANY IPV
	//
	// So the result is TRUE if any value (or row) is equal, FALSE if
	// every one is not equal (or there are none) and otherwise UNKNOWN.
	//
	// The values are comparable (see check_row_comparison). Thus, it
	// stops at the first value that is equal, and does not evaluate the
	// remaining values of the list.
	mut result := Truth.is_false
	if subquery_plan := d.plan {
		if d.hash != unsafe { nil } {
			mut hash := d.hash
			result = hash.truth(mut conn, subquery_plan, data, expr)!
		} else {
			// A local, because -autofree does not free a call result that is an
			// argument.
			rows := subquery_rows(mut conn, subquery_plan, data)!
			result = quantified_comparison(conn, expr, .equal, false, rows)!
		}
	}
	for i := d.fields; i < e.args.len; i += d.fields {
		if result == .is_true {
			break
		}

		row := run_fields(mut conn, e.args[i..i + d.fields], data, params)!
		result = truth_or(result, ComparisonOperator.equal.row_truth(compare_rows(conn,
			expr, row)!))
	}
	if d.not {
		result = truth_not(result)
	}

	return result.value()
}

// in_predicate_part_2 is the remaining part of an <in predicate>: a subquery,
// or a list of values in parentheses. A value that is not a
// <value specification> needs F561.
//
// ISO/IEC 9075-2:2023, 8.4, <in predicate>, Conformance Rules, 1
fn (mut p Parser) in_predicate_part_2(left RowValueConstructorPredicand) !InPredicate {
	not := p.accept(token_not)
	p.expect(token_in)!
	if p.at_subquery(0) {
		mark := p.mark()
		if subquery := p.table_subquery() {
			return InPredicate{
				expr:     left
				not:      not
				subquery: p.new_subquery(subquery.body as QueryExpression)
			}
		} else {
			if err !is ParseUnhandled {
				return err
			}
		}
		p.reset(mark)
	}

	p.expect(token_operator_left_paren)!
	mut values := []RowValueConstructorPredicand{}
	first_operand := p.operand()!
	values << p.row_value_predicand(first_operand)!
	for p.accept(token_operator_comma) {
		next_operand := p.operand()!
		values << p.row_value_predicand(next_operand)!
	}
	p.expect(token_operator_right_paren)!
	if !all_value_specifications(values) {
		p.flag('F561')
	}

	return InPredicate{
		expr:   left
		not:    not
		values: values
	}
}
