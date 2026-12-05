module vsql

import math
import math.big

// ISO/IEC 9075-2:2023, 9.46
//
// This file contains the parser and the evaluator of an SQL/JSON path, such as
// 'lax $.items[0].price * 2'. The result of a path is an SQL/JSON sequence,
// which is zero or more SQL/JSON items. vsql keeps each item as a node of the
// JSONB encoding (see jsonb.v). An item that is in the context item is a part
// of its encoding, not a copy.
//
// vsql supports these parts of the language:
//
// - Lax mode and strict mode (Feature T831).
// - The context item ($), the variables of the PASSING clause ($name) and the
//   literals (numbers, strings, true, false and null).
// - A member accessor (.key or ."key"), and the wildcard member accessor (.*,
//   Feature T834).
// - An array accessor ([1], [last] or [1 to last]), with more than one
//   subscript ([0, 2 to 3], Feature T833), and the wildcard array accessor
//   ([*]).
// - A filter expression (?(@.price > 10), Feature T835). Its predicate can use
//   exists, the comparison operators, starts with (Feature T836), is unknown,
//   !, && and ||.
// - The arithmetic operators (+, -, *, / and %), and parentheses.
//
// vsql does not support these yet:
//
// - Item methods (Feature T832).
// - The like_regex predicate (Feature T837).
//
// The concepts are in:
//
// ISO/IEC 9075-2:2023, 4.48.5, Overview of SQL/JSON path language

// JsonPathOp is the kind of a JsonPathNode.
enum JsonPathOp {
	literal         // a literal (node)
	context_item    // $
	named_variable  // $key
	last            // last, in a subscript
	current_item    // @, in a filter
	member          // args[0].key
	wildcard_member // args[0].*
	wildcard_array  // args[0][*]
	subscript       // args[0][args[1], ...], where each args[i] is a range
	range           // args[0], or args[0] to args[1], in a subscript list
	filter          // args[0] ? (args[1])
	plus            // +args[0]
	minus           // -args[0]
	add             // args[0] + args[1]
	subtract        // args[0] - args[1]
	multiply        // args[0] * args[1]
	divide          // args[0] / args[1]
	modulo          // args[0] % args[1]
	// The predicates, which are only in a filter.
	exists      // exists (args[0])
	compare     // args[0] key args[1], where key is ==, !=, <, >, <= or >=
	starts_with // args[0] starts with args[1]
	is_unknown  // (args[0]) is unknown
	not         // !args[0]
	and         // args[0] && args[1]
	or          // args[0] || args[1]
}

// JsonPathNode is a <JSON path wff>, or a part of one.
struct JsonPathNode {
	op   JsonPathOp
	node []u8   // the node of a literal
	key  string // the key of a member accessor, the name of a variable, or a comparison operator
	args []JsonPathNode
}

// JsonPath is a <JSON path expression>. text is the path as it was written.
// strict is true for strict mode, and false for lax mode. features is the
// features of the SQL standard that the path uses, for the SQL flagger.
// initials is the names of the variables that are after starts with.
struct JsonPath {
	text     string
	strict   bool
	wff      JsonPathNode
	features []string
	initials []string
}

// JsonPathParser reads the tokens of an SQL/JSON path. names is the names of
// the variables of the PASSING clause. subscripts is the number of subscripts
// that contain the current token, and filters is the number of filters.
struct JsonPathParser {
	tokens []JsonPathToken
	names  []string
mut:
	pos        int
	subscripts int
	filters    int
	features   []string
	initials   []string
}

// parse_json_path is the SQL/JSON path of the text. The error is 42601 (syntax
// error) if it is not a path that vsql supports.
//
// ISO/IEC 9075-2:2023, 9.46, Syntax Rules, 3
fn parse_json_path(text string, names []string) !JsonPath {
	mut p := JsonPathParser{
		tokens: tokenize_json_path(text)!
		names:  names
	}
	mode := p.peek()
	strict := p.accept_name('strict')
	if strict {
		p.feature('T831')
	} else if !p.accept_name('lax') {
		return json_path_error('expected lax or strict', mode.pos)
	}
	wff := p.wff()!
	if p.peek().kind != .end {
		return p.unexpected()
	}

	return JsonPath{text, strict, wff, p.features, p.initials}
}

