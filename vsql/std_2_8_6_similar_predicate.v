module vsql

// ISO/IEC 9075-2:2023, 8.6, <similar predicate>
//
// This file contains SIMILAR TO, which compares a string with a regular
// expression.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.3.3.1, Regular expression syntaxes

// SimilarPredicate for "SIMILAR TO" and "NOT SIMILAR TO", with an optional
// "ESCAPE".
struct SimilarPredicate {
	left   RowValueConstructorPredicand
	right  CharacterValueExpression
	escape ?&CharacterValueExpression
	not    bool
}

// SimilarPredicatePart2 is the "SIMILAR TO <pattern>" (or "NOT SIMILAR TO")
// while the parser reads it, before it has the value on the left.
struct SimilarPredicatePart2 {
	right  CharacterValueExpression
	escape ?&CharacterValueExpression
	not    bool
}

// pstr uses locals, because -autofree does not free a call result in an
// interpolation, or the old value of "+=".
fn (e SimilarPredicate) pstr(params map[string]Value) string {
	left := e.left.pstr(params)
	not := if e.not { ' NOT' } else { '' }
	right := e.right.pstr(params)
	mut escape_text := ''
	if escape := e.escape {
		escape_text = escape.pstr(params)
	}
	escape_clause := if escape_text != '' { ' ESCAPE ' } else { '' }

	return '${left}${not} SIMILAR TO ${right}${escape_clause}${escape_text}'
}

// The value, the pattern and the escape character must be character strings.
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, Syntax Rules, 1
fn (e SimilarPredicate) compile(mut c Compiler) !BoundExpr {
	mut untyped_l := e.left.compile(mut c)!
	mut untyped_right := e.right.compile(mut c)!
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
	check_string_operands('SIMILAR TO', untyped_l, untyped_right)!
	if has_escape {
		check_string_operands('SIMILAR TO', untyped_l, untyped_escape)!
	}
	c.flag_lob_pattern(untyped_l, untyped_right)

	// Literals, because -autofree does not free a concatenation that is an
	// argument.
	op := if e.not && has_escape {
		'NOT SIMILAR TO ESCAPE'
	} else if e.not {
		'NOT SIMILAR TO'
	} else if has_escape {
		'SIMILAR TO ESCAPE'
	} else {
		'SIMILAR TO'
	}

	return bound_expr(op, new_type('BOOLEAN', 0, 0), like_args(untyped_l, untyped_right,
		untyped_escape, has_escape), e.not, eval_similar)
}

// eval_similar is SIMILAR TO. Its data is true for NOT SIMILAR TO. The args are
// the value, the pattern and the escape character (only if there is an
// ESCAPE).
fn eval_similar(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	not := e.data as bool
	left := e.args[0].eval(mut conn, data, params)!
	right := e.args[1].eval(mut conn, data, params)!

	// vsql checks the pattern and the escape character before a NULL
	// operand makes the result UNKNOWN. Thus, they are still an error
	// when the value is NULL. The format of the pattern depends on the
	// escape character, so vsql cannot check the pattern when the
	// escape character is NULL.
	//
	// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules,
	// 2 and 3
	mut escape := ?rune(none)
	mut escape_is_null := false
	if e.args.len == 3 {
		escape_value := e.args[2].eval(mut conn, data, params)!
		if escape_value.is_null {
			escape_is_null = true
		} else {
			escape = escape_character(escape_value)!
		}
	}

	mut pattern := RegularNode{}
	if !right.is_null && !escape_is_null {
		pattern = parse_similar_pattern(right.string_value(), escape)!
	}

	// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules,
	// 4.a and 4.b
	if left.is_null || right.is_null || escape_is_null {
		return new_unknown_value()
	}

	result := pattern.matches(left.string_value())

	// ISO/IEC 9075-2:2023, 8.6, <similar predicate>,Syntax Rules, 2
	if not {
		return new_boolean_value(!result)
	}

	return new_boolean_value(result)
}

enum RegularKind {
	character   // a single character
	any         // "_"
	percent     // "%"
	set         // "[...]"
	sequence    // factors that must match one after the other
	alternation // "|"
	repeat      // "*", "+", "?" or "{m,n}"
}

// RegularNode is one part of a parsed <regular expression>.
struct RegularNode {
	kind     RegularKind
	ch       rune
	children []RegularNode
	set      RegularSet
	// min and max are the number of times the child of a repeat must match. A
	// max of -1 has no limit.
	min int
	max int
}

