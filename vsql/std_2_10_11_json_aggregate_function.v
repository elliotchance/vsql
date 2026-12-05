module vsql

// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>
//
// This file contains JSON_ARRAYAGG, which is an aggregate function that makes
// a JSON array from the values of a group, such as JSON_ARRAYAGG(name). Like
// the constructors, the result is a JSON if the value is a JSON. Otherwise, it
// is the JSON text in a character string (see json_constructor_type).

// JsonArrayAggregate is a <JSON array aggregate constructor>.
struct JsonArrayAggregate {
	value       JsonInputExpression
	null_clause JsonNullClause
	returning   ?JsonOutputClause
	filter      ?&BooleanValueExpression
}

fn (e JsonArrayAggregate) pstr(params map[string]Value) string {
	returning := if r := e.returning { r.str() } else { '' }

	return 'JSON_ARRAYAGG(${e.value.pstr(params)}${e.null_clause}${returning})${filter_pstr(e.filter, params)}'
}

// compile compiles the value, which cannot contain an aggregate function. Like
// the argument of a general set function, it can use all of the columns of a
// grouped query (see ListaggSetFunction.compile).
//
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, Syntax Rules, 5.a and 5.b
fn (e JsonArrayAggregate) compile(mut c Compiler) !CompileResult {
	in_aggregate := c.in_aggregate
	aggregated_columns := c.aggregated_columns
	c.in_aggregate = true
	c.aggregated_columns = []
	defer {
		c.in_aggregate = in_aggregate
		c.aggregated_columns = aggregated_columns
	}

	name := e.pstr(c.params)
	value := e.value.compile(mut c, 'in JSON_ARRAYAGG')!
	if value.value.contains_agg {
		return sqlstate_42601('nested set function: ${name}')
	}
	to := c.json_constructor_type(e.returning, [value])!
	compile_filter(mut c, e.filter, name)!

	return aggregate_result(mut c, AggregateFunction(e), to, in_aggregate)!
}

// eval is the result of JSON_ARRAYAGG for the rows of a group, after its
// FILTER (see filter_rows). The elements are in the order in which vsql reads the rows, which
// is implementation-dependent. With no rows, it is NULL. With rows that only
// have NULLs, it is an empty array (ABSENT ON NULL is the default). A NULL is
// not removed before the values are aggregated, so there is no warning.
//
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, General Rules, 1, 2, 3, 5 and 6
fn (e JsonArrayAggregate) eval(mut c Compiler, rows []Row) !Value {
	value := e.value.compile(mut c, 'in JSON_ARRAYAGG')!
	to := c.json_constructor_type(e.returning, [value])!

	// - GR 5.f.i
	if rows.len == 0 {
		return Value{
			typ:     to
			is_null: true
		}
	}

	// - GR 5.f.ii and 5.g
	null_on_null := e.null_clause == .null_on_null
	mut items := [][]u8{cap: rows.len}
	for row in rows {
		v := value.value.run(mut c.conn, row, c.params)!
		item := json_constructor_item(mut c.conn, v, value.format, value.encoding)!
		if null_on_null || item[0] != jsonb_null {
			items << item
		}
	}

	return json_constructor_result(mut c.conn, jsonb_array_node(items), to, json_output_encoding(e.returning))!
}

// json_array_aggregate is a <JSON array aggregate constructor>, after the
// "JSON_ARRAYAGG (". It is flagged with T811.
//
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, Conformance Rules, 1
fn (mut p Parser) json_array_aggregate() !JsonArrayAggregate {
	value := p.json_input_expression()!
	null_clause := p.json_constructor_null_clause()!
	mut returning := ?JsonOutputClause(none)
	if p.peek() == token_returning {
		returning = p.json_output_clause()!
	}
	p.expect(token_operator_right_paren)!
	p.flag('T811')

	return JsonArrayAggregate{
		value:       value
		null_clause: null_clause
		returning:   returning
	}
}
