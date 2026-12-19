module vsql

// The concept is in ISO/IEC 9075-1:2023, 4.9.2, Determinism and constraints.

// A Compiler compiles the expressions of a statement into functions that
// calculate their values for a row (see BoundExpr). Its fields are the
// state of the part of the statement that it compiles now.
struct Compiler {
	tables map[string]&Table
	params map[string]Value @[required]
mut:
	// folds are the values of the constant expressions that it calculated
	// (see fold), so that EXPLAIN can show a value instead of its expression
	// (see keep_fold).
	folds map[string]Value
	conn  &Connection @[required]
	// clause is the part of the statement that it compiles now (see Clause).
	// Use enter to change it.
	clause Clause
	// routine is the SQL function whose body it compiles, when it compiles
	// the definition of the function (see check_qualified_parameter). It is
	// empty otherwise.
	routine RoutineScope
	// context is the table that a column name refers to, when the statement
	// has only one table. Examples are the table of an UPDATE or of a CHECK. A
	// qualified column name must then be a column of this table (see
	// Identifier.compile_column).
	context Identifier
	// null_type is the type of an untyped NULL, such as the type of the column
	// that an INSERT or UPDATE gives the NULL to.
	null_type ?Type
	// default_value is the default of the column that a DEFAULT is assigned to.
	// A column without a default (or when it is not set) has a default of
	// NULL.
	default_value ?&DefaultOption
	// identity is the table when a DEFAULT is assigned to its identity column.
	// The DEFAULT is then the next value of the sequence of the column.
	identity ?Table
	// aggregates are all of the aggregate functions of the expression that it
	// compiles (such as the two in "MIN(x) * AVG(x)"). vsql calculates them for
	// each group before it calculates the expression.
	aggregates []GroupAggregate
	// case_operands are the fields of the case operand of each simple CASE
	// that it compiles now (the innermost is last), see CaseOperand.
	case_operands [][]BoundExpr
	// grouping_columns is set while it compiles the select list of a grouped
	// query. A column reference must then be one of these columns, unless it
	// is in the argument of an aggregate function (in_aggregate).
	//
	// ISO/IEC 9075-2:2023, 7.16, <query specification>, Conformance Rules, 3
	grouping_columns ?[]Column
	in_aggregate     bool
	// in_unevaluated_argument is set while it compiles an argument that its
	// function does not evaluate (see TYPEOF). A column reference then does
	// not have to be a grouping column, because its value is never used.
	in_unevaluated_argument bool
	// recursive_refs is the number of the column references that it compiled
	// to a recursive column (see Column.recursive).
	recursive_refs int
	// aggregated_columns are the column references in the argument of the
	// aggregate function that it compiles now. They show which query the
	// function is an aggregate of (see aggregation_scope).
	//
	// The list starts at aggregated_start. An aggregate function in an
	// argument starts a new list after it (see begin_aggregated_columns).
	// This is one array, because -autofree does not free an array that an
	// assignment to a field replaces.
	aggregated_columns []AggregatedColumn
	aggregated_start   int
	// outer_references is the number of the outer references that it compiled
	// (see Identifier.compile_outer), and outer_columns are their names.
	outer_references int
	outer_columns    []Identifier
	// parameters is the number of the dynamic parameters that it compiled.
	// Without a ParamBox, the compiled expression has the value of the
	// parameter (see compiled_can_be_kept).
	parameters int
	// aggregation_query is set while it compiles a VALUES, which is not a query
	// specification, see values_aggregation_query.
	aggregation_query ?int
	// distinct_columns is set while it compiles the ORDER BY of a
	// "SELECT DISTINCT".
	// A column reference must then be one of these columns of the select list,
	// unless the whole sort key is also in the select list.
	//
	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 26.d
	distinct_columns     []Column
	has_distinct_columns bool
	// result_columns is set while it compiles an ORDER BY, see
	// set_result_columns.
	result_columns map[string][]ValueExpression
	// only_result_columns is set when each name in the expression must be a
	// name in result_columns, see push_down_order.
	only_result_columns bool
	// uses_next_value is set when it compiles a NEXT VALUE FOR.
	uses_next_value bool
	// next_value_sort_keys are the select list items that a sort key refers to
	// by name, and that use a NEXT VALUE FOR, see SequenceValuesOperation.
	next_value_sort_keys []ValueExpression
	// These fields are for a CHECK or a generation expression (see
	// Clause.restriction):
	//
	// - A CHECK on a column can use only that column, check_column.
	// - A generation expression cannot use a generated column.
	//   generation_column is the column of the generation expression.
	// - check_columns are the columns that a CHECK or a generation expression
	//   uses (see CheckConstraintDefinition.columns).
	check_column      string
	generation_column string
	check_columns     map[string]bool
	// stored_definition is set while it compiles a CHECK or generation
	// expression of a table that is already defined. vsql checked its names
	// when it defined the table. Thus, a qualifier that does not have a schema
	// or catalog must still be the table, for all current schemas and
	// catalogs.
	//
	// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Syntax Rules, 4
	stored_definition bool
}