// RegularSet is a <regular character set>, such as "[a-z]", "[^0-9]" or
// "[[:ALPHA:]^x]".
struct RegularSet {
	negated bool
	include []RegularRange
	exclude []RegularRange
}

// RegularRange is a <character enumeration>: one character (from and to are
// the same), a range of characters or a named class such as "ALPHA".
struct RegularRange {
	from  rune
	to    rune
	class string
}

// The characters that have a special meaning in a <regular expression>, if
// they are not an <escaped character>.
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, Syntax Rules, 5 and 6
const regular_special_characters = [`[`, `]`, `(`, `)`, `|`, `^`, `-`, `+`, `*`, `_`, `%`, `?`,
	`{`]

struct RegularParser {
	pattern []rune
	// escaped is true for each character of pattern that was an <escaped
	// character>, so it only stands for itself.
	escaped []bool
	escape  ?rune
	// unescaped_escape is true if the escape character is in pattern other
	// than in an <escaped character>.
	unescaped_escape bool
mut:
	pos int
	// has_class is true after the parser reads a
	// <regular character set identifier> (such as "[:ALPHA:]").
	has_class bool
}

// parse_similar_pattern parses the pattern of a SIMILAR TO, or returns a
// SQLSTATE 2201B error if it's not a valid <regular expression>. With an escape character, the escape character followed by a
// special character (or itself) is that character, see regular_special_characters.
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules, 2
fn parse_similar_pattern(pattern string, escape ?rune) !RegularNode {
	// The zero-length pattern only matches the zero-length string.
	//
	// ISO/IEC 9075-2:2023, 8.6, <similar predicate>,General Rules, 7.u
	if pattern == '' {
		return RegularNode{
			kind: .sequence
		}
	}

	if esc := escape {
		// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules, 3.c
		//
		// With ":" as the escape character, the ":]" of "[:ALPHA:]" becomes an
		// escaped "]". Thus, vsql finds the class when it parses the pattern as
		// if it had no escape character.
		if esc == `:` && regular_pattern_has_class(pattern) {
			return sqlstate_2200b()
		}
	}

	mut p := new_regular_parser(pattern, escape)
	node := p.parse_expression()!

	// For example, an unmatched ")".
	if p.pos < p.pattern.len {
		return sqlstate_2201b()
	}

	// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules, 3.b
	if esc := escape {
		if p.unescaped_escape && esc in regular_special_characters {
			return sqlstate_2200c()
		}
	}

	return node
}

// new_regular_parser finds the <escaped character>s in pattern: the escape
// character followed by one of regular_special_characters, or by itself.
fn new_regular_parser(pattern string, escape ?rune) RegularParser {
	runes := pattern.runes()
	mut chars := []rune{cap: runes.len}
	mut escaped := []bool{cap: runes.len}
	mut unescaped_escape := false
	mut i := 0
	for i < runes.len {
		if esc := escape {
			if runes[i] == esc {
				if i + 1 < runes.len && (runes[i + 1] in regular_special_characters
					|| runes[i + 1] == esc) {
					chars << runes[i + 1]
					escaped << true
					i += 2
					continue
				}
				unescaped_escape = true
			}
		}

		chars << runes[i]
		escaped << false
		i++
	}

	return RegularParser{
		pattern:          chars
		escaped:          escaped
		escape:           escape
		unescaped_escape: unescaped_escape
	}
}

// regular_pattern_has_class reports whether pattern is a valid <regular
// expression> (without an escape character) that has a <regular character set
// identifier>, such as "[:ALPHA:]".
fn regular_pattern_has_class(pattern string) bool {
	mut p := new_regular_parser(pattern, none)
	p.parse_expression() or { return false }

	return p.pos == p.pattern.len && p.has_class
}

// next_is reports whether the next character is ch, and not an <escaped
// character>.
fn (p RegularParser) next_is(ch rune) bool {
	return p.pos < p.pattern.len && !p.escaped[p.pos] && p.pattern[p.pos] == ch
}

fn (mut p RegularParser) expect(ch rune) ! {
	if p.next_is(ch) {
		p.pos++
		return
	}

	return sqlstate_2201b()
}

