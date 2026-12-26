module vsql

// ISO/IEC 9075-2:2023, 6.36, <JSON simplified accessor>
//
// This file contains the simplified accessor, such as JSON('[1, 2]')[0]. It
// finds a value in a JSON with the accessors of an SQL/JSON path, after the
// value.

// JsonSimplifiedAccessor is a <JSON simplified accessor>. chain is the text of
// the <JSON simplified accessor op chain>, as it was written. query is the
// JSON_QUERY that it is the same as.
//
// in_chain is true when the accessors start in an identifier chain, such as
// t.j."key". Then the primary is the column (t.j). The identifier chain can
// also be a column reference (column_name), such as the column "key" of the
// table j in the schema t. column_chain is the accessors after the column
// reference, if there are some (see json_column_accessor). key_features are
// the features that the keys of chain need, and column_key_features are the
// same for column_chain (see json_key_name).
struct JsonSimplifiedAccessor {
	primary ValueExpressionPrimary
	chain   string
	query   JsonQuery
mut:
	in_chain            bool
	column_name         ?Identifier
	column_chain        string
	key_features        []string
	column_key_features []string
	// is_column is set when vsql compiles the identifier chain as the column
	// reference. Each copy of the accessor has the same one, so that pstr
	// shows the column reference.
	is_column &JsonChainResolution = unsafe { nil }
	// name_error is the error of an identifier chain that has more than four
	// identifiers, which cannot be a column reference.
	name_error ?IError
}

// JsonChainResolution is what an identifier chain is (see
// JsonSimplifiedAccessor.is_column).
struct JsonChainResolution {
mut:
	is_column bool
}

// new_json_simplified_accessor is the accessors of chain after primary. The
// parser and the compiler make the context, which is primary as an
// expression, and is_column, so that their owner frees them (see
// json_accessor_context).
// no_json_path_names is a const, because -autofree does not free an array
// literal that is an argument.
const no_json_path_names = []string{}

fn new_json_simplified_accessor(primary ValueExpressionPrimary, chain string, context &ValueExpression, is_column &JsonChainResolution) !JsonSimplifiedAccessor {
	// A local, because -autofree does not free an interpolation that is an
	// argument.
	path_text := 'lax \$${chain}'
	path := parse_json_path(path_text, no_json_path_names)!
	return JsonSimplifiedAccessor{
		primary:   primary
		chain:     chain
		is_column: unsafe { is_column }
		query:     JsonQuery{
			common:   JsonApiCommonSyntax{
				context: context
				path:    path
			}
			wrapper:  .conditional
			on_empty: .is_null
			on_error: .is_null
		}
	}
}

// pstr is the text of the accessor. A key that is a word keeps its case, so
// that the text has the same meaning when vsql reads it again. When vsql
// compiled an identifier chain as a column reference, it is the column
// reference.
fn (e JsonSimplifiedAccessor) pstr(params map[string]Value) string {
	if e.is_column.is_column {
		if column_name := e.column_name {
			return '${column_name.pstr(params)}${e.column_chain}'
		}
	}

	return '${e.primary.pstr(params)}${e.chain}'
}

