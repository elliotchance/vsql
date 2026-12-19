module vsql

import strings

// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>
//
// This file contains JSON_OBJECT and JSON_ARRAY, which make a JSON object or a
// JSON array from SQL values, such as JSON_OBJECT('a' VALUE 1). Without a
// RETURNING, the result is a JSON if one of the values is a JSON. Otherwise, it
// is the JSON text in a character string (see json_constructor_type).

// JsonNameAndValue is a <JSON name and value> of JSON_OBJECT or
// JSON_OBJECTAGG, such as "'a' VALUE 1" or "'a' : 1". colon is true for the
// second form. name is a reference, so that this struct is small.
struct JsonNameAndValue {
	name  &CharacterValueExpression
	value JsonInputExpression
	colon bool
}

fn (e JsonNameAndValue) pstr(params map[string]Value) string {
	separator := if e.colon { ' : ' } else { ' VALUE ' }

	return '${e.name.pstr(params)}${separator}${e.value.pstr(params)}'
}

// compile compiles the name, which must be a character string, and the value.
// place is where they are, for the error. A dynamic parameter in a name is a
// character string.
fn (e JsonNameAndValue) compile(mut c Compiler, place string) !(BoundExpr, CompiledJsonInput) {
	mut name := e.name.compile(mut c)!
	c.set_type(mut name, json_value_type)
	if !name.null_parameter && !name.typ.typ.is_string() {
		return sqlstate_42804(place, 'character string', name.typ.str())
	}

	return name, e.value.compile(mut c, place)!
}

// JsonObjectConstructor is a <JSON object constructor>.
struct JsonObjectConstructor {
	members     []JsonNameAndValue
	null_clause JsonNullClause
	uniqueness  JsonUniqueness
	returning   ?JsonOutputClause
}

fn (e JsonObjectConstructor) pstr(params map[string]Value) string {
	returning := if r := e.returning { r.str() } else { '' }

	return 'JSON_OBJECT(${e.members.map(it.pstr(params)).join(', ')}${e.null_clause}${e.uniqueness}${returning})'
}

// compile checks that each name is a character string.
//
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, Syntax Rules, 1, 6.a and 6.d
fn (e JsonObjectConstructor) compile(mut c Compiler) !BoundExpr {
	// The args are the name and the value of each member.
	mut args := []BoundExpr{cap: e.members.len * 2}
	mut formats := []bool{cap: e.members.len}
	mut encodings := []JsonEncoding{cap: e.members.len}
	mut contains_agg := false
	mut has_json := false
	for member in e.members {
		name, value := member.compile(mut c, 'in JSON_OBJECT')!
		contains_agg = contains_agg || name.contains_agg || value.value.contains_agg
		has_json = has_json || value.value.typ.typ == .is_json
		formats << value.format
		encodings << value.encoding
		args << name
		args << value.value
	}
	to := c.json_constructor_type(e.returning, has_json)!
	encoding := json_output_encoding(e.returning)
	null_on_null := e.null_clause != .absent_on_null
	unique := e.uniqueness == .with_unique

	// Locals, because -autofree does not free a string that is an argument
	// (bound_expr copies it).
	prefix := 'JSON_OBJECT ${null_on_null} ${unique}'
	bound_op := json_constructor_op(prefix, formats, encodings, to, encoding)
	// A local and assignments, and not a struct update of the call. -autofree
	// frees the result of the call after a struct update copies its fields.
	mut bound := bound_expr(bound_op,
		to, args, JsonConstructorData{formats, encodings, null_on_null, unique, encoding},
		eval_json_object)
	unsafe {
		bound.contains_agg = contains_agg
	}
	return bound
}

// json_constructor_op is the BoundExpr.op of JSON_OBJECT and JSON_ARRAY:
// "<prefix> <formats> <encodings> RETURNING <to> <encoding>". It does not
// interpolate the arrays, because -autofree does not free the strings that an
// array str() makes in an interpolation.
fn json_constructor_op(prefix string, formats []bool, encodings []JsonEncoding, to Type, encoding JsonEncoding) string {
	mut sb := strings.new_builder(64)
	sb.write_string(prefix)
	sb.write_string(' [')
	for i, format in formats {
		if i > 0 {
			sb.write_string(', ')
		}
		sb.write_string(if format { 'true' } else { 'false' })
	}
	sb.write_string('] [')
	for i, e in encodings {
		if i > 0 {
			sb.write_string(', ')
		}
		sb.write_string(e.str())
	}
	sb.write_string('] RETURNING ')
	to_str := to.str()
	sb.write_string(to_str)
	sb.write_string(' ')
	sb.write_string(encoding.str())

	return builder_string(mut sb)
}