// A Clause is the part of a statement that vsql compiles an expression in.
// The rules for an expression change with its clause:
//
// - NEXT VALUE FOR cannot be in some clauses (see next_value_place).
// - Some clauses must be deterministic and cannot contain a subquery or a
//   parameter (see restriction).
// - Each column reference of a sort key in ORDER BY has the rules of
//   Identifier.compile.
//
// The clause of an expression is unrestricted when no other value applies,
// such as the select list or a SET.
enum Clause {
	unrestricted
	// distinct_select_list is the select list of a "SELECT DISTINCT".
	distinct_select_list
	where_clause
	// joined_filter is a part of a WHERE that vsql tries to apply before a
	// join (see add_table_where_plan).
	joined_filter
	// key_condition is the value of an outer reference that vsql uses as a key
	// (see outer_key_value). It cannot have a subquery or a parameter, and must
	// be deterministic.
	key_condition
	join_condition
	having
	order_by
	values
	json_table
	generate_series
	read_dir
	// check_condition is the search condition of a CHECK, where a comparison
	// can be retrospectively deterministic (see compile_retrospective).
	// check_constraint is a part of the CHECK where it cannot.
	check_condition
	check_constraint
	// retrospective_comparand is the comparand of a retrospectively
	// deterministic comparison in a CHECK, such as CURRENT_DATE. vsql already
	// checked its parts (see compile_retrospective).
	retrospective_comparand
	generation_expression
	// nullif, coalesce and case_expression are a NULLIF, COALESCE or CASE in
	// an unrestricted clause.
	nullif
	coalesce
	case_expression
	// routine_body is the body of an SQL function (see SqlFunction.compile).
	// It cannot contain a subquery or a parameter, but it does not have to be
	// deterministic.
	routine_body
}

// enter changes the clause, and returns the clause before it. The caller puts
// back the clause that enter returns when it is done.
fn (mut c Compiler) enter(clause Clause) Clause {
	previous := c.clause
	c.clause = clause
	return previous
}

// leave_check_condition changes a check_condition to a check_constraint. Then
// a comparison is not retrospectively deterministic. It returns the clause
// before it, which the caller puts back.
fn (mut c Compiler) leave_check_condition() Clause {
	previous := c.clause
	if previous == .check_condition {
		c.clause = .check_constraint
	}
	return previous
}

// next_value_place is the name of the clause (such as "WHERE") in the error,
// when the clause cannot contain a NEXT VALUE FOR. It is '' when it can.
//
// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 2
fn (c Clause) next_value_place() string {
	return match c {
		.unrestricted { '' }
		.distinct_select_list { 'SELECT DISTINCT' }
		.where_clause, .joined_filter, .key_condition { 'WHERE' }
		.join_condition { 'a join condition' }
		.having { 'HAVING' }
		.order_by { 'ORDER BY' }
		.values { 'VALUES' }
		.json_table { 'JSON_TABLE' }
		.generate_series { 'GENERATE_SERIES' }
		.read_dir { 'READ_DIR' }
		.check_condition, .check_constraint, .retrospective_comparand { 'a CHECK constraint' }
		.generation_expression { 'a generation expression' }
		.nullif { 'NULLIF' }
		.coalesce { 'COALESCE' }
		.case_expression { 'CASE' }
		.routine_body { 'a function' }
	}
}

// restriction is the name of the clause (such as "a CHECK constraint") in the
// error, when the clause must be deterministic (see check_deterministic). It
// also cannot contain a subquery or a parameter. It is '' for other clauses.
//
// A parameter is not permitted, so it also cannot be in the
// <table contents source> of a <table definition>.
//
// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 4
fn (c Clause) restriction() string {
	return match c {
		.check_condition, .check_constraint { 'a CHECK constraint' }
		.generation_expression { 'a generation expression' }
		.joined_filter { 'a filter of a joined table' }
		.key_condition { 'a key condition' }
		else { '' }
	}
}

// An AggregatedColumn is a column reference in the argument of an aggregate
// function. scope is the subquery scope of the query that the column is from
// (see Identifier.compile_outer), or -1 for a column of this query. ungrouped
// is set for an outer reference that is not a grouping column of its
// (grouped) query.
struct AggregatedColumn {
	scope     int
	name      string
	ungrouped bool
}

// aggregation_scope is the subquery scope of the query that the aggregate
// function is an aggregate of. It is -1 for an aggregate of this query. It
// is the innermost query of the column references of the function. Thus, only
// an aggregate function of outer references is an aggregate of a different
// query, such as the MAX in "SELECT (SELECT MAX(t1.x) FROM t2) FROM t1".
//
// All other outer references must still be grouping columns of their query.
// An aggregate function without column references is an aggregate of this
// query, unless it is in a VALUES.
//
// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 6 and 8
fn (c Compiler) aggregation_scope() !int {
	start := c.aggregated_start
	if c.aggregated_columns.len == start {
		return c.aggregation_query or { -1 }
	}

	// Indexes, because -autofree copies each value of a for loop.
	mut all_outer := true
	for i in start .. c.aggregated_columns.len {
		if c.aggregated_columns[i].scope < 0 {
			all_outer = false
		}
	}
	mut scope := -1
	if all_outer {
		for i in start .. c.aggregated_columns.len {
			if c.aggregated_columns[i].scope > scope {
				scope = c.aggregated_columns[i].scope
			}
		}
	}

	for i in start .. c.aggregated_columns.len {
		if c.aggregated_columns[i].ungrouped && c.aggregated_columns[i].scope != scope {
			return sqlstate_42803(c.aggregated_columns[i].name)
		}
	}

	return scope
}

// begin_aggregated_columns starts a new list of aggregated_columns, for the
// argument of an aggregate function. It returns the start of the list before
// it, for end_aggregated_columns.
fn (mut c Compiler) begin_aggregated_columns() int {
	start := c.aggregated_start
	c.aggregated_start = c.aggregated_columns.len
	return start
}

// end_aggregated_columns removes the list that begin_aggregated_columns
// started, and goes back to the list before it (from start).
fn (mut c Compiler) end_aggregated_columns(start int) {
	c.truncate_aggregated_columns(c.aggregated_start)
	c.aggregated_start = start
}

