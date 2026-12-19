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
}

// key_operation reads only the rows of a table that the WHERE clause can be
// true for (see best_key_operation). It knows which parts of the WHERE clause
// the range covers (see covered_factors).
//
// base_table is the stored table, and table is the table as the query names
// it. They are different when the query uses a correlation name, such as "t AS
// x (a, b)".
fn key_operation(body QuerySpecification, base_table Table, table Table, params map[string]Value, mut conn Connection) ?&KeyOperation {
	where := body.table_expression.where_clause or { return none }
	factors := and_factors(where)
	// Locals, because -autofree does not free a call result or a map literal
	// that is an argument.
	value_tables := map[string]&Table{}
	from_names := from_clause_names(body.table_expression.from_clause)
	mut operation := best_key_operation(factors, base_table, table, value_tables, from_names,
		params, mut conn) or { return none }
	operation.covered = operation.covered_factors(factors)

	return operation
}

// best_key_operation reads only the rows of a table that the conditions in
// factors can be true for. It uses the PRIMARY KEY or the index that has the
// best key_score: the most leading columns that a condition compares with =
// (and then a range on the next column). If two scores are equal, it uses the
// PRIMARY KEY, then the index with the first name in alphabetical order. The
// result is none when no key has a condition on its first column.
//
// The value that a condition compares a column with can use only the columns
// of value_tables. These are the other tables of a join (see JoinOperation),
// and their values come from the row that the join gives to KeyOperation.read.
// When from_names is not none, the value can also be a column of a query that
// contains this query (see outer_key_value).
fn best_key_operation(factors []BooleanTest, base_table Table, table Table, value_tables map[string]&Table, from_names ?[]string, params map[string]Value, mut conn Connection) ?&KeyOperation {
	if factors.len == 0 {
		return none
	}

	mut best := ?&KeyOperation(none)
	mut best_score := 0
	if base_table.has_key_columns() {
		// The key columns are the PRIMARY KEY (see has_key_columns), so vsql
		// does not copy them.
		key_columns := base_table.primary_key
		conditions := key_conditions_of(factors, base_table, table, key_columns, value_tables,
			from_names, params, mut conn)
		best_score = key_score(conditions)
		if best_score > 0 {
			best = new_primary_key_operation(base_table, conditions, params, conn)
		}
	}

	catalog := conn.catalog_for(base_table.name)
	// A local, because -autofree does not free an array that a for loop
	// reads from a call (https://github.com/vlang/v/issues/34958).
	indexes := catalog.storage.table_indexes(base_table.id)
	for index in indexes {
		// A local with copies of the names, because -autofree does not free
		// the result of map() that is an argument.
		mut column_names := []string{cap: index.columns.len}
		for i in 0 .. index.columns.len {
			column_names << index.columns[i].name.clone()
		}
		conditions := key_conditions_of(factors, base_table, table, column_names, value_tables,
			from_names, params, mut conn)
		score := key_score(conditions)
		if score > best_score {
			// The index replaces the operation that was the best, which has
			// no other owner.
			if old := best {
				old_operation := PlanOperation(old)
				free_operation(&old_operation)
			}
			best = new_index_operation(base_table, index, conditions, params, conn)
			best_score = score
		}
	}

	return best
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
// as two conditions.
//
// It is manualfree, and the predicate is a copy, because -autofree frees the
// predicate of the statement (there is no small example of the problem yet).
fn key_conditions(test BooleanTest, base_table Table, table Table, key_columns []string, value_tables map[string]&Table, from_names ?[]string, params map[string]Value, mut conn Connection) []KeyCondition {
	if _ := test.value {
		return []
	}
	if test.inverse {
		return []
	}

	primary := own_copy(test.expr)
	// The function frees the copy, because -autofree thinks that predicate
	// (below) is the copy.
	defer {
		$if autofree {
			$if !vsql_arena ? {
				drop_boolean_primary(&primary)
			}
		}
	}
	predicate := match primary {
		Predicate { primary }
		else { return [] }
	}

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
				}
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
		else {}
	}

	return conditions
}

