// key_range.v uses the PRIMARY KEY or an index to read only the rows of a table
// that the WHERE clause can be true for.

module vsql

// A KeyCondition is a condition of the WHERE clause that compares a column of a
// key (the PRIMARY KEY or an index) with a value. The value is the same for
// each row, such as 10 in "id >= 10" (or "10 <= id"), or a column of a query
// that contains this query (see outer_key_value). The conditions decrease
// the number of rows that vsql reads. vsql still applies the WHERE clause to
// each of these rows, except for the parts that the range covers exactly (see
// covered_factors).
struct KeyCondition {
	// column is the position of the column in the key.
	column int
	// op is how the column compares with the value. It is never not_equal.
	op    ComparisonOperator
	value BoundExpr
	// text is how EXPLAIN shows the condition.
	text string
	// factor is the position of the part of the AND that has the condition.
	factor int
	// exact is true when vsql knows (before it reads rows) that the key can
	// use the value exactly (see is_exact_key_value).
	exact bool
	// values are the values of an IN list, such as "id IN (1, 2)". op is then
	// equal, and value is the first value. vsql reads a range for each value
	// (see KeyOperation.ranges).
	values []BoundExpr
	// subquery is true for "id IN (SELECT ...)". values then has only the
	// subquery, and vsql reads a range for each of its values (Q103-04).
	subquery bool
	// prefix is for a column that starts with value, such as "s LIKE 'ab%'" (see
	// prefix_condition). It is the code of the optimization that found value,
	// such as Q205-01. op is then greater_than_or_equal, and the range also ends
	// after the last key that starts with value. For other conditions it is
	// empty.
	prefix string
}

// KeyOperationChoice is the key operation that reads a table (if there is one).
// It also says whether vsql chose a scan instead of an index because reading
// the index would be more work (Q202-02).
struct KeyOperationChoice {
	operation             ?&KeyOperation
	scan_instead_of_index bool
	// key_union reads the rows of an OR with a key for each side, when there
	// is no operation (see key_union_operation).
	key_union ?&KeyUnionOperation
}

// read_operation is the operation that reads the table: the key operation, or
// else the key union. It is none when vsql reads all of the table.
fn (c KeyOperationChoice) read_operation() ?PlanOperation {
	if operation := c.operation {
		return operation
	}
	if operation := c.key_union {
		return operation
	}

	return none
}

// covered are the factors of the WHERE clause that the operation covers (see
// covered_factors). A key union covers none.
fn (c KeyOperationChoice) covered() []bool {
	if operation := c.operation {
		return operation.covered
	}

	return []
}

// add_scan_choice shows Q202-02 on the read of the table when the choice is a
// scan instead of an index. vsql reads a table with a correlation name, such
// as "t AS x", in a subplan (see add_correlation_plan). Then the code is on
// the step of that subplan, the same as the code of an index read.
fn (mut p Plan) add_scan_choice(choice KeyOperationChoice, correlation_name Identifier) {
	if !choice.scan_instead_of_index {
		return
	}
	if mut subplan := p.subplans[correlation_name.id()] {
		subplan.add_optimization(0, optimization_scan_instead_of_index)
		return
	}
	p.add_optimization(0, optimization_scan_instead_of_index)
}

// key_operation reads only the rows of a table that the WHERE clause can be
// true for (see best_key_operation). It knows which parts of the WHERE clause
// the range covers (see covered_factors).
//
// base_table is the stored table, and table is the table as the query names
// it. They are different when the query uses a correlation name, such as "t AS
// x (a, b)".
fn key_operation(body QuerySpecification, base_table Table, table Table, params map[string]Value, mut conn Connection) KeyOperationChoice {
	where := body.table_expression.where_clause or { return KeyOperationChoice{} }
	mut factors := and_factors(where)
	// A WHERE clause that is an OR is one factor (see key_or_condition).
	mut whole := &BooleanPrimary(unsafe { nil })
	if factors.len == 0 {
		whole = new_ref(BooleanPrimary(BooleanPredicand(where)))
		factors = [BooleanTest{
			expr: whole
		}]
	}
	// Only the memory of whole itself is freed, because its nodes belong to
	// body. The choice does not keep a factor (see KeyCondition).
	defer {
		$if autofree {
			if !isnil(whole) {
				unsafe { free(whole) }
			}
		}
	}
	keys := KeyChoice{
		primary_key: conn.optimization_enabled(optimization_primary_key_range)
		indexes:     conn.optimization_enabled(optimization_index_range)
	}
	// Locals, because -autofree does not free a call result (or a map literal)
	// that is an argument.
	no_tables := map[string]&Table{}
	from_names := from_clause_names(body.table_expression.from_clause)
	mut choice := best_key_operation(factors, base_table, table, no_tables, from_names,
		params, keys, mut conn)
	if conn.optimization_enabled(optimization_covered_conditions) {
		if mut operation := choice.operation {
			operation.covered = operation.covered_factors(factors)
		}
	}

	// An OR can use a different key for each of its sides (Q202-03), when
	// there is no key for all of the WHERE clause. A scan_instead_of_index
	// choice already has a key that reads more rows than a scan.
	if choice.operation == none && !choice.scan_instead_of_index {
		return KeyOperationChoice{
			key_union: key_union_operation(factors, base_table, table, from_names,
				params, keys, mut conn)
		}
	}

	return choice
}

// KeyChoice is which keys best_key_operation can use. A key that the query
// optimizations do not let it use is false (see Connection.optimization_enabled).
struct KeyChoice {
	primary_key bool
	indexes     bool
}

