module vsql

// ISO/IEC 9075-2:2023, 7.6, <table reference>
//
// This file contains the table references in FROM.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.17.11, Range variables

struct Correlation {
	name    Identifier
	columns []Identifier
	// degree is the number of columns of a view, when it is not zero. The query
	// of the view can have more columns than at CREATE VIEW (see
	// create_view_plan). vsql leaves out these columns.
	degree int
}

struct TablePrimary {
	body        TablePrimaryBody
	correlation Correlation
	// with_query is set when the table primary is a <query name> that vsql
	// reads like a derived table (see table_or_query_name_primary). It
	// identifies its <with list element>, so that each read of it has the same
	// result (see WithResult).
	with_query voidptr
}

type TableReference = QualifiedJoin | TablePrimary

fn (e TableReference) pstr(params map[string]Value) string {
	match e {
		QualifiedJoin {
			natural := if e.specification is NaturalJoin { 'NATURAL ' } else { '' }
			return '${e.left_table.pstr(params)} ${natural}${e.join_type} JOIN ${e.right_table.pstr(params)} ${e.specification.pstr(params)}'.trim_right(' ')
		}
		TablePrimary {
			mut s := match e.body {
				Identifier { e.body.str() }
				QueryExpression { '(${e.body.pstr(params)})' }
				TableFunction { e.body.pstr(params) }
				JsonTable { e.body.pstr(params) }
				RecursiveQueryReference { e.body.query.name.str() }
				DataChangeDeltaTable { e.body.str() }
			}

			if e.correlation.name.sub_entity_name != '' {
				s += ' AS ${e.correlation.name}'
			}

			if e.correlation.columns.len > 0 {
				mut columns := []string{}
				for column in e.correlation.columns {
					columns << column.str()
				}
				s += ' (${columns.join(', ')})'
			}

			return s
		}
	}
}

enum JoinType {
	inner
	left
	right
	full
}

fn (t JoinType) str() string {
	return match t {
		.inner { 'INNER' }
		.left { 'LEFT' }
		.right { 'RIGHT' }
		.full { 'FULL' }
	}
}

// left_table and right_table are references because a TableReference can be a
// QualifiedJoin, and V stores a sum type's value inline.
struct QualifiedJoin {
	left_table    &TableReference
	join_type     JoinType
	right_table   &TableReference
	specification JoinSpecification
	// cross is true for a comma or CROSS JOIN. Its specification is always
	// TRUE, so the planner can also add a WHERE condition to it (see
	// add_where_join_condition).
	cross bool
}

// A JoinSpecification is an ON condition, the columns of a USING, or NATURAL.
type JoinSpecification = BooleanValueExpression | NaturalJoin | []Identifier

// NaturalJoin is a NATURAL join, which has no ON or USING.
struct NaturalJoin {}

fn (e JoinSpecification) pstr(params map[string]Value) string {
	return match e {
		BooleanValueExpression {
			'ON ${e.pstr(params)}'
		}
		NaturalJoin {
			''
		}
		[]Identifier {
			'USING (${e.map(it.str()).join(', ')})'
		}
	}
}

fn new_qualified_join(left_table &TableReference, join_type JoinType, right_table &TableReference, specification JoinSpecification) QualifiedJoin {
	return QualifiedJoin{left_table, join_type, right_table, specification, false}
}

// new_cross_join is a comma in FROM: the same as an inner join with a condition
// that is always true.
//
// ISO/IEC 9075-2:2023, 7.5, <from clause>, General Rules, 1.b
fn new_cross_join(left_table &TableReference, right_table &TableReference) QualifiedJoin {
	return QualifiedJoin{left_table, .inner, right_table, true_condition(), true}
}

// true_condition is a search condition that is always TRUE.
fn true_condition() BooleanValueExpression {
	primary := new_ref(BooleanPrimary(BooleanPredicand(NonparenthesizedValueExpressionPrimary(ValueSpecification(new_boolean_value(true))))))
	return BooleanValueExpression{
		term: BooleanTerm{
			factor: new_boolean_test(primary, false, none, false)
		}
	}
}

