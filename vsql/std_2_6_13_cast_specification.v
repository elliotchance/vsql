module vsql

import strings

// ISO/IEC 9075-2:2023, 6.13, <cast specification>
//
// This file contains CAST, which converts a value to a different data type.
//
// The concept is in:
//
// ISO/IEC 9075-2:2023, 4.13, Data conversions

type CastOperand = NullSpecification | ValueExpression

fn (e CastOperand) pstr(params map[string]Value) string {
	return match e {
		ValueExpression, NullSpecification {
			e.pstr(params)
		}
	}
}

fn (e CastOperand) compile(mut c Compiler) !BoundExpr {
	match e {
		ValueExpression, NullSpecification {
			return e.compile(mut c)!
		}
	}
}

// expr is a reference because a CastOperand can contain a CastSpecification,
// and V stores a sum type's value inline.
struct CastSpecification {
	expr   &CastOperand
	target Type
	// domain is the name of the domain or the distinct type to cast to, or
	// empty. target is not used if there is a name, because compile finds the
	// type.
	domain Identifier
	// template is the <cast template> (FORMAT) of a cast between a datetime and
	// a character string (T839).
	template ?DatetimeTemplate
}

fn new_cast_specification(expr &CastOperand, target Type) CastSpecification {
	return CastSpecification{
		expr:   expr
		target: target
	}
}

// new_cast_to_domain is a CAST to a domain, or to target if domain is empty.
fn new_cast_to_domain(expr &CastOperand, target Type, domain Identifier) CastSpecification {
	return CastSpecification{
		...new_cast_specification(expr, target)
		domain: domain
	}
}

fn (e CastSpecification) pstr(params map[string]Value) string {
	target := if e.domain.entity_name == '' { e.target.str() } else { e.domain.storage_sql() }
	if template := e.template {
		return 'CAST(${e.expr.pstr(params)} AS ${target} FORMAT ${template})'
	}

	return 'CAST(${e.expr.pstr(params)} AS ${target})'
}

fn (e CastSpecification) compile(mut c Compiler) !BoundExpr {
	check_data_type(e.target)!
	if e.domain.entity_name != '' {
		if typ := c.cast_distinct_type(e.domain) {
			return CastSpecification{
				...e
				target: typ.data_type()
				domain: Identifier{}
			}.compile(mut c)
		}
		domain := c.cast_domain(e.domain)!
		cast := CastSpecification{
			...e
			target: domain.typ
			domain: Identifier{}
		}.compile(mut c)!

		return domain.compile_constraints(mut c, cast)
	}
	if e.target.collation & collation_unresolved != 0 {
		return CastSpecification{
			...e
			target: Type{
				...e.target
				collation: c.resolve_collation(e.target.collation)!
			}
		}.compile(mut c)
	}

	if template := e.template {
		return e.compile_template(mut c, template)
	}

	// CAST(NULL AS T) is the null value of type T (General Rule 2). The NULL has
	// no type of its own to cast from.
	if e.expr is NullSpecification {
		return BoundExpr{
			eval_fn:      eval_cast_null
			op:           'CAST NULL'
			data:         CastData{e.target}
			typ:          e.target
			contains_agg: false
		}
	}

	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xv
	compiled_expr := c.with_type(e.expr.compile(mut c)!, e.target)

	// A user-defined cast replaces the value (S211), so it can cast between
	// types that CAST cannot. It is used before the check of the types.
	if !compiled_expr.null_parameter {
		scope := c.enter_definition_schema()
		found := c.conn.user_defined_cast(compiled_expr.typ, e.target, false)
		c.leave_definition_schema(scope)
		if user_cast := found {
			return user_cast.compile(mut c, compiled_expr, e.target)!
		}
	}

	// A Syntax Rule tells if a CAST between the types is possible. Thus vsql
	// checks it here, not when it casts a value, also if all of the values are
	// the null value. A dynamic parameter that is the null value has no
	// declared type of its own.
	if !compiled_expr.null_parameter {
		check_cast(compiled_expr.typ, e.target)!
	}

	// ISO/IEC 9075-2:2023, 6.13, <cast specification>, Conformance Rules, 1 and 3
	if c.conn.flagging && compiled_expr.typ.typ.is_lob() {
		c.conn.flag('T042')
	}

	// A datetime without a time zone gets the time zone of the session, and a
	// TIME becomes a TIMESTAMP on the CURRENT_DATE (General Rules 18 and 19).
	//
	// ISO/IEC 9075-2:2023, 9.16, Potential sources of non-determinism, Syntax Rules, 1.d
	from := compiled_expr.typ
	if (e.target.has_time_zone() && !from.has_time_zone())
		|| (from.typ in [.is_time_with_time_zone, .is_time_without_time_zone]
			&& e.target.typ in [.is_timestamp_with_time_zone, .is_timestamp_without_time_zone]) {
		c.check_deterministic('CAST from ${from} to ${e.target}')!
	}

	// A CAST to a string can add a warning, so it has no op. A character set
	// can make the cast an error, so it is in the op (see same_expr).
	op := if e.target.typ.is_string() && e.target.character_set == '' {
		''
	} else {
		'CAST AS ${e.target}'
	}

	return BoundExpr{
		eval_fn:      eval_cast
		op:           op
		args:         [compiled_expr]
		data:         CastData{e.target}
		typ:          e.target
		contains_agg: compiled_expr.contains_agg
		reads_box:    compiled_expr.reads_box
		// A CAST to a character or binary string can add a warning. fold adds
		// it again for each row.
		constant:     compiled_expr.constant
	}.fold(mut c)
}