// best_key_operation reads only the rows of a table that the conditions in
// factors can be true for. It uses the PRIMARY KEY or the index that has the
// best key_score: the most leading columns that a condition compares with =
// (and then a range on the next column). If two scores are equal, it uses the
// PRIMARY KEY, then the index with the first name in alphabetical order. The
// result has no operation when no key has a condition on its first column, or
// when Q202-02 chose a scan instead of an index. In the second case,
// scan_instead_of_index is true, so the plan can show Q202-02 on the scan.
//
// The value that a condition compares a column with can use only the columns
// of value_tables. These are the other tables of a join (see JoinOperation),
// and their values come from the row that the join gives to KeyOperation.read.
// When from_names is not none, the value can also be a column of a query that
// contains this query (see outer_key_value).
fn best_key_operation(factors []BooleanTest, base_table Table, table Table, value_tables map[string]&Table, from_names ?[]string, params map[string]Value, keys KeyChoice, mut conn Connection) KeyOperationChoice {
	if factors.len == 0 {
		return KeyOperationChoice{}
	}

	mut best := ?&KeyOperation(none)
	mut best_score := 0
	// A local, because -autofree does not free a call result that is an
	// argument.
	key_columns := base_table.key_columns()
	if keys.primary_key && key_columns.len > 0 {
		conditions := key_conditions_of(factors, base_table, table, key_columns, value_tables,
			from_names, params, mut conn)
		best_score = key_score(conditions)
		if best_score > 0 {
			best = new_primary_key_operation(base_table, conditions, params, conn)
		}
	}

	if !keys.indexes {
		return KeyOperationChoice{ operation: best }
	}
	catalog := conn.catalog_for(base_table.name)
	// An index that vsql cannot read is not used (the statement then fails
	// when it reads the table).
	// A local, because -autofree does not free the array of a for-in over a
	// call.
	indexes := catalog.storage.table_indexes(base_table.id) or {
		drop_error(err)
		[]Index{}
	}
	for index in indexes {
		// A local, because -autofree does not free the result of map that is
		// an argument.
		index_names := index.columns.map(it.name)
		conditions := key_conditions_of(factors, base_table, table, index_names, value_tables,
			from_names, params, mut conn)
		score := key_score(conditions)
		if score > best_score {
			// The index replaces the operation that was the best, which has
			// no other owner.
			if old := best {
				free_key_operation(old)
			}
			best = new_index_operation(base_table, index, conditions, params, conn)
			best_score = score
		}
	}

	// An index reads each row two times (its entry and the row), but a scan
	// reads each row one time. When most of the rows are in the range, the
	// scan is less work. The rows are then not in the order of the index, but
	// an ORDER BY can still use the index of a scan (see use_key_order).
	if operation := best {
		if conn.optimization_enabled(optimization_scan_instead_of_index)
			&& key_reads_more_than_scan(operation) {
			free_key_operation(operation)
			return KeyOperationChoice{ scan_instead_of_index: true }
		}
	}

	return KeyOperationChoice{ operation: best }
}

// and_factors are the parts of a condition, when the condition is one or more
// conditions with AND between them. If the condition has an OR, there are no
// parts, because each row can be true for an OR.
fn and_factors(condition BooleanValueExpression) []BooleanTest {
	if _ := condition.expr {
		return []
	}

	// The last part of an AND is first. The list is reversed at the end,
	// because -autofree does not free the buffer that prepend() replaces.
	mut factors := []BooleanTest{}
	mut term := condition.term
	for {
		factors << term.factor
		next := term.term or { break }
		term = *next
	}
	factors.reverse_in_place()

	return factors
}

// key_conditions_of are the conditions (in factors) for the key_columns of
// base_table.
fn key_conditions_of(factors []BooleanTest, base_table Table, table Table, key_columns []string, value_tables map[string]&Table, from_names ?[]string, params map[string]Value, mut conn Connection) []KeyCondition {
	mut conditions := []KeyCondition{}
	for i, factor in factors {
		// A local, because -autofree does not free an array that a for loop
		// reads from a call (https://github.com/vlang/v/issues/34958).
		found := key_conditions(factor, base_table, table, key_columns, value_tables,
			from_names, params, mut conn)
		for condition in found {
			conditions << KeyCondition{
				...condition
				factor: i
			}
		}
	}

	return conditions
}

// key_score shows how well the conditions find rows with a key. The score is
// two for each leading column of the key that a condition compares with =. If
// the next column has a range, the score is one more. It is 0 when there is no
// condition for the first column. The key is in the order of the first column,
// so without that condition, the key cannot find the rows.
fn key_score(conditions []KeyCondition) int {
	mut score := 0
	for column := 0; conditions.any(it.column == column); column++ {
		if !conditions.any(it.column == column && it.op == .equal) {
			return score + 1
		}
		score += 2
	}

	return score
}

// key_conditions are the conditions of one part of an AND. BETWEEN is the same
// as two conditions. An OR in parentheses can be one condition (see
// key_or_condition).
fn key_conditions(test BooleanTest, base_table Table, table Table, key_columns []string, value_tables map[string]&Table, from_names ?[]string, params map[string]Value, mut conn Connection) []KeyCondition {
	if _ := test.value {
		return []
	}
	if test.inverse {
		return []
	}

	primary := *test.expr
	if primary is BooleanPredicand {
		if primary is BooleanValueExpression {
			if condition := key_or_condition(primary, base_table, table, key_columns,
				value_tables, from_names, params, mut conn)
			{
				return [condition]
			}
		} else if primary is NonparenthesizedValueExpressionPrimary {
			if condition := key_starts_with_condition(primary, base_table, table,
				key_columns, value_tables, params, mut conn)
			{
				return [condition]
			}
		}
		return []
	}
	predicate := primary as Predicate

	mut conditions := []KeyCondition{}
	match predicate {
		ComparisonPredicate {
			if predicate.op != .not_equal {
				if condition := key_condition(predicate.left, predicate.op, predicate.right,
					base_table, table, key_columns, value_tables, from_names, params, mut conn)
				{
					conditions << condition
				} else if condition := key_condition(predicate.right, predicate.op.reverse(),
					predicate.left, base_table, table, key_columns, value_tables, from_names, params, mut conn)
				{
					conditions << condition
				} else if condition := shifted_key_condition(predicate.left, predicate.op,
					predicate.right, base_table, table, key_columns, value_tables, from_names,
					params, mut conn)
				{
					conditions << condition
				} else if condition := shifted_key_condition(predicate.right, predicate.op.reverse(),
					predicate.left, base_table, table, key_columns, value_tables, from_names,
					params, mut conn)
				{
					conditions << condition
				}
			}
		}
		InPredicate {
			if condition := key_in_condition(predicate, base_table, table, key_columns,
				value_tables, from_names, params, mut conn)
			{
				conditions << condition
			}
		}
		BetweenPredicate {
			if !predicate.not && !predicate.symmetric {
				if condition := key_condition(predicate.expr, .greater_than_or_equal,
					predicate.left, base_table, table, key_columns, value_tables, from_names, params, mut conn)
				{
					conditions << condition
				}
				if condition := key_condition(predicate.expr, .less_than_or_equal, predicate.right,
					base_table, table, key_columns, value_tables, from_names, params, mut conn)
				{
					conditions << condition
				}
			}
		}
		CharacterLikePredicate {
			if condition := key_like_condition(predicate, base_table, table, key_columns,
				value_tables, params, mut conn)
			{
				conditions << condition
			}
		}
		else {}
	}

	return conditions
}

// BooleanPrimaryBox holds an expression, so that drop_boolean_primary can free
// it.
struct BooleanPrimaryBox {
	expr BooleanPrimary
}

// no_columns_table is the table of a key_condition that has no value_tables.
// It is one table for all of the calls, because the map of the compiler does
// not free the table that it points to.
const no_columns_table = &Table{}