// column_name_list is a <column name list>: column names separated by commas.
fn (mut p Parser) column_name_list() ![]Identifier {
	mut columns := []Identifier{}
	columns << p.column_name()!
	for p.accept(token_operator_comma) {
		columns << p.column_name()!
	}

	return columns
}

// table_reference is a <table reference>: a table_factor, or a joined table. The
// joins are left associative, except that the right of a JOIN (with a
// join_specification) is a whole table_reference, so "a JOIN b JOIN c ON x ON
// y" is "a JOIN (b JOIN c ON x) ON y".
fn (mut p Parser) table_reference() !TableReference {
	mut left := p.table_factor_or_parenthesized_joined_table()!
	for {
		match p.peek() {
			token_cross {
				p.pos++
				p.expect(token_join)!
				// ISO/IEC 9075-2:2023, 7.10, <joined table>, Conformance Rules, 1
				p.flag('F407')
				right := new_ref[TableReference](p.table_factor_or_parenthesized_joined_table()!)
				left = TableReference(new_cross_join(new_ref[TableReference](left), right))
			}
			token_natural {
				p.pos++
				join_type := p.join_type() or { JoinType.inner }
				p.expect(token_join)!
				// ISO/IEC 9075-2:2023, 7.10, <joined table>, Conformance Rules, 2
				p.flag('F405')
				right := new_ref[TableReference](p.table_factor_or_parenthesized_joined_table()!)
				left = TableReference(new_qualified_join(new_ref[TableReference](left), join_type, right,
					NaturalJoin{}))
			}
			token_join, token_inner, token_left, token_right, token_full {
				join_type := p.join_type() or { JoinType.inner }
				p.expect(token_join)!
				right := new_ref[TableReference](p.table_reference()!)
				left = TableReference(new_qualified_join(new_ref[TableReference](left), join_type, right,
					p.join_specification()!))
			}
			else {
				return left
			}
		}
	}
}

// table_factor_or_parenthesized_joined_table is a table_factor, or a joined
// table in parentheses. The parser tries a <derived table> first (see
// parenthesized). If that is not possible, it is a joined table in
// parentheses, such as "((SELECT 1) AS t JOIN u ON TRUE)".
fn (mut p Parser) table_factor_or_parenthesized_joined_table() !TableReference {
	if p.peek() != token_operator_left_paren {
		return TableReference(p.table_primary()!)
	}
	if p.at_subquery(0) {
		mark := p.mark()
		if primary := p.table_primary() {
			return TableReference(primary)
		} else {
			if err !is ParseUnhandled {
				return err
			}
		}
		p.reset(mark)
	}

	return TableReference(p.parenthesized_joined_table()!)
}

// parenthesized_joined_table is a joined table in parentheses (it cannot be
// only a table_factor), with one or more parentheses.
fn (mut p Parser) parenthesized_joined_table() !QualifiedJoin {
	p.expect(token_operator_left_paren)!
	reference := p.table_reference()!
	p.expect(token_operator_right_paren)!
	if reference is QualifiedJoin {
		return reference
	}

	return unhandled()
}

