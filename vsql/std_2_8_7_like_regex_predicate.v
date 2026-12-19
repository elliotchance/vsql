module vsql

// ISO/IEC 9075-2:2023, 4.3.3.1, Regular expression syntaxes
// ISO/IEC 9075-2:2023, 8.7, <regex like predicate>
//
// This file contains LIKE_REGEX, which is true when an XQuery regular
// expression matches the string (see
// std_2_9_28_xquery_regular_expression_matching.v).

// RegexLikePredicate for "LIKE_REGEX" and "NOT LIKE_REGEX", with an optional
// "FLAG".
struct RegexLikePredicate {
	left  RowValueConstructorPredicand
	right CharacterValueExpression
	flag  ?&CharacterValueExpression
	not   bool
}

// RegexLikePredicatePart2 is the "LIKE_REGEX <pattern>" (or
// "NOT LIKE_REGEX") while the parser reads it, before it has the value on the
// left.
struct RegexLikePredicatePart2 {
	right CharacterValueExpression
	flag  ?&CharacterValueExpression
	not   bool
}

fn (e RegexLikePredicate) pstr(params map[string]Value) string {
	mut s := e.left.pstr(params)
	if e.not {
		s += ' NOT'
	}
	s += ' LIKE_REGEX ${e.right.pstr(params)}'
	if flag := e.flag {
		s += ' FLAG ${flag.pstr(params)}'
	}

	return s
}

// The value, the pattern and the flag must be character strings, and a
// dynamic parameter in any of those positions is a CHARACTER VARYING.
//
// ISO/IEC 9075-2:2023, 8.7, <regex like predicate>, Syntax Rules, 1 to 3
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xxxvi
fn (e RegexLikePredicate) compile(mut c Compiler) !BoundExpr {
	mut compiled_l := e.left.compile(mut c)!
	mut compiled_right := e.right.compile(mut c)!
	mut compiled_flag := if flag := e.flag {
		flag.compile(mut c)!
	} else {
		BoundExpr{
			typ:          Type{}
			contains_agg: false
		}
	}
	has_flag := e.flag != none
	c.set_pattern_types(mut compiled_l, mut compiled_right, mut compiled_flag, has_flag)
	check_string_operands('LIKE_REGEX', compiled_l, compiled_right)!
	if has_flag {
		check_string_operands('LIKE_REGEX', compiled_l, compiled_flag)!
	}

	mut op := if e.not { 'NOT LIKE_REGEX' } else { 'LIKE_REGEX' }
	if has_flag {
		op = if e.not { 'NOT LIKE_REGEX FLAG' } else { 'LIKE_REGEX FLAG' }
	}

	// A local, because -autofree does not free a call result that is an
	// argument.
	args := like_args(compiled_l, compiled_right, compiled_flag, has_flag)
	return bound_expr(op, new_type('BOOLEAN', 0, 0), args, e.not, eval_like_regex)
}

// eval_like_regex is LIKE_REGEX. Its data is true for NOT LIKE_REGEX. The args
// are the value, the pattern and the flag (only if there is a FLAG).
//
// ISO/IEC 9075-2:2023, 8.7, <regex like predicate>, General Rules, 1
fn eval_like_regex(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	not := e.data as bool
	left := e.args[0].eval(mut conn, data, params)!
	right := e.args[1].eval(mut conn, data, params)!
	flag := if e.args.len == 3 {
		e.args[2].eval(mut conn, data, params)!
	} else {
		new_varchar_value('')
	}

	if left.is_null || right.is_null || flag.is_null {
		// ISO/IEC 9075-2:2023, 8.7, <regex like predicate>, General Rules, 1.a
		return new_unknown_value()
	}

	// ISO/IEC 9075-2:2023, 8.7, <regex like predicate>, General Rules, 1.b,
	// 1.b.i and 1.b.ii
	regex := parse_regex_operands(right.string_value(), flag.string_value())!
	result := regex.matches(left.string_value())
	if not {
		return new_boolean_value(!result)
	}

	return new_boolean_value(result)
}

// regex_like_predicate_part_2 is the rest of a <regex like predicate>, which is
// flagged with F841. A pattern or a flag that is not a literal or a dynamic
// parameter is Feature F847.
//
// ISO/IEC 9075-2:2023, 8.7, <regex like predicate>, Conformance Rules, 1 and 2
fn (mut p Parser) regex_like_predicate_part_2(left RowValueConstructorPredicand) !RegexLikePredicate {
	p.flag('F841')
	not := p.accept(token_not)
	p.expect(token_like_regex)!
	pattern := p.character_value_expression()!
	mut flag := ?&CharacterValueExpression(none)
	if p.accept(token_flag) {
		flag = p.box_result[CharacterValueExpression](p.character_value_expression()!)
	}
	mut operands := [pattern]
	if f := flag {
		operands << f
	}
	if operands.any(!is_character_value_specification(it)) {
		p.flag('F847')
	}

	return RegexLikePredicate{left, pattern, flag, not}
}
