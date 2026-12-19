module vsql

import strings

// ISO/IEC 9075-2:2023, 9.28, XQuery regular expression matching
//
// This file contains the XQuery regular expressions. The like_regex predicate
// of an SQL/JSON path (Feature T837) uses them. The syntax is the syntax of the
// regular expressions of XML Schema, with the changes of fn:matches in XQuery
// and XPath Functions and Operators 3.1:
//
// - "^" and "$" match at the start and the end of the string (or of a line,
//   with the "m" flag).
// - A group can be a non-capturing group, such as "(?:ab)".
// - A back-reference, such as "\1", matches the same characters as a group.
// - A quantifier can be reluctant, such as "a*?". This does not change whether
//   a string matches.
// - The flags "s", "m", "i", "x" and "q" change how the pattern matches.
//
// The line boundaries are the line boundaries of Unicode Technical Standard
// #18 (RL1.6). These are the line terminators:
//
// - line feed, vertical tab, form feed and carriage return
// - next line (U+0085), line separator (U+2028) and paragraph separator
//   (U+2029)
// - a carriage return followed by a line feed
//
// vsql only finds whether a string has a match. It does not find the positions
// of the matches (the match vectors).

// XqueryFlags is an XQuery option flag:
//
// - dot_all ("s") lets "." match a line terminator.
// - multi_line ("m") lets "^" and "$" match at the start and the end of each
//   line.
// - ignore_case ("i") lets a character match its upper case and lower case
//   forms.
// - extended ("x") removes the white space from the pattern, but not from a
//   character class expression.
// - literal ("q") makes each character of the pattern match only itself. The
//   "m", "s" and "x" flags then have no effect.
struct XqueryFlags {
	dot_all     bool
	multi_line  bool
	ignore_case bool
	extended    bool
	literal     bool
}

// parse_xquery_flags returns the flags of the string, or an error if the
// string is not an XQuery option flag. Each character must be "s", "m", "i",
// "x" or "q". A character can be in the string more than one time. The caller
// decides the SQLSTATE of the error.
fn parse_xquery_flags(flags string) !XqueryFlags {
	for c in flags.runes() {
		if c !in [`s`, `m`, `i`, `x`, `q`] {
			return error('invalid XQuery option flag "${c}"')
		}
	}

	return XqueryFlags{
		dot_all:     flags.contains('s')
		multi_line:  flags.contains('m')
		ignore_case: flags.contains('i')
		extended:    flags.contains('x')
		literal:     flags.contains('q')
	}
}

// XqueryKind is the kind of an XqueryNode.
enum XqueryKind {
	sequence       // args[0] args[1] ..., which can be empty
	alternation    // args[0] | args[1] | ...
	chars          // a character of set
	any            // .
	white_space    // \s, which can match two characters (a carriage return and a line feed)
	line_start     // ^
	line_end       // $
	repeat         // args[0]{min,max}, where max is -1 if there is no limit
	group          // (args[0]), where group is the number of the group, or 0 for (?:args[0])
	back_reference // \group
}

// XqueryNode is one part of a parsed XQuery regular expression.
struct XqueryNode {
	kind  XqueryKind
	set   XqueryCharSet
	args  []XqueryNode
	min   int
	max   int
	group int
}

// XqueryCharSet is a set of characters: a character class expression (such as
// "[a-z]", "[^a]" or "[a-z-[aeiou]]"), an escape (such as "\d") or one
// character. A character is in the set if it is in one of the items (or in
// none of them, if negated is true), and it is not in the set of minus.
struct XqueryCharSet {
	negated bool
	items   []XqueryCharItem
	minus   []XqueryCharSet
}

// XqueryCharItem is a range of characters (such as "a-z"), or an escape that
// is a set of characters (such as "\p{Lu}" or "\S"). A character is in the item
// if it is in one of the ranges or in one of the General Categories (where bit
// n is unicode_general_categories[n]). negated is true for an escape such as
// "\P{Lu}", which is each character that is not in the item.
struct XqueryCharItem {
	negated    bool
	ranges     []XqueryRange
	categories u32
}

