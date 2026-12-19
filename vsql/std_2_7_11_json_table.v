module vsql

import strings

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
			join_strings(e.plans.map(it.primary_pstr()), ' UNION ')
		}
		.is_cross {
			join_strings(e.plans.map(it.primary_pstr()), ' CROSS ')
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

// pstr is a builder with a local for each part, because -autofree does not free
// a call result in an interpolation, or the old value of "+=".
fn (e JsonTable) pstr(params map[string]Value) string {
	mut sb := strings.new_builder(64)
	common := e.common.pstr(params)
	columns := json_table_columns_pstr(e.columns, params)
	sb.write_string('JSON_TABLE(')
	sb.write_string(common)
	sb.write_string(' ')
	sb.write_string(columns)
	if plan := e.plan {
		plan_text := plan.pstr()
		sb.write_string(' PLAN (')
		sb.write_string(plan_text)
		sb.write_string(')')
	}
	if e.default_plan.len > 0 {
		default_plan := e.default_plan.join(', ')
		sb.write_string(' PLAN DEFAULT (')
		sb.write_string(default_plan)
		sb.write_string(')')
	}
	if on_error := e.on_error {
		sb.write_string(if on_error == .is_error { ' ERROR ON ERROR' } else { ' EMPTY ON ERROR' })
	}
	sb.write_string(')')
	return builder_string(mut sb)
}

// json_table_columns_pstr is a builder, because -autofree does not free the
// result of map() that is an argument, or a call result in an interpolation.
fn json_table_columns_pstr(columns []JsonTableColumn, params map[string]Value) string {
	mut sb := strings.new_builder(64)
	sb.write_string('COLUMNS (')
	for i, column in columns {
		if i > 0 {
			sb.write_string(', ')
		}
		text := column.pstr(params)
		sb.write_string(text)
	}
	sb.write_string(')')
	return builder_string(mut sb)
}

// pstr is a builder with a local for each part, because -autofree does not free
// a call result in an interpolation, or the old value of "+=".
fn (e JsonTableColumn) pstr(params map[string]Value) string {
	mut sb := strings.new_builder(64)
	match e {
		JsonTableOrdinalityColumn {
			name := e.name.str()
			sb.write_string(name)
			sb.write_string(' FOR ORDINALITY')
		}
		JsonTableRegularColumn {
			name := e.name.str()
			typ := e.typ.str()
			sb.write_string(name)
			sb.write_string(' ')
			sb.write_string(typ)
			if e.has_path {
				path := e.path.pstr()
				sb.write_string(' PATH ')
				sb.write_string(path)
			}
			if on_empty := e.on_empty {
				behavior := on_empty.pstr(params)
				sb.write_string(' ')
				sb.write_string(behavior)
				sb.write_string(' ON EMPTY')
			}
			if on_error := e.on_error {
				behavior := on_error.pstr(params)
				sb.write_string(' ')
				sb.write_string(behavior)
				sb.write_string(' ON ERROR')
			}
		}
		JsonTableFormattedColumn {
			name := e.name.str()
			typ := e.typ.str()
			format := e.format.str()
			sb.write_string(name)
			sb.write_string(' ')
			sb.write_string(typ)
			sb.write_string(format)
			if e.has_path {
				path := e.path.pstr()
				sb.write_string(' PATH ')
				sb.write_string(path)
			}
			if wrapper := e.wrapper {
				wrapper_text := wrapper.str()
				sb.write_string(' ')
				sb.write_string(wrapper_text)
				sb.write_string(' WRAPPER')
			}
			if omit_quotes := e.omit_quotes {
				sb.write_string(if omit_quotes { ' OMIT QUOTES' } else { ' KEEP QUOTES' })
			}
			if on_empty := e.on_empty {
				behavior := on_empty.str()
				sb.write_string(' ')
				sb.write_string(behavior)
				sb.write_string(' ON EMPTY')
			}
			if on_error := e.on_error {
				behavior := on_error.str()
				sb.write_string(' ')
				sb.write_string(behavior)
				sb.write_string(' ON ERROR')
			}
		}
		JsonTableNestedColumns {
			path := e.path.pstr()
			sb.write_string('NESTED PATH ')
			sb.write_string(path)
			if e.name != '' {
				name := requote_identifier(e.name)
				sb.write_string(' AS ')
				sb.write_string(name)
			}
			columns := json_table_columns_pstr(e.columns, params)
			sb.write_string(' ')
			sb.write_string(columns)
		}
	}
	return builder_string(mut sb)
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
	// A push, because -autofree does not free an array literal with an element
	// that can return an error (https://github.com/vlang/v/issues/34160).
	first := p.json_table_default_plan_choice([token_inner, token_outer, token_union, token_cross])!
	mut choices := []string{cap: 2}
	choices << first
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
		primary := p.json_table_plan_primary()!
		// A function that returns its parameter returns a copy, and the
		// caller does not free the parameter. Thus, primary is returned here.
		token := p.peek()
		if token !in [token_union, token_cross] {
			return primary
		}
		return p.json_table_plan_sibling(primary)!
	}

	name := p.column_name_part()!
	// A local, because -autofree makes the list before the call, and does not
	// free it when the call fails.
	if p.accept(token_outer) {
		child := p.json_table_plan_primary()!
		return JsonTablePlan{.is_outer, name, [child]}
	}
	if p.accept(token_inner) {
		child := p.json_table_plan_primary()!
		return JsonTablePlan{.is_inner, name, [child]}
	}

	first := JsonTablePlan{
		kind: .is_name
		name: name
	}
	if p.peek() !in [token_union, token_cross] {
		return first
	}
	return p.json_table_plan_sibling(first)!
}