// key_condition is "column op value", if column is one of key_columns (a column
// of the PRIMARY KEY or an index) and value does not depend on the row. The
// value can be an expression such as a literal, a parameter or "1 + 2". It
// cannot refer to a column (also an outer reference), except a column of
// value_tables. The types must be comparable. If they are not, the WHERE clause
// (or join condition) must raise the error, even if vsql reads no rows.
fn key_condition(column_side RowValueConstructorPredicand, op ComparisonOperator, value_side RowValueConstructorPredicand, base_table Table, table Table, key_columns []string, value_tables map[string]&Table, from_names ?[]string, params map[string]Value, mut conn Connection) ?KeyCondition {
	side := key_side(column_side, value_side, base_table, table, key_columns, value_tables,
		from_names, params, mut conn)?
	value := side.value
	column_type := side.column_type

	// A constant that the column cannot hold exactly (such as 1.5 for an
	// INTEGER), or that fails (such as 1 / 0), is never used for the range
	// (see key_range). So it does not make a condition, and the plan does not
	// read a range. NULL makes a range without rows.
	//
	// Only a value that vsql already has is checked: a literal or a value
	// that Q101-01 calculated (see fold), which are in data, and a parameter.
	// vsql does not calculate an expression now, because it can add a warning.
	if value.data is DeferredError {
		return none
	}
	if value.has_known_value() {
		v := value.eval(mut conn, Row{}, params) or { return no_value[KeyCondition](err) }
		if !v.is_null {
			// Only to find an error. A local, because -autofree does not free
			// a call result that is not used.
			bytes := key_value_bytes(mut conn, v, column_type) or { return none }
			_ = bytes
		}
	}

	// Locals, because -autofree does not free a call result in an
	// interpolation.
	column_side_text := column_side.pstr(params)
	value_side_text := value_side.pstr(side.params)
	return KeyCondition{
		column: side.column
		op:     op
		value:  value
		text:   '${column_side_text} ${op} ${value_side_text}'
		exact:  is_exact_key_value(mut conn, value, column_type, params)
	}
}

// A KeySide is the two sides of a key condition (see key_side).
struct KeySide {
	// column is the position of the column in the key.
	column      int
	column_type Type
	value       BoundExpr
	// params are the parameters for the text of the condition in EXPLAIN (see
	// Compiler.fold_params).
	params map[string]Value
}

// key_side is the column and the value of a key condition. It is none if the
// column is not in the key, or if vsql cannot compare the value with the key
// (see key_condition).
fn key_side(column_side RowValueConstructorPredicand, value_side RowValueConstructorPredicand, base_table Table, table Table, key_columns []string, value_tables map[string]&Table, from_names ?[]string, params map[string]Value, mut conn Connection) ?KeySide {
	// -autofree does not free column_text, which is only an argument of
	// new_column_identifier. There is no small example of this problem yet.
	column_text := column_side.pstr(params)
	defer {
		$if autofree {
			unsafe { column_text.free() }
		}
	}
	column := new_column_identifier(column_text) or { return no_value[KeySide](err) }
	if column.custom_id != '' || !column.is_column_of_table(conn, table) {
		return none
	}

	// The columns of table are the columns of base_table, in the same order.
	mut key_column := -1
	mut column_type := Type{}
	for i, name in key_columns {
		for j, c in base_table.columns {
			if c.name.sub_entity_name == name
				&& table.columns[j].name.sub_entity_name == column.sub_entity_name {
				key_column = i
				column_type = c.typ
			}
		}
	}
	if key_column < 0 {
		return none
	}

	// Remove the scopes of the queries that contain this query. Then a column
	// of a different query is an unknown column, not an outer reference.
	// The scopes go to a different location, and go back after (see
	// push_subquery_scope).
	scopes := conn.subquery_scopes.len
	// outer_key_value reads the scopes that this query moves away.
	subquery_scopes := conn.subquery_scopes.clone()
	moved := unsafe { malloc(int_max(scopes, 1) * int(sizeof(SubqueryScope))) }
	if scopes > 0 {
		unsafe { vmemcpy(moved, &conn.subquery_scopes[0], scopes * int(sizeof(SubqueryScope))) }
	}
	conn.cut_subquery_scopes(0)
	subquery_tables := conn.subquery_tables.clone()
	defer {
		conn.restore_subquery_scopes(0, moved, scopes)
		// -autofree does not free the old value of a field that an
		// assignment replaces.
		$if autofree {
			unsafe { conn.subquery_tables.free() }
		}
		conn.subquery_tables = subquery_tables
	}

	// With a table that has no columns, each column is an unknown column. If
	// not, the compiler accepts the column, and looks for it in the row only
	// when it evaluates the value.
	mut c := Compiler{
		conn:   conn
		params: params
		tables: if value_tables.len > 0 {
			value_tables
		} else {
			{
				'': no_columns_table
			}
		}
		clause: .where_clause
	}
	value := value_side.compile(mut c) or {
		drop_error(err)
		outer_key_value(value_side, from_names or { return none }, subquery_scopes,
			params, mut conn) or { return none }
	}
	if value.contains_agg || !is_key_comparable(column_type.typ, value.typ.typ) {
		return none
	}

	// The key has the collation of the column. A comparison with a different
	// collation, such as a COLLATE of the value or the SQL-session collation,
	// cannot use the key.
	//
	// ISO/IEC 9075-2:2023, 9.15, Collation determination, Syntax Rules, 4
	if !value.typ.collation.is_default() && !value.typ.collation.same_collation(column_type.collation) {
		return none
	}
	if column_type.typ.is_string() && !value.typ.collation.is_explicit()
		&& conn.session_collation != 0
		&& !conn.session_collation.same_collation(column_type.collation) {
		return none
	}

	// A copy with its own values, because text_params shares its values with c.
	// Thus, vsql frees only the map of text_params.
	text_params := c.fold_params()
	side_params := text_params.clone()
	unsafe { free_map(&text_params) }

	return KeySide{key_column, column_type, value, side_params}
}

// has_known_value is true for a constant that vsql already has the value of,
// when it makes the plan (see key_condition).
fn (e &BoundExpr) has_known_value() bool {
	return e.constant && !e.reads_box
		&& (e.data is Value || (e.op != fold_op && e.args.len == 0))
}

