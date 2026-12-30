module vsql

import strconv

// ISO/IEC 9075-2:2023, 6.1, <data type>
//
// This file contains the data types: their names, lengths, precisions and
// limits.
//
// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.6.3.2, Character string types
// ISO/IEC 9075-1:2023, 4.8.2, Descriptors relating to character sets
// ISO/IEC 9075-1:2023, 4.8.2.1, Character sets
// ISO/IEC 9075-1:2023, 4.8.2.2, Collations
// ISO/IEC 9075-2:2023, 4.2, Data types
// ISO/IEC 9075-2:2023, 4.3, Character strings
// ISO/IEC 9075-2:2023, 4.5, Numbers
// ISO/IEC 9075-2:2023, 4.7, Datetimes and intervals

// max_character_length is the maximum <length> of a CHARACTER or CHARACTER
// VARYING (6.1 Syntax Rule 15).
const max_character_length = 10485760

// max_binary_length is the maximum <length> of a BINARY or BINARY VARYING (6.1
// Syntax Rule 17), the same as a CHARACTER.
const max_binary_length = max_character_length

// max_large_object_length is the maximum <large object length> of a CHARACTER
// LARGE OBJECT or BINARY LARGE OBJECT (6.1 Syntax Rule 17). It is the maximum
// i64, so the largest length with the multiplier P is 8191P (Feature T044). A
// row is smaller than this, so the size of a row is the real limit of a value
// (see max_row_size).
const max_large_object_length = max_i64

// default_large_object_length is the length of a large object without a
// <large object length>, which is a size of 0 (6.1 Syntax Rule 10).
const default_large_object_length = int(max_i32)

// max_numeric_precision is the maximum <precision> of a NUMERIC or DECIMAL (6.1
// Syntax Rule 25). It is also the precision of a NUMERIC or DECIMAL without a
// precision (6.1 Syntax Rule 20). See Type.numeric_precision.
const max_numeric_precision = 1000

// max_float_precision is the maximum <precision> of a FLOAT (6.1 Syntax Rule
// 29). A FLOAT is always a DOUBLE PRECISION, which has a binary precision of
// 53.
const max_float_precision = 53

// check_data_type returns an error if a declared type is larger than the
// maximum. vsql checks this when a statement declares the type (such as CREATE
// TABLE or CAST), not in the parser. Thus vsql never rejects a table
// definition that it reads from the file.
fn check_data_type(t Type) ! {
	match t.typ {
		.is_character, .is_varchar {
			if t.size > max_character_length {
				return sqlstate_42601('${t.typ} length must not be greater than ${max_character_length}')
			}
		}
		.is_binary, .is_varbinary {
			if t.size > max_binary_length {
				return sqlstate_42601('${t.typ} length must not be greater than ${max_binary_length}')
			}
		}
		.is_numeric, .is_decimal {
			if t.size > max_numeric_precision {
				return sqlstate_42601('${t.typ} precision must not be greater than ${max_numeric_precision}')
			}
		}
		.is_double_precision {
			if t.size > max_float_precision {
				return sqlstate_42601('FLOAT precision must not be greater than ${max_float_precision}')
			}
		}
		else {}
	}
}

// parse_type_with_length is for a data type with an explicit <length>, which
// must be greater than 0 (6.1 Syntax Rule 4).
//
// A length that ends with " OCTETS" is in octets (T062). If not, it is in
// characters. The length of a BINARY or BINARY VARYING is in octets, and it is
// part of its data type descriptor (with its name).
//
// ISO/IEC 9075-2:2023, 6.1, <data type>, General Rules, 13
fn parse_type_with_length(name string, length string) !Type {
	if length.int() < 1 {
		return sqlstate_42601('${name} length must be greater than 0')
	}

	mut typ := new_type(name, length.int(), 0)
	typ.octets = length.ends_with(' OCTETS')

	return typ
}

// large_object_length is the numeric value of a <large object length> with a
// <multiplier> of scale (see the multiplier grammar), as a string. A value
// that is too large for an i64 becomes max_u64, which is also too large for all
// types (see parse_large_object_type).
//
// ISO/IEC 9075-2:2023, 6.1, <data type>, Syntax Rules, 11.b
fn large_object_length(digits string, scale u64) string {
	d := strconv.parse_uint(digits, 10, 64) or { max_u64 }
	if d > u64(max_i64) / scale {
		return max_u64.str()
	}

	return (d * scale).str()
}