// truncate_aggregated_columns keeps only the first n aggregated_columns.
// With -autofree, trim frees the names of the others.
fn (mut c Compiler) truncate_aggregated_columns(n int) {
	c.aggregated_columns.trim(n)
}

// aggregated_copy is a copy of the aggregated_columns from start.
fn (c &Compiler) aggregated_copy(start int) []AggregatedColumn {
	mut columns := []AggregatedColumn{cap: c.aggregated_columns.len - start}
	for i in start .. c.aggregated_columns.len {
		columns << AggregatedColumn{
			scope:     c.aggregated_columns[i].scope
			name:      c.aggregated_columns[i].name.clone()
			ungrouped: c.aggregated_columns[i].ungrouped
		}
	}
	return columns
}

// set_grouping_columns sets grouping_columns before vsql compiles an ORDER BY.
// If the query specification is a grouped table, a column of a sort key must
// be one of its grouping columns. A query without a GROUP BY is also grouped
// when it has a HAVING or an aggregate function. It then has no grouping
// columns.
fn (mut c Compiler) set_grouping_columns(body SimpleTable) ! {
	if body !is QuerySpecification {
		return
	}

	query := body as QuerySpecification
	mut select_list := Compiler{
		conn:   c.conn
		params: c.params
		tables: c.tables
	}
	mut is_grouped := query.table_expression.group_clause.len > 0
		|| query.table_expression.having_clause != none
	if query.exprs is []SelectSublist {
		for item in query.exprs {
			if item is DerivedColumn {
				// A local, because -autofree does not free a call result that
				// is a receiver.
				compiled := item.expr.compile(mut select_list)!
				if compiled.contains_agg {
					is_grouped = true
				}
			}
		}
	}
	if !is_grouped {
		return
	}

	mut columns := []Column{}
	for column in query.table_expression.group_clause {
		columns << group_column(column, c.tables)!
	}
	c.grouping_columns = columns
}

// check_no_aggregate returns an error if an expression has an aggregate
// function (contains_agg), and the place of the expression (such as "WHERE")
// cannot have one. vsql calls it after it compiles the expression. An
// aggregate function of an outer query is a value here, so it is not in
// contains_agg (see aggregation_scope).
//
// ISO/IEC 9075-2:2023, 6.9, <set function specification>, Syntax Rules, 7
fn check_no_aggregate(contains_agg bool, place string) ! {
	if contains_agg {
		return sqlstate_42601('an aggregate function cannot be used in ${place}')
	}
}

// check_deterministic returns an error if the expression (what describes it)
// is possibly not deterministic, and it is in a CHECK constraint or a
// generation expression. If vsql permitted it, a row could satisfy the
// constraint when vsql writes it, but not later. Or a generated column could
// get a different value if vsql wrote the row again.
//
// A CHECK constraint must be only retrospectively deterministic, so it can
// have a comparison with CURRENT_DATE (see compile_retrospective).
//
// ISO/IEC 9075-2:2023, 11.9, <check constraint definition>, Syntax Rules, 5
// ISO/IEC 9075-2:2023, 11.4, <column definition>, Syntax Rules, 10.d
// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, Syntax Rules, 7
fn (c Compiler) check_deterministic(what string) ! {
	restriction := c.clause.restriction()
	if restriction != '' {
		return sqlstate_42601('${what} cannot be used in ${restriction}')
	}
	c.conn.check_deterministic(what)!
}

// check_deterministic returns an error if the potential source of
// non-determinism (what describes it) is in the query of a view with CHECK
// OPTION that vsql creates now (see check_view_deterministic).
//
// ISO/IEC 9075-2:2023, 11.32, <view definition>, Syntax Rules, 20
fn (conn &Connection) check_deterministic(what string) ! {
	if conn.nondeterministic_not_allowed != '' {
		return sqlstate_42601('${what} cannot be used in ${conn.nondeterministic_not_allowed}')
	}
}

// is_nondeterministic_type is true for a type that has values that are equal
// but not the same. Thus, the standard does not say which of them a DISTINCT,
// GROUP BY, UNION, EXCEPT or INTERSECT keeps. These types are:
//
// - A character string (such as 'a' and 'a ').
// - A datetime with a time zone (the same time in two time zones).
//
// There are no user-defined types (S023).
fn is_nondeterministic_type(t Type) bool {
	return t.typ.is_string() || t.has_time_zone()
}

// compile_retrospective compiles the comparand of a retrospectively
// deterministic comparison, such as "X < Y", "X < Y + Z" or "X < Y - Z". After
// the comparison is true, it stays true, because time only moves forward. The
// comparand must have one of these forms:
//
// - Y
// - Y + Z
// - Y - Z
//
// Y must be exactly CURRENT_DATE, CURRENT_TIMESTAMP or LOCALTIMESTAMP. Z must
// be an interval that is deterministic. If the comparand does not have one of
// these forms, vsql compiles it the same as all other comparands.
//
// ISO/IEC 9075-2:2023, 6.46, <boolean value expression>, Syntax Rules, 7.c.ii
fn (mut c Compiler) compile_retrospective(e RowValueConstructorPredicand) !BoundExpr {
	mut y := e.pstr(c.params)
	mut z := ?Term(none)
	if e is CommonValueExpression {
		if e is NumericValueExpression {
			// The operator of a NumericValueExpression is always + or -.
			if n := e.n {
				y = n.pstr(c.params)
				z = e.term
			}
		}
	}

	if y != 'CURRENT_DATE' && !(y.len == 'CURRENT_TIMESTAMP(0)'.len
		&& y.starts_with('CURRENT_TIMESTAMP(')) && !(y.len == 'LOCALTIMESTAMP(0)'.len
		&& y.starts_with('LOCALTIMESTAMP(')) {
		return e.compile(mut c)!
	}

	// Z is compiled with the restrictions. Thus, if Z is not deterministic,
	// this returns an error.
	if term := z {
		// A local, because -autofree does not free a call result that is a
		// receiver.
		compiled := term.compile(mut c)!
		if !compiled.typ.typ.is_interval() {
			return e.compile(mut c)!
		}
	}

	clause := c.enter(.retrospective_comparand)
	defer {
		c.clause = clause
	}

	return e.compile(mut c)!
}

