module vsql

// ISO/IEC 9075-2:2023, 7.16, <query specification>
//
// This file contains SELECT, which makes a table from a <table expression>.

struct DerivedColumn {
	expr      ValueExpression
	as_clause Identifier // will be empty if not provided
}

type SelectList = AsteriskExpr | []SelectSublist

type SelectSublist = DerivedColumn | QualifiedAsteriskExpr

type AsteriskExpr = bool

// QualifiedAsteriskExpr is "t.*" in a select list. A "*" alone with other items
// in the select list (V204-01) is a QualifiedAsteriskExpr without a table_name.
// It is all of the columns of all of the tables, the same as AsteriskExpr.
struct QualifiedAsteriskExpr {
	table_name Identifier
}

// is_bare is true for a "*" with other items in the select list (V204-01).
fn (e QualifiedAsteriskExpr) is_bare() bool {
	return e.table_name.entity_name == ''
}

// table_expression is a reference because it can contain a subquery, which is a
// QuerySpecification, and V stores a sum type's value inline.
struct QuerySpecification {
	exprs            SelectList
	table_expression &TableExpression
	offset           ?ValueExpression
	fetch            ?ValueExpression
	// distinct is true for "SELECT DISTINCT". "SELECT ALL" is the same as no
	// <set quantifier>.
	distinct bool
	// without_from is true for a query that has no <from clause>, which is a
	// vsql extension (V201-01). vsql does not use its table_expression. The
	// query reads one row that has no columns (see SingleRowOperation).
	without_from bool
}

fn (mut p Parser) new_query_specification_without_from(exprs []SelectSublist, distinct bool) QuerySpecification {
	return QuerySpecification{
		exprs:            SelectList(exprs)
		table_expression: p.box(TableExpression{
			from_clause: TablePrimary{
				body: Identifier{}
			}
		})
		distinct:         distinct
		without_from:     true
	}
}

fn (e QuerySpecification) pstr(params map[string]Value) string {
	mut s := if e.distinct { 'SELECT DISTINCT ' } else { 'SELECT ' }

	match e.exprs {
		AsteriskExpr {
			s += '*'
		}
		[]SelectSublist {
			mut items := []string{}
			for item in e.exprs {
				items << match item {
					DerivedColumn {
						if item.as_clause.sub_entity_name != '' {
							'${item.expr.pstr(params)} AS ${item.as_clause}'
						} else {
							item.expr.pstr(params)
						}
					}
					QualifiedAsteriskExpr {
						if item.is_bare() { '*' } else { '${item.table_name}.*' }
					}
				}
			}
			s += items.join(', ')
		}
	}

	if e.without_from {
		return s
	}

	return '${s} ${e.table_expression.pstr(params)}'
}

// A SingleRowOperation is the table of a query without a <from clause>. It has
// one row and no columns. Thus, vsql evaluates the select list one time, and
// the select list cannot refer to a column of this query.
struct SingleRowOperation {
mut:
	conn &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &SingleRowOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &SingleRowOperation) connection() &Connection {
	return o.conn
}

fn (o &SingleRowOperation) str() string {
	return 'SINGLE ROW'
}

fn (o &SingleRowOperation) columns() Columns {
	return []Column{}
}

fn (mut o SingleRowOperation) execute(_ []Row) ![]Row {
	return [Row{
		data: RowData{}
	}]
}

// column_reference returns the column if the select list item is only a column
// reference, such as "a" or "t.a". It is none for "a OR b", "a AND b", "NOT a"
// or "a IS TRUE".
fn (e DerivedColumn) column_reference() ?Identifier {
	if e.expr is BooleanValueExpression {
		factor := e.expr.term.factor
		if e.expr.expr != none || e.expr.term.term != none || factor.value != none
			|| factor.inverse {
			return none
		}

		f := factor.expr
		if f is BooleanPredicand {
			if f is NonparenthesizedValueExpressionPrimary {
				if f is &Identifier {
					return *f
				}
			}
		}
	}

	return none
}

// A DistinctOperation removes the duplicate rows for "SELECT DISTINCT". Rows
// are duplicates when all of the values of the select list are equal (two NULLs
// are equal). vsql keeps the first of the duplicate rows, before it applies the
// select list, so that it can still evaluate the ORDER BY.
//
// ISO/IEC 9075-2:2023, 7.16, <query specification>, General Rules, 2.b
struct DistinctOperation {
	params  map[string]Value
	columns Columns
	tables  map[string]&Table
mut:
	conn  &Connection
	exprs []DerivedColumn
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &DistinctOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &DistinctOperation) connection() &Connection {
	return o.conn
}

