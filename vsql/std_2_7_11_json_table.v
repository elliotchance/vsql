module vsql

// ISO/IEC 9075-2:2023, 7.11, <JSON table>
//
// This file contains JSON_TABLE, which is a table in FROM. It has a row for
// each item that an SQL/JSON path finds in a JSON, such as:
//
//   SELECT * FROM JSON_TABLE(j, 'lax $.items[*]'
//     COLUMNS (n FOR ORDINALITY, price NUMERIC(10, 2) PATH 'lax $.price')) AS t
//
// The value of each column is found with the path of the column, which starts
// at the item of the row, like JSON_VALUE or JSON_QUERY. A NESTED PATH has rows
// for each item that its path finds in the item of its parent.
//
// The standard gives the semantics of JSON_TABLE as a transformation into
// lateral joins of JSON_TABLE_PRIMITIVE (a table that has only the columns of
// one COLUMNS). vsql does not make this transformation. It makes the rows that
// the transformation makes, with the same rules (see JsonTableOperation).
// JSON_TABLE_PRIMITIVE is not a syntax that a statement can use.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Conformance Rules, 1
//
// JSON_TABLE is lateral. Its arguments can refer to the columns of the tables
// before it in FROM (see Connection.lateral_tables and JoinOperation.lateral).

// JsonTableErrorBehavior is a <JSON table error behavior>.
enum JsonTableErrorBehavior {
	is_error // ERROR
	is_empty // EMPTY
}

// JsonTable is a <JSON table>. The <JSON table path name> is in common. A
// path name that is not specified has no name, because vsql does not refer to
// it. plan is the <JSON table specific plan>, default_plan is the
// <JSON table default plan choices> of a <JSON table default plan>, and
// on_error is none if it is not specified.
//
// ISO/IEC 9075-2:2023, 10.14, <JSON API common syntax>, Syntax Rules, 2.b
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.g.ii
struct JsonTable {
	common       JsonApiCommonSyntax
	columns      []JsonTableColumn
	plan         ?JsonTablePlan
	default_plan []string
	on_error     ?JsonTableErrorBehavior
}

// JsonTablePlanKind is the kind of a JsonTablePlan.
enum JsonTablePlanKind {
	is_name  // <JSON table path name>
	is_outer // <JSON table plan outer>
	is_inner // <JSON table plan inner>
	is_union // <JSON table plan union>
	is_cross // <JSON table plan cross>
}

// JsonTablePlan is a <JSON table plan>. name is the <JSON table path name> of
// a path name, OUTER or INNER. plans is the <JSON table plan primary> of OUTER
// or INNER, or the operands of UNION or CROSS. A <JSON table plan primary> in
// parentheses is the plan in it.
struct JsonTablePlan {
	kind  JsonTablePlanKind
	name  string
	plans []JsonTablePlan
}

fn (e JsonTablePlan) pstr() string {
	return match e.kind {
		.is_name {
			requote_identifier(e.name)
		}
		.is_outer {
			'${requote_identifier(e.name)} OUTER ${e.plans[0].primary_pstr()}'
		}
		.is_inner {
			'${requote_identifier(e.name)} INNER ${e.plans[0].primary_pstr()}'
		}
		.is_union {
			e.plans.map(it.primary_pstr()).join(' UNION ')
		}
		.is_cross {
			e.plans.map(it.primary_pstr()).join(' CROSS ')
		}
	}
}

// primary_pstr is the text of the plan as a <JSON table plan primary>.
fn (e JsonTablePlan) primary_pstr() string {
	if e.kind == .is_name {
		return e.pstr()
	}

	return '(${e.pstr()})'
}

// JsonTableColumn is a <JSON table column definition>.
type JsonTableColumn = JsonTableFormattedColumn
	| JsonTableNestedColumns
	| JsonTableOrdinalityColumn
	| JsonTableRegularColumn

// JsonTableOrdinalityColumn is a <JSON table ordinality column definition>.
struct JsonTableOrdinalityColumn {
	name Identifier
}

// JsonTableRegularColumn is a <JSON table regular column definition>.
// has_path is false if path is the implicit path. A behavior that is none is
// not specified.
struct JsonTableRegularColumn {
	name     Identifier
	typ      Type
	path     JsonPath
	has_path bool
	on_empty ?JsonBehavior
	on_error ?JsonBehavior
}

// JsonTableFormattedColumn is a <JSON table formatted column definition>.
// format is its FORMAT JSON. has_path is false if path is the
// implicit path. An option that is none is not specified.
struct JsonTableFormattedColumn {
	name        Identifier
	typ         Type
	format      JsonFormat
	path        JsonPath
	has_path    bool
	wrapper     ?JsonWrapper
	omit_quotes ?bool
	on_empty    ?JsonQueryBehavior
	on_error    ?JsonQueryBehavior
}

// JsonTableNestedColumns is a <JSON table nested columns>. name is the <JSON
// table path name>, or empty if it is not specified.
struct JsonTableNestedColumns {
	path    JsonPath
	name    string
	columns []JsonTableColumn
}