// XqueryRange is the characters from "from" to "to" (both included).
struct XqueryRange {
	from rune
	to   rune
}

// XqueryRegex is a parsed XQuery regular expression and its flags. groups is
// the number of capturing groups. back_references is true if the pattern has
// a back-reference, which means that the matcher must keep the positions of
// the groups.
struct XqueryRegex {
	root            XqueryNode
	flags           XqueryFlags
	groups          int
	back_references bool
}

// xquery_line_terminators is the characters that end a line (RL1.6).
const xquery_line_terminators = [`\n`, `\v`, `\f`, `\r`, rune(0x85), rune(0x2028), rune(0x2029)]

// xquery_escapes is the characters that can be after "\" to match the
// character itself (a <SingleCharEsc>, other than "\n", "\r" and "\t").
const xquery_escapes = [`\\`, `|`, `.`, `?`, `*`, `+`, `(`, `)`, `{`, `}`, `-`, `[`, `]`, `^`,
	`$`]

// xquery_class_escapes is the characters that can be after "\" for a set of
// characters (a <charClassEsc>).
const xquery_class_escapes = [`s`, `S`, `d`, `D`, `w`, `W`, `i`, `I`, `c`, `C`, `p`, `P`]

// xquery_name_start_ranges is the characters of "\i": the NameStartChar of XML
// 1.0 (fifth edition).
const xquery_name_start_ranges = [XqueryRange{`:`, `:`}, XqueryRange{`A`, `Z`}, XqueryRange{`_`, `_`},
	XqueryRange{`a`, `z`}, XqueryRange{0xc0, 0xd6}, XqueryRange{0xd8, 0xf6}, XqueryRange{0xf8, 0x2ff},
	XqueryRange{0x370, 0x37d}, XqueryRange{0x37f, 0x1fff}, XqueryRange{0x200c, 0x200d},
	XqueryRange{0x2070, 0x218f}, XqueryRange{0x2c00, 0x2fef}, XqueryRange{0x3001, 0xd7ff},
	XqueryRange{0xf900, 0xfdcf}, XqueryRange{0xfdf0, 0xfffd}, XqueryRange{0x10000, 0xeffff}]

// xquery_name_ranges is the characters of "\c" that are not in "\i": the
// NameChar of XML 1.0 (fifth edition).
const xquery_name_ranges = [XqueryRange{`-`, `.`}, XqueryRange{`0`, `9`}, XqueryRange{0xb7, 0xb7},
	XqueryRange{0x300, 0x36f}, XqueryRange{0x203f, 0x2040}]

// XqueryParser reads an XQuery regular expression. closed has an item for each
// capturing group, which is true when the group has its ")".
struct XqueryParser {
	chars []rune
mut:
	pos             int
	closed          []bool
	back_references bool
}

// parse_xquery_regex parses the pattern, or returns an error if it is not an
// XQuery regular expression. With the "q" flag, each character of the pattern
// is a character to match. With the "x" flag, the white space that is not in
// a character class expression is removed before the pattern is parsed. The
// caller decides the SQLSTATE of the error.
fn parse_xquery_regex(pattern string, flags XqueryFlags) !XqueryRegex {
	if flags.literal {
		mut args := []XqueryNode{}
		for c in pattern.runes() {
			args << xquery_char(c)
		}
		return XqueryRegex{
			root:  XqueryNode{
				kind: .sequence
				args: args
			}
			flags: flags
		}
	}

	mut p := XqueryParser{
		chars: if flags.extended {
			xquery_remove_white_space(pattern.runes())
		} else {
			pattern.runes()
		}
	}
	root := p.expression()!
	if p.pos < p.chars.len {
		return error('unexpected ")"')
	}

	return XqueryRegex{
		root:            root
		flags:           flags
		groups:          p.closed.len
		back_references: p.back_references
	}
}

// xquery_remove_white_space removes the white space (tab, line feed, carriage
// return and space) that is not in a character class expression, for the "x"
// flag. The character after a "\" is not the start or the end of a character
// class expression.
fn xquery_remove_white_space(chars []rune) []rune {
	mut result := []rune{}
	mut depth := 0
	mut escaped := false
	for c in chars {
		if depth == 0 && c in [`\t`, `\n`, `\r`, ` `] {
			continue
		}
		if !escaped {
			if c == `[` {
				depth++
			} else if c == `]` && depth > 0 {
				depth--
			}
		}
		escaped = !escaped && c == `\\`
		result << c
	}

	return result
}