// table_primary is a <table primary>: a table (or query name), a table function
// or a derived table, with a correlation name or not. A derived table without
// a name is not in the standard (V201-02).
fn (mut p Parser) table_primary() !TablePrimary {
	if p.peek() == token_operator_left_paren {
		// ISO/IEC 9075-2:2023, 7.6, <table reference>, Conformance Rules, 6
		subquery := p.table_subquery()!
		p.flag('F591')
		correlation := p.correlation_or_recognition()!
		if correlation.name.sub_entity_name == '' {
			// ISO/IEC 9075-2:2023, 7.6, <table reference>, Format
			p.flag(vsql_derived_table_without_name)
			return subquery
		}
		return TablePrimary{
			body:        subquery.body
			correlation: correlation
		}
	}

	// A JSON_TABLE must have a correlation name.
	//
	// ISO/IEC 9075-2:2023, 7.6, <table reference>, Format
	if p.peek() == token_json_table {
		table := p.json_table()!
		correlation := p.correlation_or_recognition()!
		if correlation.name.sub_entity_name == '' {
			return sqlstate_42601('JSON_TABLE needs a correlation name')
		}
		return TablePrimary{
			body:        table
			correlation: correlation
		}
	}

	// A function call in FROM, such as GENERATE_SERIES(1, 3), is a vsql
	// extension (see TableFunction). Its name cannot have a qualifier, because
	// "FROM a.b" is a table until the "(" after it.
	if p.peek_at(1) == token_operator_left_paren {
		name := new_function_identifier(p.identifier()!.identifier)!
		function := TableFunction{
			name: name
			args: p.sql_argument_list()!
		}
		return TablePrimary{
			body:        function
			correlation: p.correlation_or_recognition()!
		}
	}

	// A data change delta table can have a correlation name or not.
	if p.peek() in [token_final, token_new, token_old] && p.peek_at(1) == token_table {
		return TablePrimary{
			body:        p.data_change_delta_table()!
			correlation: p.correlation_or_recognition()!
		}
	}

	name := p.table_name()!
	correlation := p.correlation_or_recognition()!

	return p.table_or_query_name_primary(name, correlation)
}

// data_change_delta_table is a <data change delta table>: the rows that an
// INSERT, UPDATE or DELETE changes. A MERGE is not possible.
fn (mut p Parser) data_change_delta_table() !DataChangeDeltaTable {
	result_option := match p.peek() {
		token_final { 'FINAL' }
		token_new { 'NEW' }
		else { 'OLD' }
	}
	p.pos++
	p.expect(token_table)!
	p.expect(token_operator_left_paren)!
	stmt := match p.peek() {
		token_delete { p.delete_statement_searched()! }
		token_insert { p.insert_statement()! }
		token_update { p.update_statement_searched()! }
		else { return unhandled() }
	}
	p.expect(token_operator_right_paren)!
	// ISO/IEC 9075-2:2023, 7.6, <table reference>, Conformance Rules, 11
	p.flag('T495')

	return new_data_change_delta_table(result_option, stmt)
}

// correlation_or_recognition is the correlation name of a table (if there is
// one), and its column names. When a left parenthesis comes after ILIKE, the
// lexer cannot know that ILIKE is a name (see is_ilike_operator). But here, it
// cannot be an operator.
fn (mut p Parser) correlation_or_recognition() !Correlation {
	mut name := Identifier{}
	if p.peek() == token_operator_ilike && p.peek_at(1) == token_operator_left_paren {
		p.pos++
		name = new_column_identifier('ILIKE')!
	} else if p.accept(token_as) || p.at_identifier() {
		name = p.correlation_name()!
	} else {
		return Correlation{}
	}

	if !p.accept(token_operator_left_paren) {
		return Correlation{
			name: name
		}
	}
	columns := p.column_name_list()!
	p.expect(token_operator_right_paren)!

	return Correlation{
		name:    name
		columns: columns
	}
}

// A DataChangeDeltaTable is the rows that an INSERT, UPDATE or DELETE changes,
// such as "FINAL TABLE (INSERT INTO t VALUES 1)". result_option is 'FINAL',
// 'NEW' or 'OLD'. The statement runs when vsql reads the rows (see
// DataChangeOperation).
struct DataChangeDeltaTable {
	result_option string
	stmt          DataChangeStatement
}

type DataChangeStatement = DeleteStatementSearched | InsertStatement | UpdateStatementSearched

fn new_data_change_delta_table(result_option string, stmt Stmt) DataChangeDeltaTable {
	return DataChangeDeltaTable{
		result_option: result_option
		stmt:          match stmt {
			DeleteStatementSearched { DataChangeStatement(stmt) }
			UpdateStatementSearched { DataChangeStatement(stmt) }
			else { DataChangeStatement(stmt as InsertStatement) }
		}
	}
}

fn (d DataChangeDeltaTable) str() string {
	return '${d.result_option} TABLE (${d.stmt.name()} ${d.stmt.table_name()})'
}

// name is the keywords that the statement starts with.
fn (stmt DataChangeStatement) name() string {
	return match stmt {
		DeleteStatementSearched { 'DELETE FROM' }
		InsertStatement { 'INSERT INTO' }
		UpdateStatementSearched { 'UPDATE' }
	}
}

