module vsql

import math
import strings

// ISO/IEC 9075-2:2023, 6.33, <string value function>
//
// This file contains the string functions, such as SUBSTRING and UPPER.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.3.3, Operations involving character strings

type CharacterValueFunction = CharacterSubstringFunction
	| MultiCharacterTrimFunction
	| OverlayFunction
	| PadFunction
	| RegularExpressionSubstringFunction
	| RoutineInvocation // <fold>
	| TrimFunction

fn (e CharacterValueFunction) pstr(params map[string]Value) string {
	return match e {
		RoutineInvocation, CharacterSubstringFunction, OverlayFunction,
		RegularExpressionSubstringFunction, TrimFunction, MultiCharacterTrimFunction, PadFunction {
			e.pstr(params)
		}
	}
}

fn (e CharacterValueFunction) compile(mut c Compiler) !BoundExpr {
	match e {
		CharacterSubstringFunction, OverlayFunction, RegularExpressionSubstringFunction,
		TrimFunction, RoutineInvocation, MultiCharacterTrimFunction, PadFunction {
			return e.compile(mut c)!
		}
	}
}

// value is a reference because it can contain another CharacterSubstringFunction,
// and V stores a sum type's value inline.
struct CharacterSubstringFunction {
	value &CharacterValueExpression
	from  ?&NumericValueExpression
	@for  ?&NumericValueExpression
	// CHARACTERS or OCTETS, or '' without USING, which is CHARACTERS for a
	// character string. A binary string cannot have USING.
	//
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 6
	using string
}

fn new_character_substring_function(value &CharacterValueExpression, from &NumericValueExpression, @for ?&NumericValueExpression, using string) CharacterSubstringFunction {
	return CharacterSubstringFunction{value, from, @for, using}
}

// pstr uses a builder and locals, because -autofree frees neither the old
// value of "s +=" nor a call result in an interpolation.
fn (e CharacterSubstringFunction) pstr(params map[string]Value) string {
	mut sb := strings.new_builder(32)
	value := e.value.pstr(params)
	sb.write_string('SUBSTRING(')
	sb.write_string(value)

	if from := e.from {
		text := from.pstr(params)
		sb.write_string(' FROM ')
		sb.write_string(text)
	}

	if @for := e.@for {
		text := @for.pstr(params)
		sb.write_string(' FOR ')
		sb.write_string(text)
	}

	if e.using != '' {
		sb.write_string(' USING ')
		sb.write_string(e.using)
	}

	sb.write_string(')')
	return sb.str()
}