// xquery_char is the node that matches the character c.
fn xquery_char(c rune) XqueryNode {
	return XqueryNode{
		kind: .chars
		set:  XqueryCharSet{
			items: [XqueryCharItem{
				ranges: [XqueryRange{c, c}]
			}]
		}
	}
}

// next_is reports whether the next character is c.
fn (p XqueryParser) next_is(c rune) bool {
	return p.pos < p.chars.len && p.chars[p.pos] == c
}

// next_is_digit reports whether the next character is a digit.
fn (p XqueryParser) next_is_digit() bool {
	return p.pos < p.chars.len && p.chars[p.pos] >= `0` && p.chars[p.pos] <= `9`
}

// expression is a <regExp>: one or more branches, separated by "|".
fn (mut p XqueryParser) expression() !XqueryNode {
	first := p.branch()!
	// Not an array of one branch, because -autofree does not free the array
	// when the result is its element.
	if !p.next_is(`|`) {
		return first
	}
	mut branches := [first]
	for p.next_is(`|`) {
		p.pos++
		branches << p.branch()!
	}

	return XqueryNode{
		kind: .alternation
		args: branches
	}
}

// branch is a <branch>: zero or more pieces.
fn (mut p XqueryParser) branch() !XqueryNode {
	mut pieces := []XqueryNode{}
	for p.pos < p.chars.len && p.chars[p.pos] !in [`|`, `)`] {
		pieces << p.piece()!
	}

	return XqueryNode{
		kind: .sequence
		args: pieces
	}
}

// piece is a <piece>: an atom with an optional quantifier. A "?" after the
// quantifier makes it reluctant, which does not change whether a string
// matches.
fn (mut p XqueryParser) piece() !XqueryNode {
	atom := p.atom()!
	if p.pos >= p.chars.len {
		return atom
	}

	mut min, mut max := 0, -1
	match p.chars[p.pos] {
		`?` {
			max = 1
			p.pos++
		}
		`*` {
			p.pos++
		}
		`+` {
			min = 1
			p.pos++
		}
		`{` {
			min, max = p.quantity()!
		}
		else {
			return atom
		}
	}
	if p.next_is(`?`) {
		p.pos++
	}

	return XqueryNode{
		kind: .repeat
		args: [atom]
		min:  min
		max:  max
	}
}

// quantity is a <quantity> in "{" and "}": "{n}", "{n,}" or "{n,m}", where n
// must not be more than m. The parser stops after the "}".
fn (mut p XqueryParser) quantity() !(int, int) {
	p.pos++
	min := p.number()!
	mut max := min
	if p.next_is(`,`) {
		p.pos++
		max = if p.next_is(`}`) { -1 } else { p.number()! }
	}
	if !p.next_is(`}`) {
		return error('expected "}"')
	}
	p.pos++
	if max >= 0 && max < min {
		return error('${min} is more than ${max} in a quantifier')
	}

	return min, max
}

// xquery_max_count is the limit of a number in a quantifier. A larger number
// has the same effect, because no string is that long.
const xquery_max_count = 1 << 30

// number is a <QuantExact>: one or more digits. The value stops at
// xquery_max_count.
fn (mut p XqueryParser) number() !int {
	if !p.next_is_digit() {
		return error('expected a number in a quantifier')
	}

	mut n := 0
	for p.next_is_digit() {
		n = n * 10 + int(p.chars[p.pos] - `0`)
		if n > xquery_max_count {
			n = xquery_max_count
		}
		p.pos++
	}

	return n
}

