module vsql

// ISO/IEC 9075-2:2023, 6.12, <case expression>
//
// This file contains CASE, NULLIF and COALESCE, which give a value from a
// condition.

type CaseExpression = CaseExpressionCoalesce
	| CaseExpressionNullIf
	| CaseExpressionSearched
	| CaseExpressionSimple

// CaseResult is the THEN or ELSE of a CASE, which may be an untyped NULL.
type CaseResult = NullSpecification | ValueExpression

fn (e CaseResult) pstr(params map[string]Value) string {
	return match e {
		NullSpecification, ValueExpression {
			e.pstr(params)
		}
	}
}

fn (e CaseExpression) pstr(params map[string]Value) string {
	return match e {
		CaseExpressionNullIf {
			'NULLIF(${e.a.pstr(params)}, ${e.b.pstr(params)})'
		}
		CaseExpressionCoalesce {
			'COALESCE(${e.exprs.map(it.pstr(params)).join(', ')})'
		}
		CaseExpressionSimple {
			whens := e.whens.map('WHEN ${it.operands.map(it.pstr(params)).join(', ')} THEN ${it.result.pstr(params)}')
			'CASE ${e.operand.pstr(params)} ${whens.join(' ')} ELSE ${e.else_result.pstr(params)} END'
		}
		CaseExpressionSearched {
			whens := e.whens.map('WHEN ${it.condition.pstr(params)} THEN ${it.result.pstr(params)}')
			'CASE ${whens.join(' ')} ELSE ${e.else_result.pstr(params)} END'
		}
	}
}