fn (e JsonTable) pstr(params map[string]Value) string {
	mut s := 'JSON_TABLE(${e.common.pstr(params)} ${json_table_columns_pstr(e.columns, params)}'
	if plan := e.plan {
		s += ' PLAN (${plan.pstr()})'
	}
	if e.default_plan.len > 0 {
		s += ' PLAN DEFAULT (${e.default_plan.join(', ')})'
	}
	if on_error := e.on_error {
		s += if on_error == .is_error { ' ERROR ON ERROR' } else { ' EMPTY ON ERROR' }
	}

	return s + ')'
}

fn json_table_columns_pstr(columns []JsonTableColumn, params map[string]Value) string {
	return 'COLUMNS (${columns.map(it.pstr(params)).join(', ')})'
}

fn (e JsonTableColumn) pstr(params map[string]Value) string {
	match e {
		JsonTableOrdinalityColumn {
			return '${e.name.str()} FOR ORDINALITY'
		}
		JsonTableRegularColumn {
			mut s := '${e.name.str()} ${e.typ}'
			if e.has_path {
				s += ' PATH ${e.path.pstr()}'
			}
			if on_empty := e.on_empty {
				s += ' ${on_empty.pstr(params)} ON EMPTY'
			}
			if on_error := e.on_error {
				s += ' ${on_error.pstr(params)} ON ERROR'
			}
			return s
		}
		JsonTableFormattedColumn {
			mut s := '${e.name.str()} ${e.typ}${e.format}'
			if e.has_path {
				s += ' PATH ${e.path.pstr()}'
			}
			if wrapper := e.wrapper {
				s += ' ${wrapper} WRAPPER'
			}
			if omit_quotes := e.omit_quotes {
				s += if omit_quotes { ' OMIT QUOTES' } else { ' KEEP QUOTES' }
			}
			if on_empty := e.on_empty {
				s += ' ${on_empty} ON EMPTY'
			}
			if on_error := e.on_error {
				s += ' ${on_error} ON ERROR'
			}
			return s
		}
		JsonTableNestedColumns {
			mut s := 'NESTED PATH ${e.path.pstr()}'
			if e.name != '' {
				s += ' AS ${requote_identifier(e.name)}'
			}
			return s + ' ${json_table_columns_pstr(e.columns, params)}'
		}
	}
}

// json_table is a <JSON table>. It is flagged with T821 (by the <JSON API
// common syntax>), PLAN is flagged with T824, PLAN DEFAULT is flagged with T838
// and ON ERROR is flagged with T825.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Conformance Rules, 2, 3, 4 and 5
fn (mut p Parser) json_table() !JsonTable {
	p.expect(token_json_table)!
	p.expect(token_operator_left_paren)!
	common := p.json_api_common_syntax(true)!
	columns := p.json_table_columns_clause()!
	mut plan := ?JsonTablePlan(none)
	mut default_plan := []string{}
	if p.accept(token_plan) {
		if p.accept(token_default) {
			p.expect(token_operator_left_paren)!
			default_plan = p.json_table_default_plan_choices()!
			p.expect(token_operator_right_paren)!
			p.flag('T838')
		} else {
			p.expect(token_operator_left_paren)!
			plan = p.json_table_plan()!
			p.expect(token_operator_right_paren)!
			p.flag('T824')
		}
	}
	mut on_error := ?JsonTableErrorBehavior(none)
	if p.peek() in [token_error, token_empty] {
		on_error = if p.accept(token_error) {
			JsonTableErrorBehavior.is_error
		} else {
			p.pos++
			JsonTableErrorBehavior.is_empty
		}
		p.flag('T825')
		p.expect(token_on)!
		p.expect(token_error)!
	}
	p.expect(token_operator_right_paren)!

	table := JsonTable{common, columns, plan, default_plan, on_error}
	if table.check_names()! {
		p.flag('T827')
	}
	if plan_ := plan {
		table.check_plan(plan_)!
	}
	if default_plan.len > 0 {
		mut parents := map[string]string{}
		json_table_plan_parents('', columns, mut parents)!
	}

	return table
}

// json_table_default_plan_choices are the <JSON table default plan choices>:
// INNER or OUTER, and UNION or CROSS, in either order. Each one is optional,
// but the choices cannot be empty.
fn (mut p Parser) json_table_default_plan_choices() ![]string {
	mut choices := [p.json_table_default_plan_choice([token_inner, token_outer, token_union,
		token_cross])!]
	if p.accept(token_operator_comma) {
		choices << if choices[0] in ['INNER', 'OUTER'] {
			p.json_table_default_plan_choice([token_union, token_cross])!
		} else {
			p.json_table_default_plan_choice([token_inner, token_outer])!
		}
	}

	return choices
}

// json_table_default_plan_choice is one of the tokens.
fn (mut p Parser) json_table_default_plan_choice(tokens []int) !string {
	for token in tokens {
		if p.accept(token) {
			return token_display_name(token)
		}
	}

	return unhandled()
}

