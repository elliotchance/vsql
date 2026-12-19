// decorrelate.v evaluates some correlated EXISTS subqueries only one time for
// each statement, instead of one time for each row of the query that contains
// them.

module vsql

// A DecorrelatedExists is "EXISTS (SELECT ... FROM t WHERE t.a = outer.x AND
// ...)" where each reference to the containing query is in an equality with a
// column of the subquery. vsql reads the rows of the subquery without those
// equalities one time for each statement (see statement_number). It keeps the
// values of the columns of t in a hash table. Each row of the containing
// query then finds its values in the hash table. Equal values have the same
// hash value (see join_hash_value), and compare checks each candidate, so the
// result is the same as the subquery.
struct DecorrelatedExists {
	inner []BoundExpr
	outer []BoundExpr
	// plan is owned by the statement (see Connection.own_subquery_plan), as for
	// a SubqueryPlan. So the expression is plain data that -autofree can clone.
	plan &Plan
mut:
	statement u64
	built     bool
	failed    bool
	keys      map[string][][]Value
}

// decorrelate returns the EXISTS as a DecorrelatedExists, or none if it is
// not one. It is none, and not an error, because V never frees an IError
// (https://github.com/vlang/v/issues/33843). The subquery can only have:
//
// - A select list that is * or only columns and literals, because vsql does
//   not evaluate it.
// - No GROUP BY, HAVING, aggregate function, ORDER BY, OFFSET or FETCH FIRST.
// - A WHERE that is only an AND of comparisons. A comparison of a column of the
//   containing query must be "=" with a column of the subquery. Each other
//   comparison has only columns of the subquery and literals. Thus, vsql does
//   not evaluate an expression that can raise an error, which the subquery
//   possibly does not evaluate (AND does not evaluate its right side after
//   FALSE).
fn (e ExistsPredicate) decorrelate(mut c Compiler, subquery SubqueryPlan) !BoundExpr {
	if subquery.contains_agg || c.conn.flagging
		|| !c.conn.optimization_enabled(optimization_decorrelated_exists) {
		return not_decorrelated()
	}
	for operation in subquery.plan.operations {
		if operation is GroupOperation {
			return not_decorrelated()
		}
	}

	query := *e.subquery.query
	if query.order.len > 0 || query.fetch != none || query.offset != none
		|| query.with_list.len > 0 {
		return not_decorrelated()
	}
	spec := query.body
	if spec !is QuerySpecification {
		return not_decorrelated()
	}
	body := spec as QuerySpecification
	table_expression := *body.table_expression
	if body.without_from || body.offset != none || body.fetch != none
		|| table_expression.group_clause.len > 0 || table_expression.having_clause != none {
		return not_decorrelated()
	}
	match body.exprs {
		AsteriskExpr {}
		[]SelectSublist {
			for item in body.exprs {
				if item is DerivedColumn {
					// A local, because -autofree does not free a call result that
					// is an argument.
					item_text := item.expr.pstr(no_params)
					if !is_simple_operand(item_text) {
						return not_decorrelated()
					}
				} else {
					return not_decorrelated()
				}
			}
		}
	}
	where := table_expression.where_clause or { return not_decorrelated() }
	factors := and_factors(where)
	if factors.len == 0 {
		return not_decorrelated()
	}

	// The columns that the subquery collects are not columns of the queries
	// that contain it (see Subquery.plan).
	collected_columns := c.conn.collected_columns.clone()

	// The tables of the subquery. It is planned without the scopes of the
	// queries that contain it, so that it cannot refer to them.
	mut scopes := c.conn.take_subquery_scopes()
	mut restored := false
	defer {
		if !restored {
			c.conn.put_subquery_scopes(mut scopes)
		}
	}
	from_only := QuerySpecification{
		exprs:            AsteriskExpr(true)
		table_expression: &TableExpression{
			from_clause: table_expression.from_clause
		}
	}
	// The table expression shares its values with the statement, so only its
	// own memory is freed. The plan of from_only is not kept.
	defer {
		$if autofree {
			unsafe { free(from_only.table_expression) }
		}
	}
	// The plan owns the tables (see Plan.tables), so it must live until the end.
	inner_plan, inner_tables := create_basic_plan(from_only, c.params, mut c.conn, true,
		Correlation{})!
	_ = inner_plan
	// The plan owns the tables, but -autofree never frees a local map
	// (https://github.com/vlang/v/issues/33839).
	defer {
		$if autofree {
			unsafe { free_map(&inner_tables) }
		}
	}
	for name, _ in inner_tables {
		if name in c.tables {
			return not_decorrelated()
		}
	}

	mut uncorrelated := []BooleanTest{}
	mut inner_sides := []RowValueConstructorPredicand{}
	mut outer_sides := []RowValueConstructorPredicand{}
	for factor in factors {
		if _ := factor.value {
			return not_decorrelated()
		}
		if factor.inverse {
			return not_decorrelated()
		}
		primary := *factor.expr
		if primary !is Predicate {
			return not_decorrelated()
		}
		predicate := primary as Predicate
		if predicate !is ComparisonPredicate {
			return not_decorrelated()
		}
		comparison := predicate as ComparisonPredicate
		left := operand_side(c, comparison.left, inner_tables) or { return not_decorrelated() }
		right := operand_side(c, comparison.right, inner_tables) or { return not_decorrelated() }
		if left != .outer && right != .outer {
			uncorrelated << factor
			continue
		}
		if comparison.op != .equal {
			return not_decorrelated()
		}
		if left == .inner && right == .outer {
			inner_sides << comparison.left
			outer_sides << comparison.right
		} else if left == .outer && right == .inner {
			inner_sides << comparison.right
			outer_sides << comparison.left
		} else {
			return not_decorrelated()
		}
	}
	if outer_sides.len == 0 {
		return not_decorrelated()
	}

	// The subquery without the equalities with the containing query.
	mut where_clause := ?BooleanValueExpression(none)
	// terms are freed at the end, as uncorrelated_body.table_expression.
	mut terms := []&BooleanTerm{}
	defer {
		$if autofree {
			for i in 0 .. terms.len {
				unsafe { free(terms[i]) }
			}
			unsafe { terms.free() }
		}
	}
	if uncorrelated.len > 0 {
		mut term := BooleanTerm{
			factor: uncorrelated[0]
		}
		terms = []&BooleanTerm{cap: uncorrelated.len}
		for factor in uncorrelated[1..] {
			box := &BooleanTerm{
				...term
			}
			terms << box
			term = BooleanTerm{
				term:   box
				factor: factor
			}
		}
		where_clause = BooleanValueExpression{
			term: term
		}
	}
	uncorrelated_body := QuerySpecification{
		exprs:            AsteriskExpr(true)
		table_expression: &TableExpression{
			from_clause:  table_expression.from_clause
			where_clause: where_clause
		}
	}
	// Like from_only, only the memory of the table expression is freed.
	defer {
		$if autofree {
			unsafe { free(uncorrelated_body.table_expression) }
		}
	}
	plan, tables := uncorrelated_plan(uncorrelated_body, c.params, mut c.conn)!
	// The plan owns the tables, but -autofree never frees a local map
	// (https://github.com/vlang/v/issues/33839).
	defer {
		$if autofree {
			unsafe { free_map(&tables) }
		}
	}

	mut inner_compiler := Compiler{
		conn:   c.conn
		params: c.params
		tables: tables
	}
	mut inner := []BoundExpr{}
	for side in inner_sides {
		inner << side.compile(mut inner_compiler)!
	}
	if c.conn.collect_columns {
		for id, _ in c.conn.collected_columns {
			if id !in collected_columns && id !in c.conn.outer_columns {
				c.conn.subquery_columns[id] = true
			}
		}
	}
	c.conn.put_subquery_scopes(mut scopes)
	restored = true
	mut outer := []BoundExpr{}
	for side in outer_sides {
		outer << side.compile(mut c)!
	}
	for i, value in inner {
		if !hash_comparable(value.typ, outer[i].typ) {
			return not_decorrelated()
		}
	}

	// The uncorrelated plan owns d (see Plan.decorrelated_exists), so that
	// vsql frees it with the plan. The expression borrows it.
	mut owner := unsafe { plan }
	owner.decorrelated_exists = &DecorrelatedExists{
		inner: inner
		outer: outer
		plan:  plan
	}

	// The op is empty, because it has a subquery.
	return BoundExpr{
		eval_fn:      eval_decorrelated_exists
		data:         DecorrelatedExistsData{
			subquery: box_subquery_plan(subquery)
			d:        owner.decorrelated_exists
		}
		typ:          new_type('BOOLEAN', 0, 0)
		contains_agg: false
	}
}

