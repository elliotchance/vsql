module vsql

// ISO/IEC 9075-2:2023, 8.5, <like predicate>
//
// This file contains LIKE, which compares a string with a pattern.

// CharacterLikePredicate is "LIKE" and "NOT LIKE", with or without "ESCAPE".
// It is "ILIKE" and "NOT ILIKE" if insensitive is true, which is an extension
// of the standard (V302-01).
struct CharacterLikePredicate {
	left        RowValueConstructorPredicand
	right       CharacterValueExpression
	escape      ?&CharacterValueExpression
	not         bool
	insensitive bool
}

// CharacterLikePredicatePart2 is the "LIKE <pattern>" (or "NOT LIKE") while
// the parser reads it, before it has the value on the left.
struct CharacterLikePredicatePart2 {
	right       CharacterValueExpression
	escape      ?&CharacterValueExpression
	not         bool
	insensitive bool
}

// check_string_operands returns an error if one of the operands of LIKE or
// SIMILAR TO is not a character string.
fn check_string_operands(op string, left BoundExpr, right BoundExpr) ! {
	if !left.typ.typ.is_string() || !right.typ.typ.is_string() {
		return sqlstate_42883('operator does not exist: ${left.typ.typ} ${op} ${right.typ.typ}')
	}
}

// operator is the name of the predicate, for its text and its errors.
fn (e CharacterLikePredicate) operator() string {
	return if e.insensitive { 'ILIKE' } else { 'LIKE' }
}

fn (e CharacterLikePredicate) pstr(params map[string]Value) string {
	mut s := e.left.pstr(params)
	if e.not {
		s += ' NOT'
	}
	s += ' ${e.operator()} ${e.right.pstr(params)}'

	if escape := e.escape {
		s += ' ESCAPE ${escape.pstr(params)}'
	}

	return s
}

// The value, the pattern and the escape character must be character strings.
//
// ISO/IEC 9075-2:2023, 8.5, <like predicate>, Syntax Rules, 1
fn (e CharacterLikePredicate) compile(mut c Compiler) !BoundExpr {
	mut untyped_right := e.right.compile(mut c)!
	mut untyped_l := e.left.compile(mut c)!
	mut untyped_escape := if escape := e.escape {
		escape.compile(mut c)!
	} else {
		BoundExpr{
			typ:          Type{}
			contains_agg: false
		}
	}
	has_escape := e.escape != none
	// The operands are typed in place (see set_pattern_types).
	c.set_pattern_types(mut untyped_l, mut untyped_right, mut untyped_escape, has_escape)
	if untyped_l.typ.typ.is_binary_string() && !e.insensitive {
		return e.compile_octet_like(mut c, untyped_l, untyped_right, untyped_escape,
			has_escape)
	}
	check_string_operands(e.operator(), untyped_l, untyped_right)!
	if has_escape {
		check_string_operands(e.operator(), untyped_l, untyped_escape)!
	}
	c.flag_lob_pattern(untyped_l, untyped_right)

	// A case-insensitive collation matches the characters like ILIKE.
	collation := session_compare_collation(comparison_collation(untyped_l.typ.collation,
		untyped_right.typ.collation)!, c.conn.session_collation)
	insensitive := e.insensitive || collation & collation_case_insensitive != 0

	// Locals, because -autofree does not free a call result that is an
	// argument.
	op := e.like_op('')
	boolean := new_type('BOOLEAN', 0, 0)
	args := like_args(untyped_l, untyped_right, untyped_escape, has_escape)
	return bound_expr(op, boolean, args, LikeData{e.not, insensitive}, eval_like)
}

// LikeData is the BoundData of LIKE and ILIKE. The args are the value, the
// pattern and the escape character (only if there is an ESCAPE).
struct LikeData {
	not         bool
	insensitive bool
}

// like_op is the op of a LIKE (see BoundExpr.op). kind is '' for a LIKE of
// character strings.
fn (e CharacterLikePredicate) like_op(kind string) string {
	mut op := kind + e.operator()
	if e.not {
		op = 'NOT ' + op
	}
	if e.escape != none {
		op += ' ESCAPE'
	}

	return op
}