fn (e CaseExpression) compile(mut c Compiler) !BoundExpr {
	// NEXT VALUE FOR is not permitted in a CASE (also NULLIF and COALESCE),
	// because the other values decide if vsql evaluates it.
	//
	// ISO/IEC 9075-2:2023, 6.14, <next value expression>, Syntax Rules, 2
	next_value_not_allowed := c.next_value_not_allowed
	if next_value_not_allowed == '' {
		c.next_value_not_allowed = match e {
			CaseExpressionNullIf { 'NULLIF' }
			CaseExpressionCoalesce { 'COALESCE' }
			CaseExpressionSimple, CaseExpressionSearched { 'CASE' }
		}
	}
	defer {
		c.next_value_not_allowed = next_value_not_allowed
	}

	match e {
		CaseExpressionNullIf {
			// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xvi
			compiled_a, compiled_b := c.with_pair_types(e.a.compile(mut c)!, e.b.compile(mut c)!,
				same_type)

			// NULLIF(V1, V2) is CASE WHEN V1 = V2 THEN NULL ELSE V1 END, so the
			// values only need to be comparable, such as an INTEGER and a SMALLINT.
			//
			// ISO/IEC 9075-2:2023, 6.12, <case expression>, Syntax Rules, 1.c
			if !comparable_types(compiled_a.typ.typ, compiled_b.typ.typ) {
				return sqlstate_42804('in NULLIF', compiled_a.typ.str(), compiled_b.typ.str())
			}

			// ISO/IEC 9075-2:2023, 9.11, Equality operations, Conformance Rules, 2 and 4
			c.flag_equality_operands(compiled_a.typ, compiled_b.typ)
			c.check_time_zone_comparison(compiled_a.typ, compiled_b.typ)!

			return bound_expr('NULLIF', compiled_a.typ, [compiled_a, compiled_b], NoData{},
				eval_nullif)
		}
		CaseExpressionCoalesce {
			// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xvi
			mut compiled_exprs := compile_all(e.exprs, mut c)!
			c.set_types(mut compiled_exprs, same_type)

			// ISO/IEC 9075-2:2023, 6.12, <case expression>, Syntax Rules, 5: the
			// result has the combined type of all the arguments (9.5). An ERROR
			// (V414-01) has the type of the others.
			mut first := 0
			for first < compiled_exprs.len - 1 && compiled_exprs[first].is_error {
				first++
			}
			first_typ := compiled_exprs[first].typ
			mut typ := Type{first_typ.typ, first_typ.size, first_typ.scale, false, false}
			for i, compiled_expr in compiled_exprs {
				if compiled_expr.is_error || i == first {
					continue
				}
				typ = combine_types(typ, compiled_expr.typ) or {
					return sqlstate_42804('in argument ${i + 1} of COALESCE', typ.str(),
						compiled_expr.typ.str())
				}
			}

			return bound_expr('COALESCE', typ, compiled_exprs, NoData{}, eval_coalesce)
		}
		CaseExpressionSimple {
			// ISO/IEC 9075-2:2023, 6.12, <case expression>, Syntax Rules, 2.c
			e.check_overlaps_when_operands()!

			// vsql compiles (and evaluates) the case operand one time, not one
			// time for each <when operand> of the equivalent searched CASE
			// (Syntax Rules, 2.i). The result is the same, because the case
			// operand must be deterministic and cannot change SQL-data (Syntax
			// Rules, 2.a and 2.b).
			//
			// A dynamic parameter in the case operand or a <when operand> has
			// the type of the others in the same position (see
			// CaseWhenOperand.compile_typed). vsql records the types, and
			// compiles the operand and the WHENs with them.
			//
			// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xviii
			if c.conn.describing {
				mut rows := [e.operand.compile_fields(mut c)!]
				for when in e.whens {
					for when_operand in when.operands {
						rows << when_operand.compile_typed(mut c)!
					}
				}
				c.set_row_types(mut rows)
			}

			compiled_operand := e.operand.compile_fields(mut c)!

			// A case operand that is a <row subquery> needs F262, like all
			// other rows (see flag_simple_case). Then a <when operand> that is
			// a value also needs F262, because it must be a row of the same
			// degree.
			//
			// ISO/IEC 9075-2:2023, 6.12, <case expression>, Conformance Rules, 1 and 2
			if c.conn.flagging && compiled_operand.len > 1 {
				c.conn.flag('F262')
			}

			mut fields := []BoundExpr{cap: compiled_operand.len}
			for i, compiled_field in compiled_operand {
				fields << case_operand_field(compiled_field, i)
			}
			c.case_operands << fields
			defer {
				c.case_operands.pop()
			}

			// The args are the fields of the case operand, then the <when
			// operand>s of each WHEN, then the results.
			operand_fields := compiled_operand.len
			mut args := []BoundExpr{}
			args << compiled_operand
			mut when_operands := []int{}
			for when in e.whens {
				for when_operand in when.operands {
					args << when_operand.predicate.compile(mut c)!
				}
				when_operands << when.operands.len
			}

			compiled_results, _ := compile_case_results(mut c, e.whens.map(it.result),
				e.else_result)!
			args << compiled_results

			// The op is empty, because the expression sets the values of the
			// case operand.
			return bound_expr('', compiled_results[0].typ, args, CaseSimpleData{
				fields:        operand_fields
				when_operands: when_operands
			}, eval_case_simple)
		}
		CaseExpressionSearched {
			mut compiled_conditions := []BoundExpr{}
			for when in e.whens {
				compiled_condition := c.with_boolean_type(when.condition.compile(mut c)!)
				if compiled_condition.typ.typ != .is_boolean {
					return sqlstate_42804('in CASE WHEN', 'BOOLEAN', compiled_condition.typ.str())
				}

				compiled_conditions << compiled_condition
			}

			compiled_results, _ := compile_case_results(mut c, e.whens.map(it.result),
				e.else_result)!

			// The args are the conditions, then the results.
			whens := compiled_conditions.len
			typ := compiled_results[0].typ
			mut args := []BoundExpr{cap: whens + compiled_results.len}
			args << compiled_conditions
			args << compiled_results
			return bound_expr('CASE WHEN ${whens}', typ, args, NoData{}, eval_case_searched)
		}
	}
}

