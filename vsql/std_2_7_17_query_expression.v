module vsql

import math
import time

// ISO/IEC 9075-2:2023, 7.17, <query expression>
//
// This file contains the query expressions, such as UNION, WITH and ORDER BY.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.17.3, Derived tables

struct QueryExpression {
	body   SimpleTable
	fetch  ?FetchFirstClause
	offset ?ValueSpecification
	order  []SortSpecification
	// updatability is the <updatability clause> of a <dynamic select statement>
	// (see cursor_specification). vsql uses it only when a cursor opens the
	// statement (see PreparedStmt.open_cursor). It is always none for other
	// queries, also for a subquery.
	updatability ?UpdatabilityClause
	// with_list is the <with list> of the <with clause>, if there is one. The
	// parser replaces each <query name> that a query reads with the query that
	// it names (see table_or_query_name_primary). Thus, vsql uses with_list
	// only to check the queries (see WithListElement.check).
	with_list []WithListElement
	// with_recursive is true when the <with clause> contains RECURSIVE.
	with_recursive bool
	// show is true for the query of a SHOW (see show_statement). The SQL
	// Flagger does not look at this query, because the statement does not
	// have it in it.
	show bool
}

// WithListElement is a <with list element>, which is a query with a name (and
// optionally names for its columns) that the rest of the <query expression> can
// read like a table.
struct WithListElement {
	// name only has a sub_entity_name, like a correlation name.
	name    Identifier
	columns []Identifier
	query   QueryExpression
	// recursive_query is only set for an element of a WITH RECURSIVE, see
	// RecursiveQuery.
	recursive_query &RecursiveQuery = unsafe { nil }
	// with_key identifies an element that is not of a WITH RECURSIVE (see
	// key).
	with_key &WithKey = unsafe { nil }
}

// WithKey identifies a <with list element> by its address (see
// WithListElement.key).
@[heap]
struct WithKey {
mut:
	// reads is the number of <query name>s in the statement that read the
	// query (see table_or_query_name_primary). A query that has only one read
	// can change its result for that read (see WithResult.single_read).
	reads int
}

// key identifies the <with list element> in Connection.with_results. All of
// its copies have the same key.
fn (e WithListElement) key() voidptr {
	if e.recursive_query != unsafe { nil } {
		return voidptr(e.recursive_query)
	}

	return voidptr(e.with_key)
}

// WithResult is the result of the query of a <with list element>. The result
// is the same each time that the <query expression> with the <with clause>
// reads the name. vsql runs the query only at the first read of its name, each
// time that it runs the <query expression> (for example, for each row of a
// query that contains a subquery with a WITH). See Plan.execute.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, General Rules, 1.b
@[heap]
struct WithResult {
	// single_read is true when only one <query name> in the statement reads
	// the query (see WithKey.reads). That read can then change the query, such
	// as with its WHERE clause (see pushed_down_query). The result of a query
	// that has more than one read must be the same for each of them.
	single_read bool
mut:
	done bool
	rows []Row
	// hash_tables are the hash tables of the rows, by WithLookup.key. vsql
	// makes each of them again when it runs the query again (see Plan.execute).
	hash_tables map[string]WithHashTable
}

// A RecursiveQuery is a <with list element> of a WITH RECURSIVE. All of the
// names of the <with list> are in scope in all of its queries (see
// start_recursive_with). Thus, a query can read itself, or a query that comes
// after it. While the parser reads the <with list>, it does not know which
// queries are recursive. Thus, each <query name> that refers to the query in
// the <with list> is a RecursiveQueryReference. These references all share
// this RecursiveQuery (see table_or_query_name_primary).
@[heap]
struct RecursiveQuery {
mut:
	name    Identifier
	columns []Identifier
	query   QueryExpression
	// parsed is true after the parser reads its query.
	parsed bool
	// reads are the queries of the same <with list> that its query reads (it
	// depends immediately on them).
	reads []&RecursiveQuery
	// stratum has the queries of the <with list> that are strongly connected
	// with it (also itself). recursive is true when it is in a cycle (it reads
	// itself, possibly through other queries). See finish_recursive_with.
	stratum   []&RecursiveQuery
	recursive bool
}

// A RecursiveQueryReference is a <query name> that refers to a RecursiveQuery.
// from is the RecursiveQuery that contains the reference in its query, if
// there is one. When the query that it refers to is in the same stratum as
// from, it reads the rows of the previous iteration (see
// RecursiveUnionOperation). If not, it reads the result of the RecursiveQuery.
struct RecursiveQueryReference {
	query &RecursiveQuery
	from  &RecursiveQuery = unsafe { nil }
}

// working is true when the reference reads the rows of the previous iteration
// of its query, in a query of the same stratum.
fn (r RecursiveQueryReference) working() bool {
	return r.from != unsafe { nil } && r.from.stratum.any(it == r.query)
}

// add_with_list_element adds element to list, the <with list> that the parser
// reads now. Its name is in scope from now, for the remaining part of the
// <with list> and the <query expression body> (until with_query_expression).
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.c and 3.i.i
fn (mut p Parser) add_with_list_element(list []WithListElement, element WithListElement) ![]WithListElement {
	for other in list {
		if other.name.sub_entity_name == element.name.sub_entity_name {
			return sqlstate_42601('WITH query ${element.name.sub_entity_name} is specified more than once')
		}
	}

	mut new_element := element
	if new_element.recursive_query == unsafe { nil } {
		new_element = WithListElement{
			...element
			with_key: p.box(WithKey{})
		}
	}

	if list.len == 0 {
		p.with_scopes << []WithListElement{}
	}
	p.with_scopes[p.with_scopes.len - 1] << new_element

	mut new_list := list.clone()
	new_list << new_element

	return new_list
}

// with_query_expression is the <query expression> that has a <with clause>. The
// names of its <with list> are no longer in scope.
fn (mut p Parser) with_query_expression(list []WithListElement, query QueryExpression) QueryExpression {
	p.with_scopes.pop()

	return QueryExpression{
		...query
		with_list:      list
		with_recursive: list.any(it.recursive_query != unsafe { nil })
	}
}

// start_recursive_with starts the <with list> of a WITH RECURSIVE. The scope of
// each of its names is all of the <with list> (and the query after it). Thus,
// the parser finds them before it reads the <with list> (see
// recursive_query_names). A WITH RECURSIVE cannot be in the query of a
// different WITH RECURSIVE. names_after is false for a CREATE RECURSIVE VIEW,
// which has only its own name.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.e, 3.g and
// 3.i.ii
fn (mut p Parser) start_recursive_with(names_after bool) ! {
	for scope in p.with_scopes {
		for element in scope {
			if element.recursive_query != unsafe { nil } && !element.recursive_query.parsed {
				return sqlstate_42601('WITH RECURSIVE query ${element.name.sub_entity_name} cannot contain a WITH RECURSIVE')
			}
		}
	}
	mut scope := []WithListElement{}
	if names_after {
		for name in p.recursive_query_names()! {
			if scope.any(it.name.sub_entity_name == name.sub_entity_name) {
				continue
			}
			scope << WithListElement{
				name:            name
				recursive_query: p.box(RecursiveQuery{
					name: name
				})
			}
		}
	}
	p.with_scopes << scope
}

// recursive_query_names returns the <query name>s of the <with list> after the
// WITH RECURSIVE that the parser read last. It finds them when it skips the
// tokens of each <with list element>:
//
// - A name.
// - A column list in parentheses (if there is one).
// - AS and a query in parentheses.
// - A comma, if there is a next element.
//
// If the tokens are different, the names stop there, and the parser finds the
// error.
fn (p Parser) recursive_query_names() ![]Identifier {
	mut i := p.pos
	mut names := []Identifier{}
	for i < p.tokens.len {
		token := p.tokens[i].token
		name := if token == token_literal_identifier {
			p.tokens[i].identifier(p.text)
		} else if is_non_reserved_word(token) {
			token_labels[token]
		} else {
			break
		}
		names << new_column_identifier(name)!
		i++
		if i < p.tokens.len && p.tokens[i].token == token_operator_left_paren {
			i = p.after_parentheses(i)
		}
		if i >= p.tokens.len || p.tokens[i].token != token_as {
			break
		}
		i++
		if i >= p.tokens.len || p.tokens[i].token != token_operator_left_paren {
			break
		}
		i = p.after_parentheses(i)
		if i >= p.tokens.len || p.tokens[i].token != token_operator_comma {
			break
		}
		i++
	}

	return names
}

// after_parentheses is the position of the token after the right parenthesis
// that matches the left parenthesis at i.
fn (p Parser) after_parentheses(i int) int {
	mut depth := 0
	mut j := i
	for j < p.tokens.len {
		match p.tokens[j].token {
			token_operator_left_paren, token_operator_left_paren_asterisk { depth++ }
			token_operator_right_paren { depth-- }
			else {}
		}
		j++
		if depth == 0 {
			break
		}
	}

	return j
}