// json_table_plan is a <JSON table plan>.
fn (mut p Parser) json_table_plan() !JsonTablePlan {
	if p.peek() == token_operator_left_paren {
		return p.json_table_plan_sibling(p.json_table_plan_primary()!)!
	}

	name := p.column_name()!.sub_entity_name
	if p.accept(token_outer) {
		return JsonTablePlan{.is_outer, name, [p.json_table_plan_primary()!]}
	}
	if p.accept(token_inner) {
		return JsonTablePlan{.is_inner, name, [p.json_table_plan_primary()!]}
	}

	return p.json_table_plan_sibling(JsonTablePlan{
		kind: .is_name
		name: name
	})!
}

// json_table_plan_sibling is a <JSON table plan union> or a <JSON table plan
// cross> that starts with first, or first if it does not have UNION or CROSS
// next. UNION and CROSS cannot be mixed without parentheses.
fn (mut p Parser) json_table_plan_sibling(first JsonTablePlan) !JsonTablePlan {
	token := p.peek()
	if token !in [token_union, token_cross] {
		return first
	}
	mut plans := [first]
	for p.accept(token) {
		plans << p.json_table_plan_primary()!
	}

	return JsonTablePlan{
		kind:  if token == token_union { .is_union } else { .is_cross }
		plans: plans
	}
}

// json_table_plan_primary is a <JSON table plan primary>.
fn (mut p Parser) json_table_plan_primary() !JsonTablePlan {
	if p.accept(token_operator_left_paren) {
		plan := p.json_table_plan()!
		p.expect(token_operator_right_paren)!
		return plan
	}

	return JsonTablePlan{
		kind: .is_name
		name: p.column_name()!.sub_entity_name
	}
}

// check_plan checks the PLAN. Each NESTED PATH must have a path name (also with
// PLAN DEFAULT, see json_table_plan_parents), and each
// path name must be in the plan once. The path names after OUTER or INNER must
// be the children of the path name before it, which can be joined with UNION
// or CROSS. So the plan starts with the path name of the JSON_TABLE.
//
// Syntax Rules, 1.j.ii only says that a path name after OUTER or INNER must be
// in the NESTED COLUMNS of the path name before it. But it must be a child of
// it. The rows of a NESTED COLUMNS are found in the rows of its parent (Syntax
// Rules, 1.k.iii.6.B.II).
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.g.i, 1.j.i and 1.j.ii
fn (e JsonTable) check_plan(plan JsonTablePlan) ! {
	if e.common.path_name == '' {
		return sqlstate_42601('PLAN requires a path name after the path of JSON_TABLE')
	}
	mut parents := {
		e.common.path_name: ''
	}
	json_table_plan_parents(e.common.path_name, e.columns, mut parents)!
	mut used := map[string]bool{}
	check_json_table_plan(plan, '', parents, mut used)!
	for name, _ in parents {
		if name !in used {
			return sqlstate_42601('${requote_identifier(name)} is not in PLAN')
		}
	}
}

// json_table_plan_parents sets the parent of each NESTED COLUMNS in columns,
// which is parent, and the parents of their NESTED COLUMNS. Each one must have
// a path name, because the JSON_TABLE has a PLAN or a PLAN DEFAULT.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.g.i
fn json_table_plan_parents(parent string, columns []JsonTableColumn, mut parents map[string]string) ! {
	for column in columns {
		if column is JsonTableNestedColumns {
			if column.name == '' {
				return sqlstate_42601('PLAN requires a path name after each NESTED PATH')
			}
			parents[column.name] = parent
			json_table_plan_parents(column.name, column.columns, mut parents)!
		}
	}
}

// check_json_table_plan checks each path name of the plan, which is joined to
// parent (or to no path name, if parent is empty).
fn check_json_table_plan(plan JsonTablePlan, parent string, parents map[string]string, mut used map[string]bool) ! {
	if plan.kind in [.is_union, .is_cross] {
		for operand in plan.plans {
			check_json_table_plan(operand, parent, parents, mut used)!
		}
		return
	}

	name := requote_identifier(plan.name)
	if plan.name !in parents {
		return sqlstate_42601('${name} is not a path name of JSON_TABLE')
	}
	if parents[plan.name] != parent {
		if parents[plan.name] == '' {
			return sqlstate_42601('${name} cannot be joined to ${requote_identifier(parent)} in PLAN')
		}
		return sqlstate_42601('${name} must be joined to ${requote_identifier(parents[plan.name])} in PLAN')
	}
	if plan.name in used {
		return sqlstate_42601('${name} is specified more than once in PLAN')
	}
	used[plan.name] = true
	if plan.kind != .is_name {
		check_json_table_plan(plan.plans[0], plan.name, parents, mut used)!
	}
}