// shifted_key_condition is a key condition (see key_condition) for a column
// plus or minus a constant k, such as "5 + b = 1005". It is the same as "b = 1005
// - 5":
//
// - "column + k op value" and "k + column op value" are "column op value - k".
// - "column - k op value" is "column op value + k".
// - "k - column op value" is "column op' k - value", where op' is the reverse
//   of op.
//
// The column, k and the value must be integers, because then the two
// conditions are true for the same rows. For example, "b + 0.1 = 0.3" and
// "b = 0.3 - 0.1" can be different with an approximate number. The condition is
// never exact, so the WHERE clause always checks it again (see
// covered_factors). If "value - k" fails (such as when it is too large),
// key_range does not use the condition.
fn shifted_key_condition(column_side RowValueConstructorPredicand, op ComparisonOperator, value_side RowValueConstructorPredicand, base_table Table, table Table, key_columns []string, value_tables map[string]&Table, from_names ?[]string, params map[string]Value, mut conn Connection) ?KeyCondition {
	if column_side !is CommonValueExpression {
		return none
	}
	value := value_term(value_side, mut conn)?
	sum := column_side as CommonValueExpression
	if sum !is NumericValueExpression {
		return none
	}
	expr := sum as NumericValueExpression
	// The operator of a numeric value expression is + or - (a term has * and
	// /).
	left := expr.n or { return none }
	right := NumericValueExpression{
		term: expr.term
	}

	mut column := CommonValueExpression(*left)
	mut shifted_op := op
	mut shifted := NumericValueExpression{}
	if is_integer_constant(right, params, mut conn) {
		// The plan owns the nodes (see Connection.plan_ref).
		minuend := NumericValueExpression{
			term: value
		}
		shifted = NumericValueExpression{
			n:    conn.plan_ref(minuend)
			op:   if expr.op == '+' { '-' } else { '+' }
			term: parenthesized_term(right, mut conn)
		}
	} else if is_integer_constant(*left, params, mut conn) {
		column = right
		if expr.op == '+' {
			minuend := NumericValueExpression{
				term: value
			}
			shifted = NumericValueExpression{
				n:    conn.plan_ref(minuend)
				op:   '-'
				term: parenthesized_term(*left, mut conn)
			}
		} else {
			minuend := NumericValueExpression{
				term: parenthesized_term(*left, mut conn)
			}
			shifted = NumericValueExpression{
				n:    conn.plan_ref(minuend)
				op:   '-'
				term: value
			}
			shifted_op = op.reverse()
		}
	} else {
		return none
	}

	condition := key_condition(column, shifted_op, CommonValueExpression(shifted),
		base_table, table, key_columns, value_tables, from_names, params, mut conn)?
	integers := [SQLType.is_smallint, .is_integer, .is_bigint]
	if condition.value.typ.typ !in integers {
		return none
	}
	for c in base_table.columns {
		if c.name.sub_entity_name == key_columns[condition.column] && c.typ.typ !in integers {
			return none
		}
	}

	return KeyCondition{
		...condition
		text:  '${column_side.pstr(params)} ${op} ${value_side.pstr(params)}'
		exact: false
	}
}

// is_integer_constant is true when e is an integer that does not use a column,
// such as a literal or a parameter.
fn is_integer_constant(e NumericValueExpression, params map[string]Value, mut conn Connection) bool {
	mut c := Compiler{
		conn:   conn
		params: params
		tables: {
			'': no_columns_table
		}
		clause: .where_clause
	}
	compiled := e.compile(mut c) or { return ignored(err, false) }

	return compiled.constant && !compiled.contains_agg
		&& compiled.typ.typ in [.is_smallint, .is_integer, .is_bigint]
}

// value_term is the value of a comparison as a term of a numeric value
// expression, or none if it is not a value (such as a row).
fn value_term(e RowValueConstructorPredicand, mut conn Connection) ?Term {
	match e {
		CommonValueExpression {
			return parenthesized_term(e, mut conn)
		}
		BooleanPredicand {
			if e is NonparenthesizedValueExpressionPrimary {
				return Term{
					factor: ValueExpressionPrimary(e)
				}
			}
		}
		ExplicitRowValueConstructor {}
	}

	return none
}

// parenthesized_term is e in parentheses, as a term of a numeric value
// expression. The plan owns its node (see Connection.plan_ref).
fn parenthesized_term(e CommonValueExpression, mut conn Connection) Term {
	return Term{
		factor: ValueExpressionPrimary(ParenthesizedValueExpression{conn.plan_ref(ValueExpression(e))})
	}
}

// key_in_condition is "column IN (value, ...)" when each value makes a key
// condition with = (see key_condition). It is not for NOT IN. The range of each
// value is read (see KeyOperation.ranges). The condition is never exact, so the
// WHERE clause always checks it again (see covered_factors).
//
// It is also "column IN (SELECT ...)" when the subquery has no outer reference
// (Q103-04). Then the subquery is the value, and it is evaluated one time for
// each statement (see run_subquery).
fn key_in_condition(predicate InPredicate, base_table Table, table Table, key_columns []string, value_tables map[string]&Table, from_names ?[]string, params map[string]Value, mut conn Connection) ?KeyCondition {
	if predicate.not {
		return none
	}
	if subquery := predicate.subquery {
		if !conn.optimization_enabled(optimization_in_key_range) {
			return none
		}
		value := RowValueConstructorPredicand(BooleanPredicand(NonparenthesizedValueExpressionPrimary(subquery)))
		condition := key_condition(predicate.expr, .equal, value, base_table, table,
			key_columns, value_tables, none, params, mut conn)?
		data := condition.value.data
		if data !is ScalarSubqueryData || (data as ScalarSubqueryData).plan.query == unsafe { nil } {
			return none
		}

		// Not a struct update, because -autofree does not free the text that
		// it replaces.
		return KeyCondition{
			column:   condition.column
			op:       condition.op
			value:    condition.value
			text:     predicate.pstr(params)
			factor:   condition.factor
			// A copy, because -autofree frees both value and values.
			values:   [own_value(condition.value)]
			subquery: true
		}
	}
	// There is always a value, because the parser needs one. A reference,
	// because -autofree frees the value of
	// "x := a[i] or { ... }", and predicate owns the value.
	first_value := unsafe { &predicate.values[0] }
	first := key_condition(predicate.expr, .equal, *first_value, base_table,
		table, key_columns, value_tables, from_names, params, mut conn)?
	// Copies, because -autofree frees first and each condition.
	mut values := [own_value(first.value)]
	for value in predicate.values[1..] {
		condition := key_condition(predicate.expr, .equal, value, base_table, table,
			key_columns, value_tables, from_names, params, mut conn)?
		values << own_value(condition.value)
	}

	return KeyCondition{
		column:   first.column
		op:       first.op
		value:    first.value
		text:     predicate.pstr(params)
		factor:   first.factor
		values:   values
		subquery: first.subquery
	}
}