// compile_case_results compiles each THEN and the ELSE (last) of a CASE. They
// are all converted to the combined type of the results that are not NULL.
//
// ISO/IEC 9075-2:2023, 6.12, <case expression>, Syntax Rules, 3 and 5
fn compile_case_results(mut c Compiler, thens []CaseResult, else_result CaseResult) !([]BoundExpr, bool) {
	mut results := thens.clone()
	results << else_result

	mut compiled := []BoundExpr{}
	for result in results {
		if result is ValueExpression {
			compiled << result.compile(mut c)!
		}
	}

	// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xvii
	c.set_types(mut compiled, same_type)

	mut typ := ?Type(none)
	mut contains_agg := false
	for compiled_result in compiled {
		contains_agg = contains_agg || compiled_result.contains_agg

		// An ERROR (V414-01) has the type of the other results, like NULL.
		if compiled_result.is_error {
			continue
		}

		if t := typ {
			typ = combine_types(t, compiled_result.typ) or {
				return sqlstate_42804('in CASE', t.str(), compiled_result.typ.str())
			}
		} else {
			typ = Type{compiled_result.typ.typ, compiled_result.typ.size, compiled_result.typ.scale, false, false}
		}
	}

	// ISO/IEC 9075-2:2023, 6.12, <case expression>, Syntax Rules, 3: at least
	// one result must not be NULL, so that the CASE has a type. When all of
	// the other results are an ERROR, the type is the type of the first
	// ERROR.
	mut error_type := ?Type(none)
	for i in 0 .. compiled.len {
		if compiled[i].is_error {
			error_type = compiled[i].typ
			break
		}
	}
	combined_type := typ or {
		error_type or { return sqlstate_42601('CASE needs at least one result that is not NULL') }
	}

	// Each compiled result moves into its CASE RESULT (in order, so the
	// first is popped first).
	compiled.reverse_in_place()
	mut converted := []BoundExpr{cap: results.len}
	for result in results {
		if result is NullSpecification {
			converted << bound_expr('CASE NULL', combined_type, [], NoData{}, eval_case_null)
			continue
		}

		converted << bound_expr('CASE RESULT', combined_type, [compiled.pop()], NoData{},
			eval_case_result)
	}

	return converted, contains_agg
}

fn eval_nullif(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	a := e.args[0].eval(mut conn, data, params)!
	b := e.args[1].eval(mut conn, data, params)!

	cmp := compare(conn, a, b)!
	if cmp == .is_equal {
		return new_null_value(a.typ.typ)
	}

	return a
}

fn eval_coalesce(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	for i in 0 .. e.args.len {
		value := e.args[i].eval(mut conn, data, params)!

		if !value.is_null {
			return convert_to_combined_type(mut conn, 'in COALESCE', value, e.typ)!
		}
	}

	return new_null_value(e.typ.typ)
}

// CaseSimpleData is the BoundData of a simple CASE. The args are the fields
// of the case operand, then the <when operand>s (when_operands has the
// number for each WHEN), then the results (the last is the ELSE).
struct CaseSimpleData {
	fields        int
	when_operands []int
}

// eval_case_simple puts the values of the case operand on
// Connection.case_operand_values while it evaluates the <when operand>s,
// which get them with eval_case_operand_field.
fn eval_case_simple(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as CaseSimpleData)
	conn.case_operand_values << run_fields(mut conn, e.args[..d.fields], data, params)!
	defer {
		conn.pop_case_operand_values()
	}

	// A WHEN matches if any of its <when operand>s is TRUE.
	mut next := d.fields
	results := e.args.len - d.when_operands.len - 1
	for i, count in d.when_operands {
		for j in next .. next + count {
			value := e.args[j].eval(mut conn, data, params)!
			if !value.is_null && value.bool_value() == .is_true {
				return e.args[results + i].eval(mut conn, data, params)!
			}
		}
		next += count
	}

	return e.args[e.args.len - 1].eval(mut conn, data, params)!
}

fn eval_case_searched(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	// The result is from the first WHEN that is TRUE. FALSE and UNKNOWN
	// (NULL) are both skipped. The conditions are the first half of the args
	// (without the ELSE).
	whens := e.args.len / 2
	for i in 0 .. whens {
		value := e.args[i].eval(mut conn, data, params)!
		if !value.is_null && value.bool_value() == .is_true {
			return e.args[whens + i].eval(mut conn, data, params)!
		}
	}

	return e.args[e.args.len - 1].eval(mut conn, data, params)!
}

fn eval_case_null(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	return new_null_value(e.typ.typ)
}

fn eval_case_result(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	value := e.args[0].eval(mut conn, data, params)!
	if value.is_null {
		return new_null_value(e.typ.typ)
	}

	return convert_to_combined_type(mut conn, 'in CASE', value, e.typ)!
}

// a and b are references because a ValueExpression can contain a CaseExpression,
// and V stores a sum type's value inline.
struct CaseExpressionNullIf {
	a &ValueExpression
	b &ValueExpression
}

