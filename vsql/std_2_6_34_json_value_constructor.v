module vsql

// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>
//
// This file contains JSON_OBJECT and JSON_ARRAY, which make a JSON object or a
// JSON array from SQL values, such as JSON_OBJECT('a' VALUE 1). Without a
// RETURNING, the result is a JSON if one of the values is a JSON. Otherwise, it
// is the JSON text in a character string (see json_constructor_type).

// JsonNameAndValue is a <JSON name and value> of JSON_OBJECT, such as
// "'a' VALUE 1". name is a reference, so that this struct is small.
struct JsonNameAndValue {
	name  &CharacterValueExpression
	value JsonInputExpression
}

fn (e JsonNameAndValue) pstr(params map[string]Value) string {
	return '${e.name.pstr(params)} VALUE ${e.value.pstr(params)}'
}

// JsonObjectConstructor is a <JSON object constructor>.
struct JsonObjectConstructor {
	members     []JsonNameAndValue
	null_clause JsonNullClause
	returning   ?JsonOutputClause
}

fn (e JsonObjectConstructor) pstr(params map[string]Value) string {
	returning := if r := e.returning { r.str() } else { '' }

	return 'JSON_OBJECT(${e.members.map(it.pstr(params)).join(', ')}${e.null_clause}${returning})'
}

// compile checks that each name is a character string. A dynamic parameter in
// a name is a character string.
//
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, Syntax Rules, 1, 6.a and 6.d
fn (e JsonObjectConstructor) compile(mut c Compiler) !CompileResult {
	mut names := []CompileResult{}
	mut values := []CompiledJsonInput{}
	mut contains_agg := false
	for member in e.members {
		name := c.with_type(member.name.compile(mut c)!, json_value_type)
		if !name.null_parameter && !name.typ.typ.is_string() {
			return sqlstate_42804('in JSON_OBJECT', 'character string', name.typ.str())
		}
		value := member.value.compile(mut c, 'in JSON_OBJECT')!
		names << name
		values << value
		contains_agg = contains_agg || name.contains_agg || value.value.contains_agg
	}
	to := c.json_constructor_type(e.returning, values)!
	encoding := json_output_encoding(e.returning)
	null_on_null := e.null_clause != .absent_on_null

	return CompileResult{
		run:          fn [names, values, null_on_null, to, encoding] (mut conn Connection, data Row, params map[string]Value) !Value {
			// - GR 2.d. A member with the SQL/JSON null is removed with ABSENT
			// ON NULL, also when the value is a JSON that is the SQL/JSON null.
			// The members are in the order of the arguments, and the order is
			// implementation-dependent.
			mut members := []JsonbMember{cap: names.len}
			for i, name in names {
				key := name.run(mut conn, data, params)!
				if key.is_null {
					return sqlstate_22004('key of a JSON object member')
				}
				v := values[i].value.run(mut conn, data, params)!
				item := json_constructor_item(mut conn, v, values[i].format, values[i].encoding)!
				if null_on_null || item[0] != jsonb_null {
					members << JsonbMember{key.string_value(), item}
				}
			}

			// - GR 2.e and 5
			return json_constructor_result(mut conn, jsonb_object_node(members), to, encoding)!
		}
		typ:          to
		contains_agg: contains_agg
	}
}

// json_object_constructor is a <JSON object constructor>, which is flagged
// with T811.
//
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, Conformance Rules, 1 and 2
fn (mut p Parser) json_object_constructor() !JsonObjectConstructor {
	p.expect(token_json_object)!
	p.expect(token_operator_left_paren)!
	p.flag('T811')
	mut members := []JsonNameAndValue{}
	mut null_clause := JsonNullClause.unspecified
	if p.peek() !in [token_operator_right_paren, token_returning] {
		for {
			members << p.json_name_and_value()!
			if !p.accept(token_operator_comma) {
				break
			}
		}
		null_clause = p.json_constructor_null_clause()!
	}
	mut returning := ?JsonOutputClause(none)
	if p.peek() == token_returning {
		returning = p.json_output_clause()!
	}
	p.expect(token_operator_right_paren)!

	return JsonObjectConstructor{members, null_clause, returning}
}

// json_name_and_value is a <JSON name and value>. KEY is a non-reserved word,
// so it can also be a column. KEY is the keyword if a name can come after it.
// Thus "KEY(x) VALUE y" has the name "(x)", but "key VALUE y" has the column
// KEY as its name.
//
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, Syntax Rules, 5
fn (mut p Parser) json_name_and_value() !JsonNameAndValue {
	if p.peek() == token_key
		&& p.peek_at(1) !in [token_value, token_operator_double_pipe, token_operator_period] {
		p.pos++
	}
	name := p.character_value_expression()!
	p.expect(token_value)!
	value := p.json_input_expression()!

	return JsonNameAndValue{new_ref[CharacterValueExpression](name), value}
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
fn (e JsonArrayConstructor) compile(mut c Compiler) !CompileResult {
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
		to := c.json_constructor_type(e.returning, [])!
		format := e.query_format.explicit
		input_encoding := e.query_format.encoding

		return CompileResult{
			run:          fn [plan, format, input_encoding, null_on_null, to, encoding] (mut conn Connection, data Row, params map[string]Value) !Value {
				// - GR 4
				mut items := [][]u8{}
				for v in subquery_values(mut conn, plan, data)! {
					item := json_constructor_item(mut conn, v, format, input_encoding)!
					if null_on_null || item[0] != jsonb_null {
						items << item
					}
				}

				return json_constructor_result(mut conn, jsonb_array_node(items), to, encoding)!
			}
			typ:          to
			contains_agg: plan.contains_agg
		}
	}

	mut elements := []CompiledJsonInput{}
	mut contains_agg := false
	for element in e.elements {
		compiled := element.compile(mut c, 'in JSON_ARRAY')!
		elements << compiled
		contains_agg = contains_agg || compiled.value.contains_agg
	}
	to := c.json_constructor_type(e.returning, elements)!

	return CompileResult{
		run:          fn [elements, null_on_null, to, encoding] (mut conn Connection, data Row, params map[string]Value) !Value {
			// - GR 3. An element that is the SQL/JSON null is removed with
			// ABSENT ON NULL, also when it is a JSON that is the SQL/JSON null.
			mut items := [][]u8{cap: elements.len}
			for element in elements {
				v := element.value.run(mut conn, data, params)!
				item := json_constructor_item(mut conn, v, element.format, element.encoding)!
				if null_on_null || item[0] != jsonb_null {
					items << item
				}
			}

			// - GR 3.d and 5
			return json_constructor_result(mut conn, jsonb_array_node(items), to, encoding)!
		}
		typ:          to
		contains_agg: contains_agg
	}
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
		query = new_subquery(p.query_expression()!)
		query_format = p.json_input_clause()!
		null_clause = p.json_constructor_null_clause()!
	} else if p.peek() !in [token_operator_right_paren, token_returning] {
		for {
			elements << p.json_input_expression()!
			if !p.accept(token_operator_comma) {
				break
			}
		}
		if elements.len == 1 {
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