// atom is an <atom>: a character, ".", "^", "$", an escape, a character class
// expression or a group.
fn (mut p XqueryParser) atom() !XqueryNode {
	c := p.chars[p.pos]
	p.pos++
	match c {
		`.` {
			return XqueryNode{
				kind: .any
			}
		}
		`^` {
			return XqueryNode{
				kind: .line_start
			}
		}
		`$` {
			return XqueryNode{
				kind: .line_end
			}
		}
		`[` {
			p.pos--
			return XqueryNode{
				kind: .chars
				set:  p.class_expression()!
			}
		}
		`(` {
			return p.group()!
		}
		`\\` {
			return p.escape()!
		}
		`?`, `*`, `+`, `{`, `}`, `]` {
			return error('unexpected "${c}"')
		}
		else {
			return xquery_char(c)
		}
	}
}

// group is a capturing group, such as "(ab)", or a non-capturing group, such
// as "(?:ab)". The parser has read the "(".
fn (mut p XqueryParser) group() !XqueryNode {
	mut group := 0
	if p.next_is(`?`) {
		p.pos++
		if !p.next_is(`:`) {
			return error('expected ":" after "(?"')
		}
		p.pos++
	} else {
		p.closed << false
		group = p.closed.len
	}

	inner := p.expression()!
	if !p.next_is(`)`) {
		return error('expected ")"')
	}
	p.pos++
	if group > 0 {
		p.closed[group - 1] = true
	}

	return XqueryNode{
		kind:  .group
		args:  [inner]
		group: group
	}
}

// escape is an escape that is not in a character class expression: a
// <SingleCharEsc> (such as "\n" or "\."), a <charClassEsc> (such as "\d") or a
// back-reference (such as "\1"). The parser has read the "\".
fn (mut p XqueryParser) escape() !XqueryNode {
	if p.pos >= p.chars.len {
		return error('"\\" at the end')
	}

	c := p.chars[p.pos]
	p.pos++
	if c == `s` {
		return XqueryNode{
			kind: .white_space
		}
	}
	if c in xquery_class_escapes {
		// A local, because -autofree makes the list before the call, and does
		// not free it when the call fails.
		item := p.class_escape(c)!
		return XqueryNode{
			kind: .chars
			set:  XqueryCharSet{
				items: [item]
			}
		}
	}
	if c >= `1` && c <= `9` {
		return p.back_reference(int(c - `0`))!
	}

	return xquery_char(xquery_single_char_escape(c)!)
}

// back_reference is the back-reference to group n. The longest number that is
// a group is the number of the group. Thus, if there are fewer than 12 groups,
// "\12" is group 1 and "2". The group must have its ")" before the
// back-reference.
fn (mut p XqueryParser) back_reference(first int) !XqueryNode {
	mut n := first
	for p.next_is_digit() {
		next := n * 10 + int(p.chars[p.pos] - `0`)
		if next > p.closed.len || !p.closed[next - 1] {
			break
		}
		n = next
		p.pos++
	}
	if n > p.closed.len || !p.closed[n - 1] {
		return error('back-reference to group ${n} that is not before it')
	}
	p.back_references = true

	return XqueryNode{
		kind:  .back_reference
		group: n
	}
}

// xquery_single_char_escape is the character of a <SingleCharEsc>, such as
// "\n" or "\.". The "\" is before c.
fn xquery_single_char_escape(c rune) !rune {
	return match c {
		`n` {
			`\n`
		}
		`r` {
			`\r`
		}
		`t` {
			`\t`
		}
		else {
			if c !in xquery_escapes {
				return error('invalid escape "\\${c}"')
			}
			c
		}
	}
}