// add_recursive_query_name is the <query name> of a <with list element> of a
// WITH RECURSIVE, which is already in scope (see start_recursive_with). Its
// query is parsed next.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.c and 3.i.ii
fn (mut p Parser) add_recursive_query_name(name Identifier) !&RecursiveQuery {
	for element in p.with_scopes[p.with_scopes.len - 1] {
		if element.name.sub_entity_name == name.sub_entity_name {
			if element.recursive_query.parsed {
				return sqlstate_42601('WITH query ${name.sub_entity_name} is specified more than once')
			}
			p.parsing_recursive_query = element.recursive_query

			return element.recursive_query
		}
	}

	// A CREATE RECURSIVE VIEW is not in scope yet.
	query := p.box(RecursiveQuery{
		name: name
	})
	p.with_scopes[p.with_scopes.len - 1] << WithListElement{
		name:            name
		recursive_query: query
	}
	p.parsing_recursive_query = query

	return query
}

// finish_recursive_with is the end of the <with list> of a WITH RECURSIVE. The
// parser now knows the queries that each query reads (the query name
// dependency graph). Thus, it finds the strata (the strongly connected
// queries), and the queries that are recursive.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.j.ii,
// 3.j.ii.1, 3.j.ii.2, 3.j.iii, 3.j.iv, 3.j.v and 3.j.vi
fn finish_recursive_with(list []WithListElement) {
	mut queries := list.map(it.recursive_query)

	// reaches[i][j] is true when query i depends on query j, immediately or
	// through other queries.
	mut reaches := [][]bool{len: queries.len, init: []bool{len: queries.len}}
	for i, query in queries {
		mut stack := query.reads.clone()
		for stack.len > 0 {
			next := stack.pop()
			j := queries.index(next)
			if j < 0 || reaches[i][j] {
				continue
			}
			reaches[i][j] = true
			stack << next.reads
		}
	}

	for i, mut query in queries {
		query.recursive = reaches[i][i]
		query.stratum = [query]
		for j, other in queries {
			if j != i && reaches[i][j] && reaches[j][i] {
				query.stratum << other
			}
		}
	}
}

// recursive_with_needs_columns is the error for a <with list element> of a WITH
// RECURSIVE without a <with column list>.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.j.i
fn recursive_with_needs_columns(query RecursiveQuery) IError {
	return sqlstate_42601('WITH RECURSIVE query ${query.name.sub_entity_name} needs a column list')
}

// table_or_query_name_primary is the <table primary> of a <table or query name>.
// A name without a qualifier that is a <query name> in scope (the innermost
// one) is the query that it names. vsql reads that query like a derived table,
// with the <query name> as its correlation name. Other names are tables.
//
// Each read of the name has the same result (see WithResult).
//
// ISO/IEC 9075-2:2023, 4.17.4, Transient tables
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, General Rules, 3
// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 9.a.i and 9.a.iii
// ISO/IEC 9075-2:2023, 7.6, <table reference>, General Rules, 2.a
// ISO/IEC 9075-2:2023, 7.17, <query expression>, General Rules, 1, 1.b and 1.c
fn (mut p Parser) table_or_query_name_primary(name Identifier, correlation Correlation) TablePrimary {
	if name.catalog_name == '' && name.schema_name == '' {
		for i := p.with_scopes.len - 1; i >= 0; i-- {
			for element in p.with_scopes[i] {
				if element.name.sub_entity_name != name.entity_name {
					continue
				}

				// The queries of the <with list> read a query of a WITH
				// RECURSIVE by its name. When the query is recursive, the
				// query after the <with list> also reads it by its name.
				if element.recursive_query != unsafe { nil } {
					mut query := element.recursive_query
					mut from := p.parsing_recursive_query
					if from != unsafe { nil } && !from.reads.any(it == query) {
						from.reads << query
					}
					if from != unsafe { nil } || query.recursive {
						return TablePrimary{
							body:        RecursiveQueryReference{query, from}
							with_query:  voidptr(query)
							correlation: Correlation{
								name:    if correlation.name.sub_entity_name != '' {
									correlation.name
								} else {
									element.name
								}
								columns: correlation.columns
							}
						}
					}
				}

				// An element of a WITH RECURSIVE has no WithKey.
				if element.with_key != unsafe { nil } {
					mut key := element.with_key
					key.reads++
				}

				return TablePrimary{
					body:        element.query
					with_query:  element.key()
					correlation: Correlation{
						name:    if correlation.name.sub_entity_name != '' {
							correlation.name
						} else {
							element.name
						}
						columns: if correlation.columns.len > 0 {
							correlation.columns
						} else {
							element.columns
						}
					}
				}
			}
		}
	}

	return TablePrimary{
		body:        name
		correlation: correlation
	}
}

// check checks the query of a <with list element>, also when no query reads
// it.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3 and 3.d
fn (element WithListElement) check(params map[string]Value, mut conn Connection) ! {
	names := conn.enter_names(conn.own(&NameScope{
		...*conn.name_scope
		next_value_not_allowed: conn.name_scope.not_allowed_in('a WITH query')
		in_derived_table:       true
	}))
	defer {
		conn.leave_names(names)
	}

	plan_id := if element.recursive_query != unsafe { nil } && element.recursive_query.recursive {
		recursive_query_plan(element.recursive_query, params, mut conn)!
	} else {
		create_query_expression_plan(element.query, params, mut conn, Correlation{})!
	}
	columns := conn.plan(plan_id).columns()
	name := element.name.sub_entity_name

	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.d.ii
	if element.columns.len > 0 {
		if element.columns.len != columns.len {
			return sqlstate_42601('WITH query ${name} has ${element.columns.len} columns, but its query has ${columns.len}')
		}
		for i, column in element.columns {
			if element.columns[..i].any(it.sub_entity_name == column.sub_entity_name) {
				return sqlstate_42601('column ${column.sub_entity_name} is specified more than once')
			}
		}
		return
	}

	// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.d.i
	for i, column in columns {
		if columns[..i].any(it.name.sub_entity_name == column.name.sub_entity_name) {
			return sqlstate_42601('WITH query ${name} has more than one column named ${column.name.sub_entity_name}, so it needs a column list')
		}
	}
}

fn (e QueryExpression) pstr(params map[string]Value) string {
	mut s := e.body.pstr(params)

	if e.order.len > 0 {
		mut specs := []string{}
		for spec in e.order {
			specs << spec.pstr(params)
		}
		s += ' ORDER BY ${specs.join(', ')}'
	}

	if offset := e.offset {
		s += ' OFFSET ${offset.pstr(params)} ROWS'
	}

	if fetch := e.fetch {
		s += ' ${fetch.pstr(params)}'
	}

	return s
}

// FetchFirstClause is a <fetch first clause>, or a LIMIT. count is the <fetch
// first row count>, or the <fetch first percentage> when percent is true.
// with_ties also keeps the rows after the last one that are its peers in the
// ORDER BY.
struct FetchFirstClause {
	count     ValueSpecification
	percent   bool
	with_ties bool
}

fn (e FetchFirstClause) pstr(params map[string]Value) string {
	percent := if e.percent { ' PERCENT' } else { '' }
	ending := if e.with_ties { 'WITH TIES' } else { 'ONLY' }

	return 'FETCH FIRST ${e.count.pstr(params)}${percent} ROWS ${ending}'
}

// QuerySetOperator is the UNION, EXCEPT or INTERSECT of a SetOperation.
struct QuerySetOperator {
	op  string
	all bool
}

// SetOperation is "<left> UNION <right>", "<left> EXCEPT <right>" or
// "<left> INTERSECT <right>". Each side is a reference because it can contain
// another SetOperation, and V stores a sum type's value inline.
struct SetOperation {
	left  &QueryExpression
	op    string // UNION, EXCEPT or INTERSECT
	all   bool   // DISTINCT is the default (Syntax Rule 6).
	right &QueryExpression
}

fn (e SetOperation) pstr(params map[string]Value) string {
	op := if e.all { '${e.op} ALL' } else { e.op }

	// A set operation is left associative. Thus, a set operation on the right
	// was in parentheses (or it is an INTERSECT, where they do not change
	// anything). A UNION or EXCEPT on the left of an INTERSECT was in
	// parentheses, because vsql evaluates INTERSECT first.
	right := if e.right.body is SetOperation {
		'(${e.right.pstr(params)})'
	} else {
		e.right.pstr(params)
	}

	left_body := e.left.body
	left := if e.op == 'INTERSECT' && left_body is SetOperation && left_body.op != 'INTERSECT' {
		'(${e.left.pstr(params)})'
	} else {
		e.left.pstr(params)
	}

	return '${left} ${op} ${right}'
}