// parse_large_object_type is a CHARACTER LARGE OBJECT or BINARY LARGE OBJECT
// with an explicit <large object length>, which must be from 1 to the maximum
// length. The parser checks the length, because a longer length does not fit in
// the type. Like parse_type_with_length, a length that ends with " OCTETS" is
// in octets (T062).
//
// ISO/IEC 9075-2:2023, 6.1, <data type>, Syntax Rules, 12 and 17
fn parse_large_object_type(name string, length string) !Type {
	n := strconv.parse_uint(length.all_before(' '), 10, 64) or { max_u64 }
	if n < 1 {
		return sqlstate_42601('${name} length must be greater than 0')
	}

	if n > u64(max_large_object_length) {
		return sqlstate_42601('${name} length must not be greater than ${max_large_object_length}')
	}

	mut typ := new_type(name, int(n), 0)
	typ.octets = length.ends_with(' OCTETS')

	return typ
}

// parse_type_with_precision is used for a data type with an explicit
// <precision>, which must be greater than 0 (6.1 Syntax Rule 21). The <scale>
// must not be greater than the <precision> (6.1 Syntax Rule 23).
fn parse_type_with_precision(name string, precision string, scale string) !Type {
	if precision.int() < 1 {
		return sqlstate_42601('${name} precision must be greater than 0')
	}

	if scale.int() > precision.int() {
		return sqlstate_42601('${name} scale (${scale}) must not be greater than precision (${precision})')
	}

	return new_type(name, precision.int(), i16(scale.int()))
}

fn parse_timestamp_prec_tz_type(prec string, tz bool) !Type {
	check_fractional_seconds_precision('TIMESTAMP', prec)!

	if tz {
		return new_type('TIMESTAMP WITH TIME ZONE', prec.int(), 0)
	}

	return new_type('TIMESTAMP WITHOUT TIME ZONE', prec.int(), 0)
}

fn parse_time_prec_tz_type(prec string, tz bool) !Type {
	check_fractional_seconds_precision('TIME', prec)!

	if tz {
		return new_type('TIME WITH TIME ZONE', prec.int(), 0)
	}

	return new_type('TIME WITHOUT TIME ZONE', prec.int(), 0)
}

// ISO/IEC 9075-2:2023, 6.1, <data type>, Syntax Rules, 40: <time precision>
// and <timestamp precision> share an implementation-defined maximum, which must
// be at least 6. vsql's maximum is 6.
fn check_fractional_seconds_precision(name string, prec string) ! {
	if prec.int() > 6 {
		return sqlstate_42601('${name}(${prec}): cannot have precision greater than 6')
	}
}

// check_noncharacters returns a 22029 error if s has a Unicode noncharacter
// (U+FDD0 to U+FDEF, and the last two code points of each plane). The only
// character set is UTF8, which is a UCS repertoire. Thus a character string
// cannot have a noncharacter.
//
// ISO/IEC 9075-2:2023, 6.1, <data type>, General Rules, 2
fn check_noncharacters(s string) ! {
	// runes_iterator does not need 4 bytes for each byte of a long string, but
	// runes() does.
	for r in s.runes_iterator() {
		if (r >= 0xFDD0 && r <= 0xFDEF) || (u32(r) & 0xFFFE) == 0xFFFE {
			return sqlstate_22029()
		}
	}
}

// char_length_units is a <char length units>, which is flagged with T061.
fn (mut p Parser) char_length_units() !string {
	units := p.numeric_char_length_units()!
	p.flag('T061')

	return units
}

// data_type is a <data type>. A character string type can have a
// <character set specification> (F461), which the type has (see
// Type.character_set), and a <collate clause>, but only of a collation of
// INFORMATION_SCHEMA (see collated_data_type).
fn (mut p Parser) data_type() !Type {
	return p.collated_data_type(false)!
}

// collated_data_type is a <data type>, which can have a <character set
// specification> and a <collate clause> if it is a character string type. The
// collation is implicit (the type is not an explicit COLLATE of a value). A
// collation that is not in INFORMATION_SCHEMA is permitted only if
// user_collations is true, because it needs the catalog (see
// resolve_collation). Thus a routine cannot use a collation that DROP
// COLLATION can drop.
//
// ISO/IEC 9075-2:2023, 6.1, <data type>, Syntax Rules, 3
// ISO/IEC 9075-2:2023, 11.44, <drop collation statement>, Syntax Rules, 4.e
fn (mut p Parser) collated_data_type(user_collations bool) !Type {
	mut typ := p.predefined_type_and_character_set()!
	if typ.typ.is_string() && p.peek() == token_collate {
		typ.collation = p.collate_clause(user_collations)!.implicit()
	}

	return typ
}

// user_defined_type_name is the name of a domain or a distinct type that is a
// data type. It is an empty name if the next token is not a name (it is the
// start of a <predefined type>). The type does not have to exist (see
// Connection.distinct_type and Connection.domain). Thus the parser does not flag
// the name (see Connection.flag_type_name).
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Conformance Rules, 13
// ISO/IEC 9075-2:2023, 6.1, <data type>
// ISO/IEC 9075-2:2023, 11.4, <column definition>
fn (mut p Parser) user_defined_type_name() !Identifier {
	token := p.peek()
	if token == token_bool || (token != token_literal_identifier && !is_non_reserved_word(token)) {
		return Identifier{}
	}
	name := p.domain_name()!
	p.type_names << name

	return name
}

