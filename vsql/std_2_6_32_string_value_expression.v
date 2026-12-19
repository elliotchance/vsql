module vsql

import math

// ISO/IEC 9075-2:2023, 6.32, <string value expression>
//
// This file contains the string value expressions, such as the concatenation
// operator ||.

type CharacterValueExpression = CharacterPrimary | Concatenation

fn (e CharacterValueExpression) pstr(params map[string]Value) string {
	return match e {
		Concatenation, CharacterPrimary {
			e.pstr(params)
		}
	}
}

fn (e CharacterValueExpression) compile(mut c Compiler) !BoundExpr {
	match e {
		Concatenation, CharacterPrimary {
			return e.compile(mut c)!
		}
	}
}

type CharacterPrimary = CharacterValueFunction | ValueExpressionPrimary

fn (e CharacterPrimary) pstr(params map[string]Value) string {
	return match e {
		ValueExpressionPrimary, CharacterValueFunction {
			e.pstr(params)
		}
	}
}

fn (e CharacterPrimary) compile(mut c Compiler) !BoundExpr {
	match e {
		ValueExpressionPrimary, CharacterValueFunction {
			return e.compile(mut c)!
		}
	}
}

// left and right are references because a CharacterValueExpression can be a
// Concatenation, and V stores a sum type's value inline.
struct Concatenation {
	left  &CharacterValueExpression
	right &CharacterValueExpression
}

fn new_concatenation(left &CharacterValueExpression, right &CharacterValueExpression) Concatenation {
	return Concatenation{left, right}
}

fn (e Concatenation) pstr(params map[string]Value) string {
	return '${e.left.pstr(params)} || ${e.right.pstr(params)}'
}

fn (e Concatenation) compile(mut c Compiler) !BoundExpr {
	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.ix
	// Locals, because -autofree does not free the result of a call with "!"
	// that is an argument.
	mut untyped_left := e.left.compile(mut c)!
	mut untyped_right := e.right.compile(mut c)!
	c.set_pair_types(mut untyped_left, mut untyped_right, character_type)
	if untyped_left.typ.typ.is_binary_string() && untyped_right.typ.typ.is_binary_string() {
		return compile_binary_concatenation(mut c, untyped_left, untyped_right)
	}
	typ := concatenation_type(untyped_left.typ, untyped_right.typ)!

	// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Conformance Rules, 4
	if c.conn.flagging && typ.typ == .is_clob {
		c.conn.flag('T040')
	}

	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [untyped_left, untyped_right]
	return bound_expr('CONCATENATION', typ, literal_args, typ, eval_concatenation)
}

fn eval_concatenation(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	typ := e.data as Type
	mut left := e.args[0].eval(mut conn, data, params)!
	mut right := e.args[1].eval(mut conn, data, params)!

	if left.typ.typ.is_string() && right.typ.typ.is_string() {
		// ISO/IEC 9075-2:2023, 6.32, <string value expression>, General Rules, 1 and 2.b.i
		if left.is_null || right.is_null {
			return new_null_value(.is_varchar).with_type(typ)
		}

		// Locals, because -autofree does not free a call result that is an
		// argument or a part of an expression.
		left_text := left.string_value()
		right_text := right.string_value()
		joined := concatenate_strings(left_text, right_text)
		limited := limit_concatenation(joined, typ)!
		return new_typed_string_value(typ, limited)
	}

	return sqlstate_42883('operator does not exist: ${left.typ.typ} || ${right.typ.typ}')
}