// compile checks that the value is a JSON, and compiles the JSON_QUERY that the
// simplified accessor is the same as.
//
// An identifier chain can be the column and the accessors. Then the first
// identifier must be a table (or a correlation name). The second must be a
// JSON column of it. If it is also a column reference, it is ambiguous. If it
// is only a column reference, vsql compiles the column reference (and the
// accessors after it).
//
// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 9.b.iv.2, 9.c and 11
// ISO/IEC 9075-2:2023, 6.36, <JSON simplified accessor>, Syntax Rules, 2
fn (e JsonSimplifiedAccessor) compile(mut c Compiler) !BoundExpr {
	if e.in_chain {
		column := (e.primary as NonparenthesizedValueExpressionPrimary) as &Identifier
		is_json := c.is_json_column(*column)
		if name_error := e.name_error {
			if !c.is_column(*column) {
				return name_error
			}
		}
		if column_name := e.column_name {
			if is_json && c.is_column(column_name) {
				return sqlstate_42702(column_name.str())
			}
			if !is_json {
				mut resolution := e.is_column
				resolution.is_column = true
				reference := ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(c.conn.plan_ref(column_name)))
				if e.column_chain == '' {
					return reference.compile(mut c)!
				}
				c.conn.flag('T860')
				for feature in e.column_key_features {
					c.conn.flag(feature)
				}
				context := c.conn.plan_ref(json_accessor_context(reference))
				is_column := c.conn.plan_ref(JsonChainResolution{})
				accessor := new_json_simplified_accessor(reference, e.column_chain, context,
					is_column)!
				return accessor.compile(mut c)!
			}
		}
		c.conn.flag('T860')
		for feature in e.key_features {
			c.conn.flag(feature)
		}
	}

	mut primary := e.primary.compile(mut c)!
	c.set_type(mut primary, json_type)
	if primary.typ.typ != .is_json {
		return sqlstate_42804('in JSON simplified accessor', 'JSON', primary.typ.str())
	}

	return e.query.compile(mut c)!
}

// at_json_simplified_accessor_op reports whether a
// <JSON simplified accessor op> comes next. vsql supports these:
//
// - A member accessor, such as ."key", .key or .'key' (see json_key_name).
// - The wildcard member accessor (.*).
// - An array accessor, such as [0], [last] or [1 to 2].
// - The wildcard array accessor ([*]).
fn (mut p Parser) at_json_simplified_accessor_op() bool {
	return match p.peek() {
		token_operator_left_bracket, token_operator_period_asterisk {
			true
		}
		token_operator_period {
			p.is_json_key_name(1)
		}
		else {
			false
		}
	}
}

// json_key_name is the key of a member accessor, if the token that is i tokens
// after the next one is one. It can be a delimited identifier, a word (a
// regular identifier or a key word), or a character string literal. The case of
// a word does not change. It is true if the token is a key, and it adds the
// features that the key needs to features:
//
// - T861 for a word, or a key in quotes with a "\" or a quote of the same
//   kind.
// - T863 for a character string literal.
//
// ISO/IEC 9075-2:2023, 6.36, <JSON simplified accessor>, Conformance Rules, 1, 5 and 6
//
// The features are added to an array of the caller. -autofree does not free an
// array that a call returns and the caller discards, or adds with <<.
fn (p &Parser) json_key_name(i int, mut features []string) bool {
	if p.pos + i >= p.tokens.len {
		return false
	}
	token := p.tokens[p.pos + i]
	text := p.text[token.start..token.end]
	if text.starts_with('"') || text.starts_with("'") {
		if text[0] == `'` {
			features << 'T863'
		}
		key := text[1..text.len - 1]
		quote := text[0].ascii_str()
		if key.contains('\\') || key.contains(quote) {
			features << 'T861'
		}
		return true
	}
	if text[0].is_letter() || text[0] == `_` {
		features << 'T861'
		return true
	}

	return false
}

// is_json_key_name is json_key_name without the features.
fn (p &Parser) is_json_key_name(i int) bool {
	mut features := []string{}
	is_key := p.json_key_name(i, mut features)
	// The features are literals, so only the buffer is freed.
	$if autofree {
		unsafe { features.free() }
	}

	return is_key
}