// routine_data_type is the <data type> of a parameter or the result of a
// function. It is a type, or the name of a distinct type (the other one is
// empty).
//
// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>
fn (mut p Parser) routine_data_type() !(Type, Identifier) {
	name := p.user_defined_type_name()!
	if name.entity_name != '' {
		return Type{}, name
	}

	return p.data_type()!, name
}

// predefined_type_and_character_set is a <predefined type>, with its
// <character set specification> if it has one. It does not read a <collate
// clause>. A <national character string type> is not a <character string
// type>: it has only an optional <collate clause> (6.1).
fn (mut p Parser) predefined_type_and_character_set() !Type {
	start := p.pos
	typ := p.predefined_type()!
	if p.tokens[start].token in [token_national, token_nchar, token_nclob]
		|| typ.typ !in [.is_character, .is_varchar, .is_clob] {
		return typ
	}
	character_set := p.character_set_clause()!
	if character_set.name == '' {
		return typ
	}

	return Type{
		...typ
		character_set: character_set.type_name()
	}
}

// predefined_type is a <predefined type>, without a <character set
// specification> or a <collate clause>.
fn (mut p Parser) predefined_type() !Type {
	token := p.peek()
	p.pos++
	match token {
		token_character, token_char {
			if p.accept(token_varying) {
				return p.varying_type('CHARACTER VARYING', 'T081')!
			}
			if p.accept(token_large) {
				p.expect(token_object)!
				return p.large_object_type('CHARACTER LARGE OBJECT', true)!
			}
			return p.fixed_length_type('CHARACTER')!
		}
		token_varchar {
			return p.varying_type('CHARACTER VARYING', 'T081')!
		}
		token_clob {
			return p.large_object_type('CHARACTER LARGE OBJECT', true)!
		}
		token_national, token_nchar, token_nclob {
			p.flag('F421')
			// NATIONAL CHAR LARGE OBJECT is not in the standard, but NATIONAL
			// CHARACTER LARGE OBJECT and NCHAR LARGE OBJECT are.
			is_national_char := token == token_national && p.peek() == token_char
			if token == token_national {
				if p.peek() !in [token_character, token_char] {
					return unhandled()
				}
				p.pos++
			}
			if token == token_nclob {
				return p.large_object_type('CHARACTER LARGE OBJECT', true)!
			}
			if p.accept(token_varying) {
				return p.varying_type('CHARACTER VARYING', '')!
			}
			if !is_national_char && p.accept(token_large) {
				p.expect(token_object)!
				return p.large_object_type('CHARACTER LARGE OBJECT', true)!
			}
			return p.fixed_length_type('CHARACTER')!
		}
		token_binary {
			if p.accept(token_varying) {
				p.flag('T021')
				return p.varying_type('BINARY VARYING', '')!
			}
			if p.accept(token_large) {
				p.expect(token_object)!
				return p.large_object_type('BINARY LARGE OBJECT', false)!
			}
			p.flag('T021')
			return p.fixed_length_type('BINARY')!
		}
		token_varbinary {
			p.flag('T021')
			return p.varying_type('BINARY VARYING', '')!
		}
		token_blob {
			return p.large_object_type('BINARY LARGE OBJECT', false)!
		}
		token_numeric, token_decimal, token_dec, token_float {
			name := match token {
				token_numeric { 'NUMERIC' }
				token_float { 'FLOAT' }
				else { 'DECIMAL' }
			}
			if !p.accept(token_operator_left_paren) {
				return new_type(name, 0, 0)
			}
			precision := p.unsigned_integer()!
			mut scale := '0'
			if token != token_float && p.accept(token_operator_comma) {
				scale = p.unsigned_integer()!
			}
			p.expect(token_operator_right_paren)!
			return parse_type_with_precision(name, precision, scale)!
		}
		token_smallint {
			return new_type('SMALLINT', 0, 0)
		}
		token_integer, token_int {
			return new_type('INTEGER', 0, 0)
		}
		token_bigint {
			p.flag('T071')
			return new_type('BIGINT', 0, 0)
		}
		token_real {
			return new_type('REAL', 0, 0)
		}
		token_double {
			p.expect(token_precision)!
			return new_type('DOUBLE PRECISION', 0, 0)
		}
		token_decfloat {
			p.flag('T076')
			if !p.accept(token_operator_left_paren) {
				return new_decfloat_type(max_decfloat_precision)!
			}
			precision := p.unsigned_integer()!.int()
			p.expect(token_operator_right_paren)!
			return new_decfloat_type(precision)!
		}
		token_boolean, token_bool {
			p.flag('T031')
			if token == token_bool {
				p.flag(vsql_bool_type)
			}
			return new_type('BOOLEAN', 0, 0)
		}
		token_json {
			p.flag('T801')
			return new_type('JSON', 0, 0)
		}
		token_date {
			return new_type('DATE', 0, 0)
		}
		token_time, token_timestamp {
			// A WITH or WITHOUT after TIME or TIMESTAMP is always the start of
			// WITH TIME ZONE or WITHOUT TIME ZONE. It is never the WITH DATA of
			// a CREATE TABLE AS with a query that ends with "::TIME".
			is_time := token == token_time
			mut precision := if is_time { '0' } else { '6' }
			if p.accept(token_operator_left_paren) {
				precision = p.unsigned_integer()!
				p.expect(token_operator_right_paren)!
				if (is_time && precision.int() != 0) || (!is_time && precision.int() !in [
					0,
					6,
				]) {
					p.flag('F555')
				}
			}
			mut with_time_zone := false
			if p.peek() in [token_with, token_without] {
				with_time_zone = p.peek() == token_with
				p.pos++
				p.expect(token_time)!
				p.expect(token_zone)!
				p.flag('F411')
			}
			if is_time {
				return parse_time_prec_tz_type(precision, with_time_zone)!
			}
			return parse_timestamp_prec_tz_type(precision, with_time_zone)!
		}
		token_interval {
			qualifier := p.interval_qualifier()!
			p.flag('F052')
			return new_interval_type(qualifier)
		}
		else {
			return unhandled()
		}
	}
}

