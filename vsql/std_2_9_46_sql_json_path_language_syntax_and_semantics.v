module vsql

import math
import math.big

// ISO/IEC 9075-2:2023, 9.46
//
// This file contains the parser and the evaluator of an SQL/JSON path, such as
// 'lax $.items[0].price * 2'. The result of a path is an SQL/JSON sequence,
// which is zero or more SQL/JSON items. vsql keeps each item as a node of the
// JSONB encoding (see jsonb.v). An item that is in the context item is a part
// of its encoding, not a copy.
//
// vsql supports these parts of the language:
//
// - Lax mode and strict mode (Feature T831).
// - The context item ($), the variables of the PASSING clause ($name) and the
//   literals (numbers, strings, true, false and null).
// - A member accessor (.key or ."key"), and the wildcard member accessor (.*,
//   Feature T834).
// - An array accessor ([1], [last] or [1 to last]), with more than one
//   subscript ([0, 2 to 3], Feature T833), and the wildcard array accessor
//   ([*]).
// - A filter expression (?(@.price > 10), Feature T835). Its predicate can use
//   exists, the comparison operators, like_regex (Feature T837), starts with
//   (Feature T836), is unknown, !, && and ||.
// - The item methods type(), size(), double(), ceiling(), floor(), abs(),
//   datetime() and keyvalue() (Feature T832).
// - The item methods bigint(), boolean(), date(), decimal(), integer(),
//   number(), string(), time(), time_tz(), timestamp() and timestamp_tz()
//   (Features T865 to T878).
// - The arithmetic operators (+, -, *, / and %), and parentheses.
//
// The concepts are in:
//
// ISO/IEC 9075-2:2023, 4.48.5, Overview of SQL/JSON path language

// JsonPathOp is the kind of a JsonPathNode.
enum JsonPathOp {
	literal         // a literal (node)
	context_item    // $
	named_variable  // $key
	last            // last, in a subscript
	current_item    // @, in a filter
	member          // args[0].key
	wildcard_member // args[0].*
	wildcard_array  // args[0][*]
	subscript       // args[0][args[1], ...], where each args[i] is a range
	range           // args[0], or args[0] to args[1], in a subscript list
	filter          // args[0] ? (args[1])
	method          // args[0].key(), an item method
	plus            // +args[0]
	minus           // -args[0]
	add             // args[0] + args[1]
	subtract        // args[0] - args[1]
	multiply        // args[0] * args[1]
	divide          // args[0] / args[1]
	modulo          // args[0] % args[1]
	// The predicates, which are only in a filter.
	exists      // exists (args[0])
	compare     // args[0] key args[1], where key is ==, !=, <, >, <= or >=
	like_regex  // args[0] like_regex regex
	starts_with // args[0] starts with args[1]
	is_unknown  // (args[0]) is unknown
	not         // !args[0]
	and         // args[0] && args[1]
	or          // args[0] || args[1]
}

// JsonPathNode is a <JSON path wff>, or a part of one. template is the
// template of datetime(). to is the implicit datetime type of the template, or
// the type that an item method such as integer() casts to. regex is the
// pattern and the flags of a like_regex.
struct JsonPathNode {
	template ?DatetimeTemplate
	regex    XqueryRegex
	to       Type
	op       JsonPathOp
	node     []u8   // the node of a literal
	key      string // the key of a member accessor, the name of a variable, or a comparison operator
	args     []JsonPathNode
}

// JsonPath is a <JSON path expression>. text is the path as it was written.
// strict is true for strict mode, and false for lax mode. features is the
// features of the SQL standard that the path uses, for the SQL flagger.
// initials is the names of the variables that are after starts with.
struct JsonPath {
	text     string
	strict   bool
	wff      JsonPathNode
	features []string
	initials []string
}

// JsonPathParser reads the tokens of an SQL/JSON path. names is the names of
// the variables of the PASSING clause. subscripts is the number of subscripts
// that contain the current token, and filters is the number of filters.
struct JsonPathParser {
	tokens []JsonPathToken
	names  []string
mut:
	pos        int
	subscripts int
	filters    int
	features   []string
	initials   []string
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
	strict := p.accept_name('strict')
	if strict {
		p.feature('T831')
	} else if !p.accept_name('lax') {
		return json_path_error('expected lax or strict', mode.pos)
	}
	wff := p.wff()!
	if p.peek().kind != .end {
		return p.unexpected()
	}

	return JsonPath{text, strict, wff, p.features, p.initials}
}

// feature adds the feature of the SQL standard to the features that the path
// uses.
fn (mut p JsonPathParser) feature(name string) {
	if name !in p.features {
		p.features << name
	}
}