// feature adds the feature of the SQL standard to the features that the path
// uses.
fn (mut p JsonPathParser) feature(name string) {
	if name !in p.features {
		p.features << name
	}
}

fn (p JsonPathParser) peek() JsonPathToken {
	return p.tokens[p.pos]
}

// accept reads the next token if it is the punctuator c, and reports whether
// it was.
fn (mut p JsonPathParser) accept(c string) bool {
	if p.peek().kind == .punctuator && p.peek().text == c {
		p.pos++
		return true
	}

	return false
}

// accept_name reads the next token if it is the name, and reports whether it
// was.
fn (mut p JsonPathParser) accept_name(name string) bool {
	if p.peek().kind == .name && p.peek().text == name {
		p.pos++
		return true
	}

	return false
}

// expect reads the next token, which must be the punctuator c.
fn (mut p JsonPathParser) expect(c string) ! {
	if !p.accept(c) {
		return p.unexpected()
	}
}

// unexpected is the error for the next token, which the parser cannot read.
fn (p JsonPathParser) unexpected() IError {
	token := p.peek()
	if token.kind == .end {
		return json_path_error('unexpected end', token.pos)
	}

	return json_path_error('unexpected "${token.text}"', token.pos)
}

// wff is a <JSON path wff>, which is a <JSON additive expression>.
fn (mut p JsonPathParser) wff() !JsonPathNode {
	mut left := p.multiplicative()!
	for {
		op := if p.accept('+') {
			JsonPathOp.add
		} else if p.accept('-') {
			JsonPathOp.subtract
		} else {
			return left
		}
		left = JsonPathNode{
			op:   op
			args: [left, p.multiplicative()!]
		}
	}
}

// multiplicative is a <JSON multiplicative expression>.
fn (mut p JsonPathParser) multiplicative() !JsonPathNode {
	mut left := p.unary()!
	for {
		op := if p.accept('*') {
			JsonPathOp.multiply
		} else if p.accept('/') {
			JsonPathOp.divide
		} else if p.accept('%') {
			JsonPathOp.modulo
		} else {
			return left
		}
		left = JsonPathNode{
			op:   op
			args: [left, p.unary()!]
		}
	}
}

// unary is a <JSON unary expression>.
fn (mut p JsonPathParser) unary() !JsonPathNode {
	if p.accept('+') {
		return JsonPathNode{
			op:   .plus
			args: [p.unary()!]
		}
	}
	if p.accept('-') {
		return JsonPathNode{
			op:   .minus
			args: [p.unary()!]
		}
	}

	return p.accessor()!
}

// accessor is a <JSON accessor expression>: a primary, followed by any number
// of member accessors, array accessors and filters. A key cannot start with
// "$", because that is a variable.
fn (mut p JsonPathParser) accessor() !JsonPathNode {
	mut e := p.primary()!
	for {
		if p.accept('?') {
			p.expect('(')!
			p.filters++
			predicate := p.predicate()!
			p.filters--
			p.expect(')')!
			p.feature('T835')
			e = JsonPathNode{
				op:   .filter
				args: [e, predicate]
			}
			continue
		}

		if p.accept('.') {
			if p.accept('*') {
				p.feature('T834')
				e = JsonPathNode{
					op:   .wildcard_member
					args: [e]
				}
				continue
			}
			token := p.peek()
			if (token.kind == .name && !token.text.starts_with('$')) || token.kind == .string {
				p.pos++
				e = JsonPathNode{
					op:   .member
					key:  token.text
					args: [e]
				}
				continue
			}
			return p.unexpected()
		}

		if !p.accept('[') {
			return e
		}
		if p.accept('*') {
			p.expect(']')!
			e = JsonPathNode{
				op:   .wildcard_array
				args: [e]
			}
			continue
		}

		p.subscripts++
		mut args := [e, p.range()!]
		for p.accept(',') {
			p.feature('T833')
			args << p.range()!
		}
		p.subscripts--
		p.expect(']')!
		e = JsonPathNode{
			op:   .subscript
			args: args
		}
	}
}

// range is a <JSON subscript>: a wff, or a wff to a wff.
fn (mut p JsonPathParser) range() !JsonPathNode {
	mut args := [p.wff()!]
	if p.accept_name('to') {
		args << p.wff()!
	}

	return JsonPathNode{
		op:   .range
		args: args
	}
}