// key_or_condition is an OR of conditions that each compare the same column of
// the key with = (or an IN list), such as "id = 5 OR id = 500". It is the same
// as an IN list of all of the values (see key_in_condition). Thus vsql reads a
// range for each value. The condition is never exact, so the WHERE clause
// always checks it again.
fn key_or_condition(e BooleanValueExpression, base_table Table, table Table, key_columns []string, value_tables map[string]&Table, from_names ?[]string, params map[string]Value, mut conn Connection) ?KeyCondition {
	if e.expr == none {
		return none
	}

	// e.term is the last part of the OR, and e.expr has the other parts.
	mut sides := []KeyCondition{}
	mut next := e
	for {
		if next.term.term != none {
			return none
		}
		conditions := key_conditions(next.term.factor, base_table, table, key_columns,
			value_tables, from_names, params, mut conn)
		if conditions.len != 1 || conditions[0].op != .equal {
			return none
		}
		sides.prepend(conditions[0])
		next = *(next.expr or { break })
	}

	mut values := []BoundExpr{}
	for side in sides {
		if side.column != sides[0].column {
			return none
		}
		// Each value, because -autofree does not free the array that "<<" adds.
		if side.values.len > 0 {
			for value in side.values {
				values << value
			}
		} else {
			values << side.value
		}
	}

	return KeyCondition{
		...sides[0]
		value:  values[0]
		text:   e.pstr(params)
		exact:  false
		values: values
	}
}

// outer_key_value is the value of a key condition that is a column of a query
// that contains this query (an outer reference). An example is t.id in the
// subquery of "SELECT (SELECT COUNT(*) FROM x WHERE x.t_id = t.id) FROM t". The
// subquery runs again for each row of t, and each time, t.id has one value.
// Thus, vsql can read only the rows of x that have that value.
//
// The value can also be an expression of outer references, such as
// LOWER(t.name). Each column of the value must be an outer reference that is
// qualified. Its qualifier must not be the name of a table of this query
// (from_names). If it is, the column can be a column of a different table of
// this query. An example is m.id in "FROM x JOIN m ON ... WHERE x.t_id = m.id",
// when a query that contains it also has a table m. The value also cannot have
// a subquery, because the outer references of a subquery are not checked.
fn outer_key_value(value_side RowValueConstructorPredicand, from_names []string, scopes []SubqueryScope, params map[string]Value, mut conn Connection) ?BoundExpr {
	if scopes.len == 0 {
		return none
	}
	// The connection borrows the scopes (the caller moved its own scopes
	// aside, see key_condition). They are pushed as bytes, and cut after
	// without a free (see cut_subquery_scopes). An assignment would clone each
	// scope, and nothing would free the clones.
	unsafe { conn.subquery_scopes.push_many(scopes.data, scopes.len) }
	conn.clear_outer_keys()
	defer {
		conn.free_added_aggregates(scopes)
		conn.free_added_outer_keys()
		conn.cut_subquery_scopes(0)
	}
	mut c := Compiler{
		conn:   conn
		params: params
		tables: {
			'': no_columns_table
		}
		clause: .key_condition
	}
	value := value_side.compile(mut c) or { return no_value[BoundExpr](err) }
	for column in c.outer_columns {
		if column.entity_name == '' || column.entity_name in from_names {
			return none
		}
	}

	return value
}

// clear_outer_keys gives each scope a new, empty list of outer keys. The scopes
// are borrowed (see outer_key_value), so the owner keeps its own lists. It does
// not free them, because add_outer_key would free a list that the owner uses.
@[manualfree]
fn (mut conn Connection) clear_outer_keys() {
	for i in 0 .. conn.subquery_scopes.len {
		empty := []OuterKey{}
		unsafe {
			vmemcpy(&conn.subquery_scopes[i].outer_keys, &empty, int(sizeof([]OuterKey)))
		}
	}
}

// free_added_outer_keys frees the outer keys that a compile added to borrowed
// scopes (see clear_outer_keys).
@[manualfree]
fn (mut conn Connection) free_added_outer_keys() {
	for i in 0 .. conn.subquery_scopes.len {
		unsafe { free_outer_keys(&conn.subquery_scopes[i].outer_keys) }
	}
}

// from_clause_names are the names of the tables of a FROM clause (their
// correlation names, or the names of the tables). It is none when a table has
// neither, such as a derived table without a correlation name.
fn from_clause_names(from_clause TableReference) ?[]string {
	match from_clause {
		QualifiedJoin {
			mut names := from_clause_names(from_clause.left_table)?
			names << from_clause_names(from_clause.right_table)?
			return names
		}
		TablePrimary {
			if from_clause.correlation.name.sub_entity_name != '' {
				return [from_clause.correlation.name.sub_entity_name]
			}
			body := from_clause.body
			if body is Identifier {
				return [body.entity_name]
			}
			return none
		}
	}
}

// is_exact_key_value is true when key_range always uses the value, and a
// comparison of the keys gives the same result as a comparison of the values.
// This is true only for a constant integer that the column (also an integer)
// can hold. A constant has the same value when vsql reads the rows, and does
// not raise an error. vsql compares integers exactly, as 64-bit integers. It
// can round values of other types (such as a BIGINT compared with a DOUBLE
// PRECISION), and their keys can compare differently from their values (such
// as with trailing spaces).
fn is_exact_key_value(mut conn Connection, value BoundExpr, typ Type, params map[string]Value) bool {
	integers := [SQLType.is_smallint, .is_integer, .is_bigint]
	if !value.constant || typ.typ !in integers || value.typ.typ !in integers {
		return false
	}

	// A parameter does not need its value: its type and if it is NULL are in
	// the key of a kept plan (see PlanCache). Only an integer that is wider
	// than the column needs the value.
	if value.parameter != '' && !value.null_parameter
		&& integer_width(value.typ.typ) <= integer_width(typ.typ) {
		return true
	}

	// NULL is not exact, because it is not equal to itself.
	v := value.eval(mut conn, Row{}, params) or { return ignored(err, false) }
	exact_cast(mut conn, v, typ) or { return ignored(err, false) }

	return true
}

// is_key_comparable is true when vsql can compare a value of type b with a
// column of type a (see compare).
fn is_key_comparable(a SQLType, b SQLType) bool {
	if a.is_datetime() && b.is_datetime() {
		return datetime_fields(a) == datetime_fields(b)
	}

	return comparable_types(a, b)
}

// reverse is the operator when the two sides change positions. For example,
// "10 < id" becomes "id > 10".
fn (op ComparisonOperator) reverse() ComparisonOperator {
	return match op {
		.less_than { .greater_than }
		.greater_than { .less_than }
		.less_than_or_equal { .greater_than_or_equal }
		.greater_than_or_equal { .less_than_or_equal }
		else { op }
	}
}