// check_names checks that the path names and the column names are all
// different. The result is true if a COLUMNS has more than one NESTED COLUMNS
// (siblings), which needs Feature T827.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.h
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Conformance Rules, 9
fn (e JsonTable) check_names() !bool {
	mut names := map[string]bool{}
	if e.common.path_name != '' {
		names[e.common.path_name] = true
	}
	return check_json_table_names(e.columns, mut names)!
}

fn check_json_table_names(columns []JsonTableColumn, mut names map[string]bool) !bool {
	mut nested := 0
	mut siblings := false
	for column in columns {
		name := match column {
			JsonTableOrdinalityColumn, JsonTableRegularColumn, JsonTableFormattedColumn {
				column.name.sub_entity_name
			}
			JsonTableNestedColumns {
				nested++
				column.name
			}
		}
		if name != '' {
			if name in names {
				return sqlstate_42601('${requote_identifier(name)} is specified more than once in JSON_TABLE')
			}
			names[name] = true
		}
		if column is JsonTableNestedColumns {
			if check_json_table_names(column.columns, mut names)! {
				siblings = true
			}
		}
	}

	return siblings || nested > 1
}

// json_table_columns_clause is a <JSON table columns clause>.
fn (mut p Parser) json_table_columns_clause() ![]JsonTableColumn {
	p.expect(token_columns)!
	p.expect(token_operator_left_paren)!
	mut columns := []JsonTableColumn{}
	for {
		columns << p.json_table_column_definition()!
		if !p.accept(token_operator_comma) {
			break
		}
	}
	p.expect(token_operator_right_paren)!

	return columns
}

// json_table_path_specification is a <JSON table column path specification>
// or a <JSON table nested path specification>. The path cannot use a variable,
// because it does not have a PASSING clause.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.e.vi, 1.f.xiii and 1.g.v
fn (mut p Parser) json_table_path_specification() !JsonPath {
	return parse_json_path(p.character_string_literal()!.string_value(), [])!
}

// JsonTableBehavior is the behavior of a column, before vsql knows if the
// column is a regular column or a formatted column. empty is EMPTY ARRAY or
// EMPTY OBJECT. Otherwise, value is NULL, ERROR or DEFAULT.
struct JsonTableBehavior {
	value JsonBehavior
	empty ?JsonQueryBehavior
}

// json_table_behavior is a behavior of a column, if the next token starts one.
fn (mut p Parser) json_table_behavior() !(JsonTableBehavior, bool) {
	if p.accept(token_empty) {
		if p.accept(token_object) {
			return JsonTableBehavior{
				empty: JsonQueryBehavior.empty_object
			}, true
		}
		p.expect(token_array)!
		return JsonTableBehavior{
			empty: JsonQueryBehavior.empty_array
		}, true
	}
	if !p.at_json_behavior() {
		return JsonTableBehavior{}, false
	}

	return JsonTableBehavior{
		value: p.json_behavior()!
	}, true
}

// query_behavior is the behavior of a formatted column, which cannot be a
// DEFAULT.
fn (b JsonTableBehavior) query_behavior(name Identifier) !JsonQueryBehavior {
	if empty := b.empty {
		return empty
	}

	if b.value.kind == .is_default {
		return sqlstate_42601('DEFAULT cannot be used for the formatted column ${name}')
	}

	return if b.value.kind == .is_null {
		JsonQueryBehavior.is_null
	} else {
		JsonQueryBehavior.is_error
	}
}

// column_name_characters is the characters of the column name at the current
// token, as they are in the text. A delimited identifier does not have its
// quotes, and a doubled quote in it is one quote.
fn (p Parser) column_name_characters() string {
	token := p.tokens[p.pos]
	text := token.identifier(p.text)
	if text.starts_with('"') {
		return text[1..text.len - 1].replace('""', '"')
	}

	return text
}