// primary is a <JSON path primary>. A number with an exponent is approximate,
// and other numbers are exact. An exact number is kept as its SQL value, so
// "1." is 1 and ".50" is 0.50. A hexadecimal integer is an exact integer
// (Feature T840).
//
// ISO/IEC 9075-2:2023, 9.46, Syntax Rules, 4, 5 and 6
// ISO/IEC 9075-2:2023, 9.45, Syntax Rules, 4
// ISO/IEC 9075-2:2023, 9.45, General Rules, 1
fn (mut p JsonPathParser) primary() !JsonPathNode {
	token := p.peek()
	p.pos++
	match token.kind {
		.number {
			if is_json_path_hex(token.text) {
				p.feature('T840')
				n := big.integer_from_radix(token.text[2..], 16)!
				return json_path_literal(jsonb_number_node(n.str(), true, false)!)
			}
			if token.text.contains_any('eE') {
				return json_path_literal(jsonb_number_node(token.text, false, true)!)
			}
			return json_path_literal(jsonb_number_node_of(new_numeric_value(token.text))!)
		}
		.string {
			if token.text == '' {
				return json_path_literal([jsonb_empty_string])
			}
			return json_path_literal(jsonb_string_node(jsonb_string, token.text))
		}
		.name {
			match token.text {
				'$' {
					return JsonPathNode{
						op: .context_item
					}
				}
				'true' {
					return json_path_literal([jsonb_true])
				}
				'false' {
					return json_path_literal([jsonb_false])
				}
				'null' {
					return json_path_literal([jsonb_null])
				}
				'last' {
					if p.subscripts == 0 {
						return json_path_error('last must be in a subscript', token.pos)
					}
					return JsonPathNode{
						op: .last
					}
				}
				else {
					// - SR 4. The name is case sensitive, and is the name of
					// the variable as vsql stores it. So $X is the variable
					// of "PASSING 1 AS x", and $x is the variable of "PASSING
					// 1 AS "x"".
					if token.text.starts_with('$') {
						if token.text[1..] !in p.names {
							return json_path_error('unknown variable ${token.text}',
								token.pos)
						}
						return JsonPathNode{
							op:  .named_variable
							key: token.text[1..]
						}
					}
				}
			}
		}
		.punctuator {
			if token.text == '(' {
				e := p.wff()!
				p.expect(')')!
				return e
			}
			if token.text == '@' {
				// - SR 5
				if p.filters == 0 {
					return json_path_error('@ must be in a filter expression', token.pos)
				}
				return JsonPathNode{
					op: .current_item
				}
			}
		}
		.end {}
	}

	p.pos--
	return p.unexpected()
}

// predicate is a <JSON path predicate>, which is a <JSON boolean
// disjunction>. A predicate can only be in a filter.
fn (mut p JsonPathParser) predicate() !JsonPathNode {
	mut left := p.conjunction()!
	for p.accept('||') {
		left = JsonPathNode{
			op:   .or
			args: [left, p.conjunction()!]
		}
	}

	return left
}

// conjunction is a <JSON boolean conjunction>.
fn (mut p JsonPathParser) conjunction() !JsonPathNode {
	mut left := p.negation()!
	for p.accept('&&') {
		left = JsonPathNode{
			op:   .and
			args: [left, p.negation()!]
		}
	}

	return left
}

// negation is a <JSON boolean negation>. Only a delimited predicate can be
// after "!".
fn (mut p JsonPathParser) negation() !JsonPathNode {
	if p.accept('!') {
		return JsonPathNode{
			op:   .not
			args: [p.delimited()!]
		}
	}

	return p.predicate_primary()!
}

// at_exists is true if the next tokens are "exists (".
fn (p JsonPathParser) at_exists() bool {
	next := p.tokens[p.pos + 1] or { return false }
	return p.peek().kind == .name && p.peek().text == 'exists' && next.kind == .punctuator
		&& next.text == '('
}

// delimited is a <JSON delimited predicate>: "exists (wff)" or "(predicate)".
fn (mut p JsonPathParser) delimited() !JsonPathNode {
	if p.at_exists() {
		p.pos += 2
		e := p.wff()!
		p.expect(')')!
		return JsonPathNode{
			op:   .exists
			args: [e]
		}
	}

	p.expect('(')!
	e := p.predicate()!
	p.expect(')')!
	return e
}