// JsonConstructorData is the BoundData of JSON_OBJECT and JSON_ARRAY. formats
// is true for each value that has a FORMAT JSON.
struct JsonConstructorData {
	formats      []bool
	encodings    []JsonEncoding
	null_on_null bool
	unique       bool
	encoding     JsonEncoding
}

// eval_json_object is JSON_OBJECT. The operands are the name and the value of
// each member.
fn eval_json_object(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as JsonConstructorData)

	// - GR 2.d. A member with the SQL/JSON null is removed with ABSENT ON
	// NULL, also when the value is a JSON that is the SQL/JSON null. With WITH
	// UNIQUE KEYS, two members with the same key are an error, also when one
	// of them is removed. The members are in the order of the arguments, and
	// the order is implementation-dependent.
	mut members := []JsonbMember{cap: d.formats.len}
	mut keys := map[string]bool{}
	for i, format in d.formats {
		key := e.args[i * 2].eval(mut conn, data, params)!
		if key.is_null {
			return sqlstate_22004('key of a JSON object member')
		}
		// A local, because -autofree does not free a call result that is an
		// argument.
		key_text := key.string_value()
		check_unique_json_key(mut keys, d.unique, key_text)!
		v := e.args[i * 2 + 1].eval(mut conn, data, params)!
		item := json_constructor_item(mut conn, v, format, d.encodings[i], d.unique)!
		if d.null_on_null || item[0] != jsonb_null {
			members << JsonbMember{key_text, item}
		}
	}

	// - GR 2.e and 5
	// A local, because -autofree does not free a call result that is an argument.
	node := jsonb_object_node(members)
	return json_constructor_result(mut conn, node, e.typ, d.encoding)!
}

// json_object_constructor is a <JSON object constructor>, which is flagged
// with T811. A <JSON key uniqueness constraint> is flagged with T830.
//
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, Conformance Rules, 1, 2 and 5
fn (mut p Parser) json_object_constructor() !JsonObjectConstructor {
	p.expect(token_json_object)!
	p.expect(token_operator_left_paren)!
	p.flag('T811')
	mut members := []JsonNameAndValue{}
	mut null_clause := JsonNullClause.unspecified
	mut uniqueness := JsonUniqueness.unspecified
	if p.peek() !in [token_operator_right_paren, token_returning] {
		for {
			members << p.json_name_and_value()!
			if !p.accept(token_operator_comma) {
				break
			}
		}
		null_clause = p.json_constructor_null_clause()!
		uniqueness = p.json_key_uniqueness_constraint('T830')!
	}
	mut returning := ?JsonOutputClause(none)
	if p.peek() == token_returning {
		returning = p.json_output_clause()!
	}
	p.expect(token_operator_right_paren)!

	return JsonObjectConstructor{members, null_clause, uniqueness, returning}
}

// json_name_and_value is a <JSON name and value>. KEY is a non-reserved word,
// so it can also be a column. KEY is the keyword if a name can come after it.
// Thus, "KEY(x) VALUE y" has the name "(x)", but "key VALUE y" has the column
// KEY as its name. A ":" instead of VALUE is flagged with T814. A member with
// a ":" cannot have KEY.
//
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, Syntax Rules, 5
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, Conformance Rules, 4
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, Conformance Rules, 4
fn (mut p Parser) json_name_and_value() !JsonNameAndValue {
	key := p.peek() == token_key && p.peek_at(1) !in [token_value, token_operator_colon,
		token_operator_double_pipe, token_operator_period]
	if key {
		p.pos++
	}
	name := p.character_value_expression()!
	colon := !key && p.accept(token_operator_colon)
	if colon {
		p.flag('T814')
	} else {
		p.expect(token_value)!
	}
	value := p.json_input_expression()!

	return JsonNameAndValue{p.box[CharacterValueExpression](name), value, colon}
}

