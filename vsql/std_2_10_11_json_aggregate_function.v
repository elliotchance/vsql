module vsql

// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>
//
// This file contains JSON_OBJECTAGG and JSON_ARRAYAGG. These aggregate
// functions make a JSON object or a JSON array from the values of a group,
// such as JSON_ARRAYAGG(name ORDER BY name). Like the constructors, the result
// is a JSON if the value is a JSON. Otherwise, it is the JSON text in a
// character string (see json_constructor_type).

// JsonObjectAggregate is a <JSON object aggregate constructor>.
struct JsonObjectAggregate {
	member      JsonNameAndValue
	null_clause JsonNullClause
	uniqueness  JsonUniqueness
	returning   ?JsonOutputClause
	filter      ?&BooleanValueExpression
}

fn (e JsonObjectAggregate) pstr(params map[string]Value) string {
	returning := if r := e.returning { r.str() } else { '' }

	return 'JSON_OBJECTAGG(${e.member.pstr(params)}${e.null_clause}${e.uniqueness}${returning})${filter_pstr(e.filter, params)}'
}

// compile compiles the name and the value, which cannot contain an aggregate
// function. Like the argument of a general set function, they can use all of
// the columns of a grouped query (see ListaggSetFunction.compile).
//
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, Syntax Rules, 4.a and 4.d
fn (e JsonObjectAggregate) compile(mut c Compiler) !BoundExpr {
	in_aggregate := c.in_aggregate
	aggregated_start := c.begin_aggregated_columns()
	c.in_aggregate = true
	defer {
		c.in_aggregate = in_aggregate
		c.end_aggregated_columns(aggregated_start)
	}

	name := e.pstr(c.params)
	key, value := e.member.compile(mut c, 'in JSON_OBJECTAGG')!
	if key.contains_agg || value.value.contains_agg {
		return sqlstate_42601('nested set function: ${name}')
	}
	to := c.json_constructor_type(e.returning, value.value.typ.typ == .is_json)!
	filter := compile_filter(mut c, e.filter, name)!

	// The key has each option that changes the result.
	returning := if r := e.returning { r.str() } else { '' }
	options := '${e.member.value.format}${e.null_clause}${e.uniqueness}${returning}'
	// Locals, because -autofree does not free them as arguments.
	key_name := 'JSON_OBJECTAGG${options}'
	key_args := [key, value.value]
	agg_key := aggregate_key(key_name, key_args, filter, name)

	return aggregate_result(mut c, AggregateFunction(e), to, in_aggregate, agg_key)!
}

// eval is the result of JSON_OBJECTAGG for the rows of a group, after its
// FILTER (see filter_rows). With no rows, it is NULL. A NULL name is an error
// (22004), and a member with a NULL value is kept (NULL ON NULL is the
// default). With WITH UNIQUE KEYS, two rows with the same name are an error
// (22030). The members are in the order in which vsql reads the rows, which
// is implementation-dependent, and vsql keeps the members that have the same
// key.
//
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, General Rules, 1, 2, 3, 4 and 6
fn (e JsonObjectAggregate) eval(mut c Compiler, rows []Row) !Value {
	key, value := e.member.compile(mut c, 'in JSON_OBJECTAGG')!
	to := c.json_constructor_type(e.returning, value.value.typ.typ == .is_json)!

	// - GR 4.b.i
	if rows.len == 0 {
		return Value{
			typ:     to
			is_null: true
		}
	}

	// - GR 4.b.ii and 4.c
	null_on_null := e.null_clause != .absent_on_null
	unique := e.uniqueness == .with_unique
	mut members := []JsonbMember{cap: rows.len}
	mut keys := map[string]bool{}
	for row in rows {
		k := key.eval(mut c.conn, row, c.params)!
		if k.is_null {
			return sqlstate_22004('key of a JSON object member')
		}
		// A local, because -autofree does not free a call result that is an
		// argument.
		key_text := k.string_value()
		check_unique_json_key(mut keys, unique, key_text)!
		v := value.value.eval(mut c.conn, row, c.params)!
		item := json_constructor_item(mut c.conn, v, value.format, value.encoding, unique)!
		if null_on_null || item[0] != jsonb_null {
			members << JsonbMember{key_text, item}
		}
	}

	// A local, because -autofree does not free a call result that is an argument.
	node := jsonb_object_node(members)
	return json_constructor_result(mut c.conn, node, to,
		json_output_encoding(e.returning))!
}

// json_object_aggregate is a <JSON object aggregate constructor>, after the
// "JSON_OBJECTAGG (". It is flagged with T812, and a <JSON key uniqueness
// constraint> is flagged with T830.
//
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, Conformance Rules, 2 and 5
fn (mut p Parser) json_object_aggregate() !JsonObjectAggregate {
	member := p.json_name_and_value()!
	null_clause := p.json_constructor_null_clause()!
	uniqueness := p.json_key_uniqueness_constraint('T830')!
	mut returning := ?JsonOutputClause(none)
	if p.peek() == token_returning {
		returning = p.json_output_clause()!
	}
	p.expect(token_operator_right_paren)!
	p.flag('T812')

	return JsonObjectAggregate{
		member:      member
		null_clause: null_clause
		uniqueness:  uniqueness
		returning:   returning
	}
}

// JsonArrayAggregate is a <JSON array aggregate constructor>. order is the
// <sort specification list> of its ORDER BY, if any.
struct JsonArrayAggregate {
	value       JsonInputExpression
	order       []SortSpecification
	null_clause JsonNullClause
	returning   ?JsonOutputClause
	filter      ?&BooleanValueExpression
}

