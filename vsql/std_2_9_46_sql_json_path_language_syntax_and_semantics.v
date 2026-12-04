module vsql

import math

// ISO/IEC 9075-2:2023, 9.46
//
// This file contains the parser and the evaluator of an SQL/JSON path, such as
// 'lax $.items[0].price * 2'. The result of a path is an SQL/JSON sequence,
// which is zero or more SQL/JSON items. vsql keeps each item as a node of the
// JSONB encoding (see jsonb.v). An item that is in the context item is a part
// of its encoding, not a copy.
//
// vsql supports only lax mode, and these parts of the language:
//
// - The context item ($), and the literals (numbers, strings, true, false and
//   null).
// - A member accessor (.key or ."key").
// - An array accessor with one subscript ([1], [last] or [1 to last]), and the
//   wildcard array accessor ([*]).
// - The arithmetic operators (+, -, *, / and %), and parentheses.
//
// vsql does not support these yet:
//
// - Strict mode (Feature T831).
// - Item methods (Feature T832).
// - More than one subscript (Feature T833).
// - The wildcard member accessor (Feature T834).
// - Filter expressions (Feature T835).
// - Named variables (Feature T823, the PASSING clause).
//
// The concepts are in:
//
// ISO/IEC 9075-2:2023, 4.48.5, Overview of SQL/JSON path language

// JsonPathOp is the kind of a JsonPathNode.
enum JsonPathOp {
	literal        // a literal (node)
	context_item   // $
	last           // last, in a subscript
	member         // args[0].key
	wildcard_array // args[0][*]
	subscript      // args[0][args[1]], or args[0][args[1] to args[2]]
	plus           // +args[0]
	minus          // -args[0]
	add            // args[0] + args[1]
	subtract       // args[0] - args[1]
	multiply       // args[0] * args[1]
	divide         // args[0] / args[1]
	modulo         // args[0] % args[1]
}

// JsonPathNode is a <JSON path wff>, or a part of one.
struct JsonPathNode {
	op   JsonPathOp
	node []u8   // the node of a literal
	key  string // the key of a member accessor
	args []JsonPathNode
}

// JsonPath is a <JSON path expression>. text is the path as it was written.
struct JsonPath {
	text string
	wff  JsonPathNode
}

// JsonPathParser reads the tokens of an SQL/JSON path. subscripts is the
// number of subscripts that contain the current token.
struct JsonPathParser {
	tokens []JsonPathToken
mut:
	pos        int
	subscripts int
}

// parse_json_path is the SQL/JSON path of the text. The error is 42601 (syntax
// error) if it is not a path that vsql supports.
//
// ISO/IEC 9075-2:2023, 9.46, Syntax Rules, 3
fn parse_json_path(text string) !JsonPath {
	mut p := JsonPathParser{
		tokens: tokenize_json_path(text)!
	}
	mode := p.peek()
	if mode.kind == .name && mode.text == 'strict' {
		return json_path_error('strict mode is not supported', mode.pos)
	}
	if !p.accept_name('lax') {
		return json_path_error('expected lax or strict', mode.pos)
	}
	wff := p.wff()!
	if p.peek().kind != .end {
		return p.unexpected()
	}

	return JsonPath{text, wff}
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
// of member accessors and array accessors. A key cannot start with "$",
// because that is a variable.
fn (mut p JsonPathParser) accessor() !JsonPathNode {
	mut e := p.primary()!
	for {
		if p.accept('.') {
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
		mut args := [e, p.wff()!]
		if p.accept_name('to') {
			args << p.wff()!
		}
		p.subscripts--
		p.expect(']')!
		e = JsonPathNode{
			op:   .subscript
			args: args
		}
	}
}

// primary is a <JSON path primary>. A number with an exponent is approximate,
// and other numbers are exact. An exact number is kept as its SQL value, so
// "1." is 1 and ".50" is 0.50.
//
// ISO/IEC 9075-2:2023, 9.46, Syntax Rules, 4, 5 and 6
// ISO/IEC 9075-2:2023, 9.45, Syntax Rules, 4
// ISO/IEC 9075-2:2023, 9.45, General Rules, 1
fn (mut p JsonPathParser) primary() !JsonPathNode {
	token := p.peek()
	p.pos++
	match token.kind {
		.number {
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
					if token.text.starts_with('$') {
						return json_path_error('unknown variable ${token.text}', token.pos)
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
				return json_path_error('@ must be in a filter expression', token.pos)
			}
		}
		.end {}
	}

	p.pos--
	return p.unexpected()
}

fn json_path_literal(node []u8) JsonPathNode {
	return JsonPathNode{
		op:   .literal
		node: node
	}
}

// eval is the SQL/JSON sequence of the path for the context item root (a node).
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 9, 10, 13 and 14
fn (path JsonPath) eval(root []u8) ![][]u8 {
	return path.wff.eval(root, -1)!
}

// eval is the SQL/JSON sequence of the node. last is the last subscript of
// the current array, which is the array of the innermost subscript that
// contains the node.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11
fn (n JsonPathNode) eval(root []u8, last int) ![][]u8 {
	match n.op {
		.literal {
			// - GR 11.e
			return [n.node]
		}
		.context_item {
			// - GR 11.a. The context item is already a JSON.
			return [root]
		}
		.last {
			// - GR 11.d
			return [jsonb_number_node(last.str(), true, false)!]
		}
		.member {
			// - GR 11.g.ii.1. In lax mode, an array is unwrapped, and an item
			// that is not an object (or has no member with the key) is
			// skipped.
			mut seq := [][]u8{}
			for item in json_path_unwrap(n.args[0].eval(root, last)!) {
				if value := jsonb_member(item, n.key) {
					seq << value
				}
			}
			return seq
		}
		.wildcard_array {
			// - GR 11.g.ii.4. In lax mode, an item that is not an array is
			// wrapped in an array.
			mut seq := [][]u8{}
			for item in n.args[0].eval(root, last)! {
				seq << json_path_wrap(item)
			}
			return seq
		}
		.subscript {
			return n.eval_subscript(root, last)!
		}
		.plus, .minus {
			return n.eval_unary(root, last)!
		}
		.add, .subtract, .multiply, .divide, .modulo {
			return n.eval_arithmetic(root, last)!
		}
	}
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

// eval_subscript is an array accessor with one subscript. In lax mode, an item
// that is not an array is wrapped in an array. A subscript that is not in the
// array is skipped. The subscripts are evaluated for each array, because
// last is different for each one.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.3
fn (n JsonPathNode) eval_subscript(root []u8, last int) ![][]u8 {
	mut seq := [][]u8{}
	for item in n.args[0].eval(root, last)! {
		elements := json_path_wrap(item)
		from := json_path_subscript(n.args[1].eval(root, elements.len - 1)!)!
		to := json_path_subscript(n.args[n.args.len - 1].eval(root, elements.len - 1)!)!
		for i := math.max(from, 0); i <= to && i < elements.len; i++ {
			seq << elements[i]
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
fn (n JsonPathNode) eval_unary(root []u8, last int) ![][]u8 {
	seq := json_path_unwrap(n.args[0].eval(root, last)!)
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
fn (n JsonPathNode) eval_arithmetic(root []u8, last int) ![][]u8 {
	mut a := n.args[0].eval(root, last)!
	mut b := n.args[1].eval(root, last)!
	if n.op in [.multiply, .divide, .modulo] {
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