// uncorrelated_plan plans body, the subquery without the equalities with the
// containing query, on the heap. The statement owns the plan (see
// Connection.own_subquery_plan). It is @[manualfree], because -autofree must
// not free the plan that moves to the heap.
@[manualfree]
fn uncorrelated_plan(body QuerySpecification, params map[string]Value, mut conn Connection) !(&Plan, map[string]&Table) {
	basic_plan, tables := create_basic_plan(body, params, mut conn, true, Correlation{})!
	plan := heap_plan(basic_plan)
	conn.own_subquery_plan(plan)

	return plan, tables
}

// DecorrelatedExistsData is the BoundData of a DecorrelatedExists. subquery
// is the subquery that vsql evaluates for each row when it cannot hash a
// value. The expression owns d, and changes it when it builds the hash table.
struct DecorrelatedExistsData {
	subquery &SubqueryPlan
mut:
	d &DecorrelatedExists
}

fn eval_decorrelated_exists(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	mut ed := unsafe { &(e.data as DecorrelatedExistsData) }
	mut d := ed.d
	if !d.failed && d.statement != conn.statement_number {
		d.build(mut conn, params)!
	}
	if d.failed {
		return new_boolean_value(subquery_has_rows(mut conn, ed.subquery, data)!)
	}

	exists := d.exists(mut conn, data, params) or {
		if d.failed {
			drop_error(err)
			return new_boolean_value(subquery_has_rows(mut conn, ed.subquery, data)!)
		}
		return err
	}

	return new_boolean_value(exists)
}