// json_table_column_definition is a <JSON table column definition>. A regular
// column and a formatted column start in the same way. A column is a formatted
// column if it has a JSON type, a FORMAT JSON, a WRAPPER, QUOTES, or an EMPTY
// ARRAY or EMPTY OBJECT behavior. Otherwise, it is a regular column.
//
// Without a PATH, the path of a column is its name as a member accessor in lax
// mode, such as 'lax $."price"'. The standard leaves out the mode, but a path
// needs one, so vsql uses lax.
//
// A behavior is flagged with T825. An explicit FORMAT JSON of a JSON column is
// flagged with T851.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.e.v, 1.f.ii.1, 1.f.xii and 1.g.vii
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Conformance Rules, 6, 7 and 10
fn (mut p Parser) json_table_column_definition() !JsonTableColumn {
	if p.accept(token_nested) {
		p.accept(token_path)
		path := p.json_table_path_specification()!
		mut name := ''
		if p.accept(token_as) {
			name = p.column_name()!.sub_entity_name
		}
		return JsonTableNestedColumns{path, name, p.json_table_columns_clause()!}
	}

	characters := p.column_name_characters()
	name := p.column_name()!
	if p.accept(token_for) {
		p.expect(token_ordinality)!
		return JsonTableOrdinalityColumn{name}
	}

	typ := p.data_type()!
	format := p.json_input_clause()!
	has_path := p.accept(token_path)
	path := if has_path {
		p.json_table_path_specification()!
	} else {
		parse_json_path('lax \$.${jsonb_node_text(json_path_string(characters), 0)}',
			[])!
	}
	wrapper, has_wrapper := p.json_wrapper_behavior()!
	omit_quotes, has_quotes := p.json_quotes_behavior()!

	mut on_empty := ?JsonTableBehavior(none)
	mut on_error := ?JsonTableBehavior(none)
	behavior, has_behavior := p.json_table_behavior()!
	if has_behavior {
		p.flag('T825')
		p.expect(token_on)!
		if p.accept(token_empty) {
			on_empty = behavior
			error_behavior, has_error_behavior := p.json_table_behavior()!
			if has_error_behavior {
				on_error = error_behavior
				p.expect(token_on)!
				p.expect(token_error)!
			}
		} else {
			p.expect(token_error)!
			on_error = behavior
		}
	}

	mut is_empty := false
	if b := on_empty {
		is_empty = b.empty != none
	}
	if b := on_error {
		is_empty = is_empty || b.empty != none
	}
	if !format.explicit && typ.typ != .is_json && !has_wrapper && !has_quotes && !is_empty {
		return JsonTableRegularColumn{
			name:     name
			typ:      typ
			path:     path
			has_path: has_path
			on_empty: if b := on_empty { ?JsonBehavior(b.value) } else { none }
			on_error: if b := on_error { ?JsonBehavior(b.value) } else { none }
		}
	}

	if typ.typ != .is_json && !format.explicit {
		return sqlstate_42601('the formatted column ${name} needs FORMAT JSON')
	}
	p.flag_if(format.explicit && typ.typ == .is_json, 'T851')

	return JsonTableFormattedColumn{
		name:        name
		typ:         typ
		format:      format
		path:        path
		has_path:    has_path
		wrapper:     if has_wrapper { ?JsonWrapper(wrapper) } else { none }
		omit_quotes: if has_quotes { ?bool(omit_quotes) } else { none }
		on_empty:    if b := on_empty { ?JsonQueryBehavior(b.query_behavior(name)!) } else { none }
		on_error:    if b := on_error { ?JsonQueryBehavior(b.query_behavior(name)!) } else { none }
	}
}

// JsonTableColumnKind is the kind of a column of a JsonTableNode.
enum JsonTableColumnKind {
	ordinality
	regular
	formatted
}

// CompiledJsonTableColumn is a column of a JsonTableNode, after it is
// compiled. index is the position of the column in the result.
struct CompiledJsonTableColumn {
	kind  JsonTableColumnKind
	index int
	path  JsonPath
	typ   Type
	// on_empty and on_error are the behaviors of a regular column.
	on_empty CompiledJsonBehavior
	on_error CompiledJsonBehavior
	// The rest are the options of a formatted column.
	wrapper        JsonWrapper
	omit_quotes    bool
	query_on_empty JsonQueryBehavior
	query_on_error JsonQueryBehavior
	encoding       JsonEncoding
}

// JsonTableNode is a <JSON table columns clause> (the path and the columns of
// a JSON_TABLE_PRIMITIVE), after it is compiled. path is the path of a NESTED
// PATH (the root uses the path of the <JSON API common syntax>). children are
// the NESTED COLUMNS, which are joined with INNER if inner is true, or OUTER.
// indexes are the positions in the result of all of the columns of the
// children, and their children.
struct JsonTableNode {
	path     JsonPath
	columns  []CompiledJsonTableColumn
	inner    bool
	children JsonTableSiblings
	indexes  []int
}

// JsonTableSiblings are NESTED COLUMNS that are joined with CROSS if cross is
// true, or UNION. An operand can be siblings that are joined in another way.
// A node that does not have NESTED COLUMNS has no operands.
struct JsonTableSiblings {
	cross    bool
	operands []JsonTableJoin
}

// JsonTableJoin is an operand of JsonTableSiblings.
type JsonTableJoin = JsonTableNode | JsonTableSiblings

// JsonTableOperation makes the rows of a JSON_TABLE.
struct JsonTableOperation {
	table    JsonTable
	params   map[string]Value
	result   Columns
	common   CompiledJsonApiCommonSyntax
	root     JsonTableNode
	on_error JsonTableErrorBehavior
mut:
	conn &Connection
	// stats are counted when the step runs, see StepStats.
	stats StepStats
}

fn (o &JsonTableOperation) step_stats() &StepStats {
	return unsafe { &o.stats }
}

fn (o &JsonTableOperation) connection() &Connection {
	return o.conn
}