// A KeyOperation reads the rows of a table that are in a range of the PRIMARY
// KEY (or an index). The conditions give the range.
struct KeyOperation {
	table Table
	// index is none for the PRIMARY KEY.
	index      ?Index
	conditions []KeyCondition
	params     map[string]Value
mut:
	conn &Connection
	// key_operation sets covered (see covered_factors).
	covered []bool
	// needed tells if vsql reads each column of the table. If it is empty, vsql
	// reads all of them (see Plan.read_only_needed_columns).
	needed []bool
	// ids are the ids of the columns of the table (see Table.column_keys). vsql
	// makes them one time, not for each row.
	ids &RowKeys = empty_row_keys
	// stats are counted when the step runs, see StepStats.
	stats StepStats
	// ends is true when vsql reads only the first and the last rows of the
	// key, for MIN and MAX (see use_min_max_key).
	ends bool
	// reverse is true when vsql reads the key in reverse order (see
	// use_key_order).
	reverse bool
	// last_key is the key of the last object that read_from read (see
	// read_from).
	last_key []u8
}

fn (o &KeyOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &KeyOperation) connection() &Connection {
	return o.conn
}

fn new_primary_key_operation(table Table, conditions []KeyCondition, params map[string]Value, conn &Connection) &KeyOperation {
	return &KeyOperation{table, none, conditions, params, conn, [], [], table.column_keys(), StepStats{}, false, false, []}
}

fn new_index_operation(table Table, index Index, conditions []KeyCondition, params map[string]Value, conn &Connection) &KeyOperation {
	return &KeyOperation{table, index, conditions, params, conn, [], [], table.column_keys(), StepStats{}, false, false, []}
}

fn (o &KeyOperation) str() string {
	key := if index := o.index { 'INDEX ${index.name} ON' } else { 'PRIMARY KEY' }

	columns := '${key} ${o.table.name} (${key_operation_columns(o.table, true)})'
	if o.conditions.len == 0 {
		return columns
	}

	return '${columns} RANGE ${o.conditions.map(it.text).join(' AND ')}'
}

// covered_factors are true for each factor (a part of the AND that has
// conditions) that is true for each row that the operation reads. Thus the
// WHERE clause does not have to examine these factors again. A factor is
// covered when each of its conditions (BETWEEN has two) is exact, and key_range
// uses it for the range as follows:
//
// - A condition compares each column before its column in the key with =.
//   key_range uses the last = of each column.
// - The condition is the last = of its column, or a bound (>, >=, < or <=) of
//   the first column that no condition compares with =.
//
// A bound of > or < is covered too, because key_range leaves out the keys that
// are equal to it.
fn (o &KeyOperation) covered_factors(factors []BooleanTest) []bool {
	key_len := if index := o.index { index.columns.len } else { o.table.primary_key.len }
	mut used := []bool{len: o.conditions.len}
	for column in 0 .. key_len {
		mut equal := -1
		for i, condition in o.conditions {
			if condition.column == column && condition.op == .equal {
				equal = i
			}
		}

		if equal >= 0 {
			if !o.conditions[equal].exact {
				break
			}
			used[equal] = true
			continue
		}

		for i, condition in o.conditions {
			used[i] = used[i] || (condition.column == column && condition.exact
				&& condition.op in [.greater_than, .greater_than_or_equal, .less_than,
					.less_than_or_equal])
		}
		break
	}

	mut covered := []bool{len: factors.len}
	for i, factor in factors {
		mut count := 0
		mut all_used := true
		for j, condition in o.conditions {
			if condition.factor == i {
				count++
				all_used = all_used && used[j]
			}
		}
		covered[i] = all_used && count == key_conditions_len(factor)
	}

	return covered
}

// key_conditions_len is the number of conditions that key_conditions has for a
// factor, when all of the factor is a condition of the key. It is two for
// BETWEEN, and one for all other conditions. It is manualfree for the same
// reason as key_conditions.
fn key_conditions_len(test BooleanTest) int {
	primary := *test.expr
	predicate := match primary {
		Predicate { primary }
		else { return 1 }
	}

	return if predicate is BetweenPredicate { 2 } else { 1 }
}

fn (o &KeyOperation) columns() Columns {
	return key_operation_columns(o.table, false)
}

fn (mut o KeyOperation) execute(_ []Row) ![]Row {
	return o.read(Row{})
}

// read is the same as execute, but the values of the conditions can use the
// columns of row (see best_key_operation).
//
// With an index, the rows are in the order of the index. An entry is visible
// when the version of the row that it is for is visible. Thus the row has a
// visible version. read skips the entries that are not visible, because the
// visible version of the row has a different entry (or no entry).
fn (mut o KeyOperation) read(row Row) ![]Row {
	return o.read_from(row, []u8{}, 0)!
}

// read_from is read, but it starts after the key after_key (if it is not
// empty) and reads at most max_rows rows (all of them if it is 0). It sets
// last_key to the key of the last object that it read, which is the after_key
// of the next call. Thus, a caller that stops before it has read every row can
// continue from there, such as for a FETCH FIRST (see Plan.execute_key).
fn (mut o KeyOperation) read_from(row Row, after_key []u8, max_rows int) ![]Row {
	mut key_columns := []KeyColumn{}
	mut prefix := row_key_prefix(o.table.id)
	if index := o.index {
		// -autofree does not free the old value of the assignment.
		$if autofree {
			unsafe { prefix.free() }
		}
		prefix = index_entry_prefix(index.id)
		for column in index.columns {
			// A local, because -autofree does not free a call result that is
			// only read.
			table_column := o.table.column(column.name)!
			key_columns << KeyColumn{
				typ:      table_column.typ
				nullable: true
				desc:     column.desc
			}
		}
	} else {
		for name in o.table.primary_key {
			table_column := o.table.column(name)!
			key_columns << KeyColumn{
				typ: table_column.typ
			}
		}
	}
	// The first key after after_key is after_key with a zero byte after it,
	// since no key is after_key itself. In reverse order, the keys before
	// after_key are next, so there the bound is after_key itself (exclusive).
	mut after := []u8{}
	if after_key.len > 0 {
		after = after_key.clone()
		if !o.reverse {
			after << u8(0)
		}
	}
	mut catalog := o.conn.catalog_for(o.table.name)
	if o.ends {
		return o.read_ends(mut catalog, prefix, key_columns)
	}
	mut rows := []Row{}
	o.last_key = []u8{}
	mut ranges := o.ranges(row, prefix, key_columns)
	if o.reverse {
		ranges.reverse_in_place()
	}
	for range in ranges {
		// The ranges are in order, so the ones before after_key have no rows.
		// In reverse order, the ones after it have no rows.
		mut min := range.min.clone()
		mut max := range.max.clone()
		if after.len > 0 {
			if o.reverse {
				if compare_bytes(range.max, after) > 0 {
					max = after.clone()
				}
			} else if compare_bytes(range.min, after) < 0 {
				min = after.clone()
			}
		}
		index := o.index or {
			rows << o.read_rows(mut catalog, min, max, false, o.reverse, max_rows - rows.len)!
			if max_rows > 0 && rows.len >= max_rows {
				return rows
			}
			continue
		}

		mut entries := catalog.storage.btree.new_scan_iterator(min, max, o.reverse)
		for {
			entry := entries.next() or { break }
			// In reverse order, the first object can be the one after_key is
			// after (see after).
			if o.reverse && after.len > 0 && entry.key == after {
				continue
			}
			catalog.storage.rows_read++
			if !catalog.storage.is_visible(entry.tid, entry.xid) {
				continue
			}

			// A function, because -autofree does not free the locals of a loop
			// when the function returns from inside the loop.
			entry_rows := o.read_index_entry(mut catalog, index, entry.key)!
			rows << entry_rows
			o.last_key = entry.key
			if max_rows > 0 && rows.len >= max_rows {
				return rows
			}
		}
		if err := entries.err {
			return err
		}
	}

	return rows
}

