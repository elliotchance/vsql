module vsql

// The concept is in ISO/IEC 9075-1:2023, 4.9.2, Determinism and constraints.

// A Compiler compiles the expressions of a statement into functions that
// calculate their values for a row (see CompileResult). Its fields are the
// state of the part of the statement that it compiles now.
struct Compiler {
	tables map[string]&Table
	params map[string]Value @[required]
	// in_sort_key is true while it compiles the <sort key>s of an ORDER BY
	// (see Identifier.compile).
	in_sort_key bool
mut:
	conn &Connection @[required]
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
	aggregates []AggregateFunction
	// next_value_not_allowed is the clause that it compiles (such as "WHERE"),
	// when that clause cannot contain a NEXT VALUE FOR.
	//
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 2
	next_value_not_allowed string
	// case_operands are the fields of the case operand of each simple CASE
	// that it compiles now (the innermost is last), see CaseOperand.
	case_operands [][]CompileResult
	// grouping_columns is set while it compiles the select list of a grouped
	// query. A column reference must then be one of these columns, unless it
	// is in the argument of an aggregate function (in_aggregate).
	//
	// ISO/IEC 9075-2:2023, 7.16, <query specification>, Conformance Rules, 3
	grouping_columns ?[]Column
	in_aggregate     bool
	// recursive_refs is the number of the column references that it compiled
	// to a recursive column (see Column.recursive).
	recursive_refs int
	// aggregated_columns are the column references in the argument of the
	// aggregate function that it compiles now. They show which query the
	// function is an aggregate of (see aggregation_scope).
	aggregated_columns []AggregatedColumn
	// outer_references is the number of the outer references that it compiled
	// (see Identifier.compile_outer), and outer_columns are their names.
	outer_references int
	outer_columns    []Identifier
	// aggregation_query is set while it compiles a VALUES, which is not a query
	// specification, see values_aggregation_query.
	aggregation_query ?int
	// distinct is set while it compiles the select list of a "SELECT DISTINCT".
	distinct bool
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
	// uses_next_value is set when it compiles a NEXT VALUE FOR.
	uses_next_value bool
	// next_value_sort_keys are the select list items that a sort key refers to
	// by name, and that use a NEXT VALUE FOR, see SequenceValuesOperation.
	next_value_sort_keys []ValueExpression
	// restricted is the name of the part that it compiles (such as "a CHECK
	// constraint"). It is set when that part must be deterministic (see
	// check_deterministic) and cannot contain a subquery or a parameter.
	//
	// - A CHECK on a column can use only that column, check_column.
	// - A generation expression cannot use a generated column.
	//   generation_column is the column of the generation expression.
	// - check_columns are the columns that a CHECK or a generation expression
	//   uses (see CheckConstraintDefinition.columns).
	//
	// A parameter is not permitted, so it also cannot be in the
	// <table contents source> of a <table definition>.
	//
	// ISO/IEC 9075-2:2023, 11.3, <table definition>, Syntax Rules, 4
	restricted string
	// retrospective is set while it compiles the search condition of a CHECK.
	// It stops at a part that cannot be a retrospectively deterministic
	// <boolean value expression> (see compile_retrospective).
	retrospective     bool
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
	if c.aggregated_columns.len == 0 {
		return c.aggregation_query or { -1 }
	}

	mut scope := -1
	if c.aggregated_columns.all(it.scope >= 0) {
		for column in c.aggregated_columns {
			if column.scope > scope {
				scope = column.scope
			}
		}
	}

	for column in c.aggregated_columns {
		if column.ungrouped && column.scope != scope {
			return sqlstate_42803(column.name)
		}
	}

	return scope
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
	if c.restricted != '' {
		return sqlstate_42601('${what} cannot be used in ${c.restricted}')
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
fn (mut c Compiler) compile_retrospective(e RowValueConstructorPredicand) !CompileResult {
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
		if !term.compile(mut c)!.typ.typ.is_interval() {
			return e.compile(mut c)!
		}
	}

	restricted := c.restricted
	c.restricted = ''
	defer {
		c.restricted = restricted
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
// NULL (see CompileResult). vsql can compare it with all types, as before when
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

	if !comparable_types(left.typ, right.typ) || (left.typ.is_datetime()
		&& right.typ.is_datetime() && datetime_fields(left.typ) != datetime_fields(right.typ)) {
		return sqlstate_42883('cannot compare ${left} and ${right}')
	}

	if equality {
		c.flag_equality_operands(left, right)
	}

	c.check_time_zone_comparison(left, right)!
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

type CompiledFn = fn (mut conn Connection, data Row, params map[string]Value) !Value

struct CompileResult {
	run          CompiledFn @[required]
	typ          Type       @[required]
	contains_agg bool       @[required]
	// null_parameter is true for a dynamic parameter with the value NULL. Its
	// type is the type of that value. That is not always the type that the
	// expression uses it as (see check_comparison).
	null_parameter bool
	// untyped_parameter is the name of the dynamic parameter (such as "?1")
	// that the expression is. It is set when vsql compiles the expression to
	// find its type, and that type is not known yet (see describe_parameters).
	// A dynamic parameter in parentheses has the same CompileResult, so it is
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
	// is_error is set for ERROR (V414-01), which never has a value. Like an
	// untyped NULL, it takes the type of the other results of a CASE or
	// COALESCE (see compile_error).
	is_error bool
}

fn (c CompileResult) with_agg(contains_agg bool) CompileResult {
	return CompileResult{
		run:               c.run
		typ:               c.typ
		contains_agg:      contains_agg
		constant:          c.constant
		null_parameter:    c.null_parameter
		untyped_parameter: c.untyped_parameter
		parameter:         c.parameter
		parameter:         c.parameter
		is_error:          c.is_error
	}
}

// FoldedValue is the value of a constant expression, after vsql calculated
// it one time (see fold).
@[heap]
struct FoldedValue {
mut:
	value      ?Value
	generation u64
}

// fold returns c with a run that calculates a constant expression only the
// first time, and then returns the same value. vsql calculates it for the
// first row, not when it compiles it. Thus, an error (such as "1 / 0") occurs
// only if there is a row, the same as for an expression that is not constant.
// The value keeps its type, so "1.5 + 1.5" is still a NUMERIC.
//
// An expression that can add a warning (such as a CAST that truncates a
// string) must not be constant. If it is, vsql adds the warning only one
// time.
fn (c CompileResult) fold() CompileResult {
	if !c.constant {
		return c
	}

	run := c.run
	mut folded := &FoldedValue{}
	return CompileResult{
		run:               fn [run, mut folded] (mut conn Connection, data Row, params map[string]Value) !Value {
			// A plan that vsql keeps can run again with different parameters
			// (see PlanCache.generation).
			if value := folded.value {
				if folded.generation == conn.plan_cache.generation {
					return value
				}
			}

			value := run(mut conn, data, params)!
			folded.value = value
			folded.generation = conn.plan_cache.generation
			return value
		}
		typ:               c.typ
		contains_agg:      c.contains_agg
		constant:          true
		null_parameter:    c.null_parameter
		untyped_parameter: c.untyped_parameter
		is_error:          c.is_error
	}
}