// drop_boolean_primary frees the expression at e, but not e. owned is a copy
// that the function owns, so -autofree frees it at the end.
fn drop_boolean_primary(e &BooleanPrimary) {
	owned := BooleanPrimaryBox{unsafe { *e }}
	_ = owned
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
	// -autofree does not free column_text, which is only an argument of
	// new_column_identifier. There is no small example of this problem yet.
	column_text := column_side.pstr(params)
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe { column_text.free() }
			}
		}
	}
	column := new_column_identifier(column_text) or { return none }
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
	// of a different query is an unknown column, not an outer reference. The
	// scopes go to a different location, and go back after (see
	// push_subquery_scope).
	scopes := conn.subquery_scopes.len
	// outer_key_value reads the scopes that this query moves away.
	subquery_scopes := conn.subquery_scopes.clone()
	moved := unsafe { C.malloc(uint(if scopes > 0 { scopes } else { 1 }) * sizeof(SubqueryScope)) }
	if scopes > 0 {
		unsafe { vmemcpy(moved, &conn.subquery_scopes[0], scopes * int(sizeof(SubqueryScope))) }
	}
	conn.cut_subquery_scopes(0)
	// The data that goes back on the connection must stay after the statement
	// ends (see arena_pause).
	h := arena_pause()
	subquery_tables := conn.subquery_tables.clone()
	arena_resume(h)
	defer {
		conn.restore_subquery_scopes(0, moved, scopes)
		dh := arena_pause()
		// -autofree does not free the old value of a field that an
		// assignment replaces.
		$if autofree {
			$if !vsql_arena ? {
				unsafe { conn.subquery_tables.free() }
			}
		}
		conn.subquery_tables = subquery_tables
		arena_resume(dh)
	}

	// With a table that has no columns, each column is an unknown column. If
	// not, the compiler accepts the column, and looks for it in the row only
	// when it evaluates the value.
	mut c := Compiler{
		conn:                   conn
		params:                 params
		tables:                 if value_tables.len > 0 {
			value_tables
		} else {
			{
				'': no_columns_table
			}
		}
		next_value_not_allowed: 'WHERE'
	}
	value := value_side.compile(mut c) or {
		outer_key_value(value_side, from_names or { return none }, subquery_scopes,
			params, mut conn) or { return none }
	}
	if value.contains_agg || !is_key_comparable(column_type.typ, value.typ.typ) {
		return none
	}

	return KeyCondition{
		column: key_column
		op:     op
		value:  value
		text:   '${column_side.pstr(params)} ${op} ${value_side.pstr(params)}'
		exact:  is_exact_key_value(mut conn, value, column_type, params)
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
	defer {
		conn.cut_subquery_scopes(0)
	}
	// The map of the compiler does not free the table, so the defer does.
	no_columns := &Table{}
	defer {
		$if autofree {
			$if !vsql_arena ? {
				free_table(no_columns)
			}
		}
	}
	mut c := Compiler{
		conn:                   conn
		params:                 params
		tables:                 {
			'': no_columns
		}
		next_value_not_allowed: 'WHERE'
		restricted:             'a key condition'
	}
	value := value_side.compile(mut c) or { return none }
	for column in c.outer_columns {
		if column.entity_name == '' || column.entity_name in from_names {
			return none
		}
	}

	return value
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
	v := value.eval(mut conn, Row{}, params) or {
		unsafe { free_error(err) }
		return false
	}
	exact_cast(mut conn, v, typ) or {
		unsafe { free_error(err) }
		return false
	}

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
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &KeyOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn new_primary_key_operation(table Table, conditions []KeyCondition, params map[string]Value, conn &Connection) &KeyOperation {
	return &KeyOperation{table, none, conditions, params, conn, [], StepStats{}}
}

fn new_index_operation(table Table, index Index, conditions []KeyCondition, params map[string]Value, conn &Connection) &KeyOperation {
	return &KeyOperation{table, index, conditions, params, conn, [], StepStats{}}
}

fn (o &KeyOperation) str() string {
	key := if index := o.index { 'INDEX ${index.name} ON' } else { 'PRIMARY KEY' }

	columns := '${key} ${o.table.name} (${key_operation_columns(o.table, true)})'
	if o.conditions.len == 0 {
		return columns
	}

	// A local, because -autofree does not free a call result in an
	// interpolation.
	joined := join_strings(o.conditions.map(it.text), ' AND ')
	return '${columns} RANGE ${joined}'
}

// covered_factors are true for each factor (a part of the AND that has
// conditions) that is true for each row that the operation reads. Thus the
// WHERE clause does not have to examine these factors again. A factor is
// covered when each of its conditions (BETWEEN has two) is exact, and key_range
// uses it for the range as follows:
//
// - A condition compares each column before its column in the key with =.
//   key_range uses the last = of each column.
// - The condition is the last = of its column, or a >= or <= of the first
//   column that no condition compares with =.
//
// A condition with > or < is never covered, because the range includes the
// bound.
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
				&& condition.op in [.greater_than_or_equal, .less_than_or_equal])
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
	mut key_columns := []KeyColumn{}
	mut prefix := row_key_prefix(o.table.id)
	if index := o.index {
		// -autofree does not free the old value of the assignment.
		$if autofree {
			$if !vsql_arena ? {
				unsafe { prefix.free() }
			}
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
	range := key_range(mut o.conn, o.params, row, prefix, key_columns, o.conditions) or {
		return []
	}
	// -autofree does not free a result that an or block unwraps.
	defer {
		$if autofree {
			$if !vsql_arena ? {
				unsafe {
					range.min.free()
					range.max.free()
				}
			}
		}
	}

	mut catalog := o.conn.catalog_for(o.table.name)
	index := o.index or { return o.read_rows(mut catalog, range.min, range.max, false) }

	mut rows := []Row{}
	mut entries := catalog.storage.btree.new_range_iterator(range.min, range.max)
	for {
		entry := entries.next() or { break }
		if !catalog.storage.is_visible(entry.tid, entry.xid) {
			continue
		}

		mut key := row_key_prefix(o.table.id)
		// A local, because -autofree does not free an array that is a call
		// result and is appended.
		row_id := index.entry_row_id(o.table, entry.key)!
		key << row_id
		rows << o.read_rows(mut catalog, key, key, true)!
	}
	if err := entries.err {
		return err
	}

	return rows
}

// read_rows are the visible rows from min to max. They include max only when
// include_max is true.
fn (o &KeyOperation) read_rows(mut catalog CatalogConnection, min []u8, max []u8, include_max bool) ![]Row {
	mut rows := []Row{}
	ids := o.table.column_keys()
	mut iter := catalog.storage.btree.new_range_iterator(min, max)
	for {
		object := iter.next() or { break }
		if !include_max && object.key == max {
			break
		}
		if catalog.storage.is_visible(object.tid, object.xid) {
			mut row := new_row_from_bytes_with_ids(o.table, ids, object.value, object.tid)
			catalog.storage.resolve_row(mut row)!
			rows << row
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

// add_bound adds the part of the first key (if is_min is true) or the last
// key of a range to key. A DESC column has the largest values first.
fn (c KeyColumn) add_bound(mut key []u8, lower []u8, upper []u8, is_min bool) {
	if c.desc == is_min {
		c.add_part(mut key, upper)
	} else {
		c.add_part(mut key, lower)
	}
}

// KeyRange is the result of key_range. It is a struct, because -autofree does
// not free the values of a multiple return.
struct KeyRange {
	min []u8
	max []u8
}

// key_range is the first key to read, and the key after the last key, of the
// keys that start with prefix. vsql does not read the key after the last key
// (from next_key). That key can be the key of a row, such as the next INTEGER
// of a PRIMARY KEY. (An index entry is always longer, because it ends with the
// row ID.)
//
// Each column of the key that a condition compares with = adds its value to
// the start of each key in the range. The first column that has no = can have
// a lower bound and an upper bound. The range can include rows that the
// conditions are not true for (such as the row with a value that is equal to
// the bound of "<"). Thus vsql still applies the WHERE clause, except for the
// parts that covered_factors says the range covers. A column with a lower or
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
		for condition in conditions {
			if condition.column != i {
				continue
			}

			value := condition.value.eval(mut conn, row, params) or { continue }
			if value.is_null {
				// -autofree does not free key, min and max when the result
				// is none.
				$if autofree {
					$if !vsql_arena ? {
						unsafe {
							key.free()
							min.free()
							max.free()
						}
					}
				}
				return none
			}
			encoded := key_value_bytes(mut conn, value, column.typ) or { continue }
			match condition.op {
				// -autofree does not free the old value of an assignment.
				.equal {
					unsafe { equal.free() }
					equal = encoded.clone()
				}
				.greater_than, .greater_than_or_equal {
					if lower.len == 0 || compare_bytes(encoded, lower) > 0 {
						unsafe { lower.free() }
						lower = encoded.clone()
					}
				}
				else {
					if upper.len == 0 || compare_bytes(encoded, upper) < 0 {
						unsafe { upper.free() }
						upper = encoded.clone()
					}
				}
			}

			// -autofree does not free a result that "or { continue }"
			// unwraps.
			$if autofree {
				$if !vsql_arena ? {
					unsafe { encoded.free() }
				}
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

		min = key.clone()
		column.add_bound(mut min, lower, upper, true)
		mut last := key.clone()
		column.add_bound(mut last, lower, upper, false)
		max = next_key(last)
		unsafe { last.free() }
	}

	if min.len > 0 {
		// -autofree does not free key when the result has other values.
		unsafe { key.free() }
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
	stored := exact_cast(mut conn, value, typ) or { return none }
	mut buf := new_empty_bytes()
	write_key_value(mut buf, stored, typ.typ)

	return buf.bytes()
}

// exact_cast is the value as the type of the column, or an error if the column
// cannot hold the value exactly.
fn exact_cast(mut conn Connection, value Value, typ Type) !Value {
	stored := cast(mut conn, '', value, typ)!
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
