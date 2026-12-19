module vsql

import strings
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
mut:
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

// free_rows frees the rows of the result, which it owns. Plan.execute returns
// a copy of them.
fn (mut r WithResult) free_rows() {
	$if autofree {
		unsafe { r.rows.free() }
	}
	r.rows = []Row{}
}

// clone_rows is a copy of each row, which the caller owns.
fn clone_rows(rows []Row) []Row {
	mut copies := []Row{cap: rows.len}
	for i in 0 .. rows.len {
		copies << rows[i].clone()
	}
	return copies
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

// own_recursive_query makes the nodes of the statement (see Parser.box) the
// owner of query, and returns it. The queries of a <with list> point to each
// other (see finish_recursive_with), so V never frees them.
fn (mut p Parser) own_recursive_query(query &RecursiveQuery) &RecursiveQuery {
	$if autofree {
		if !isnil(p.ast_boxes) {
			p.ast_boxes.boxes << AstBox(RecursiveQueryBox{query})
		}
	}
	return query
}

// RecursiveQueryBox is the AstBox of a RecursiveQuery (see
// own_recursive_query). Its free frees the query and what only the query has.
// The queries in reads and stratum have their own boxes.
struct RecursiveQueryBox {
	query &RecursiveQuery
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

// WithListElementBox holds an element that vsql replaces, so that -autofree
// frees it (see drop_with_list_element).
struct WithListElementBox {
	element WithListElement
}

// add_with_list_element adds element to list, the <with list> that the parser
// reads now. Its name is in scope from now, for the remaining part of the
// <with list> and the <query expression body> (until with_query_expression).
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.c and 3.i.i
fn (mut p Parser) add_with_list_element(list []WithListElement, element WithListElement) ![]WithListElement {
	// An index, because -autofree copies each value of a for loop.
	for i in 0 .. list.len {
		if list[i].name.sub_entity_name == element.name.sub_entity_name {
			return sqlstate_42601('WITH query ${element.name.sub_entity_name} is specified more than once')
		}
	}

	// A copy, because the caller frees element.
	mut new_element := own_value(element)
	// This sets the field, because V does not clone a struct update of the
	// borrowed element. The list would then share the strings of the caller.
	// The key is a box of the parser, so that it is freed with the nodes
	// that use it.
	if new_element.recursive_query == unsafe { nil } {
		new_element.with_key = p.box(WithKey{})
	}

	if list.len == 0 {
		p.with_scopes << []WithListElement{}
	}
	// The scope has its own copy, because vsql frees the scope when it ends.
	p.with_scopes[p.with_scopes.len - 1] << own_copy(&new_element)

	mut new_list := list.clone()
	new_list << new_element

	return new_list
}

// with_query_expression is the <query expression> that has a <with clause>. The
// names of its <with list> are no longer in scope.
fn (mut p Parser) with_query_expression(list []WithListElement, query QueryExpression) QueryExpression {
	p.with_scopes.pop()

	// Deep copies, and not a struct update, because the caller frees query and
	// list. Each assignment frees the field that it replaces.
	mut result := own_value(query)
	unsafe {
		result.with_list = list.clone()
		result.with_recursive = list.any(it.recursive_query != nil)
	}
	return result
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
				recursive_query: p.own_recursive_query(&RecursiveQuery{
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
	query := p.own_recursive_query(&RecursiveQuery{
		name: name
	})
	p.with_scopes[p.with_scopes.len - 1] << WithListElement{
		name:            name
		recursive_query: query
	}
	p.parsing_recursive_query = query

	return query
}

// finish_recursive_with_element is finish_recursive_with for a list of one
// element. -autofree does not free a list literal that is an argument. The
// function is @[manualfree], so the push does not copy element. Thus, only the
// buffer of the list is freed (C.array__free), because the caller owns
// element.
@[manualfree]
fn finish_recursive_with_element(element WithListElement) {
	mut list := []WithListElement{cap: 1}
	list << element
	finish_recursive_with(list)
	$if autofree {
		unsafe { C.array__free(&list) }
	}
}

// finish_recursive_with is the end of the <with list> of a WITH RECURSIVE. The
// parser now knows the queries that each query reads (the query name
// dependency graph). Thus, it finds the strata (the strongly connected
// queries), and the queries that are recursive.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3.j.ii,
// 3.j.ii.1, 3.j.ii.2, 3.j.iii, 3.j.iv, 3.j.v and 3.j.vi
//
// It is manualfree, because -autofree did not free the result of list.map()
// or the first copy of each row of a [][]bool. reaches is one array, where
// reaches[i * n + j] is true when query i depends on query j, immediately or
// through other queries.
@[manualfree]
fn finish_recursive_with(list []WithListElement) {
	n := list.len
	mut queries := []&RecursiveQuery{cap: n}
	for i in 0 .. n {
		queries << list[i].recursive_query
	}

	mut reaches := []bool{len: n * n}
	for i in 0 .. n {
		query := queries[i]
		mut stack := query.reads.clone()
		for stack.len > 0 {
			next := stack.pop()
			j := queries.index(next)
			if j < 0 || reaches[i * n + j] {
				continue
			}
			reaches[i * n + j] = true
			stack << next.reads
		}
		$if autofree {
			unsafe { stack.free() }
		}
	}

	for i in 0 .. n {
		mut query := queries[i]
		query.recursive = reaches[i * n + i]
		query.stratum = [query]
		for j in 0 .. n {
			if j != i && reaches[i * n + j] && reaches[j * n + i] {
				query.stratum << queries[j]
			}
		}
	}

	$if autofree {
		unsafe {
			free_array_buffer(&queries)
			reaches.free()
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
		// vsql finds the element by its position, and makes the primary outside
		// of the loops, because -autofree frees a value that a "for element in"
		// loop returns.
		for i := p.with_scopes.len - 1; i >= 0; i-- {
			for j in 0 .. p.with_scopes[i].len {
				if p.with_scopes[i][j].name.sub_entity_name == name.entity_name {
					return p.query_name_primary(p.with_scopes[i][j], correlation)
				}
			}
		}
	}

	return TablePrimary{
		body:        name
		correlation: correlation
	}
}

// query_name_primary returns the <table primary> of a <query name> that names
// element (see table_or_query_name_primary). With -autofree, V copies the
// data that it takes from element (vlang/v#33057), because vsql frees element
// when its scope ends.
fn (mut p Parser) query_name_primary(element WithListElement, correlation Correlation) TablePrimary {
	// The queries of the <with list> read a query of a WITH RECURSIVE by its
	// name. When the query is recursive, the query after the <with list> also
	// reads it by its name.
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

// check checks the query of a <with list element>, also when no query reads
// it.
//
// ISO/IEC 9075-2:2023, 7.17, <query expression>, Syntax Rules, 3 and 3.d
fn (element WithListElement) check(params map[string]Value, mut conn Connection) ! {
	// A flag, not a copy of the old value. -autofree does not free the old
	// value of a field that is assigned through a reference.
	set_next_value := conn.next_value_not_allowed == ''
	in_derived_table := conn.in_derived_table
	if set_next_value {
		conn.next_value_not_allowed = 'a WITH query'
	}
	conn.in_derived_table = true
	defer {
		if set_next_value {
			conn.next_value_not_allowed = ''
		}
		conn.in_derived_table = in_derived_table
	}

	plan := if element.recursive_query != unsafe { nil } && element.recursive_query.recursive {
		recursive_query_plan(element.recursive_query, params, mut conn)!
	} else {
		create_query_expression_plan(element.query, params, mut conn, Correlation{})!
	}
	columns := plan_columns(plan.operations)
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
	//
	// Indexes, not a slice of columns, because -autofree never frees an array
	// that has a slice.
	for i in 0 .. columns.len {
		column_name := columns[i].name.sub_entity_name
		for j in 0 .. i {
			if columns[j].name.sub_entity_name == column_name {
				return sqlstate_42601('WITH query ${name} has more than one column named ${column_name}, so it needs a column list')
			}
		}
	}
}

// pstr is a builder with a local for each part. -autofree does not free a call
// result in an interpolation, or the old value of "+=".
fn (e QueryExpression) pstr(params map[string]Value) string {
	mut sb := strings.new_builder(64)
	body := e.body.pstr(params)
	sb.write_string(body)

	if e.order.len > 0 {
		sb.write_string(' ORDER BY ')
		for i, spec in e.order {
			if i > 0 {
				sb.write_string(', ')
			}
			text := spec.pstr(params)
			sb.write_string(text)
		}
	}

	if offset := e.offset {
		offset_text := offset.pstr(params)
		sb.write_string(' OFFSET ')
		sb.write_string(offset_text)
		sb.write_string(' ROWS')
	}

	if fetch := e.fetch {
		fetch_text := fetch.pstr(params)
		sb.write_string(' ')
		sb.write_string(fetch_text)
	}

	return builder_string(mut sb)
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

// new_set_operation is a set operation of two sides. The sides are AST boxes
// (see Parser.box), so that the statement frees them.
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
// OFFSET or FETCH FIRST. The query is a copy in a node of the statement (see
// Parser.box), so the statement frees it. The caller frees expr.
fn (mut p Parser) new_parenthesized_query_expression(expr QueryExpression) SimpleTable {
	if expr.order.len == 0 && expr.offset == none && expr.fetch == none {
		// A deep copy, because the caller frees expr.
		return own_value(expr.body)
	}

	return SimpleTable(ParenthesizedQueryExpression{p.box(expr)})
}

// writes must be true if the query changes the database (see
// PreparedStmt.writes).
// It is manualfree because the connection keeps the plan (see set_last_explain).
@[manualfree]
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
	mut plan, borrowed := conn.cached_plan(stmt, params)!
	if borrowed {
		conn.set_borrowed_last_explain(plan)
	} else {
		conn.set_last_explain(plan)
	}

	mut rows := plan.execute([]Row{})!
	mut columns := plan.columns()

	// new_result copies the columns and the rows. This function is manualfree,
	// so it frees them.
	result := new_result(columns, rows, elapsed_parse, t.elapsed())
	$if autofree {
		unsafe {
			columns.free()
			rows.free()
		}
	}
	return result
}

// It is manualfree because the connection keeps the plan (see set_last_explain).
@[manualfree]
fn (stmt QueryExpression) explain(mut conn Connection, params map[string]Value, elapsed_parse time.Duration) !Result {
	conn.open_read_connection()!
	defer {
		conn.release_read_connection()
	}

	mut plan := create_plan(stmt, params, mut conn)!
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
// set_result_columns is manualfree, because vsql puts each expression into
// c.result_columns without a copy, and -autofree frees it with exprs. There is
// no small example of this problem yet.
fn (mut c Compiler) set_result_columns(body SimpleTable, columns Columns) ! {
	// The operation is a local, because -autofree does not free the result of
	// a call with "!" when it reads a field of it.
	operation := if body is QuerySpecification {
		new_expr_operation(mut c.conn, c.params, body.exprs, c.tables)!
	} else {
		ExprOperation{
			conn:  c.conn
			exprs: result_column_exprs(mut c.conn, columns)
		}
	}

	// -autofree does not free the old value of a field that is assigned
	// through a reference, so this frees it.
	unsafe { free_sort_keys(mut c.result_columns) }
	c.result_columns = map[string][]ValueExpression{}
	for i in 0 .. columns.len {
		if !columns[i].unnamed {
			c.result_columns[columns[i].name.sub_entity_name] << operation.exprs[i].expr
		}
	}
}

// result_column_exprs are the expressions of set_result_columns for a query
// that is not a query specification. Each is a reference to its column.
fn result_column_exprs(mut conn Connection, columns Columns) []DerivedColumn {
	mut exprs := []DerivedColumn{cap: columns.len}
	for i in 0 .. columns.len {
		// A local, because -autofree does not free a struct literal that is an
		// argument.
		column := Column{
			name: Identifier{
				sub_entity_name: columns[i].name.sub_entity_name
			}
		}
		exprs << column_derived_column(mut conn, column)
	}
	return exprs
}

fn (o &OrderOperation) str() string {
	mut specs := []string{cap: o.order.len}
	for spec in o.order {
		specs << spec.pstr(o.params)
	}

	return prefixed_join('ORDER BY ', specs, ', ')
}

fn (o &OrderOperation) columns() Columns {
	// The sort does not change the columns, so they are the columns of the
	// previous operation.
	return o.columns
}

fn (mut o OrderOperation) execute(rows []Row) ![]Row {
	// One row does not need a sort, so vsql does not evaluate its sort keys.
	// A copy, so that each result is new. -autofree does not free the result
	// of a function that can return its parameter.
	if rows.len < 2 {
		return rows.clone()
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
		// The list has the positions of the kept rows, and not copies of
		// their keys, because -autofree frees the copies.
		mut positions := []int{}
		for i in 0 .. keys.len {
			if positions.len == o.row_limit
				&& sort_keys_cmp(o.conn, keys[i], keys[positions[positions.len - 1]], o.order)! >= 0 {
				continue
			}
			// Find the first kept row that is after this one. Then the rows that
			// are equal to it stay before it (the sort is stable).
			mut lo := 0
			mut hi := positions.len
			for lo < hi {
				mid := (lo + hi) / 2
				if sort_keys_cmp(o.conn, keys[positions[mid]], keys[i], o.order)! <= 0 {
					lo = mid + 1
				} else {
					hi = mid
				}
			}
			positions.insert(lo, i)
			if positions.len > o.row_limit {
				positions.pop()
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
	// Deep copies of fetch and offset, because a cached plan outlives the copy
	// of the statement that has them. -autofree does not copy an option.
	mut owned_fetch := ?FetchFirstClause(none)
	if f := fetch {
		owned_fetch = own_value(f)
	}
	mut owned_offset := ?ValueSpecification(none)
	if off := offset {
		owned_offset = own_value(off)
	}
	return &LimitOperation{
		fetch:   owned_fetch
		offset:  owned_offset
		params:  params
		columns: columns
		conn:    conn
	}
}

// set_order gives the operation its own copy of the sort keys. WITH TIES uses
// them to find the peers of the last row (see end_of_peers). It is a method,
// because create_basic_plan is manualfree, and V does not copy a value that a
// manualfree function assigns.
fn (mut o LimitOperation) set_order(order []SortSpecification, tables map[string]&Table, result_columns map[string][]ValueExpression) {
	// -autofree does not free the (empty) maps that an assignment to a field
	// replaces.
	$if autofree {
		unsafe {
			free_map(&o.tables)
			free_map(&o.result_columns)
		}
	}
	o.order = order
	o.tables = tables
	o.result_columns = result_columns
}

// A builder and locals, because -autofree frees neither the old value of
// "s +=" nor a call result in an interpolation.
fn (o &LimitOperation) str() string {
	mut sb := strings.new_builder(32)

	if offset := o.offset {
		text := offset.pstr(o.params)
		sb.write_string('OFFSET ')
		sb.write_string(text)
		sb.write_string(' ROWS')
	}

	if fetch := o.fetch {
		text := fetch.pstr(o.params)
		if sb.len > 0 {
			sb.write_string(' ')
		}
		sb.write_string(text)
	}

	s := sb.str()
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
		compiled_expr := off.compile(mut c)!
		// A local, because -autofree does not free a call result that is an
		// argument.
		offset_value := compiled_expr.eval(mut o.conn, Row{}, o.params)!
		offset = row_count('OFFSET', offset_value)!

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
		compiled_expr := f.count.compile(mut c)!
		value := compiled_expr.eval(mut o.conn, Row{}, o.params)!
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
	first := if o.keep_offset { 0 } else { int(offset) }

	// The rows are copied one at a time, and rows is not sliced. With
	// -autofree, a slice marks the buffer of rows as shared, so the caller
	// would not free the rows in it.
	mut result := []Row{cap: end - first}
	for i in first .. end {
		result << rows[i]
	}
	return result
}

// max_rows is the number of rows (OFFSET + FETCH) that execute uses from the
// start of the rows. It is max_int if execute can use all of the rows: with no
// FETCH, a percentage, WITH TIES, or a count that execute rejects (execute then
// raises the exception). An error from the value of a count is the same error
// that execute raises.
fn (mut o LimitOperation) max_rows() !int {
	// A deep copy, because -autofree frees f, and a plain copy shares the
	// fields of the plan.
	f := own_value(o.fetch or { return max_int })
	if f.percent || f.with_ties {
		return max_int
	}

	mut c := Compiler{
		conn:   o.conn
		params: o.params
	}
	mut offset := i64(0)
	if off := o.offset {
		compiled_expr := off.compile(mut c)!
		// A local, because -autofree does not free a call result that is an
		// argument.
		offset_value := compiled_expr.eval(mut o.conn, Row{}, o.params)!
		offset = row_count('OFFSET', offset_value)!
	}
	compiled_count := f.count.compile(mut c)!
	fetch_value := compiled_count.eval(mut o.conn, Row{}, o.params)!
	fetch := row_count('FETCH FIRST', fetch_value)!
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
		// A local, because -autofree does not free a call result that is an
		// argument.
		key := o.sort_key(compiled, rows[i])!
		if sort_keys_cmp(o.conn, key, last, o.order)! != 0 {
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
	conn &Connection
	// left and right are the plans of the two sides. The operation borrows
	// them from the subplans of its plan.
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

	return &SetOperationOperation{op.op, op.all, columns, conn, unsafe { left }, unsafe { right }, StepStats{}}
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
	// The rows are locals, because -autofree does not free a call result that
	// is an argument.
	left_input := o.left.execute_nested(mut o.stats)!
	left_columns := o.left.columns()
	left := o.values(left_input, left_columns)!
	right_input := o.right.execute_nested(mut o.stats)!
	right_columns := o.right.columns()
	right := o.values(right_input, right_columns)!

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
			// A local, because -autofree does not free a call result that is a
			// loop container.
			positions := right_rows.candidates(values)
			for j in positions {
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
	// Indexes and locals, because -autofree does not free the copy of each row
	// and column of a for loop. It also does not free a call result that is an
	// argument.
	for r in 0 .. rows.len {
		mut values := []Value{}
		for i in 0 .. columns.len {
			value := rows[r].get_column(columns[i])!
			values << convert_to_combined_type(mut o.conn, value, o.columns[i].typ)!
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
fn recursive_query_plan(query &RecursiveQuery, params map[string]Value, mut conn Connection) !Plan {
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
		// The plan owns the inner query (see Connection.plan_ref). It is a
		// local first, because -autofree does not free a literal that is an
		// argument.
		inner := QueryExpression{
			body: stmt.body
		}
		stmt = QueryExpression{
			...stmt
			body: ParenthesizedQueryExpression{conn.plan_ref(inner)}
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
//
// It is @[manualfree], because the plan has the columns of state, which is
// its copy of the state of the query.
@[manualfree]
fn working_table_plan(query &RecursiveQuery, mut conn Connection) !Plan {
	mut state := conn.recursive_queries[voidptr(query)] or {
		RecursiveQueryState{
			depth: -1
		}
	}
	if state.anchor {
		state.anchor_read = true
		conn.set_recursive_query(voidptr(query), &state)
	}
	if state.depth < 0 || conn.subquery_scopes.len > state.depth {
		// The function is manualfree, so it frees its copy of the state.
		$if autofree {
			unsafe {
				state.columns.free()
				state.rows.free()
			}
		}
		return owned_sqlstate_42601('WITH RECURSIVE query ${query.name.sub_entity_name} cannot be read in a subquery of its own query, other than in FROM')
	}
	conn.recursive_reads++

	operation := new_working_table_operation(voidptr(query), state.columns, conn)
	// The function is manualfree, so it frees its copy of the state.
	$if autofree {
		unsafe {
			state.columns.free()
			state.rows.free()
		}
	}
	return Plan{
		operations: [PlanOperation(operation)]
	}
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
//
// It is @[manualfree], because the plan owns the plans of the members (see
// RecursiveMember), and -autofree must not free them.
@[manualfree]
fn create_recursive_union_plan(query &RecursiveQuery, params map[string]Value, mut conn Connection) !Plan {
	// A copy of the array of pointers. The function is manualfree, so it frees
	// the copy.
	stratum := query.stratum
	defer {
		for member in stratum {
			conn.recursive_queries.delete(voidptr(member))
		}
		$if autofree {
			unsafe { stratum.free() }
		}
	}

	// The anchor of each query that is a UNION is the side that does not read
	// the stratum, which is usually the left side. vsql does not know the
	// columns until it plans the anchor, so the plan of the other side can
	// fail.
	mut members := []RecursiveMember{}
	// The sides are pointers into the queries. A copy was sometimes a clone and
	// sometimes not, so this function could not free the copies.
	mut recursive_sides := []&QueryExpression{}
	defer {
		$if autofree {
			unsafe { recursive_sides.free() }
		}
	}
	for member in stratum {
		// A pointer, because V clones a copy of the body here, and this function
		// is manualfree.
		body := unsafe { &member.query.body }
		mut recursive_side := unsafe { &member.query }
		mut anchor := &Plan(unsafe { nil })
		mut all := match body {
			SetOperation { body.all }
			QuerySpecification { !body.distinct }
			else { true }
		}
		if body is SetOperation && body.op == 'UNION' {
			anchor = unsafe {
				plan_recursive_anchor(stratum, *body.left, params, mut conn) or {
					free_recursive_members(mut members)
					return err
				}
			}
			if !isnil(anchor) {
				recursive_side = body.right
			} else {
				anchor = unsafe {
					plan_recursive_anchor(stratum, *body.right, params, mut conn) or {
						free_recursive_members(mut members)
						return err
					}
				}
				if !isnil(anchor) {
					recursive_side = body.left
				}
			}
		}
		has_anchor := !isnil(anchor)
		members << RecursiveMember{
			key:        voidptr(member)
			all:        all
			has_anchor: has_anchor
			anchor:     anchor
		}
		recursive_sides << recursive_side
	}

	// The members own their plans and columns until the plan of the stratum
	// owns them. The function is manualfree, so it frees them when there is
	// an error.
	plan := finish_recursive_union_plan(stratum, mut members, recursive_sides, params, mut
		conn) or {
		free_recursive_members(mut members)
		return err
	}
	// The operation has a copy of members, because V copies a mut argument
	// into a struct. The copy has its own columns, but the same plans.
	$if autofree {
		for i in 0 .. members.len {
			unsafe { members[i].columns.free() }
		}
		unsafe { free_array_buffer(&members) }
	}
	return plan
}

// finish_recursive_union_plan is the part of create_recursive_union_plan after
// it planned the anchors. It is manualfree for the same reason.
@[manualfree]
fn finish_recursive_union_plan(stratum []&RecursiveQuery, mut members []RecursiveMember, recursive_sides []&QueryExpression, params map[string]Value, mut conn Connection) !Plan {
	// Each cycle has an anchor when the queries that are not anchors do not
	// make a cycle alone. vsql plans them in the order that they read each
	// other, after the anchors.
	mut order := []int{}
	mut visiting := []bool{len: stratum.len}
	defer {
		$if autofree {
			unsafe {
				order.free()
				visiting.free()
			}
		}
	}
	for i in 0 .. stratum.len {
		if !members[i].has_anchor {
			if !recursive_order(stratum, members, i, mut visiting, mut order) {
				return recursive_anchor_error(stratum)
			}
		}
	}

	// The columns of the working tables are recursive (see Column.recursive).
	for i, mut member in members {
		if member.has_anchor {
			member.columns = working_columns(stratum[i], member.anchor)!
		}
	}
	for i in order {
		plan_recursive_order_member(stratum, mut members, i, recursive_sides[i], params, mut
			conn)!
	}
	changed := plan_recursive_sides(stratum, mut members, recursive_sides, params, mut
		conn)!
	if changed {
		for i in order {
			plan_recursive_order_member(stratum, mut members, i, recursive_sides[i],
				params, mut conn)!
		}
		plan_recursive_sides(stratum, mut members, recursive_sides, params, mut conn)!
	}

	// The result is not recursive outside of its own query.
	for i in 0 .. members.len {
		for j in 0 .. members[i].columns.len {
			unsafe {
				members[i].columns[j].recursive = false
			}
		}
	}

	// The plan owns the plans of the members, and the operation borrows them.
	// It is on the heap. V moved a local plan to the heap, and did not free
	// that copy after it returned the plan (see unbox_plan).
	mut plan := &Plan{}
	mut n := 1
	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i_member in 0 .. members.len {
		member := unsafe { &members[i_member] }
		if member.has_anchor {
			plan.subplans['\$${n}'] = member.anchor
			n++
		}
		plan.subplans['\$${n}'] = member.recursive
		n++
	}
	plan.operations << &RecursiveUnionOperation{members, 0, conn, StepStats{}}

	return unsafe { unbox_plan(plan) }
}

// plan_recursive_order_member plans member i, which is not an anchor
// expression, and sets its columns. -autofree does not free the old value of a
// field that is assigned through a reference, so this frees it.
@[manualfree]
fn plan_recursive_order_member(stratum []&RecursiveQuery, mut members []RecursiveMember, i int, side &QueryExpression, params map[string]Value, mut conn Connection) ! {
	recursive := plan_recursive_member(members, *side, params, mut conn)!
	members[i].recursive = replace_plan(members[i].recursive, recursive)
	columns := working_columns(stratum[i], members[i].recursive)!
	$if autofree {
		unsafe { members[i].columns.free() }
	}
	members[i].columns = columns
}

// RecursiveMember is a query of a recursive stratum (by its key).
//
// When it is an
// anchor expression (has_anchor), anchor is the side of its UNION that does not
// read the stratum. Then recursive is the other side. If not, recursive is all
// of its query. all is false when vsql does not add the rows that are already
// in its result again. columns are the columns of its result. The plan of the
// stratum owns anchor and recursive (see create_recursive_union_plan), and the
// members borrow them.
struct RecursiveMember {
	key        voidptr
	all        bool
	has_anchor bool
mut:
	columns   Columns
	anchor    &Plan = unsafe { nil }
	recursive &Plan = unsafe { nil }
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
		if j >= 0 && !members[j].has_anchor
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
	names := join_strings(stratum.map(it.name.sub_entity_name), ', ')

	return sqlstate_42601('WITH RECURSIVE queries ${names} read each other, so one of them must be a UNION of a query that does not read them and one that does')
}

// working_columns are the columns of the working table of query, which has
// the types of the columns of plan. It reads the columns of plan itself,
// because its callers are manualfree, and -autofree would not free them there.
fn working_columns(query &RecursiveQuery, plan &Plan) !Columns {
	columns := plan.columns()
	if columns.len != query.columns.len {
		return sqlstate_42601('WITH query ${query.name.sub_entity_name} has ${query.columns.len} columns, but its query has ${columns.len}')
	}

	// The capacity, so that the array never grows (-autofree does not free
	// the buffer that it outgrows).
	mut working := []Column{cap: columns.len}
	for i in 0 .. columns.len {
		working << Column{
			name:      Identifier{
				sub_entity_name: query.columns[i].sub_entity_name
			}
			typ:       columns[i].typ
			recursive: true
		}
	}

	return working
}

// plan_recursive_sides plans the side of each UNION of the stratum that reads
// the stratum. Each column of the anchor expression that is not recursively
// derived gets the combined type of the two sides. It returns true if this
// changed the type of a column of a working table, because then vsql must plan
// it again.
//
// It is @[manualfree], because the member gets the plan of its side, and
// -autofree must not free it.
@[manualfree]
fn plan_recursive_sides(stratum []&RecursiveQuery, mut members []RecursiveMember, recursive_sides []&QueryExpression, params map[string]Value, mut conn Connection) !bool {
	mut changed := false
	for i in 0 .. members.len {
		if !members[i].has_anchor {
			continue
		}
		before := conn.recursive_reads
		mut recursive := plan_recursive_member(members, *recursive_sides[i], params, mut
			conn)!
		if conn.recursive_reads == before {
			return recursive_anchor_error(stratum)
		}
		mut recursive_columns := recursive.columns()
		// The function is manualfree, so it frees the copies of the columns.
		defer {
			$if autofree {
				unsafe { recursive_columns.free() }
			}
		}
		mut columns := members[i].columns.clone()
		if recursive_columns.len != columns.len {
			recursive.free()
			$if autofree {
				unsafe { columns.free() }
			}
			return sqlstate_42601('each UNION query must have the same number of columns')
		}

		// The type of a column that is not recursively derived does not depend
		// on the types of the working tables, so vsql knows it now.
		mut anchor_columns := members[i].anchor.columns()
		defer {
			$if autofree {
				unsafe { anchor_columns.free() }
			}
		}
		// A pointer to each element, because V copies the element of a
		// for-in loop, and does not free the copy in a manualfree function.
		for j in 0 .. columns.len {
			column := unsafe { &columns[j] }
			typ := combine_types(column.typ, recursive_columns[j].typ) or {
				recursive.free()
				// The function is manualfree, so it frees the texts.
				where := 'in column ${j + 1} of UNION'
				anchor_type := column.typ.str()
				recursive_type := recursive_columns[j].typ.str()
				err42804 := sqlstate_42804(where, anchor_type, recursive_type)
				unsafe {
					free_unfreed_string(where)
					free_unfreed_string(anchor_type)
					free_unfreed_string(recursive_type)
					$if autofree {
						columns.free()
					}
				}
				return err42804
			}
			if !recursive_columns[j].recursive {
				not_null := anchor_columns[j].not_null || recursive_columns[j].not_null
				changed = changed || typ != column.typ || not_null != column.not_null
				// Not a struct update, because -autofree does not free the
				// element that an assignment replaces.
				unsafe {
					columns[j].typ = typ
					columns[j].not_null = not_null
				}
			}
			if !members[i].all {
				// The function is manualfree, so it frees the text.
				operand := 'column ${j + 1} of UNION'
				check_grouping_operand(mut conn, columns[j].typ, operand) or { return failed_recursive_plan(mut recursive, columns, operand, err) }
				unsafe { free_unfreed_string(operand) }
			}
		}
		members[i].recursive = replace_plan(members[i].recursive, recursive)
		// -autofree does not free the old value of a field that is assigned
		// through a reference, so this frees it.
		$if autofree {
			unsafe { members[i].columns.free() }
		}
		members[i].columns = columns
	}

	return changed
}

// plan_recursive_member plans side, the query of a member (or the side of its
// UNION) that reads the working tables. The working tables have the columns of
// members (when vsql knows them).
//
// It is @[manualfree], because each state has the columns of a member, and
// -autofree frees a state at the end of the loop. set_recursive_query keeps a
// copy of the state.
@[manualfree]
fn plan_recursive_member(members []RecursiveMember, side QueryExpression, params map[string]Value, mut conn Connection) !Plan {
	// A pointer to each element, because V copies the element of a
	// for-in loop, and does not free the copy in a manualfree function.
	for i_member in 0 .. members.len {
		member := unsafe { &members[i_member] }
		if member.columns.len > 0 {
			conn.set_recursive_iteration(member.key, member.columns, []Row{})
		} else {
			conn.recursive_queries.delete(member.key)
		}
	}

	return create_query_expression_plan(side, params, mut conn, Correlation{})
}

// set_recursive_query sets the state of a RecursiveQuery (by its key) to a copy
// of state.
fn (mut c Connection) set_recursive_query(key voidptr, state &RecursiveQueryState) {
	copy := own_copy(state)
	c.recursive_queries[key] = copy
}

// plan_recursive_anchor plans side of a UNION of a query of stratum as its
// anchor. It returns nil if side reads the stratum, because then it is not the
// anchor. It is @[manualfree], because the plan that it returns is on the heap
// (see heap_plan).
//
// It is @[unsafe], because it can return nil.
@[manualfree; unsafe]
fn plan_recursive_anchor(stratum []&RecursiveQuery, side QueryExpression, params map[string]Value, mut conn Connection) !&Plan {
	for member in stratum {
		state := RecursiveQueryState{
			anchor: true
			depth:  conn.subquery_scopes.len
		}
		conn.set_recursive_query(voidptr(member), &state)
	}
	plan := create_query_expression_plan(side, params, mut conn, Correlation{}) or {
		if stratum_anchor_read(stratum, conn) {
			// The error is not used, because side is not the anchor.
			drop_error(err)
			return unsafe { nil }
		}
		return err
	}
	return if stratum_anchor_read(stratum, conn) { unsafe { nil } } else { heap_plan(plan) }
}

// failed_recursive_plan frees what plan_recursive_sides made, and returns err.
fn failed_recursive_plan(mut recursive Plan, columns []Column, operand string, err IError) IError {
	recursive.free()
	unsafe {
		free_unfreed_string(operand)
		$if autofree {
			columns.free()
		}
	}
	return move_error(err)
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

// new_working_table_operation reads the working table of the query with key.
// The operation has its own copy of the columns, so that Plan.free can free
// them.
fn new_working_table_operation(key voidptr, columns Columns, conn &Connection) &WorkingTableOperation {
	return &WorkingTableOperation{key, columns, conn, StepStats{}}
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

// execute is @[manualfree], because it returns the rows of state, which is its
// copy of the state of the query.
@[manualfree]
fn (mut o WorkingTableOperation) execute(_ []Row) ![]Row {
	// A pointer to the state, because a copy of the state also copies its
	// columns, and -autofree does not free them.
	state := unsafe { &o.conn.recursive_queries[o.key] }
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
	target  int
	conn    &Connection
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
	// A clone, so that -autofree knows that the caller owns the result.
	return o.members[o.target].columns.clone()
}

// execute is @[manualfree], because each state shares the columns of a member
// of the operation, and -autofree frees them when it returns. The columns of
// each side are local variables for the same reason. -autofree frees the value
// of a call that goes directly to a different function as an argument. This
// value is the columns of the plan.
@[manualfree]
fn (mut o RecursiveUnionOperation) execute(_ []Row) ![]Row {
	// Each loop over the members is "mut member", because V copies a member
	// that is not mut, and this function is manualfree.
	mut previous := map[voidptr]RecursiveQueryState{}
	for mut member in o.members {
		if state := o.conn.recursive_queries[member.key] {
			previous[member.key] = state
		}
	}
	defer {
		for mut member in o.members {
			o.conn.recursive_queries.delete(member.key)
			if state := previous[member.key] {
				o.conn.recursive_queries[member.key] = own_copy(&state)
			}
		}
		$if autofree {
			unsafe { free_map(&previous) }
		}
	}

	mut kept := []RowSet{len: o.members.len}
	mut iterations := [][]Row{len: o.members.len}
	// A defer, so that they are also freed when a member fails.
	defer {
		$if autofree {
			unsafe {
				kept.free()
				iterations.free()
			}
		}
	}
	// The rows of each member are in locals, because -autofree does not free
	// the result of a call with "!" that is an argument. The function is
	// manualfree, so it frees them.
	for i, mut member in o.members {
		if member.has_anchor {
			mut anchor_columns := member.anchor.columns()
			mut anchor_rows := member.anchor.execute_nested(mut o.stats)!
			iterations[i] = o.add_rows(i, mut kept[i], anchor_rows, anchor_columns)!
			$if autofree {
				unsafe { anchor_columns.free() }
			}
			// The rows, and not only the array, because array.free does not
			// free the elements.
			$if autofree {
				drop_rows(&anchor_rows)
			}
		}
	}
	for iterations.any(it.len > 0) {
		for i, mut member in o.members {
			o.conn.set_recursive_iteration(member.key, member.columns, iterations[i])
		}
		for i, mut member in o.members {
			mut recursive_columns := member.recursive.columns()
			mut recursive_rows := member.recursive.execute_nested(mut o.stats)!
			added := o.add_rows(i, mut kept[i], recursive_rows, recursive_columns)!
			$if autofree {
				unsafe {
					recursive_columns.free()
					iterations[i].free()
				}
			}
			$if autofree {
				drop_rows(&recursive_rows)
			}
			iterations[i] = added
		}
	}

	return o.rows(o.target, kept[o.target].rows)
}

// set_recursive_iteration sets the state of a RecursiveQuery (by its key) to
// the rows of the previous iteration. It is not manualfree (unlike
// RecursiveUnionOperation.execute), so that -autofree frees its state, which
// has its own copy of columns and rows.
fn (mut c Connection) set_recursive_iteration(key voidptr, columns Columns, rows []Row) {
	state := RecursiveQueryState{
		depth:   c.subquery_scopes.len
		columns: columns
		rows:    rows
	}
	c.set_recursive_query(key, &state)
}

// add_rows adds each of rows (which have columns) to kept, the result of member
// i. For UNION DISTINCT, it does not add a row that is already in kept. It
// returns the rows that it added.
fn (mut o RecursiveUnionOperation) add_rows(i int, mut kept RowSet, rows []Row, columns Columns) ![]Row {
	member := &o.members[i]
	mut added := [][]Value{}
	for row in rows {
		mut values := []Value{}
		for j, column in columns {
			// A local, because -autofree does not free a call result that is an
			// argument.
			value := row.get_column(column)!
			values << convert_to_combined_type(mut o.conn, value, member.columns[j].typ)!
		}
		if member.all || kept.find(o.conn, values)! < 0 {
			kept.add(values)
			added << values
		}
	}

	return o.rows(i, added)
}

//
// The rows share their keys (see RowData). A map of the values of each row
// was never freed, and neither was each key that it got from id().
fn (o &RecursiveUnionOperation) rows(i int, all_values [][]Value) []Row {
	columns := o.members[i].columns
	mut names := []string{cap: columns.len}
	for column in columns {
		names << column.name.id()
	}
	keys := row_keys(names)
	// The capacity, so that the array never grows (-autofree does not free
	// the buffer that it outgrows).
	mut rows := []Row{cap: all_values.len}
	for values in all_values {
		rows << Row{
			data: RowData{keys, values.clone()}
		}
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
		// A local, because -autofree does not free a struct literal that is an
		// argument. It also does not free a local that is a field of a struct
		// literal.
		mut wrapped := QueryExpression{}
		unsafe {
			wrapped.body = p.new_parenthesized_query_expression(query)
		}
		return p.with_query_expression(list, wrapped), false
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
		// Locals, because -autofree does not free a call result that is an
		// argument.
		first := p.with_list_element()!
		mut list := p.add_with_list_element([]WithListElement{}, first)!
		for p.accept(token_operator_comma) {
			element := p.with_list_element()!
			list = p.add_with_list_element(list, element)!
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

	// A local, because -autofree does not free the fields of a struct when a
	// later field fails.
	query := subquery.body as QueryExpression

	return WithListElement{
		name:    name
		columns: columns
		query:   query
	}
}

// recursive_with_list_element is a <with list element> of a WITH RECURSIVE,
// which must have a <with column list>.
fn (mut p Parser) recursive_with_list_element() !WithListElement {
	query_name := p.query_name()!
	mut query := p.add_recursive_query_name(query_name)!
	if !p.accept(token_operator_left_paren) {
		p.expect(token_as)!
		// A local, because -autofree does not free a call result that is not
		// used.
		subquery := p.table_subquery()!
		_ = subquery
		return recursive_with_needs_columns(query)
	}
	columns := p.column_name_list()!
	p.expect(token_operator_right_paren)!
	p.expect(token_as)!

	// A local, because -autofree does not free the result of a call with "!"
	// that is an argument.
	subquery := p.table_subquery()!
	return p.finish_recursive_with_list_element(mut query, columns, subquery)!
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
		// A local, because -autofree does not free the result of a call with
		// "!" that is an argument.
		right := p.query_term(none)!
		left = p.new_set_operation(left, op, all, right)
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
		// A local, because -autofree does not free the result of a call with
		// "!" that is an argument.
		right := p.query_primary()!
		left = p.new_set_operation(left, 'INTERSECT', all, right)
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

	// A box, because "&table_expression" copies it to the heap, and
	// -autofree does not free the copy.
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

	// A local, because -autofree frees clause after a spread only when the
	// spread is not returned.
	retyped := FetchFirstClause{
		...clause
		with_ties: true
	}
	return retyped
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

	// Indexes, because -autofree does not free the copy of each element.
	last := p.with_scopes.len - 1
	for i in 0 .. p.with_scopes[last].len {
		if p.with_scopes[last][i].recursive_query == query {
			// -autofree does not free the old value of an assignment.
			drop_with_list_element(&p.with_scopes[last][i])
			p.with_scopes[last][i] = own_copy(&element)
		}
	}

	return element
}