// predicate_primary is a <JSON predicate primary>. A "(" can be the start of
// a predicate, such as "(@ > 1) is unknown", or of a wff, such as "(@ + 1) >
// 2". The parser first reads a predicate, then it reads a wff if that fails.
fn (mut p JsonPathParser) predicate_primary() !JsonPathNode {
	if p.at_exists() {
		return p.delimited()!
	}

	if p.peek().kind == .punctuator && p.peek().text == '(' {
		pos, subscripts, filters := p.pos, p.subscripts, p.filters
		if e := p.delimited() {
			if p.accept_name('is') {
				if !p.accept_name('unknown') {
					return p.unexpected()
				}
				return JsonPathNode{
					op:   .is_unknown
					args: [e]
				}
			}
			token := p.peek()
			if !(token.kind == .punctuator && token.text in json_path_comparison_operators)
				&& !(token.kind == .name && token.text in ['like_regex', 'starts']) {
				return e
			}
		}
		p.pos, p.subscripts, p.filters = pos, subscripts, filters
	}

	return p.non_delimited()!
}

// json_path_comparison_operators is the operators of a <JSON comparison
// predicate>. "<>" is the same as "!=".
const json_path_comparison_operators = ['==', '!=', '<>', '<', '>', '<=', '>=']

// non_delimited is a <JSON non-delimited predicate> that starts with a wff: a
// comparison, a like_regex or a starts with. The comparison operators are not
// associative, so "1 < 2 < 3" is an error.
//
// ISO/IEC 9075-2:2023, 9.46, Syntax Rules, 7 and 8
fn (mut p JsonPathParser) non_delimited() !JsonPathNode {
	left := p.wff()!
	token := p.peek()
	if token.kind == .punctuator && token.text in json_path_comparison_operators {
		p.pos++
		return JsonPathNode{
			op:   .compare
			key:  if token.text == '<>' { '!=' } else { token.text }
			args: [left, p.wff()!]
		}
	}
	if p.accept_name('like_regex') {
		return json_path_error('like_regex is not supported', token.pos)
	}
	if p.accept_name('starts') {
		if !p.accept_name('with') {
			return p.unexpected()
		}
		p.feature('T836')

		// - SR 8. The type of a variable is checked when the <JSON API
		// common syntax> is compiled.
		initial := p.peek()
		if initial.kind != .string && !(initial.kind == .name && initial.text.len > 1
			&& initial.text.starts_with('$')) {
			return p.unexpected()
		}
		right := p.primary()!
		if right.op == .named_variable && right.key !in p.initials {
			p.initials << right.key
		}
		return JsonPathNode{
			op:   .starts_with
			args: [left, right]
		}
	}

	return p.unexpected()
}

fn json_path_literal(node []u8) JsonPathNode {
	return JsonPathNode{
		op:   .literal
		node: node
	}
}

// JsonPathEnv is the values that a path can use. root is the node of the
// context item. vars is the SQL/JSON sequence of each variable of the PASSING
// clause, by its name. errors is the error of each variable that does not have
// a sequence (see JsonApiInput). strict is true in strict mode. current is the
// node of @, the item that the innermost filter tests.
struct JsonPathEnv {
	root    []u8
	vars    map[string][][]u8
	errors  map[string]IError
	strict  bool
	current []u8
}

// eval is the SQL/JSON sequence of the path for the values of env.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 9, 10, 13 and 14
fn (path JsonPath) eval(env JsonPathEnv) ![][]u8 {
	return path.wff.eval(JsonPathEnv{ ...env, strict: path.strict }, -1)!
}

