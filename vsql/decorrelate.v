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
mut:
	plan      &Plan
	statement u64
	built     bool
	failed    bool
	keys      map[string][][]Value
}

// decorrelate returns the EXISTS as a DecorrelatedExists, or an error if it is
// not one. The subquery can only have:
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
					if !is_simple_operand(item.expr.pstr(map[string]Value{})) {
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
	collected_columns := c.conn.collected.columns.clone()

	// The tables of the subquery. It is planned without the scopes of the
	// queries that contain it, so that it cannot refer to them.
	scopes := c.conn.keep_scopes(0)
	defer {
		c.conn.subquery_scopes = scopes
	}
	from_only := QuerySpecification{
		exprs:            AsteriskExpr(true)
		table_expression: c.conn.plan_ref(TableExpression{
			from_clause: table_expression.from_clause
		})
	}
	_, inner_tables := create_basic_plan(from_only, c.params, mut c.conn, true, Correlation{})!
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
	if uncorrelated.len > 0 {
		mut term := BooleanTerm{
			factor: uncorrelated[0]
		}
		for factor in uncorrelated[1..] {
			term = BooleanTerm{
				term:   c.conn.plan_ref(term)
				factor: factor
			}
		}
		where_clause = BooleanValueExpression{
			term: term
		}
	}
	uncorrelated_body := QuerySpecification{
		exprs:            AsteriskExpr(true)
		table_expression: c.conn.plan_ref(TableExpression{
			from_clause:  table_expression.from_clause
			where_clause: where_clause
		})
	}
	plan_id, tables := create_basic_plan(uncorrelated_body, c.params, mut c.conn, true,
		Correlation{})!
	plan := c.conn.plan(plan_id)

	mut inner_compiler := Compiler{
		conn:   c.conn
		params: c.params
		tables: tables
	}
	mut inner := []BoundExpr{}
	for side in inner_sides {
		inner << side.compile(mut inner_compiler)!
	}
	if c.conn.collected.active {
		for id, _ in c.conn.collected.columns {
			if id !in collected_columns && id !in c.conn.collected.outer {
				c.conn.collected.subquery[id] = true
			}
		}
	}
	c.conn.subquery_scopes = scopes
	mut outer := []BoundExpr{}
	for side in outer_sides {
		outer << side.compile(mut c)!
	}
	for i, value in inner {
		if !hash_comparable(value.typ, outer[i].typ) {
			return not_decorrelated()
		}
	}

	// The op is empty, because it has a subquery.
	return BoundExpr{
		eval_fn:      eval_decorrelated_exists
		data:         DecorrelatedExistsData{
			subquery: c.conn.box_subquery_plan(subquery)
			d:        c.conn.own(&DecorrelatedExists{
				inner: inner
				outer: outer
				plan:  plan
			})
		}
		typ:          new_type('BOOLEAN', 0, 0)
		contains_agg: false
	}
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
		return new_boolean_value(run_subquery(mut conn, ed.subquery, data)!.len > 0)
	}

	exists := d.exists(mut conn, data, params) or {
		if d.failed {
			return new_boolean_value(run_subquery(mut conn, ed.subquery, data)!.len > 0)
		}
		return err
	}

	return new_boolean_value(exists)
}

// not_decorrelated is the error of decorrelate for a subquery that it cannot
// decorrelate. The subquery is then evaluated for each row.
fn not_decorrelated() IError {
	return error('the subquery is not decorrelated')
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
	text := operand.pstr(map[string]Value{})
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
	column := new_column_identifier(text) or { return false }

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
	d.keys = map[string][][]Value{}
	d.statement = conn.statement_number
	rows := d.plan.execute_subquery(mut conn)!
	for row in rows {
		mut values := []Value{cap: d.inner.len}
		for i in 0 .. d.inner.len {
			values << d.inner[i].eval(mut conn, row, params)!
		}
		hash, ok := decorrelated_hash(values) or {
			d.failed = true
			return
		}
		if ok {
			mut bucket := d.keys[hash] or { [][]Value{} }
			bucket << values
			d.keys[hash] = bucket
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
	hash, ok := decorrelated_hash(values) or {
		d.failed = true
		return error('cannot hash')
	}
	if !ok {
		return false
	}
	conn.add_hash_probe()
	for candidate in d.keys[hash] or { return false } {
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
fn decorrelated_hash(values []Value) !(string, bool) {
	mut parts := []string{cap: values.len}
	for value in values {
		part, ok := join_hash_value(value)!
		if !ok {
			return '', false
		}
		parts << part
	}

	return parts.join('\x00'), true
}