// json_table_plan plans a JSON_TABLE in FROM, which must have a correlation
// name. Its context item, PASSING clause and each DEFAULT can refer to the
// tables before it in FROM (conn.lateral_tables).
//
// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 20.a
fn json_table_plan(mut plan Plan, table JsonTable, correlation Correlation, params map[string]Value, mut conn Connection) !Table {
	tables := conn.lateral_tables.clone()
	conn.lateral_tables = map[string]&Table{}
	operation := new_json_table_operation(table, tables, params, mut conn)!

	return add_correlation_plan(mut plan, correlation.name, conn.new_operation_plan(operation), correlation, params, mut conn)!
}

// new_json_table_operation compiles the JSON_TABLE. EMPTY ON ERROR is implicit.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.b
fn new_json_table_operation(table JsonTable, tables map[string]&Table, params map[string]Value, mut conn Connection) !&JsonTableOperation {
	mut c := Compiler{
		conn:   conn
		params: params
		tables: tables
		clause: .json_table
	}
	common := table.common.compile(mut c, 'JSON_TABLE')!
	on_error := table.on_error or { JsonTableErrorBehavior.is_empty }
	mut result := []Column{}
	mut plans := JsonTablePlans{
		inner: 'INNER' in table.default_plan
		cross: 'CROSS' in table.default_plan
	}
	if plan := table.plan {
		json_table_plans(plan, mut plans.names)
	}
	root := compile_json_table_node(mut c, table.common.path, table.common.path_name,
		table.columns, on_error, plans, mut result)!
	check_no_aggregate(common.contains_agg || c.aggregates.len > 0, 'JSON_TABLE')!

	return conn.own_operation(&JsonTableOperation{table, params, result, common, root, on_error, conn, StepStats{}})
}

// JsonTablePlans is how the NESTED COLUMNS of a JSON_TABLE are joined. names
// are the plans of the path names, if the JSON_TABLE has a PLAN. Otherwise,
// they are joined with INNER if inner is true (or OUTER), and with each other
// with CROSS if cross is true (or UNION). This is the implicit plan, which
// PLAN DEFAULT can change.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.i.i.1, 1.i.i.2, 1.i.ii.1 and 1.i.ii.2
struct JsonTablePlans {
	inner bool
	cross bool
mut:
	names map[string]JsonTablePlan
}

// json_table_plans sets the plan of each path name in the plan, which is a
// path name, OUTER or INNER.
fn json_table_plans(plan JsonTablePlan, mut plans map[string]JsonTablePlan) {
	if plan.kind !in [.is_union, .is_cross] {
		plans[plan.name] = plan
	}
	for operand in plan.plans {
		json_table_plans(operand, mut plans)
	}
}

// compile_json_table_node compiles a <JSON table columns clause> and its
// path. path_name is its path name, and plans is how the NESTED COLUMNS are
// joined. It adds each column to result, in the order of the text.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.i, 1.k and 1.l
fn compile_json_table_node(mut c Compiler, path JsonPath, path_name string, columns []JsonTableColumn, on_error JsonTableErrorBehavior, plans JsonTablePlans, mut result []Column) !JsonTableNode {
	mut compiled := []CompiledJsonTableColumn{}
	mut children := map[string]JsonTableNode{}
	mut operands := []JsonTableJoin{}
	mut indexes := []int{}
	for column in columns {
		index := result.len
		mut name := Identifier{}
		mut col := CompiledJsonTableColumn{}
		match column {
			JsonTableNestedColumns {
				child := compile_json_table_node(mut c, column.path, column.name,
					column.columns, on_error, plans, mut result)!
				children[column.name] = child
				operands << child
				for i in index .. result.len {
					indexes << i
				}
				continue
			}
			JsonTableOrdinalityColumn {
				name = column.name
				col = CompiledJsonTableColumn{
					kind:  .ordinality
					index: index
					typ:   json_table_ordinality_type
				}
			}
			JsonTableRegularColumn {
				name = column.name
				col = compile_json_table_regular_column(mut c, column, on_error, index)!
			}
			JsonTableFormattedColumn {
				name = column.name
				col = compile_json_table_formatted_column(column, on_error, index)!
			}
		}
		result << Column{
			name: Identifier{
				sub_entity_name: name.sub_entity_name
			}
			typ:  col.typ
		}
		compiled << col
	}

	plan := plans.names[path_name] or {
		return JsonTableNode{path, compiled, plans.inner, JsonTableSiblings{
			cross:    plans.cross
			operands: operands
		}, indexes}
	}
	if plan.kind == .is_name {
		return JsonTableNode{path, compiled, false, JsonTableSiblings{}, indexes}
	}

	return JsonTableNode{path, compiled, plan.kind == .is_inner, json_table_siblings(&plan.plans[0],
		children), indexes}
}

// json_table_siblings are the siblings of a <JSON table plan primary>. children
// are the compiled NESTED COLUMNS that it joins.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.k.iii.4 and 1.k.iii.5
fn json_table_siblings(plan &JsonTablePlan, children map[string]JsonTableNode) JsonTableSiblings {
	if plan.kind !in [.is_union, .is_cross] {
		return JsonTableSiblings{
			operands: [JsonTableJoin(children[plan.name])]
		}
	}

	mut operands := []JsonTableJoin{cap: plan.plans.len}
	for i in 0 .. plan.plans.len {
		operand := &plan.plans[i]
		if operand.kind in [.is_union, .is_cross] {
			operands << json_table_siblings(operand, children)
		} else {
			operands << children[operand.name]
		}
	}
	return JsonTableSiblings{
		cross:    plan.kind == .is_cross
		operands: operands
	}
}