// json_table_plan_sibling is a <JSON table plan union> or a <JSON table plan
// cross> that starts with first. UNION and CROSS cannot be mixed without
// parentheses.
//
// The caller checks that UNION or CROSS is next, because a function that
// returns its parameter returns a copy, and the caller does not free the
// parameter.
fn (mut p Parser) json_table_plan_sibling(first JsonTablePlan) !JsonTablePlan {
	token := p.peek()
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
		name: p.column_name_part()!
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
		// Locals, because -autofree does not free a call result in an
		// interpolation.
		if parents[plan.name] == '' {
			quoted_parent := requote_identifier(parent)
			return sqlstate_42601('${name} cannot be joined to ${quoted_parent} in PLAN')
		}
		quoted_parent := requote_identifier(parents[plan.name])
		return sqlstate_42601('${name} must be joined to ${quoted_parent} in PLAN')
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
	return parse_json_path(p.character_string_text()!, [])!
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
			// A local, because -autofree does not free a call result whose
			// field is read.
			column_name := p.column_name()!
			name = column_name.sub_entity_name.clone()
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

	is_empty := (on_empty or { JsonTableBehavior{} }).empty != none
		|| (on_error or { JsonTableBehavior{} }).empty != none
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

	// Locals, because -autofree does not free the fields of a struct literal
	// that an error in a later field stops.
	query_on_empty := if b := on_empty { ?JsonQueryBehavior(b.query_behavior(name)!) } else { none }
	query_on_error := if b := on_error { ?JsonQueryBehavior(b.query_behavior(name)!) } else { none }
	return JsonTableFormattedColumn{
		name:        name
		typ:         typ
		format:      format
		path:        path
		has_path:    has_path
		wrapper:     if has_wrapper { ?JsonWrapper(wrapper) } else { none }
		omit_quotes: if has_quotes { ?bool(omit_quotes) } else { none }
		on_empty:    query_on_empty
		on_error:    query_on_error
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
// PATH (the root uses the path of the <JSON API common syntax>). nested are
// the NESTED COLUMNS, in the order of the text. children is how they are
// joined with each other, and they are joined with the node with INNER if
// inner is true, or OUTER. indexes are the positions in the result of all of
// the columns of the nested nodes, and their nested nodes.
struct JsonTableNode {
	path     JsonPath
	columns  []CompiledJsonTableColumn
	inner    bool
	nested   []JsonTableNode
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
type JsonTableJoin = JsonTableNested | JsonTableSiblings

// JsonTableNested is an operand of JsonTableSiblings that is one of the NESTED
// COLUMNS. index is its position in JsonTableNode.nested. The node owns each of
// its nested nodes, and the operands only refer to them, so that the nodes are
// not copied.
struct JsonTableNested {
	index int
}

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

// json_table_plan plans a JSON_TABLE in FROM, which must have a correlation
// name. Its context item, PASSING clause and each DEFAULT can refer to the
// tables before it in FROM (conn.lateral_tables).
//
// ISO/IEC 9075-2:2023, 7.6, <table reference>, Syntax Rules, 20.a
fn json_table_plan(mut plan Plan, table JsonTable, correlation Correlation, params map[string]Value, mut conn Connection) !Table {
	tables := conn.lateral_tables.clone()
	// clear, and not a new map, because -autofree does not free the map
	// that an assignment to a field replaces.
	conn.lateral_tables.clear()
	operation := new_json_table_operation(table, tables, params, mut conn)!

	return add_correlation_plan(mut plan, correlation.name, &Plan{
		operations: [PlanOperation(operation)]
	}, correlation, params, mut conn)!
}

// new_json_table_operation compiles the JSON_TABLE. EMPTY ON ERROR is implicit.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.b
fn new_json_table_operation(table JsonTable, tables map[string]&Table, params map[string]Value, mut conn Connection) !&JsonTableOperation {
	mut c := Compiler{
		conn:                   conn
		params:                 params
		tables:                 tables
		next_value_not_allowed: 'JSON_TABLE'
	}
	common := table.common.compile(mut c, 'JSON_TABLE')!
	on_error := table.on_error or { JsonTableErrorBehavior.is_empty }
	// Room for every column, because -autofree does not free the buffer that
	// a list outgrows.
	mut result := []Column{cap: json_table_column_count(table.columns)}
	mut plans := JsonTablePlans{
		inner: 'INNER' in table.default_plan
		cross: 'CROSS' in table.default_plan
	}
	if plan := table.plan {
		json_table_plans(plan, mut plans.names)
	}
	root := compile_json_table_node(mut c, table.common.path, table.common.path_name,
		table.columns, on_error, plans, mut result)!
	if common.contains_agg || c.aggregates.len > 0 {
		return sqlstate_42601('an aggregate function cannot be used in JSON_TABLE')
	}

	return &JsonTableOperation{table, params, result, common, root, on_error, conn, StepStats{}}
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

// json_table_column_count is the number of columns of a JSON_TABLE, also in
// each NESTED COLUMNS.
fn json_table_column_count(columns []JsonTableColumn) int {
	mut count := 0
	for column in columns {
		if column is JsonTableNestedColumns {
			count += json_table_column_count(column.columns)
		} else {
			count++
		}
	}
	return count
}

// compile_json_table_node compiles a <JSON table columns clause> and its
// path. path_name is its path name, and plans is how the NESTED COLUMNS are
// joined. It adds each column to result, in the order of the text.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.i, 1.k and 1.l
fn compile_json_table_node(mut c Compiler, path JsonPath, path_name string, columns []JsonTableColumn, on_error JsonTableErrorBehavior, plans JsonTablePlans, mut result []Column) !JsonTableNode {
	// The lists have room for every column, because -autofree does not free
	// the buffer that a list outgrows.
	mut compiled := []CompiledJsonTableColumn{cap: columns.len}
	mut nested := []JsonTableNode{cap: columns.len}
	mut nested_indexes := map[string]int{}
	mut operands := []JsonTableJoin{cap: columns.len}
	mut indexes := []int{}
	for column in columns {
		index := result.len
		mut name := Identifier{}
		mut col := CompiledJsonTableColumn{}
		match column {
			JsonTableNestedColumns {
				nested_indexes[column.name] = nested.len
				operands << JsonTableNested{nested.len}
				nested << compile_json_table_node(mut c, column.path, column.name, column.columns,
					on_error, plans, mut result)!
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
		return JsonTableNode{path, compiled, plans.inner, nested, JsonTableSiblings{
			cross:    plans.cross
			operands: operands
		}, indexes}
	}
	if plan.kind == .is_name {
		return JsonTableNode{path, compiled, false, nested, JsonTableSiblings{}, indexes}
	}

	return JsonTableNode{path, compiled, plan.kind == .is_inner, nested, json_table_siblings(&plan.plans[0],
		nested_indexes), indexes}
}

// json_table_siblings are the siblings of a <JSON table plan primary>.
// nested_indexes are the positions of the NESTED COLUMNS that it joins, by
// their path names.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.k.iii.4 and 1.k.iii.5
fn json_table_siblings(plan &JsonTablePlan, nested_indexes map[string]int) JsonTableSiblings {
	if plan.kind !in [.is_union, .is_cross] {
		return JsonTableSiblings{
			operands: [JsonTableJoin(JsonTableNested{nested_indexes[plan.name]})]
		}
	}

	mut operands := []JsonTableJoin{cap: plan.plans.len}
	for i in 0 .. plan.plans.len {
		operand := &plan.plans[i]
		if operand.kind in [.is_union, .is_cross] {
			operands << json_table_siblings(operand, nested_indexes)
		} else {
			operands << JsonTableNested{nested_indexes[operand.name]}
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

	// A loop, and not map(), because -autofree does not free the local
	// (https://github.com/vlang/v/issues/34325).
	mut names := []string{cap: o.result.len}
	for i in 0 .. o.result.len {
		names << o.result[i].name.id()
	}
	keys := row_keys(names)
	mut rows := []Row{}
	// A local, because -autofree does not free a call result that a for-in
	// loop reads.
	node_rows := o.node_rows(&o.root, items, data)!
	for i in 0 .. node_rows.len {
		rows << Row{
			data: RowData{
				keys:   keys
				values: node_rows[i]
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
fn (mut o JsonTableOperation) node_rows(node &JsonTableNode, items [][]u8, data Row) ![][]Value {
	mut rows := [][]Value{}
	for j, item in items {
		// A loop, not a map(), and copies of the row, because -autofree does
		// not free the result of a map(), or a local that only one branch
		// moves.
		mut row := []Value{cap: o.result.len}
		for i in 0 .. o.result.len {
			row << Value{
				typ:     o.result[i].typ
				is_null: true
			}
		}
		for column in node.columns {
			row[column.index] = o.column_value(column, j, item, data)!
		}
		if node.children.operands.len == 0 {
			rows << row.clone()
			continue
		}

		// - SR 1.k.iii.2. With OUTER, a row without rows of the children has
		// NULLs for their columns.
		// - SR 1.k.iii.3. With INNER, it is not a row.
		children := o.siblings_rows(node, node.children, item, data)!
		if children.len == 0 && !node.inner {
			rows << row.clone()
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
// parent, which has the nested nodes that they refer to. The item is the context item of each child. An error of the path of
// a child is the same as an error of the path of the JSON_TABLE.
//
// With UNION, the rows are the rows of each operand, one operand after the
// other. With CROSS, they are each combination of a row of each operand. A row
// of an operand has a NULL for each column of the other operands. So a
// combination has the values that are not NULL.
//
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, Syntax Rules, 1.i.viii.3, 1.k.iii.4, 1.k.iii.5 and 1.k.iii.6.B.II
// ISO/IEC 9075-2:2023, 7.11, <JSON table>, General Rules, 1.e.ii.4
fn (mut o JsonTableOperation) siblings_rows(parent &JsonTableNode, siblings JsonTableSiblings, item []u8, data Row) ![][]Value {
	mut rows := [][]Value{}
	for i, operand in siblings.operands {
		operand_rows := match operand {
			JsonTableNested {
				child := unsafe { &parent.nested[operand.index] }
				path_data := JsonPathData{
					root: item
					conn: o.conn
				}
				items := child.path.eval(JsonPathEnv{
					data: &path_data
				}) or {
					if o.on_error == .is_error {
						return err
					}
					// V never frees an error
					// (https://github.com/vlang/v/issues/33843).
					unsafe { free_error(err) }
					[][]u8{}
				}
				o.node_rows(child, items, data)!
			}
			JsonTableSiblings {
				o.siblings_rows(parent, operand, item, data)!
			}
		}
		if !siblings.cross {
			rows << operand_rows
			// The rows moved, but -autofree does not free the list.
			$if autofree {
				$if !vsql_arena ? {
					unsafe { free_array_buffer(&operand_rows) }
				}
			}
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

	path_data := JsonPathData{
		root: item
		conn: o.conn
	}
	env := JsonPathEnv{
		data: &path_data
	}
	if column.kind == .regular {
		seq := column.path.eval(env) or {
			return column.on_error.result(mut o.conn, data, o.params, column.typ, err)!
		}
		if seq.len == 0 {
			return column.on_empty.result(mut o.conn, data, o.params, column.typ, sqlstate_22035()) or {
				return column.on_error.result(mut o.conn, data, o.params, column.typ, err)!
			}
		}
		return cast_json_sequence(mut o.conn, seq, column.typ) or {
			return column.on_error.result(mut o.conn, data, o.params, column.typ, err)!
		}
	}

	if column.typ.typ == .is_json {
		seq := column.path.eval(env) or { return column.query_on_error.result(err)! }
		return json_sequence_item(seq, column.wrapper, column.query_on_empty) or {
			return column.query_on_error.result(err)!
		}
	}
	seq := column.path.eval(env) or {
		return column.query_on_error.text_result(mut o.conn, column.typ, column.encoding, err)!
	}
	return serialize_json_sequence(mut o.conn, seq, column.wrapper, column.omit_quotes,
		column.query_on_empty, column.typ, column.encoding) or {
		return column.query_on_error.text_result(mut o.conn, column.typ, column.encoding, err)!
	}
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