// like_args is the args of a LIKE or SIMILAR TO. The escape character is an
// arg only if there is an ESCAPE.
//
// Pushes, not an array literal. -autofree thinks that a literal of the
// parameters is a part of them, and so does not free the result
// (https://github.com/vlang/v/issues/35827).
fn like_args(value BoundExpr, pattern BoundExpr, escape BoundExpr, has_escape bool) []BoundExpr {
	mut args := []BoundExpr{cap: 3}
	args << value
	args << pattern
	if has_escape {
		args << escape
	}

	return args
}

fn eval_like(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as LikeData)
	left := e.args[0].eval(mut conn, data, params)!
	right := e.args[1].eval(mut conn, data, params)!

	// ISO/IEC 9075-2:2023, 8.5, <like predicate>, General Rules, 3.a
	if left.is_null || right.is_null {
		return new_unknown_value()
	}

	mut escape := ?rune(none)
	if e.args.len == 3 {
		escape_value := e.args[2].eval(mut conn, data, params)!

		// ISO/IEC 9075-2:2023, 8.5, <like predicate>, General Rules,
		// 3.a.ii
		if escape_value.is_null {
			return new_unknown_value()
		}

		escape = escape_character(escape_value)!
	}

	// vsql finds the escape character in the pattern before it folds
	// the pattern. Thus, it escapes only the character that the SQL
	// has.
	pattern := like_pattern(right.string_value(), escape)!
	result := if d.insensitive {
		like_matches(ilike_value(left.string_value()), ilike_pattern(pattern))
	} else {
		like_matches(like_value(left.string_value()), pattern)
	}

	// ISO/IEC 9075-2:2023, 8.5, <like predicate>, Syntax Rules, 3.b
	// and 3.c
	if d.not {
		return new_boolean_value(!result)
	}

	return new_boolean_value(result)
}

// flag_lob_pattern flags a LIKE or SIMILAR TO of a CHARACTER LARGE OBJECT
// (T042).
//
// ISO/IEC 9075-2:2023, 8.5, <like predicate>, Conformance Rules, 5 and 6
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, Conformance Rules, 2
fn (mut c Compiler) flag_lob_pattern(value BoundExpr, pattern BoundExpr) {
	if c.conn.flagging && (value.typ.typ == .is_clob || pattern.typ.typ == .is_clob) {
		c.conn.flag('T042')
	}
}

// compile_octet_like is an <octet like predicate>, which is a LIKE of binary
// strings (Feature T022). The pattern and the escape octet must be binary
// strings. vsql matches them octet by octet, and the octets of "%" and "_" are
// the wildcards.
//
// ISO/IEC 9075-2:2023, 4.4.3.2, Other operators involving binary strings
// ISO/IEC 9075-2:2023, 8.5, <like predicate>, Syntax Rules, 2 and 4
// ISO/IEC 9075-2:2023, 8.5, <like predicate>, Conformance Rules, 1
fn (e CharacterLikePredicate) compile_octet_like(mut c Compiler, compiled_l BoundExpr, compiled_right BoundExpr, compiled_escape BoundExpr, has_escape bool) !BoundExpr {
	if !compiled_right.typ.typ.is_binary_string()
		|| (has_escape && !compiled_escape.typ.typ.is_binary_string()) {
		return sqlstate_42883('operator does not exist: ${compiled_l.typ.typ} LIKE ${compiled_right.typ.typ}')
	}
	if c.conn.flagging {
		c.conn.flag('T022')
	}

	// Locals, because -autofree does not free a call result that is an
	// argument.
	op := e.like_op('OCTET ')
	boolean := new_type('BOOLEAN', 0, 0)
	args := like_args(compiled_l, compiled_right, compiled_escape, has_escape)
	return bound_expr(op, boolean, args, LikeData{e.not, false}, eval_octet_like)
}