// new_set_operation is a set operation of two sides. The statement owns the
// queries of the sides (see Parser.box).
fn (mut p Parser) new_set_operation(left SimpleTable, op string, all bool, right SimpleTable) SimpleTable {
	return SimpleTable(SetOperation{
		left:  p.box(QueryExpression{
			body: left
		})
		op:    op
		all:   all
		right: p.box(QueryExpression{
			body: right
		})
	})
}

// ParenthesizedQueryExpression is a <query primary> with its own ORDER BY,
// OFFSET or FETCH FIRST, such as "(SELECT ... FETCH FIRST 1 ROW ONLY) UNION
// ...".
struct ParenthesizedQueryExpression {
	expr &QueryExpression
}

fn (e ParenthesizedQueryExpression) pstr(params map[string]Value) string {
	return '(${e.expr.pstr(params)})'
}

// new_parenthesized_query_expression returns the body of a parenthesized
// <query expression>, unless it needs to be evaluated before an outer ORDER BY,
// OFFSET or FETCH FIRST.
fn (mut p Parser) new_parenthesized_query_expression(expr QueryExpression) SimpleTable {
	if expr.order.len == 0 && expr.offset == none && expr.fetch == none {
		return expr.body
	}

	return SimpleTable(ParenthesizedQueryExpression{p.box(expr)})
}

// writes must be true if the query changes the database (see
// PreparedStmt.writes).
fn (stmt QueryExpression) execute(mut conn Connection, params map[string]Value, elapsed_parse time.Duration, writes bool) !Result {
	t := start_timer()

	if writes {
		conn.open_write_connection()!
	} else {
		conn.open_read_connection()!
	}
	defer {
		if writes {
			conn.release_write_connection()
		} else {
			conn.release_read_connection()
		}
	}

	outer_running := conn.kept_plan_scope()
	defer {
		conn.end_kept_plan_scope(outer_running)
	}
	mut plan := conn.plan(conn.cached_plan(stmt, params)!)
	conn.set_last_explain(plan)

	rows := plan.execute([]Row{})!

	return new_result(plan.columns(), rows, elapsed_parse, t.elapsed())
}

fn (stmt QueryExpression) explain(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	mut plan := conn.plan(create_plan(stmt, params, mut conn)!)
	conn.set_last_explain(plan)

	return plan.explain(elapsed_parse, conn.cost_weights()!)
}

struct OrderOperation {
	order   []SortSpecification
	params  map[string]Value
	columns Columns
	tables  map[string]&Table
	// result_columns is what a name in a sort key can be, see set_result_columns.
	result_columns map[string][]ValueExpression
mut:
	conn &Connection
	// row_limit is the most rows that the sort needs to keep, or 0 for all of
	// them. A LIMIT after the sort sets it (see Plan.execute_rows). Then the
	// sort keeps the first rows in a sorted list, and does not sort all of the
	// rows (top-N).
	row_limit int
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &OrderOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &OrderOperation) connection() &Connection {
	return o.conn
}

fn new_order_operation(order []SortSpecification, params map[string]Value, conn &Connection, columns Columns, tables map[string]&Table, result_columns map[string][]ValueExpression) &OrderOperation {
	return &OrderOperation{
		order:          order
		params:         params
		columns:        columns
		tables:         tables
		result_columns: result_columns
		conn:           conn
	}
}

// sort_rows returns the rows of a group in the order of an aggregate function.
fn (mut c Compiler) sort_rows(order []SortSpecification, rows []Row) ![]Row {
	mut memory := AstBoxes{}
	columns := []Column{}
	result_columns := map[string][]ValueExpression{}
	mut operation := own_in(mut memory, new_order_operation(order, c.params, c.conn, columns,
		c.tables, result_columns))
	return operation.execute(rows)
}

// set_result_columns sets the columns of the result that a name in an ORDER BY
// can refer to, with the expression of each column. vsql evaluates a sort key
// before the select list, on the row that the select list uses. Thus, vsql
// evaluates the name as that expression. More than one column can have the
// same name. Then a sort key that uses the name is ambiguous. The name of an
// unnamed column is implementation-dependent, so it does not hide a column of
// a table.
//
// Without a query specification, vsql compiles the sort keys only against the
// columns of the result, so the expression is only the name.
//
// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 9.a.i and 9.c
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 26
fn (mut c Compiler) set_result_columns(body SimpleTable, columns Columns) ! {
	exprs := if body is QuerySpecification {
		operation := new_expr_operation(mut c.conn, c.params, body.exprs, c.tables)!
		operation.exprs
	} else {
		columns.map(column_derived_column(mut c.conn, Column{
			name: Identifier{
				sub_entity_name: it.name.sub_entity_name
			}
		}))
	}

	c.result_columns = map[string][]ValueExpression{}
	for i, column in columns {
		if !column.unnamed {
			c.result_columns[column.name.sub_entity_name] << exprs[i].expr
		}
	}
}

fn (o &OrderOperation) str() string {
	mut specs := []string{}
	for spec in o.order {
		specs << spec.pstr(o.params)
	}

	return 'ORDER BY ${specs.join(', ')}'
}

fn (o &OrderOperation) columns() Columns {
	// The sort does not change the columns, so they are the columns of the
	// previous operation.
	return o.columns
}

fn (mut o OrderOperation) execute(rows []Row) ![]Row {
	// One row does not need a sort, so vsql does not evaluate its sort keys.
	if rows.len < 2 {
		return rows
	}

	// Each sort key is compiled once, and evaluated once for each row, rather
	// than for each comparison.
	mut c := Compiler{
		conn:           o.conn
		params:         o.params
		tables:         o.tables
		result_columns: o.result_columns
	}
	mut compiled := []BoundExpr{cap: o.order.len}
	for spec in o.order {
		compiled << spec.expr.compile(mut c)!
	}

	mut keys := [][]Value{cap: rows.len}
	o.conn.add_evaluations(rows.len * compiled.len)
	for row in rows {
		mut key := []Value{cap: compiled.len}
		for e in compiled {
			key << e.eval(mut o.conn, row, o.params)!
		}
		keys << key
	}

	// A LIMIT after the sort needs only the first rows. vsql keeps them in a
	// sorted list as it reads the rows, and sorts only those (top-N). A row
	// that is equal to the last row of the list comes after it in the sort.
	// This is because the sort is stable and vsql read that row later. Thus,
	// the list has the same rows in the same order as sorting all of the rows
	// and keeping the first ones (see Plan.execute_rows).
	if o.row_limit > 0 && o.row_limit < rows.len {
		mut positions := []int{}
		mut kept := [][]Value{}
		for i, key in keys {
			if positions.len == o.row_limit
				&& sort_keys_cmp(o.conn, key, kept[kept.len - 1], o.order)! >= 0 {
				continue
			}
			// Find the first kept row that is after this one. Then the rows that
			// are equal to it stay before it (the sort is stable).
			mut lo := 0
			mut hi := kept.len
			for lo < hi {
				mid := (lo + hi) / 2
				if sort_keys_cmp(o.conn, kept[mid], key, o.order)! <= 0 {
					lo = mid + 1
				} else {
					hi = mid
				}
			}
			positions.insert(lo, i)
			kept.insert(lo, key)
			if positions.len > o.row_limit {
				positions.pop()
				kept.pop()
			}
		}

		return positions.map(rows[it])
	}

	// A merge sort is O(n log n) and stable. Thus, rows that are equal for all
	// of the sort keys (peers) stay in the order that vsql read them. It sorts
	// the positions of the rows, so it can return the error of a comparison
	// immediately.
	mut positions := []int{len: rows.len, init: index}
	mut buffer := []int{len: rows.len}
	mut width := 1
	for width < rows.len {
		for lo := 0; lo < rows.len - width; lo += 2 * width {
			mid := lo + width
			hi := if mid + width < rows.len { mid + width } else { rows.len }
			mut i := lo
			mut j := mid
			mut k := lo
			for i < mid && j < hi {
				// The sort takes a row from the right half only if it is
				// strictly less.
				if sort_keys_cmp(o.conn, keys[positions[j]], keys[positions[i]], o.order)! < 0 {
					buffer[k] = positions[j]
					j++
				} else {
					buffer[k] = positions[i]
					i++
				}
				k++
			}
			for i < mid {
				buffer[k] = positions[i]
				i++
				k++
			}
			for j < hi {
				buffer[k] = positions[j]
				j++
				k++
			}
			for x in lo .. hi {
				positions[x] = buffer[x]
			}
		}
		width *= 2
	}

	return positions.map(rows[it])
}

