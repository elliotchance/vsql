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
	// (see keep_fold). When it is not empty, it also has the params.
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
	// function is an aggregate of (see aggregation_scope). They start at
	// aggregated_start. The column references before it are of the aggregate
	// functions that contain this one (see begin_aggregate).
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
	distinct_columns ?[]Column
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
	columns := c.aggregated_columns_from(c.aggregated_start)
	if columns.len == 0 {
		return c.aggregation_query or { -1 }
	}

	mut scope := -1
	if columns.all(it.scope >= 0) {
		for column in columns {
			if column.scope > scope {
				scope = column.scope
			}
		}
	}

	for column in columns {
		if column.ungrouped && column.scope != scope {
			return sqlstate_42803(column.name)
		}
	}

	return scope
}

// aggregated_columns_from is a copy of the aggregated_columns from the index
// start. It is not a slice, because then end_aggregate has to copy the list.
fn (c &Compiler) aggregated_columns_from(start int) []AggregatedColumn {
	mut columns := []AggregatedColumn{cap: c.aggregated_columns.len - start}
	for i in start .. c.aggregated_columns.len {
		columns << c.aggregated_columns[i]
	}
	return columns
}

// AggregateStart is what begin_aggregate changed, for end_aggregate.
struct AggregateStart {
	in_aggregate     bool
	aggregated_start int
}

// begin_aggregate starts the argument of an aggregate function, which has its
// own aggregated_columns. Call end_aggregate with the result at the end of the
// argument. The Compiler keeps the column references of all of the arguments
// in one list, which it owns.
fn (mut c Compiler) begin_aggregate() AggregateStart {
	start := AggregateStart{c.in_aggregate, c.aggregated_start}
	c.in_aggregate = true
	c.aggregated_start = c.aggregated_columns.len
	return start
}