fn eval_octet_like(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as LikeData)
	left := e.args[0].eval(mut conn, data, params)!
	right := e.args[1].eval(mut conn, data, params)!

	// ISO/IEC 9075-2:2023, 8.5, <like predicate>, General Rules, 4.a.i
	if left.is_null || right.is_null {
		return new_unknown_value()
	}

	mut escape := ?rune(none)
	if e.args.len == 3 {
		escape_value := e.args[2].eval(mut conn, data, params)!

		// ISO/IEC 9075-2:2023, 8.5, <like predicate>, General Rules, 4.a.ii
		if escape_value.is_null {
			return new_unknown_value()
		}

		escape = escape_octet(escape_value)!
	}

	// Each octet is a "character" of the pattern and the value, so the
	// LIKE of character strings matches them the same way.
	//
	// ISO/IEC 9075-2:2023, 8.5, <like predicate>, General Rules, 4.b-4.f
	//
	// Locals and loops, because -autofree does not free a call result that is
	// a receiver, or the result of a map().
	right_octets := right.string_value()
	mut pattern_runes := []rune{cap: right_octets.len}
	for octet in right_octets {
		pattern_runes << rune(octet)
	}
	pattern := like_pattern_runes(pattern_runes, escape)!
	left_octets := left.string_value()
	mut value_chars := []LikeValueChar{cap: left_octets.len}
	for octet in left_octets {
		value_chars << LikeValueChar{rune(octet), false}
	}
	result := like_matches(value_chars, pattern)

	// ISO/IEC 9075-2:2023, 8.5, <like predicate>, Syntax Rules, 4.b and 4.c
	if d.not {
		return new_boolean_value(!result)
	}

	return new_boolean_value(result)
}

// escape_character is the character of the ESCAPE of a LIKE or SIMILAR TO, or a
// SQLSTATE 22019 error if it isn't exactly one character.
//
// ISO/IEC 9075-2:2023, 8.5, <like predicate>, General Rules, 3.b.i.1
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules, 3.a
fn escape_character(value Value) !rune {
	runes := value.string_value().runes()
	if runes.len != 1 {
		return sqlstate_22019()
	}

	return runes[0]
}

// escape_octet is the octet of the ESCAPE of a LIKE of binary strings, or a
// SQLSTATE 2200D error if it is not exactly one octet.
//
// ISO/IEC 9075-2:2023, 8.5, <like predicate>, General Rules, 4.d.i.1
fn escape_octet(value Value) !rune {
	octets := value.string_value()
	if octets.len != 1 {
		return sqlstate_2200d()
	}

	return rune(octets[0])
}

// LikeChar is one character of a LIKE pattern. "%" and "_" are wildcards
// unless they were escaped.
struct LikeChar {
	ch       rune
	wildcard bool
}

// like_pattern splits pattern into its characters. With an escape character,
// the escape character followed by "%", "_" or itself matches that character
// literally. A different use of it is a SQLSTATE 22025 error. Without an escape
// character, each "%" and "_" is a wildcard.
//
// ISO/IEC 9075-2:2023, 8.5, <like predicate>, General Rules, 3.b.i.2
// ISO/IEC 9075-2:2023, 8.5, <like predicate>, General Rules, 3.b.ii
fn like_pattern(pattern string, escape ?rune) ![]LikeChar {
	return like_pattern_runes(pattern.runes(), escape)
}

// like_pattern_runes is like_pattern for the characters of a pattern, or the
// octets of a binary string pattern.
fn like_pattern_runes(runes []rune, escape ?rune) ![]LikeChar {
	mut chars := []LikeChar{cap: runes.len}
	mut i := 0
	for i < runes.len {
		if esc := escape {
			if runes[i] == esc {
				if i + 1 >= runes.len || (runes[i + 1] != `%` && runes[i + 1] != `_`
					&& runes[i + 1] != esc) {
					return sqlstate_22025()
				}
				chars << LikeChar{runes[i + 1], false}
				i += 2
				continue
			}
		}

		chars << LikeChar{runes[i], runes[i] == `%` || runes[i] == `_`}
		i++
	}

	return chars
}

// LikeValueChar is one character of the value that vsql matches. A case folded
// character can become more than one character (ß is "ss"). Each character
// after the first has continues set.
struct LikeValueChar {
	ch        rune
	continues bool
}

// like_value is the characters of s to match with LIKE.
fn like_value(s string) []LikeValueChar {
	return s.runes().map(LikeValueChar{it, false})
}

// ilike_value is the characters of s to match with ILIKE.
fn ilike_value(s string) []LikeValueChar {
	mut chars := []LikeValueChar{cap: s.len}
	for c in s.runes() {
		for i, folded in case_fold(c) {
			chars << LikeValueChar{folded, i > 0}
		}
	}

	return chars
}