// sort_keys_cmp compares the values of the sort keys of two rows.
fn sort_keys_cmp(conn &Connection, left []Value, right []Value, specs []SortSpecification) !int {
	// vsql compares the sort keys one after the other. The first sort key that
	// is not equal sets the order of the two rows. vsql compares the values
	// like a <comparison predicate> with < (or > for DESC):
	//
	// - Two null values are equal.
	// - A null value is before all other values for NULLS FIRST, or after them
	//   for NULLS LAST, for each direction.
	// - The implementation-defined default <null ordering> is NULLS FIRST for
	//   ASC and NULLS LAST for DESC (see new_sort_specification).
	// - Rows that are equal for all of the sort keys (peers) are in an
	//   implementation-dependent order. This is the order that vsql read them,
	//   because the merge sort in OrderOperation.execute is stable.
	//
	// ISO/IEC 9075-2:2023, 10.10, <sort specification list>, Syntax Rules, 2 and 3
	// ISO/IEC 9075-2:2023, 10.10, <sort specification list>, General Rules, 1
	for i, spec in specs {
		if left[i].is_null && right[i].is_null {
			continue
		}

		if left[i].is_null && !right[i].is_null {
			return if spec.nulls_first { -1 } else { 1 }
		}

		if !left[i].is_null && right[i].is_null {
			return if spec.nulls_first { 1 } else { -1 }
		}

		cmp := compare(conn, left[i], right[i])!
		if cmp == .is_equal {
			continue
		}

		if cmp == .is_less {
			return if spec.is_asc { -1 } else { 1 }
		}

		return if spec.is_asc { 1 } else { -1 }
	}

	return 0
}

// A LimitOperation applies the OFFSET, and the FETCH FIRST (or LIMIT), to the
// rows.
struct LimitOperation {
	fetch   ?FetchFirstClause
	offset  ?ValueSpecification
	params  map[string]Value
	columns Columns
mut:
	conn &Connection
	// vsql needs order, tables and result_columns to evaluate the sort keys of
	// a row (see OrderOperation). It uses them to find the peers for WITH
	// TIES.
	order          []SortSpecification
	tables         map[string]&Table
	result_columns map[string][]ValueExpression
	// keep_offset is true when the rows that OFFSET skips are also kept. A
	// later LimitOperation then skips them (see push_down_order).
	keep_offset bool
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &LimitOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &LimitOperation) connection() &Connection {
	return o.conn
}

fn new_limit_operation(fetch ?FetchFirstClause, offset ?ValueSpecification, params map[string]Value, mut conn Connection, columns Columns) &LimitOperation {
	return conn.own(&LimitOperation{
		fetch:   fetch
		offset:  offset
		params:  params
		columns: columns
		conn:    conn
	})
}

fn (o &LimitOperation) str() string {
	mut s := ''

	if offset := o.offset {
		s = 'OFFSET ${offset.pstr(o.params)} ROWS'
	}

	if fetch := o.fetch {
		s += ' ${fetch.pstr(o.params)}'
	}

	return s.trim_space()
}

fn (o &LimitOperation) columns() Columns {
	// The limit does not change the columns, so they are the columns of the
	// previous operation.
	return o.columns
}

fn (mut o LimitOperation) execute(rows []Row) ![]Row {
	mut c := Compiler{
		conn:   o.conn
		params: o.params
	}
	mut offset := i64(0)
	if off := o.offset {
		count := off.compile(mut c)!
		offset = row_count('OFFSET', count.eval(mut o.conn, Row{}, o.params)!)!

		// General Rule 6b: The offset must not be negative.
		if offset < 0 {
			return sqlstate_2201x()
		}

		if offset >= rows.len && !o.keep_offset {
			return []Row{}
		}
	}

	// The percentage is of all of the rows, before the OFFSET skips rows
	// (General Rules, 7.b.ii).
	mut fetch := i64(rows.len)
	if f := o.fetch {
		count := f.count.compile(mut c)!
		value := count.eval(mut o.conn, Row{}, o.params)!
		fetch = if f.percent {
			fetch_percentage(value, rows.len)!
		} else {
			row_count('FETCH FIRST', value)!
		}

		// The number of rows must be one or more (General Rules, 7.c).
		if fetch < 1 {
			return sqlstate_2201w()
		}
	}

	if fetch >= rows.len - offset {
		fetch = rows.len - offset
	}

	mut end := int(offset + fetch)
	if f := o.fetch {
		if f.with_ties && end < rows.len {
			end = o.end_of_peers(rows, end)!
		}
	}
	if o.keep_offset {
		return rows[..end]
	}

	return rows[offset..end]
}

// max_rows is the number of rows (OFFSET + FETCH) that execute uses from the
// start of the rows. It is max_int if execute can use all of the rows: with no
// FETCH, a percentage, WITH TIES, or a count that execute rejects (execute then
// raises the exception). An error from the value of a count is the same error
// that execute raises.
fn (mut o LimitOperation) max_rows() !int {
	f := o.fetch or { return max_int }
	if f.percent || f.with_ties {
		return max_int
	}

	mut c := Compiler{
		conn:   o.conn
		params: o.params
	}
	mut offset := i64(0)
	if off := o.offset {
		count := off.compile(mut c)!
		offset = row_count('OFFSET', count.eval(mut o.conn, Row{}, o.params)!)!
	}
	count := f.count.compile(mut c)!
	fetch := row_count('FETCH FIRST', count.eval(mut o.conn, Row{}, o.params)!)!
	if offset < 0 || fetch < 1 || fetch >= i64(max_int) - offset {
		return max_int
	}

	return int(offset + fetch)
}

// end_of_peers returns the position after the last peer of the last fetched
// row (the row before end). The rows are already in the order of the ORDER BY.
// Thus, the peers are the rows immediately after it that have the same value
// for all of the sort keys.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, General Rules, 7.d.i
fn (mut o LimitOperation) end_of_peers(rows []Row, end int) !int {
	mut c := Compiler{
		conn:           o.conn
		params:         o.params
		tables:         o.tables
		result_columns: o.result_columns
	}
	mut compiled := []BoundExpr{cap: o.order.len}
	for spec in o.order {
		compiled << spec.expr.compile(mut c)!
	}

	last := o.sort_key(compiled, rows[end - 1])!
	mut i := end
	for i < rows.len {
		if sort_keys_cmp(o.conn, o.sort_key(compiled, rows[i])!, last, o.order)! != 0 {
			break
		}
		i++
	}

	return i
}

fn (mut o LimitOperation) sort_key(compiled []BoundExpr, row Row) ![]Value {
	mut key := []Value{cap: compiled.len}
	for e in compiled {
		key << e.eval(mut o.conn, row, o.params)!
	}

	return key
}

// row_count returns the value of an <offset row count> or <fetch first row
// count>. Syntax Rules 29 and 30 require both to be an exact numeric with scale
// 0.
fn row_count(clause string, value Value) !i64 {
	return exact_integer('${clause} row count', value)
}

// fetch_percentage returns the number of rows for a <fetch first percentage>.
// This is the percentage of total rows, rounded up. It is not more than total,
// so a percentage over 100 does not overflow. It is 0 (an exception for the
// caller) when the percentage is 0 or less, or when there are no rows.
//
// The product of an exact numeric percentage and the number of rows is exact.
// Thus, 0.07 percent of 10000 rows is 7 rows, not 8.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 29
// ISO/IEC 9075-2:2023, 7.17, <query expression>, General Rules, 7.b.ii
fn fetch_percentage(value Value, total int) !i64 {
	product := match value.typ.typ {
		.is_smallint, .is_integer, .is_bigint, .is_numeric, .is_decimal {
			value.as_numeric()!.multiply(new_numeric_from_string(total.str())).f64()
		}
		.is_real, .is_double_precision {
			value.as_f64()! * total
		}
		else {
			return sqlstate_42601('FETCH FIRST percentage must be numeric, got ${value.typ}')
		}
	}

	return i64(math.min(math.max(math.ceil(product / 100.0), 0), total))
}

// exact_integer returns the value, which must be an exact numeric with scale 0
// (what is the name of the value for the error).
fn exact_integer(what string, value Value) !i64 {
	is_valid := match value.typ.typ {
		.is_smallint, .is_integer, .is_bigint {
			true
		}
		.is_numeric, .is_decimal {
			value.typ.scale == 0
		}
		else {
			false
		}
	}

	if !is_valid {
		return sqlstate_42601('${what} must be an exact numeric with scale 0, got ${value.typ}')
	}

	return value.as_int()
}

// A SetOperationOperation combines the rows of two queries for UNION, EXCEPT or
// INTERSECT. Each column has the combined type of that column in both queries
// (9.5), and the name of that column in the left query.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 16.b, 18 and 19.b
struct SetOperationOperation {
	op      string
	all     bool
	columns Columns
mut:
	conn  &Connection
	left  &Plan
	right &Plan
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &SetOperationOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &SetOperationOperation) connection() &Connection {
	return o.conn
}

