module vsql

// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target specification>
//
// This file contains the value specifications (such as a literal or a
// parameter), and the targets that a statement can put a value in.

type ValueSpecification = GeneralValueSpecification | Value

fn (e ValueSpecification) pstr(params map[string]Value) string {
	return match e {
		Value, GeneralValueSpecification { e.pstr(params) }
	}
}

fn (e ValueSpecification) compile(mut c Compiler) !BoundExpr {
	match e {
		Value, GeneralValueSpecification {
			return e.compile(mut c)!
		}
	}
}

type GeneralValueSpecification = CurrentCatalog | CurrentSchema | DynamicParameterSpecification

// CURRENT_CATALOG
struct CurrentCatalog {
}

// CURRENT_SCHEMA
struct CurrentSchema {
}

// DynamicParameterSpecification is a "?". Its name comes from its position,
// such as "?1" for the first "?" in the statement (see tokenize).
struct DynamicParameterSpecification {
	name string
}

fn (e DynamicParameterSpecification) pstr(params map[string]Value) string {
	return (params[e.name] or { Value{} }).pstr(params)
}

fn (e DynamicParameterSpecification) compile(mut c Compiler) !BoundExpr {
	// ISO/IEC 9075-2:2023, 11.9, <check constraint definition>, Syntax Rules, 1
	// ISO/IEC 9075-2:2023, 11.4, <column definition>, Syntax Rules, 1
	restriction := c.clause.restriction()
	if restriction != '' {
		return sqlstate_42601('parameter ${e.name} cannot be used in ${restriction}')
	}
	// ISO/IEC 9075-2:2023, 11.60, <SQL-invoked routine>, Syntax Rules, 19
	if c.clause == .routine_body {
		return sqlstate_42601('parameter ${e.name} cannot be used in a function')
	}

	// While vsql prepares the statement, the type of the parameter comes from
	// the position where the statement uses it (see describe_parameters).
	if c.conn.describing && e.name !in c.params {
		c.conn.compiled_parameters[e.name] = true
		if typ := c.conn.parameter_types[e.name] {
			return parameter_result('', typ)
		}

		return parameter_result(e.name, untyped_parameter_type)
	}

	mut p := c.params[e.name] or { return sqlstate_42p02(e.name) }
	c.parameters++
	// A kept plan that runs now has new values (see PlanCache.running).
	running := c.conn.plan_cache.running
	if running != unsafe { nil } {
		if slot := running.names[e.name] {
			p = running.values[slot]
		}
	}

	// ISO/IEC 9075-2:2023, 6.1, <data type>, General Rules, 2
	if !p.is_null && p.typ.typ in [.is_character, .is_varchar] {
		check_noncharacters(p.string_value())!
	}

	// A plan that vsql keeps reads the value that the statement runs with now,
	// see PlanCache. Its op is the name of the parameter, because the value
	// can be different each time.
	mut box := c.conn.plan_cache.box
	if box != unsafe { nil } {
		return BoundExpr{
			eval_fn:        eval_boxed_parameter
			op:             'PARAMETER ${e.name}'
			data:           BoxedParameter{box, box.slot(e.name, p)}
			typ:            p.typ
			contains_agg:   false
			null_parameter: p.is_null
			constant:       true
			reads_box:      true
			parameter:      e.name
		}
	}

	// A parameter has the same op as a literal with the same value (see
	// Value.compile).
	op := if p.is_large { '' } else { 'VALUE ${p.literal()}' }

	return BoundExpr{
		eval_fn:        eval_value
		op:             op
		data:           p
		typ:            p.typ
		contains_agg:   false
		null_parameter: p.is_null
		constant:       true
		parameter:      e.name
	}
}

// BoxedParameter is the BoundData of a dynamic parameter in a plan that vsql
// keeps (see PlanCache). slot is the position of its value in the box (see
// ParamBox.names).
struct BoxedParameter {
	box  &ParamBox
	slot int
}

fn eval_boxed_parameter(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	mut parameter := unsafe { &(e.data as BoxedParameter) }
	mut box := parameter.box
	box.reads++
	return box.values[parameter.slot]
}

fn (e GeneralValueSpecification) pstr(params map[string]Value) string {
	return match e {
		DynamicParameterSpecification { e.pstr(params) }
		CurrentCatalog { 'CURRENT_CATALOG' }
		CurrentSchema { 'CURRENT_SCHEMA' }
	}
}

fn (e GeneralValueSpecification) compile(mut c Compiler) !BoundExpr {
	match e {
		DynamicParameterSpecification {
			return e.compile(mut c)!
		}
		CurrentCatalog {
			c.check_deterministic('CURRENT_CATALOG')!

			return BoundExpr{
				eval_fn:      eval_current_catalog
				typ:          new_type('CHARACTER VARYING', 0, 0)
				contains_agg: false
			}
		}
		CurrentSchema {
			c.check_deterministic('CURRENT_SCHEMA')!

			return BoundExpr{
				eval_fn:      eval_current_schema
				typ:          new_type('CHARACTER VARYING', 0, 0)
				contains_agg: false
			}
		}
	}
}

