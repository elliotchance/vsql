module vsql

// ISO/IEC 9075-2:2023, 6.40, <JSON parse>
//
// This file contains JSON(text), which parses JSON text into a JSON value. A
// character string cannot be cast or assigned to a JSON. Thus JSON(text) is the
// only way to make a JSON value from a character string. The text can also be
// a binary string, such as "JSON(b FORMAT JSON ENCODING UTF16)".
//
// The concepts are in:
//
// ISO/IEC 9075-2:2023, 4.8, JSON types
// ISO/IEC 9075-2:2023, 4.8.3, Operations involving JSON values

// JsonParse is "JSON ( <string value expression> [ <JSON input clause> ] [
// <JSON key uniqueness constraint> ] )". format is the <JSON input clause>.
struct JsonParse {
	e          &ValueExpression
	format     JsonFormat
	uniqueness JsonUniqueness
}

fn (e JsonParse) pstr(params map[string]Value) string {
	return 'JSON(${e.e.pstr(params)}${e.format}${e.uniqueness})'
}

// JsonUniqueness is a <JSON key uniqueness constraint>, if any. WITHOUT
// UNIQUE KEYS is implicit, so .unspecified is the same as .without_unique.
// The keyword KEYS is optional, and it is always in the SQL text (see str).
enum JsonUniqueness {
	unspecified
	with_unique
	without_unique
}

fn (u JsonUniqueness) str() string {
	return match u {
		.unspecified { '' }
		.with_unique { ' WITH UNIQUE KEYS' }
		.without_unique { ' WITHOUT UNIQUE KEYS' }
	}
}

// json_key_uniqueness_constraint is a <JSON key uniqueness constraint>, if
// the next tokens are one. feature is the feature that flags it.
fn (mut p Parser) json_key_uniqueness_constraint(feature string) !JsonUniqueness {
	if p.peek() !in [token_with, token_without] || p.peek_at(1) != token_unique {
		return .unspecified
	}
	with := p.accept(token_with)
	if !with {
		p.expect(token_without)!
	}
	p.expect(token_unique)!
	p.accept(token_keys)
	p.flag(feature)

	return if with { .with_unique } else { .without_unique }
}

// compile checks that the operand is a character string or a binary string.
// Only a binary string can have an ENCODING (42601).
//
// ISO/IEC 9075-2:2023, 6.40, <JSON parse>, Syntax Rules, 1
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Syntax Rules, 8
fn (e JsonParse) compile(mut c Compiler) !BoundExpr {
	unique := e.uniqueness == .with_unique
	mut compiled := e.e.compile(mut c)!
	c.set_type(mut compiled, Type{
		typ:  .is_varchar
		size: max_character_length
	})
	if !compiled.null_parameter {
		if !compiled.typ.typ.is_string() && !compiled.typ.typ.is_binary_string() {
			return sqlstate_42804('in JSON', 'character string or binary string', compiled.typ.str())
		}
		check_json_input_type(compiled.typ, e.format, 'in JSON')!
	}
	encoding := e.format.encoding

	// The order of the members of an object is implementation-dependent, so
	// JSON is possibly not deterministic. Thus it cannot be in a CHECK
	// constraint or a generation expression.
	//
	// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.w
	c.check_deterministic('JSON')!

	// JSON is possibly not deterministic, so op is empty.
	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [compiled]
	// A local and assignments, and not a struct update of the call. -autofree
	// frees the result of the call after a struct update copies its fields.
	mut bound := bound_expr('', Type{ typ: .is_json }, literal_args,
		JsonParseData{encoding, unique},
		eval_json_parse)
	unsafe {
		bound.constant = compiled.constant
	}
	// The check of fold, then fold_always, because -autofree does not free
	// the receiver of fold (fold can return it).
	if c.folds_expr(bound) {
		return bound.fold_always(mut c)
	}

	return bound
}

fn eval_json_parse(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	value := e.args[0].eval(mut conn, data, params)!

	// ISO/IEC 9075-2:2023, 6.40, <JSON parse>, General Rules, 2
	if value.is_null {
		return new_null_value(.is_json)
	}

	// ISO/IEC 9075-2:2023, 6.40, <JSON parse>, General Rules, 3
	d := &(e.data as JsonParseData)
	// Locals, because -autofree does not free a call result that is an
	// argument with "!".
	text := json_text_of(value, d.encoding)!
	encoded := parse_json_text_with(text, d.unique)!
	return new_json_value(encoded)
}

// JsonParseData is the BoundData of JSON: the ENCODING of a binary string, and
// unique for WITH UNIQUE KEYS.
struct JsonParseData {
	encoding JsonEncoding
	unique   bool
}

// json_parse is a <JSON parse>. FORMAT JSON is implicit, and an explicit
// FORMAT JSON is flagged with T851. WITHOUT UNIQUE KEYS is implicit, and a
// <JSON key uniqueness constraint> is flagged with T802.
//
// ISO/IEC 9075-2:2023, 6.40, <JSON parse>, Syntax Rules, 2, 4 and 5
// ISO/IEC 9075-2:2023, 6.40, <JSON parse>, Conformance Rules, 2 and 3
fn (mut p Parser) json_parse() !JsonParse {
	p.expect(token_json)!
	p.expect(token_operator_left_paren)!
	e := p.value_expression()!
	format := p.json_input_clause()!
	p.flag_if(format.explicit, 'T851')
	uniqueness := p.json_key_uniqueness_constraint('T802')!
	p.expect(token_operator_right_paren)!
	p.flag('T801')

	return JsonParse{p.box[ValueExpression](e), format, uniqueness}
}