// class_escape is a <charClassEsc> that is a set of characters:
//
// - "\s" is space, tab and each line terminator. Outside of a character class
//   expression, "\s" can also match a carriage return followed by a line feed
//   (see XqueryKind).
// - "\d" is the General Category Nd.
// - "\w" is each character that is not in the General Categories P, Z and C.
// - "\i" and "\c" are the characters that can start a name and that can be
//   in a name.
// - "\p{X}" is the General Category or block X.
//
// An upper case letter, such as "\S" or "\P{X}", is each other character.
//
// ISO/IEC 9075-2:2023, 9.28, General Rules, 9.a
fn (mut p XqueryParser) class_escape(c rune) !XqueryCharItem {
	negated := c >= `A` && c <= `Z`
	match c {
		`s`, `S` {
			// The capacity is for all of the ranges, because -autofree does not
			// free the buffer that an array outgrows.
			mut ranges := []XqueryRange{cap: 2 + xquery_line_terminators.len}
			ranges << XqueryRange{` `, ` `}
			ranges << XqueryRange{`\t`, `\t`}
			for t in xquery_line_terminators {
				ranges << XqueryRange{t, t}
			}
			return XqueryCharItem{
				negated: negated
				ranges:  ranges
			}
		}
		`d`, `D` {
			return XqueryCharItem{
				negated:    negated
				categories: xquery_categories('Nd')
			}
		}
		`w`, `W` {
			return XqueryCharItem{
				negated:    !negated
				categories: xquery_categories('P') | xquery_categories('Z') | xquery_categories('C')
			}
		}
		`i`, `I` {
			return XqueryCharItem{
				negated: negated
				ranges:  xquery_name_start_ranges
			}
		}
		`c`, `C` {
			mut ranges := xquery_name_start_ranges.clone()
			ranges << xquery_name_ranges
			return XqueryCharItem{
				negated: negated
				ranges:  ranges
			}
		}
		else {
			return p.category_escape(negated)!
		}
	}
}

// category_escape is "\p{X}" or "\P{X}", where X is a General Category (such
// as "Lu", or "L" for each category that starts with "L") or a block (such as
// "IsBasicLatin"). The name of a block is the name in the Unicode Character
// Database without its spaces. Case, spaces, "-" and "_" are not important in
// the name of a block, so "IsLatin-1Supplement" and "Islatin1supplement" are
// the same. The parser has read the "\p" or "\P".
fn (mut p XqueryParser) category_escape(negated bool) !XqueryCharItem {
	if !p.next_is(`{`) {
		return error('expected "{" after "\\p"')
	}
	start := p.pos + 1
	for p.pos < p.chars.len && p.chars[p.pos] != `}` {
		p.pos++
	}
	if p.pos >= p.chars.len {
		return error('expected "}"')
	}
	name := runes_string(p.chars[start..p.pos])
	p.pos++

	if name.starts_with('Is') {
		loose := xquery_loose_block_name(name[2..])
		for i, block in unicode_block_names {
			// A local, because -autofree does not free a call result that is
			// an operand.
			block_name := xquery_loose_block_name(block)
			if block_name == loose {
				r := unicode_block_ranges[i]
				return XqueryCharItem{
					negated: negated
					ranges:  [XqueryRange{rune(r >> 21), rune(r & 0x1fffff)}]
				}
			}
		}
		return error('unknown block "${name}"')
	}

	categories := xquery_categories(name)
	if categories == 0 || name == 'Cs' {
		return error('unknown category "${name}"')
	}

	return XqueryCharItem{
		negated:    negated
		categories: categories
	}
}

// xquery_loose_block_name is the name of a block without case, white space,
// "-" and "_".
fn xquery_loose_block_name(name string) string {
	// A builder, because -autofree does not free the array literal of a
	// replace_each.
	lower := name.to_lower()
	mut sb := strings.new_builder(lower.len)
	for c in lower {
		if c != ` ` && c != `-` && c != `_` {
			sb.write_u8(c)
		}
	}

	return builder_string(mut sb)
}

// xquery_categories is a bit for each General Category that has the name (such
// as "Lu"), or that starts with the name if it is one letter (such as "L"). It
// is 0 if there is no such category.
fn xquery_categories(name string) u32 {
	mut categories := u32(0)
	for i, category in unicode_general_categories {
		if category == name || (name.len == 1 && category.starts_with(name)) {
			categories |= u32(1) << i
		}
	}

	return categories
}