// check_comparison returns an error if vsql cannot compare values of the
// declared types left and right. It also returns an error if a CHECK
// constraint cannot have the comparison (see check_time_zone_comparison).
//
// The types that vsql can compare are the pairs of types that compare() has a
// rule for. Two datetimes must also have the same primary datetime fields.
// vsql checks the declared types one time, not each pair of values. Thus, a
// predicate can stop at the first value that gives its result, and the result
// does not change with the order of the values.
//
// equality is true if the comparison is an equality operation (such as = or
// IN), and not an ordering operation (such as <).
//
// null_parameter is true when a side is a dynamic parameter with the value
// NULL (see BoundExpr). vsql can compare it with all types, as before when
// it checked each pair of values. Thus, vsql can still describe a prepared
// statement with a NULL for each parameter that has no known type yet.
//
// A large object or a JSON can be an operand of an equality operation (such
// as =, <> or IN), which is Feature T042 or T879 (see flag_equality_operands).
// vsql rejects an ordering operation (such as <) of a large object or a JSON
// before this check, see check_ordering_operand.
//
// ISO/IEC 9075-2:2023, 8.2, <comparison predicate>, Syntax Rules, 3
fn (mut c Compiler) check_comparison(left Type, right Type, null_parameter bool, equality bool) ! {
	if null_parameter {
		return
	}

	if !comparable(left, right) {
		return sqlstate_42883('cannot compare ${left} and ${right}')
	}

	// Two character strings must have a collation for the comparison (see
	// runtime_collation).
	//
	// ISO/IEC 9075-2:2023, 9.15, Collation determination, Syntax Rules, 4
	if left.typ.is_string() && right.typ.is_string() {
		comparison_collation(left.collation, right.collation)!
	}

	if equality {
		c.flag_equality_operands(left, right)
	}

	c.check_time_zone_comparison(left, right)!
}

// comparable is true when vsql can compare values of the declared types left
// and right (see check_comparison).
fn comparable(left Type, right Type) bool {
	return comparable_types(left.typ, right.typ) && (!left.typ.is_datetime()
		|| !right.typ.is_datetime() || datetime_fields(left.typ) == datetime_fields(right.typ))
}

// flag_equality_operands flags the features of the operands of an equality
// operation (such as = or IN). A large object is Feature T042, and a JSON is
// Feature T879.
//
// ISO/IEC 9075-2:2023, 9.11, Equality operations, Conformance Rules, 2 and 4
fn (mut c Compiler) flag_equality_operands(left Type, right Type) {
	if c.conn.flagging && (left.typ.is_lob() || right.typ.is_lob()) {
		c.conn.flag('T042')
	}
	if c.conn.flagging && left.typ == .is_json {
		c.conn.flag('T879')
	}
}

// check_time_zone_comparison returns an error if a datetime with a time zone is
// compared with one without a time zone in a CHECK constraint. The one without
// a time zone is in the time zone of the session, so the result depends on the
// session.
//
// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.ah
fn (c Compiler) check_time_zone_comparison(left Type, right Type) ! {
	if left.typ.is_datetime() && right.typ.is_datetime()
		&& left.has_time_zone() != right.has_time_zone() {
		c.check_deterministic('comparing ${left} with ${right}')!
	}
}