fn new_distinct_operation(mut conn Connection, params map[string]Value, select_list SelectList, tables map[string]&Table, columns Columns) !&DistinctOperation {
	expr_operation := new_expr_operation(mut conn, params, select_list, tables)!

	// vsql evaluates the select list for each row here, and again for each row
	// that stays. This is safe only because NEXT VALUE FOR is not permitted.
	//
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 2
	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
		clause: .distinct_select_list
	}
	for i, expr in expr_operation.exprs {
		compiled := expr.expr.compile(mut c)!
		check_grouping_operand(mut conn, compiled.typ, 'column ${i + 1} of SELECT DISTINCT')!
	}

	return &DistinctOperation{params, columns, tables, conn, expr_operation.exprs, StepStats{}}
}

fn (o &DistinctOperation) str() string {
	return 'DISTINCT'
}

fn (o &DistinctOperation) columns() Columns {
	return o.columns
}

fn (mut o DistinctOperation) execute(rows []Row) ![]Row {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
		tables: o.tables
	}
	mut compiled := []BoundExpr{}
	for expr in o.exprs {
		compiled << expr.expr.compile(mut c)!
	}

	mut kept_rows := []Row{}
	mut kept_values := RowSet{}
	for row in rows {
		o.conn.begin_row()
		mut values := []Value{}
		o.conn.add_evaluations(compiled.len)
		for expr in compiled {
			values << expr.eval(mut o.conn, row, o.params)!
		}

		if kept_values.find(o.conn, values)! < 0 {
			kept_rows << row
			kept_values.add(values)
		}
	}

	return kept_rows
}

// A RowSet holds rows of values. It finds the row that is a duplicate of a
// different row (see is_duplicate_row) without a comparison with all of the
// rows. Rows that can be duplicates have the same duplicate_key, so RowSet
// compares only those rows.
struct RowSet {
mut:
	rows    [][]Value
	buckets map[string][]int
}

// add adds a row to the end, also if it is a duplicate of a different row.
fn (mut s RowSet) add(values []Value) {
	key := duplicate_key(values)
	s.buckets[key] << s.rows.len
	s.rows << values
}

// candidates returns the positions of the rows (in the order of add) that can
// be duplicates of values. is_duplicate_row must still check each one.
fn (s &RowSet) candidates(values []Value) []int {
	return s.buckets[duplicate_key(values)] or { []int{} }
}

// find returns the position of the first row that is a duplicate of values, or
// -1.
fn (s &RowSet) find(conn &Connection, values []Value) !int {
	conn.add_hash_probe()
	for i in s.candidates(values) {
		if is_duplicate_row(conn, s.rows[i], values)! {
			return i
		}
	}

	return -1
}

// duplicate_key returns the same key for two rows that are duplicates (see
// is_duplicate_row). Rows that are not duplicates can also have the same key:
//
// - Numbers of different types are equal when their values are equal, so they
//   use their approximate value. A DECFLOAT uses its digits without the
//   trailing zeros.
// - A string is equal to the same string with spaces at the end (the PAD SPACE
//   characteristic), and a case-insensitive collation ignores the case. Thus
//   strings use their folded value (see fold_case) without trailing spaces.
// - vsql compares datetimes in UTC, which depends on the session. Thus, all
//   datetimes (and the values of other types) have the same key.
fn duplicate_key(values []Value) string {
	mut key := []string{cap: values.len}
	for value in values {
		if value.is_null {
			key << 'N'
		} else if value.typ.typ == .is_decfloat {
			// Every digit of a DECFLOAT counts, but not its trailing zeros, so 1.5
			// and 1.50 are the same.
			key << value.decfloat_value().normalized_str()
		} else if value.typ.typ.is_number() {
			n := value.as_f64() or { 0 }
			// 0 and -0 are equal, but they are not the same string.
			key << if n == 0 { '0' } else { n.str() }
		} else if value.typ.typ.is_string() {
			key << fold_case(value.string_value().trim_right(' '))
		} else if value.typ.typ == .is_boolean {
			key << value.bool_value().str()
		} else if value.typ.typ == .is_json {
			// Two JSON values are equal when they have the same key.
			mut json_key := new_empty_bytes()
			write_key_json(mut json_key, jsonb_root(value.string_value()))
			key << json_key.bytes().bytestr()
		} else {
			key << ''
		}
	}

	return key.join('\x00')
}

// is_duplicate_row is true if each value is equal. Unlike =, two NULLs are
// duplicates (ISO/IEC 9075-2:2023, 4.2.5, Properties of distinct).
fn is_duplicate_row(conn &Connection, a []Value, b []Value) !bool {
	for i, value in a {
		if value.is_null || b[i].is_null {
			if value.is_null != b[i].is_null {
				return false
			}
			continue
		}

		if compare(conn, value, b[i])! != .is_equal {
			return false
		}
	}

	return true
}