// eval is the SQL/JSON sequence of the node. last is the last subscript of
// the current array, which is the array of the innermost subscript that
// contains the node.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11
fn (n JsonPathNode) eval(env JsonPathEnv, last int) ![][]u8 {
	match n.op {
		.literal {
			// - GR 11.e
			return [n.node]
		}
		.context_item {
			// - GR 11.a. The context item is already a JSON.
			return [env.root]
		}
		.named_variable {
			// - GR 11.b.ii. The variable is already an SQL/JSON sequence, or
			// its error.
			if n.key in env.errors {
				return env.errors[n.key]
			}
			return env.vars[n.key]
		}
		.last {
			// - GR 11.d
			return [jsonb_number_node(last.str(), true, false)!]
		}
		.current_item {
			// - GR 11.c
			return [env.current]
		}
		.member {
			// - GR 11.g.ii.1. In lax mode, an array is unwrapped, and an item
			// that is not an object (or has no member with the key) is
			// skipped. In strict mode, it is an error.
			mut seq := [][]u8{}
			for item in n.args[0].eval_unwrapped(env, last)! {
				if value := jsonb_member(item, n.key) {
					seq << value
				} else if env.strict {
					return sqlstate_2203a()
				}
			}
			return seq
		}
		.wildcard_member {
			// - GR 11.g.ii.2. In lax mode, an array is unwrapped, and an item
			// that is not an object is skipped. In strict mode, it is an
			// error. The values are in the order of the text, and a key can
			// be more than once.
			mut seq := [][]u8{}
			for item in n.args[0].eval_unwrapped(env, last)! {
				if !jsonb_is_object(item) {
					if env.strict {
						return sqlstate_2203c()
					}
					continue
				}
				seq << jsonb_values(item)
			}
			return seq
		}
		.wildcard_array {
			// - GR 11.g.ii.4. In lax mode, an item that is not an array is
			// wrapped in an array. In strict mode, it is an error.
			mut seq := [][]u8{}
			for item in n.args[0].eval(env, last)! {
				if env.strict && !jsonb_is_array(item) {
					return sqlstate_22039()
				}
				seq << json_path_wrap(item)
			}
			return seq
		}
		.subscript {
			return n.eval_subscript(env, last)!
		}
		.filter {
			// - GR 11.g.ii.5. In lax mode, an array is unwrapped. An item is
			// in the result if the predicate is True for it.
			mut seq := [][]u8{}
			for item in n.args[0].eval_unwrapped(env, last)! {
				if n.args[1].test(JsonPathEnv{ ...env, current: item }, last) == .is_true {
					seq << item
				}
			}
			return seq
		}
		.plus, .minus {
			return n.eval_unary(env, last)!
		}
		else {
			// +, -, *, / or %. The parser puts a range only in a subscript,
			// and a predicate only in a filter, so they are not here.
			return n.eval_arithmetic(env, last)!
		}
	}
}

// eval_unwrapped is the SQL/JSON sequence of the node. In lax mode, each array
// in the sequence is replaced by its elements.
fn (n JsonPathNode) eval_unwrapped(env JsonPathEnv, last int) ![][]u8 {
	seq := n.eval(env, last)!
	if env.strict {
		return seq
	}

	return json_path_unwrap(seq)
}

// json_path_wrap is the elements of Wrap(item): the elements of an array, or
// the item alone.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 7
fn json_path_wrap(item []u8) [][]u8 {
	if jsonb_is_array(item) {
		return jsonb_elements(item)
	}

	return [item]
}

// json_path_unwrap is Unwrap(seq): each array in the sequence is replaced by
// its elements.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 8
fn json_path_unwrap(seq [][]u8) [][]u8 {
	mut unwrapped := [][]u8{cap: seq.len}
	for item in seq {
		unwrapped << json_path_wrap(item)
	}

	return unwrapped
}

// eval_subscript is an array accessor. In lax mode, an item that is not an
// array is wrapped in an array. A subscript that is not in the array is
// skipped. In strict mode, these are errors. The subscripts are evaluated for
// each array, because last is different for each one. The elements are in the
// order of the subscripts, so "[1, 0]" is the second element, then the first.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.3
fn (n JsonPathNode) eval_subscript(env JsonPathEnv, last int) ![][]u8 {
	mut seq := [][]u8{}
	for item in n.args[0].eval(env, last)! {
		if env.strict && !jsonb_is_array(item) {
			return sqlstate_22039()
		}
		elements := json_path_wrap(item)
		for range in n.args[1..] {
			from := json_path_subscript(range.args[0].eval(env, elements.len - 1)!)!
			to := json_path_subscript(range.args[range.args.len - 1].eval(env, elements.len - 1)!)!
			if env.strict && (from < 0 || to >= elements.len || from > to) {
				return sqlstate_22033()
			}
			for i := math.max(from, 0); i <= to && i < elements.len; i++ {
				seq << elements[i]
			}
		}
	}

	return seq
}