// OperandSide is which query an operand of a comparison in a decorrelated
// subquery refers to.
enum OperandSide {
	literal
	inner
	outer
}

// operand_side is the side of a column or literal, or none for a different
// expression (or a column of a query that contains the containing query).
fn operand_side(c Compiler, operand RowValueConstructorPredicand, inner_tables map[string]&Table) ?OperandSide {
	text := operand.pstr(no_params)
	if !is_simple_operand(text) {
		return none
	}
	column := new_column_identifier(text) or { return OperandSide.literal }
	if is_literal_text(text) {
		return .literal
	}
	if column.is_column_of(c.conn, inner_tables, Identifier{}) {
		return .inner
	}
	if column.is_column_of(c.conn, c.tables, c.context) {
		return .outer
	}

	return none
}

// is_simple_operand is true for a column, or a literal number, string or
// BOOLEAN. They cannot raise an error.
fn is_simple_operand(text string) bool {
	if is_literal_text(text) {
		return true
	}
	column := new_column_identifier(text) or { return ignored(err, false) }

	return column.sub_entity_name != '' && column.custom_id == ''
		&& !text.contains_any('()+-*/|?:') && !text.contains(' ')
}

fn is_literal_text(text string) bool {
	if text.len >= 2 && text[0] == `'` && text[text.len - 1] == `'` {
		return true
	}
	if text in ['TRUE', 'FALSE', 'NULL'] {
		return true
	}
	mut digits := 0
	for i, ch in text {
		if ch.is_digit() {
			digits++
		} else if !(ch == `.` || (ch == `-` && i == 0) || ch == `E` || ch == `e`
			|| ((ch == `+` || ch == `-`) && i > 0 && text[i - 1] in [`E`, `e`])) {
			return false
		}
	}

	return digits > 0
}

// build reads the rows of the subquery (without the equalities) and makes
// the hash table of their values. If vsql cannot hash a value, it evaluates
// the subquery for each row instead (failed).
fn (mut d DecorrelatedExists) build(mut conn Connection, params map[string]Value) ! {
	// The hash table of the previous statement is freed first, because an
	// assignment to a field through a reference does not free the old map.
	drop_map(mut d.keys)
	d.keys = map[string][][]Value{}
	d.statement = conn.statement_number
	rows := d.plan.execute_subquery(mut conn)!
	for row in rows {
		mut values := []Value{cap: d.inner.len}
		for i in 0 .. d.inner.len {
			values << d.inner[i].eval(mut conn, row, params)!
		}
		hash := decorrelated_hash(values) or {
			drop_error(err)
			d.failed = true
			return
		}
		if hash.ok {
			// A pointer to the bucket, because a copy of it (and of its
			// values) is never freed.
			if hash.hash !in d.keys {
				d.keys[hash.hash] = [][]Value{}
			}
			mut bucket := unsafe { &d.keys[hash.hash] }
			bucket << values
		}
	}
}

// exists is true if a row of the subquery has values equal to the values of
// the row of the containing query.
fn (mut d DecorrelatedExists) exists(mut conn Connection, data Row, params map[string]Value) !bool {
	mut values := []Value{cap: d.outer.len}
	for i in 0 .. d.outer.len {
		values << d.outer[i].eval(mut conn, data, params)!
	}
	hash := decorrelated_hash(values) or {
		drop_error(err)
		d.failed = true
		return error('cannot hash')
	}
	if !hash.ok {
		return false
	}
	conn.add_hash_probe()
	for candidate in d.keys[hash.hash] or { return false } {
		mut equal := true
		for i, value in values {
			if compare(conn, value, candidate[i])! != .is_equal {
				equal = false
				break
			}
		}
		if equal {
			return true
		}
	}

	return false
}

// decorrelated_hash is the hash value of values. It is not ok when a value is
// NULL, which is never equal.
//
// It returns a HashValue, and not a string and a bool, because -autofree does
// not free the values of a multi-return.
fn decorrelated_hash(values []Value) !HashValue {
	mut parts := []string{cap: values.len}
	for i in 0 .. values.len {
		part := join_hash_value(values[i])!
		if !part.ok {
			return HashValue{}
		}
		parts << part.hash.clone()
	}

	return HashValue{parts.join('\x00'), true}
}

// not_decorrelated is the error of decorrelate for a subquery that it cannot
// decorrelate. The subquery is then evaluated for each row.
fn not_decorrelated() IError {
	return error('the subquery is not decorrelated')
}