// <regular expression> ::= <regular term> | <regular expression> "|" <regular term>
fn (mut p RegularParser) parse_expression() !RegularNode {
	// A local, because -autofree leaks the array when the call fails (vlang/v#34160).
	first := p.parse_term()!
	mut terms := [first]
	for p.next_is(`|`) {
		p.pos++
		terms << p.parse_term()!
	}

	if terms.len == 1 {
		return terms[0]
	}

	return RegularNode{
		kind:     .alternation
		children: terms
	}
}

// <regular term> ::= <regular factor> | <regular term> <regular factor>
fn (mut p RegularParser) parse_term() !RegularNode {
	mut factors := []RegularNode{}
	for p.pos < p.pattern.len && !p.next_is(`|`) && !p.next_is(`)`) {
		factors << p.parse_factor()!
	}

	// A term must have at least one factor, so "a|" and "()" are not valid.
	if factors.len == 0 {
		return sqlstate_2201b()
	}

	if factors.len == 1 {
		return factors[0]
	}

	return RegularNode{
		kind:     .sequence
		children: factors
	}
}

// <regular factor> ::= <regular primary> [ "*" | "+" | "?" | <repeat factor> ]
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules, 7.b-7.d and 7.g
fn (mut p RegularParser) parse_factor() !RegularNode {
	primary := p.parse_primary()!

	if p.pos >= p.pattern.len || p.escaped[p.pos] {
		return primary
	}

	mut min, mut max := 0, 0
	match p.pattern[p.pos] {
		`*` {
			min, max = 0, -1
		}
		`+` {
			min, max = 1, -1
		}
		`?` {
			min, max = 0, 1
		}
		`{` {
			min, max = p.parse_repeat_factor()!
			return RegularNode{
				kind:     .repeat
				children: [primary]
				min:      min
				max:      max
			}
		}
		else {
			return primary
		}
	}

	p.pos++

	return RegularNode{
		kind:     .repeat
		children: [primary]
		min:      min
		max:      max
	}
}

// <repeat factor> ::= "{" <low value> [ "," [ <high value> ] ] "}"
//
// Without a comma, the high value is the low value. With a comma and no high
// value, there is no limit (-1), which is the same as the length of the
// string.
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules, 6
fn (mut p RegularParser) parse_repeat_factor() !(int, int) {
	p.expect(`{`)!
	low := p.parse_unsigned_integer()!
	mut high := low
	if p.next_is(`,`) {
		p.pos++
		high = if p.next_is(`}`) { -1 } else { p.parse_unsigned_integer()! }
	}
	p.expect(`}`)!

	// The low value must be positive, and the high value cannot be less than
	// the low value.
	//
	// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, Syntax Rules, 8
	if low < 1 || (high != -1 && high < low) {
		return sqlstate_2201b()
	}

	return low, high
}

// parse_unsigned_integer reads a <low value> or <high value>, which is only
// digits. Unlike an <unsigned integer> in other positions, it cannot contain
// an underscore.
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, Syntax Rules, 7
fn (mut p RegularParser) parse_unsigned_integer() !int {
	start := p.pos
	for p.pos < p.pattern.len && !p.escaped[p.pos] && p.pattern[p.pos] >= `0`
		&& p.pattern[p.pos] <= `9` {
		p.pos++
	}

	// Very large values are not valid, because an int cannot hold them.
	if p.pos == start || p.pos - start > 9 {
		return sqlstate_2201b()
	}

	return runes_string(p.pattern[start..p.pos]).int()
}

// <regular primary> ::= <character specifier> | "%" | <regular character set>
//   | "(" <regular expression> ")"
fn (mut p RegularParser) parse_primary() !RegularNode {
	if p.pos >= p.pattern.len {
		return sqlstate_2201b()
	}
	if p.escaped[p.pos] {
		return RegularNode{
			kind: .character
			ch:   p.parse_character_specifier()!
		}
	}

	match p.pattern[p.pos] {
		`%` {
			p.pos++
			return RegularNode{
				kind: .percent
			}
		}
		`_` {
			p.pos++
			return RegularNode{
				kind: .any
			}
		}
		`(` {
			p.pos++
			node := p.parse_expression()!
			p.expect(`)`)!
			return node
		}
		`[` {
			return RegularNode{
				kind: .set
				set:  p.parse_set()!
			}
		}
		else {
			return RegularNode{
				kind: .character
				ch:   p.parse_character_specifier()!
			}
		}
	}
}