// A dynamic parameter that is the start position or string length has the type
// position_parameter_type.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.vi
fn (e CharacterSubstringFunction) compile(mut c Compiler) !BoundExpr {
	compiled_value := e.value.compile(mut c)!
	compiled_from := if f := e.from {
		mut typed := f.compile(mut c)!
		c.set_type(mut typed, position_parameter_type)
		check_substring_argument('SUBSTRING', 'start position', f, typed.typ)!
		f.compile(mut c)!
	} else {
		BoundExpr{
			typ:          Type{}
			contains_agg: false
		}
	}
	compiled_for := if f := e.@for {
		mut typed := f.compile(mut c)!
		c.set_type(mut typed, position_parameter_type)
		check_substring_argument('SUBSTRING', 'string length', f, typed.typ)!
		f.compile(mut c)!
	} else {
		BoundExpr{
			typ:          Type{}
			contains_agg: false
		}
	}

	if compiled_value.typ.typ.is_binary_string() {
		return e.compile_binary(mut c, compiled_value, compiled_from, compiled_for)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 4
	typ := varying_string_type('SUBSTRING', compiled_value.typ)!
	c.flag_clob_function(typ)

	return bound_expr(substring_op('SUBSTRING', e.from != none, e.@for != none, e.using),
		typ, substring_args([compiled_value], compiled_from, compiled_for, e.from != none,
			e.@for != none), SubstringData{e.from != none, e.@for != none, e.using, typ},
		eval_substring)
}

// SubstringData is the BoundData of SUBSTRING and OVERLAY. The args are the
// value (and the replacement string of OVERLAY), and then the start position
// and the string length if the SQL has them.
struct SubstringData {
	has_from bool
	has_for  bool
	using    string
	typ      Type
}

// substring_op is the op of a SUBSTRING or OVERLAY (see BoundExpr.op).
fn substring_op(name string, has_from bool, has_for bool, using string) string {
	// One interpolation, and not "op +=", because -autofree does not free the
	// old string of += (https://github.com/vlang/v/issues/33541).
	from := if has_from { ' FROM' } else { '' }
	@for := if has_for { ' FOR' } else { '' }
	using_clause := if using != '' { ' USING ' } else { '' }

	return '${name}${from}${@for}${using_clause}${using}'
}

// substring_args is the args of a SUBSTRING or OVERLAY (see SubstringData).
fn substring_args(values []BoundExpr, from BoundExpr, @for BoundExpr, has_from bool, has_for bool) []BoundExpr {
	mut args := []BoundExpr{cap: values.len + 2}
	args << values
	if has_from {
		args << from
	}
	if has_for {
		args << @for
	}

	return args
}

fn eval_substring(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as SubstringData)
	typ := d.typ
	value := e.args[0].eval(mut conn, data, params)!
	from_value := if d.has_from {
		e.args[1].eval(mut conn, data, params)!
	} else {
		new_integer_value(1)
	}
	for_value := if d.has_for {
		e.args[e.args.len - 1].eval(mut conn, data, params)!
	} else {
		new_integer_value(0)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 3.d
	if value.is_null || from_value.is_null || for_value.is_null {
		return new_null_value(.is_varchar).with_type(typ)
	}

	// vsql counts a large value where each character is one octet in
	// octets, so that it reads only the part that is in the result.
	if d.using == 'OCTETS' || value.is_large_single_octet() {
		start, end := substring_range(value.octet_length(), substring_position('SUBSTRING',
			'start position', from_value)!, d.has_for, substring_position('SUBSTRING',
			'string length', for_value)!)!

		// A local, because -autofree does not free a call result that is an
		// argument.
		typed_text := value.octets(start, end)!
		return new_typed_string_value(typ, typed_text)
	}

	characters := value.string_value().runes()
	start, end := substring_range(characters.len, substring_position('SUBSTRING', 'start position',
		from_value)!, d.has_for, substring_position('SUBSTRING', 'string length', for_value)!)!

	// A local, because -autofree does not free a call result that is an
	// argument.
	typed_text := runes_string(characters[start..end])
	return new_typed_string_value(typ, typed_text)
}

// compile_binary is a <binary substring function>, which is a <binary value
// function> (Feature T022). The value is counted in octets, and only the octets
// of a large value that are in the result are read. It needs Feature T047 for a
// BINARY LARGE OBJECT.
//
// ISO/IEC 9075-2:2023, 4.4.3, Operations involving binary strings
// ISO/IEC 9075-2:2023, 4.4.3.1, Operators that operate on binary strings and return binary strings
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 5 and 18
fn (e CharacterSubstringFunction) compile_binary(mut c Compiler, compiled_value BoundExpr, compiled_from BoundExpr, compiled_for BoundExpr) !BoundExpr {
	if e.using != '' {
		return sqlstate_42601('SUBSTRING of ${compiled_value.typ} cannot have USING ${e.using}')
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 20 and 21
	typ := binary_value_function_type(compiled_value.typ)
	c.flag_binary_value_function(typ)

	return bound_expr(substring_op('BINARY SUBSTRING', e.from != none, e.@for != none, ''),
		typ, substring_args([compiled_value], compiled_from, compiled_for, e.from != none,
			e.@for != none), SubstringData{e.from != none, e.@for != none, '', typ},
		eval_binary_substring)
}

fn eval_binary_substring(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as SubstringData)
	typ := d.typ
	value := e.args[0].eval(mut conn, data, params)!
	from_value := e.args[1].eval(mut conn, data, params)!
	for_value := if d.has_for {
		e.args[e.args.len - 1].eval(mut conn, data, params)!
	} else {
		new_integer_value(0)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 17.c
	if value.is_null || from_value.is_null || for_value.is_null {
		return new_null_value(typ.typ).with_type(typ)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 17.a, 17.b, 17.d and 17.e
	start, end := substring_range(value.octet_length(), substring_position('SUBSTRING',
		'start position', from_value)!, d.has_for, substring_position('SUBSTRING', 'string length',
		for_value)!)!

	// A local, because -autofree does not free a call result that is an
	// argument.
	typed_text := value.octets(start, end)!
	return new_typed_string_value(typ, typed_text)
}

// binary_value_function_type returns the declared type of a
// <binary substring function> or <binary trim function>. This is a BINARY
// VARYING with the (maximum) length of the source, or a BINARY LARGE OBJECT of
// the same maximum length if the source is one.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 21 and 22.b
fn binary_value_function_type(source Type) Type {
	if source.typ == .is_blob {
		return Type{.is_blob, source.size, 0, false, false}
	}

	return Type{.is_varbinary, source.size, 0, false, false}
}

// flag_binary_value_function flags a <binary value function> (T022), and one
// whose source is a BINARY LARGE OBJECT (T047).
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 5 and 18
fn (mut c Compiler) flag_binary_value_function(typ Type) {
	if c.conn.flagging {
		c.conn.flag('T022')
		if typ.typ == .is_blob {
			c.conn.flag('T047')
		}
	}
}

// check_substring_argument returns an error if the start position or string
// length of a SUBSTRING (or OVERLAY, which is made of SUBSTRINGs) is not an
// exact numeric with scale 0. A dynamic parameter ("?") is NUMERIC(1000, 0)
// (see position_parameter_type), if vsql knows its type when it prepares the
// statement (see describe_parameters). If not, it can be a number of any type
// that is a whole number (see substring_position).
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 3
fn check_substring_argument(function_name string, name string, e NumericValueExpression, typ Type) ! {
	if typ.typ in [.is_smallint, .is_integer, .is_bigint]
		|| (typ.typ in [.is_numeric, .is_decimal] && typ.scale == 0) {
		return
	}

	if is_numeric_dynamic_parameter(e) && typ.typ.is_number() {
		return
	}

	return sqlstate_42601('${function_name} ${name} must be an exact numeric with scale 0, got ${typ}')
}

// is_numeric_dynamic_parameter is true if the expression is only a dynamic
// parameter ("?").
fn is_numeric_dynamic_parameter(e NumericValueExpression) bool {
	if e.n != none || e.term.term != none {
		return false
	}

	f := e.term.factor
	if f is ValueExpressionPrimary {
		if f is NonparenthesizedValueExpressionPrimary {
			if f is ValueSpecification {
				if f is GeneralValueSpecification {
					return f is DynamicParameterSpecification
				}
			}
		}
	}

	return false
}

// substring_position returns the start position or string length of a
// SUBSTRING (or OVERLAY). A dynamic parameter must be a whole number.
fn substring_position(function_name string, name string, v Value) !i64 {
	if !v.typ.uses_int() && v.as_f64()! != math.trunc(v.as_f64()!) {
		return sqlstate_42601('${function_name} ${name} must be a whole number, got ${v.str()}')
	}

	return v.as_int()
}

// substring_range returns the zero-based start (inclusive) and end (exclusive)
// of a SUBSTRING for a string of length characters or octets. from is the
// one-based start position, which may be before the start or past the end of
// the string. Positions before the start of the string are skipped, so
// SUBSTRING('hello' FROM 0 FOR 3) is 'he'.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 3.c, 3.e and 3.f
fn substring_range(length int, from i64, has_for bool, @for i64) !(int, int) {
	mut end := i64(0)
	if has_for {
		if @for < 0 {
			return sqlstate_22011()
		}

		end = from + @for
		// The end can overflow only when the two values are very large. Then it
		// is past the end of the string.
		if end < from {
			end = max_i64
		}
	} else {
		end = if length + 1 > from { i64(length + 1) } else { from }
	}

	if from > length || end < 1 {
		return 0, 0
	}

	start := if from < 1 { i64(1) } else { from }
	if end > length + 1 {
		end = length + 1
	}

	return int(start - 1), int(end - 1)
}

// OverlayFunction is OVERLAY(value PLACING placing FROM from [ FOR for ]
// [ USING using ]). It replaces a part of value with placing. The part starts
// at from, and its length is for characters (or octets).
//
// The expressions are references, because a CharacterValueExpression can
// contain an OverlayFunction, and V keeps the value of a sum type inline.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 17
struct OverlayFunction {
	value   &CharacterValueExpression
	placing &CharacterValueExpression
	from    &NumericValueExpression
	@for    ?&NumericValueExpression
	using   string // CHARACTERS, OCTETS or '' (see CharacterSubstringFunction)
}

fn new_overlay_function(value &CharacterValueExpression, placing &CharacterValueExpression, from &NumericValueExpression, @for ?&NumericValueExpression, using string) OverlayFunction {
	// from is a new_ref, so it is on the heap.
	return unsafe { OverlayFunction{value, placing, from, @for, using} }
}

fn (e OverlayFunction) pstr(params map[string]Value) string {
	// Locals, and append_string to free the old value, because -autofree does not free the old value of "+=", or a call result in an
	// interpolation.
	value := e.value.pstr(params)
	placing := e.placing.pstr(params)
	from := e.from.pstr(params)
	mut s := 'OVERLAY(${value} PLACING ${placing} FROM ${from}'
	if @for := e.@for {
		for_text := @for.pstr(params)
		s = append_string(s, ' FOR ', for_text)
	}

	if e.using != '' {
		s = append_string(s, ' USING ', e.using)
	}
	s = append_string(s, ')', '')

	return s
}

fn (e OverlayFunction) compile(mut c Compiler) !BoundExpr {
	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.viii
	mut untyped_value := e.value.compile(mut c)!
	mut untyped_placing := e.placing.compile(mut c)!
	c.set_pair_types(mut untyped_value, mut untyped_placing, character_type)
	mut compiled_from := e.from.compile(mut c)!
	c.set_type(mut compiled_from, position_parameter_type)
	check_substring_argument('OVERLAY', 'start position', e.from, compiled_from.typ)!
	compiled_for := if f := e.@for {
		mut typed := f.compile(mut c)!
		c.set_type(mut typed, position_parameter_type)
		check_substring_argument('OVERLAY', 'string length', f, typed.typ)!
		f.compile(mut c)!
	} else {
		BoundExpr{
			typ:          Type{}
			contains_agg: false
		}
	}

	if untyped_value.typ.typ.is_binary_string() && untyped_placing.typ.typ.is_binary_string() {
		return e.compile_binary(mut c, untyped_value, untyped_placing, compiled_from, compiled_for)
	}

	if !untyped_value.typ.typ.is_string() || !untyped_placing.typ.typ.is_string() {
		return sqlstate_42883('function does not exist: OVERLAY(${untyped_value.typ} PLACING ${untyped_placing.typ})')
	}

	// OVERLAY is equivalent to:
	//
	//   SUBSTRING(CV FROM 1 FOR SP - 1) || RS || SUBSTRING(CV FROM SP + SL)
	//
	// so its type is the concatenation of the SUBSTRINGs (each a CHARACTER
	// VARYING as long as CV) and RS.
	//
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 17.c
	substring_type := varying_string_type('OVERLAY', untyped_value.typ)!
	typ := concatenation_type(concatenation_type(substring_type, untyped_placing.typ)!,
		substring_type)!

	return bound_expr(substring_op('OVERLAY', true, e.@for != none, e.using), typ,
		substring_args([untyped_value, untyped_placing], compiled_from, compiled_for,
			true, e.@for != none), SubstringData{true, e.@for != none, e.using, typ}, eval_overlay)
}

fn eval_overlay(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as SubstringData)
	typ := d.typ
	value := e.args[0].eval(mut conn, data, params)!
	placing := e.args[1].eval(mut conn, data, params)!
	from_value := e.args[2].eval(mut conn, data, params)!
	for_value := if d.has_for {
		e.args[3].eval(mut conn, data, params)!
	} else {
		new_integer_value(0)
	}

	// ISO/IEC 9075-2:2023, 6.32, <string value expression>, General Rules, 2.a
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 3.d
	if value.is_null || placing.is_null || from_value.is_null || for_value.is_null {
		return new_null_value(.is_varchar).with_type(typ)
	}

	from := substring_position('OVERLAY', 'start position', from_value)!
	if d.using != 'OCTETS' {
		characters := value.string_value().runes()
		placing_characters := placing.string_value().runes()
		// Without FOR, the string length is CHAR_LENGTH(RS).
		//
		// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 17.b
		length := if d.has_for {
			substring_position('OVERLAY', 'string length', for_value)!
		} else {
			i64(placing_characters.len)
		}
		before_start, before_end := substring_range(characters.len, 1, true, overlay_before_length(from))!
		after_start, after_end := substring_range(characters.len, overlay_after(from, length),
			false, 0)!

		// Locals, because -autofree does not free a call result that is an
		// argument or a part of an expression.
		before_text := runes_string(characters[before_start..before_end])
		placing_text := placing.string_value()
		after_text := runes_string(characters[after_start..after_end])
		joined := '${before_text}${placing_text}${after_text}'
		limited := limit_concatenation(joined, typ)!
		return new_typed_string_value(typ, limited)
	}

	str := value.string_value()
	length := if d.has_for {
		substring_position('OVERLAY', 'string length', for_value)!
	} else {
		i64(placing.string_value().len)
	}
	before_start, before_end := substring_range(str.len, 1, true, overlay_before_length(from))!
	after_start, after_end := substring_range(str.len, overlay_after(from, length), false,
		0)!

	// Locals, because -autofree does not free a call result that is an
	// argument or a part of an expression.
	before_text := str.substr(before_start, before_end)
	placing_text := placing.string_value()
	after_text := str.substr(after_start, after_end)
	joined := '${before_text}${placing_text}${after_text}'
	limited := limit_concatenation(joined, typ)!
	return new_typed_string_value(typ, limited)
}

// compile_binary is a <binary overlay function>, which is a
// <binary value function> (Feature T022). It is the same as the concatenation
// of SUBSTRINGs of the value and the replacement, counted in octets. Thus, its
// type is the <binary concatenation> of their types.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 23
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 5
fn (e OverlayFunction) compile_binary(mut c Compiler, compiled_value BoundExpr, compiled_placing BoundExpr, compiled_from BoundExpr, compiled_for BoundExpr) !BoundExpr {
	if e.using != '' {
		return sqlstate_42601('OVERLAY of ${compiled_value.typ} cannot have USING ${e.using}')
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 23.c
	substring_type := binary_value_function_type(compiled_value.typ)
	typ := binary_concatenation_type(binary_concatenation_type(substring_type, compiled_placing.typ)!,
		substring_type)!
	c.flag_binary_value_function(typ)

	return bound_expr(substring_op('BINARY OVERLAY', true, e.@for != none, ''), typ,
		substring_args([compiled_value, compiled_placing], compiled_from, compiled_for,
			true, e.@for != none), SubstringData{true, e.@for != none, '', typ}, eval_binary_overlay)
}

fn eval_binary_overlay(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as SubstringData)
	typ := d.typ
	value := e.args[0].eval(mut conn, data, params)!
	placing := e.args[1].eval(mut conn, data, params)!
	from_value := e.args[2].eval(mut conn, data, params)!
	for_value := if d.has_for {
		e.args[3].eval(mut conn, data, params)!
	} else {
		new_integer_value(0)
	}

	// ISO/IEC 9075-2:2023, 6.32, <string value expression>, General Rules, 1
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 17.c
	if value.is_null || placing.is_null || from_value.is_null || for_value.is_null {
		return new_null_value(typ.typ).with_type(typ)
	}

	// Without FOR, the string length is OCTET_LENGTH(RS).
	//
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 23.b
	from := substring_position('OVERLAY', 'start position', from_value)!
	length := if d.has_for {
		substring_position('OVERLAY', 'string length', for_value)!
	} else {
		i64(placing.octet_length())
	}
	str := value.string_value()
	before_start, before_end := substring_range(str.len, 1, true, overlay_before_length(from))!
	after_start, after_end := substring_range(str.len, overlay_after(from, length), false,
		0)!

	// Locals, because -autofree does not free a call result that is an
	// argument or a part of an expression.
	before_text := str[before_start..before_end]
	placing_text := placing.string_value()
	after_text := str[after_start..after_end]
	joined := '${before_text}${placing_text}${after_text}'
	limited := limit_binary_concatenation(joined, typ)!
	return new_typed_string_value(typ, limited)
}

// overlay_before_length returns SP - 1, the length of the part of an OVERLAY
// before the replacement. A start position before 1 makes it negative, which
// is a substring error. vsql cannot subtract 1 from the smallest start
// position, but that position is also negative.
fn overlay_before_length(from i64) i64 {
	return if from == min_i64 { -1 } else { from - 1 }
}

// overlay_after returns SP + SL, the start of the part of an OVERLAY after the
// replacement. SP is 1 or more (see overlay_before_length). Thus, the sum can
// overflow only when SL is large, and then it is past the end of all strings.
fn overlay_after(from i64, length i64) i64 {
	sum := from + length
	if sum < from && length > 0 {
		return max_i64
	}

	return sum
}

// RegularExpressionSubstringFunction is
// "SUBSTRING(value SIMILAR pattern ESCAPE escape)". The escape character with a
// double quote after it splits the pattern into three SIMILAR TO patterns. The
// result is the part of value that matches the middle pattern. The fields are
// references for the same reason as CharacterSubstringFunction.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Format
// ISO/IEC 9075-2:2023, 4.3.3.2, Operators that operate on character strings and return character strings
struct RegularExpressionSubstringFunction {
	value   &CharacterValueExpression
	pattern &CharacterValueExpression
	escape  &CharacterValueExpression
}

fn new_regular_expression_substring_function(value &CharacterValueExpression, pattern &CharacterValueExpression, escape &CharacterValueExpression) RegularExpressionSubstringFunction {
	return RegularExpressionSubstringFunction{value, pattern, escape}
}

fn (e RegularExpressionSubstringFunction) pstr(params map[string]Value) string {
	return 'SUBSTRING(${e.value.pstr(params)} SIMILAR ${e.pattern.pstr(params)} ESCAPE ${e.escape.pstr(params)})'
}

// The value, the pattern and the escape character must be character strings,
// and the result has the type of the value as a CHARACTER VARYING.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 7
fn (e RegularExpressionSubstringFunction) compile(mut c Compiler) !BoundExpr {
	mut untyped_value := e.value.compile(mut c)!
	mut untyped_pattern := e.pattern.compile(mut c)!
	mut untyped_escape := e.escape.compile(mut c)!
	c.set_similar_substring_types(mut untyped_value, mut untyped_pattern, mut untyped_escape)

	if !untyped_value.typ.typ.is_string() || !untyped_pattern.typ.typ.is_string()
		|| !untyped_escape.typ.typ.is_string() {
		return sqlstate_42883('function does not exist: SUBSTRING(${untyped_value.typ} SIMILAR ${untyped_pattern.typ} ESCAPE ${untyped_escape.typ})')
	}
	typ := varying_string_type('SUBSTRING', untyped_value.typ)!

	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [untyped_value, untyped_pattern, untyped_escape]
	return bound_expr('SUBSTRING SIMILAR', typ, literal_args,
		typ, eval_similar_substring)
}

fn eval_similar_substring(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	typ := e.data as Type
	value := e.args[0].eval(mut conn, data, params)!
	pattern := e.args[1].eval(mut conn, data, params)!
	escape := e.args[2].eval(mut conn, data, params)!

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 6.a.i
	if value.is_null || pattern.is_null || escape.is_null {
		return new_null_value(.is_varchar).with_type(typ)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 6.a.ii
	// Locals, because -autofree does not free the arguments of a call that
	// returns an error.
	value_string := value.string_value()
	pattern_string := pattern.string_value()
	result := similar_substring(value_string, pattern_string, escape_character(escape)!)!
	if !result.found {
		return new_null_value(.is_varchar).with_type(typ)
	}

	return new_typed_string_value(typ, result.text)
}

// SimilarMatch is the result of similar_substring. It is a struct, because
// -autofree does not free the locals of a function with more than one return
// value (https://github.com/vlang/v/issues/34316).
struct SimilarMatch {
	text  string
	found bool
}

// similar_substring returns the part of value that matches the middle of the
// three parts of pattern. found is false if value does not match all of the
// pattern.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 6.a.iii, 6.a.iv and 6.a.iv.1-3
fn similar_substring(value string, pattern string, escape rune) !SimilarMatch {
	// The pattern must have exactly two of the escape character followed by a
	// double quote.
	//
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 6.a.iii
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 6.a.iv
	chars := pattern.runes()
	// Each part has the capacity of the whole pattern, so that it never grows
	// (-autofree does not free the buffer that an element outgrows).
	// The first part is pushed, and not an init of the array, because
	// -autofree copies the init value into each element and does not free it
	// (https://github.com/vlang/v/issues/34424).
	mut parts := [][]rune{cap: 3}
	parts << []rune{cap: chars.len}
	mut i := 0
	for i < chars.len {
		if chars[i] == escape && i + 1 < chars.len && chars[i + 1] == `"` {
			parts << []rune{cap: chars.len}
			i += 2
			continue
		}
		parts[parts.len - 1] << chars[i]
		i++
	}
	if parts.len != 3 {
		return sqlstate_2200c()
	}
	r1, r2, r3 := runes_string(parts[0]), runes_string(parts[1]), runes_string(parts[2])

	// Each part is a <regular expression>, or empty.
	//
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 6.a.iv.1
	p1 := parse_similar_pattern(r1, escape)!
	p2 := parse_similar_pattern(r2, escape)!
	p3 := parse_similar_pattern(r3, escape)!

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 6.a.iv.2
	if !parse_similar_pattern(r1 + r2 + r3, escape)!.matches(value) {
		return SimilarMatch{}
	}

	// The "(R2R3)" only groups the two parts, so it is the same as R2 || R3.
	// This is also a zero-length pattern when the two parts are empty (a "()"
	// is not a valid <regular expression>).
	p23 := parse_similar_pattern(r2 + r3, escape)!

	// S1 is the shortest start of value that matches R1, where the remaining
	// part matches R2 || R3. S3 is the shortest end of that remaining part that
	// matches R3, where the part before it matches R2. If the parts match only
	// when they are together (for example, when R1 is "a|b"), vsql finds
	// nothing, and the result is the same as no match.
	//
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 6.a.iv.3
	s := value.runes()
	for start in 0 .. s.len + 1 {
		if !p1.matches(runes_string(s[..start])) || !p23.matches(runes_string(s[start..])) {
			continue
		}
		s23 := s[start..]
		for end := s23.len; end >= 0; end-- {
			if p3.matches(runes_string(s23[end..])) && p2.matches(runes_string(s23[..end])) {
				return SimilarMatch{runes_string(s23[..end]), true}
			}
		}
	}

	return SimilarMatch{}
}

// TrimFunction is TRIM. character and source are references, because a
// CharacterValueExpression can contain a TrimFunction, and V keeps the value of
// a sum type inline.
struct TrimFunction {
	// LEADING, TRAILING or BOTH
	specification string
	// Without a trim character, the trim character is a space, or X'00' for a
	// binary string.
	//
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 14.a.i.3 and 22.a.i.3
	character ?&CharacterValueExpression
	source    &CharacterValueExpression
}

fn new_trim_function(specification string, character ?&CharacterValueExpression, source &CharacterValueExpression) TrimFunction {
	return TrimFunction{specification, character, source}
}

fn (e TrimFunction) pstr(params map[string]Value) string {
	if character := e.character {
		return 'TRIM(${e.specification} ${character.pstr(params)} FROM ${e.source.pstr(params)})'
	}

	return 'TRIM(${e.specification} FROM ${e.source.pstr(params)})'
}

fn (e TrimFunction) compile(mut c Compiler) !BoundExpr {
	compiled_source := e.source.compile(mut c)!
	is_binary := compiled_source.typ.typ.is_binary_string()
	compiled_character := if character := e.character {
		character.compile(mut c)!
	} else if is_binary {
		ValueSpecification(new_binary_value([u8(0)])).compile(mut c)!
	} else {
		ValueSpecification(new_varchar_value(' ')).compile(mut c)!
	}

	if is_binary {
		return e.compile_binary(mut c, compiled_source, compiled_character)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 14
	typ := varying_string_type('TRIM', compiled_source.typ)!
	c.flag_clob_function(typ)

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 14.c
	if !compiled_character.typ.typ.is_string() {
		return sqlstate_42883('function does not exist: TRIM(${compiled_character.typ} FROM ${compiled_source.typ})')
	}

	// A local, because -autofree does not free a string that is an
	// argument (bound_expr copies it).
	bound_op := 'TRIM ${e.specification}'
	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [compiled_source, compiled_character]
	return bound_expr(bound_op, typ, literal_args,
		TrimData{e.specification, typ}, eval_trim)
}

// TrimData is the BoundData of TRIM. The args are the source and the trim
// character.
struct TrimData {
	// LEADING, TRAILING or BOTH
	specification string
	typ           Type
}

fn eval_trim(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as TrimData)
	typ := d.typ
	source := e.args[0].eval(mut conn, data, params)!
	character := e.args[1].eval(mut conn, data, params)!

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 12.c
	if source.is_null || character.is_null {
		return new_null_value(.is_varchar).with_type(typ)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 12.d
	trim_character := character.string_value().runes()
	if trim_character.len != 1 {
		return sqlstate_22027()
	}

	// Compare whole characters. Do not use the trim functions of V,
	// which operate on bytes and can split a multibyte character.
	chars := source.string_value().runes()
	mut start := 0
	mut end := chars.len
	if d.specification != 'TRAILING' {
		for start < end && chars[start] == trim_character[0] {
			start++
		}
	}
	if d.specification != 'LEADING' {
		for end > start && chars[end - 1] == trim_character[0] {
			end--
		}
	}

	// A local, because -autofree does not free a call result that is an
	// argument.
	typed_text := runes_string(chars[start..end])
	return new_typed_string_value(typ, typed_text)
}

// compile_binary is a <binary trim function>, which is a <binary value
// function> (Feature T022). The trim octet must be a binary string. It needs
// Feature T047 for a BINARY LARGE OBJECT.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 5 and 18
fn (e TrimFunction) compile_binary(mut c Compiler, compiled_source BoundExpr, compiled_octet BoundExpr) !BoundExpr {
	// The <trim octet> is a <binary value expression>.
	//
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Format
	if !compiled_octet.typ.typ.is_binary_string() {
		return sqlstate_42883('function does not exist: TRIM(${compiled_octet.typ} FROM ${compiled_source.typ})')
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 22.b
	typ := binary_value_function_type(compiled_source.typ)
	c.flag_binary_value_function(typ)

	// A local, because -autofree does not free a string that is an
	// argument (bound_expr copies it).
	bound_op := 'BINARY TRIM ${e.specification}'
	// A local, because -autofree does not free an array literal that is
	// an argument of bound_expr (https://github.com/vlang/v/issues/34961).
	literal_args := [compiled_source, compiled_octet]
	return bound_expr(bound_op, typ, literal_args,
		TrimData{e.specification, typ}, eval_binary_trim)
}

fn eval_binary_trim(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as TrimData)
	typ := d.typ
	source := e.args[0].eval(mut conn, data, params)!
	octet := e.args[1].eval(mut conn, data, params)!

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 18.c
	if source.is_null || octet.is_null {
		return new_null_value(typ.typ).with_type(typ)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 18.d
	trim_octet := octet.string_value()
	if trim_octet.len != 1 {
		return sqlstate_22027()
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 18.e
	s := source.string_value()
	mut start := 0
	mut end := s.len
	if d.specification != 'TRAILING' {
		for start < end && s[start] == trim_octet[0] {
			start++
		}
	}
	if d.specification != 'LEADING' {
		for end > start && s[end - 1] == trim_octet[0] {
			end--
		}
	}

	// A local, because -autofree does not free a call result that is an
	// argument.
	typed_text := s[start..end]
	return new_typed_string_value(typ, typed_text)
}

// varying_string_type returns the declared type of SUBSTRING and TRIM. This is
// a CHARACTER VARYING with the (maximum) length of the source string, or a
// CHARACTER LARGE OBJECT of the same maximum length if the source is one.
//
// ISO/IEC 9075-2:2023, 4.3.3.4, Operations involving large object character strings
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 4.a, 7.b and 14.b
fn varying_string_type(function_name string, source Type) !Type {
	if !source.typ.is_string() {
		return sqlstate_42883('function does not exist: ${function_name}(${source})')
	}

	if source.typ == .is_clob {
		return Type{.is_clob, source.size, 0, false, false}
	}

	return new_type('CHARACTER VARYING', source.size, 0)
}

// MultiCharacterTrimFunction is BTRIM, LTRIM or RTRIM. Unlike TRIM, the trim
// character is a set of characters, and the function removes each of them.
// Without a set, it is a space.
struct MultiCharacterTrimFunction {
	// BTRIM, LTRIM or RTRIM
	name      string
	source    &CharacterValueExpression
	character ?&CharacterValueExpression
}

fn new_multi_character_trim_function(name string, source &CharacterValueExpression, character ?&CharacterValueExpression) MultiCharacterTrimFunction {
	return MultiCharacterTrimFunction{name.to_upper(), source, character}
}

fn (e MultiCharacterTrimFunction) pstr(params map[string]Value) string {
	if character := e.character {
		return '${e.name}(${e.source.pstr(params)}, ${character.pstr(params)})'
	}

	return '${e.name}(${e.source.pstr(params)})'
}

// compile gives the result a CHARACTER VARYING with the (maximum) length of
// the source. BTRIM(s, c) is RTRIM(LTRIM(s, c), c), but the trim character is
// only evaluated once.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 15
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 13
fn (e MultiCharacterTrimFunction) compile(mut c Compiler) !BoundExpr {
	compiled_source := e.source.compile(mut c)!
	typ := varying_string_type(e.name, compiled_source.typ)!
	mut compiled_character := ?BoundExpr(none)
	if character := e.character {
		compiled := character.compile(mut c)!
		// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 15.b.i.1
		if !compiled.typ.typ.is_string() {
			return sqlstate_42883('function does not exist: ${e.name}(${compiled_source.typ}, ${compiled.typ})')
		}
		compiled_character = compiled
	}
	contains_agg := compiled_source.contains_agg || if compiled := compiled_character {
		compiled.contains_agg
	} else {
		false
	}

	mut args := [compiled_source]
	if compiled := compiled_character {
		args << compiled
	}

	return BoundExpr{
		eval_fn:      eval_multi_character_trim
		op:           e.name
		args:         args
		data:         NamedStringData{e.name, typ}
		typ:          typ
		contains_agg: contains_agg
	}
}

// NamedStringData is the BoundData of BTRIM, LTRIM, RTRIM, LPAD and RPAD. The
// args are the source, and then the other arguments that the SQL has.
struct NamedStringData {
	name string
	typ  Type
}

fn eval_multi_character_trim(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as NamedStringData)
	typ := d.typ
	source := e.args[0].eval(mut conn, data, params)!
	mut set := [` `]
	if e.args.len > 1 {
		character := e.args[1].eval(mut conn, data, params)!
		// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 13.c
		if character.is_null {
			return new_null_value(.is_varchar).with_type(typ)
		}
		set = character.string_value().runes()
	}
	if source.is_null {
		return new_null_value(.is_varchar).with_type(typ)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 13.d
	chars := source.string_value().runes()
	if chars.len == 0 || set.len == 0 {
		return source.with_type(typ)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 13.e
	mut start := 0
	mut end := chars.len
	if d.name != 'RTRIM' {
		for start < end && chars[start] in set {
			start++
		}
	}
	if d.name != 'LTRIM' {
		for end > start && chars[end - 1] in set {
			end--
		}
	}

	// A local, because -autofree does not free a call result that is an
	// argument.
	typed_text := runes_string(chars[start..end])
	return new_typed_string_value(typ, typed_text)
}

// PadFunction is LPAD or RPAD, which pads (or truncates) a string to a number
// of characters. Without a padding string, the padding string is a space.
struct PadFunction {
	// LPAD or RPAD
	name    string
	source  &CharacterValueExpression
	length  &NumericValueExpression
	padding ?&CharacterValueExpression
}

fn new_pad_function(name string, source &CharacterValueExpression, length &NumericValueExpression, padding ?&CharacterValueExpression) PadFunction {
	// length is a new_ref, so it is on the heap.
	return unsafe { PadFunction{name.to_upper(), source, length, padding} }
}

fn (e PadFunction) pstr(params map[string]Value) string {
	if padding := e.padding {
		return '${e.name}(${e.source.pstr(params)}, ${e.length.pstr(params)}, ${padding.pstr(params)})'
	}

	return '${e.name}(${e.source.pstr(params)}, ${e.length.pstr(params)})'
}

// compile gives the result a CHARACTER VARYING of the maximum length (the
// standard lets each implementation decide LR), which is also the longest
// result:
//
// - The length must be an exact number with a scale of 0.
// - vsql cuts a longer string to the length, from the end for LPAD and RPAD.
//   A length less than 1 gives the empty string.
// - vsql repeats the padding string, and cuts the last copy to fit. An empty
//   padding string pads nothing.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 16
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 14
fn (e PadFunction) compile(mut c Compiler) !BoundExpr {
	compiled_source := e.source.compile(mut c)!
	compiled_length := e.length.compile(mut c)!
	mut compiled_padding := ?BoundExpr(none)
	if padding := e.padding {
		compiled_padding = padding.compile(mut c)!
	}

	// Locals, because -autofree frees neither the old value of "+=" nor a
	// call result in an interpolation.
	source_type := compiled_source.typ.str()
	length_type := compiled_length.typ.str()
	mut padding_type := ''
	if compiled := compiled_padding {
		padding_type = compiled.typ.str()
	}
	signature := if padding_type == '' {
		'${source_type}, ${length_type}'
	} else {
		'${source_type}, ${length_type}, ${padding_type}'
	}
	if !compiled_source.typ.typ.is_string()
		|| compiled_length.typ.typ !in [.is_smallint, .is_integer, .is_bigint, .is_decimal,
			.is_numeric]
		|| compiled_length.typ.scale != 0 || if compiled := compiled_padding {
		!compiled.typ.typ.is_string()
	} else {
		false
	} {
		return sqlstate_42883('function does not exist: ${e.name}(${signature})')
	}

	typ := new_type('CHARACTER VARYING', max_character_length, 0)
	contains_agg := compiled_source.contains_agg || compiled_length.contains_agg || if compiled := compiled_padding {
		compiled.contains_agg
	} else {
		false
	}

	mut args := [compiled_source, compiled_length]
	if compiled := compiled_padding {
		args << compiled
	}

	return BoundExpr{
		eval_fn:      eval_pad
		op:           e.name
		args:         args
		data:         NamedStringData{e.name, typ}
		typ:          typ
		contains_agg: contains_agg
	}
}

fn eval_pad(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as NamedStringData)
	typ := d.typ
	left := d.name == 'LPAD'
	source := e.args[0].eval(mut conn, data, params)!
	length := e.args[1].eval(mut conn, data, params)!
	mut padding := [` `]
	mut padding_is_null := false
	if e.args.len > 2 {
		value := e.args[2].eval(mut conn, data, params)!
		padding_is_null = value.is_null
		padding = value.string_value().runes()
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 14.a to 14.d
	if source.is_null || length.is_null {
		return new_null_value(.is_varchar).with_type(typ)
	}
	total := if length.typ.typ in [.is_decimal, .is_numeric]
		&& length.numeric_value().f64() > max_character_length {
		i64(max_character_length)
	} else {
		length.as_int()
	}
	if total < 1 {
		return new_typed_string_value(typ, '')
	}
	if padding_is_null {
		return new_null_value(.is_varchar).with_type(typ)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 14.e to 14.j
	chars := source.string_value().runes()
	result_length := int(math.min(total, i64(max_character_length)))
	if result_length <= chars.len {
		// A local, because -autofree does not free a call result that is an
		// argument.
		typed_text := runes_string(chars[..result_length])
		return new_typed_string_value(typ, typed_text)
	}
	if padding.len == 0 {
		return source.with_type(typ)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 14.k to 14.o
	mut pad := []rune{cap: result_length - chars.len}
	for pad.len < result_length - chars.len {
		pad << padding[pad.len % padding.len]
	}
	result := if left {
		runes_string(pad) + runes_string(chars)
	} else {
		runes_string(chars) + runes_string(pad)
	}

	return new_typed_string_value(typ, result)
}

// flag_clob_function flags a <character substring function> or <trim source>
// of a CHARACTER LARGE OBJECT (T050).
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 17
fn (mut c Compiler) flag_clob_function(typ Type) {
	if c.conn.flagging && typ.typ == .is_clob {
		c.conn.flag('T050')
	}
}

// register_string_value_funcs registers LOWER and UPPER. For a CHARACTER LARGE
// OBJECT, they are Feature T050.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 17
fn register_string_value_funcs(mut conn Connection) ! {
	varchar := Type{SQLType.is_varchar, 0, 0, false, false}
	clob := Type{SQLType.is_clob, 0, 0, false, false}

	conn.register_func(Func{'LOWER', [clob], false, func_lower, clob, false, true, ['T050'], [], false})!
	conn.register_func(Func{'UPPER', [clob], false, func_upper, clob, false, true, ['T050'], [], false})!
	conn.register_func(Func{'LOWER', [varchar], false, func_lower, varchar, false, true, [], [], false})!
	conn.register_func(Func{'UPPER', [varchar], false, func_upper, varchar, false, true, [], [], false})!
}

// is_string_value_function reports whether a token is the start of a <string
// value function>.
fn is_string_value_function(token int) bool {
	return token in [token_substring, token_upper, token_lower, token_overlay, token_trim, token_btrim,
		token_ltrim, token_rtrim, token_lpad, token_rpad, token_translate]
}

// string_value_function is a <string value function> (a <character value
// function>).
fn (mut p Parser) string_value_function() !CharacterValueFunction {
	token := p.peek()
	name := p.keyword()
	p.pos++
	p.expect(token_operator_left_paren)!
	match token {
		token_substring {
			value_node := p.character_value_expression()!
			value := p.box[CharacterValueExpression](value_node)
			if p.accept(token_similar) {
				pattern_node := p.character_value_expression()!
				pattern := p.box[CharacterValueExpression](pattern_node)
				p.expect(token_escape)!
				escape_node := p.character_value_expression()!
				escape := p.box[CharacterValueExpression](escape_node)
				p.expect(token_operator_right_paren)!
				p.flag('T581')
				return CharacterValueFunction(new_regular_expression_substring_function(value,
					pattern, escape))
			}
			p.expect(token_from)!
			from_node := p.numeric_value_expression()!
			from := p.box(from_node)
			mut length := ?&NumericValueExpression(none)
			if p.accept(token_for) {
				length_node := p.numeric_value_expression()!
				length = p.box(length_node)
			}
			units := if p.accept(token_using) { p.char_length_units()! } else { '' }
			p.expect(token_operator_right_paren)!
			return CharacterValueFunction(new_character_substring_function(value, from, length,
				units))
		}
		token_upper, token_lower {
			e := p.character_value_expression()!
			p.expect(token_operator_right_paren)!
			return CharacterValueFunction(RoutineInvocation{
				function_name: name
				args:          [ValueExpression(CommonValueExpression(e))]
			})
		}
		token_overlay {
			value_node := p.character_value_expression()!
			value := p.box[CharacterValueExpression](value_node)
			p.expect(token_placing)!
			placing_node := p.character_value_expression()!
			placing := p.box[CharacterValueExpression](placing_node)
			p.expect(token_from)!
			from_node := p.numeric_value_expression()!
			from := p.box(from_node)
			mut length := ?&NumericValueExpression(none)
			if p.accept(token_for) {
				length_node := p.numeric_value_expression()!
				length = p.box(length_node)
			}
			units := if p.accept(token_using) { p.char_length_units()! } else { '' }
			p.expect(token_operator_right_paren)!
			p.flag('T312')
			return CharacterValueFunction(new_overlay_function(value, placing, from, length,
				units))
		}
		token_trim {
			return CharacterValueFunction(p.trim_operands()!)
		}
		token_btrim, token_ltrim, token_rtrim {
			source_node := p.character_value_expression()!
			source := p.box[CharacterValueExpression](source_node)
			mut character := ?&CharacterValueExpression(none)
			if p.accept(token_operator_comma) {
				character_node := p.character_value_expression()!
				character = p.box[CharacterValueExpression](character_node)
			}
			p.expect(token_operator_right_paren)!
			p.flag('T056')
			return CharacterValueFunction(new_multi_character_trim_function(name, source,
				character))
		}
		token_lpad, token_rpad {
			source_node := p.character_value_expression()!
			source := p.box[CharacterValueExpression](source_node)
			p.expect(token_operator_comma)!
			length_node := p.numeric_value_expression()!
			length := p.box(length_node)
			mut padding := ?&CharacterValueExpression(none)
			if p.accept(token_operator_comma) {
				padding_node := p.character_value_expression()!
				padding = p.box[CharacterValueExpression](padding_node)
			}
			p.expect(token_operator_right_paren)!
			p.flag('T055')
			return CharacterValueFunction(new_pad_function(name, source, length, padding))
		}
		else {
			// Room for the three arguments, because -autofree does not free
			// the buffer that a list outgrows.
			mut args := []ValueExpression{cap: 3}
			args << ValueExpression(CommonValueExpression(p.character_value_expression()!))
			for _ in 0 .. 2 {
				p.expect(token_operator_comma)!
				args << ValueExpression(CommonValueExpression(p.character_value_expression()!))
			}
			p.expect(token_operator_right_paren)!
			return CharacterValueFunction(RoutineInvocation{
				function_name: 'TRANSLATE'
				args:          args
			})
		}
	}
}

// trim_operands are the <trim operands> of TRIM, and its right parenthesis.
// FROM without a trim specification or character is not in the standard
// (V404-01).
fn (mut p Parser) trim_operands() !TrimFunction {
	if p.accept(token_from) {
		p.flag(vsql_trim_only_from)
		source_node := p.character_value_expression()!
		source := p.box[CharacterValueExpression](source_node)
		p.expect(token_operator_right_paren)!
		return new_trim_function('BOTH', none, source)
	}

	mut specification := 'BOTH'
	has_specification := p.peek() in [token_leading, token_trailing, token_both]
	if has_specification {
		specification = p.keyword()
		p.pos++
		if p.accept(token_from) {
			source_node := p.character_value_expression()!
			source := p.box[CharacterValueExpression](source_node)
			p.expect(token_operator_right_paren)!
			return new_trim_function(specification, none, source)
		}
	}

	e_node := p.character_value_expression()!
	e := p.box[CharacterValueExpression](e_node)
	if !p.accept(token_from) {
		if has_specification {
			return unhandled()
		}
		p.expect(token_operator_right_paren)!
		return new_trim_function('BOTH', none, e)
	}
	source_node := p.character_value_expression()!
	source := p.box[CharacterValueExpression](source_node)
	p.expect(token_operator_right_paren)!

	return new_trim_function(specification, e, source)
}