// json_simplified_accessor is the <JSON simplified accessor> of primary. The
// accessors after the value are the accessors of an SQL/JSON path. Thus, vsql
// reads them with the parser of SQL/JSON paths, as the text of the path
// 'lax $' and the accessors.
//
// A simplified accessor is the same as a JSON_QUERY with WITH CONDITIONAL ARRAY
// WRAPPER, NULL ON EMPTY and NULL ON ERROR. The key of a member accessor keeps
// its case.
//
// A simplified accessor needs Feature T860, and also T864 when the value is not
// a column reference. vsql flags T864 when the value is not a name. The
// wildcard member accessor (.*) needs Feature T862.
//
// ISO/IEC 9075-2:2023, 6.36, <JSON simplified accessor>, Syntax Rules, 1 and 3.b
// ISO/IEC 9075-2:2023, 6.36, <JSON simplified accessor>, Conformance Rules, 2, 3 and 4
fn (mut p Parser) json_simplified_accessor(primary ValueExpressionPrimary) !ValueExpressionPrimary {
	start := p.tokens[p.pos].start
	mut end := start
	mut features := []string{}
	for p.at_json_simplified_accessor_op() {
		if p.peek() == token_operator_period {
			p.json_key_name(1, mut features)
			end = p.tokens[p.pos + 1].end
			p.pos += 2
			continue
		}
		if p.peek() == token_operator_period_asterisk {
			p.flag('T862')
			end = p.tokens[p.pos].end
			p.pos++
			continue
		}

		// The subscripts end at the first "]".
		p.pos++
		for p.peek() != token_operator_right_bracket {
			if p.peek() == 0 {
				p.expect(token_operator_right_bracket)!
			}
			p.pos++
		}
		end = p.tokens[p.pos].end
		p.pos++
	}

	chain := p.text[start..end]

	// The accessors after an identifier chain are a part of it, because the
	// chain can be a column reference. Its features are flagged when it is
	// compiled.
	if primary is NonparenthesizedValueExpressionPrimary && primary is &JsonSimplifiedAccessor {
		if primary.in_chain {
			// A local, because -autofree does not free a call result that is
			// an argument.
			full_chain := '${primary.chain}${chain}'
			mut accessor := new_json_simplified_accessor(primary.primary, full_chain,
				p.box(json_accessor_context(primary.primary)), p.box(JsonChainResolution{}))!
			accessor.in_chain = true
			accessor.column_name = primary.column_name
			accessor.column_chain = primary.column_chain + chain
			accessor.key_features = appended_strings(primary.key_features, features)
			accessor.column_key_features = appended_strings(primary.column_key_features,
				features)
			return ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(p.box(accessor)))
		}
	}

	p.flag('T860')
	for feature in features {
		p.flag(feature)
	}
	if !(primary is NonparenthesizedValueExpressionPrimary && primary is &Identifier) {
		p.flag('T864')
	}

	accessor := new_json_simplified_accessor(primary, chain, p.box(json_accessor_context(primary)),
		p.box(JsonChainResolution{}))!
	return ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(p.box(accessor)))
}

// at_json_column_accessor reports whether the identifier chain of n tokens is a
// column and member accessors, such as t.j."key". The chain must have at least
// three identifiers, and each one after the second must be a key of a member
// accessor (see at_json_simplified_accessor_op).
fn (mut p Parser) at_json_column_accessor(n int) bool {
	if n < 5 {
		return false
	}
	for i := 4; i < n; i += 2 {
		if !p.is_json_key_name(i) {
			return false
		}
	}

	return true
}