// <character specifier> is an <escaped character>, or a character that is not
// the escape character and does not have a special meaning.
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, Syntax Rules, 5 and 6
fn (mut p RegularParser) parse_character_specifier() !rune {
	if p.pos >= p.pattern.len {
		return sqlstate_2201b()
	}
	ch := p.pattern[p.pos]
	is_escape := if esc := p.escape { ch == esc } else { false }
	if !p.escaped[p.pos] && (ch in regular_special_characters || is_escape) {
		return sqlstate_2201b()
	}
	p.pos++

	return ch
}

// <regular character set> ::= "[" <character enumeration>... "]"
//   | "[" "^" <character enumeration>... "]"
//   | "[" <character enumeration include>... "^" <character enumeration exclude>... "]"
fn (mut p RegularParser) parse_set() !RegularSet {
	p.expect(`[`)!

	mut negated := false
	if p.next_is(`^`) {
		p.pos++
		negated = true
	}

	include := p.parse_enumerations()!
	mut exclude := []RegularRange{}
	if !negated && p.next_is(`^`) {
		p.pos++
		exclude = p.parse_enumerations()!
	}

	p.expect(`]`)!

	return RegularSet{negated, include, exclude}
}

// parse_enumerations reads one or more <character enumeration>s.
fn (mut p RegularParser) parse_enumerations() ![]RegularRange {
	mut ranges := []RegularRange{}
	for p.pos < p.pattern.len && !p.next_is(`]`) && !p.next_is(`^`) {
		// "[:ALPHA:]" and the other named classes.
		//
		// ISO/IEC 9075-2:2023, 8.6, <similar predicate>,Syntax Rules, 3
		if p.next_is(`[`) {
			p.pos++
			p.expect(`:`)!
			start := p.pos
			for p.pos < p.pattern.len && !p.next_is(`:`) {
				p.pos++
			}
			class := runes_string(p.pattern[start..p.pos]).to_upper()
			p.expect(`:`)!
			p.expect(`]`)!

			if class !in ['ALPHA', 'UPPER', 'LOWER', 'DIGIT', 'ALNUM', 'SPACE', 'WHITESPACE'] {
				return sqlstate_2201b()
			}

			p.has_class = true
			ranges << RegularRange{
				class: class
			}
			continue
		}

		from := p.parse_character_specifier()!
		mut to := from
		if p.next_is(`-`) {
			p.pos++
			to = p.parse_character_specifier()!
		}

		ranges << RegularRange{
			from: from
			to:   to
		}
	}

	if ranges.len == 0 {
		return sqlstate_2201b()
	}

	return ranges
}

// matches reports whether a string in the regular language of the pattern is
// equal to s. The collation has PAD SPACE, so trailing spaces in the two
// strings are not important. s can be equal to a string of the language that
// has fewer or more trailing spaces. Thus, vsql removes the trailing spaces
// from s first, and ends() lets the end of s mean any number of spaces. This is
// not the same as a LIKE, which has NO PAD.
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules, 8
fn (n RegularNode) matches(s string) bool {
	chars := s.trim_right(' ').runes()
	mut start := []bool{len: chars.len + 1}
	start[0] = true

	// A local, because -autofree does not free an indexed call result.
	ends := n.ends(chars, start)
	return ends[chars.len]
}