// json_table_ordinality_type is the type of a FOR ORDINALITY column. It is
// implementation-defined.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 2.b.i
const json_table_ordinality_type = Type{
	typ: .is_integer
}

// compile_json_table_regular_column compiles a regular column. Its type must
// be a character string, a number, a BOOLEAN or a datetime. A behavior that
// is not specified is NULL, except ON ERROR, which is ERROR if the JSON_TABLE
// has ERROR ON ERROR.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.e.ii, 1.e.iii, 1.e.iv and 2.b.ii
fn compile_json_table_regular_column(mut c Compiler, column JsonTableRegularColumn, on_error JsonTableErrorBehavior, index int) !CompiledJsonTableColumn {
	if cast_kind(column.typ.typ) !in [.number, .character, .date, .time, .timestamp, .boolean] {
		return sqlstate_42804('in JSON_TABLE column ${column.name}', 'character string, number, BOOLEAN or datetime',
			column.typ.str())
	}
	default_on_error := JsonBehavior{
		kind: if on_error == .is_error {
			JsonBehaviorKind.is_error
		} else {
			JsonBehaviorKind.is_null
		}
	}

	return CompiledJsonTableColumn{
		kind:     .regular
		index:    index
		path:     column.path
		typ:      column.typ
		on_empty: compile_json_behavior(mut c, column.on_empty, column.typ)!
		on_error: compile_json_behavior(mut c, column.on_error or { default_on_error },
			column.typ)!
	}
}

// compile_json_table_formatted_column compiles a formatted column. Its type
// must be a JSON or a character string, and a JSON cannot have OMIT QUOTES.
// The wrapper is WITHOUT ARRAY and the quotes are KEEP, if they are not
// specified. A behavior that is not specified is NULL, except ON ERROR, which
// is ERROR if the JSON_TABLE has ERROR ON ERROR.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.f.iv, 1.f.v, 1.f.viii, 1.f.ix, 1.f.x, 1.f.xi and 2.b.ii
fn compile_json_table_formatted_column(column JsonTableFormattedColumn, on_error JsonTableErrorBehavior, index int) !CompiledJsonTableColumn {
	if column.typ.typ != .is_json && !column.typ.typ.is_string() {
		return sqlstate_42804('in JSON_TABLE column ${column.name}', 'JSON or character string',
			column.typ.str())
	}
	omit_quotes := column.omit_quotes or { false }
	if omit_quotes && column.typ.typ == .is_json {
		return sqlstate_42601('OMIT QUOTES cannot be used for the JSON column ${column.name}')
	}
	default_on_error := if on_error == .is_error {
		JsonQueryBehavior.is_error
	} else {
		JsonQueryBehavior.is_null
	}

	return CompiledJsonTableColumn{
		kind:           .formatted
		index:          index
		path:           column.path
		typ:            column.typ
		wrapper:        column.wrapper or { JsonWrapper.without }
		omit_quotes:    omit_quotes
		query_on_empty: column.on_empty or { JsonQueryBehavior.is_null }
		encoding:       column.format.encoding
		query_on_error: column.on_error or { default_on_error }
	}
}

fn (o &JsonTableOperation) str() string {
	return 'JSON TABLE (${o.result}) = ${o.table.pstr(o.params)}'
}

fn (o &JsonTableOperation) columns() Columns {
	return o.result
}

// execute makes the rows of the JSON_TABLE for the row of the tables before
// it in FROM. The result is empty if the context item is NULL. An error of the
// path of a JSON_TABLE_PRIMITIVE (and of the context item and the PASSING
// clause) is raised with ERROR ON ERROR. Otherwise, the result of that
// JSON_TABLE_PRIMITIVE is empty.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, General Rules, 1.a, 1.d and 1.e.i
fn (mut o JsonTableOperation) execute(_ []Row) ![]Row {
	data := o.conn.lateral_row()
	input := o.common.eval(mut o.conn, data, o.params)!
	if input.context.is_null {
		return []Row{}
	}
	items := eval_json_path(mut o.conn, o.table.common.path, input) or {
		if o.on_error == .is_error {
			return err
		}
		return []Row{}
	}

	keys := row_keys(o.result.map(it.name.id()))
	mut rows := []Row{}
	for values in o.node_rows(o.root, items, data)! {
		rows << Row{
			data: RowData{
				keys:   keys
				values: values
			}
		}
	}

	return rows
}