// CastData is the BoundData of a CAST: its target type, which has the
// character set (see Type.character_set).
struct CastData {
	target Type
}

fn eval_cast_null(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := e.data as CastData

	return Value{
		typ:     d.target
		is_null: true
	}
}

fn eval_cast(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := e.data as CastData
	value := e.args[0].eval(mut conn, data, params)!
	result := cast_specification(mut conn, value, d.target)!
	// Only SQL_CHARACTER limits the characters, so vsql does not make the text
	// of the value for the other character sets.
	if !result.is_null && d.target.character_set == sql_character_set_name {
		text := result.str()
		check_character_set_characters(d.target.character_set, text)!
	}

	return result
}

// compile_template compiles a CAST with a <cast template> (FORMAT). It can cast
// only a datetime to a character string, or a character string to a datetime.
// A dynamic parameter that is cast to a datetime is the longest character
// string. Thus a value that is too long does not match the template (vsql does
// not truncate it to fit).
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, Syntax Rules, 4
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 11.e.i.1, 12.e.i.1, 14.a.i, 16.a.i, 17.a.i, 18.a.i and 19.a.i
fn (e CastSpecification) compile_template(mut c Compiler, template DatetimeTemplate) !BoundExpr {
	if e.expr is NullSpecification {
		return sqlstate_42601('NULL cannot be cast with a FORMAT')
	}

	mut compiled_expr := e.expr.compile(mut c)!
	if e.target.uses_time() {
		c.set_type(mut compiled_expr, Type{
			typ:  .is_varchar
			size: max_character_length
		})
	}

	from := compiled_expr.typ
	to := e.target
	if from.uses_time() && to.typ.is_string() {
		template.check_format_target(from, to)!
	} else if from.typ.is_string() && to.uses_time() {
		template.check_parse_source(from, to)!
		if !template.is_deterministic(to) {
			c.check_deterministic('CAST with a FORMAT that uses the current date')!
		}
	} else {
		return sqlstate_42601('CAST from ${from} to ${to} cannot have a FORMAT')
	}

	return BoundExpr{
		eval_fn:      eval_cast_template
		args:         [compiled_expr]
		data:         CastTemplateData{template, e.target}
		typ:          e.target
		contains_agg: compiled_expr.contains_agg
	}
}