// read_index_entry reads the row of the index entry with the key entry_key
// (see read_from).
fn (mut o KeyOperation) read_index_entry(mut catalog CatalogConnection, index Index, entry_key []u8) ![]Row {
	mut key := row_key_prefix(o.table.id)
	// A local, because -autofree does not free an array that is a call result
	// and is appended.
	row_id := index.entry_row_id(o.table, entry_key)!
	key << row_id
	return o.read_rows(mut catalog, key, key, true, false, 0)!
}

// A KeyRange is the first key to read, and the key after the last key (see
// key_range).
struct KeyRange {
	min []u8
	max []u8
}

// ranges are the ranges of keys that read reads, in the order of the key.
// Without an IN list (see key_in_condition), it is the one range of the
// conditions.
//
// With an IN list, it is a range for each value of the first IN list of a
// column that has no other condition with =. A NULL value has no range,
// because a comparison with NULL is never true. Two values can have the same
// range (such as a value that is in the list two times, or an IN list of a
// column after a column with a range). Then vsql reads the range one time. If
// the key cannot use a value exactly (see key_value_bytes), or the value
// fails, vsql reads the one range of the other conditions. The WHERE clause
// always checks the IN list again (see key_in_condition), so the rows are the
// same.
//
// The other IN lists are not used for the ranges.
fn (mut o KeyOperation) ranges(row Row, prefix []u8, key_columns []KeyColumn) []KeyRange {
	mut conditions := []KeyCondition{}
	mut list := ?KeyCondition(none)
	for condition in o.conditions {
		if condition.values.len == 0 {
			conditions << condition
		} else if list == none && !o.conditions.any(it.column == condition.column
			&& it.op == .equal && it.values.len == 0) {
			list = condition
		}
	}

	in_list := list or {
		range := key_range(mut o.conn, o.params, row, prefix, key_columns, conditions) or {
			return []
		}
		return [range]
	}

	values := o.in_values(in_list, row) or {
		return o.single_range(row, prefix, key_columns, conditions)
	}
	mut seen := map[string]bool{}
	mut ranges := []KeyRange{}
	for value in values {
		v := value.eval(mut o.conn, row, o.params) or {
			drop_error(err)
			return o.single_range(row, prefix, key_columns, conditions)
		}
		if v.is_null {
			continue
		}
		key_value_bytes(mut o.conn, v, key_columns[in_list.column].typ) or {
			return o.single_range(row, prefix, key_columns, conditions)
		}

		mut with_value := conditions.clone()
		with_value << KeyCondition{
			...in_list
			value:  value
			values: []
		}
		range := key_range(mut o.conn, o.params, row, prefix, key_columns, with_value) or {
			continue
		}
		// A local, because -autofree does not free a call result that is a
		// map key.
		min := range.min.bytestr()
		if min !in seen {
			seen[min] = true
			ranges << range
		}
	}
	ranges.sort_with_compare(fn (a &KeyRange, b &KeyRange) int {
		return compare_bytes(a.min, b.min)
	})

	return ranges
}

// in_values are the values of an IN list. For an IN subquery (Q103-04), they
// are the values of its rows. It is none when the subquery fails.
fn (mut o KeyOperation) in_values(in_list KeyCondition, row Row) ?[]BoundExpr {
	if !in_list.subquery {
		return in_list.values
	}

	plan := (in_list.value.data as ScalarSubqueryData).plan
	rows := subquery_values(mut o.conn, plan, row) or { return no_value[[]BoundExpr](err) }

	return rows.map(BoundExpr{
		eval_fn:      eval_value
		data:         it
		typ:          it.typ
		contains_agg: false
		constant:     true
	})
}

// single_range is the one range of conditions (without the IN lists), see
// ranges.
fn (mut o KeyOperation) single_range(row Row, prefix []u8, key_columns []KeyColumn, conditions []KeyCondition) []KeyRange {
	range := key_range(mut o.conn, o.params, row, prefix, key_columns, conditions) or {
		return []
	}

	return [range]
}

// read_batch is one batch of the rows after the key after (see read_from). It
// leaves the step of the key also when the read fails.
fn (mut o KeyOperation) read_batch(after []u8, max_rows int) ![]Row {
	previous := o.conn.enter_step(o.step_stats())
	defer {
		o.conn.leave_step(previous)
	}

	return o.read_from(Row{}, after, max_rows)
}

// read_rows are the visible rows from min to max. They include max only when
// include_max is true. If reverse is true, they are from max to min. It reads
// at most max_rows rows (all of them if it is 0), and sets last_key to the last
// object that it read.
fn (mut o KeyOperation) read_rows(mut catalog CatalogConnection, min []u8, max []u8, include_max bool, reverse bool, max_rows int) ![]Row {
	mut rows := []Row{}
	mut iter := catalog.storage.btree.new_scan_iterator(min, max, reverse)
	for {
		object := iter.next() or { break }
		if !include_max && object.key == max {
			// A reverse iterator returns max first.
			if reverse {
				continue
			}
			break
		}
		o.last_key = object.key
		catalog.storage.rows_read++
		if catalog.storage.is_visible(object.tid, object.xid) {
			mut row := new_row_from_bytes_needed(o.table, o.ids, o.needed, object.value,
				object.tid)
			catalog.storage.resolve_row(mut row)!
			rows << row
			if max_rows > 0 && rows.len >= max_rows {
				break
			}
		}
	}
	if err := iter.err {
		return err
	}

	return rows
}

// key_operation_columns are the columns of a table that a KeyOperation reads.
// EXPLAIN (pretty) shows only the names of the columns, without the table,
// because the full names make the output too long.
fn key_operation_columns(table Table, pretty bool) Columns {
	mut columns := []Column{}
	// A local, because -autofree does not free the array of a call result
	// that a loop reads (https://github.com/vlang/v/issues/34958).
	result_columns := table.result_columns()
	for column in result_columns {
		columns << Column{
			name:     if pretty {
				Identifier{
					sub_entity_name: column.name.sub_entity_name
				}
			} else {
				column.name
			}
			typ:      column.typ
			not_null: column.not_null
		}
	}

	return columns
}