// is_same_expr is true when the select list item and the sort key are the
// same expression (see same_expr), such as "t.x + 1" and "(x + 1)". vsql
// compiles them only to compare them, so an error means that they are not the
// same.
fn (c Compiler) is_same_expr(item ValueExpression, sort_key ValueExpression) bool {
	mut compiler := Compiler{
		conn:    c.conn
		params:  c.params
		tables:  c.tables
		context: c.context
	}
	a := item.compile(mut compiler) or { return false }
	b := sort_key.compile(mut compiler) or { return false }

	return same_expr(a, b)
}

// set_distinct_columns sets the columns that a sort key can use with SELECT
// DISTINCT, which are the columns of the select list. vsql replaces a sort key
// that is also in the select list (such as "ORDER BY a + b" for "SELECT
// DISTINCT a + b") with that column, so it can use all columns.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 26.d
fn (mut c Compiler) set_distinct_columns(body SimpleTable, sort_key ValueExpression) ! {
	c.distinct_columns = none
	if body !is QuerySpecification {
		return
	}

	query := body as QuerySpecification
	if !query.distinct {
		return
	}

	mut columns := []Column{}
	match query.exprs {
		AsteriskExpr {
			// Every column is in the select list.
			return
		}
		[]SelectSublist {
			for item in query.exprs {
				match item {
					DerivedColumn {
						if item.expr.pstr(c.params) == sort_key.pstr(c.params)
							|| c.is_same_expr(item.expr, sort_key) {
							return
						}
						if column := item.column_reference() {
							columns << group_column(column, c.tables)!
						}
					}
					QualifiedAsteriskExpr {
						for table in qualified_asterisk_tables(item, mut c.conn, c.tables)! {
							columns << table.columns
						}
					}
				}
			}
		}
	}

	c.distinct_columns = columns
}

// select_sublist_list is the <select sublist>s of a <select list>, separated by
// commas.
fn (mut p Parser) select_sublist_list() ![]SelectSublist {
	mut exprs := []SelectSublist{}
	exprs << p.select_sublist()!
	for p.accept(token_operator_comma) {
		exprs << p.select_sublist()!
	}

	return exprs
}

// at_qualified_asterisk reports whether the next tokens are names separated by
// periods, followed by ".*".
fn (mut p Parser) at_qualified_asterisk() bool {
	mut i := 0
	for p.peek_at(i) == token_literal_identifier || is_non_reserved_word(p.peek_at(i)) {
		if p.peek_at(i + 1) == token_operator_period_asterisk {
			return true
		}
		if p.peek_at(i + 1) != token_operator_period {
			return false
		}
		i += 2
	}

	return false
}

// query_specification is a <query specification>. A query without a FROM is
// not in the standard (V201-01), and cannot have an asterisk alone. An
// asterisk alone with other items is also not in the standard (V204-01).
fn (mut p Parser) query_specification() !QuerySpecification {
	query, _ := p.query_specification_into(false)!

	return query
}

// query_specification_into is query_specification. If has_into is true, there
// must be an INTO after the select list, and it also returns the targets (see
// select_statement_single_row).
fn (mut p Parser) query_specification_into(has_into bool) !(QuerySpecification, []Identifier) {
	p.expect(token_select)!
	distinct := p.set_quantifier() or { false }

	exprs := p.select_sublist_list()!
	mut targets := []Identifier{}
	if has_into {
		p.expect(token_into)!
		targets = p.select_target_list()!
	}

	mut select_list := SelectList(exprs)
	for item in exprs {
		if item is QualifiedAsteriskExpr && item.is_bare() {
			if exprs.len == 1 {
				select_list = SelectList(AsteriskExpr(true))
			} else {
				p.flag(vsql_asterisk_with_other_items)
			}
			return QuerySpecification{
				exprs:            select_list
				table_expression: p.box_result(p.table_expression()!)
				distinct:         distinct
			}, targets
		}
	}

	if p.peek() != token_from {
		p.flag(vsql_select_without_from)
		return p.new_query_specification_without_from(exprs, distinct), targets
	}

	return QuerySpecification{
		exprs:            select_list
		table_expression: p.box_result(p.table_expression()!)
		distinct:         distinct
	}, targets
}

// select_sublist is a <select sublist>: a <derived column>, or a <qualified
// asterisk> (an identifier chain followed by ".*"). A <derived column> can have
// a name, with AS or without it. A bare "*" is also accepted here, see
// query_specification.
fn (mut p Parser) select_sublist() !SelectSublist {
	if p.accept(token_operator_asterisk) {
		return SelectSublist(QualifiedAsteriskExpr{})
	}

	if p.at_qualified_asterisk() {
		chain := p.identifier_chain()!
		p.expect(token_operator_period_asterisk)!
		return SelectSublist(QualifiedAsteriskExpr{new_table_identifier(chain.identifier)!})
	}

	expr := p.value_expression()!
	if p.accept(token_as) || p.at_identifier() {
		return SelectSublist(DerivedColumn{expr, p.column_name()!})
	}

	return SelectSublist(DerivedColumn{expr, Identifier{}})
}