// ilike_pattern folds the characters of a LIKE pattern. It must come after
// like_pattern, because a wildcard or an escape character is not a letter to
// fold.
fn ilike_pattern(pattern []LikeChar) []LikeChar {
	mut chars := []LikeChar{cap: pattern.len}
	for c in pattern {
		if c.wildcard {
			chars << c
			continue
		}

		for folded in case_fold(c.ch) {
			chars << LikeChar{folded, false}
		}
	}

	return chars
}

// case_fold returns the characters that ILIKE compares for c, with the same
// mappings as UPPER and LOWER. Characters are the same if UPPER or LOWER makes
// them the same, so it is LOWER(UPPER(LOWER(c))). The first LOWER is for ẞ:
// UPPER does not change it, but LOWER makes it ß, which UPPER makes SS.
fn case_fold(c rune) []rune {
	if c < 0x80 {
		return [if c >= `A` && c <= `Z` { c + 32 } else { c }]
	}

	lower := replace_case_mappings(c.str(), lower_case_mappings)
	upper := replace_case_mappings(lower, upper_case_mappings)

	return replace_case_mappings(upper, lower_case_mappings).runes()
}

// like_matches reports whether chars matches pat. "%" matches any number of
// characters (also none), and "_" matches exactly one character. All other
// characters must match exactly, so trailing spaces are important (the
// collation has NO PAD).
//
// A wildcard cannot start in a character that became more than one character
// when vsql folded it. Thus, with ILIKE, 'ß' matches 'SS' and '_' but not 'S%'
// or 'S_'. This is the same as the substrings of the standard, which each have
// a number of whole characters of the value.
//
// ISO/IEC 9075-2:2023, 8.5, <like predicate>, Syntax Rules, 3.d
// ISO/IEC 9075-2:2023, 8.5, <like predicate>, General Rules, 3.c and 3.d
fn like_matches(chars []LikeValueChar, pat []LikeChar) bool {
	mut i := 0 // position in chars
	mut j := 0 // position in pat

	// When vsql finds a "%", it records its position in the pattern and the
	// position in chars where it started to match. If the remaining part of the
	// pattern does not match, the "%" takes one more character, and vsql tries
	// the match again from there.
	mut percent := -1
	mut percent_i := 0

	for i < chars.len {
		if j < pat.len && pat[j].wildcard && !chars[i].continues {
			if pat[j].ch == `%` {
				percent = j
				percent_i = i
			} else {
				i = next_like_char(chars, i)
			}
			j++
		} else if j < pat.len && !pat[j].wildcard && pat[j].ch == chars[i].ch {
			i++
			j++
		} else if percent >= 0 {
			percent_i = next_like_char(chars, percent_i)
			i = percent_i
			j = percent + 1
		} else {
			return false
		}
	}

	// Only "%" can match the empty rest of the string.
	for j < pat.len && pat[j].wildcard && pat[j].ch == `%` {
		j++
	}

	return j == pat.len
}

// next_like_char returns the position after the whole character at i.
fn next_like_char(chars []LikeValueChar, i int) int {
	mut next := i + 1
	for next < chars.len && chars[next].continues {
		next++
	}

	return next
}

// character_like_predicate_part_2 is the remaining part of a
// <character like predicate>. A pattern or escape character that is not a
// <character value specification> needs F281. The left also needs F281 if it
// is not a column (if check_left). ILIKE is not in the standard (V302-01).
//
// ISO/IEC 9075-2:2023, 8.5, <like predicate>, Conformance Rules, 1
fn (mut p Parser) character_like_predicate_part_2(left RowValueConstructorPredicand, check_left bool) !CharacterLikePredicate {
	if check_left && !is_column_reference(left) {
		p.flag('F281')
	}
	not := p.accept(token_not)
	insensitive := p.peek() == token_operator_ilike
	if insensitive {
		p.flag(vsql_ilike)
		p.pos++
	} else {
		p.expect(token_like)!
	}
	pattern := p.character_value_expression()!
	if !is_character_value_specification(pattern) {
		p.flag('F281')
	}
	mut escape := ?&CharacterValueExpression(none)
	if p.accept(token_escape) {
		e := p.character_value_expression()!
		if !is_character_value_specification(e) {
			p.flag('F281')
		}
		escape = p.box[CharacterValueExpression](e)
	}

	return CharacterLikePredicate{left, pattern, escape, not, insensitive}
}