fn eval_current_catalog(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	return new_varchar_value(conn.current_catalog)
}

fn eval_current_schema(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	return new_varchar_value(conn.current_schema)
}

// CurrentCollationSpecification is COLLATION FOR (expr). Its value is the name
// of the collation of expr, such as INFORMATION_SCHEMA.UCS_BASIC. It is
// the collation of the declared type, so it is never NULL, and the SQL-session
// collation does not change it.
//
// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target specification>, Syntax Rules, 5
// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target specification>, General Rules, 13
struct CurrentCollationSpecification {
	expr ValueExpression
}

fn (e &CurrentCollationSpecification) pstr(params map[string]Value) string {
	return 'COLLATION FOR (${e.expr.pstr(params)})'
}

fn (e &CurrentCollationSpecification) compile(mut c Compiler) !BoundExpr {
	compiled := e.expr.compile(mut c)!
	if !compiled.typ.typ.is_string() {
		return sqlstate_42804('COLLATION FOR needs a character string', 'CHARACTER VARYING',
			compiled.typ.str())
	}
	if compiled.typ.collation.same_collation(collation_indeterminate) {
		return sqlstate_42601('COLLATION FOR of a value with an indeterminate collation, use COLLATE to choose one')
	}

	schema_name, name := compiled.typ.collation_name()
	value := new_varchar_value(Identifier{
		schema_name: schema_name
		entity_name: name
	}.str())

	return BoundExpr{
		eval_fn:      eval_value
		op:           'VALUE ${value.literal()}'
		data:         value
		typ:          value.typ
		contains_agg: false
		constant:     true
	}
}

// current_collation_specification is a <current collation specification>,
// which is flagged with F693.
//
// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target specification>, Conformance Rules, 12
fn (mut p Parser) current_collation_specification() !CurrentCollationSpecification {
	p.expect(token_collation)!
	p.expect(token_for)!
	p.flag('F693')
	p.expect(token_operator_left_paren)!
	expr := p.value_expression()!
	p.expect(token_operator_right_paren)!

	return CurrentCollationSpecification{expr}
}

// unsigned_value_specification is an <unsigned value specification>: an
// <unsigned literal>, or a <general value specification>.
fn (mut p Parser) unsigned_value_specification() !ValueSpecification {
	match p.peek() {
		token_operator_question_mark {
			// The name of a <dynamic parameter specification> comes from its
			// position (see tokenize_with_features).
			p.flag('B031')
			p.pos++
			return ValueSpecification(GeneralValueSpecification(DynamicParameterSpecification{p.tokens[p.pos - 1].str.clone()}))
		}
		token_current_catalog {
			p.flag('F762')
			p.pos++
			return ValueSpecification(GeneralValueSpecification(CurrentCatalog{}))
		}
		token_current_schema {
			p.flag('F763')
			p.pos++
			return ValueSpecification(GeneralValueSpecification(CurrentSchema{}))
		}
		else {
			return ValueSpecification(p.unsigned_literal()!)
		}
	}
}

// unsigned_literal is an <unsigned literal>.
fn (mut p Parser) unsigned_literal() !Value {
	match p.peek() {
		token_literal_number, token_operator_period {
			return p.unsigned_numeric_literal()!
		}
		token_literal_string {
			p.pos++
			return new_character_value(p.tokens[p.pos - 1].str.clone())
		}
		token_literal_binary {
			p.flag('T021')
			p.pos++
			return new_binary_string_value(.is_binary, p.tokens[p.pos - 1].str.clone())
		}
		token_true {
			p.flag('T031')
			p.pos++
			return new_boolean_value(true)
		}
		token_false {
			p.flag('T031')
			p.pos++
			return new_boolean_value(false)
		}
		token_unknown {
			p.flag('T031')
			p.pos++
			return new_unknown_value()
		}
		token_date, token_time, token_timestamp {
			return p.datetime_literal()!
		}
		token_interval {
			return p.interval_literal()!
		}
		else {
			return unhandled()
		}
	}
}

// simple_value_specification is a <simple value specification>, which is only
// a literal. In the standard, it can also be a <host parameter name>,
// <SQL parameter reference> or <embedded variable name>, which vsql does not
// support. It cannot be a <dynamic parameter specification>.
fn (mut p Parser) simple_value_specification() !ValueSpecification {
	return ValueSpecification(p.literal()!)
}

// value_specification is a <value specification>: a literal (with or without a
// sign), or a <general value specification>.
fn (mut p Parser) value_specification() !ValueSpecification {
	if p.peek() in [token_operator_question_mark, token_current_catalog, token_current_schema] {
		return p.unsigned_value_specification()!
	}

	return ValueSpecification(p.literal()!)
}
