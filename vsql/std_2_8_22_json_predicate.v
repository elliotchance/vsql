module vsql

import strings

// ISO/IEC 9075-2:2023, 8.22, <JSON predicate>
//
// This file contains IS JSON, which is true if a value is JSON text, such as
// "'[1, 2]' IS JSON ARRAY". The text can be a character string or a binary
// string.

// JsonPredicateType is a <JSON predicate type constraint>.
enum JsonPredicateType {
	value  // VALUE
	array  // ARRAY
	object // OBJECT
	scalar // SCALAR
}

// JsonPredicate is a <JSON predicate>. format is the <JSON input clause>,
// has_type is true if the <JSON predicate type constraint> is explicit, and
// uniqueness is the <JSON key uniqueness constraint>.
struct JsonPredicate {
	expr       RowValueConstructorPredicand
	format     JsonFormat
	not        bool
	typ        JsonPredicateType
	has_type   bool
	uniqueness JsonUniqueness
}

// A builder and locals, because -autofree frees neither the old value of
// "s +=" nor a call result in an interpolation.
fn (e JsonPredicate) pstr(params map[string]Value) string {
	mut sb := strings.new_builder(32)
	expr := e.expr.pstr(params)
	format := e.format.str()
	sb.write_string(expr)
	sb.write_string(format)
	sb.write_string(' IS ')
	if e.not {
		sb.write_string('NOT ')
	}
	sb.write_string('JSON')
	if e.has_type {
		typ := e.typ.str()
		upper := typ.to_upper()
		sb.write_string(' ')
		sb.write_string(upper)
	}
	uniqueness := e.uniqueness.str()
	sb.write_string(uniqueness)

	return sb.str()
}

// compile checks that the value is a JSON, a character string or a binary
// string. Only a binary string can have an ENCODING. A dynamic parameter is a
// JSON. An explicit FORMAT JSON of a JSON is flagged with T851.
//
// ISO/IEC 9075-2:2023, 8.22, <JSON predicate>, Format
// ISO/IEC 9075-2:2023, 10.12, <JSON input expression>, Syntax Rules, 8
// ISO/IEC 9075-2:2023, 8.22, <JSON predicate>, Conformance Rules, 5
fn (e JsonPredicate) compile(mut c Compiler) !BoundExpr {
	mut compiled := e.expr.compile(mut c)!
	c.set_type(mut compiled, json_type)
	unique := e.uniqueness == .with_unique
	if !compiled.null_parameter {
		check_json_input_type(compiled.typ, e.format, 'in IS JSON')!
	}
	if c.conn.flagging && e.format.explicit && compiled.typ.typ == .is_json {
		c.conn.flag('T851')
	}

	// A local, because -autofree does not free a string that is an argument
	// (bound_expr copies it).
	unique_keys := if unique { ' WITH UNIQUE KEYS' } else { '' }
	bound_op := 'IS ${e.not} JSON ${e.typ}${e.format}${unique_keys}'
	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [compiled]
	return bound_expr(bound_op, new_type('BOOLEAN', 0, 0), literal_args, JsonPredicateData{e.typ, e.not, e.format.encoding, unique},
		eval_json_predicate)
}

// JsonPredicateData is the BoundData of IS JSON. encoding is the ENCODING of
// a binary string.
struct JsonPredicateData {
	typ      JsonPredicateType
	not      bool
	encoding JsonEncoding
	// unique is WITH UNIQUE KEYS.
	unique bool
}

fn eval_json_predicate(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as JsonPredicateData)
	value := e.args[0].eval(mut conn, data, params)!

	// - GR 2.a
	if value.is_null {
		return new_unknown_value()
	}

	// - SR 4. IS NOT JSON is the negation of IS JSON.
	return new_boolean_value(is_json(value, d.encoding, d.typ, d.unique) != d.not)
}

// is_json is true if the value v, which is not NULL, is an SQL/JSON item of
// the type typ. A JSON is always an SQL/JSON item. A character string or a
// binary string is JSON text, which is parsed (see json_input_root_with). Text
// that cannot be parsed for any reason (such as an array that is nested too
// deep, or octets that are not valid in the encoding) is not JSON.
//
// If unique is true (WITH UNIQUE KEYS), text that has an object with two
// members that have the same key is not JSON. This applies to all the objects
// in the text, also the nested objects. A JSON is not parsed, so it is not
// checked. Thus it is JSON also if two members of an object have the same key.
//
// ISO/IEC 9075-2:2023, 8.22, <JSON predicate>, General Rules, 2.b, 2.c and 3
// ISO/IEC 9075-2:2023, 9.42, Parsing JSON text, General Rules, 3.a.iii.2
fn is_json(v Value, encoding JsonEncoding, typ JsonPredicateType, unique bool) bool {
	root := json_input_root_with(v, encoding, unique) or {
		unsafe { free_error(err) }
		return false
	}
	is_array := root[0] in [jsonb_empty_array, jsonb_array]
	is_object := root[0] in [jsonb_empty_object, jsonb_object]

	return match typ {
		.value { true }
		.array { is_array }
		.object { is_object }
		.scalar { !is_array && !is_object }
	}
}

// at_json_predicate is true if the next tokens are the rest of a <JSON
// predicate>, after its <JSON predicate input>.
fn (mut p Parser) at_json_predicate() bool {
	mut n := 0
	if p.peek() == token_format {
		if p.peek_at(1) != token_json {
			return false
		}
		n = 2
		if p.peek_at(2) == token_encoding {
			n = 4
		}
	}
	if p.peek_at(n) != token_is {
		return false
	}
	if p.peek_at(n + 1) == token_not {
		n++
	}

	return p.peek_at(n + 1) == token_json
}

// json_predicate_part_2 is the rest of a <JSON predicate>, after its <JSON
// predicate input> (left). FORMAT JSON, VALUE and WITHOUT UNIQUE KEYS are
// implicit. A <JSON key uniqueness constraint> is flagged with T822. The input is a
// JSON or a string, which are both flagged with T801. This is what the
// standard says, even though the input of a <JSON input expression> that is a
// string needs T803 instead.
//
// ISO/IEC 9075-2:2023, 8.22, <JSON predicate>, Syntax Rules, 1 to 3
// ISO/IEC 9075-2:2023, 8.22, <JSON predicate>, Conformance Rules, 1 to 4
fn (mut p Parser) json_predicate_part_2(left RowValueConstructorPredicand) !JsonPredicate {
	format := p.json_input_clause()!
	p.expect(token_is)!
	not := p.accept(token_not)
	p.expect(token_json)!
	mut typ := JsonPredicateType.value
	mut has_type := true
	if p.accept(token_value) {
		typ = .value
	} else if p.accept(token_array) {
		typ = .array
	} else if p.accept(token_object) {
		typ = .object
	} else if p.accept(token_scalar) {
		typ = .scalar
	} else {
		has_type = false
	}
	uniqueness := p.json_key_uniqueness_constraint('T822')!
	p.flag('T801')
	p.flag('T821')

	return JsonPredicate{left, format, not, typ, has_type, uniqueness}
}
