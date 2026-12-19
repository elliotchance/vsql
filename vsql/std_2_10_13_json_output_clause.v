module vsql

// ISO/IEC 9075-2:2023, 10.13, <JSON output clause>
//
// This file contains the RETURNING clause of the JSON constructors, such as
// "RETURNING VARCHAR(100) FORMAT JSON". It is the type of the result. A result
// that is a character string is the JSON text of the value. A result that is a
// binary string is the JSON text in an encoding, such as "RETURNING
// VARBINARY(100) FORMAT JSON ENCODING UTF16".

// JsonOutputClause is a <JSON output clause>. format is its FORMAT.
struct JsonOutputClause {
	typ    Type
	format JsonFormat
}

fn (e JsonOutputClause) str() string {
	return ' RETURNING ${e.typ}${e.format}'
}

// json_output_clause is a <JSON output clause>, after the RETURNING (see
// json_returning).
fn (mut p Parser) json_output_clause() !JsonOutputClause {
	p.expect(token_returning)!
	typ, format := p.json_returning()!

	return JsonOutputClause{typ, format}
}

// json_returning is the type and the FORMAT of a <JSON output clause>, after
// the RETURNING. The FORMAT has the same syntax as a <JSON input clause>. A
// string type is flagged with T803, and JSON FORMAT JSON is flagged with T851.
// RETURNING JSON is flagged with T801 by the data type.
//
// ISO/IEC 9075-2:2023, 10.13, <JSON output clause>, Conformance Rules, 1, 2 and 3
fn (mut p Parser) json_returning() !(Type, JsonFormat) {
	typ := p.data_type()!
	format := p.json_input_clause()!
	p.flag_if(typ.typ.is_string() || typ.typ.is_binary_string(), 'T803')
	p.flag_if(format.explicit && typ.typ == .is_json, 'T851')

	return typ, format
}

// check_json_output checks the type typ of a <JSON output clause>, which must
// be a JSON, a character string or a binary string (42804). A character string
// cannot have an ENCODING (42601). An ENCODING of a JSON has no effect.
//
// ISO/IEC 9075-2:2023, 10.13, <JSON output clause>, Syntax Rules, 2 and 2.a
// ISO/IEC 9075-2:2023, 9.43, Serializing an SQL/JSON item, Syntax Rules, 2.a
fn check_json_output(typ Type, format JsonFormat) ! {
	if typ.typ != .is_json && !typ.typ.is_string() && !typ.typ.is_binary_string() {
		return sqlstate_42804('in RETURNING', 'JSON, character string or binary string',
			typ.str())
	}
	if format.encoding != .unspecified && typ.typ.is_string() {
		return sqlstate_42601('ENCODING cannot be used with RETURNING ${typ}')
	}
}

// json_output_encoding is the ENCODING of the <JSON output clause>, if there is
// one.
fn json_output_encoding(returning ?JsonOutputClause) JsonEncoding {
	if r := returning {
		return r.format.encoding
	}

	return .unspecified
}

// json_constructor_type is the type of the result of a constructor. Without a
// RETURNING, it is a JSON if the value of one <JSON input expression> is a
// JSON. Otherwise, it is a string type with FORMAT JSON, which is
// implementation-defined. vsql uses VARCHAR(10485760). This string type is also
// flagged with T803.
//
// The type must be a JSON or a string (see check_json_output). FORMAT JSON is
// implicit.
//
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, Syntax Rules, 2, 3 and 4
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, Syntax Rules, 1, 2 and 3
// ISO/IEC 9075-2:2023, 10.13, <JSON output clause>, Syntax Rules, 1 and 2
// ISO/IEC 9075-2:2023, 9.43, Serializing an SQL/JSON item, Syntax Rules, 2.a
fn (mut c Compiler) json_constructor_type(returning ?JsonOutputClause, has_json bool) !Type {
	if r := returning {
		check_json_output(r.typ, r.format)!
		return r.typ
	}
	if has_json {
		return json_type
	}
	if c.conn.flagging {
		c.conn.flag('T803')
	}

	return json_value_type
}

// json_constructor_result is the result of a constructor, with the root node
// of the SQL/JSON item that it made. A string is the JSON text of the item,
// without white space, in the encoding (see json_text_value).
//
// ISO/IEC 9075-2:2023, 6.34, <JSON value constructor>, General Rules, 5
// ISO/IEC 9075-2:2023, 10.11, <JSON aggregate function>, General Rules, 6
// ISO/IEC 9075-2:2023, 9.43, Serializing an SQL/JSON item, General Rules, 2.a
fn json_constructor_result(mut conn Connection, node []u8, to Type, encoding JsonEncoding) !Value {
	if to.typ == .is_json {
		// A local, because -autofree does not free a call result that is an
		// argument.
		encoded := json_encoding(node)
		return new_json_value(encoded)
	}

	return json_text_value(mut conn, jsonb_node_text(node, 0), to, encoding)!
}

// JsonNullClause is a <JSON constructor null clause>: NULL ON NULL or ABSENT ON
// NULL. It is unspecified if there is none.
enum JsonNullClause {
	unspecified
	null_on_null
	absent_on_null
}

fn (n JsonNullClause) str() string {
	return match n {
		.unspecified { '' }
		.null_on_null { ' NULL ON NULL' }
		.absent_on_null { ' ABSENT ON NULL' }
	}
}

// json_constructor_null_clause is a <JSON constructor null clause>, if the next
// tokens are one.
fn (mut p Parser) json_constructor_null_clause() !JsonNullClause {
	if p.peek() !in [token_null, token_absent] || p.peek_at(1) != token_on {
		return .unspecified
	}
	n := p.accept(token_null)
	if !n {
		p.expect(token_absent)!
	}
	p.expect(token_on)!
	p.expect(token_null)!

	return if n { JsonNullClause.null_on_null } else { JsonNullClause.absent_on_null }
}