fn new_set_operation_operation(op SetOperation, left &Plan, right &Plan, mut conn Connection) !&SetOperationOperation {
	left_columns := left.columns()
	right_columns := right.columns()
	if left_columns.len != right_columns.len {
		return sqlstate_42601('each ${op.op} query must have the same number of columns')
	}

	mut columns := []Column{}
	for i, column in left_columns {
		typ := combine_types(column.typ, right_columns[i].typ) or {
			return sqlstate_42804('in column ${i + 1} of ${op.op}', column.typ.str(),
				right_columns[i].typ.str())
		}
		// UNION ALL keeps every row, but any other set operation is a grouping
		// operation (9.12, Syntax Rules, 1.e-1.g).
		if op.op != 'UNION' || !op.all {
			check_grouping_operand(mut conn, typ, 'column ${i + 1} of ${op.op}')!
		}
		// A column of "SELECT *" has the name of the column that it refers to,
		// such as T.A. But the result has only the column name (and the key of
		// a duplicate name, see new_expr_operation). vsql reads each row of the
		// result with that name (#716). The name is always the name of the
		// left column, so it is unnamed when the left column is unnamed.
		columns << Column{
			name:      Identifier{
				custom_id:       column.name.custom_id
				sub_entity_name: column.name.sub_entity_name
			}
			typ:       typ
			unnamed:   column.unnamed
			recursive: column.recursive || right_columns[i].recursive
		}
	}

	return conn.own(&SetOperationOperation{op.op, op.all, columns, conn, left, right, StepStats{}})
}

fn (o &SetOperationOperation) str() string {
	quantifier := if o.all { 'ALL' } else { 'DISTINCT' }

	return '${o.op} ${quantifier} (${o.columns})'
}

fn (o &SetOperationOperation) columns() Columns {
	return o.columns
}

// execute combines the rows of both sides. A row R that appears m times on the
// left and n times on the right appears in the result:
//
//   UNION ALL:       m + n times
//   UNION DISTINCT:  once, if m > 0 or n > 0
//   EXCEPT ALL:      max(m - n, 0) times
//   EXCEPT DISTINCT: once, if m > 0 and n = 0
//   INTERSECT ALL:      min(m, n) times
//   INTERSECT DISTINCT: once, if m > 0 and n > 0
//
// Rows are duplicates when every value is equal, where NULLs are equal to each
// other (4.1.5).
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, General Rules, 3.b
fn (mut o SetOperationOperation) execute(_ []Row) ![]Row {
	left := o.values(o.left.execute_nested(mut o.stats)!, o.left.columns())!
	right := o.values(o.right.execute_nested(mut o.stats)!, o.right.columns())!

	mut kept := RowSet{}
	if o.op == 'UNION' {
		for values in left {
			if o.all || kept.find(o.conn, values)! < 0 {
				kept.add(values)
			}
		}
		for values in right {
			if o.all || kept.find(o.conn, values)! < 0 {
				kept.add(values)
			}
		}
	} else {
		// vsql matches each left row with a duplicate on the right. For ALL,
		// each row on the right can match only one time. Thus, it removes one
		// duplicate from the left for EXCEPT, or keeps one for INTERSECT. If
		// not, it removes (or keeps) all of the duplicates, and keeps only the
		// first one.
		mut right_rows := RowSet{}
		for values in right {
			right_rows.add(values)
		}
		mut matched := []bool{len: right.len}
		for values in left {
			if !o.all && kept.find(o.conn, values)! >= 0 {
				continue
			}

			mut is_matched := false
			for j in right_rows.candidates(values) {
				if !matched[j] && is_duplicate_row(o.conn, values, right[j])! {
					matched[j] = o.all
					is_matched = true
					break
				}
			}

			if is_matched == (o.op == 'INTERSECT') {
				kept.add(values)
			}
		}
	}

	mut rows := []Row{}
	for values in kept.rows {
		mut data := map[string]Value{}
		for i, column in o.columns {
			data[column.name.id()] = values[i]
		}
		rows << new_row(data)
	}

	return rows
}

// values returns the values of each row, cast to the type of each column of the
// result.
fn (mut o SetOperationOperation) values(rows []Row, columns Columns) ![][]Value {
	mut all_values := [][]Value{}
	for row in rows {
		mut values := []Value{}
		for i, column in columns {
			values << convert_to_combined_type(mut o.conn, row.get_column(column)!,
				o.columns[i].typ)!
		}
		all_values << values
	}

	return all_values
}

// RecursiveQueryState is a RecursiveQuery when vsql plans or runs its own
// query. Its query must be a UNION, and only one side (the recursive query) can
// read it. While vsql plans the other side (the anchor), anchor is true, and
// anchor_read is set if the anchor reads it. depth is the number of subqueries
// that contain the query, so that a subquery in it also cannot read it.
struct RecursiveQueryState {
mut:
	anchor      bool
	anchor_read bool
	depth       int
	columns     Columns
	// rows are the rows of the previous iteration (see RecursiveUnionOperation).
	rows []Row
}

// recursive_query_plan returns the plan of a RecursiveQuery that reads itself.
// The reads in its own query are not reads of the query that reads it (see
// Connection.recursive_reads).
fn recursive_query_plan(query &RecursiveQuery, params map[string]Value, mut conn Connection) !PlanId {
	recursive_reads := conn.recursive_reads
	conn.recursive_query = query
	defer {
		conn.recursive_query = unsafe { nil }
		conn.recursive_reads = recursive_reads
	}

	// create_recursive_union_plan plans the query of the stratum. When the
	// query is not a UNION, the result is also not a query specification.
	// (vsql applies the select list of a query specification again.)
	mut stmt := query.query
	if stmt.body is QuerySpecification {
		stmt = QueryExpression{
			...stmt
			body: ParenthesizedQueryExpression{conn.own(&QueryExpression{
				body: stmt.body
			})}
		}
	}

	return create_query_expression_plan(stmt, params, mut conn, Correlation{})
}

// working_table_plan reads the rows of the previous iteration of a
// RecursiveQuery, in its own query. A subquery can only read it in FROM.
//
// vsql compiles the ORDER BY of a query of the stratum after it plans the
// stratum (see create_query_expression_plan). Thus, vsql does not plan a
// subquery in the ORDER BY with the stratum, and the subquery cannot read the
// query either.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.j.ix.5.A and
// 3.j.ix.5.B
fn working_table_plan(query &RecursiveQuery, mut conn Connection) !PlanId {
	name := query.name.sub_entity_name
	mut state := conn.recursive_queries[voidptr(query)] or {
		RecursiveQueryState{
			depth: -1
		}
	}
	if state.anchor {
		state.anchor_read = true
		conn.recursive_queries[voidptr(query)] = state
	}
	if state.depth < 0 || conn.subquery_scopes.len > state.depth {
		return sqlstate_42601('WITH RECURSIVE query ${name} cannot be read in a subquery of its own query, other than in FROM')
	}
	conn.recursive_reads++

	return conn.new_operation_plan(conn.own(&WorkingTableOperation{voidptr(query), state.columns, conn, StepStats{}})).id
}

// create_recursive_union_plan returns the plan of a RecursiveQuery that reads
// itself. vsql plans it with the other queries of its stratum (the queries that
// it reads, which read it). Each cycle of the stratum must have a query that is
// a UNION of two queries. One query (the anchor) does not read the stratum, and
// the other query reads it. The other queries of the stratum do not have to be
// a UNION. A recursively derived column has the type of the anchor, and the
// other columns have the combined type of the two sides.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.j.vii,
// 3.j.vii.1, 3.j.vii.1.A, 3.j.vii.1.B, 3.j.vii.2 and 3.j.viii
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 19.b.ii.2,
// 19.b.ii.2.B, 19.b.ii.2.C.I, 19.b.ii.2.C.II.1 and 19.b.ii.2.C.II.2
fn create_recursive_union_plan(query &RecursiveQuery, params map[string]Value, mut conn Connection) !PlanId {
	stratum := query.stratum
	defer {
		for member in stratum {
			conn.recursive_queries.delete(voidptr(member))
		}
	}

	mut members := []RecursiveMember{}
	for member in stratum {
		members << new_recursive_member(stratum, member, params, mut conn)!
	}

	// Each cycle has an anchor when the queries that are not anchors do not
	// make a cycle alone. vsql plans them in the order that they read each
	// other, after the anchors.
	mut order := []int{}
	mut visiting := []bool{len: stratum.len}
	for i in 0 .. stratum.len {
		if members[i].anchor == no_plan_id {
			if !recursive_order(stratum, members, i, mut visiting, mut order) {
				return recursive_anchor_error(stratum)
			}
		}
	}

	// The columns of the working tables are recursive (see Column.recursive).
	for i, mut member in members {
		if member.anchor != no_plan_id {
			member.columns = working_columns(stratum[i], conn.plan(member.anchor).columns())!
		}
	}
	plan_recursive_order(stratum, mut members, order, params, mut conn)!
	if plan_recursive_sides(stratum, mut members, params, mut conn)! {
		plan_recursive_order(stratum, mut members, order, params, mut conn)!
		plan_recursive_sides(stratum, mut members, params, mut conn)!
	}

	// The result is not recursive outside of its own query.
	for mut member in members {
		for i, column in member.columns {
			member.columns[i] = Column{
				...column
				recursive: false
			}
		}
	}

	mut plan := conn.new_plan()
	mut operation := &RecursiveUnionOperation{
		members: members
		conn:    conn
	}
	mut n := 1
	for i, member in members {
		if member.anchor != no_plan_id {
			anchor := conn.plan(member.anchor)
			plan.subplans['\$${n}'] = anchor
			operation.anchors[i] = anchor
			n++
		}
		recursive := conn.plan(member.recursive)
		plan.subplans['\$${n}'] = recursive
		n++
		operation.recursives << recursive
	}
	plan.operations << conn.own(operation)

	return plan.id
}