// concatenation_type returns the declared type of a concatenation, which has
// the sum of the lengths of the two operands. It is a CHARACTER LARGE OBJECT if
// one operand is, and it is fixed-length (CHARACTER) only when the two operands
// are.
//
// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Syntax Rules, 3
fn concatenation_type(left Type, right Type) !Type {
	if !left.typ.is_string() || !right.typ.is_string() {
		return new_type('CHARACTER VARYING', 0, 0)
	}

	// A size of 0 means the length is unknown (or the maximum, for a CHARACTER
	// LARGE OBJECT), so the result is too.
	size := if left.size > 0 && right.size > 0 { i64(left.size) + right.size } else { 0 }

	// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Syntax Rules, 3.b.i
	if left.typ == .is_clob || right.typ == .is_clob {
		return Type{.is_clob, if size >= max_large_object_length { 0 } else { int(size) }, 0, false, false}
	}

	if left.typ == .is_character && right.typ == .is_character && size > 0 {
		// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Syntax Rules, 3.b.iii
		if size > max_character_length {
			return sqlstate_42601('CHARACTER(${size}) is longer than the maximum length of ${max_character_length}')
		}

		return new_type('CHARACTER', int(size), 0)
	}

	// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Syntax Rules, 3.b.ii
	return new_type('CHARACTER VARYING', if size > max_character_length {
		max_character_length
	} else {
		int(size)
	}, 0)
}

// character_limit is the most characters that a concatenation of type typ can
// have: the maximum length of a CHARACTER LARGE OBJECT, or otherwise of a
// CHARACTER VARYING.
//
// ISO/IEC 9075-2:2023, 6.32, <string value expression>, General Rules, 2.b.ii.3.A and 2.b.ii.3.B
fn character_limit(typ Type) int {
	if typ.typ == .is_clob {
		return max_large_object_length
	}

	return max_character_length
}

// concatenate_strings returns s1 followed by s2. If s1 and s2 are both in NFC,
// the result is also in NFC. If not, vsql does not change the result.
//
// ISO/IEC 9075-2:2023, 6.32, <string value expression>, General Rules, 2.b.ii.1 and 2.b.ii.2
fn concatenate_strings(s1 string, s2 string) string {
	s := s1 + s2
	if is_normalized_nfc(s1) && is_normalized_nfc(s2) {
		return normalize_nfc(s)
	}

	return s
}

// limit_concatenation returns the result of a concatenation of type typ that is
// not longer than the maximum length (see character_limit). A CHARACTER result
// cannot be longer, because concatenation_type returns an error for that type.
// vsql can remove only <truncating whitespace> from the end of the result. If
// it must remove other characters, it is an error.
//
// ISO/IEC 9075-2:2023, 6.32, <string value expression>, General Rules, 2.b.ii.3.A and 2.b.ii.3.B
fn limit_concatenation(s string, typ Type) !string {
	// The number of characters cannot be more than the number of bytes.
	limit := character_limit(typ)
	if s.len <= limit {
		return s
	}

	runes := s.runes()
	if runes.len <= limit {
		return s
	}

	if !runes[limit..].all(is_truncating_whitespace(it)) {
		return sqlstate_22001(Type{typ.typ, limit, 0, false, false})
	}

	return runes_string(runes[..limit])
}

// compile_binary_concatenation is a <binary concatenation>, which is a
// concatenation of two binary strings. A BINARY LARGE OBJECT needs Feature
// T048, and other binary strings need T021 (one of the two is sufficient).
//
// ISO/IEC 9075-2:2023, 4.4.3.1, Operators that operate on binary strings and return binary strings
// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Conformance Rules, 2 and 3
fn compile_binary_concatenation(mut c Compiler, compiled_left BoundExpr, compiled_right BoundExpr) !BoundExpr {
	typ := binary_concatenation_type(compiled_left.typ, compiled_right.typ)!
	if c.conn.flagging {
		c.conn.flag(if typ.typ == .is_blob { 'T048' } else { 'T021' })
	}

	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [compiled_left, compiled_right]
	return bound_expr('BINARY CONCATENATION', typ, literal_args, typ,
		eval_binary_concatenation)
}

fn eval_binary_concatenation(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	typ := e.data as Type
	left := e.args[0].eval(mut conn, data, params)!
	right := e.args[1].eval(mut conn, data, params)!

	// ISO/IEC 9075-2:2023, 6.32, <string value expression>, General Rules, 3.a
	if left.is_null || right.is_null {
		return new_null_value(typ.typ).with_type(typ)
	}

	// ISO/IEC 9075-2:2023, 6.32, <string value expression>, General Rules, 3.b
	// Locals, because -autofree does not free a call result that is an
	// argument or a part of an expression.
	left_text := left.string_value()
	right_text := right.string_value()
	joined := left_text + right_text
	limited := limit_binary_concatenation(joined, typ)!
	return new_typed_string_value(typ, limited)
}