// A KeyColumn is how a key encodes a column. The value of a nullable column (of
// an index) starts with the byte 1 (0 is NULL). Each bit of a desc column is
// inverted (see Index.entry_key).
struct KeyColumn {
	typ      Type
	nullable bool
	desc     bool
}

// add_part adds the start of the key of the column to key, for a value that
// write_key_value encoded (or an empty value, for the first value that is not
// NULL). It adds to key, because -autofree does not free an array on the right
// of <<.
// part is the start of the key of the column, for a value that write_key_value
// encoded (or an empty value, for the first value that is not NULL).
fn (c KeyColumn) part(value []u8) []u8 {
	// The capacity, because -autofree does not free the buffer that the list
	// outgrows.
	mut part := []u8{cap: value.len + 1}
	c.add_part(mut part, value)
	return part
}

fn (c KeyColumn) add_part(mut key []u8, value []u8) {
	start := key.len
	if c.nullable {
		key << u8(1)
	}
	key << value
	if c.desc {
		for i in start .. key.len {
			key[i] = ~key[i]
		}
	}
}

// key_range is the first key to read, and the key after the last key, of the
// keys that start with prefix. vsql does not read the key after the last key
// (from next_key). That key can be the key of a row, such as the next INTEGER
// of a PRIMARY KEY. (An index entry is always longer, because it ends with the
// row ID.)
//
// Each column of the key that a condition compares with = adds its value to
// the start of each key in the range. The first column that has no = can have
// a lower bound and an upper bound. A bound of ">" or "<" does not include the
// keys that start with its value. The range can still include rows that the
// conditions are not true for (such as a value that rounds to the bound).
// Thus vsql still applies the WHERE clause, except for the parts that
// covered_factors says the range covers. A column with a lower or
// upper bound never includes NULL, because a comparison with NULL is never
// true.
//
// The values of the conditions can use the columns of row. The result is none
// when one of the values is NULL. Then no row can be true for that condition,
// so vsql does not have to read rows.
fn key_range(mut conn Connection, params map[string]Value, row Row, prefix []u8, columns []KeyColumn, conditions []KeyCondition) ?KeyRange {
	mut key := prefix.clone()
	mut min := []u8{}
	mut max := []u8{}
	for i, column in columns {
		mut equal := []u8{}
		mut lower := []u8{}
		mut upper := []u8{}
		// lower_open and upper_open are true for a bound of ">" or "<", which
		// does not include its value.
		mut lower_open := false
		mut upper_open := false
		for condition in conditions {
			if condition.column != i {
				continue
			}

			value := condition.value.eval(mut conn, row, params) or {
				drop_error(err)
				continue
			}
			if value.is_null {
				// -autofree does not free key, min and max when the result
				// is none.
				$if autofree {
					unsafe {
						key.free()
						min.free()
						max.free()
					}
				}
				return none
			}
			// The keys that start with a prefix are from the prefix to the
			// last key that starts with it. The bounds of the other conditions
			// can make this range smaller.
			if condition.prefix != '' {
				start := key_prefix_bytes(value, column.typ)
				if start.len == 0 {
					continue
				}
				if compare_bytes(start, lower) > 0 {
					lower = start.clone()
					lower_open = false
				}
				if upper.len == 0 || compare_bytes(start, upper) < 0 {
					upper = start.clone()
					upper_open = false
				}
				continue
			}
			encoded := key_value_bytes(mut conn, value, column.typ) or { continue }
			match condition.op {
				// -autofree does not free the old value of an assignment.
				.equal {
					$if autofree {
						unsafe { equal.free() }
					}
					equal = encoded.clone()
				}
				.greater_than, .greater_than_or_equal {
					open := condition.op == .greater_than
					cmp := if lower.len == 0 { 1 } else { compare_bytes(encoded, lower) }
					if cmp > 0 || (cmp == 0 && open) {
						lower = encoded.clone()
						lower_open = open
					}
				}
				else {
					open := condition.op == .less_than
					cmp := if upper.len == 0 { -1 } else { compare_bytes(encoded, upper) }
					if cmp < 0 || (cmp == 0 && open) {
						upper = encoded.clone()
						upper_open = open
					}
				}
			}

			// -autofree does not free a result that "or { continue }"
			// unwraps.
			$if autofree {
				unsafe { encoded.free() }
			}
		}

		if min.len > 0 {
			continue
		}

		if equal.len > 0 {
			column.add_part(mut key, equal)
			continue
		}

		if lower.len == 0 && upper.len == 0 {
			min = key.clone()
			max = next_key(key)
			continue
		}

		// A DESC column has the largest values first. The range starts after
		// the keys of an open first bound, and it ends before the keys of an
		// open last bound. An empty bound has no value, so it is never open.
		first, first_open := if column.desc { upper, upper_open } else { lower, lower_open }
		last, last_open := if column.desc { lower, lower_open } else { upper, upper_open }
		min = key.clone()
		column.add_part(mut min, first)
		if first_open {
			min = next_key(min)
		}
		max = key.clone()
		column.add_part(mut max, last)
		if !last_open {
			max = next_key(max)
		}
	}

	if min.len > 0 {
		// -autofree does not free key when the result has other values.
		$if autofree {
			unsafe { key.free() }
		}
		return KeyRange{min, max}
	}

	return KeyRange{key, next_key(key)}
}

// key_value_bytes is the value, encoded as the key encodes the column (see
// write_key_value). If the column cannot hold the value exactly, such as 1.5
// for an INTEGER or a number that is too large, the result is none. Then
// key_range ignores the condition, and the WHERE clause still selects the rows
// to return.
fn key_value_bytes(mut conn Connection, value Value, typ Type) ?[]u8 {
	stored := exact_cast(mut conn, value, typ) or { return no_value[[]u8](err) }
	mut buf := new_empty_bytes()
	write_key_value(mut buf, stored, typ)

	return buf.bytes()
}

// exact_cast is the value as the type of the column, or an error if the column
// cannot hold the value exactly.
fn exact_cast(mut conn Connection, value Value, typ Type) !Value {
	stored := cast(mut conn, value, typ)!
	if compare(conn, stored, value)! != .is_equal {
		return error('${value.str()} is not exactly a ${typ}')
	}

	return stored
}

// next_key is the first key after all of the keys that start with key. Each key
// starts with the prefix of its kind of object (such as "R"), so a key is never
// all 0xff bytes.
fn next_key(key []u8) []u8 {
	mut end := key.len - 1
	for key[end] == 255 {
		end--
	}

	mut next := key[..end + 1].clone()
	next[end]++

	return next
}