// RecursiveMember is a query of a recursive stratum (by its key). An anchor
// expression is a UNION with a side that does not read the stratum. anchor is
// the plan of that side, and side is the other side. For another query, anchor
// is no_plan_id, and side is all of the query. recursive is the plan of side.
//
// all is false when vsql does not add the rows that are already in its result
// again. columns are the columns of its result.
//
// The statement owns the plans (see PlanMemory). The ids are only valid while
// vsql plans the statement, so the RecursiveUnionOperation has the plans.
struct RecursiveMember {
	key    voidptr
	all    bool
	side   &QueryExpression
	anchor PlanId
mut:
	columns   Columns
	recursive PlanId = no_plan_id
}

// new_recursive_member plans the anchor of query, which is in stratum. The
// anchor of a query that is a UNION is the side that does not read the stratum,
// which is usually the left side. vsql does not know the columns until it plans
// the anchor, so the plan of the other side can fail.
fn new_recursive_member(stratum []&RecursiveQuery, query &RecursiveQuery, params map[string]Value, mut conn Connection) !RecursiveMember {
	body := query.query.body
	mut side := &query.query
	mut anchor := no_plan_id
	all := match body {
		SetOperation { body.all }
		QuerySpecification { !body.distinct }
		else { true }
	}
	if body is SetOperation && body.op == 'UNION' {
		anchor = plan_recursive_anchor(stratum, *body.left, params, mut conn)!
		if anchor != no_plan_id {
			side = body.right
		} else {
			anchor = plan_recursive_anchor(stratum, *body.right, params, mut conn)!
			if anchor != no_plan_id {
				side = body.left
			}
		}
	}

	return RecursiveMember{
		key:    voidptr(query)
		all:    all
		side:   side
		anchor: anchor
	}
}

// recursive_order adds query i of stratum (which is not an anchor expression)
// to order, after the queries that it reads that are not anchor expressions. It
// returns false if they read each other in a cycle.
fn recursive_order(stratum []&RecursiveQuery, members []RecursiveMember, i int, mut visiting []bool, mut order []int) bool {
	if i in order {
		return true
	}
	if visiting[i] {
		return false
	}
	visiting[i] = true
	for read in stratum[i].reads {
		j := stratum.index(read)
		if j >= 0 && members[j].anchor == no_plan_id
			&& !recursive_order(stratum, members, j, mut visiting, mut order) {
			return false
		}
	}
	visiting[i] = false
	order << i

	return true
}

fn recursive_anchor_error(stratum []&RecursiveQuery) IError {
	if stratum.len == 1 {
		name := stratum[0].name.sub_entity_name
		return sqlstate_42601('WITH RECURSIVE query ${name} must be a UNION of a query that does not read ${name} and one that does')
	}
	names := stratum.map(it.name.sub_entity_name).join(', ')

	return sqlstate_42601('WITH RECURSIVE queries ${names} read each other, so one of them must be a UNION of a query that does not read them and one that does')
}

// working_columns are the columns of the working table of query, which has
// the types of columns.
fn working_columns(query &RecursiveQuery, columns Columns) !Columns {
	if columns.len != query.columns.len {
		return sqlstate_42601('WITH query ${query.name.sub_entity_name} has ${query.columns.len} columns, but its query has ${columns.len}')
	}

	mut working := []Column{}
	for i, column in columns {
		working << Column{
			name:      Identifier{
				sub_entity_name: query.columns[i].sub_entity_name
			}
			typ:       column.typ
			recursive: true
		}
	}

	return working
}

// plan_recursive_order plans the members that are not anchor expressions, in
// order (see recursive_order).
fn plan_recursive_order(stratum []&RecursiveQuery, mut members []RecursiveMember, order []int, params map[string]Value, mut conn Connection) ! {
	for i in order {
		members[i].recursive = plan_recursive_member(members, i, params, mut conn)!
		members[i].columns = working_columns(stratum[i], conn.plan(members[i].recursive).columns())!
	}
}

// plan_recursive_sides plans the side of each UNION of the stratum that reads
// the stratum. Each column of the anchor expression that is not recursively
// derived gets the combined type of the two sides. It returns true if this
// changed the type of a column of a working table, because then vsql must plan
// it again.
fn plan_recursive_sides(stratum []&RecursiveQuery, mut members []RecursiveMember, params map[string]Value, mut conn Connection) !bool {
	mut changed := false
	for i in 0 .. members.len {
		if members[i].anchor == no_plan_id {
			continue
		}
		before := conn.recursive_reads
		members[i].recursive = plan_recursive_member(members, i, params, mut conn)!
		if conn.recursive_reads == before {
			return recursive_anchor_error(stratum)
		}
		recursive_columns := conn.plan(members[i].recursive).columns()
		if recursive_columns.len != members[i].columns.len {
			return sqlstate_42601('each UNION query must have the same number of columns')
		}

		// The type of a column that is not recursively derived does not depend
		// on the types of the working tables, so vsql knows it now.
		anchor_columns := conn.plan(members[i].anchor).columns()
		for j, column in members[i].columns {
			typ := combine_types(column.typ, recursive_columns[j].typ) or {
				return sqlstate_42804('in column ${j + 1} of UNION', column.typ.str(),
					recursive_columns[j].typ.str())
			}
			if !recursive_columns[j].recursive {
				not_null := anchor_columns[j].not_null || recursive_columns[j].not_null
				changed = changed || typ != column.typ || not_null != column.not_null
				members[i].columns[j] = Column{
					...column
					typ:      typ
					not_null: not_null
				}
			}
			if !members[i].all {
				check_grouping_operand(mut conn, members[i].columns[j].typ, 'column ${j + 1} of UNION')!
			}
		}
	}

	return changed
}

// plan_recursive_member plans the side of member i that reads the working
// tables. The working tables have the columns of members (when vsql knows them).
fn plan_recursive_member(members []RecursiveMember, i int, params map[string]Value, mut conn Connection) !PlanId {
	for member in members {
		if member.columns.len > 0 {
			conn.recursive_queries[member.key] = RecursiveQueryState{
				depth:   conn.subquery_scopes.len
				columns: member.columns.clone()
			}
		} else {
			conn.recursive_queries.delete(member.key)
		}
	}

	return create_query_expression_plan(*members[i].side, params, mut conn, Correlation{})
}

// plan_recursive_anchor plans side of a UNION of a query of stratum as its
// anchor. It returns no_plan_id if side reads the stratum, because then it is
// not the anchor.
fn plan_recursive_anchor(stratum []&RecursiveQuery, side QueryExpression, params map[string]Value, mut conn Connection) !PlanId {
	for member in stratum {
		conn.recursive_queries[voidptr(member)] = RecursiveQueryState{
			anchor: true
			depth:  conn.subquery_scopes.len
		}
	}
	plan_id := create_query_expression_plan(side, params, mut conn, Correlation{}) or {
		if stratum_anchor_read(stratum, conn) {
			return no_plan_id
		}
		return err
	}

	return if stratum_anchor_read(stratum, conn) { no_plan_id } else { plan_id }
}

// stratum_anchor_read is true if a query of stratum was read while the side of
// a UNION was planned as an anchor (see plan_recursive_anchor).
fn stratum_anchor_read(stratum []&RecursiveQuery, conn &Connection) bool {
	for member in stratum {
		if (conn.recursive_queries[voidptr(member)] or { RecursiveQueryState{} }).anchor_read {
			return true
		}
	}

	return false
}

// A WorkingTableOperation reads the rows of the previous iteration of a
// RecursiveQuery (see RecursiveUnionOperation), in its own query.
struct WorkingTableOperation {
	key     voidptr
	columns Columns
mut:
	conn &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &WorkingTableOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &WorkingTableOperation) connection() &Connection {
	return o.conn
}

fn (o &WorkingTableOperation) str() string {
	return 'WORKING TABLE (${o.columns})'
}