// binary_concatenation_type returns the declared type of a
// <binary concatenation>. Its length is the sum of the lengths of the two
// operands, up to the maximum length of its type. A BINARY LARGE OBJECT with a
// size of 0 has the maximum length. Thus, a result with the maximum length also
// has a size of 0.
//
// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Syntax Rules, 6.a
fn binary_concatenation_type(left Type, right Type) !Type {
	size := i64(binary_length(left)) + binary_length(right)

	// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Syntax Rules, 6.a.i
	if left.typ == .is_blob || right.typ == .is_blob {
		return Type{.is_blob, if size >= max_large_object_length { 0 } else { int(size) }, 0, false, false}
	}

	// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Syntax Rules, 6.a.ii
	if left.typ == .is_varbinary || right.typ == .is_varbinary {
		return Type{.is_varbinary, int(math.min(size, max_binary_length)), 0, false, false}
	}

	// ISO/IEC 9075-2:2023, 6.32, <string value expression>, Syntax Rules, 6.a.iii
	if size > max_binary_length {
		return sqlstate_42601('BINARY(${size}) is longer than the maximum length of ${max_binary_length}')
	}

	return Type{.is_binary, int(size), 0, false, false}
}

// binary_length is the length or maximum length in octets of a binary string
// type.
fn binary_length(t Type) int {
	if t.typ == .is_blob && t.size == 0 {
		return max_large_object_length
	}

	return t.size
}

// limit_binary_concatenation returns the result of a <binary concatenation>
// that is not longer than the maximum length of its type. vsql can remove only
// X'00' octets from the end of the result. If it must remove other octets, it
// is an error. A BINARY result cannot be longer, because
// binary_concatenation_type returns an error for that type.
//
// ISO/IEC 9075-2:2023, 6.32, <string value expression>, General Rules, 3.b.i and 3.b.ii
fn limit_binary_concatenation(s string, typ Type) !string {
	limit := binary_length(typ)
	if s.len <= limit {
		return s
	}

	for i in limit .. s.len {
		if s[i] != 0 {
			return sqlstate_22001(typ)
		}
	}

	return s[..limit]
}

// character_value_expression is a <character value expression>: a
// concatenation, or a character_primary on its own.
fn (mut p Parser) character_value_expression() !CharacterValueExpression {
	first := p.character_primary()!
	if p.peek() == token_operator_double_pipe {
		return CharacterValueExpression(p.concatenation(first)!)
	}

	return CharacterValueExpression(first)
}

// character_primary is a <character primary>: a value_expression_primary, or a
// string_value_function.
fn (mut p Parser) character_primary() !CharacterPrimary {
	if is_string_value_function(p.peek()) {
		return CharacterPrimary(p.string_value_function()!)
	}

	// A local, because -autofree does not free a call result that a cast
	// copies.
	primary := p.value_expression_primary()!
	return CharacterPrimary(primary)
}

// concatenation is a <concatenation> that starts with the primary first. The
// concatenations are left associative, so each one has the character value
// expression before it.
fn (mut p Parser) concatenation(first CharacterPrimary) !Concatenation {
	mut left := p.box[CharacterValueExpression](CharacterValueExpression(first))
	p.expect(token_operator_double_pipe)!
	// box_result, because -autofree does not free a call result that is an
	// argument.
	mut right := p.box_result[CharacterValueExpression](CharacterValueExpression(p.character_primary()!))
	for p.accept(token_operator_double_pipe) {
		left = p.box_result[CharacterValueExpression](CharacterValueExpression(new_concatenation(left,
			right)))
		right = p.box_result[CharacterValueExpression](CharacterValueExpression(p.character_primary()!))
	}

	return new_concatenation(left, right)
}