// peek is the next token, without reading it.
//
// It is a pointer, because -autofree does not free a copy that is only read.
// The tokens do not change after tokenize_json_path.
fn (p &JsonPathParser) peek() &JsonPathToken {
	return unsafe { &p.tokens[p.pos] }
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

// unexpected is the error for the next token, which the parser cannot read. The
// receiver is mut. -autofree copies a value receiver to the heap when a
// reference to it is taken, and does not free the copy
// (https://github.com/vlang/v/issues/34345).
fn (mut p JsonPathParser) unexpected() IError {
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
		// A local, because -autofree makes the list before the call, and does
		// not free it when the call fails.
		right := p.multiplicative()!
		left = JsonPathNode{
			op:   op
			args: [left, right]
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
// of member accessors, array accessors and filters. A key cannot start with
// "$", because that is a variable.
fn (mut p JsonPathParser) accessor() !JsonPathNode {
	mut e := p.primary()!
	for {
		if p.accept('?') {
			p.expect('(')!
			p.filters++
			predicate := p.predicate()!
			p.filters--
			p.expect(')')!
			p.feature('T835')
			e = JsonPathNode{
				op:   .filter
				args: [e, predicate]
			}
			continue
		}

		if p.accept('.') {
			if p.accept('*') {
				p.feature('T834')
				e = JsonPathNode{
					op:   .wildcard_member
					args: [e]
				}
				continue
			}
			token := p.peek()
			if token.kind == .name && p.next_is('(') {
				e = p.item_method(e)!
				continue
			}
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
		// A local, because -autofree makes the list before the call, and does
		// not free it when the call fails.
		first := p.range()!
		mut args := [e, first]
		for p.accept(',') {
			p.feature('T833')
			args << p.range()!
		}
		p.subscripts--
		p.expect(']')!
		e = JsonPathNode{
			op:   .subscript
			args: args
		}
	}
}

// next_is is true if the token after the next token is the punctuator c.
fn (p &JsonPathParser) next_is(c string) bool {
	next := p.tokens[p.pos + 1] or { return false }
	return next.kind == .punctuator && next.text == c
}

// json_path_methods is the item methods that vsql supports, and the feature of
// each one. Each item method also needs Feature T832.
const json_path_methods = {
	'type':         'T832'
	'size':         'T832'
	'double':       'T832'
	'ceiling':      'T832'
	'floor':        'T832'
	'abs':          'T832'
	'datetime':     'T832'
	'keyvalue':     'T832'
	'bigint':       'T865'
	'boolean':      'T866'
	'date':         'T867'
	'decimal':      'T868'
	'integer':      'T870'
	'number':       'T871'
	'string':       'T872'
	'time':         'T873'
	'time_tz':      'T874'
	'timestamp':    'T876'
	'timestamp_tz': 'T877'
}

// json_cast_methods is the item methods that cast an item to an SQL type (see
// json_item_cast).
const json_cast_methods = ['bigint', 'boolean', 'date', 'decimal', 'integer', 'number', 'string',
	'time', 'time_tz', 'timestamp', 'timestamp_tz']

// item_method is a <JSON item method> after base, such as size(). The features
// of the path are:
//
// - The feature of the method (see json_path_methods).
// - The features of the template of datetime(), which is a <datetime template>
//   (Syntax Rules, 10).
// - The features of the type that the method casts to, as in a CAST. For
//   example, time_tz() needs Feature F411.
fn (mut p JsonPathParser) item_method(base JsonPathNode) !JsonPathNode {
	token := p.peek()
	feature := json_path_methods[token.text] or {
		return json_path_error('unknown item method ${token.text}()', token.pos)
	}
	p.pos += 2
	p.feature('T832')
	p.feature(feature)

	mut template := ?DatetimeTemplate(none)
	mut to := Type{}
	match token.text {
		'datetime' {
			if p.peek().kind == .string {
				t := parse_datetime_template(p.peek().text)!
				p.pos++
				to = json_datetime_type(t)!
				for f in t.features() {
					p.feature(f)
				}
				template = t
			}
		}
		'bigint' {
			p.feature('T071')
			to = new_type('BIGINT', 0, 0)
		}
		'boolean' {
			p.feature('T031')
			to = new_type('BOOLEAN', 0, 0)
		}
		'date' {
			to = new_type('DATE', 0, 0)
		}
		'decimal' {
			to = p.json_method_decimal_type()!
		}
		'integer' {
			to = new_type('INTEGER', 0, 0)
		}
		'number' {
			to = new_decfloat_type(max_decfloat_precision)!
		}
		'string' {
			to = json_value_type
		}
		'time', 'time_tz', 'timestamp', 'timestamp_tz' {
			to = p.json_method_datetime_type(token.text)!
		}
		else {}
	}
	p.expect(')')!

	return JsonPathNode{
		op:       .method
		key:      token.text
		args:     [base]
		template: template
		to:       to
	}
}

// unsigned_integer reads an <unsigned integer>, such as the precision of
// decimal().
fn (mut p JsonPathParser) unsigned_integer() !string {
	token := p.peek()
	if token.kind != .number || !token.text.bytes().all(it.is_digit()) {
		return p.unexpected()
	}
	p.pos++

	return token.text
}

// json_method_decimal_type is the type of decimal(), which can have a precision
// and a scale (Feature T869). It is a DECIMAL, with the same rules as a
// DECIMAL in a CAST.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.6.C.XII.1.b
fn (mut p JsonPathParser) json_method_decimal_type() !Type {
	if p.peek().kind != .number {
		return new_type('DECIMAL', 0, 0)
	}

	p.feature('T869')
	precision := p.unsigned_integer()!
	mut scale := '0'
	if p.accept(',') {
		scale = p.unsigned_integer()!
	}
	t := parse_type_with_precision('DECIMAL', precision, scale)!
	check_data_type(t)!

	return t
}

// json_method_datetime_type is the type of time(), time_tz(), timestamp() or
// timestamp_tz(). The method can have a precision (Feature T875 or T878). As
// in a CAST, the precision of a TIME is 0 and the precision of a TIMESTAMP is
// 6 if there is no precision. Another precision also needs Feature F555, as in
// a CAST.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.6.C.XVI to 11.g.ii.6.C.XIX
fn (mut p JsonPathParser) json_method_datetime_type(name string) !Type {
	is_time := !name.starts_with('timestamp')
	mut precision := if is_time { '0' } else { '6' }
	if p.peek().kind == .number {
		p.feature(if is_time { 'T875' } else { 'T878' })
		precision = p.unsigned_integer()!
		if precision.int() != 0 && (is_time || precision.int() != 6) {
			p.feature('F555')
		}
	}

	tz := name.ends_with('_tz')
	if tz {
		p.feature('F411')
	}
	if is_time {
		return parse_time_prec_tz_type(precision, tz)!
	}

	return parse_timestamp_prec_tz_type(precision, tz)!
}

// json_datetime_type is the implicit datetime type of the template of
// datetime(). A template with a date and a time is a TIMESTAMP. A template with
// a time zone is WITH TIME ZONE, and must have a time. The precision is the
// number of digits of the fraction.
//
// ISO/IEC 9075-2:2023, 9.46, Syntax Rules, 10.a to 10.f
fn json_datetime_type(t DatetimeTemplate) !Type {
	dated := t.parts.any(it.kind in [.year, .rounded_year, .month, .day_of_month, .day_of_year])
	timed := t.parts.any(it.kind in [.hour_12, .hour_24, .minute, .second_of_minute, .second_of_day,
		.fraction, .am_pm])
	zoned := t.parts.any(it.kind in [.time_zone_hour, .time_zone_minute])
	if zoned && !timed {
		return template_error(t.text, 'a template with a time zone must have a time')
	}
	if !dated && !timed {
		return template_error(t.text, 'a template of datetime() must have a date or a time')
	}

	precision := t.fractional_precision().str()
	if dated && timed {
		return parse_timestamp_prec_tz_type(precision, zoned)!
	}
	if timed {
		return parse_time_prec_tz_type(precision, zoned)!
	}

	return new_type('DATE', 0, 0)
}

// range is a <JSON subscript>: a wff, or a wff to a wff.
fn (mut p JsonPathParser) range() !JsonPathNode {
	// A local, because -autofree leaks the array when the call fails (vlang/v#34160).
	first := p.wff()!
	mut args := [first]
	if p.accept_name('to') {
		args << p.wff()!
	}

	return JsonPathNode{
		op:   .range
		args: args
	}
}

// primary is a <JSON path primary>. A number with an exponent is approximate,
// and other numbers are exact. An exact number is kept as its SQL value, so
// "1." is 1 and ".50" is 0.50. A hexadecimal integer is an exact integer
// (Feature T840).
//
// ISO/IEC 9075-2:2023, 9.46, Syntax Rules, 4, 5 and 6
// ISO/IEC 9075-2:2023, 9.45, Syntax Rules, 4
// ISO/IEC 9075-2:2023, 9.45, General Rules, 1
fn (mut p JsonPathParser) primary() !JsonPathNode {
	token := p.peek()
	p.pos++
	match token.kind {
		.number {
			if is_json_path_hex(token.text) {
				p.feature('T840')
				n := big.integer_from_radix(token.text[2..], 16)!
				return json_path_literal(jsonb_number_node(n.str(), true, false)!)
			}
			if token.text.contains_any('eE') {
				node := jsonb_number_node(token.text, false, true)!
				return json_path_literal(node)
			}
			// Locals, because -autofree does not free a call result that is an
			// argument.
			number := new_numeric_value(token.text)
			node := jsonb_number_node_of(number)!
			return json_path_literal(node)
		}
		.string {
			if token.text == '' {
				return json_path_literal([jsonb_empty_string])
			}
			node := jsonb_string_node(jsonb_string, token.text)
			return json_path_literal(node)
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
				// - SR 5
				if p.filters == 0 {
					return json_path_error('@ must be in a filter expression', token.pos)
				}
				return JsonPathNode{
					op: .current_item
				}
			}
		}
		.end {}
	}

	p.pos--
	return p.unexpected()
}

// predicate is a <JSON path predicate>, which is a <JSON boolean
// disjunction>. A predicate can only be in a filter.
fn (mut p JsonPathParser) predicate() !JsonPathNode {
	mut left := p.conjunction()!
	for p.accept('||') {
		left = JsonPathNode{
			op:   .or
			args: [left, p.conjunction()!]
		}
	}

	return left
}

// conjunction is a <JSON boolean conjunction>.
fn (mut p JsonPathParser) conjunction() !JsonPathNode {
	mut left := p.negation()!
	for p.accept('&&') {
		// A local, because -autofree makes the list before the call, and does
		// not free it when the call fails.
		right := p.negation()!
		left = JsonPathNode{
			op:   .and
			args: [left, right]
		}
	}

	return left
}

// negation is a <JSON boolean negation>. Only a delimited predicate can be
// after "!".
fn (mut p JsonPathParser) negation() !JsonPathNode {
	if p.accept('!') {
		// A local, because -autofree makes the list before the call, and does
		// not free it when the call fails.
		arg := p.delimited()!
		return JsonPathNode{
			op:   .not
			args: [arg]
		}
	}

	return p.predicate_primary()!
}

// at_exists is true if the next tokens are "exists (".
fn (p &JsonPathParser) at_exists() bool {
	if p.pos + 1 >= p.tokens.len {
		return false
	}
	// A reference, because -autofree frees a copy of the token (see next_is).
	next := unsafe { &p.tokens[p.pos + 1] }
	return p.peek().kind == .name && p.peek().text == 'exists' && next.kind == .punctuator
		&& next.text == '('
}

// delimited is a <JSON delimited predicate>: "exists (wff)" or "(predicate)".
fn (mut p JsonPathParser) delimited() !JsonPathNode {
	if p.at_exists() {
		p.pos += 2
		e := p.wff()!
		p.expect(')')!
		return JsonPathNode{
			op:   .exists
			args: [e]
		}
	}

	p.expect('(')!
	e := p.predicate()!
	p.expect(')')!
	return e
}

// predicate_primary is a <JSON predicate primary>. A "(" can be the start of
// a predicate, such as "(@ > 1) is unknown", or of a wff, such as "(@ + 1) >
// 2". The parser first reads a predicate, then it reads a wff if that fails.
fn (mut p JsonPathParser) predicate_primary() !JsonPathNode {
	if p.at_exists() {
		return p.delimited()!
	}

	if p.peek().kind == .punctuator && p.peek().text == '(' {
		pos, subscripts, filters := p.pos, p.subscripts, p.filters
		if e := p.delimited() {
			if p.accept_name('is') {
				if !p.accept_name('unknown') {
					return p.unexpected()
				}
				return JsonPathNode{
					op:   .is_unknown
					args: [e]
				}
			}
			token := p.peek()
			if !(token.kind == .punctuator && token.text in json_path_comparison_operators)
				&& !(token.kind == .name && token.text in ['like_regex', 'starts']) {
				return e
			}
		} else {
			// V never frees an error
			// (https://github.com/vlang/v/issues/33843).
			drop_error(err)
		}
		p.pos, p.subscripts, p.filters = pos, subscripts, filters
	}

	return p.non_delimited()!
}

// json_path_comparison_operators is the operators of a <JSON comparison
// predicate>. "<>" is the same as "!=".
const json_path_comparison_operators = ['==', '!=', '<>', '<', '>', '<=', '>=']

// non_delimited is a <JSON non-delimited predicate> that starts with a wff: a
// comparison, a like_regex or a starts with. The comparison operators are not
// associative, so "1 < 2 < 3" is an error.
//
// ISO/IEC 9075-2:2023, 9.46, Syntax Rules, 7 and 8
fn (mut p JsonPathParser) non_delimited() !JsonPathNode {
	left := p.wff()!
	token := p.peek()
	if token.kind == .punctuator && token.text in json_path_comparison_operators {
		p.pos++
		// A local, because -autofree makes the list before the call, and does
		// not free it when the call fails.
		right := p.wff()!
		return JsonPathNode{
			op:   .compare
			key:  if token.text == '<>' { '!=' } else { token.text }
			args: [left, right]
		}
	}
	if p.accept_name('like_regex') {
		p.feature('T837')
		return JsonPathNode{
			op:    .like_regex
			regex: p.like_regex()!
			args:  [left]
		}
	}
	if p.accept_name('starts') {
		if !p.accept_name('with') {
			return p.unexpected()
		}
		p.feature('T836')

		// - SR 8. The type of a variable is checked when the <JSON API
		// common syntax> is compiled.
		initial := p.peek()
		if initial.kind != .string && !(initial.kind == .name && initial.text.len > 1
			&& initial.text.starts_with('$')) {
			return p.unexpected()
		}
		right := p.primary()!
		if right.op == .named_variable && right.key !in p.initials {
			p.initials << right.key
		}
		return JsonPathNode{
			op:   .starts_with
			args: [left, right]
		}
	}

	return p.unexpected()
}

// like_regex is the <JSON like_regex pattern> and the optional <JSON like_regex
// flags> after like_regex. Each is a string. The pattern must be an XQuery
// regular expression, and the flags must be an XQuery option flag. Thus, a
// path that is not valid is a syntax error, before it is evaluated.
//
// ISO/IEC 9075-2:2023, 9.46, Syntax Rules, 7
fn (mut p JsonPathParser) like_regex() !XqueryRegex {
	pattern := p.peek()
	if pattern.kind != .string {
		return p.unexpected()
	}
	p.pos++

	mut flags := XqueryFlags{}
	if p.accept_name('flag') {
		token := p.peek()
		if token.kind != .string {
			return p.unexpected()
		}
		p.pos++
		flags = parse_xquery_flags(token.text) or {
			return json_path_xquery_error('invalid XQuery option flag', err, token.pos)
		}
	}

	return parse_xquery_regex(pattern.text, flags) or {
		return json_path_xquery_error('invalid XQuery regular expression', err, pattern.pos)
	}
}

// json_path_xquery_error is the json_path_error for err, and frees err.
fn json_path_xquery_error(message string, err IError, pos int) IError {
	// Locals, because -autofree does not free a call result in an
	// interpolation.
	reason := err.msg()
	text := '${message}: ${reason}'
	drop_error(err)
	return json_path_error(text, pos)
}

fn json_path_literal(node []u8) JsonPathNode {
	return JsonPathNode{
		op:   .literal
		node: node
	}
}

// JsonPathData is the values that a path can use:
//
// - root is the node of the context item.
// - vars is the SQL/JSON sequence of each variable of the PASSING clause, by
//   its name.
// - errors is the error of each variable that does not have a sequence (see
//   JsonApiInput).
// - conn is the connection, for a cast and the time zone of the session.
// - objects is the number of objects that keyvalue() made.
//
// Each JsonPathEnv of an evaluation points to the same JsonPathData. Thus, a
// new JsonPathEnv does not copy the nodes.
struct JsonPathData {
	root   []u8
	vars   map[string][][]u8
	errors &JsonVariableErrors = unsafe { nil }
	conn   &Connection         = unsafe { nil }
mut:
	objects i64
}

// JsonPathEnv is the environment of the evaluation of a node:
//
// - data has the values of the evaluation (see JsonPathData).
// - strict is true in strict mode.
// - current is the node of @, the item that the innermost filter tests.
struct JsonPathEnv {
	data    &JsonPathData = unsafe { nil }
	strict  bool
	current JsonItem
}

// JsonItem is an SQL/JSON item of a sequence. id is the id of the node for
// keyvalue() (see json_item_keyvalue), or -1 if the path made the node. Each
// part of a node gets its id from the id of the node and its position in the
// node. The id is not the address of the node, because -autofree copies a
// node when it puts it in a sequence.
struct JsonItem {
	node []u8
	id   i64 = -1
}

// part is the node at the position at of item (see JsonItem).
fn (item JsonItem) part(at int) JsonItem {
	return JsonItem{
		node: item.node[at..at + jsonb_node_size(item.node, at)]
		id:   if item.id < 0 { -1 } else { item.id + at }
	}
}

// json_nodes is the node of each item of seq.
fn json_nodes(seq []JsonItem) [][]u8 {
	mut nodes := [][]u8{cap: seq.len}
	for i in 0 .. seq.len {
		nodes << seq[i].node
	}

	return nodes
}

// eval is the SQL/JSON sequence of the path for the values of env.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 9, 10, 13 and 14
fn (path JsonPath) eval(env JsonPathEnv) ![][]u8 {
	items := path.wff.eval(JsonPathEnv{ ...env, strict: path.strict }, -1)!
	return json_nodes(items)
}

// eval is the SQL/JSON sequence of the node. last is the last subscript of
// the current array, which is the array of the innermost subscript that
// contains the node.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11
fn (n JsonPathNode) eval(env JsonPathEnv, last int) ![]JsonItem {
	match n.op {
		.literal {
			// - GR 11.e
			return [JsonItem{
				node: n.node
			}]
		}
		.context_item {
			// - GR 11.a. The context item is already a JSON.
			return [JsonItem{
				node: env.data.root
				id:   0
			}]
		}
		.named_variable {
			// - GR 11.b.ii. The variable is already an SQL/JSON sequence, or
			// its error.
			if err := env.data.errors.find(n.key) {
				return err
			}
			return env.variable_items(n.key)
		}
		.last {
			// - GR 11.d
			return [JsonItem{
				node: jsonb_number_node(last.str(), true, false)!
			}]
		}
		.current_item {
			// - GR 11.c
			return [env.current]
		}
		.member {
			// - GR 11.g.ii.1. In lax mode, an array is unwrapped, and an item
			// that is not an object (or has no member with the key) is
			// skipped. In strict mode, it is an error.
			mut seq := []JsonItem{}
			for item in n.args[0].eval_unwrapped(env, last)! {
				if at := jsonb_member_at(item.node, n.key) {
					seq << item.part(at)
				} else if env.strict {
					return sqlstate_2203a()
				}
			}
			return seq
		}
		.wildcard_member {
			// - GR 11.g.ii.2. In lax mode, an array is unwrapped, and an item
			// that is not an object is skipped. In strict mode, it is an
			// error. The values are in the order of the text, and a key can
			// be more than once.
			mut seq := []JsonItem{}
			for item in n.args[0].eval_unwrapped(env, last)! {
				if !jsonb_is_object(item.node) {
					if env.strict {
						return sqlstate_2203c()
					}
					continue
				}
				for at in jsonb_text_member_offsets(item.node) {
					seq << item.part(at)
				}
			}
			return seq
		}
		.wildcard_array {
			// - GR 11.g.ii.4. In lax mode, an item that is not an array is
			// wrapped in an array. In strict mode, it is an error.
			mut seq := []JsonItem{}
			for item in n.args[0].eval(env, last)! {
				if env.strict && !jsonb_is_array(item.node) {
					return sqlstate_22039()
				}
				seq << json_path_wrap(item)
			}
			return seq
		}
		.subscript {
			return n.eval_subscript(env, last)!
		}
		.filter {
			// - GR 11.g.ii.5. In lax mode, an array is unwrapped. An item is
			// in the result if the predicate is True for it.
			mut seq := []JsonItem{}
			for item in n.args[0].eval_unwrapped(env, last)! {
				if n.args[1].test(JsonPathEnv{ ...env, current: item }, last) == .is_true {
					seq << item
				}
			}
			return seq
		}
		.method {
			return n.eval_method(env, last)!
		}
		.plus, .minus {
			return n.eval_unary(env, last)!
		}
		else {
			// +, -, *, / or %. The parser puts a range only in a subscript,
			// and a predicate only in a filter, so they are not here.
			return n.eval_arithmetic(env, last)!
		}
	}
}

// eval_unwrapped is the SQL/JSON sequence of the node. In lax mode, each array
// in the sequence is replaced by its elements.
fn (n JsonPathNode) eval_unwrapped(env JsonPathEnv, last int) ![]JsonItem {
	seq := n.eval(env, last)!
	if env.strict {
		return seq
	}

	return json_path_unwrap(seq)
}

// json_path_wrap is the elements of Wrap(item): the elements of an array, or
// the item alone.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 7
fn json_path_wrap(item JsonItem) []JsonItem {
	if !jsonb_is_array(item.node) {
		return [item]
	}

	offsets := jsonb_element_offsets(item.node)
	mut elements := []JsonItem{cap: offsets.len}
	for at in offsets {
		elements << item.part(at)
	}

	return elements
}

// json_path_unwrap is Unwrap(seq): each array in the sequence is replaced by
// its elements.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 8
fn json_path_unwrap(seq []JsonItem) []JsonItem {
	mut unwrapped := []JsonItem{cap: seq.len}
	for item in seq {
		unwrapped << json_path_wrap(item)
	}

	return unwrapped
}

// eval_subscript is an array accessor. In lax mode, an item that is not an
// array is wrapped in an array. A subscript that is not in the array is
// skipped. In strict mode, these are errors. The subscripts are evaluated for
// each array, because last is different for each one. The elements are in the
// order of the subscripts, so "[1, 0]" is the second element, then the first.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.3
fn (n JsonPathNode) eval_subscript(env JsonPathEnv, last int) ![]JsonItem {
	mut seq := []JsonItem{}
	for item in n.args[0].eval(env, last)! {
		if env.strict && !jsonb_is_array(item.node) {
			return sqlstate_22039()
		}
		elements := json_path_wrap(item)
		// The loop is by index, because -autofree copies the node that a loop
		// reads. The sequences are locals, because it does not free a call
		// result that is an argument.
		for i_range in 1 .. n.args.len {
			range := &n.args[i_range]
			from_seq := range.args[0].eval(env, elements.len - 1)!
			from := json_path_subscript(from_seq)!
			to_seq := range.args[range.args.len - 1].eval(env, elements.len - 1)!
			to := json_path_subscript(to_seq)!
			if env.strict && (from < 0 || to >= elements.len || from > to) {
				return sqlstate_22033()
			}
			for i := math.max(from, 0); i <= to && i < elements.len; i++ {
				seq << elements[i]
			}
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
fn json_path_subscript(seq []JsonItem) !int {
	if seq.len != 1 || !jsonb_is_number(seq[0].node) {
		return sqlstate_22033()
	}

	// A local, because -autofree does not free a call result that is only the
	// receiver of a method that reads it through a pointer
	// (https://github.com/vlang/v/issues/35802).
	scalar := jsonb_scalar_value(seq[0].node)
	return int(math.clamp(math.trunc(scalar.as_f64()!), -1, max_i32))
}

// eval_unary is + or - before an operand. In lax mode, an array is unwrapped.
// Each item must be a number. The error is 2203B (SQL/JSON number not found).
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.h
fn (n JsonPathNode) eval_unary(env JsonPathEnv, last int) ![]JsonItem {
	seq := n.args[0].eval_unwrapped(env, last)!
	for item in seq {
		if !jsonb_is_number(item.node) {
			return sqlstate_2203b()
		}
	}
	if n.op == .plus {
		return seq
	}

	mut negated := []JsonItem{cap: seq.len}
	for item in seq {
		value := jsonb_scalar_value(item.node)
		// A local, because -autofree does not free an "if" expression that is
		// an argument.
		negated_value := if value.typ.typ == .is_double_precision {
			new_double_precision_value(-value.f64_value())
		} else {
			new_numeric_value_from_numeric(value.numeric_value().neg())
		}
		negated << JsonItem{
			node: jsonb_number_node_of(negated_value)!
		}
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
fn (n JsonPathNode) eval_arithmetic(env JsonPathEnv, last int) ![]JsonItem {
	mut a := n.args[0].eval(env, last)!
	mut b := n.args[1].eval(env, last)!
	if !env.strict && n.op in [.multiply, .divide, .modulo] {
		a = json_path_unwrap(a)
		b = json_path_unwrap(b)
	}
	if a.len != 1 || b.len != 1 || !jsonb_is_number(a[0].node) || !jsonb_is_number(b[0].node) {
		return sqlstate_22038()
	}

	mut x := jsonb_scalar_value(a[0].node)
	mut y := jsonb_scalar_value(b[0].node)
	if x.typ.typ == .is_double_precision || y.typ.typ == .is_double_precision {
		x = new_double_precision_value(x.as_f64()!)
		y = new_double_precision_value(y.as_f64()!)
		z := match n.op {
			.add { binary_double_precision_plus_double_precision(unsafe { nil }, x, y)! }
			.subtract { binary_double_precision_minus_double_precision(unsafe { nil }, x, y)! }
			.multiply { binary_double_precision_multiply_double_precision(unsafe { nil }, x, y)! }
			.divide { binary_double_precision_divide_double_precision(unsafe { nil }, x, y)! }
			else { json_path_modulus(func_mod, x, y)! }
		}
		return [JsonItem{
			node: jsonb_number_node_of(z)!
		}]
	}

	z := match n.op {
		.add { binary_numeric_plus_numeric(unsafe { nil }, x, y)! }
		.subtract { binary_numeric_minus_numeric(unsafe { nil }, x, y)! }
		.multiply { binary_numeric_multiply_numeric(unsafe { nil }, x, y)! }
		.divide { binary_numeric_divide_numeric(unsafe { nil }, x, y)! }
		else { json_path_modulus(func_mod_numeric, x, y)! }
	}

	return [JsonItem{
		node: jsonb_number_node_of(z)!
	}]
}

// eval_method is an item method. In lax mode, an array is unwrapped, except by
// type() and size(). The result is the result of the method for each item, in
// order.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.6
fn (n JsonPathNode) eval_method(env JsonPathEnv, last int) ![]JsonItem {
	mut items := n.args[0].eval(env, last)!
	if !env.strict && n.key !in ['type', 'size'] {
		items = json_path_unwrap(items)
	}

	mut seq := []JsonItem{cap: items.len}
	for item in items {
		if n.key == 'keyvalue' {
			seq << json_item_keyvalue(env, item)!
			continue
		}
		node := match n.key {
			'type' { json_path_string(json_item_type(item.node)) }
			'size' { json_item_size(env, item.node)! }
			'double' { json_item_double(env, item.node)! }
			'ceiling', 'floor', 'abs' { json_item_number_function(n.key, item.node)! }
			'datetime' { n.json_item_datetime(env, item.node)! }
			else { n.json_item_cast(env, item.node)! }
		}
		seq << JsonItem{
			node: node
		}
	}

	return seq
}

// json_item_cast is the result of an item method that casts the item to the
// SQL type n.to, such as integer() or date(). The method only accepts some
// kinds of item. Another item is an error:
//
// - bigint(), decimal(), integer() and number() accept a number or a string.
//   The error is 22036 (non-numeric SQL/JSON item).
// - boolean() accepts a Boolean or a string. The error is 2202V (non-Boolean
//   SQL/JSON item).
// - date() accepts a string. The error is 2202W (non-date SQL/JSON item).
// - string() accepts a string, a number or a Boolean. The error is 2202X
//   (non-string SQL/JSON item).
// - time() accepts a string, and time_tz() accepts a number or a string. The
//   error is 2202Y (non-time SQL/JSON item).
// - timestamp() accepts a string, and timestamp_tz() accepts a number or a
//   string. The error is 2202Z (non-timestamp SQL/JSON item).
//
// An error of the cast is the error of the path. The result is the SQL/JSON
// item of the value, as for a variable. These are implementation-defined:
//
// - number() casts to DECFLOAT(34). Thus a number keeps its fraction, and a
//   number with an exponent (such as 1E+40) is approximate (see
//   json_path_number).
// - string() casts to VARCHAR(10485760), the same as JSON_VALUE.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.6.C.IX to 11.g.ii.6.C.XIX
fn (n JsonPathNode) json_item_cast(env JsonPathEnv, item []u8) ![]u8 {
	kind := json_path_scalar_kind(item)
	match n.key {
		'boolean' {
			if kind !in ['boolean', 'string'] {
				return sqlstate_2202v()
			}
		}
		'date' {
			if kind != 'string' {
				return sqlstate_2202w()
			}
		}
		'string' {
			if kind !in ['string', 'number', 'boolean'] {
				return sqlstate_2202x()
			}
		}
		'time', 'time_tz' {
			if kind != 'string' && (n.key == 'time' || kind != 'number') {
				return sqlstate_2202y()
			}
		}
		'timestamp', 'timestamp_tz' {
			if kind != 'string' && (n.key == 'timestamp' || kind != 'number') {
				return sqlstate_2202z()
			}
		}
		else {
			if kind !in ['number', 'string'] {
				return sqlstate_22036()
			}
		}
	}

	mut conn := unsafe { env.data.conn }
	// A local, because -autofree does not free the heap memory of a Value.
	mut value := jsonb_scalar_value(item)
	v := cast_specification(mut conn, value, n.to) or {
		$if autofree {
			unsafe { value.free() }
		}
		return err
	}
	value.free_unless_shared(v)
	// A local and a copy of the item, because -autofree does not free a call
	// result that is indexed.
	items := json_path_variable(mut conn, v, false, .unspecified)!
	return items[0].clone()
}

// json_item_type is the result of type() for the item.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.6.C.I
fn json_item_type(item []u8) string {
	if jsonb_is_number(item) {
		return 'number'
	}

	return match item[0] {
		jsonb_null { 'null' }
		jsonb_false, jsonb_true { 'boolean' }
		jsonb_empty_string, jsonb_string { 'string' }
		jsonb_empty_array, jsonb_array { 'array' }
		jsonb_empty_object, jsonb_object { 'object' }
		else { json_datetime_type_name(jsonb_datetime_type(item).typ) }
	}
}

// json_datetime_type_name is the result of type() for a datetime of the type.
fn json_datetime_type_name(t SQLType) string {
	return match t {
		.is_date { 'date' }
		.is_time_without_time_zone { 'time without time zone' }
		.is_time_with_time_zone { 'time with time zone' }
		.is_timestamp_without_time_zone { 'timestamp without time zone' }
		else { 'timestamp with time zone' }
	}
}

// json_item_size is the result of size() for the item: the number of elements
// of an array, or 1 for another item in lax mode. In strict mode, an item that
// is not an array is an error. The error is 22039 (SQL/JSON array not found).
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.6.C.II
fn json_item_size(env JsonPathEnv, item []u8) ![]u8 {
	if jsonb_is_array(item) {
		return jsonb_number_node(jsonb_elements(item).len.str(), true, false)!
	}
	if env.strict {
		return sqlstate_22039()
	}

	return [jsonb_small_integer + 1]
}

// json_item_double is the result of double() for the item: a number or a
// string cast to DOUBLE PRECISION. Another item is an error. The error is
// 22036 (non-numeric SQL/JSON item). An error of the cast is the error of the
// path.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.6.C.III
fn json_item_double(env JsonPathEnv, item []u8) ![]u8 {
	if json_path_scalar_kind(item) !in ['number', 'string'] {
		return sqlstate_22036()
	}

	mut conn := unsafe { env.data.conn }
	// Locals, because -autofree does not free a call result that is an argument.
	scalar := jsonb_scalar_value(item)
	double := cast_specification(mut conn, scalar, new_type('DOUBLE PRECISION', 0, 0))!
	return jsonb_number_node_of(double)!
}

// json_item_number_function is the result of ceiling(), floor() or abs() for
// the item, which must be a number. It is the same as the SQL function. The
// error is 22036 (non-numeric SQL/JSON item).
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.6.C.IV, 11.g.ii.6.C.V and 11.g.ii.6.C.VI
fn json_item_number_function(name string, item []u8) ![]u8 {
	if !jsonb_is_number(item) {
		return sqlstate_22036()
	}

	ctx := FunctionContext{
		conn: unsafe { nil }
	}
	x := [jsonb_scalar_value(item)]
	approximate := x[0].typ.typ == .is_double_precision
	// A local, because -autofree does not free a call result that is an argument.
	result := json_number_function(name, ctx, x, approximate)!
	return jsonb_number_node_of(result)!
}

// json_number_function calls the function that json_item_number_function needs.
fn json_number_function(name string, ctx FunctionContext, x []Value, approximate bool) !Value {
	match name {
		'ceiling' {
			if approximate {
				return func_ceil(ctx, x)!
			}
			return func_ceil_numeric(ctx, x)!
		}
		'floor' {
			if approximate {
				return func_floor(ctx, x)!
			}
			return func_floor_numeric(ctx, x)!
		}
		else {
			if approximate {
				return func_abs(ctx, x)!
			}
			return func_abs_numeric(ctx, x)!
		}
	}
}

// json_item_datetime is the result of datetime() for the item, which must be a
// string. The error is 22031 (invalid argument for SQL/JSON datetime
// function).
//
// - With a template, the string is converted to the implicit datetime type of
//   the template, like a CAST with a FORMAT. An error of the conversion is
//   22031.
// - Without a template, the string must be a date, a time or a timestamp, as
//   in a literal (such as '2024-01-31' or '12:30:00+05:00'). The result has
//   the type of that literal.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.6.C.VII
fn (n JsonPathNode) json_item_datetime(env JsonPathEnv, item []u8) ![]u8 {
	if json_path_scalar_kind(item) != 'string' {
		return sqlstate_22031()
	}

	s := jsonb_scalar_string(item)
	if template := n.template {
		mut conn := unsafe { env.data.conn }
		parsed := template.parse_datetime(mut conn, s, n.to) or {
			drop_error(err)
			return sqlstate_22031()
		}
		return jsonb_datetime_node(parsed)
	}

	// - GR 11.g.ii.6.C.VII.1.c.i to 11.g.ii.6.C.VII.1.c.v
	// or blocks, and not "if v := ...", because -autofree does not free the
	// error of an if guard.
	mut found := true
	date := new_date_value(s) or {
		drop_error(err)
		found = false
		Value{}
	}
	if found {
		return jsonb_datetime_node(date)
	}
	found = true
	time := new_time_value(s) or {
		drop_error(err)
		found = false
		Value{}
	}
	if found {
		return jsonb_datetime_node(time)
	}
	v := new_timestamp_value(s) or {
		drop_error(err)
		return sqlstate_22031()
	}
	return jsonb_datetime_node(v)
}

// json_item_keyvalue is the result of keyvalue() for the item, which must be an
// object. The error is 2203C (SQL/JSON object not found). Each member is an
// object with three members: key, value and id. id is the same for each member
// of the object, and is different for each object. These are
// implementation-defined or implementation-dependent:
//
// - The members are in the order of the text.
// - Two members with the same key are not an error, and they are both in the
//   result.
// - id is the position of the object in the context item.
// - For an object in a variable, id is i times 10000000000 plus the position
//   of the object in the variable. i is the position of the variable in
//   PASSING, from 1.
// - For an object that keyvalue() made, id is the number of variables plus
//   one, times 10000000000. Then the number of objects that keyvalue() made
//   before it is added.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.g.ii.6.C.VIII
fn json_item_keyvalue(env JsonPathEnv, item JsonItem) ![]JsonItem {
	if !jsonb_is_object(item.node) {
		return sqlstate_2203c()
	}

	id := jsonb_number_node(env.object_id(item).str(), true, false)!
	mut seq := []JsonItem{}
	for member in jsonb_text_members(item.node) {
		// Locals, because -autofree does not free an array literal that is an
		// argument (https://github.com/vlang/v/issues/33491).
		key := json_path_string(member.key)
		members := [
			JsonbMember{'key', key},
			JsonbMember{'value', member.value},
			JsonbMember{'id', id},
		]
		seq << JsonItem{
			node: jsonb_object_node(members)
		}
	}

	return seq
}

// object_id is the id of the object for keyvalue() (see json_item_keyvalue).
// The id of an object of the context item or a variable is in the item. Each
// other object gets the next id after the ids of the variables.
fn (env JsonPathEnv) object_id(item JsonItem) i64 {
	if item.id >= 0 {
		return item.id
	}

	mut data := unsafe { env.data }
	data.objects++
	return (env.data.vars.len + 1) * 10000000000 + data.objects - 1
}

// variable_items is the sequence of the variable name. The id of each node is i
// times 10000000000, where i is the position of the variable in PASSING, from
// 1 (see json_item_keyvalue).
fn (env JsonPathEnv) variable_items(name string) []JsonItem {
	mut i := 1
	for key, _ in env.data.vars {
		if key == name {
			break
		}
		i++
	}
	nodes := env.data.vars[name] or { return [] }
	mut items := []JsonItem{cap: nodes.len}
	for j in 0 .. nodes.len {
		items << JsonItem{
			node: nodes[j]
			id:   i64(i) * 10000000000
		}
	}

	return items
}

// JsonPathTruth is the result of a predicate.
enum JsonPathTruth {
	is_false
	is_true
	is_unknown
}

// test is the result of the predicate for the item env.current. An error in a
// predicate is not an error of the path, because it makes the result Unknown.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 12
fn (n JsonPathNode) test(env JsonPathEnv, last int) JsonPathTruth {
	match n.op {
		.exists {
			// - GR 12.a
			seq := n.args[0].eval(env, last) or {
				drop_error(err)
				return .is_unknown
			}
			return if seq.len == 0 { .is_false } else { .is_true }
		}
		.compare {
			return n.test_compare(env, last)
		}
		.like_regex {
			return n.test_like_regex(env, last)
		}
		.starts_with {
			return n.test_starts_with(env, last)
		}
		.is_unknown {
			// - GR 12.f
			return if n.args[0].test(env, last) == .is_unknown { .is_true } else { .is_false }
		}
		.not {
			// - GR 12.g
			return match n.args[0].test(env, last) {
				.is_true { .is_false }
				.is_false { .is_true }
				.is_unknown { .is_unknown }
			}
		}
		.and {
			// - GR 12.h
			a := n.args[0].test(env, last)
			b := n.args[1].test(env, last)
			if a == .is_false || b == .is_false {
				return .is_false
			}
			return if a == .is_unknown || b == .is_unknown { .is_unknown } else { .is_true }
		}
		else {
			// - GR 12.i. The parser makes only predicates in a filter, so
			// this is ||.
			a := n.args[0].test(env, last)
			b := n.args[1].test(env, last)
			if a == .is_true || b == .is_true {
				return .is_true
			}
			return if a == .is_unknown || b == .is_unknown { .is_unknown } else { .is_false }
		}
	}
}

// json_path_found is the result of a comparison, like_regex or starts with.
// err is true if an item could not be tested, and found is true if an item
// made the predicate True. If both are true in lax mode, the result can be
// True or Unknown (it is implementation-dependent). vsql chooses True.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 12.c.iii.2.E, 12.d.ii.2.F and 12.e.ii.3.D
fn json_path_found(env JsonPathEnv, err bool, found bool) JsonPathTruth {
	if env.strict && err {
		return .is_unknown
	}
	if found {
		return .is_true
	}

	return if err { .is_unknown } else { .is_false }
}

// test_compare is a comparison of each item of the left operand with each
// item of the right operand. In lax mode, the arrays are unwrapped.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 12.c
fn (n JsonPathNode) test_compare(env JsonPathEnv, last int) JsonPathTruth {
	a := n.args[0].eval_unwrapped(env, last) or {
		drop_error(err)
		return .is_unknown
	}
	b := n.args[1].eval_unwrapped(env, last) or {
		drop_error(err)
		return .is_unknown
	}
	mut err := false
	mut found := false
	for x in a {
		for y in b {
			if result := json_path_compare(env.data.conn, x.node, y.node, n.key) {
				found = found || result
			} else {
				err = true
			}
		}
	}

	return json_path_found(env, err, found)
}

// json_path_compare compares the items x and y with the operator op. The
// result is true if the comparison is True. There is no result if the items
// cannot be compared.
//
// The SQL/JSON null can be compared with any item, and it is only equal to
// itself. Two scalars can be compared if they are both numbers, both strings
// or both Booleans. Strings are compared by their code points, which is the
// same as their octets in UTF-8. Two datetimes can be compared if they have
// the same fields, as in SQL. Thus a DATE cannot be compared with a TIMESTAMP.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 12.c.iii.2.D
// ISO/IEC 9075-2:2023, 4.48.3, SQL/JSON data model
fn json_path_compare(conn &Connection, x []u8, y []u8, op string) ?bool {
	x_null := x[0] == jsonb_null
	y_null := y[0] == jsonb_null
	if x_null || y_null {
		found := match op {
			'==', '<=', '>=' { x_null && y_null }
			'!=' { x_null != y_null }
			else { false }
		}
		return found
	}

	kind := json_path_scalar_kind(x)
	if kind == '' || kind != json_path_scalar_kind(y) {
		return none
	}
	a := jsonb_scalar_value(x)
	b := jsonb_scalar_value(y)
	result := match kind {
		'number' { json_path_compare_numbers(a, b) }
		'boolean' { compare_booleans(a, b) }
		'string' { compare_binary_strings(a.string_value(), b.string_value()) }
		else { compare_datetimes(conn, a, b) }
	}

	found := match op {
		'==' { result == .is_equal }
		'!=' { result != .is_equal }
		'<' { result == .is_less }
		'>' { result == .is_greater }
		'<=' { result != .is_greater }
		else { result != .is_less }
	}
	return found
}

// json_path_compare_numbers compares two numbers, which are each a NUMERIC or
// a DOUBLE PRECISION. Two exact numbers are compared exactly. If one of them is
// approximate, they are compared as DOUBLE PRECISION, as in SQL.
fn json_path_compare_numbers(a Value, b Value) CompareResult {
	if a.typ.typ == .is_numeric && b.typ.typ == .is_numeric {
		return a.numeric_value().compare(b.numeric_value())
	}

	x := if a.typ.typ == .is_numeric { a.numeric_value().f64() } else { a.f64_value() }
	y := if b.typ.typ == .is_numeric { b.numeric_value().f64() } else { b.f64_value() }
	if x < y {
		return .is_less
	}

	return if x > y { .is_greater } else { .is_equal }
}

// json_path_scalar_kind is "number", "string" or "boolean" for a scalar that
// is not the SQL/JSON null, or "" for an array or an object. It is "DATE",
// "TIME" or "TIMESTAMP" for a datetime, which are the fields that it has.
fn json_path_scalar_kind(node []u8) string {
	if jsonb_is_number(node) {
		return 'number'
	}

	return match node[0] {
		jsonb_false, jsonb_true { 'boolean' }
		jsonb_empty_string, jsonb_string { 'string' }
		jsonb_datetime { datetime_fields(jsonb_datetime_type(node).typ) }
		else { '' }
	}
}

// test_like_regex is True if a string of the operand matches the regular
// expression, as fn:matches does. In lax mode, the arrays are unwrapped. An
// item that is not a string is an error, which makes the result Unknown in
// strict mode, or if no other item matches.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 12.d
fn (n JsonPathNode) test_like_regex(env JsonPathEnv, last int) JsonPathTruth {
	items := n.args[0].eval_unwrapped(env, last) or {
		drop_error(err)
		return .is_unknown
	}
	mut err := false
	mut found := false
	for item in items {
		if json_path_scalar_kind(item.node) != 'string' {
			err = true
			continue
		}
		// A local, because -autofree does not free a call result that is an
		// argument here.
		s := jsonb_scalar_string(item.node)
		if n.regex.matches(s) {
			found = true
		}
	}

	return json_path_found(env, err, found)
}

// test_starts_with is True if a string of the left operand starts with the
// string on the right. In lax mode, the arrays on the left are unwrapped. The
// right operand is a string, or a variable that is a character string (see
// JsonApiCommonSyntax.compile). A variable cannot be an error, but it can be
// NULL, which is the SQL/JSON null. Then the result is Unknown.
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 12.e
fn (n JsonPathNode) test_starts_with(env JsonPathEnv, last int) JsonPathTruth {
	a := n.args[0].eval_unwrapped(env, last) or {
		drop_error(err)
		return .is_unknown
	}
	b := if n.args[1].op == .literal { n.args[1].node } else { env.data.vars[n.args[1].key][0] }
	if json_path_scalar_kind(b) != 'string' {
		return .is_unknown
	}

	initial := jsonb_scalar_string(b)
	mut err := false
	mut found := false
	for item in a {
		if json_path_scalar_kind(item.node) != 'string' {
			err = true
			continue
		}
		// A local, because -autofree does not free a call result that is a
		// receiver.
		s := jsonb_scalar_string(item.node)
		if s.starts_with(initial) {
			found = true
		}
	}

	return json_path_found(env, err, found)
}

// json_path_variable is the SQL/JSON sequence of the value of a variable of the
// PASSING clause. format is true if it has a FORMAT JSON, and encoding is its
// ENCODING:
//
// - A JSON is its SQL/JSON item. A JSON has FORMAT JSON when it does not
//   specify a <JSON input clause> (10.12, Syntax Rules, 5).
// - A character string or a binary string with FORMAT JSON is JSON text,
//   which is parsed (see json_input_root).
// - A NULL with FORMAT JSON is the empty sequence.
// - Another NULL is the SQL/JSON null.
// - A character string, a number, a BOOLEAN or a datetime is the SQL/JSON
//   scalar with the same value.
// - Another value is cast to a character string, which is
//   implementation-defined. vsql uses VARCHAR(10485760).
//
// ISO/IEC 9075-2:2023, 9.46, General Rules, 11.b
fn json_path_variable(mut conn Connection, v Value, format bool, encoding JsonEncoding) ![][]u8 {
	// - GR 11.b.i.1
	if format || v.typ.typ == .is_json {
		if v.is_null {
			return [][]u8{}
		}
		// A local, because -autofree leaks the array when the call fails (vlang/v#34160).
		element := json_input_root(v, encoding)!
		return [element]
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
			// A local, because -autofree leaks the array when the call fails (vlang/v#34160).
			element := json_path_number(mut conn, v)!
			return [element]
		}
		.date, .time, .timestamp {
			return [jsonb_datetime_node(v)]
		}
		else {
			// - GR 11.b.i.2.B
			// A local, because -autofree does not free a call result that is a
			// receiver.
			text := cast_specification(mut conn, v, json_value_type)!
			s := text.string_value()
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
		// A local, because -autofree does not free a call result that is an
		// argument.
		approximate := cast_specification(mut conn, v, new_type('DOUBLE PRECISION', 0, 0))!
		return jsonb_number_node_of(approximate)!
	}

	return jsonb_number_node(s, !s.contains('.'), false)!
}

// json_path_modulus is x % y, with the function mod. The arguments are a local,
// because -autofree does not free an array literal that is an argument.
fn json_path_modulus(mod fn (FunctionContext, []Value) !Value, x Value, y Value) !Value {
	args := [x, y]
	return mod(FunctionContext{ conn: unsafe { nil } }, args)!
}
