module vsql

import math
import strconv

// ISO/IEC 9075-2:2023, 6.33, <string value function>
//
// This file contains the string functions, such as SUBSTRING and UPPER.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.3.3, Operations involving character strings

type CharacterValueFunction = CharacterSubstringFunction
	| CharacterTransliteration
	| MultiCharacterTrimFunction
	| NormalizeFunction
	| OverlayFunction
	| PadFunction
	| RegexFunction
	| RegularExpressionSubstringFunction
	| RoutineInvocation // <fold>
	| Transcoding
	| TrimFunction

fn (e CharacterValueFunction) pstr(params map[string]Value) string {
	return match e {
		RoutineInvocation, CharacterSubstringFunction, NormalizeFunction, OverlayFunction,
		RegularExpressionSubstringFunction, TrimFunction, MultiCharacterTrimFunction, PadFunction,
		RegexFunction, CharacterTransliteration, Transcoding {
			e.pstr(params)
		}
	}
}

fn (e CharacterValueFunction) compile(mut c Compiler) !BoundExpr {
	mut compiled := match e {
		CharacterSubstringFunction, NormalizeFunction, OverlayFunction,
		RegularExpressionSubstringFunction, TrimFunction, RoutineInvocation,
		MultiCharacterTrimFunction, PadFunction, RegexFunction,
		CharacterTransliteration, Transcoding {
			e.compile(mut c)!
		}
	}

	// A string function of constant operands is a constant expression (see
	// fold). A function with an empty op can have a different value each time
	// (see BoundExpr.op), and a RoutineInvocation already folds itself.
	if !compiled.constant && compiled.op != '' && compiled.args.len > 0
		&& compiled.args.all(it.constant) {
		// An assignment, and not a struct update, because -autofree frees
		// compiled, which a struct update of it would share.
		unsafe {
			compiled.constant = true
		}
		// The check of fold, then fold_always, because -autofree does not free
		// the receiver of fold (fold can return it).
		if c.folds_expr(compiled) {
			return compiled.fold_always(mut c)
		}

		return compiled
	}
	collation := operand_collation(compiled)!
	if collation == compiled.typ.collation {
		return compiled
	}

	return with_collation(compiled, collation)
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

fn (e CharacterSubstringFunction) pstr(params map[string]Value) string {
	mut s := 'SUBSTRING(${e.value.pstr(params)}'

	if from := e.from {
		s += ' FROM ${from.pstr(params)}'
	}

	if @for := e.@for {
		s += ' FOR ${@for.pstr(params)}'
	}

	if e.using != '' {
		s += ' USING ${e.using}'
	}

	return s + ')'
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

	// Locals, because -autofree does not free an array that is an argument.
	values := [compiled_value]
	args := substring_args(values, compiled_from, compiled_for, e.from != none, e.@for != none)

	bound := bound_expr(substring_op('SUBSTRING', e.from != none, e.@for != none, e.using), typ, args, SubstringData{e.from != none, e.@for != none, e.using, typ},
		eval_substring)
	return bound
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
	mut op := name
	if has_from {
		op += ' FROM'
	}
	if has_for {
		op += ' FOR'
	}
	if using != '' {
		op += ' USING ${using}'
	}

	return op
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

	// Locals, because -autofree does not free an array that is an argument.
	values := [compiled_value]
	args := substring_args(values, compiled_from, compiled_for, e.from != none, e.@for != none)

	bound := bound_expr(substring_op('BINARY SUBSTRING', e.from != none, e.@for != none, ''), typ, args, SubstringData{e.from != none, e.@for != none, '', typ},
		eval_binary_substring)
	return bound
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
		return Type{ typ: .is_blob, size: source.size }
	}

	return Type{ typ: .is_varbinary, size: source.size }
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
	mut s := 'OVERLAY(${e.value.pstr(params)} PLACING ${e.placing.pstr(params)} FROM ${e.from.pstr(params)}'
	if @for := e.@for {
		s += ' FOR ${@for.pstr(params)}'
	}

	if e.using != '' {
		s += ' USING ${e.using}'
	}

	return s + ')'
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

	// Locals, because -autofree does not free an array that is an argument.
	values := [untyped_value, untyped_placing]
	args := substring_args(values, compiled_from, compiled_for, true, e.@for != none)

	bound := bound_expr(substring_op('OVERLAY', true, e.@for != none, e.using), typ, args, SubstringData{true, e.@for != none, e.using, typ},
		eval_overlay)
	return bound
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

	// Locals, because -autofree does not free an array that is an argument.
	values := [compiled_value, compiled_placing]
	args := substring_args(values, compiled_from, compiled_for, true, e.@for != none)

	bound := bound_expr(substring_op('BINARY OVERLAY', true, e.@for != none, ''), typ, args, SubstringData{true, e.@for != none, '', typ},
		eval_binary_overlay)
	return bound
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
	// (-autofree does not free the buffer that an element outgrows). The first
	// part is pushed, and not an init of the array. -autofree copies the init
	// value into each element and does not free it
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
	// A local, because -autofree does not free the result of f()! that is a
	// receiver.
	p123 := parse_similar_pattern(r1 + r2 + r3, escape)!
	if !p123.matches(value) {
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
		// Locals, because -autofree does not free a receiver that is not a
		// variable.
		zero := new_binary_value([u8(0)])
		zero.compile(mut c)!
	} else {
		space := new_varchar_value(' ')
		space.compile(mut c)!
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
		return Type{ typ: .is_clob, size: source.size }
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
	mut source := e.args[0].eval(mut conn, data, params)!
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
		// Set in place, because -autofree frees source, which a struct update
		// of it would share.
		source.set_type(typ)
		return source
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

	mut signature := '${compiled_source.typ}, ${compiled_length.typ}'
	if compiled := compiled_padding {
		signature += ', ${compiled.typ}'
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
	mut source := e.args[0].eval(mut conn, data, params)!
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
		// Set in place, because -autofree frees source, which a struct update
		// of it would share.
		source.set_type(typ)
		return source
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 14.k to 14.o
	mut pad := []rune{cap: result_length - chars.len}
	for pad.len < result_length - chars.len {
		pad << padding[pad.len % padding.len]
	}
	// Locals, and not an if expression, because -autofree does not free a
	// call result in a concatenation, or the value of an if expression.
	pad_text := runes_string(pad)
	chars_text := runes_string(chars)
	if left {
		result := pad_text + chars_text
		return new_typed_string_value(typ, result)
	}

	result := chars_text + pad_text
	return new_typed_string_value(typ, result)
}

// NormalizeFunction is NORMALIZE(value [, form [, length ] ]). It returns value
// in a Unicode normalization form, which is NFC if there is no form.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Format
struct NormalizeFunction {
	value &CharacterValueExpression
	// form is none without a <normal form>, which is NFC.
	form ?NormalForm
	// length is none without a <normalize function result length>.
	length ?NormalizeLength
}

fn new_normalize_function(value &CharacterValueExpression, form ?NormalForm, length ?NormalizeLength) NormalizeFunction {
	return NormalizeFunction{value, form, length}
}

// NormalForm is a <normal form> of NORMALIZE.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Format
enum NormalForm {
	nfc
	nfd
	nfkc
	nfkd
}

fn (f NormalForm) str() string {
	return match f {
		.nfc { 'NFC' }
		.nfd { 'NFD' }
		.nfkc { 'NFKC' }
		.nfkd { 'NFKD' }
	}
}

// NormalizeLength is a <normalize function result length>: a length and its
// units. large_object is true when the length has a multiplier, which is part
// of a <character large object length> only.
struct NormalizeLength {
	size         u64
	octets       bool
	large_object bool
}

fn (l NormalizeLength) pstr() string {
	return if l.octets { '${l.size} OCTETS' } else { '${l.size}' }
}

fn (e NormalizeFunction) pstr(params map[string]Value) string {
	mut s := 'NORMALIZE(${e.value.pstr(params)}'
	if form := e.form {
		s += ', ${form.str()}'
		if length := e.length {
			s += ', ${length.pstr()}'
		}
	}

	return s + ')'
}

fn (e NormalizeFunction) compile(mut c Compiler) !BoundExpr {
	compiled_value := e.value.compile(mut c)!

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 18.a
	if !compiled_value.typ.typ.is_string() {
		return sqlstate_42883('function does not exist: NORMALIZE(${compiled_value.typ})')
	}

	// Without a length, the result is a CHARACTER VARYING of the maximum
	// length, or a CHARACTER LARGE OBJECT of the maximum length. A normal form
	// can be longer than the operand: a compatibility decomposition of one
	// code point can be 18 code points.
	//
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 18.c
	is_clob := compiled_value.typ.typ == .is_clob
	mut typ := if is_clob {
		Type{
			typ: .is_clob
		}
	} else {
		new_type('CHARACTER VARYING', max_character_length, 0)
	}
	if length := e.length {
		// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 18.c.i.1 and 18.c.ii.1
		if !is_clob && length.large_object {
			return sqlstate_42601('NORMALIZE result length is not a <character length>')
		}
		if length.size < 1 {
			return sqlstate_42601('NORMALIZE result length must be greater than 0')
		}
		maximum := if is_clob { u64(max_large_object_length) } else { u64(max_character_length) }
		if length.size > maximum {
			return sqlstate_42601('NORMALIZE result length must not be greater than ${maximum}')
		}

		// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 18.c.i.2 and 18.c.ii.2
		typ.size = int(length.size)
		typ.octets = length.octets
	}
	c.flag_clob_function(typ)

	// Without a form, the normal form is NFC.
	//
	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 5.c
	form := e.form or { NormalForm.nfc }

	mut op := 'NORMALIZE ${form.str()}'
	if length := e.length {
		op += ' ${length.pstr()}'
	}

	return bound_expr(op, typ, [compiled_value], NormalizeData{form, typ}, eval_normalize)
}

// NormalizeData is the BoundData of NORMALIZE. The arg is the value.
struct NormalizeData {
	form NormalForm
	typ  Type
}

fn eval_normalize(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as NormalizeData)
	typ := d.typ
	value := e.args[0].eval(mut conn, data, params)!

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 5.b
	if value.is_null {
		return new_null_value(.is_varchar).with_type(typ)
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 5
	s := value.string_value()
	result := match d.form {
		.nfc { normalize_nfc(s) }
		.nfd { normalize_nfd(s) }
		.nfkc { normalize_nfkc(s) }
		.nfkd { normalize_nfkd(s) }
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 5.d
	// A result that is longer than the declared length of the result is an
	// error. A size of 0 is the maximum length of a large object.
	limit := if typ.size == 0 { i64(max_large_object_length) } else { i64(typ.size) }
	actual := if typ.octets { i64(result.len) } else { i64(result.len_utf8()) }
	if actual > limit {
		return sqlstate_22001(Type{
			typ:    typ.typ
			size:   typ.size
			octets: typ.octets
		})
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
	varchar := Type{ typ: SQLType.is_varchar }
	clob := Type{ typ: SQLType.is_clob }

	conn.register_func(Func{'LOWER', [clob], false, func_lower, clob, false, true, ['T050'], [], false})!
	conn.register_func(Func{'UPPER', [clob], false, func_upper, clob, false, true, ['T050'], [], false})!
	conn.register_func(Func{'LOWER', [varchar], false, func_lower, varchar, false, true, [], [], false})!
	conn.register_func(Func{'UPPER', [varchar], false, func_upper, varchar, false, true, [], [], false})!
}

// is_string_value_function reports whether a token is the start of a <string
// value function>.
fn is_string_value_function(token int) bool {
	return token in [token_substring, token_upper, token_lower, token_overlay, token_trim, token_btrim,
		token_ltrim, token_rtrim, token_lpad, token_rpad, token_translate, token_substring_regex,
		token_translate_regex, token_normalize, token_convert]
}

// substring_arguments are the start position, the optional string length and
// the ")" of SUBSTRING with commas (V404-20). The parser already read the
// string and the comma after it. The result is the same as SUBSTRING with FROM
// and FOR, but without USING.
fn (mut p Parser) substring_arguments(value &CharacterValueExpression) !CharacterValueFunction {
	from := p.box_result(p.numeric_value_expression()!)
	mut length := ?&NumericValueExpression(none)
	if p.accept(token_operator_comma) {
		length = p.box_result(p.numeric_value_expression()!)
	}
	p.expect(token_operator_right_paren)!
	return CharacterValueFunction(new_character_substring_function(value, from, length,
		''))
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
			if p.accept(token_operator_comma) {
				p.flag(vsql_substring_commas)
				return p.substring_arguments(value)!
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
		token_normalize {
			// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 18
			// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 8 and 10
			value := p.box_result[CharacterValueExpression](p.character_value_expression()!)
			mut form := ?NormalForm(none)
			mut length := ?NormalizeLength(none)
			if p.accept(token_operator_comma) {
				form = p.normal_form()!
				p.flag('F394')
				if p.accept(token_operator_comma) {
					length = p.normalize_result_length()!
				}
			}
			p.expect(token_operator_right_paren)!
			p.flag('T061')
			return CharacterValueFunction(new_normalize_function(value, form, length))
		}
		token_substring_regex {
			// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 12, 13 and 16
			p.flag('F844')
			return CharacterValueFunction(p.regex_function(name)!)
		}
		token_translate_regex {
			// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 14
			p.flag('F845')
			return CharacterValueFunction(p.regex_function(name)!)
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
			// A local, because -autofree does not free a call result that
			// becomes a sum type.
			function := new_multi_character_trim_function(name, source, character)
			return CharacterValueFunction(function)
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
			// A local, because -autofree does not free a call result that
			// becomes a sum type.
			function := new_pad_function(name, source, length, padding)
			return CharacterValueFunction(function)
		}
		token_convert {
			// transcoding_name flags F695.
			//
			// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 7
			value := p.box_result[CharacterValueExpression](p.character_value_expression()!)
			p.expect(token_using)!
			transcoding := p.transcoding_name()!
			p.expect(token_operator_right_paren)!
			return CharacterValueFunction(Transcoding{value, transcoding})
		}
		else {
			// Room for the three arguments, because -autofree does not free
			// the buffer that a list outgrows.
			mut args := []ValueExpression{cap: 3}
			first := p.character_value_expression()!
			// TRANSLATE with USING is a <character transliteration>, which
			// transliteration_name flags with F695.
			//
			// ISO/IEC 9075-2:2023, 6.33, <string value function>, Conformance Rules, 6
			if p.accept(token_using) {
				transliteration := p.transliteration_name(false)!
				p.expect(token_operator_right_paren)!
				return CharacterValueFunction(CharacterTransliteration{p.box[CharacterValueExpression](first), transliteration})
			}
			args << ValueExpression(CommonValueExpression(first))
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

// normal_form is the <normal form> of NORMALIZE.
fn (mut p Parser) normal_form() !NormalForm {
	form := match p.peek() {
		token_nfc { NormalForm.nfc }
		token_nfd { NormalForm.nfd }
		token_nfkc { NormalForm.nfkc }
		token_nfkd { NormalForm.nfkd }
		else { return unhandled() }
	}
	p.pos++

	return form
}

// normalize_result_length is a <normalize function result length>: a length, an
// optional multiplier of a <large object length>, and optional units.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Format
fn (mut p Parser) normalize_result_length() !NormalizeLength {
	digits := p.unsigned_integer()!
	multiplier := match p.peek() {
		token_k { u64(1024) }
		token_m { u64(1048576) }
		token_g { u64(1073741824) }
		token_t { u64(1099511627776) }
		token_p { u64(1125899906842624) }
		else { u64(0) }
	}
	large_object := multiplier > 0
	if large_object {
		p.pos++
	}
	mut octets := false
	if p.peek() in [token_characters, token_octets] {
		octets = p.peek() == token_octets
		p.pos++
		p.flag('T062')
	}

	// Locals, because -autofree does not free a call result that is an argument.
	length := if large_object {
		large_object_length(digits, multiplier)
	} else {
		digits.clone()
	}
	number := length.all_before(' ')
	characters := strconv.parse_uint(number, 10, 64) or { max_u64 }

	return NormalizeLength{characters, octets, large_object}
}

// SUBSTRING_REGEX(pattern IN subject) CHARACTER VARYING is the characters of a
// match, from the start position. It is the match number OCCURRENCE (from 1),
// or its capture group number GROUP (0 is the whole match). It is NULL if
// there is no such match or group, or if the start position is not in the
// subject.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 4
fn eval_substring_regex(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as RegexData)
	null := new_null_value(.is_varchar).with_type(d.typ)
	occurrence := e.args[4].eval(mut conn, data, params)!
	group := e.args[5].eval(mut conn, data, params)!
	o := d.operands(mut conn, e, data, params)!

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 4.b.i
	if o.is_null || occurrence.is_null || group.is_null {
		return null
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 4.b.ii to 4.b.v
	occ := substring_position(d.name, 'regex occurrence', occurrence)!
	cap := substring_position(d.name, 'regex capture group', group)!
	if occ < 1 || cap < 0 || o.out_of_range || cap > o.regex.groups {
		return null
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 4.b.vi
	start, end := o.match_range(occ, int(cap)) or { return null }
	if start < 0 {
		return null
	}

	found := o.chars[start..end].string()
	return new_typed_string_value(d.typ, found)
}

// TRANSLATE_REGEX(pattern IN subject WITH replacement) CHARACTER VARYING is
// the subject with matches replaced, from the start position. It replaces each
// match, or only the match number OCCURRENCE (from 1). It is the subject if
// there is no such match. It is NULL if the start position is not in the
// subject.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 9
fn eval_translate_regex(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as RegexData)
	null := new_null_value(.is_varchar).with_type(d.typ)
	occurrence := e.args[4].eval(mut conn, data, params)!
	replacement := e.args[5].eval(mut conn, data, params)!
	o := d.operands(mut conn, e, data, params)!

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 9.b.i, 9.b.ii, 9.b.iii and 9.b.iv.2.A.I
	if o.is_null || replacement.is_null || (!d.all && occurrence.is_null) || o.out_of_range {
		return null
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 9.b.iv.1
	mut matches := o.regex.match_vectors(o.chars, o.start)
	if !d.all {
		// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 9.b.iv.2.A.II
		occ := substring_position(d.name, 'regex occurrence', occurrence)!
		if occ < 1 || occ > matches.len {
			unchanged := o.chars.string()
			return new_typed_string_value(d.typ, unchanged)
		}
		matches = [matches[occ - 1]]
	}

	// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 9.b.iv.2.A.III and 9.b.iv.2.B
	// Locals, because -autofree does not free a call result that is an argument
	// or a receiver.
	with := replacement.string_value()
	replaced := o.regex.replace(o.chars, matches, with)!
	result := replaced.string()
	return new_typed_string_value(d.typ, result)
}

// A CharacterTransliteration is TRANSLATE(value USING name). value is a
// reference because V stores a sum type's value inline.
struct CharacterTransliteration {
	value &CharacterValueExpression
	name  Identifier
}

fn (e CharacterTransliteration) pstr(params map[string]Value) string {
	return 'TRANSLATE(${e.value.pstr(params)} USING ${e.name})'
}

// compile finds the transliteration, and its function. The result is a
// CHARACTER VARYING of the maximum length (or a CHARACTER LARGE OBJECT, for
// one), with the target character set of the transliteration. A function that
// create_function registered can have a different value each time, so it
// cannot be in a CHECK constraint.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 11, 11.a, 11.b.i, 11.b.ii and 11.c
fn (e CharacterTransliteration) compile(mut c Compiler) !BoundExpr {
	compiled := e.value.compile(mut c)!
	name := c.conn.resolve_catalog_identifier(e.name)!
	translation := c.conn.translation(name)!
	mut func := builtin_transliteration_func(translation.function_name)
	is_external := translation.function_schema == vsql_schema_name
	if is_external {
		// Locals, because -autofree does not free a struct literal or a call
		// result that is an argument.
		designator := SpecificRoutineDesignator{
			name:      Identifier{
				schema_name: vsql_schema_name
				entity_name: translation.function_name
			}
			arg_types: translation.arg_types
		}
		func = c.conn.designated_function(designator)!
		function_sql := routine_designator_sql(func)
		c.check_deterministic('TRANSLATE with ${function_sql}')!
	}
	if !compiled.typ.typ.is_string() {
		return sqlstate_42883('function does not exist: TRANSLATE(${compiled.typ} USING ${e.name})')
	}

	// UTF8 is the character set of a type without one.
	typ := Type{
		typ:           if compiled.typ.typ == .is_clob { SQLType.is_clob } else { .is_varchar }
		size:          if compiled.typ.typ == .is_clob { 0 } else { max_character_length }
		character_set: if translation.target == utf8_character_set_name {
			''
		} else {
			translation.target
		}
	}

	arg_type := own_value(func.arg_types[0])

	return BoundExpr{
		eval_fn:      eval_transliteration
		op:           if is_external { '' } else { 'TRANSLATE USING ${translation.function_name}' }
		args:         [compiled]
		data:         TransliterationData{func.func, arg_type, is_external, typ}
		typ:          typ
		contains_agg: compiled.contains_agg
	}
}

// TransliterationData is the function of a TRANSLATE, see
// CharacterTransliteration.compile.
struct TransliterationData {
	func fn (FunctionContext, []Value) !Value = unsafe { nil }
	// arg_type is the type of the parameter of func.
	arg_type    Type
	is_external bool
	typ         Type
}

// eval_transliteration calls the function of the transliteration with the
// value. vsql assigns the value to the parameter of a function that
// create_function registered.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 8, 8.a, 8.b and 8.c
fn eval_transliteration(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as TransliterationData)
	value := e.args[0].eval(mut conn, data, params)!
	if value.is_null {
		return Value{
			typ:     d.typ
			is_null: true
		}
	}
	arg := if d.is_external {
		cast(mut conn, value, d.arg_type)!
	} else {
		value
	}

	// A local, because -autofree does not free an array literal that is an
	// argument.
	args := [arg]
	call := d.func
	mut result := call(FunctionContext{ conn: conn }, args)!

	// Set in place, because -autofree frees result, which a struct update
	// of it would share.
	result.set_type(d.typ)
	return result
}

// builtin_transcodings are the names of the transcodings, which are in the
// INFORMATION_SCHEMA. Every character set has the UTF8 form of use, so UTF8 is
// the only transcoding. It does not change the value.
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, General Rules, 22
const builtin_transcodings = ['UTF8']

// A Transcoding is CONVERT(value USING name).
struct Transcoding {
	value &CharacterValueExpression
	name  string
}

fn (e Transcoding) pstr(params map[string]Value) string {
	return 'CONVERT(${e.value.pstr(params)} USING ${e.name})'
}

// transcoding_name is a <transcoding name>, which is flagged with F695. It is
// in the INFORMATION_SCHEMA, so its schema can only be INFORMATION_SCHEMA.
//
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Syntax Rules, 11
// ISO/IEC 9075-2:2023, 5.4, Names and identifiers, Conformance Rules, 11
fn (mut p Parser) transcoding_name() !string {
	name := new_table_identifier(p.local_or_schema_qualified_name()!.identifier)!
	p.flag('F695')
	if name.schema_name !in ['', information_schema_name] {
		return sqlstate_42601('transcoding ${name} must be in INFORMATION_SCHEMA')
	}
	if name.entity_name !in builtin_transcodings {
		return sqlstate_42704('transcoding', '${information_schema_name}.${name.entity_name}')
	}

	return name.entity_name
}

// compile gives the result a CHARACTER VARYING of the maximum length (or a
// CHARACTER LARGE OBJECT, for one) in UTF8. vsql permits a CONVERT in any
// value expression, not only in a select list.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, Syntax Rules, 10, 10.b, 10.c.i, 10.c.ii and 10.d
fn (e Transcoding) compile(mut c Compiler) !BoundExpr {
	compiled := e.value.compile(mut c)!
	if !compiled.typ.typ.is_string() {
		return sqlstate_42883('function does not exist: CONVERT(${compiled.typ} USING ${e.name})')
	}
	typ := Type{
		typ:  if compiled.typ.typ == .is_clob { SQLType.is_clob } else { .is_varchar }
		size: if compiled.typ.typ == .is_clob { 0 } else { max_character_length }
	}

	return BoundExpr{
		eval_fn:      eval_transcoding
		op:           'CONVERT USING ${e.name}'
		args:         [compiled]
		data:         typ
		typ:          typ
		contains_agg: compiled.contains_agg
	}
}

// eval_transcoding returns the value with the type of the result, because
// the UTF8 transcoding does not change it.
//
// ISO/IEC 9075-2:2023, 6.33, <string value function>, General Rules, 10, 10.a and 10.b
fn eval_transcoding(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	value := e.args[0].eval(mut conn, data, params)!

	return value.with_type(e.typ)
}