// CastTemplateData is the BoundData of a CAST with a FORMAT.
struct CastTemplateData {
	template DatetimeTemplate
	target   Type
}

fn eval_cast_template(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as CastTemplateData)
	value := e.args[0].eval(mut conn, data, params)!
	if value.is_null {
		return Value{
			typ:     d.target
			is_null: true
		}
	}

	if d.target.uses_time() {
		return d.template.parse_datetime(mut conn, value.string_value(), d.target)!
	}

	return formatted_character_value(d.template.format_datetime(value.time_value()),
		d.target)!
}

// formatted_character_value is the formatted string s as the character string
// type to. vsql adds spaces to a CHAR to fill it. A string that is too long is
// an error (vsql does not truncate it with a warning).
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 11.e.ii and 12.e.ii
fn formatted_character_value(s string, to Type) !Value {
	if s.len > to.size {
		return sqlstate_22001(to)
	}

	return Value{
		...new_character_value(if to.typ == .is_character {
			s + ' '.repeat(to.size - s.len)
		} else {
			s
		})
		typ: to
	}
}

// cast is CAST ( v AS target ), see the General Rules of 6.13, <cast
// specification>. Unlike store_assignment, a string can be cast to a number or
// datetime, and a string that is too long is truncated with a warning.
pub fn (mut conn Connection) cast(value Value, target Type) !Value {
	check_data_type(target)!
	// This is not part of a statement, so it has its own statement timestamp
	// (for the date of a TIME that is cast to a TIMESTAMP).
	conn.set_statement_timestamp()

	return cast_specification(mut conn, value, target)
}

// CastKind is the kind of a type in the table of the types that can be cast
// to each other.
enum CastKind {
	number
	character
	date
	time
	timestamp
	boolean
	binary
	interval_year_month
	interval_day_time
	json
}

fn cast_kind(t SQLType) CastKind {
	return match t {
		.is_character, .is_varchar, .is_clob { .character }
		.is_binary, .is_varbinary, .is_blob { .binary }
		.is_interval_year_month { .interval_year_month }
		.is_interval_day_time { .interval_day_time }
		.is_date { .date }
		.is_time_with_time_zone, .is_time_without_time_zone { .time }
		.is_timestamp_with_time_zone, .is_timestamp_without_time_zone { .timestamp }
		.is_boolean { .boolean }
		.is_json { .json }
		else { .number }
	}
}

// check_cast returns 42846 if a value of type from can never be cast to type
// to. Any type can be cast to and from a character string, or to its own kind
// of type. Otherwise only a DATE and a TIME can be cast to a TIMESTAMP, and a
// TIMESTAMP to a DATE or a TIME.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, Syntax Rules, 7
fn check_cast(from Type, to Type) ! {
	if from.distinct != to.distinct {
		return check_distinct_cast(from, to)
	}
	from_kind := cast_kind(from.typ)
	to_kind := cast_kind(to.typ)

	// An interval can be cast to and from a character string, and to and from an
	// exact numeric when it has only one field (Syntax Rules 8 and 9).
	intervals := [CastKind.interval_year_month, .interval_day_time]
	if (from_kind in intervals && to.typ in exact_numeric_types
		&& from.interval_qualifier().start == from.interval_qualifier().end)
		|| (to_kind in intervals && from.typ in exact_numeric_types
			&& to.interval_qualifier().start == to.interval_qualifier().end)
		|| (from_kind in intervals && to_kind == .character)
		|| (to_kind in intervals && from_kind == .character) {
		return
	}

	// A binary string or an interval can be cast only to its own kind of type.
	// A DECFLOAT can be cast only to or from a number or a character string.
	// These limits stay until vsql has the other casts. A JSON can be cast only
	// to a JSON (the table has "Y" only for JS to JS).
	if from_kind in [.binary, .interval_year_month, .interval_day_time, .json]
		|| to_kind in [.binary, .interval_year_month, .interval_day_time, .json] {
		if from_kind == to_kind {
			return
		}

		return sqlstate_42846(from, to)
	}

	if from_kind == to_kind || from_kind == .character || to_kind == .character
		|| (from_kind in [.date, .time] && to_kind == .timestamp)
		|| (from_kind == .timestamp && to_kind in [.date, .time]) {
		return
	}

	return sqlstate_42846(from, to)
}