// ends returns all of the positions in s where a match of this node can end.
// The match starts at one of the positions in starts. ends keeps all of
// the possible positions (and does not try each choice and backtrack). Thus,
// the time increases only with the length of the string and the pattern.
//
// The last position means the end of s with any number of spaces after it, so
// a character that matches a space can stay there. It is one position, because
// the things that can come after one of those spaces can come after each of
// them. Thus, "a {1000}" does not need a try with 1000 spaces.
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules, 7
//
// It is manualfree, because -autofree does not free an array that an
// assignment replaces. An array that it moves is a clone, because -autofree
// clones it anyway. It does not copy a node (such as in "for child in
// n.children"), because a copy is not freed here.
@[manualfree]
fn (n RegularNode) ends(s []rune, starts []bool) []bool {
	mut ends := []bool{len: starts.len}

	match n.kind {
		.character, .any, .set {
			for i in 0 .. s.len {
				if starts[i] && n.matches_character(s[i]) {
					ends[i + 1] = true
				}
			}
			if starts[s.len] && n.matches_character(` `) {
				ends[s.len] = true
			}
		}
		.percent {
			for i in 0 .. starts.len {
				if starts[i] {
					for j in i .. ends.len {
						ends[j] = true
					}
					break
				}
			}
		}
		.sequence {
			free_bools(mut ends)
			ends = starts.clone()
			for i in 0 .. n.children.len {
				mut next := n.children[i].ends(s, ends)
				free_bools(mut ends)
				ends = next.clone()
				free_bools(mut next)
			}
		}
		.alternation {
			for i in 0 .. n.children.len {
				mut child_ends := n.children[i].ends(s, starts)
				for j in 0 .. ends.len {
					ends[j] = ends[j] || child_ends[j]
				}
				free_bools(mut child_ends)
			}
		}
		.repeat {
			mut current := starts.clone()
			for _ in 0 .. n.min {
				mut next := n.children[0].ends(s, current)
				if next == current {
					// Every further repeat would give the same result.
					free_bools(mut next)
					break
				}
				free_bools(mut current)
				current = next.clone()
				free_bools(mut next)
			}

			free_bools(mut ends)
			ends = current.clone()
			mut repeats := n.min
			for n.max == -1 || repeats < n.max {
				mut next := n.children[0].ends(s, current)
				if next == current || !next.any(it) {
					free_bools(mut next)
					break
				}
				free_bools(mut current)
				current = next.clone()
				free_bools(mut next)
				repeats++

				for i in 0 .. ends.len {
					ends[i] = ends[i] || current[i]
				}
			}
			free_bools(mut current)
		}
	}

	return ends
}

// free_bools frees the array of RegularNode.ends.
fn free_bools(mut a []bool) {
	$if autofree {
		$if !vsql_arena ? {
			unsafe { a.free() }
		}
	}
}

// matches_character reports whether ch is in the regular language of a "_", a
// <character specifier> or a <regular character set>.
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules, 7.e, 7.i-7.l
fn (n RegularNode) matches_character(ch rune) bool {
	return match n.kind {
		.character {
			ch == n.ch
		}
		.any {
			true
		}
		.set {
			if n.set.negated {
				!ranges_contain(n.set.include, ch)
			} else {
				ranges_contain(n.set.include, ch) && !ranges_contain(n.set.exclude, ch)
			}
		}
		else {
			false
		}
	}
}

// ranges_contain reports whether ch is in any of the <character enumeration>s.
// A range is of code points, which is the order of the default collation.
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules, 5
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, General Rules, 7.m-7.s
fn ranges_contain(ranges []RegularRange, ch rune) bool {
	for r in ranges {
		in_range := match r.class {
			'' { ch >= r.from && ch <= r.to }
			'ALPHA' { (ch >= `a` && ch <= `z`) || (ch >= `A` && ch <= `Z`) }
			'UPPER' { ch >= `A` && ch <= `Z` }
			'LOWER' { ch >= `a` && ch <= `z` }
			'DIGIT' { ch >= `0` && ch <= `9` }
			'ALNUM' {
				(ch >= `a` && ch <= `z`) || (ch >= `A` && ch <= `Z`) || (ch >= `0` && ch <= `9`)
			}
			'SPACE' { ch == ` ` }
			// White space is defined in 3.1.6.
			'WHITESPACE' { is_white_space(ch) }
			else { false }
		}

		if in_range {
			return true
		}
	}

	return false
}

// is_white_space is the definition of "white space" in 3.1.6.
fn is_white_space(ch rune) bool {
	return (ch >= 0x09 && ch <= 0x0D) || ch == 0x20 || ch == 0x85 || ch == 0xA0
		|| ch == 0x1680 || ch == 0x180E || (ch >= 0x2000 && ch <= 0x200A) || ch == 0x2028 || ch == 0x2029
		|| ch == 0x202F || ch == 0x205F || ch == 0x3000
}

// similar_predicate_part_2 is the rest of a <similar predicate>, which is
// flagged with T141.
//
// ISO/IEC 9075-2:2023, 8.6, <similar predicate>, Conformance Rules, 1
fn (mut p Parser) similar_predicate_part_2(left RowValueConstructorPredicand) !SimilarPredicate {
	p.flag('T141')
	not := p.accept(token_not)
	p.expect(token_similar)!
	p.expect(token_to)!
	pattern := p.character_value_expression()!
	mut escape := ?&CharacterValueExpression(none)
	if p.accept(token_escape) {
		escape_node := p.character_value_expression()!
		escape = p.box[CharacterValueExpression](escape_node)
	}

	return SimilarPredicate{left, pattern, escape, not}
}
