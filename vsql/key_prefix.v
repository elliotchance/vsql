// key_prefix.v uses a key for a condition on the start of a string (Q205), such
// as "s LIKE 'ab%'" or "STARTS_WITH(s, 'ab')". vsql reads only the keys that
// start with the prefix. Each predicate or function that has a prefix has its own
// optimization code, because vsql finds the prefix in a different way.

module vsql

// key_like_condition is the key condition of a LIKE that has a pattern with
// characters before its first wildcard, such as "s LIKE 'ab%c'" (Q205-01, see
// prefix_condition). The condition is never exact, so the WHERE clause applies
// the full pattern to each row that vsql reads.
//
// It is not for a column that has a case-insensitive collation. For these,
// LIKE matches 'ß' with 'ss' (see case_fold). But the key of 'ß' does not start
// with 'ss' (see fold_case).
fn key_like_condition(predicate CharacterLikePredicate, base_table Table, table Table, key_columns []string, value_tables map[string]&Table, params map[string]Value, mut conn Connection) ?KeyCondition {
	if predicate.not || predicate.insensitive {
		return none
	}
	pattern := RowValueConstructorPredicand(CommonValueExpression(predicate.right))
	side := key_side(predicate.left, pattern, base_table, table, key_columns, value_tables,
		none, params, mut conn)?
	if side.column_type.collation & collation_case_insensitive != 0 {
		return none
	}

	mut args := [side.value]
	if escape := predicate.escape {
		escape_side := key_side(predicate.left, RowValueConstructorPredicand(CommonValueExpression(*escape)),
			base_table, table, key_columns, value_tables, none, params, mut conn)?
		args << escape_side.value
	}

	value := BoundExpr{
		...bound_expr('LIKE PREFIX', side.value.typ, args, NoData{}, eval_like_prefix)
		constant: args.all(it.constant)
	}

	return prefix_condition(optimization_like_prefix, side, value, args.all(it.has_known_value()), predicate.pstr(side.params),
		params, mut conn)
}

// key_starts_with_condition is the key condition of "STARTS_WITH(s, 'ab')"
// (Q205-02, see prefix_condition). It is not for an SQL function with the same
// name.
fn key_starts_with_condition(e NonparenthesizedValueExpressionPrimary, base_table Table, table Table, key_columns []string, value_tables map[string]&Table, params map[string]Value, mut conn Connection) ?KeyCondition {
	if e !is &RoutineInvocation {
		return none
	}
	call := e as &RoutineInvocation
	if call.function_name != 'STARTS_WITH' || call.schema_name !in ['', vsql_schema_name]
		|| call.args.len != 2 {
		return none
	}
	// Locals, because -autofree does not free a call result that is an
	// argument.
	column_side := argument_predicand(call.args[0])
	value_side := argument_predicand(call.args[1])
	side := key_side(column_side, value_side, base_table, table, key_columns, value_tables,
		none, params, mut conn)?
	arg_types := [side.column_type, side.value.typ]
	_, _, is_sql_function := conn.find_function_in(call.schema_name, call.function_name,
		arg_types) or { return no_value[KeyCondition](err) }
	if is_sql_function {
		return none
	}

	return prefix_condition(optimization_starts_with_prefix, side, side.value, side.value.has_known_value(), call.pstr(side.params),
		params, mut conn)
}

// argument_predicand is an argument of a function, as a side of a key condition
// (see key_side). A column or a value alone is a boolean expression in the
// parsed argument, because the parser does not know its type.
fn argument_predicand(e ValueExpression) RowValueConstructorPredicand {
	if primary := value_primary_of(e) {
		return RowValueConstructorPredicand(BooleanPredicand(primary))
	}

	return match e {
		CommonValueExpression { RowValueConstructorPredicand(e) }
		BooleanValueExpression { RowValueConstructorPredicand(BooleanPredicand(e)) }
	}
}

// prefix_condition is the condition that the column of side starts with prefix.
// The prefix must be a constant (it can use parameters). It is none if the
// prefix is empty, because each key starts with an empty prefix. code is the
// optimization that found the prefix. It is also none if that is off.
//
// known is true if vsql knows the prefix when it makes the plan. It is false for
// a kept plan with a parameter, which can have a different value each time (see
// BoundExpr.reads_box). If that prefix is empty, vsql reads all of the key.
fn prefix_condition(code string, side KeySide, prefix BoundExpr, known bool, text string, params map[string]Value, mut conn Connection) ?KeyCondition {
	typ := side.column_type.typ
	if !prefix.constant || !(typ.is_string() || typ.is_binary_string())
		|| !conn.optimization_enabled(code) {
		return none
	}
	if known {
		value := prefix.eval(mut conn, Row{}, params) or { return none }
		if !value.is_null && key_prefix_bytes(value, side.column_type).len == 0 {
			return none
		}
	}

	return KeyCondition{
		column: side.column
		op:     .greater_than_or_equal
		value:  prefix
		text:   text
		prefix: code
	}
}

// eval_like_prefix is the characters of a LIKE pattern before its first
// wildcard. The args are the pattern and the escape character (only if there is
// an ESCAPE). It is NULL if one of them is NULL, because then the LIKE is never
// TRUE. It fails when the LIKE fails.
fn eval_like_prefix(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	pattern := e.args[0].eval(mut conn, data, params)!
	if pattern.is_null {
		return pattern
	}
	binary := pattern.typ.typ.is_binary_string()

	mut escape := ?rune(none)
	if e.args.len == 2 {
		value := e.args[1].eval(mut conn, data, params)!
		if value.is_null {
			return value
		}
		escape = if binary { escape_octet(value)! } else { escape_character(value)! }
	}

	runes := if binary {
		pattern.string_value().bytes().map(rune(it))
	} else {
		pattern.string_value().runes()
	}
	mut prefix := []rune{}
	for c in like_pattern_runes(runes, escape)! {
		if c.wildcard {
			break
		}
		prefix << c.ch
	}
	if binary {
		octets := prefix.map(u8(it))
		return new_binary_string_value(pattern.typ.typ, octets.bytestr())
	}

	return new_varchar_value(prefix.string())
}