fn new_case_expression_null_if(a &ValueExpression, b &ValueExpression) CaseExpressionNullIf {
	return CaseExpressionNullIf{a, b}
}

struct CaseExpressionCoalesce {
	exprs []ValueExpression
}

// CaseExpressionSimple is "CASE operand WHEN value THEN result ... END". When
// there is no ELSE the else_result is NULL (6.12, Syntax Rules, 4).
struct CaseExpressionSimple {
	operand     &RowValueConstructorPredicand
	whens       []CaseExpressionSimpleWhen
	else_result &CaseResult
}

struct CaseExpressionSimpleWhen {
	operands []CaseWhenOperand
	result   CaseResult
}

// CaseWhenOperand is a <when operand> as its equivalent predicate, which has
// the case operand (CaseOperand) on the left. is_value is true if it is a
// <row value predicand> (WO). Then the predicate is "CO = WO".
//
// ISO/IEC 9075-2:2023, 6.12, <case expression>, Syntax Rules, 2.f
struct CaseWhenOperand {
	predicate Predicate
	is_value  bool
}

// compile_typed compiles some parts of a <when operand>. vsql combines the
// declared type of each part with the type of the case operand, to find the
// type of a dynamic parameter. The parts are:
//
// - A value.
// - The <row value predicand>s of a predicate (and the pattern of a LIKE or
//   SIMILAR).
// - The rows of an IN list.
// - The row type of a subquery (as fields that vsql never evaluates).
//
// A <null predicate part 2> has no such parts.
//
// ISO/IEC 9075-2:2023, 20.7, <prepare statement>, General Rules, 5.a.xviii.1
fn (e CaseWhenOperand) compile_typed(mut c Compiler) ![][]BoundExpr {
	predicate := e.predicate
	return match predicate {
		// B and C
		ComparisonPredicate {
			[predicate.right.compile_fields(mut c)!]
		}
		BetweenPredicate {
			[predicate.left.compile_fields(mut c)!, predicate.right.compile_fields(mut c)!]
		}
		CharacterLikePredicate {
			[[predicate.right.compile(mut c)!]]
		}
		SimilarPredicate {
			[[predicate.right.compile(mut c)!]]
		}
		DistinctPredicate, OverlapsPredicate {
			[predicate.right.compile_fields(mut c)!]
		}
		// D and E
		InPredicate {
			if subquery := predicate.subquery {
				[subquery_row_type(mut c, subquery)!]
			} else {
				mut rows := [][]BoundExpr{cap: predicate.values.len}
				for value in predicate.values {
					rows << value.compile_fields(mut c)!
				}
				rows
			}
		}
		QuantifiedComparisonPredicate {
			[subquery_row_type(mut c, predicate.subquery)!]
		}
		MatchPredicate {
			[subquery_row_type(mut c, predicate.subquery)!]
		}
		NullPredicate, ExistsPredicate, UniquePredicate, JsonExistsPredicate, JsonPredicate {
			[][]BoundExpr{}
		}
	}
}

// subquery_row_type returns a field for each column of a subquery, with its
// type. vsql uses them only to find the type of a dynamic parameter, so it
// never evaluates them.
fn subquery_row_type(mut c Compiler, subquery Subquery) ![]BoundExpr {
	plan := subquery.plan(mut c)!

	return plan.plan.columns().map(parameter_result('', it.typ))
}

// check_overlaps_when_operands checks that all of the <when operand>s are an
// OVERLAPS (the case operand is an <overlaps predicate part 1>), or none of
// them are (it is a <row value predicand>). The parser reads the two in the
// same way.
//
// ISO/IEC 9075-2:2023, 6.12, <case expression>, Syntax Rules, 2.c
fn (e CaseExpressionSimple) check_overlaps_when_operands() ! {
	mut overlaps := 0
	mut total := 0
	for when in e.whens {
		for when_operand in when.operands {
			total++
			if when_operand.predicate is OverlapsPredicate {
				overlaps++
			}
		}
	}

	if overlaps > 0 && overlaps < total {
		return sqlstate_42601('either every WHEN operand of a CASE is OVERLAPS, or none of them are')
	}
}