// json_column_accessor is the identifier chain of n tokens (see
// at_json_column_accessor). The first two identifiers are the column, and the
// others are member accessors. If the chain has at most four identifiers, it can
// also be a column reference. Thus, vsql decides which one it is when it
// compiles it (see JsonSimplifiedAccessor.compile), unless the accessors are
// not a part of an SQL/JSON path.
//
// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 9.b.iv.2 and 11
fn (mut p Parser) json_column_accessor(n int) !NonparenthesizedValueExpressionPrimary {
	start := p.pos
	chain := p.text[p.tokens[start + 3].start..p.tokens[start + n - 1].end]
	// Locals, because -autofree does not free a call result that is only
	// read.
	table_chain := p.identifier()!
	p.pos++
	column_chain := p.identifier()!
	column := new_column_identifier('${table_chain.identifier}.${column_chain.identifier}')!
	p.pos = start

	// A chain that is not a part of an SQL/JSON path, such as "a""b", can
	// only be a column reference.
	column_primary := ValueExpressionPrimary(NonparenthesizedValueExpressionPrimary(p.box(column)))
	mut accessor := new_json_simplified_accessor(column_primary, chain, p.box(json_accessor_context(column_primary)),
		p.box(JsonChainResolution{})) or {
		if n > 7 {
			return err
		}
		// The error is not used, because the chain is a column reference.
		drop_error(err)
		node := p.column_reference()!
		return NonparenthesizedValueExpressionPrimary(p.box(node))
	}
	for i := 4; i < n; i += 2 {
		p.json_key_name(i, mut accessor.key_features)
	}
	// A reserved word can be a key, but not a name.
	mut is_name := n <= 7
	for i := 4; i < n; i += 2 {
		token := p.tokens[start + i].token
		if token != token_literal_identifier && !is_non_reserved_word(token) {
			is_name = false
		}
	}
	mut column_name := ?Identifier(none)
	if is_name {
		column_name = p.column_reference()!
	} else if n > 7 {
		mark := p.mark()
		if name := p.identifier_chain() {
			new_column_identifier(name.identifier) or { accessor.name_error = err }
		}
		p.reset(mark)
	}
	p.pos = start + n
	accessor.in_chain = true
	accessor.column_name = column_name

	return NonparenthesizedValueExpressionPrimary(p.box(accessor))
}

// is_column reports whether the column reference e is a column of the query, or
// of a query that contains it (an outer reference).
fn (c &Compiler) is_column(e Identifier) bool {
	if _ := c.outer_scope(e) {
		return true
	}

	return e.is_column_of(c.conn, c.tables, c.context)
}

// is_json_column reports whether the column reference e is a column (see
// is_column) that is a JSON. A JSON column can have accessors in an identifier
// chain (it is refinable).
//
// ISO/IEC 9075-2:2023, 6.6, <identifier chain>, Syntax Rules, 6
fn (c &Compiler) is_json_column(e Identifier) bool {
	mut scopes := [c.tables]
	for i := c.conn.subquery_scopes.len - 1; i >= 0; i-- {
		scopes << c.conn.subquery_scopes[i].tables
	}
	for tables in scopes {
		for _, table in tables {
			if e.is_column_of_table(c.conn, table) {
				column := table.column(e.sub_entity_name) or { return false }
				return column.typ.typ == .is_json
			}
		}
	}

	return false
}

// json_chain_column_reference is the column reference of the derived column e,
// if e is an identifier chain that is a column reference. The parser read it
// as a column and accessors (see JsonSimplifiedAccessor.compile). The column of
// the result has the name of the column.
fn (c &Compiler) json_chain_column_reference(e DerivedColumn) ?Identifier {
	if e.expr is BooleanValueExpression {
		factor := e.expr.term.factor
		if e.expr.expr != none || e.expr.term.term != none || factor.value != none
			|| factor.inverse {
			return none
		}

		f := factor.expr
		if f is BooleanPredicand {
			if f is NonparenthesizedValueExpressionPrimary {
				if f is &JsonSimplifiedAccessor && f.in_chain && f.column_chain == '' {
					column := (f.primary as NonparenthesizedValueExpressionPrimary) as &Identifier
					if !c.is_json_column(*column) {
						return f.column_name
					}
				}
			}
		}
	}

	return none
}

// json_accessor_context is primary as the context of a JSON_QUERY (see
// new_json_simplified_accessor).
fn json_accessor_context(primary ValueExpressionPrimary) ValueExpression {
	return ValueExpression(CommonValueExpression(DatetimePrimary(primary)))
}

// appended_strings is a copy of the strings of a and then of b. It is not
// arrays.append, which does not copy the strings, because the caller frees a,
// b and the result.
fn appended_strings(a []string, b []string) []string {
	mut result := []string{cap: a.len + b.len}
	for i in 0 .. a.len {
		result << a[i].clone()
	}
	for i in 0 .. b.len {
		result << b[i].clone()
	}
	return result
}