// json_separator_colons returns the start of each ":" in tokens that is the
// separator of a <JSON name and value>. A host parameter also starts with a
// ":". Direct SQL and a module find the host parameters before the parser
// reads the text, so they use this. A ":" is the separator if all of these are
// true:
//
// - It is directly in the parentheses of JSON_OBJECT or JSON_OBJECTAGG.
// - It is the first separator of its member.
// - The token before it can be the end of a name. This is a literal, a name, a
//   ")" or a "?", or END, NULL, TRUE, FALSE or UNKNOWN.
//
// Thus, "'a' :x" has the column x as its value, and "'a' : :x" has the host
// parameter :x. ":k : 1" has the host parameter :k as its name, because a
// name cannot end with "(" or ",".
fn json_separator_colons(tokens []Token) []int {
	// parens has the state of each "(" that is not closed yet.
	mut parens := []JsonColonState{}
	mut separators := []int{}
	for i, t in tokens {
		if t.token == token_operator_left_paren {
			parens << if i > 0 && tokens[i - 1].token in [token_json_object, token_json_objectagg] {
				JsonColonState.name
			} else {
				JsonColonState.other
			}
		} else if parens.len == 0 {
			continue
		} else if t.token == token_operator_right_paren {
			parens.pop()
		} else if t.token == token_operator_comma && parens.last() == .value {
			parens[parens.len - 1] = .name
		} else if t.token == token_operator_colon && parens.last() == .name
			&& ends_json_name(tokens[i - 1].token) {
			separators << t.start
			parens[parens.len - 1] = .value
		}
	}

	return separators
}

// JsonColonState is where a "(" is for json_separator_colons. It is name or
// value in the parentheses of JSON_OBJECT or JSON_OBJECTAGG.
enum JsonColonState {
	other
	name
	value
}

// ends_json_name is true if a name of JSON_OBJECT can end with token (see
// json_separator_colons).
fn ends_json_name(token int) bool {
	return (token >= token_literal_identifier && token <= token_literal_binary)
		|| token in [token_operator_right_paren, token_operator_question_mark, token_end, token_null,
			token_true, token_false, token_unknown]
		|| is_non_reserved_word(token)
}

// check_unique_json_key is a 22030 error if unique is true (WITH UNIQUE KEYS)
// and keys already has key. Otherwise, it adds key to keys.
//
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, General Rules, 2.d.ii.2
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, General Rules, 4.b.ii.3
fn check_unique_json_key(mut keys map[string]bool, unique bool, key string) ! {
	if !unique {
		return
	}
	if key in keys {
		return sqlstate_22030(key)
	}
	keys[key] = true
}

// JsonArrayConstructor is a <JSON array constructor>. It is a <JSON array
// constructor by query> if query is not none. Then query_format is its <JSON
// input clause>, and there are no elements.
struct JsonArrayConstructor {
	elements     []JsonInputExpression
	query        ?Subquery
	query_format JsonFormat
	null_clause  JsonNullClause
	returning    ?JsonOutputClause
}

fn (e JsonArrayConstructor) pstr(params map[string]Value) string {
	returning := if r := e.returning { r.str() } else { '' }
	values := if q := e.query {
		'${q.query.pstr(params)}${e.query_format}'
	} else {
		e.elements.map(it.pstr(params)).join(', ')
	}

	return 'JSON_ARRAY(${values}${e.null_clause}${returning})'
}

// compile compiles the elements, or the query. The query must have one column
// (42601). The value of a query is not a <JSON input expression>, so the
// result is a JSON only with RETURNING JSON, even if the column is a JSON.
//
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, Syntax Rules, 1, 7.a, 7.b and 7.c
fn (e JsonArrayConstructor) compile(mut c Compiler) !BoundExpr {
	null_on_null := e.null_clause == .null_on_null
	encoding := json_output_encoding(e.returning)
	if q := e.query {
		plan := q.plan_column(mut c)!
		column := compile_scalar_subquery(plan)
		if e.query_format.explicit {
			c.check_json_input(column, e.query_format, 'in JSON_ARRAY')!
		} else if cast_kind(column.typ.typ) == .binary {
			return sqlstate_42804('in JSON_ARRAY', 'a type that is not a binary string',
				column.typ.str())
		}
		to := c.json_constructor_type(e.returning, false)!
		format := e.query_format.explicit
		input_encoding := e.query_format.encoding

		// A query can have a different value each time, so op is empty. A local
		// and assignments, and not a struct update of the call. -autofree frees
		// the result of the call after a struct update copies its fields.
		mut bound := bound_expr('', to, [], JsonArrayQueryData{box_subquery_plan(plan), format, input_encoding, null_on_null, encoding},
			eval_json_array_query)
		unsafe {
			bound.contains_agg = plan.contains_agg
		}
		return bound
	}

	mut values := []BoundExpr{cap: e.elements.len}
	mut formats := []bool{cap: e.elements.len}
	mut encodings := []JsonEncoding{cap: e.elements.len}
	mut contains_agg := false
	mut has_json := false
	for element in e.elements {
		compiled := element.compile(mut c, 'in JSON_ARRAY')!
		contains_agg = contains_agg || compiled.value.contains_agg
		has_json = has_json || compiled.value.typ.typ == .is_json
		formats << compiled.format
		encodings << compiled.encoding
		values << compiled.value
	}
	to := c.json_constructor_type(e.returning, has_json)!

	// Locals, because -autofree does not free a string that is an argument
	// (bound_expr copies it).
	prefix := 'JSON_ARRAY ${null_on_null}'
	bound_op := json_constructor_op(prefix, formats, encodings, to, encoding)
	// A local and assignments, and not a struct update of the call. -autofree
	// frees the result of the call after a struct update copies its fields.
	mut bound := bound_expr(bound_op,
		to, values, JsonConstructorData{formats, encodings, null_on_null, false, encoding},
		eval_json_array)
	unsafe {
		bound.contains_agg = contains_agg
	}
	return bound
}