fn (e CaseWhenOperand) pstr(params map[string]Value) string {
	if e.is_value {
		return (e.predicate as ComparisonPredicate).right.pstr(params)
	}

	// The text does not have the case operand, so this is only the
	// <predicate part 2>.
	return e.predicate.pstr(params).trim_space()
}

// CaseOperand is the case operand of a simple CASE, which each <when operand>
// uses. The CASE evaluates it (see eval_case_simple).
struct CaseOperand {}

// case_operand is a CaseOperand as the left of a predicate.
fn case_operand() RowValueConstructorPredicand {
	return RowValueConstructorPredicand(BooleanPredicand(NonparenthesizedValueExpressionPrimary(CaseOperand{})))
}

fn (e CaseOperand) pstr(params map[string]Value) string {
	return ''
}

// compile is for a predicate that needs a single value. The fields are in
// Compiler.case_operands, see compile_fields.
fn (e CaseOperand) compile(mut c Compiler) !BoundExpr {
	last := c.case_operands.len - 1
	if c.case_operands[last].len != 1 {
		return sqlstate_42601('a row value cannot be used here')
	}

	return case_operand_field(&c.case_operands[last][0], 0)
}

// is_case_operand is true for a CaseOperand.
fn (e RowValueConstructorPredicand) is_case_operand() bool {
	return e is BooleanPredicand && e is NonparenthesizedValueExpressionPrimary
		&& e is CaseOperand
}

// case_operand_field returns the value of the field (at index) of the case
// operand. compiled_field is the compiled field. Each <when operand> gets its
// own field (see Compiler.case_operands).
fn case_operand_field(compiled_field &BoundExpr, index int) BoundExpr {
	// The op is empty, because the value is set by the CASE for each row.
	return BoundExpr{
		eval_fn:        eval_case_operand_field
		data:           CaseOperandField{index}
		typ:            compiled_field.typ
		contains_agg:   false
		null_parameter: compiled_field.null_parameter
	}
}

// CaseOperandField is the BoundData of a field (at index) of the case
// operand.
struct CaseOperandField {
	index int
}

// eval_case_operand_field returns a field of the case operand of the CASE that
// vsql evaluates now. That is the last values on
// Connection.case_operand_values. A <when operand> cannot have a field of
// another CASE, because a CaseOperand is always of the innermost CASE (see
// Compiler.case_operands).
fn eval_case_operand_field(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as CaseOperandField)
	return conn.case_operand_values.last()[d.index]
}

// pop_case_operand_values removes the values of the case operand of the CASE
// that vsql evaluated (see eval_case_simple).
fn (mut conn Connection) pop_case_operand_values() {
	values := conn.case_operand_values.pop()
	_ = values
}

fn new_case_expression_simple(operand &RowValueConstructorPredicand, whens []CaseExpressionSimpleWhen, else_result &CaseResult) CaseExpressionSimple {
	return CaseExpressionSimple{operand, whens, else_result}
}

// CaseExpressionSearched is "CASE WHEN condition THEN result ... END". When
// there is no ELSE the else_result is NULL (6.12, Syntax Rules, 4).
struct CaseExpressionSearched {
	whens       []CaseExpressionSearchedWhen
	else_result &CaseResult
}

struct CaseExpressionSearchedWhen {
	condition BooleanValueExpression
	result    CaseResult
}

fn new_case_expression_searched(whens []CaseExpressionSearchedWhen, else_result &CaseResult) CaseExpressionSearched {
	return CaseExpressionSearched{whens, else_result}
}

// comparable_types is true when vsql can compare values of the types, such as
// two numbers or two character strings (4.2 to 4.7).
fn comparable_types(t1 SQLType, t2 SQLType) bool {
	return (t1.is_number() && t2.is_number()) || (t1.is_string() && t2.is_string())
		|| (t1 == .is_boolean && t2 == .is_boolean) || (t1.is_datetime() && t2.is_datetime())
		|| (t1.is_interval() && t1 == t2)
		|| (t1.is_binary_string() && t2.is_binary_string())
		|| (t1 == .is_json && t2 == .is_json)
}