// class_expression is a <charClassExpr>, such as "[a-z]", "[^a]" or
// "[a-z-[aeiou]]". A "-" is a character only at the start or the end of the
// group. The parser is at the "[".
fn (mut p XqueryParser) class_expression() !XqueryCharSet {
	p.pos++
	negated := p.next_is(`^`)
	if negated {
		p.pos++
	}

	mut items := []XqueryCharItem{}
	for p.pos < p.chars.len {
		c := p.chars[p.pos]
		if c == `]` && items.len > 0 {
			p.pos++
			return XqueryCharSet{
				negated: negated
				items:   items
			}
		}
		if c == `-` && items.len > 0 && p.pos + 1 < p.chars.len && p.chars[p.pos + 1] == `[` {
			p.pos++
			minus := p.class_expression()!
			if !p.next_is(`]`) {
				return error('expected "]" after a subtraction')
			}
			p.pos++
			return XqueryCharSet{
				negated: negated
				items:   items
				minus:   [minus]
			}
		}
		if c in [`[`, `]`] {
			return error('unexpected "${c}" in a character class expression')
		}
		if c == `\\` && p.pos + 1 < p.chars.len && p.chars[p.pos + 1] in xquery_class_escapes {
			p.pos += 2
			items << p.class_escape(p.chars[p.pos - 1])!
			continue
		}

		from := p.class_char(items.len == 0)!
		mut to := from
		if p.next_is(`-`) && p.pos + 1 < p.chars.len && p.chars[p.pos + 1] !in [`]`, `[`] {
			p.pos++
			to = p.class_char(false)!
			if to < from {
				return error('invalid range "${from}-${to}"')
			}
		}
		items << XqueryCharItem{
			ranges: [XqueryRange{from, to}]
		}
	}

	return error('expected "]"')
}

// class_char is a character in a character class expression: a <SingleCharEsc>
// or another character. A "-" is a character only at the start (first is
// true) or before the "]".
fn (mut p XqueryParser) class_char(first bool) !rune {
	c := p.chars[p.pos]
	p.pos++
	if c == `\\` {
		if p.pos >= p.chars.len {
			return error('"\\" at the end')
		}
		p.pos++
		return xquery_single_char_escape(p.chars[p.pos - 1])!
	}
	if c == `-` && !first && !p.next_is(`]`) {
		return error('"-" must be escaped in a character class expression')
	}

	return c
}

// XqueryState is a position in the string after part of a match. groups is
// the start and the end of each capturing group (-1 if the group did not
// match), or empty if the pattern has no back-reference.
struct XqueryState {
	pos    int
	groups []int
}

fn (s XqueryState) key() string {
	if s.groups.len == 0 {
		return s.pos.str()
	}

	// A builder, because -autofree does not free the strings that the str()
	// of an array makes in an interpolation.
	mut sb := strings.new_builder(16)
	sb.write_decimal(s.pos)
	for group in s.groups {
		sb.write_u8(` `)
		sb.write_decimal(group)
	}

	return builder_string(mut sb)
}

// xquery_add adds the state to states if it is not in seen, and reports
// whether it was added.
fn xquery_add(mut states []XqueryState, mut seen map[string]bool, state XqueryState) bool {
	key := state.key()
	if key in seen {
		return false
	}
	seen[key] = true
	states << state

	return true
}

// XqueryMatcher matches a pattern with the characters of a string.
struct XqueryMatcher {
	chars []rune
	flags XqueryFlags
	track bool
}

// matches reports whether the string has a match of the regular expression at
// any position, as fn:matches does.
//
// ISO/IEC 9075-2:2023, 9.28, General Rules, 9
fn (r XqueryRegex) matches(s string) bool {
	m := XqueryMatcher{
		chars: s.runes()
		flags: r.flags
		track: r.back_references
	}
	mut starts := []XqueryState{}
	for pos in 0 .. m.chars.len + 1 {
		starts << XqueryState{
			pos:    pos
			groups: if r.back_references { []int{len: 2 * r.groups, init: -1} } else { []int{} }
		}
	}

	return m.ends(r.root, starts).len > 0
}