// cast_character_to_character casts a character string to CHAR(n) or
// VARCHAR(n). A store assignment is different: here a string that is too long
// becomes shorter with a warning (01004), not an error. The warning occurs if
// one of the removed characters is not <truncating whitespace>.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 11 and 12
fn cast_character_to_character(mut conn Connection, v Value, to Type) Value {
	mut s := v.string_value()
	if to.octets {
		return cast_character_to_octets(mut conn, s, to)
	}
	chars := s.runes()
	if to.size > 0 && chars.len > to.size {
		if !chars[to.size..].all(is_truncating_whitespace(it)) {
			conn.add_warning(sqlstate_01004())
		}
		s = chars[..to.size].string()
	}

	if to.typ == .is_character && chars.len < to.size {
		s += strings.repeat(` `, to.size - chars.len)
	}

	return Value{
		typ: to
		v:   InternalValue{
			string_value: s
		}
	}
}

// cast_character_to_octets casts a character string to CHAR(n OCTETS) or
// VARCHAR(n OCTETS). This is the same as for a length in characters, but the
// length is in octets (UTF-8 bytes). A string that is too long ends at the
// last whole character that fits. vsql adds spaces to a CHARACTER to fill n
// octets (thus a character that does not fit becomes spaces).
//
// ISO/IEC 9075-2:2023, 6.1, <data type>, Syntax Rules, 16.b.i and 16.b.ii
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 11 and 12
fn cast_character_to_octets(mut conn Connection, s string, to Type) Value {
	mut result := s
	if s.len > to.size {
		mut end := to.size
		for end > 0 && (s[end] & 0xC0) == 0x80 {
			end--
		}
		if !s[end..].bytes().all(it == ` `) {
			conn.add_warning(sqlstate_01004())
		}
		result = s[..end]
	}
	if to.typ == .is_character && result.len < to.size {
		result += strings.repeat(` `, to.size - result.len)
	}

	return Value{
		typ: to
		v:   InternalValue{
			string_value: result
		}
	}
}

// cast_binary_to_binary casts a binary string to BINARY(n), BINARY VARYING(n)
// or BINARY LARGE OBJECT(n). A store assignment is different: here a value
// that is too long becomes shorter with a warning (01004), also if the removed
// octets are X'00'. vsql adds X'00' to a BINARY to fill it. A large value that
// fits stays as it is, so vsql does not read it.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 13
fn cast_binary_to_binary(mut conn Connection, v Value, to Type) !Value {
	length := binary_length(to)
	octets := v.octet_length()
	if v.is_large && to.typ == .is_blob && octets <= length {
		return v.with_type(to)
	}

	mut s := v.string_value()

	// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 13.a.ii and 13.b.ii
	if octets > length {
		conn.add_warning(sqlstate_01004())
		s = s[..length]
	}

	// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 13.a.iii
	if to.typ == .is_binary && s.len < length {
		s += strings.repeat(0, length - s.len)
	}

	return new_binary_string_value(to.typ, s).with_type(to)
}

// cast_character_to_decfloat casts a character string to a DECFLOAT. It
// removes the <truncating whitespace> at the start and end. The remaining
// string must be a <signed numeric literal>. vsql rounds it to the precision of
// the DECFLOAT. Here an approximate numeric literal keeps all of its digits,
// which is different from the other numbers.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 10.b
fn cast_character_to_decfloat(v Value, to Type) !Value {
	s := trim_truncating_whitespace(v.string_value())
	if numeric_literal_kind(s) == .invalid {
		return sqlstate_22018()
	}

	return new_decfloat_value_from_decfloat(to, new_decfloat_from_string(s.trim_left('+'), to.size)!)
}