fn (o &WorkingTableOperation) columns() Columns {
	return o.columns
}

fn (mut o WorkingTableOperation) execute(_ []Row) ![]Row {
	state := o.conn.recursive_queries[o.key] or { RecursiveQueryState{} }

	return state.rows
}

// A RecursiveUnionOperation is the result of a RecursiveQuery that reads
// itself, which is the query target of the members of its stratum:
//
// - The rows of each anchor are the first iteration of its query.
// - In each next iteration, the working tables have the rows of the previous
//   iteration. The iteration is the rows of the side of each query that reads
//   the working tables. For UNION DISTINCT (or a query that is DISTINCT), the
//   rows that are already in the result are not in the iteration.
// - It stops when an iteration has no rows. The result is the rows of all of
//   the iterations.
//
// The standard reads all of the result in each iteration, until the result
// does not grow. But each query must be linearly recursive, and it cannot
// remove rows that it reads. Thus, the two methods give the same result.
//
// ISO/IEC 9075-2:2023, 4.17.4, Transient tables
// ISO/IEC 9075-2:2023, 7.17, <query expression>, General Rules, 2, 2.a, 2.b,
// 2.c, 2.c.i, 2.c.ii, 2.c.ii.1, 2.c.ii.2, 2.c.ii.3, 2.c.ii.4, 2.c.ii.4.A,
// 2.c.ii.4.B and 2.c.ii.5
struct RecursiveUnionOperation {
mut:
	members []RecursiveMember
	// anchors are the plans of the anchors, by the index of the member. A
	// member that is not an anchor expression has no anchor. recursives are the
	// other plan of each member.
	anchors    map[int]&Plan
	recursives []&Plan
	target     int
	conn       &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &RecursiveUnionOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &RecursiveUnionOperation) connection() &Connection {
	return o.conn
}

fn (o &RecursiveUnionOperation) str() string {
	member := &o.members[o.target]
	quantifier := if member.all { 'ALL' } else { 'DISTINCT' }

	return 'RECURSIVE UNION ${quantifier} (${member.columns})'
}

fn (o &RecursiveUnionOperation) columns() Columns {
	return o.members[o.target].columns
}

fn (mut o RecursiveUnionOperation) execute(_ []Row) ![]Row {
	mut previous := map[voidptr]RecursiveQueryState{}
	for member in o.members {
		if state := o.conn.recursive_queries[member.key] {
			previous[member.key] = state
		}
	}
	defer {
		for member in o.members {
			if state := previous[member.key] {
				o.conn.recursive_queries[member.key] = state
			} else {
				o.conn.recursive_queries.delete(member.key)
			}
		}
	}

	mut kept := []RowSet{len: o.members.len}
	mut iterations := [][]Row{len: o.members.len}
	for i, mut anchor in o.anchors {
		iterations[i] = o.add_rows(i, mut kept[i], anchor.execute_nested(mut o.stats)!, anchor.columns())!
	}
	for iterations.any(it.len > 0) {
		for i, member in o.members {
			o.conn.recursive_queries[member.key] = RecursiveQueryState{
				depth:   o.conn.subquery_scopes.len
				columns: member.columns
				rows:    iterations[i]
			}
		}
		for i, mut recursive in o.recursives {
			iterations[i] = o.add_rows(i, mut kept[i], recursive.execute_nested(mut o.stats)!,
				recursive.columns())!
		}
	}

	return o.rows(o.target, kept[o.target].rows)
}

// add_rows adds each of rows (which have columns) to kept, the result of member
// i. For UNION DISTINCT, it does not add a row that is already in kept. It
// returns the rows that it added.
fn (mut o RecursiveUnionOperation) add_rows(i int, mut kept RowSet, rows []Row, columns Columns) ![]Row {
	member := o.members[i]
	mut added := [][]Value{}
	for row in rows {
		mut values := []Value{}
		for j, column in columns {
			values << convert_to_combined_type(mut o.conn, row.get_column(column)!,
				member.columns[j].typ)!
		}
		if member.all || kept.find(o.conn, values)! < 0 {
			kept.add(values)
			added << values
		}
	}

	return o.rows(i, added)
}

fn (o &RecursiveUnionOperation) rows(i int, all_values [][]Value) []Row {
	mut rows := []Row{}
	for values in all_values {
		mut data := map[string]Value{}
		for j, column in o.members[i].columns {
			data[column.name.id()] = values[j]
		}
		rows << new_row(data)
	}

	return rows
}

// query_expression is a <query expression>. A query in parentheses alone is the
// query. If it has a WITH, it needs T122 (or T132), because the query of the
// statement contains it (see flag_query_expression).
//
// There is no SEARCH or CYCLE for WITH RECURSIVE (T133), and no CORRESPONDING
// (F301). LIMIT is not in the standard (see limit_clause).
fn (mut p Parser) query_expression() !QueryExpression {
	query, parenthesized := p.any_query_expression()!
	if parenthesized {
		if query.with_list.len > 0 {
			p.flag('T122')
		}
		if query.with_recursive {
			p.flag('T132')
		}
	}

	return query
}

// any_query_expression is a query_expression, and whether it is only a query in
// parentheses (a parenthesized_query_expression). In that case, no different
// QueryExpression contains it.
fn (mut p Parser) any_query_expression() !(QueryExpression, bool) {
	if p.peek() != token_with {
		return p.query_expression_without_with()!
	}

	list := p.with_clause()!
	query, parenthesized := p.query_expression_without_with()!
	if parenthesized {
		p.flag_query_expression(query, .query_primary)
		return p.with_query_expression(list, QueryExpression{
			body: p.new_parenthesized_query_expression(query)
		}), false
	}

	return p.with_query_expression(list, query), false
}

// parenthesized_query_expression is a query_expression in parentheses. The inner
// one of nested parentheses is always a query_primary, so that ORDER BY, OFFSET
// and FETCH in it are flagged the same way.
fn (mut p Parser) parenthesized_query_expression() !QueryExpression {
	p.expect(token_operator_left_paren)!
	query, parenthesized := p.any_query_expression()!
	p.expect(token_operator_right_paren)!
	if parenthesized {
		p.flag_query_expression(query, .query_primary)
		return QueryExpression{
			body: p.new_parenthesized_query_expression(query)
		}
	}

	return query
}

// query_expression_without_with is a query_expression after its with_clause (if
// it has one), and whether it is only a query in parentheses (see
// any_query_expression). A query in parentheses with a set operator or a
// clause after it is a query_primary.
fn (mut p Parser) query_expression_without_with() !(QueryExpression, bool) {
	mut first := ?SimpleTable(none)
	if p.peek() == token_operator_left_paren {
		query := p.parenthesized_query_expression()!
		if !p.at_query_expression_continuation() {
			return query, true
		}
		p.flag_query_expression(query, .query_primary)
		first = p.new_parenthesized_query_expression(query)
	}
	body := p.query_expression_body(first)!

	return p.query_expression_clauses(body)!, false
}

// at_query_expression_continuation reports whether the next token continues a
// query_expression body after a query_primary: a set operator or a clause.
fn (mut p Parser) at_query_expression_continuation() bool {
	return p.peek() in [token_union, token_except, token_intersect, token_order, token_offset,
		token_fetch, token_limit]
}

// with_clause is a <with clause>, which is flagged with T121 (and WITH
// RECURSIVE with T131). The names of a with_list are in scope as each
// with_list_element is parsed (see add_with_list_element), until the end of the
// query_expression that contains it (see with_query_expression). The names of
// a WITH RECURSIVE are in scope in all of its queries, so a query can read
// itself and the queries after it (see start_recursive_with and
// finish_recursive_with).
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Conformance Rules, 4
// ISO/IEC 9075-2:2023, 7.6, <table reference>, Conformance Rules, 4
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.i.i and 3.i.ii
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Conformance Rules, 1 and 3
fn (mut p Parser) with_clause() ![]WithListElement {
	p.expect(token_with)!
	p.flag('T121')
	if !p.accept(token_recursive) {
		mut list := p.add_with_list_element([]WithListElement{}, p.with_list_element()!)!
		for p.accept(token_operator_comma) {
			list = p.add_with_list_element(list, p.with_list_element()!)!
		}
		return list
	}

	p.flag('T131')
	p.start_recursive_with(true)!
	mut list := []WithListElement{}
	list << p.recursive_with_list_element()!
	for p.accept(token_operator_comma) {
		list << p.recursive_with_list_element()!
	}
	finish_recursive_with(list)

	return list
}

// with_list_element is a <with list element> of a WITH that is not RECURSIVE.
fn (mut p Parser) with_list_element() !WithListElement {
	name := p.query_name()!
	mut columns := []Identifier{}
	if p.accept(token_operator_left_paren) {
		columns = p.column_name_list()!
		p.expect(token_operator_right_paren)!
	}
	p.expect(token_as)!
	subquery := p.table_subquery()!

	return WithListElement{
		name:    name
		columns: columns
		query:   subquery.body as QueryExpression
	}
}