// case_expression is a <case expression>: NULLIF, COALESCE, IF (which is not in
// the standard, V401-01), or a simple or searched CASE.
fn (mut p Parser) case_expression() !CaseExpression {
	match p.peek() {
		token_nullif {
			p.pos++
			p.expect(token_operator_left_paren)!
			a := p.value_expression()!
			p.expect(token_operator_comma)!
			b := p.value_expression()!
			p.expect(token_operator_right_paren)!
			return CaseExpression(new_case_expression_null_if(new_ref[ValueExpression](a), new_ref[ValueExpression](b)))
		}
		token_coalesce {
			p.pos++
			p.expect(token_operator_left_paren)!
			first := p.value_expression()!
			p.expect(token_operator_comma)!
			rest := p.value_expression_list()!
			p.expect(token_operator_right_paren)!
			return CaseExpression(CaseExpressionCoalesce{prepend_list(first, rest)})
		}
		token_if {
			p.pos++
			p.expect(token_operator_left_paren)!
			condition := p.search_condition()!
			p.expect(token_operator_comma)!
			then := p.result()!
			p.expect(token_operator_comma)!
			otherwise := p.result()!
			p.expect(token_operator_right_paren)!
			p.flag(vsql_if)
			return CaseExpression(new_case_expression_searched([
				CaseExpressionSearchedWhen{condition, then},
			], new_ref[CaseResult](otherwise)))
		}
		else {}
	}

	p.expect(token_case)!
	if p.peek() == token_when {
		mut whens := []CaseExpressionSearchedWhen{}
		for p.accept(token_when) {
			condition := p.search_condition()!
			p.expect(token_then)!
			whens << CaseExpressionSearchedWhen{condition, p.result()!}
		}
		else_result := p.else_clause()!
		return CaseExpression(new_case_expression_searched(whens, else_result))
	}

	operand := p.row_value_predicand(p.operand()!)!
	mut whens := []CaseExpressionSimpleWhen{}
	p.expect(token_when)!
	whens << p.simple_when_clause()!
	for p.accept(token_when) {
		whens << p.simple_when_clause()!
	}
	else_result := p.else_clause()!
	p.flag_simple_case(operand, whens)

	return CaseExpression(new_case_expression_simple(new_ref[RowValueConstructorPredicand](operand), whens, else_result))
}

// else_clause is the optional <else clause> of a CASE, and its END. Without
// it, the result is NULL.
fn (mut p Parser) else_clause() !&CaseResult {
	mut result := CaseResult(NullSpecification{})
	if p.accept(token_else) {
		result = p.result()!
	}
	p.expect(token_end)!

	return new_ref[CaseResult](result)
}

// simple_when_clause is a <simple when clause>, after its WHEN. More than one
// <when operand> is flagged with F263.
fn (mut p Parser) simple_when_clause() !CaseExpressionSimpleWhen {
	mut operands := []CaseWhenOperand{}
	operands << p.when_operand()!
	for p.accept(token_operator_comma) {
		p.flag('F263')
		operands << p.when_operand()!
	}
	p.expect(token_then)!

	return CaseExpressionSimpleWhen{operands, p.result()!}
}

// when_operand is a <when operand>. It is a value that vsql compares to the
// case operand, or it is the remaining part of a predicate. The case operand is
// on the left of that predicate (see case_operand). The predicate is flagged
// with F262 (and a row is
// also flagged with F262). A SIMILAR is flagged with T141 (ISO/IEC 9075-2:2023,
// 8.6, <similar predicate>, Conformance Rules, 1).
//
// ISO/IEC 9075-2:2023, 6.12, <case expression>, Conformance Rules, 1
fn (mut p Parser) when_operand() !CaseWhenOperand {
	// A <JSON predicate> cannot be a <when operand>.
	//
	// ISO/IEC 9075-2:2023, 6.12, <case expression>, Format
	if p.at_predicate() && !p.at_json_predicate() {
		p.flag('F262')
		return CaseWhenOperand{
			predicate: p.predicate_part_2(case_operand(), false)!
		}
	}

	value := p.row_value_predicand(p.operand()!)!
	if value is ExplicitRowValueConstructor {
		p.flag('F262')
	}

	return CaseWhenOperand{
		predicate: ComparisonPredicate{case_operand(), .equal, value}
		is_value:  true
	}
}

// result is a <result>: a value_expression, or NULL.
fn (mut p Parser) result() !CaseResult {
	if p.peek() == token_null && p.peek_at(1) != token_operator_double_colon {
		p.pos++
		return CaseResult(NullSpecification{})
	}

	return CaseResult(p.value_expression()!)
}