// cast_character_to_boolean casts a character string to a BOOLEAN. It ignores
// the spaces at the start and end. The remaining string must be a <boolean
// literal> (TRUE, FALSE or UNKNOWN, in upper or lower case). UNKNOWN is the
// null value.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 21.a
fn cast_character_to_boolean(v Value) !Value {
	return match v.string_value().trim(' ').to_upper_ascii() {
		'TRUE' { new_boolean_value(true) }
		'FALSE' { new_boolean_value(false) }
		'UNKNOWN' { new_unknown_value() }
		else { return sqlstate_22018() }
	}
}

// cast_boolean_to_character casts a BOOLEAN to 'TRUE' or 'FALSE'. If the
// target is too short, it is an error (22018). This is different from other
// strings, which vsql truncates.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 11.f and 12.f
fn cast_boolean_to_character(mut conn Connection, v Value, to Type) !Value {
	s := if v.bool_value() == .is_true { 'TRUE' } else { 'FALSE' }
	if to.size > 0 && s.len > to.size {
		return sqlstate_22018()
	}

	return cast_character_to_character(mut conn, new_varchar_value(s), to)
}

// cast_string_to_datetime converts a character string to a DATE, TIME or
// TIMESTAMP. It ignores the spaces at the start and end. The remaining string
// must be an unquoted datetime string (such as "2022-06-30") or a datetime
// literal (such as "DATE '2022-06-30'") for the target type, and it must be
// valid. vsql adds or removes a time zone the same as for a CAST between the
// datetime types. A time zone that is out of range is an invalid time zone
// displacement value (22009), not an invalid datetime format (22007).
//
// ISO/IEC 9075-2:2023, 6.1, <data type>, General Rules, 8
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, General Rules, 14.a, 16.a,
// 17.a, 18.a and 19.a
fn cast_string_to_datetime(mut conn Connection, v Value, to Type) !Value {
	s := v.string_value().trim(' ')
	if to.typ != .is_date {
		keyword := if to.typ in [.is_time_with_time_zone, .is_time_without_time_zone] {
			'TIME'
		} else {
			'TIMESTAMP'
		}
		unquoted := unquote_datetime_literal(s, keyword)
		if has_time_zone(unquoted) {
			time_zone_displacement(unquoted)!
		}
	}
	value := match to.typ {
		.is_date {
			new_date_value(unquote_datetime_literal(s, 'DATE')) or { return sqlstate_22007() }
		}
		.is_time_with_time_zone, .is_time_without_time_zone {
			new_time_value(unquote_datetime_literal(s, 'TIME')) or { return sqlstate_22007() }
		}
		else {
			new_timestamp_value(unquote_datetime_literal(s, 'TIMESTAMP')) or {
				return sqlstate_22007()
			}
		}
	}

	return cast(mut conn, 'for CAST', value, to)!
}

// unquote_datetime_literal returns the datetime string of a datetime literal
// (such as "2022-06-30" from "DATE '2022-06-30'") if s is a literal that starts
// with keyword. If not, it returns s with no change, and vsql checks s as an
// unquoted datetime string. The keyword must be the keyword of the target
// type. Thus a CAST of a DATE literal to a TIMESTAMP is not possible.
//
// ISO/IEC 9075-2:2023, 5.3, <literal>, Format
fn unquote_datetime_literal(s string, keyword string) string {
	if s.len < keyword.len || s[..keyword.len].to_upper() != keyword {
		return s
	}

	// All white space can be between the keyword and the string, but a comment
	// cannot, because this is a string, not SQL.
	rest := s[keyword.len..].runes()
	mut start := 0
	for start < rest.len && is_white_space(rest[start]) {
		start++
	}
	quoted := rest[start..].string()
	if quoted.len < 2 || quoted[0] != `'` || quoted[quoted.len - 1] != `'` {
		return s
	}

	// A datetime string never has a quote. Thus vsql keeps a quote (from a
	// doubled quote), and the string becomes not valid.
	return quoted[1..quoted.len - 1]
}