// recursive_with_list_element is a <with list element> of a WITH RECURSIVE,
// which must have a <with column list>.
fn (mut p Parser) recursive_with_list_element() !WithListElement {
	mut query := p.add_recursive_query_name(p.query_name()!)!
	if !p.accept(token_operator_left_paren) {
		p.expect(token_as)!
		p.table_subquery()!
		return recursive_with_needs_columns(query)
	}
	columns := p.column_name_list()!
	p.expect(token_operator_right_paren)!
	p.expect(token_as)!

	return p.finish_recursive_with_list_element(mut query, columns, p.table_subquery()!)!
}

// query_name is a <query name>.
fn (mut p Parser) query_name() !Identifier {
	return new_column_identifier(p.identifier()!.identifier)!
}

// query_expression_body is a <query expression body>: query_terms with UNION or
// EXCEPT between them, which are left associative. first is its first
// query_primary, if the parser already read it. Without ALL or DISTINCT, it is
// DISTINCT. DISTINCT is flagged with T551, and EXCEPT ALL with F304.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 6
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Conformance Rules, 10 and 11
fn (mut p Parser) query_expression_body(first ?SimpleTable) !SimpleTable {
	mut left := p.query_term(first)!
	for p.peek() in [token_union, token_except] {
		op := if p.peek() == token_union { 'UNION' } else { 'EXCEPT' }
		p.pos++
		mut all := false
		if distinct := p.set_quantifier() {
			if distinct {
				p.flag('T551')
			} else if op == 'EXCEPT' {
				p.flag('F304')
			}
			all = !distinct
		}
		left = p.new_set_operation(left, op, all, p.query_term(none)!)
	}

	return left
}

// query_term is a <query term>: query_primarys separated by INTERSECT, which is
// evaluated before a UNION or EXCEPT on either side of it. "a UNION b INTERSECT
// c" is "a UNION (b INTERSECT c)". INTERSECT is flagged with F303, INTERSECT
// ALL also with F305 and INTERSECT DISTINCT also with T551.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 6
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Conformance Rules, 7, 8 and 10
fn (mut p Parser) query_term(first ?SimpleTable) !SimpleTable {
	mut left := first or { p.query_primary()! }
	for p.accept(token_intersect) {
		p.flag('F303')
		mut all := false
		if distinct := p.set_quantifier() {
			if distinct {
				p.flag('T551')
			} else {
				p.flag('F305')
			}
			all = !distinct
		}
		left = p.new_set_operation(left, 'INTERSECT', all, p.query_primary()!)
	}

	return left
}

// set_quantifier is a <set quantifier>: true for DISTINCT, false for ALL, or
// none if the SQL does not have one.
fn (mut p Parser) set_quantifier() ?bool {
	if p.accept(token_distinct) {
		return true
	}
	if p.accept(token_all) {
		return false
	}

	return none
}

// query_primary is a <query primary>: a simple_table, or a query in
// parentheses.
fn (mut p Parser) query_primary() !SimpleTable {
	if p.peek() == token_operator_left_paren {
		query := p.parenthesized_query_expression()!
		p.flag_query_expression(query, .query_primary)
		return p.new_parenthesized_query_expression(query)
	}

	return p.simple_table()!
}

// simple_table is a <simple table>. A VALUES or TABLE is flagged with F661.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Conformance Rules, 5 and 6
fn (mut p Parser) simple_table() !SimpleTable {
	match p.peek() {
		token_select {
			return SimpleTable(p.query_specification()!)
		}
		token_values {
			p.flag('F661')
			return SimpleTable(p.table_value_constructor()!)
		}
		token_table {
			p.flag('F661')
			return SimpleTable(p.explicit_table()!)
		}
		else {
			return unhandled()
		}
	}
}

// explicit_table is an <explicit table>. "TABLE t" is the same as "SELECT *
// FROM t", so its columns are the columns of the table.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 4
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 13.b
fn (mut p Parser) explicit_table() !QuerySpecification {
	p.expect(token_table)!
	table_expression := TableExpression{TableReference(p.table_or_query_name_primary(p.table_name()!, Correlation{})), none, []Identifier{}, none}

	return QuerySpecification{
		exprs:            SelectList(AsteriskExpr(true))
		table_expression: p.box(table_expression)
	}
}

// query_expression_clauses is the query_expression of the body, with the
// ORDER BY, OFFSET, FETCH FIRST and LIMIT after it.
//
// An OFFSET without ROW or ROWS (V203-02) and LIMIT (V203-01) are not in the
// standard. "LIMIT offset, count" (V203-03) also sets the offset. A row count
// that is not an <unsigned integer> is flagged with F860 or F865.
fn (mut p Parser) query_expression_clauses(body SimpleTable) !QueryExpression {
	mut order := []SortSpecification{}
	if p.accept(token_order) {
		p.expect(token_by)!
		order = p.sort_specification_list()!
	}

	mut offset := ?ValueSpecification(none)
	mut fetch := ?FetchFirstClause(none)
	match p.peek() {
		token_offset {
			offset = p.result_offset_clause()!
			if p.peek() == token_fetch {
				fetch = p.fetch_first_clause()!
			} else if p.peek() == token_limit {
				fetch = p.limit_clause()!
			}
		}
		token_fetch {
			fetch = p.fetch_first_clause()!
		}
		token_limit {
			p.pos++
			count := p.simple_value_specification()!
			if p.accept(token_operator_comma) {
				p.flag(vsql_limit_offset_count)
				p.flag_row_count(count, 'F865')
				last := p.simple_value_specification()!
				p.flag_row_count(last, 'F860')
				offset = count
				fetch = FetchFirstClause{
					count: last
				}
			} else {
				p.flag(vsql_limit)
				p.flag_row_count(count, 'F860')
				fetch = FetchFirstClause{
					count: count
				}
				if p.peek() == token_offset {
					offset = p.result_offset_clause()!
				}
			}
		}
		else {}
	}

	return QueryExpression{
		body:   body
		order:  order
		offset: offset
		fetch:  fetch
	}
}

// result_offset_clause is a <result offset clause>, or an OFFSET without ROW or
// ROWS (V203-02).
fn (mut p Parser) result_offset_clause() !ValueSpecification {
	p.expect(token_offset)!
	count := p.simple_value_specification()!
	p.flag_row_count(count, 'F865')
	if !p.accept(token_row) && !p.accept(token_rows) {
		p.flag(vsql_offset_without_rows)
	}

	return count
}

// fetch_first_clause is a <fetch first clause>. Without a row count, the row
// count is 1.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, General Rules, 7.b.iii
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Conformance Rules, 23 and 24
fn (mut p Parser) fetch_first_clause() !FetchFirstClause {
	p.expect(token_fetch)!
	if !p.accept(token_first) {
		p.expect(token_next)!
	}
	mut clause := FetchFirstClause{
		count: ValueSpecification(new_integer_value(1))
	}
	if p.peek() !in [token_row, token_rows] {
		count := p.simple_value_specification()!
		if p.accept(token_percent) {
			p.flag('F866')
			clause = FetchFirstClause{
				count:   count
				percent: true
			}
		} else {
			p.flag_row_count(count, 'F860')
			clause = FetchFirstClause{
				count: count
			}
		}
	}
	if !p.accept(token_row) {
		p.expect(token_rows)!
	}
	if p.accept(token_only) {
		return clause
	}
	p.expect(token_with)!
	p.expect(token_ties)!
	p.flag('F867')

	return FetchFirstClause{
		...clause
		with_ties: true
	}
}

// limit_clause is a LIMIT, which is not in the standard (V203-01). It is the
// same as a fetch_first_clause.
fn (mut p Parser) limit_clause() !FetchFirstClause {
	p.expect(token_limit)!
	p.flag(vsql_limit)
	count := p.simple_value_specification()!
	p.flag_row_count(count, 'F860')

	return FetchFirstClause{
		count: count
	}
}

// finish_recursive_with_list_element finishes a <with list element> of a WITH
// RECURSIVE.
fn (mut p Parser) finish_recursive_with_list_element(mut query RecursiveQuery, columns []Identifier, subquery TablePrimary) !WithListElement {
	query.columns = columns
	query.query = subquery.body as QueryExpression
	query.parsed = true
	p.parsing_recursive_query = unsafe { nil }

	element := WithListElement{
		name:            query.name
		columns:         columns
		query:           query.query
		recursive_query: query
	}

	mut scope := p.with_scopes[p.with_scopes.len - 1]
	for i, other in scope {
		if other.recursive_query == query {
			p.with_scopes[p.with_scopes.len - 1][i] = element
		}
	}

	return element
}
