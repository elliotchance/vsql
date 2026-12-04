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
// - The context item ($), the variables of the PASSING clause ($name) and the
//   literals (numbers, strings, true, false and null).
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
//
// The concepts are in:
//
// ISO/IEC 9075-2:2023, 4.48.5, Overview of SQL/JSON path language

// JsonPathOp is the kind of a JsonPathNode.
enum JsonPathOp {
	literal        // a literal (node)
	context_item   // $
	named_variable // $key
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
	key  string // the key of a member accessor, or the name of a variable
	args []JsonPathNode
}

// JsonPath is a <JSON path expression>. text is the path as it was written.
struct JsonPath {
	text string
	wff  JsonPathNode
}

// JsonPathParser reads the tokens of an SQL/JSON path. names is the names of
// the variables of the PASSING clause. subscripts is the number of subscripts
// that contain the current token.
struct JsonPathParser {
	tokens []JsonPathToken
	names  []string
mut:
	pos        int
	subscripts int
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

// JsonPathEnv is the values that a path can use. root is the node of the
// context item. vars is the SQL/JSON sequence of each variable of the PASSING
// clause, by its name. errors is the error of each variable that does not have
// a sequence (see JsonApiInput).
struct JsonPathEnv {
	root   []u8
	vars   map[string][][]u8
	errors map[string]IError
}

// eval is the SQL/JSON sequence of the path for the values of env.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 9, 10, 13 and 14
fn (path JsonPath) eval(env JsonPathEnv) ![][]u8 {
	return path.wff.eval(env, -1)!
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
		.member {
			// - GR 11.g.ii.1. In lax mode, an array is unwrapped, and an item
			// that is not an object (or has no member with the key) is
			// skipped.
			mut seq := [][]u8{}
			for item in json_path_unwrap(n.args[0].eval(env, last)!) {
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
			for item in n.args[0].eval(env, last)! {
				seq << json_path_wrap(item)
			}
			return seq
		}
		.subscript {
			return n.eval_subscript(env, last)!
		}
		.plus, .minus {
			return n.eval_unary(env, last)!
		}
		.add, .subtract, .multiply, .divide, .modulo {
			return n.eval_arithmetic(env, last)!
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
fn (n JsonPathNode) eval_subscript(env JsonPathEnv, last int) ![][]u8 {
	mut seq := [][]u8{}
	for item in n.args[0].eval(env, last)! {
		elements := json_path_wrap(item)
		from := json_path_subscript(n.args[1].eval(env, elements.len - 1)!)!
		to := json_path_subscript(n.args[n.args.len - 1].eval(env, elements.len - 1)!)!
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
fn (n JsonPathNode) eval_unary(env JsonPathEnv, last int) ![][]u8 {
	seq := json_path_unwrap(n.args[0].eval(env, last)!)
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