fn (e JsonArrayAggregate) pstr(params map[string]Value) string {
	returning := if r := e.returning { r.str() } else { '' }
	order := if e.order.len > 0 {
		' ORDER BY ${e.order.map(it.pstr(params)).join(', ')}'
	} else {
		''
	}

	return 'JSON_ARRAYAGG(${e.value.pstr(params)}${order}${e.null_clause}${returning})${filter_pstr(e.filter, params)}'
}

// compile compiles the value and the sort keys, which cannot contain an
// aggregate function. Like the argument of a general set function, they can
// use all of the columns of a grouped query (see ListaggSetFunction.compile).
//
// ISO/IEC 9075-2:2023, 9.14, Ordering operations, Syntax Rules, 1.e
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, Syntax Rules, 5.a and 5.b
fn (e JsonArrayAggregate) compile(mut c Compiler) !BoundExpr {
	in_aggregate := c.in_aggregate
	aggregated_start := c.begin_aggregated_columns()
	c.in_aggregate = true
	defer {
		c.in_aggregate = in_aggregate
		c.end_aggregated_columns(aggregated_start)
	}

	name := e.pstr(c.params)
	value := e.value.compile(mut c, 'in JSON_ARRAYAGG')!
	mut contains_agg := value.value.contains_agg
	mut keys := []BoundExpr{}
	for spec in e.order {
		key := spec.expr.compile(mut c)!
		keys << key
		contains_agg = contains_agg || key.contains_agg
	}
	if contains_agg {
		return sqlstate_42601('nested set function: ${name}')
	}
	for i, spec in e.order {
		text := spec.expr.pstr(c.params)
		subject := '${text} in JSON_ARRAYAGG'
		check_ordering_operand(mut c.conn, keys[i].typ, subject)!
	}
	to := c.json_constructor_type(e.returning, value.value.typ.typ == .is_json)!
	filter := compile_filter(mut c, e.filter, name)!

	// The key has each option that changes the result.
	returning := if r := e.returning { r.str() } else { '' }
	options := '${e.value.format}${e.null_clause}${returning}'
	// Locals, because -autofree does not free them as arguments.
	key_name := 'JSON_ARRAYAGG${options}'
	key_args := [value.value]
	agg_key := sorted_aggregate_key(key_name, key_args, e.order, keys, filter, name)

	return aggregate_result(mut c, AggregateFunction(e), to, in_aggregate, agg_key)!
}

// eval is the result of JSON_ARRAYAGG for the rows of a group, after its
// FILTER (see filter_rows). The elements are in the order of the ORDER BY.
// Without an ORDER BY, the rows stay in the order in which vsql reads them,
// which is implementation-dependent. This is also true for the rows that are
// equal for all of the sort keys (see OrderOperation.execute).
//
// With no rows, it is NULL. With rows that only have NULLs, it is an empty
// array (ABSENT ON NULL is the default). A NULL is not removed before the
// values are aggregated, so there is no warning.
//
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, General Rules, 1, 2, 3, 5 and 6
fn (e JsonArrayAggregate) eval(mut c Compiler, rows []Row) !Value {
	value := e.value.compile(mut c, 'in JSON_ARRAYAGG')!
	to := c.json_constructor_type(e.returning, value.value.typ.typ == .is_json)!

	// - GR 5.f.i
	if rows.len == 0 {
		return Value{
			typ:     to
			is_null: true
		}
	}

	// - GR 5.a to 5.e
	mut sorted := rows.clone()
	if e.order.len > 0 {
		mut order := new_aggregate_order_operation(e.order, mut c)
		// -autofree does not free a reference, so the defer frees it.
		defer {
			$if autofree {
				free_order_operation(order)
			}
		}
		sorted = order.execute(rows)!
	}

	// - GR 5.f.ii and 5.g
	null_on_null := e.null_clause == .null_on_null
	mut items := [][]u8{cap: sorted.len}
	for row in sorted {
		v := value.value.eval(mut c.conn, row, c.params)!
		item := json_constructor_item(mut c.conn, v, value.format, value.encoding, false)!
		if null_on_null || item[0] != jsonb_null {
			items << item
		}
	}

	// A local, because -autofree does not free a call result that is an argument.
	node := jsonb_array_node(items)
	return json_constructor_result(mut c.conn, node, to, json_output_encoding(e.returning))!
}

// json_array_aggregate is a <JSON array aggregate constructor>, after the
// "JSON_ARRAYAGG (". It is flagged with T811, and its ORDER BY is flagged
// with T813.
//
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, Conformance Rules, 1 and 3
fn (mut p Parser) json_array_aggregate() !JsonArrayAggregate {
	value := p.json_input_expression()!
	mut order := []SortSpecification{}
	if p.accept(token_order) {
		p.expect(token_by)!
		p.flag('T813')
		order << p.sort_specification(false)!
		for p.accept(token_operator_comma) {
			order << p.sort_specification(false)!
		}
	}
	null_clause := p.json_constructor_null_clause()!
	mut returning := ?JsonOutputClause(none)
	if p.peek() == token_returning {
		returning = p.json_output_clause()!
	}
	p.expect(token_operator_right_paren)!
	p.flag('T811')

	return JsonArrayAggregate{
		value:       value
		order:       order
		null_clause: null_clause
		returning:   returning
	}
}