// table_name is the table that the statement changes (its subject table).
fn (stmt DataChangeStatement) table_name() Identifier {
	return match stmt {
		DeleteStatementSearched { stmt.table_name }
		InsertStatement { stmt.table_name }
		UpdateStatementSearched { stmt.table_name }
	}
}

// change runs the statement and returns the rows that it changed.
fn (stmt DataChangeStatement) change(mut conn Connection, params map[string]Value) !DataChange {
	return match stmt {
		DeleteStatementSearched { stmt.change(mut conn, params)! }
		InsertStatement { stmt.change(mut conn, params)! }
		UpdateStatementSearched { stmt.change(mut conn, params)! }
	}
}

// data_change_name is the name of the statement ('INSERT', 'UPDATE' or
// 'DELETE') of the data change delta table that the query reads. It is empty
// if the query does not read a data change delta table. Such a query changes
// the database. Thus, it is an SQL-data change statement.
//
// ISO/IEC 9075-2:2023, 4.41.2.3, SQL-data change statements
fn (q QueryExpression) data_change_name() string {
	body := q.body
	if body is QuerySpecification {
		from_clause := body.table_expression.from_clause
		if from_clause is TablePrimary {
			table_body := from_clause.body
			if table_body is DataChangeDeltaTable {
				return table_body.stmt.name().all_before(' ')
			}
		}
	}

	return ''
}

// data_change_name is the data_change_name of a query, or of the query of a
// DECLARE CURSOR, see QueryExpression.data_change_name.
fn data_change_name(stmt Stmt) string {
	return match stmt {
		DeclareCursor { stmt.query.data_change_name() }
		QueryExpression { stmt.data_change_name() }
		else { '' }
	}
}

// cursor_data_change_name is the data_change_name of the query of a cursor.
// When it is not empty, an OPEN of the cursor changes the database. It is
// empty if there is no cursor.
fn (conn &Connection) cursor_data_change_name(name string) string {
	cursor := conn.cursors[name] or { return '' }

	return cursor.query.data_change_name()
}

// returning is stmt (an INSERT, UPDATE or DELETE) with its RETURNING, if it
// has one. RETURNING is a vsql extension, which feature flags (see
// returning_query). A positioned UPDATE or DELETE cannot have a RETURNING.
fn (mut p Parser) returning(stmt Stmt, feature string) !Stmt {
	if p.peek() != token_operator_returning || stmt is UpdateStatementPositioned
		|| stmt is DeleteStatementPositioned {
		return stmt
	}
	p.pos++
	p.flag(feature)
	exprs := p.select_sublist_list()!
	for item in exprs {
		if item is QualifiedAsteriskExpr && item.is_bare() {
			if exprs.len == 1 {
				return with_returning(stmt, AsteriskExpr(true))
			}
			p.flag(vsql_asterisk_with_other_items)
		}
	}

	return with_returning(stmt, exprs)
}

// with_returning adds a RETURNING to an INSERT, UPDATE or DELETE.
fn with_returning(stmt Stmt, returning SelectList) Stmt {
	return match stmt {
		DeleteStatementSearched {
			Stmt(DeleteStatementSearched{
				...stmt
				returning: returning
			})
		}
		UpdateStatementSearched {
			Stmt(UpdateStatementSearched{
				...stmt
				returning: returning
			})
		}
		else {
			Stmt(InsertStatement{
				...stmt as InsertStatement
				returning: returning
			})
		}
	}
}