// fixed_length_type is a CHARACTER or BINARY type with an optional length,
// which is 1 by default.
fn (mut p Parser) fixed_length_type(name string) !Type {
	if !p.accept(token_operator_left_paren) {
		return new_type(name, 1, 0)
	}
	length := if name == 'BINARY' { p.unsigned_integer()! } else { p.character_length()! }
	p.expect(token_operator_right_paren)!

	return parse_type_with_length(name, length)!
}

// varying_type is a CHARACTER VARYING or BINARY VARYING type. Only CHARACTER
// VARYING can be without a length (T081, feature), which is the maximum.
fn (mut p Parser) varying_type(name string, feature string) !Type {
	if !p.accept(token_operator_left_paren) {
		if feature == '' {
			return unhandled()
		}
		p.flag(feature)
		return new_type(name, max_character_length, 0)
	}
	length := if name == 'BINARY VARYING' { p.unsigned_integer()! } else { p.character_length()! }
	p.expect(token_operator_right_paren)!

	return parse_type_with_length(name, length)!
}

// large_object_type is a CHARACTER LARGE OBJECT (T046) or BINARY LARGE OBJECT
// (T045) type, with an optional <large object length>, whose multiplier (K, M,
// G, T or P) is a word (ISO/IEC 9075-2:2023, 5.2, <token> and <separator>,
// Syntax Rules, 10). The length of a
// CHARACTER LARGE OBJECT can have units (T062).
fn (mut p Parser) large_object_type(name string, is_character bool) !Type {
	p.flag(if is_character { 'T046' } else { 'T045' })
	if !p.accept(token_operator_left_paren) {
		return new_type(name, 0, 0)
	}
	mut length := p.unsigned_integer()!
	multiplier := p.multiplier()
	if multiplier > 0 {
		length = large_object_length(length, multiplier)
	}
	if is_character {
		length = p.length_units(length)
	}
	p.expect(token_operator_right_paren)!

	return parse_large_object_type(name, length)!
}

// multiplier is the value of a <multiplier> (K, M, G, T or P), which it reads.
// It is 0 if the next token is not a multiplier. The multiplier T is Feature
// T043, and P is Feature T044.
//
// ISO/IEC 9075-2:2023, 5.2, <token> and <separator>, Conformance Rules, 5 and 6
fn (mut p Parser) multiplier() u64 {
	multiplier := match p.peek() {
		token_k { u64(1024) }
		token_m { u64(1048576) }
		token_g { u64(1073741824) }
		token_t { u64(1099511627776) }
		token_p { u64(1125899906842624) }
		else { return 0 }
	}
	if multiplier == 1099511627776 {
		p.flag('T043')
	}
	if multiplier == 1125899906842624 {
		p.flag('T044')
	}
	p.pos++

	return multiplier
}

// character_length is a <character length>: a length, with units (T062) or
// not.
fn (mut p Parser) character_length() !string {
	return p.length_units(p.unsigned_integer()!)
}

// length_units is the length followed by CHARACTERS or OCTETS (T062), if
// there is one.
fn (mut p Parser) length_units(length string) string {
	if p.accept(token_characters) {
		p.flag('T062')
		return length
	}
	if p.accept(token_octets) {
		p.flag('T062')
		return '${length} OCTETS'
	}

	return length
}