// ends returns each state after a match of the node that starts at one of the
// states. It keeps all of the possible states (and does not try each choice
// and backtrack). Without back-references, a state is only a position. Thus,
// the time increases only with the length of the string and the pattern.
fn (m XqueryMatcher) ends(n XqueryNode, states []XqueryState) []XqueryState {
	mut out := []XqueryState{}
	mut seen := map[string]bool{}
	match n.kind {
		.sequence {
			return m.sequence_ends(n.args, 0, states)
		}
		.alternation {
			for arg in n.args {
				// A local, because -autofree does not free a call result
				// that a for loop reads.
				arg_ends := m.ends(arg, states)
				for state in arg_ends {
					xquery_add(mut out, mut seen, state)
				}
			}
		}
		.chars {
			for state in states {
				if state.pos < m.chars.len && m.set_contains(n.set, m.chars[state.pos]) {
					out << XqueryState{state.pos + 1, state.groups}
				}
			}
		}
		.any {
			for state in states {
				if state.pos < m.chars.len
					&& (m.flags.dot_all || m.chars[state.pos] !in xquery_line_terminators) {
					out << XqueryState{state.pos + 1, state.groups}
				}
			}
		}
		.white_space {
			for state in states {
				if state.pos >= m.chars.len {
					continue
				}
				c := m.chars[state.pos]
				if c in [` `, `\t`] || c in xquery_line_terminators {
					xquery_add(mut out, mut seen, XqueryState{state.pos + 1, state.groups})
				}
				if c == `\r` && state.pos + 1 < m.chars.len && m.chars[state.pos + 1] == `\n` {
					xquery_add(mut out, mut seen, XqueryState{state.pos + 2, state.groups})
				}
			}
		}
		.line_start {
			for state in states {
				if m.is_line_start(state.pos) {
					out << state
				}
			}
		}
		.line_end {
			for state in states {
				if m.is_line_end(state.pos) {
					out << state
				}
			}
		}
		.repeat {
			return m.repeat(n, states)
		}
		.group {
			if n.group == 0 || !m.track {
				return m.ends(n.args[0], states)
			}
			for state in states {
				group_ends := m.ends(n.args[0], [state])
				for end in group_ends {
					mut groups := end.groups.clone()
					groups[2 * n.group - 2] = state.pos
					groups[2 * n.group - 1] = end.pos
					xquery_add(mut out, mut seen, XqueryState{end.pos, groups})
				}
			}
		}
		.back_reference {
			for state in states {
				start := state.groups[2 * n.group - 2]
				length := state.groups[2 * n.group - 1] - start
				if start < 0 {
					// A group that did not match matches the empty string.
					out << state
				} else if m.same_chars(start, state.pos, length) {
					out << XqueryState{state.pos + length, state.groups}
				}
			}
		}
	}

	return out
}

// repeat returns the states after min to max matches of args[0] (or any
// number of matches more than min, if max is -1). After min matches, a state
// that it already has does not need to repeat again. The matches after that
// state are already in the result.
fn (m XqueryMatcher) repeat(n XqueryNode, states []XqueryState) []XqueryState {
	mut current := states.clone()
	mut count := 0
	for count < n.min {
		next := m.ends(n.args[0], current)
		count++
		if xquery_same_states(next, current) {
			// The next matches can only find these states again.
			break
		}
		current = next.clone()
	}

	mut out := []XqueryState{}
	mut seen := map[string]bool{}
	for state in current {
		xquery_add(mut out, mut seen, state)
	}
	mut next := out.clone()
	for next.len > 0 && (n.max < 0 || count < n.max) {
		ends := m.ends(n.args[0], next)
		count++
		next = []
		for state in ends {
			if xquery_add(mut out, mut seen, state) {
				next << state
			}
		}
	}

	return out
}

// sequence_ends returns each state after a match of the args from i, in
// order (see ends). It is recursive, because -autofree does not free an
// array that an assignment replaces.
fn (m XqueryMatcher) sequence_ends(args []XqueryNode, i int, states []XqueryState) []XqueryState {
	if i == args.len {
		return states.clone()
	}
	next := m.ends(args[i], states)
	return m.sequence_ends(args, i + 1, next)
}

// xquery_same_states reports whether a and b have the same states. Each state
// is only one time in a list.
fn xquery_same_states(a []XqueryState, b []XqueryState) bool {
	if a.len != b.len {
		return false
	}
	mut keys := map[string]bool{}
	for state in b {
		keys[state.key()] = true
	}
	for state in a {
		if state.key() !in keys {
			return false
		}
	}

	return true
}