// EvalFn calculates the value of the expression e for a row (data). It is a
// plain function, not a closure: its operands are e.args, and all other things
// that it needs are in e.data. Thus, vsql does not allocate a closure for each
// part of each expression, and two expressions can be compared (see
// same_expr).
type EvalFn = fn (mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value

// BoundData is the data that an EvalFn needs, other than the operands. Each
// kind of expression has its own type of data, such as the operator of a
// comparison. It is a sum type of values, not an interface or pointers. Thus,
// the expression owns its data, and -autofree frees the data with the
// expression. An EvalFn borrows the data with "&(e.data as T)", because
// "e.data as T" is a copy. Data that an EvalFn changes (a cache, such as
// FoldedValue) is changed in the expression, with "unsafe { &(e.data as T) }".
//
// Each BoundExpr has space for the largest type of data. Thus, a type of data
// keeps a large value as a reference (such as a SubqueryPlan) or in an array of
// one element (see JsonApiData). A BoundExpr then stays small. A function has
// many BoundExprs on its stack. With large BoundExprs, a stack frame was
// approximately 64 KB, and tcc on ARM64 compiled such a function incorrectly.
type BoundData = AtTimeZoneData
	| BooleanTestData
	| BoxedParameter
	| CastData
	| CastTemplateData
	| ColumnRef
	| ComparisonData
	| ConcatData
	| DatetimeArithmeticData
	| DatetimeDifferenceData
	| DatetimeFunctionData
	| DecorrelatedExistsData
	| DefaultIdentity
	| DeferredError
	| DiagnosticsData
	| DistinctData
	| ExistsData
	| ExtractData
	| ExtractIntervalData
	| FoldedValue
	| FoldedWarnings
	| GreatestOrLeastData
	| InData
	| JsonArrayQueryData
	| JsonConstructorData
	| JsonExistsData
	| JsonParseData
	| JsonPredicateData
	| JsonQueryData
	| JsonSerializeData
	| JsonValueData
	| LetData
	| LikeData
	| MatchData
	| MissingOperator
	| NamedStringData
	| NextValueData
	| NoData
	| NormalizeData
	| NormalizedData
	| NullData
	| Operator
	| OuterAggregateData
	| OuterReference
	| QuantifiedComparisonData
	| RegexData
	| ResolvedOperator
	| RoutineData
	| RowSubqueryField
	| ScalarSubqueryData
	| SubstringData
	| TransliterationData
	| TrimData
	| Type
	| TypeofData
	| UniqueData
	| Value
	| bool

// CheckedExpr is the type of an expression that vsql compiles only to check
// it, and if it contains an aggregate function (see Compiler.check).
struct CheckedExpr {
	typ          Type
	contains_agg bool
}

// check compiles expr to find errors, its type and if it has an aggregate
// function. The planner is manualfree, so it uses check: -autofree then frees
// the compiled expression here.
fn (mut c Compiler) check(expr ValueExpression) !CheckedExpr {
	compiled := expr.compile(mut c)!
	// A copy of the type, because -autofree frees compiled.
	return CheckedExpr{own_value(compiled.typ), compiled.contains_agg}
}

// check_boolean is check for a condition, which must be a boolean.
fn (mut c Compiler) check_boolean(expr BooleanValueExpression) !CheckedExpr {
	mut compiled := expr.compile(mut c)!
	c.set_boolean_type(mut compiled)
	// A copy of the type, because -autofree frees compiled.
	return CheckedExpr{own_value(compiled.typ), compiled.contains_agg}
}

// NoData is the BoundData of an expression that needs only its operands.
struct NoData {}

// A BoundExpr is a compiled (bound) expression. vsql resolved its names and
// calculated its type when it compiled it. It is a tree: args are the operands
// (such as the two sides of "a + b"), and eval_fn calculates the value from
// them.
struct BoundExpr {
	// eval_fn calculates the value (see EvalFn). It is nil only for an
	// expression that vsql compiles to find its type, and never evaluates.
	eval_fn EvalFn = unsafe { nil }
	// op names the operation and the parts of it that are not operands (such
	// as "<" or "CAST AS INTEGER"). Two expressions with the same op and the
	// same args always have the same value for the same row (see same_expr).
	// It is empty for an operation that can have a different value each time
	// (such as RANDOM()).
	op   string
	args []BoundExpr
	data BoundData = NoData{}
	typ  Type @[required]
	// contains_agg is true when the expression has an aggregate function.
	contains_agg bool @[required]
	// null_parameter is true for a dynamic parameter with the value NULL. Its
	// type is the type of that value. That is not always the type that the
	// expression uses it as (see check_comparison).
	null_parameter bool
	// untyped_parameter is the name of the dynamic parameter (such as "?1")
	// that the expression is. It is set when vsql compiles the expression to
	// find its type, and that type is not known yet (see describe_parameters).
	// A dynamic parameter in parentheses has the same BoundExpr, so it is
	// also the dynamic parameter.
	untyped_parameter string
	// parameter is the name of the dynamic parameter (such as "?1") that the
	// expression is, or ''. See is_exact_key_value.
	parameter string
	// constant is set when the expression always has the same value for a
	// statement. It has only literals, parameters (vsql knows their values when
	// it compiles the expression) and operations on them that use only their
	// operands, such as "1 + 2", "CAST(:x AS INT)" or "ABS(-3)". See fold.
	constant bool
	// reads_box is true when the expression reads a dynamic parameter from a
	// ParamBox. Its value can change each time that a kept plan runs (see
	// fold).
	reads_box bool
	// is_error is set for ERROR (V414-01), which never has a value. Like an
	// untyped NULL, it takes the type of the other results of a CASE or
	// COALESCE (see compile_error).
	is_error bool
}

// eval calculates the value of the expression for a row (data).
@[inline]
fn (e &BoundExpr) eval(mut conn Connection, data Row, params map[string]Value) !Value {
	return e.eval_fn(mut conn, e, data, params)
}

// compile_all compiles each expression. It is a loop and not a map, so that
// each compiled expression moves into the array, and is not copied.
fn compile_all(exprs []ValueExpression, mut c Compiler) ![]BoundExpr {
	mut compiled := []BoundExpr{cap: exprs.len}
	for expr in exprs {
		compiled << expr.compile(mut c)!
	}
	return compiled
}

// flatten moves the fields of each row into one array, in order (the rows are
// empty after). It pops the rows, so that it does not copy them.
fn flatten(mut rows [][]BoundExpr) []BoundExpr {
	mut reversed := [][]BoundExpr{cap: rows.len}
	mut total := 0
	for i in 0 .. rows.len {
		total += rows[i].len
	}
	for rows.len > 0 {
		reversed << rows.pop()
	}
	// The array has its final size, because -autofree does not free the
	// memory that an array outgrows (https://github.com/vlang/v/issues/32977).
	mut fields := []BoundExpr{cap: total}
	for reversed.len > 0 {
		mut row := reversed.pop()
		append_moved(mut fields, mut row)
	}
	return fields
}

// append_moved appends the expressions of b to a, in order, and b is then
// empty. Each one is popped, so that it moves without a copy. -autofree frees
// b (now empty) in the caller. "a << b" also moves them, but then -autofree
// does not free the memory of b.
fn append_moved(mut a []BoundExpr, mut b []BoundExpr) {
	b.reverse_in_place()
	for b.len > 0 {
		a << b.pop()
	}
}

// bound_expr returns an expression (see BoundExpr) of the operation op, with
// the operands args. It has an aggregate function when an operand has one.
fn bound_expr(op string, typ Type, args []BoundExpr, data BoundData, eval_fn EvalFn) BoundExpr {
	return BoundExpr{
		eval_fn:      eval_fn
		op:           op
		args:         args
		data:         data
		typ:          typ
		contains_agg: args.any(it.contains_agg)
		reads_box:    args.any(it.reads_box)
	}
}

// same_expr is true when a and b always have the same value for the same row.
// Then they are the same operation (see BoundExpr.op) on the same operands.
// It is false when vsql does not know, such as for RANDOM(). A
// folded expression (see fold) is the same as the expression that it folds.
fn same_expr(a BoundExpr, b BoundExpr) bool {
	return same_expr_in(a, b, []voidptr{}, []voidptr{})
}

// same_expr_in is same_expr inside LETs (see Let). a_lets and b_lets are the
// slots of the LETs that contain a and b, the innermost is last. A LET REF of
// a and a LET REF of b are the same when they read the LET at the same depth.
fn same_expr_in(a BoundExpr, b BoundExpr, a_lets []voidptr, b_lets []voidptr) bool {
	if a.op == fold_op && a.args.len == 1 {
		return same_expr_in(a.args[0], b, a_lets, b_lets)
	}
	if b.op == fold_op && b.args.len == 1 {
		return same_expr_in(a, b.args[0], a_lets, b_lets)
	}
	if a.op == '' || a.op != b.op || a.args.len != b.args.len || a.typ != b.typ {
		return false
	}
	if a.op == let_ref_op {
		ia := a_lets.index(let_slot(a))
		ib := b_lets.index(let_slot(b))
		return ia >= 0 && ib >= 0 && a_lets.len - ia == b_lets.len - ib
	}
	for i in 0 .. a.args.len {
		// The body of a LET is its second operand.
		if a.op == let_op && i == 1 {
			mut inner_a := a_lets.clone()
			inner_a << let_slot(a)
			mut inner_b := b_lets.clone()
			inner_b << let_slot(b)
			return same_expr_in(a.args[1], b.args[1], inner_a, inner_b)
		}
		if !same_expr_in(a.args[i], b.args[i], a_lets, b_lets) {
			return false
		}
	}

	return true
}

// key is a text that is the same for two expressions only when same_expr is
// true for them. It is none when vsql cannot compare the expression (see
// BoundExpr.op).
// column_id is the id of the column when the expression is only a column
// reference. It is '' for other expressions.
fn (e BoundExpr) column_id() string {
	data := e.data
	if data is ColumnRef {
		return data.id
	}

	return ''
}

fn (e BoundExpr) key() ?string {
	return e.key_in([]voidptr{})
}

// key_in is key inside LETs (see same_expr_in). A LET REF has the depth of its
// LET, not the slot. Thus, two expressions that vsql compiles separately can
// have the same key.
fn (e BoundExpr) key_in(lets []voidptr) ?string {
	if e.op == fold_op && e.args.len == 1 {
		return e.args[0].key_in(lets)
	}
	if e.op == '' {
		return none
	}
	if e.op == let_ref_op {
		// A LET REF outside of its LET has the address of its slot.
		i := lets.index(let_slot(e))
		depth := if i >= 0 { '${lets.len - 1 - i}' } else { '${let_slot(e)}' }
		// A copy, because -autofree does not free an interpolation that a ?string
		// function returns, but it frees the receiver of clone
		// (https://github.com/vlang/v/issues/35796).
		return '${let_ref_op} ${depth} ${e.typ}'.clone()
	}

	mut args := []string{cap: e.args.len}
	for i, arg in e.args {
		if e.op == let_op && i == 1 {
			mut inner := lets.clone()
			inner << let_slot(e)
			args << arg.key_in(inner)?
		} else {
			args << arg.key_in(lets)?
		}
	}
	typ := e.typ.str()
	joined := args.join(', ')

	// A copy, because -autofree does not free an interpolation that a ?string
	// function returns, but it frees the receiver of clone
	// (https://github.com/vlang/v/issues/35796).
	return '${e.op} ${typ}(${joined})'.clone()
}

const fold_op = 'FOLD'

// FoldedValue is the value of a constant expression, after vsql calculated
// it one time (see fold).
struct FoldedValue {
mut:
	value      ?Value
	generation u64
	// warnings are the warnings that the expression added when vsql
	// calculated it. Each row adds them again (see fold).
	warnings []IError
}

// FoldedWarnings is the BoundData of a constant expression that added
// warnings when vsql calculated it at compile time (see fold).
struct FoldedWarnings {
	value    Value
	warnings []IError
}

// DeferredError is the BoundData of a constant expression that failed when
// vsql calculated it at compile time (see fold).
struct DeferredError {
	err IError
}

// fold_always is fold for an expression that folds_expr accepts. It never
// returns e itself, so -autofree can free e after the call (it does not free
// e after fold, which can return e).
fn (e BoundExpr) fold_always(mut c Compiler) BoundExpr {
	folded := BoundExpr{
		eval_fn:           eval_folded
		op:                fold_op
		args:              [e]
		data:              FoldedValue{}
		typ:               e.typ
		contains_agg:      e.contains_agg
		constant:          true
		reads_box:         e.reads_box
		null_parameter:    e.null_parameter
		untyped_parameter: e.untyped_parameter
	}
	if e.reads_box {
		return folded
	}

	// vsql calculates the value without a row, because the expression has no
	// column.
	mut conn := c.conn
	mut deferred := ?IError(none)
	// The copy in folded, because the address of e makes V copy e to the heap.
	result := folded.args[0].eval_keeping_warnings(mut conn, Row{}, c.params) or {
		// The assignment copies err.
		deferred = err
		drop_error(err)
		FoldedWarnings{}
	}
	value := result.value
	added := result.warnings
	if err := deferred {
		return BoundExpr{
			...folded
			eval_fn: eval_deferred_error
			data:    DeferredError{err}
		}
	}

	if added.len > 0 {
		return BoundExpr{
			...folded
			eval_fn: eval_folded_warnings
			data:    FoldedWarnings{value, added}
		}
	}

	return BoundExpr{
		...folded
		eval_fn: eval_constant
		data:    value
	}
}

// BoundExprBox holds an expression, so that drop_bound_expr can free it.
struct BoundExprBox {
	e BoundExpr
}

// BoundExprsBox holds expressions, so that drop_bound_exprs can free them.
struct BoundExprsBox {
	exprs []BoundExpr
}

// folds_expr is true if fold replaces e (with an expression that has its own
// copy of e).
fn (c &Compiler) folds_expr(e BoundExpr) bool {
	if !e.constant {
		return false
	}
	// A local, because -autofree does not free this call result as an
	// argument.
	name := constant_optimization(e)
	return c.conn.optimization_enabled(name)
}

// eval_keeping_warnings returns the value of e, and the warnings that it adds.
// They are not added to conn. Each one is kept, also when there are more than
// conn keeps (see condition_area_limit).
fn (e &BoundExpr) eval_keeping_warnings(mut conn Connection, data Row, params map[string]Value) !FoldedWarnings {
	// save_warnings moves the warnings, because -autofree frees the warnings
	// that an assignment replaces.
	saved := conn.save_warnings()
	warning_count := conn.warning_count
	more_conditions := conn.more_conditions
	condition_area_limit := conn.condition_area_limit
	conn.condition_area_limit = max_int
	defer {
		conn.restore_warnings(saved)
		conn.warning_count = warning_count
		conn.more_conditions = more_conditions
		conn.condition_area_limit = condition_area_limit
	}

	value := e.eval(mut conn, data, params)!
	return FoldedWarnings{value, conn.warnings.clone()}
}

// folded_value is the value of a constant expression that vsql calculated at
// compile time (see fold).
fn (e BoundExpr) folded_value() ?Value {
	if e.op != fold_op {
		return none
	}
	return match e.data {
		Value { e.data }
		FoldedWarnings { e.data.value }
		else { none }
	}
}

// fold_param is the start of the key of a value in folds. A parameter name
// (such as ":x" or "?1") is one token, so it never has a space.
const fold_param = 'FOLD '

// keep_fold adds the value of compiled to folds, when compiled is a constant
// expression that vsql calculated (see fold). e is the syntax of the
// expression. The key is the text of e, with the values of the constant
// expressions in it. For example, "(1 + 2) * 10" adds "1 + 2" (3), then
// "(3)" (3), then "3 * 10" (30). Thus, fold_text finds them in the same
// order, from the inside out, and shows "30".
//
// An expression that vsql calculates later (it reads a ParamBox), or that
// fails, has no value yet, so EXPLAIN shows its expression.
//
// It is manualfree, because -autofree does not free the call results that are
// part of the key. The map has its own copy of the key.
@[manualfree]
fn (mut c Compiler) keep_fold[T](e T, compiled BoundExpr) BoundExpr {
	if value := compiled.folded_value() {
		params := c.fold_params()
		text := e.pstr(params)
		key := fold_param + text
		c.folds[key] = value
		unsafe {
			free_unfreed_string(key)
			free_unfreed_string(text)
			free_map(&params)
		}
	}
	return compiled
}

// fold_params are the params with the values of folds, for pstr (see
// fold_text). The caller frees the map (see with_folds).
fn (c &Compiler) fold_params() map[string]Value {
	return with_folds(c.params, c.folds)
}

// with_folds is a copy of params with the values of folds (see keep_fold). It
// is always a copy, so the caller can free it with free_map (which does not
// free the values).
fn with_folds(params map[string]Value, folds map[string]Value) map[string]Value {
	// map__set, because clone() and "all[key] = value" copy each value with
	// -autofree, and free_map does not free it. The maps share the values.
	mut all := map[string]Value{}
	for key, _ in params {
		unsafe { C.map__set(&all, &key, C.map__get_check(&params, &key)) }
	}
	for key, _ in folds {
		unsafe { C.map__set(&all, &key, C.map__get_check(&folds, &key)) }
	}
	return all
}

// fold_text is the value of the constant expression that has the text, when
// vsql calculated it (see keep_fold). If not, it is the text.
//
// The function owns text (each caller gives it a call result), so it frees text
// when it returns the value.
@[manualfree]
fn fold_text(text string, params map[string]Value) string {
	key := fold_param + text
	if value := params[key] {
		unsafe {
			free_unfreed_string(key)
			free_unfreed_string(text)
		}
		return value.pstr(params)
	}
	unsafe { free_unfreed_string(key) }
	return text
}

fn eval_folded(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	mut folded := unsafe { &(e.data as FoldedValue) }
	// A plan that vsql keeps can run again with different parameters (see
	// PlanCache.generation).
	if value := folded.value {
		if folded.generation == conn.plan_cache.generation {
			// Indexes and copies, because the connection keeps each
			// warning, and -autofree frees the copy of a for-in loop.
			for i in 0 .. folded.warnings.len {
				conn.add_warning(copy_error(folded.warnings[i]))
			}
			return value
		}
	}

	mut result := e.args[0].eval_keeping_warnings(mut conn, data, params)!
	// Copies, because the connection and folded both keep the warnings.
	for i in 0 .. result.warnings.len {
		conn.add_warning(copy_error(result.warnings[i]))
	}
	// The value of an earlier generation has no other owner.
	$if autofree {
		if old := folded.value {
			unsafe { old.free() }
		}
		free_errors(mut folded.warnings)
	}
	folded.value = result.value
	folded.generation = conn.plan_cache.generation
	folded.warnings = result.warnings
	// folded has a copy of the warnings.
	$if autofree {
		free_errors(mut result.warnings)
	}
	return result.value
}

fn eval_folded_warnings(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	// No local copy of the data, because -autofree frees the copy, and the
	// expression owns the data. The connection keeps a copy of each warning.
	for i in 0 .. (e.data as FoldedWarnings).warnings.len {
		conn.add_warning(copy_error((e.data as FoldedWarnings).warnings[i]))
	}
	return (e.data as FoldedWarnings).value.clone()
}

fn eval_constant(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	return e.data as Value
}

fn eval_deferred_error(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	// A copy, because the expression owns its error, and the caller frees the
	// error that it gets.
	return copy_error((e.data as DeferredError).err)
}

const let_op = 'LET'
const let_ref_op = 'LET REF'

// LetSlot is the value of a LET for the row that vsql evaluates now (see Let).
@[heap]
struct LetSlot {
mut:
	value Value
	// refs is the number of LetData that share the slot. Only -autofree uses
	// it: the last LetData frees the slot (see LetData.free).
	refs int
}

// A Let is a value that an expression uses more than one time. vsql uses it
// when it rewrites a shorthand, such as COALESCE, as the expression that the
// standard defines it as:
//
// - The LET evaluates value one time for each row, then it evaluates its body.
// - Each LET REF in the body reads that value. Thus, a subquery or RANDOM() is
//   evaluated only one time.
// - A column reference, literal or parameter has no LET. ref is value.
//
// vsql keeps the value in a slot, not on a stack. The LET puts back the
// previous value when its body is done. Thus, the value is correct also when
// vsql evaluates the same LET again inside its body.
// LetData is the BoundData of a LET and of its LET REFs. They share the slot.
struct LetData {
mut:
	slot &LetSlot
}

struct Let {
	value BoundExpr
	ref   BoundExpr
	slot  &LetSlot = unsafe { nil }
}

// new_let returns a Let for value (see Let).
fn new_let(value BoundExpr) Let {
	if value.is_simple() {
		return Let{
			value: value
			ref:   value
		}
	}

	// The LetData of ref is the first that shares the slot.
	slot := &LetSlot{
		refs: 1
	}
	return Let{
		value: value
		slot:  slot
		ref:   BoundExpr{
			eval_fn:        eval_let_ref
			op:             let_ref_op
			data:           LetData{slot}
			typ:            value.typ
			contains_agg:   false
			null_parameter: value.null_parameter
		}
	}
}

// is_simple is true for a column reference, a literal or a parameter. vsql
// can evaluate it more than one time, and the result is always the same.
fn (e BoundExpr) is_simple() bool {
	return e.args.len == 0 && e.untyped_parameter == ''
		&& (e.op.starts_with('COLUMN ') || e.op.starts_with('VALUE ')
			|| e.op.starts_with('PARAMETER '))
}

// wrap_lets returns body inside each of lets. The first is the outermost LET.
// Thus, vsql evaluates the values in the order of lets.
fn wrap_lets(lets []Let, body BoundExpr) BoundExpr {
	return wrap_first_lets(lets, lets.len, body)
}

// wrap_first_lets is wrap_lets for the first count of lets. It calls itself for
// each LET, because -autofree does not free the expression that an assignment
// in a loop replaces. The result is always a copy (own_value).
fn wrap_first_lets(lets []Let, count int, body BoundExpr) BoundExpr {
	if count == 0 {
		return own_value(body)
	}
	l := unsafe { &lets[count - 1] }
	if l.slot == unsafe { nil } {
		return wrap_first_lets(lets, count - 1, body)
	}
	// A local, because -autofree does not free an array literal that is an
	// argument.
	args := [l.value, body]
	wrapped := bound_expr(let_op, body.typ, args, LetData{l.slot}, eval_let)

	return wrap_first_lets(lets, count - 1, wrapped)
}

// let_slot returns the slot of a LET or a LET REF.
fn let_slot(e BoundExpr) voidptr {
	return voidptr((e.data as LetData).slot)
}

fn eval_let(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	mut slot := (e.data as LetData).slot
	value := e.args[0].eval(mut conn, data, params)!
	previous := slot.value
	slot.value = value
	result := e.args[1].eval(mut conn, data, params) or {
		slot.value = previous
		return err
	}
	slot.value = previous

	return result
}

fn eval_let_ref(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	return (e.data as LetData).slot.value
}

// compiled_can_be_kept is true when an operation of a kept plan (see
// PlanCache) can keep what it compiled while it ran. The plan then uses it
// the next time that it runs. Thus, it must not depend on the values of this
// run:
//
// - It did not compile a dynamic parameter, which has the value of this run.
// - It did not compile an outer reference, which has the value of a row of a
//   query that contains it.
// - It did not compile a column of a recursive query, which has different rows
//   each time that the query runs again.
// - It did not add a warning (warnings is the warning count before it
//   compiled). If it keeps the result, the warning is not added again.
fn (c Compiler) compiled_can_be_kept(warnings u64) bool {
	return c.parameters == 0 && c.outer_references == 0 && c.recursive_refs == 0
		&& c.conn.warning_count == warnings
}