// json_path_subscript is the subscript of the sequence, which must be one
// number. The error is 22033 (invalid SQL/JSON subscript). A number that is
// not an integer is truncated. It is implementation-defined whether it is
// truncated or rounded. A subscript that is far outside of any array becomes
// -1 or max_i32, which are outside of the array too.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.3.E.III and 11.g.ii.3.F.II
fn json_path_subscript(seq [][]u8) !int {
	if seq.len != 1 || !jsonb_is_number(seq[0]) {
		return sqlstate_22033()
	}

	return int(math.clamp(math.trunc(jsonb_scalar_value(seq[0]).as_f64()!), -1, max_i32))
}

// eval_unary is + or - before an operand. In lax mode, an array is unwrapped.
// Each item must be a number. The error is 2203B (SQL/JSON number not found).
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.h
fn (n JsonPathNode) eval_unary(env JsonPathEnv, last int) ![][]u8 {
	seq := n.args[0].eval_unwrapped(env, last)!
	for item in seq {
		if !jsonb_is_number(item) {
			return sqlstate_2203b()
		}
	}
	if n.op == .plus {
		return seq
	}

	mut negated := [][]u8{cap: seq.len}
	for item in seq {
		value := jsonb_scalar_value(item)
		negated << jsonb_number_node_of(if value.typ.typ == .is_double_precision {
			new_double_precision_value(-value.f64_value())
		} else {
			new_numeric_value_from_numeric(value.numeric_value().neg())
		})!
	}

	return negated
}

// eval_arithmetic is +, -, *, / or % between two operands, which must each be
// one number. The error is 22038 (singleton SQL/JSON item required). In lax
// mode, the operands of *, / and % are unwrapped. Those of + and - are not,
// which is what the standard says, so lax '$ + 1' is an error when $ is [1].
//
// The operation is the same as in SQL. Two exact numbers make an exact number.
// If one of them is approximate, both are cast to DOUBLE PRECISION. % is
// MOD.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.i and 11.j
fn (n JsonPathNode) eval_arithmetic(env JsonPathEnv, last int) ![][]u8 {
	mut a := n.args[0].eval(env, last)!
	mut b := n.args[1].eval(env, last)!
	if !env.strict && n.op in [.multiply, .divide, .modulo] {
		a = json_path_unwrap(a)
		b = json_path_unwrap(b)
	}
	if a.len != 1 || b.len != 1 || !jsonb_is_number(a[0]) || !jsonb_is_number(b[0]) {
		return sqlstate_22038()
	}

	mut x := jsonb_scalar_value(a[0])
	mut y := jsonb_scalar_value(b[0])
	if x.typ.typ == .is_double_precision || y.typ.typ == .is_double_precision {
		x = new_double_precision_value(x.as_f64()!)
		y = new_double_precision_value(y.as_f64()!)
		z := match n.op {
			.add { binary_double_precision_plus_double_precision(unsafe { nil }, x, y)! }
			.subtract { binary_double_precision_minus_double_precision(unsafe { nil }, x, y)! }
			.multiply { binary_double_precision_multiply_double_precision(unsafe { nil }, x, y)! }
			.divide { binary_double_precision_divide_double_precision(unsafe { nil }, x, y)! }
			else { func_mod(FunctionContext{ conn: unsafe { nil } }, [x, y])! }
		}
		return [jsonb_number_node_of(z)!]
	}

	z := match n.op {
		.add { binary_numeric_plus_numeric(unsafe { nil }, x, y)! }
		.subtract { binary_numeric_minus_numeric(unsafe { nil }, x, y)! }
		.multiply { binary_numeric_multiply_numeric(unsafe { nil }, x, y)! }
		.divide { binary_numeric_divide_numeric(unsafe { nil }, x, y)! }
		else { func_mod_numeric(FunctionContext{ conn: unsafe { nil } }, [x, y])! }
	}

	return [jsonb_number_node_of(z)!]
}

// JsonPathTruth is the result of a predicate.
enum JsonPathTruth {
	is_false
	is_true
	is_unknown
}