// end_aggregate removes the aggregated_columns of the argument that
// begin_aggregate started. Then the Compiler goes on with the argument that
// contains it, if there is one.
fn (mut c Compiler) end_aggregate(start AggregateStart) {
	c.aggregated_columns.trim(c.aggregated_start)
	c.in_aggregate = start.in_aggregate
	c.aggregated_start = start.aggregated_start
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
			if item is DerivedColumn && item.expr.compile(mut select_list)!.contains_agg {
				is_grouped = true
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
// keeps a large value (such as a SubqueryPlan or a JsonPath) as a reference,
// so that a BoundExpr stays small. A function has many BoundExprs on its stack.
// With large BoundExprs, a stack frame was approximately 64 KB, and tcc on
// ARM64 compiled such a function incorrectly.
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
	| DomainData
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

// NoData is the BoundData of an expression that needs only its operands.
struct NoData {}

// A BoundExpr is a compiled (bound) expression. vsql resolved its names and
// calculated its type when it compiled it. It is a tree: args are the operands
// (such as the two sides of "a + b"), and eval_fn calculates the value from
// them.
struct BoundExpr {
mut:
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
	for rows.len > 0 {
		reversed << rows.pop()
	}
	mut fields := []BoundExpr{}
	for reversed.len > 0 {
		fields << reversed.pop()
	}
	return fields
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
		return '${let_ref_op} ${depth} ${e.typ}'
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

	return '${e.op} ${e.typ}(${args.join(', ')})'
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

// fold returns e with a run that calculates a constant expression only one
// time, and then returns the same value. The value keeps its type, so
// "1.5 + 1.5" is still a NUMERIC.
//
// vsql calculates the value when it compiles the expression. These are the
// exceptions:
//
// - An error (such as "1 / 0") is not raised then. The expression raises the
//   same error each time that it runs. Thus, the error occurs only if there is
//   a row, the same as for an expression that is not constant.
// - An expression that reads a ParamBox (see reads_box) is calculated at the
//   first row. vsql calculates it again each time that a kept plan runs.
// - A warning (such as of a CAST that truncates a string) is not added then.
//   Each time that the expression runs, it adds the same warnings. Thus, a
//   warning occurs once for each row, the same as for an expression that is
//   not constant.
fn (e &BoundExpr) fold(mut c Compiler) BoundExpr {
	if !e.constant || !c.conn.optimization_enabled(constant_optimization(e)) {
		return *e
	}

	mut folded := BoundExpr{
		eval_fn:           eval_folded
		op:                fold_op
		args:              [*e]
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
	result := e.eval_keeping_warnings(mut conn, Row{}, c.params) or {
		deferred = err
		FoldedWarnings{}
	}
	value := result.value
	added := result.warnings
	if err := deferred {
		folded.eval_fn = eval_deferred_error
		folded.data = DeferredError{err}
		return folded
	}

	if added.len > 0 {
		folded.eval_fn = eval_folded_warnings
		folded.data = FoldedWarnings{value, added}
		return folded
	}

	folded.eval_fn = eval_constant
	folded.data = value
	return folded
}

// eval_keeping_warnings returns the value of e, and the warnings that it adds.
// They are not added to conn. Each one is kept, also when there are more than
// conn keeps (see condition_area_limit).
fn (e &BoundExpr) eval_keeping_warnings(mut conn Connection, data Row, params map[string]Value) !FoldedWarnings {
	warnings := conn.warnings
	warning_count := conn.warning_count
	more_conditions := conn.more_conditions
	condition_area_limit := conn.condition_area_limit
	muted := conn.warnings_muted
	conn.warnings = []
	conn.warnings_muted = false
	conn.condition_area_limit = max_int
	defer {
		conn.warnings = warnings
		conn.warning_count = warning_count
		conn.more_conditions = more_conditions
		conn.condition_area_limit = condition_area_limit
		conn.warnings_muted = muted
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

// start_fold is the value of compiled, when it is a constant expression that
// vsql calculated (see fold). Then it also makes sure that folds has the params,
// for the text of the expression (see keep_fold).
fn (mut c Compiler) start_fold(compiled &BoundExpr) ?Value {
	value := compiled.folded_value()?
	if c.folds.len == 0 {
		c.folds = c.params.clone()
	}
	return value
}

// keep_fold adds the value of a constant expression that vsql calculated (see
// fold) to folds. text is the text of the expression, with the values of the
// constant expressions in it (its pstr with folds). For example, "(1 + 2) * 10"
// adds "1 + 2" (3), then "(3)" (3), then "3 * 10" (30). Thus, fold_text finds
// them in the same order, from the inside out, and shows "30".
//
// An expression that vsql calculates later (it reads a ParamBox), or that
// fails, has no value yet, so EXPLAIN shows its expression.
fn (mut c Compiler) keep_fold(text string, value Value) {
	c.folds[fold_param + text] = value
}

// text_params are the params with the values of folds, for pstr (see
// fold_text).
fn (c &Compiler) text_params() map[string]Value {
	return if c.folds.len == 0 { c.params } else { c.folds }
}

// with_folds is params with the values of folds (see keep_fold). folds also
// has the parameters of the run that compiled the plan. The current ones
// replace them.
fn with_folds(params map[string]Value, folds map[string]Value) map[string]Value {
	if folds.len == 0 {
		return params
	}
	mut all := folds.clone()
	for key, value in params {
		all[key] = value
	}
	return all
}

// fold_text is the value of the constant expression that has the text, when
// vsql calculated it (see keep_fold). If not, it is the text.
fn fold_text(text string, params map[string]Value) string {
	if value := params[fold_param + text] {
		return value.pstr(params)
	}
	return text
}

fn eval_folded(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	mut folded := unsafe { &(e.data as FoldedValue) }
	// A plan that vsql keeps can run again with different parameters (see
	// PlanCache.generation).
	if value := folded.value {
		if folded.generation == conn.plan_cache.generation {
			for warning in folded.warnings {
				conn.add_warning(warning)
			}
			return value
		}
	}

	result := e.args[0].eval_keeping_warnings(mut conn, data, params)!
	for warning in result.warnings {
		conn.add_warning(warning)
	}
	folded.value = result.value
	folded.generation = conn.plan_cache.generation
	folded.warnings = result.warnings
	return result.value
}

fn eval_folded_warnings(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	folded := e.data as FoldedWarnings
	for warning in folded.warnings {
		conn.add_warning(warning)
	}
	return folded.value
}

fn eval_constant(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	return e.data as Value
}

fn eval_deferred_error(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	return (e.data as DeferredError).err
}

const let_op = 'LET'
const let_ref_op = 'LET REF'

// LetSlot is the value of a LET for the row that vsql evaluates now (see Let).
@[heap]
struct LetSlot {
mut:
	value Value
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
	slot &LetSlot
}

struct Let {
	value BoundExpr
	ref   BoundExpr
	slot  &LetSlot = unsafe { nil }
}

// new_let returns a Let for value (see Let). The statement owns the slot (see
// PlanMemory).
fn (mut c Compiler) new_let(value BoundExpr) Let {
	if value.is_simple() {
		return Let{
			value: value
			ref:   value
		}
	}

	slot := c.conn.own(&LetSlot{})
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
	mut result := body
	for i := lets.len - 1; i >= 0; i-- {
		l := lets[i]
		if l.slot != unsafe { nil } {
			result = bound_expr(let_op, result.typ, [l.value, result], LetData{l.slot},
				eval_let)
		}
	}

	return result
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