// node_rows are the rows of the node for its items. A value that the node does
// not set is NULL. Each row has the values of the columns of the node for an
// item, joined with the rows of its children for that item.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.k.iii.2, 1.k.iii.3 and 1.k.iii.6
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, General Rules, 1.e.ii
fn (mut o JsonTableOperation) node_rows(node JsonTableNode, items [][]u8, data Row) ![][]Value {
	mut rows := [][]Value{}
	for j, item in items {
		mut row := o.result.map(Value{
			typ:     it.typ
			is_null: true
		})
		for column in node.columns {
			row[column.index] = o.column_value(column, j, item, data)!
		}
		if node.children.operands.len == 0 {
			rows << row
			continue
		}

		// - SR 1.k.iii.2. With OUTER, a row without rows of the children has
		// NULLs for their columns.
		// - SR 1.k.iii.3. With INNER, it is not a row.
		children := o.siblings_rows(node.children, item, data)!
		if children.len == 0 && !node.inner {
			rows << row
		}
		for child in children {
			mut joined := row.clone()
			for i in node.indexes {
				joined[i] = child[i]
			}
			rows << joined
		}
	}

	return rows
}

// siblings_rows are the rows of the siblings for the item of a row of their
// parent. The item is the context item of each child. An error of the path of
// a child is the same as an error of the path of the JSON_TABLE.
//
// With UNION, the rows are the rows of each operand, one operand after the
// other. With CROSS, they are each combination of a row of each operand. A row
// of an operand has a NULL for each column of the other operands. So a
// combination has the values that are not NULL.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.i.viii.3, 1.k.iii.4, 1.k.iii.5 and 1.k.iii.6.B.II
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, General Rules, 1.e.ii.4
fn (mut o JsonTableOperation) siblings_rows(siblings JsonTableSiblings, item []u8, data Row) ![][]Value {
	mut rows := [][]Value{}
	for i, operand in siblings.operands {
		operand_rows := match operand {
			JsonTableNode {
				env := JsonPathEnv{
					root: item
					conn: o.conn
				}
				items := operand.path.eval(env) or {
					if o.on_error == .is_error {
						return err
					}
					[][]u8{}
				}
				o.node_rows(operand, items, data)!
			}
			JsonTableSiblings {
				o.siblings_rows(operand, item, data)!
			}
		}
		if !siblings.cross {
			rows << operand_rows
			continue
		}
		if i == 0 {
			rows = operand_rows.clone()
			continue
		}

		mut product := [][]Value{}
		for left in rows {
			for right in operand_rows {
				mut joined := left.clone()
				for j, value in right {
					if !value.is_null {
						joined[j] = value
					}
				}
				product << joined
			}
		}
		rows = product.clone()
	}

	return rows
}

// column_value is the value of the column for the item of a row. j is the
// position of the item, which starts at 0. The value of a regular column is
// found like JSON_VALUE, and the value of a formatted column like JSON_QUERY.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, General Rules, 1.e.ii.1, 1.e.ii.2 and 1.e.ii.3
fn (mut o JsonTableOperation) column_value(column CompiledJsonTableColumn, j int, item []u8, data Row) !Value {
	if column.kind == .ordinality {
		return new_integer_value(j + 1)
	}

	env := JsonPathEnv{
		root: item
		conn: o.conn
	}
	if column.kind == .regular {
		return o.regular_column_value(column, env, data) or {
			if column.on_error.kind == .is_error {
				return err
			}
			return column.on_error.result(mut o.conn, data, o.params, column.typ)!
		}
	}

	return o.formatted_column_value(column, env) or {
		if column.query_on_error == .is_error {
			return err
		}
		return column.query_on_error.result_of(mut o.conn, column.typ, column.encoding)!
	}
}

// regular_column_value is the value of a regular column before its ON ERROR
// behavior.
fn (mut o JsonTableOperation) regular_column_value(column CompiledJsonTableColumn, env JsonPathEnv, data Row) !Value {
	seq := column.path.eval(env)!
	if seq.len == 0 {
		if column.on_empty.kind == .is_error {
			return sqlstate_22035()
		}
		return column.on_empty.result(mut o.conn, data, o.params, column.typ)!
	}

	return cast_json_sequence(mut o.conn, seq, column.typ)!
}

// formatted_column_value is the value of a formatted column before its ON ERROR
// behavior.
fn (mut o JsonTableOperation) formatted_column_value(column CompiledJsonTableColumn, env JsonPathEnv) !Value {
	seq := column.path.eval(env)!
	if column.typ.typ == .is_json {
		return json_sequence_item(seq, column.wrapper, column.query_on_empty)!
	}

	return serialize_json_sequence(mut o.conn, seq, column.wrapper, column.omit_quotes,
		column.query_on_empty, column.typ, column.encoding)!
}

// contains_json_table is true if the table reference has a JSON_TABLE.
fn contains_json_table(table_reference TableReference) bool {
	return match table_reference {
		TablePrimary {
			table_reference.body is JsonTable
		}
		QualifiedJoin {
			contains_json_table(table_reference.left_table)
				|| contains_json_table(table_reference.right_table)
		}
	}
}