// test is the result of the predicate for the item env.current. An error in a
// predicate is not an error of the path, because it makes the result Unknown.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 12
fn (n JsonPathNode) test(env JsonPathEnv, last int) JsonPathTruth {
	match n.op {
		.exists {
			// - GR 12.a
			seq := n.args[0].eval(env, last) or { return .is_unknown }
			return if seq.len == 0 { .is_false } else { .is_true }
		}
		.compare {
			return n.test_compare(env, last)
		}
		.starts_with {
			return n.test_starts_with(env, last)
		}
		.is_unknown {
			// - GR 12.f
			return if n.args[0].test(env, last) == .is_unknown { .is_true } else { .is_false }
		}
		.not {
			// - GR 12.g
			return match n.args[0].test(env, last) {
				.is_true { .is_false }
				.is_false { .is_true }
				.is_unknown { .is_unknown }
			}
		}
		.and {
			// - GR 12.h
			a := n.args[0].test(env, last)
			b := n.args[1].test(env, last)
			if a == .is_false || b == .is_false {
				return .is_false
			}
			return if a == .is_unknown || b == .is_unknown { .is_unknown } else { .is_true }
		}
		else {
			// - GR 12.i. The parser makes only predicates in a filter, so
			// this is ||.
			a := n.args[0].test(env, last)
			b := n.args[1].test(env, last)
			if a == .is_true || b == .is_true {
				return .is_true
			}
			return if a == .is_unknown || b == .is_unknown { .is_unknown } else { .is_false }
		}
	}
}

// json_path_found is the result of a comparison, like_regex or starts with.
// err is true if an item could not be tested, and found is true if an item
// made the predicate True. If both are true in lax mode, the result can be
// True or Unknown (it is implementation-dependent). vsql chooses True.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 12.c.iii.2.E and 12.e.ii.3.D
fn json_path_found(env JsonPathEnv, err bool, found bool) JsonPathTruth {
	if env.strict && err {
		return .is_unknown
	}
	if found {
		return .is_true
	}

	return if err { .is_unknown } else { .is_false }
}

// test_compare is a comparison of each item of the left operand with each
// item of the right operand. In lax mode, the arrays are unwrapped.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 12.c
fn (n JsonPathNode) test_compare(env JsonPathEnv, last int) JsonPathTruth {
	a := n.args[0].eval_unwrapped(env, last) or { return .is_unknown }
	b := n.args[1].eval_unwrapped(env, last) or { return .is_unknown }
	mut err := false
	mut found := false
	for x in a {
		for y in b {
			if result := json_path_compare(x, y, n.key) {
				found = found || result
			} else {
				err = true
			}
		}
	}

	return json_path_found(env, err, found)
}

// json_path_compare compares the items x and y with the operator op. The
// result is true if the comparison is True. There is no result if the items
// cannot be compared. The SQL/JSON null can be compared with any
// item, and it is only equal to itself. Two scalars can be compared if they
// are both numbers, both strings or both Booleans. Strings are compared by
// their code points, which is the same as their octets in UTF-8.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 12.c.iii.2.D
// ISO/IEC 9075-2:2023, 4.48.3, SQL/JSON data model
fn json_path_compare(x []u8, y []u8, op string) ?bool {
	x_null := x[0] == jsonb_null
	y_null := y[0] == jsonb_null
	if x_null || y_null {
		found := match op {
			'==', '<=', '>=' { x_null && y_null }
			'!=' { x_null != y_null }
			else { false }
		}
		return found
	}

	kind := json_path_scalar_kind(x)
	if kind == '' || kind != json_path_scalar_kind(y) {
		return none
	}
	a := jsonb_scalar_value(x)
	b := jsonb_scalar_value(y)
	result := match kind {
		'number' { json_path_compare_numbers(a, b) }
		'boolean' { compare_booleans(a, b) }
		else { compare_binary_strings(a.string_value(), b.string_value()) }
	}

	found := match op {
		'==' { result == .is_equal }
		'!=' { result != .is_equal }
		'<' { result == .is_less }
		'>' { result == .is_greater }
		'<=' { result != .is_greater }
		else { result != .is_less }
	}
	return found
}

// json_path_compare_numbers compares two numbers, which are each a NUMERIC or
// a DOUBLE PRECISION. Two exact numbers are compared exactly. If one of them is
// approximate, they are compared as DOUBLE PRECISION, as in SQL.
fn json_path_compare_numbers(a Value, b Value) CompareResult {
	if a.typ.typ == .is_numeric && b.typ.typ == .is_numeric {
		return a.numeric_value().compare(b.numeric_value())
	}

	x := if a.typ.typ == .is_numeric { a.numeric_value().f64() } else { a.f64_value() }
	y := if b.typ.typ == .is_numeric { b.numeric_value().f64() } else { b.f64_value() }
	if x < y {
		return .is_less
	}

	return if x > y { .is_greater } else { .is_equal }
}