// returning_query is the query that is the same as an INSERT, UPDATE or DELETE
// with a RETURNING (a vsql extension, as in PostgreSQL). It is none if the
// statement does not have a RETURNING. "INSERT INTO t ... RETURNING x" is
// "SELECT x FROM NEW TABLE (INSERT INTO t ...) AS t". An UPDATE is the same. A
// DELETE uses OLD TABLE.
//
// The correlation name is the correlation name of the statement, or if there
// is none, the name of the table. Thus, a column can have the same qualifier as
// in the WHERE.
fn returning_query(stmt Stmt) ?QueryExpression {
	mut result_option := 'NEW'
	mut correlation_name := Identifier{}
	mut returning := SelectList(AsteriskExpr(true))
	mut change := DataChangeStatement(InsertStatement{})
	match stmt {
		DeleteStatementSearched {
			returning = stmt.returning or { return none }
			result_option = 'OLD'
			correlation_name = stmt.correlation_name
			change = DeleteStatementSearched{
				...stmt
				returning: none
			}
		}
		InsertStatement {
			returning = stmt.returning or { return none }
			change = InsertStatement{
				...stmt
				returning: none
			}
		}
		UpdateStatementSearched {
			returning = stmt.returning or { return none }
			correlation_name = stmt.correlation_name
			change = UpdateStatementSearched{
				...stmt
				returning: none
			}
		}
		else {
			return none
		}
	}

	if correlation_name.sub_entity_name == '' {
		correlation_name = Identifier{
			sub_entity_name: change.table_name().entity_name
		}
	}

	return QueryExpression{
		body: SimpleTable(QuerySpecification{
			exprs:            returning
			table_expression: &TableExpression{
				from_clause: TablePrimary{
					body:        DataChangeDeltaTable{result_option, change}
					correlation: Correlation{
						name: correlation_name
					}
				}
			}
		})
	}
}

// A DataChange is the rows that an INSERT, UPDATE or DELETE changed, in the
// order of the changes. Each row is as the storage keeps it (see
// Row.for_storage):
//
// - old has each row that an UPDATE or DELETE identified, before the change.
// - new has each row that an INSERT or UPDATE identified, after the change.
//
// A row that an UPDATE does not change is in old and in new.
struct DataChange {
	old []Row
	new []Row
}

// A DataChangeOperation runs the statement of a data change delta table, then
// returns its old or new rows. Its columns are the columns of the table that
// the statement changes.
//
// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 11.c
struct DataChangeOperation {
	delta  DataChangeDeltaTable
	table  Table
	params map[string]Value
mut:
	conn &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &DataChangeOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &DataChangeOperation) connection() &Connection {
	return o.conn
}

// new_data_change_operation returns an error if the statement cannot have the
// result option. An INSERT has no old rows, and a DELETE has no new rows.
//
// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 11, 11.a.i and 11.a.ii
fn new_data_change_operation(delta DataChangeDeltaTable, params map[string]Value, mut conn Connection) !DataChangeOperation {
	if (delta.stmt is InsertStatement && delta.result_option == 'OLD')
		|| (delta.stmt is DeleteStatementSearched && delta.result_option != 'OLD') {
		return sqlstate_42601('${delta.result_option} TABLE cannot be used with ${delta.stmt.name().all_before(' ')}')
	}

	return DataChangeOperation{
		delta:  delta
		table:  conn.resolved_table(delta.stmt.table_name())!
		params: params
		conn:   conn
	}
}

fn (o DataChangeOperation) str() string {
	columns := o.columns().map(Column{
		name:     Identifier{
			sub_entity_name: it.name.sub_entity_name
		}
		typ:      it.typ
		not_null: it.not_null
	})

	return '${o.delta} (${Columns(columns)})'
}

fn (o DataChangeOperation) columns() Columns {
	return o.table.result_columns()
}

// execute runs the statement. While the statement of a FINAL TABLE runs, no
// other part of the statement (such as a referential action) can change its
// table.
//
// ISO/IEC 9075-2:2023, 7.6, <table reference>, General Rules, 5, 5.a and 5.c
fn (mut o DataChangeOperation) execute(_ []Row) ![]Row {
	mut conn := o.conn
	if o.delta.result_option == 'FINAL' {
		conn.restricted_tables << o.table.name.storage_id()
	}
	defer {
		if o.delta.result_option == 'FINAL' {
			conn.restricted_tables.delete_last()
		}
	}

	change := o.delta.stmt.change(mut conn, o.params)!

	// ISO/IEC 9075-2:2023, 7.6, <table reference>, General Rules, 5.b
	return if o.delta.result_option == 'OLD' { change.old } else { change.new }
}