// is_line_start reports whether "^" matches at pos: at the start of the
// string, or after a line terminator with the "m" flag. A carriage return
// followed by a line feed is one line terminator, so "^" does not match
// between them.
fn (m XqueryMatcher) is_line_start(pos int) bool {
	if pos == 0 {
		return true
	}
	if !m.flags.multi_line || m.chars[pos - 1] !in xquery_line_terminators {
		return false
	}

	return !(m.chars[pos - 1] == `\r` && pos < m.chars.len && m.chars[pos] == `\n`)
}

// is_line_end reports whether "$" matches at pos: at the end of the string, or
// before a line terminator with the "m" flag.
fn (m XqueryMatcher) is_line_end(pos int) bool {
	if pos == m.chars.len {
		return true
	}
	if !m.flags.multi_line || m.chars[pos] !in xquery_line_terminators {
		return false
	}

	return !(m.chars[pos] == `\n` && pos > 0 && m.chars[pos - 1] == `\r`)
}

// same_chars reports whether the len characters at pos are the same as the len
// characters at start (as a back-reference). With the "i" flag, an upper case
// and a lower case letter are the same.
fn (m XqueryMatcher) same_chars(start int, pos int, length int) bool {
	if pos + length > m.chars.len {
		return false
	}
	for i in 0 .. length {
		a := m.chars[start + i]
		b := m.chars[pos + i]
		if a != b && !(m.flags.ignore_case && b in xquery_case_variants(a)) {
			return false
		}
	}

	return true
}

// set_contains reports whether c is in the set.
fn (m XqueryMatcher) set_contains(set XqueryCharSet, c rune) bool {
	mut found := false
	for item in set.items {
		if m.item_contains(item, c) {
			found = true
			break
		}
	}
	if found == set.negated {
		return false
	}
	for minus in set.minus {
		if m.set_contains(minus, c) {
			return false
		}
	}

	return true
}

// item_contains reports whether c is in the item. With the "i" flag, c is also
// in the item if its upper case or lower case form is in the item. Then, a
// negated item (such as "\P{Lu}") is each character that is not in the item.
fn (m XqueryMatcher) item_contains(item XqueryCharItem, c rune) bool {
	mut found := xquery_item_has(item, c)
	if !found && m.flags.ignore_case {
		for variant in xquery_case_variants(c) {
			if xquery_item_has(item, variant) {
				found = true
				break
			}
		}
	}

	return found != item.negated
}

// xquery_item_has reports whether c is in the ranges or the General Categories
// of the item (before negated).
fn xquery_item_has(item XqueryCharItem, c rune) bool {
	for r in item.ranges {
		if c >= r.from && c <= r.to {
			return true
		}
	}

	return item.categories & (u32(1) << unicode_category(c)) != 0
}

// xquery_case_variants is the upper case and the lower case forms of c, with
// the same mappings as UPPER and LOWER. A mapping to more than one character
// (such as "ß" to "SS") is not used, because it is not one character.
fn xquery_case_variants(c rune) []rune {
	lower := xquery_simple_case(c, lower_case_mappings)
	upper := xquery_simple_case(c, upper_case_mappings)

	return [lower, upper, xquery_simple_case(upper, lower_case_mappings),
		xquery_simple_case(lower, upper_case_mappings)]
}

fn xquery_simple_case(c rune, mappings []CaseMapping) rune {
	i := find_case_mapping(c, mappings)
	if i < 0 || mappings[i].to2 != 0 {
		return c
	}

	return mappings[i].to1
}

// unicode_category is the number of the General Category of c (see
// unicode_general_categories). A code point that is not in unicode_categories
// is Cn (not assigned).
fn unicode_category(c rune) int {
	mut low := 0
	mut high := unicode_categories.len - 1
	for low <= high {
		mid := (low + high) / 2
		entry := unicode_categories[mid]
		if u64(c) < entry >> 26 {
			high = mid - 1
		} else if u64(c) > (entry >> 5) & 0x1fffff {
			low = mid + 1
		} else {
			return int(entry & 0x1f)
		}
	}

	return unicode_general_categories.len - 1
}