// json_path_scalar_kind is "number", "string" or "boolean" for a scalar that
// is not the SQL/JSON null, or "" for an array or an object.
fn json_path_scalar_kind(node []u8) string {
	if jsonb_is_number(node) {
		return 'number'
	}

	return match node[0] {
		jsonb_false, jsonb_true { 'boolean' }
		jsonb_empty_string, jsonb_string { 'string' }
		else { '' }
	}
}

// test_starts_with is True if a string of the left operand starts with the
// string on the right. In lax mode, the arrays on the left are unwrapped. The
// right operand is a string, or a variable that is a character string (see
// JsonApiCommonSyntax.compile). A variable cannot be an error, but it can be
// NULL, which is the SQL/JSON null. Then the result is Unknown.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 12.e
fn (n JsonPathNode) test_starts_with(env JsonPathEnv, last int) JsonPathTruth {
	a := n.args[0].eval_unwrapped(env, last) or { return .is_unknown }
	b := if n.args[1].op == .literal { n.args[1].node } else { env.vars[n.args[1].key][0] }
	if json_path_scalar_kind(b) != 'string' {
		return .is_unknown
	}

	initial := jsonb_scalar_value(b).string_value()
	mut err := false
	mut found := false
	for item in a {
		if json_path_scalar_kind(item) != 'string' {
			err = true
		} else if jsonb_scalar_value(item).string_value().starts_with(initial) {
			found = true
		}
	}

	return json_path_found(env, err, found)
}

// json_path_variable is the SQL/JSON sequence of the value of a variable of the
// PASSING clause. format is true if it has a FORMAT JSON:
//
// - A JSON is its SQL/JSON item. A JSON has FORMAT JSON when it does not
//   specify a <JSON input clause> (10.12, Syntax Rules, 5).
// - A character string with FORMAT JSON is JSON text, which is parsed.
// - A NULL with FORMAT JSON is the empty sequence.
// - Another NULL is the SQL/JSON null.
// - A character string, a number or a BOOLEAN is the SQL/JSON scalar with the
//   same value.
// - Another value is cast to a character string, which is
//   implementation-defined. vsql uses VARCHAR(10485760).
//
// vsql does not have SQL/JSON items that are datetimes yet, so a datetime is
// also cast to a character string. It gives the same results until vsql
// supports the item methods (Feature T832) and the filter expressions (Feature
// T835).
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.b
fn json_path_variable(mut conn Connection, v Value, format bool) ![][]u8 {
	// - GR 11.b.i.1
	if format || v.typ.typ == .is_json {
		if v.is_null {
			return [][]u8{}
		}
		return [json_input_root(v)!]
	}

	// - GR 11.b.ii.2
	if v.is_null {
		return [[jsonb_null]]
	}

	// - GR 11.b.i.2.A and 11.b.ii.3
	match cast_kind(v.typ.typ) {
		.character {
			return [json_path_string(v.string_value())]
		}
		.boolean {
			return [[if v.bool_value() == .is_true { jsonb_true } else { jsonb_false }]]
		}
		.number {
			return [json_path_number(mut conn, v)!]
		}
		else {
			// - GR 11.b.i.2.B
			s := cast_specification(mut conn, v, json_value_type)!.string_value()
			return [json_path_string(s)]
		}
	}
}

// json_path_string is the node of the SQL/JSON string s.
fn json_path_string(s string) []u8 {
	if s == '' {
		return [jsonb_empty_string]
	}

	return jsonb_string_node(jsonb_string, s)
}

// json_path_number is the node of the SQL/JSON number with the value of v. An
// integer, a NUMERIC, a DECIMAL and a DECFLOAT that has no exponent are exact.
// A REAL, a DOUBLE PRECISION and a DECFLOAT with an exponent (such as 1E+20)
// are approximate, as a DOUBLE PRECISION.
fn json_path_number(mut conn Connection, v Value) ![]u8 {
	s := v.str()
	if v.typ.typ in [.is_real, .is_double_precision] || s.contains('E') {
		return jsonb_number_node_of(cast_specification(mut conn, v, new_type('DOUBLE PRECISION',
			0, 0))!)!
	}

	return jsonb_number_node(s, !s.contains('.'), false)!
}