// eval_json_array is JSON_ARRAY with elements. The operands are the elements.
fn eval_json_array(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as JsonConstructorData)

	// - GR 3. An element that is the SQL/JSON null is removed with ABSENT ON
	// NULL, also when it is a JSON that is the SQL/JSON null.
	mut items := [][]u8{cap: e.args.len}
	for i in 0 .. e.args.len {
		v := e.args[i].eval(mut conn, data, params)!
		item := json_constructor_item(mut conn, v, d.formats[i], d.encodings[i], false)!
		if d.null_on_null || item[0] != jsonb_null {
			items << item
		}
	}

	// - GR 3.d and 5
	// A local, because -autofree does not free a call result that is an argument.
	node := jsonb_array_node(items)
	return json_constructor_result(mut conn, node, e.typ, d.encoding)!
}

// JsonArrayQueryData is the BoundData of JSON_ARRAY with a query. format is
// true if the query has a FORMAT JSON.
struct JsonArrayQueryData {
	plan           &SubqueryPlan
	format         bool
	input_encoding JsonEncoding
	null_on_null   bool
	encoding       JsonEncoding
}

// eval_json_array_query is JSON_ARRAY with a query. It has no operands.
fn eval_json_array_query(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as JsonArrayQueryData)

	// - GR 4
	mut items := [][]u8{}
	// A local, because -autofree does not free the array of a for-in over a call.
	values := subquery_values(mut conn, d.plan, data)!
	for v in values {
		item := json_constructor_item(mut conn, v, d.format, d.input_encoding, false)!
		if d.null_on_null || item[0] != jsonb_null {
			items << item
		}
	}

	// A local, because -autofree does not free a call result that is an argument.
	node := jsonb_array_node(items)
	return json_constructor_result(mut conn, node, e.typ, d.encoding)!
}

// is_subquery_value is true if e is only a subquery.
fn is_subquery_value(e ValueExpression) bool {
	primary := value_primary_of(e) or { return false }
	return primary is Subquery
}

// json_array_constructor is a <JSON array constructor>, which is flagged with
// T811. One element that is a scalar subquery is a query.
//
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, Syntax Rules, 7.d
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, Conformance Rules, 1 and 3
fn (mut p Parser) json_array_constructor() !JsonArrayConstructor {
	p.expect(token_json_array)!
	p.expect(token_operator_left_paren)!
	p.flag('T811')
	mut elements := []JsonInputExpression{}
	mut query := ?Subquery(none)
	mut query_format := JsonFormat{}
	mut null_clause := JsonNullClause.unspecified
	if p.peek() in [token_select, token_values, token_table, token_with] {
		// A local, because -autofree does not free a call result that is an
		// argument.
		expression := p.query_expression()!
		query = p.new_subquery(expression)
		query_format = p.json_input_clause()!
		null_clause = p.json_constructor_null_clause()!
	} else if p.peek() !in [token_operator_right_paren, token_returning] {
		for {
			elements << p.json_input_expression()!
			if !p.accept(token_operator_comma) {
				break
			}
		}
		// is_subquery_value first, because -autofree does not free the copy
		// that an if-unwrap of value_primary_of makes.
		if elements.len == 1 && is_subquery_value(*elements[0].value) {
			if primary := value_primary_of(*elements[0].value) {
				if primary is Subquery {
					query = primary
					query_format = elements[0].format
					elements = []
				}
			}
		}
		null_clause = p.json_constructor_null_clause()!
	}
	mut returning := ?JsonOutputClause(none)
	if p.peek() == token_returning {
		returning = p.json_output_clause()!
	}
	p.expect(token_operator_right_paren)!

	return JsonArrayConstructor{elements, query, query_format, null_clause, returning}
}