// cast_target is a <cast target>, which is a type, or the name of a domain or a
// distinct type (the other one is empty). The type can have a <collate clause> if collate is true.
//
// ISO/IEC 9075-2:2023, 6.13, <cast specification>, Syntax Rules, 1.a
fn (mut p Parser) cast_target(collate bool) !(Type, Identifier) {
	domain := p.user_defined_type_name()!
	if domain.entity_name != '' {
		p.cast_type_names << domain
		return Type{}, domain
	}
	if collate {
		return p.collated_data_type(true)!, domain
	}

	return p.predefined_type_and_character_set()!, domain
}

// cast_specification is a <cast specification>. A FORMAT is flagged with T839
// (and the features of its template).
fn (mut p Parser) cast_specification() !CastSpecification {
	p.expect(token_cast)!
	p.expect(token_operator_left_paren)!
	operand := if p.peek() == token_null && p.peek_at(1) != token_operator_double_colon {
		p.pos++
		new_ref[CastOperand](CastOperand(NullSpecification{}))
	} else {
		new_ref[CastOperand](CastOperand(p.value_expression()!))
	}
	p.expect(token_as)!
	// A <data type> of a CAST cannot have a <collate clause> in the standard,
	// so vsql flags it as V303-02.
	//
	// ISO/IEC 9075-2:2023, 6.13, <cast specification>, Syntax Rules, 1.b
	target, domain := p.cast_target(true)!
	if !target.collation.is_default() {
		p.flag(vsql_cast_collate)
	}
	if p.accept(token_operator_right_paren) {
		return new_cast_to_domain(operand, target, domain)
	}

	p.expect(token_format)!
	template_text := p.character_string_literal()!
	p.expect(token_operator_right_paren)!
	p.flag('T839')
	template := parse_datetime_template(template_text.string_value())!
	for feature in template.features() {
		p.flag(feature)
	}

	return CastSpecification{
		...new_cast_to_domain(operand, target, domain)
		template: template
	}
}

// cast_specification is CAST ( value AS target ) for a target that vsql
// already checked.
fn cast_specification(mut conn Connection, value Value, target Type) !Value {
	if value.is_null {
		return Value{
			typ:     target
			is_null: true
		}
	}

	if value.typ.typ.is_string() && target.uses_time() {
		return cast_string_to_datetime(mut conn, value, target)!
	}

	if value.typ.typ.is_string() && target.typ.is_string() {
		return cast_character_to_character(mut conn, value, target)
	}

	if value.typ.typ.is_binary_string() && target.typ.is_binary_string() {
		return cast_binary_to_binary(mut conn, value, target)!
	}

	if value.typ.typ.is_string() && target.typ == .is_decfloat {
		return cast_character_to_decfloat(value, target)!
	}

	if value.typ.typ.is_string() && target.typ == .is_boolean {
		return cast_character_to_boolean(value)!
	}

	if value.typ.typ == .is_boolean && target.typ.is_string() {
		return cast_boolean_to_character(mut conn, value, target)!
	}

	if value.typ.typ.is_string() && target.typ.is_interval() {
		return cast_character_to_interval(value, target)!
	}

	if value.typ.typ in exact_numeric_types && target.typ.is_interval() {
		return cast_exact_numeric_to_interval(value, target)!
	}

	if value.typ.typ.is_interval() && target.typ in exact_numeric_types {
		return cast(mut conn, 'for CAST', cast_interval_to_exact_numeric(value), target)!
	}

	result := cast(mut conn, 'for CAST', value, target)!

	// The declared type of a CAST is the target type (Syntax Rule 2), even if
	// the value is shorter.
	if target.typ.is_string() {
		return Value{
			...result
			typ: target
		}
	}

	return result
}
