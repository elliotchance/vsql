module vsql

// ISO/IEC 9075-2:2023, 14.7, <select statement: single row>
//
// This file contains SELECT ... INTO, which reads the values of one row.
//
// It can be the body of a procedure, where each target is an SQL parameter (see
// SelectStatementSingleRow).
//
// It can also be in an SQL-client module, where each target is a host
// parameter. Then vsql compiles it into C that executes the query with libvsql
// and gets the values of the row with SQLGetData (see select_statement).

// A SelectStatementSingleRow is a SELECT ... INTO in the body of a procedure.
// Each target is a parameter of the procedure.
struct SelectStatementSingleRow {
	query   QuerySpecification
	targets []Identifier
}

// plan plans the query, and checks the select list against the targets. It
// returns the plan and the index of the parameter of each target. vsql has no
// row types, so one target cannot get more than one column.
//
// ISO/IEC 9075-2:2023, 14.7, <select statement: single row>, Syntax Rules, 3.a, 3.b.i and 3.b.ii.2
fn (stmt SelectStatementSingleRow) plan(mut conn Connection, procedure SqlProcedure) !(&Plan, []int) {
	plan := conn.plan(create_plan(QueryExpression{
		body: stmt.query
	}, map[string]Value{}, mut conn)!)

	columns := plan.columns()
	if columns.len != stmt.targets.len {
		are := if stmt.targets.len == 1 { 'is' } else { 'are' }
		return sqlstate_42601('the select list has ${columns.len} ${pluralize(columns.len, 'column')}, but there ${are} ${stmt.targets.len} ${pluralize(stmt.targets.len, 'target')}')
	}
	mut targets := []int{}
	for i, name in stmt.targets {
		target := procedure.target(name)!
		conn.check_body_assignment(columns[i].typ, procedure.parameters[target].typ)!
		targets << target
	}

	return plan, targets
}

// check_select checks the statement without running it. usage gets the objects
// that the query uses, unless it is nil (see ViewUsage).
fn (stmt SelectStatementSingleRow) check_select(mut conn Connection, procedure SqlProcedure, usage &ViewUsage) ! {
	view_usage := conn.view_usage
	conn.view_usage = usage
	defer {
		conn.view_usage = view_usage
	}

	stmt.plan(mut conn, procedure)!
}

// select_into runs the query, and returns the parameters of the procedure after
// the targets get the values of the row. args are the parameters before it. If
// there is no row, the targets keep their values.
//
// ISO/IEC 9075-2:2023, 14.7, <select statement: single row>, General Rules, 2, 3 and 4.b.ii.2
fn (stmt SelectStatementSingleRow) select_into(mut conn Connection, procedure SqlProcedure, args []Value) ![]Value {
	mut plan, targets := stmt.plan(mut conn, procedure)!
	rows := plan.execute([]Row{})!
	if rows.len > 1 {
		return sqlstate_21000_select_into()
	}
	if rows.len == 0 {
		conn.add_warning(sqlstate_02000())
		return args
	}

	mut assigned := args.clone()
	for i, column in plan.columns() {
		typ := procedure.parameters[targets[i]].typ
		value := assignable_value(mut conn, rows[0].get_column(column)!, typ)!
		assigned[targets[i]] = conn.assign_parameter(value, typ)!
	}

	return assigned
}

// select_statement_single_row is a SELECT ... INTO, such as:
//
//   SELECT SUM(amount), COUNT(*) INTO total, orders FROM sales
//
// ISO/IEC 9075-2:2023, 14.7, <select statement: single row>
fn (mut p Parser) select_statement_single_row() !SelectStatementSingleRow {
	query, targets := p.query_specification_into(true)!

	return SelectStatementSingleRow{query, targets}
}

// select_target_list is the <select target list> of a SELECT ... INTO. A
// <target specification> is the name of a parameter.
fn (mut p Parser) select_target_list() ![]Identifier {
	mut targets := [new_column_identifier(p.identifier_chain()!.identifier)!]
	for p.accept(token_operator_comma) {
		targets << new_column_identifier(p.identifier_chain()!.identifier)!
	}

	return targets
}

// split_select_into splits a statement that starts with SELECT, and has an INTO
// that is not in parentheses, into two parts:
//
// - The <query specification>, without INTO and the <select target list>.
// - The <select target list>.
//
// For all other statements, the targets are empty.
fn split_select_into(text string) !(string, string) {
	cs := text.runes()
	mut depth := 0
	mut words := 0
	mut into_start := -1
	mut into_end := -1
	mut from := cs.len
	mut i := 0
	for i < cs.len {
		if is_comment(cs, i) {
			i = skip_comment(cs, i)!
		} else if cs[i] == `'` {
			_, i, _ = read_string_literal(cs, i)!
		} else if cs[i] == `"` {
			i = skip_delimited_identifier(cs, i)
		} else if cs[i] == `:` {
			// A host parameter name is not a keyword.
			i++
			for i < cs.len && is_identifier_char(cs[i], true) {
				i++
			}
		} else if is_identifier_char(cs[i], false) {
			start := i
			for i < cs.len && is_identifier_char(cs[i], true) {
				i++
			}
			word := cs[start..i].string().to_upper()
			words++
			if words == 1 && word != 'SELECT' {
				return text, ''
			}
			if depth == 0 && word == 'INTO' && into_start < 0 {
				into_start = start
				into_end = i
			} else if depth == 0 && word == 'FROM' && into_start >= 0 {
				from = start
				break
			}
		} else {
			if cs[i] == `(` {
				depth++
			} else if cs[i] == `)` {
				depth--
			}
			i++
		}
	}

	if into_start < 0 {
		return text, ''
	}

	return cs[..into_start].string() + ' ' + cs[from..].string(), cs[into_end..from].string()
}

// SelectTarget is a <target specification> in the <select target list>. The
// indicator is empty when there is no <indicator parameter>.
struct SelectTarget {
	parameter HostParameterDeclaration
	indicator string
}

// select_statement compiles a <select statement: single row>. The query is a
// <query specification> without INTO and the targets.
fn select_statement(query string, targets_text string, p ExternallyInvokedProcedure) !ModuleStatement {
	targets := select_target_list(targets_text, p)!

	text_sql, references := rewrite_host_parameters(query, p)!
	stmt := parse_tokens(tokenize(text_sql)!, text_sql) or { return procedure_error(p, err) }

	// The query must be a <query specification>, which cannot have ORDER BY,
	// OFFSET or FETCH. The statement starts with SELECT, so it is a query.
	//
	// ISO/IEC 9075-2:2023, 14.7, <select statement: single row>, Syntax Rules, 4
	query_expression := stmt as QueryExpression
	body := query_expression.body
	if body !is QuerySpecification || query_expression.order.len > 0
		|| query_expression.fetch != none || query_expression.offset != none {
		return sqlstate_42601('procedure ${p.name}: SELECT ... INTO cannot have UNION, EXCEPT, INTERSECT, ORDER BY, OFFSET or FETCH')
	}
	columns := select_list_degree((body as QuerySpecification).exprs)

	// The number of elements in the <select list> must be the number of
	// targets. A row type target has no C data type. With an asterisk, vsql
	// checks the number when it executes the query.
	//
	// ISO/IEC 9075-2:2023, 14.7, <select statement: single row>, Syntax Rules, 3.a and 3.b.i
	if columns >= 0 && columns != targets.len {
		are := if targets.len == 1 { 'is' } else { 'are' }
		return sqlstate_42601('procedure ${p.name}: the select list has ${columns} ${pluralize(columns, 'column')}, but there ${are} ${targets.len} ${pluralize(targets.len, 'target')}')
	}

	mut b := bind_parameters(['connection', 'exec', 'run', 'target', 'select'], references, p)!
	targets_c, assignments := bind_targets(targets, p, mut b)!
	mut c := begin('SELECT', 65) + b.c + targets_c
	call := 'vsql_m_select(SQLSTATE, ${c_string(text_sql.trim_space())}, ${b.args()}, ${targets.len}, vsql_m_t)'
	c += assign_targets(call, assignments)

	return ModuleStatement{b.sections, b.used, c}
}

// bind_targets declares the struct vsql_m_target array (vsql_m_t) for the
// targets, and returns it with the C that assigns each indicator parameter.
fn bind_targets(targets []SelectTarget, p ExternallyInvokedProcedure, mut b BoundParameters) !(string, string) {
	mut elements := []string{}
	mut assignments := ''
	for i, target in targets {
		typ := target.parameter.typ or { HostParameterType{} }
		mut max_indicator := 0
		if target.parameter.name.to_upper() !in b.used {
			b.used << target.parameter.name.to_upper()
		}
		if target.indicator != '' {
			indicator := p.indicator(target.indicator)!
			if indicator.name.to_upper() !in b.used {
				b.used << indicator.name.to_upper()
			}
			indicator_type := indicator.typ or { HostParameterType{} }
			max_indicator = indicator_type.max_indicator()
			assignments += '    *${indicator.name} = (${indicator_type.c_type()})vsql_m_t[${i}].indicator;\n'
		}
		elements << '    ${typ.c_target(target.parameter.name, max_indicator)}'
	}

	return '  struct vsql_m_target vsql_m_t[${targets.len}] = {\n${elements.join(',\n')}};\n', assignments
}

// assign_targets returns the C that calls the C function that assigns the
// targets (which returns 1 if it assigned them). Then the C assigns the
// indicator parameters.
fn assign_targets(call string, assignments string) string {
	if assignments == '' {
		return '  ${call};\n'
	}

	return '  if (${call}) {\n${assignments}  }\n'
}

// select_list_degree returns the number of columns of a <select list>, or -1
// if it has an asterisk.
fn select_list_degree(exprs SelectList) int {
	if exprs is []SelectSublist {
		for e in exprs {
			if e is QualifiedAsteriskExpr {
				return -1
			}
		}

		return exprs.len
	}

	return -1
}

// select_target_list reads the <select target list>. Each
// <target specification> is a host parameter, with an optional
// <indicator parameter>.
//
// ISO/IEC 9075-2:2023, 14.7, <select statement: single row>, Syntax Rules, 1
fn select_target_list(text string, p ExternallyInvokedProcedure) ![]SelectTarget {
	mut t := new_module_tokens(text)!
	targets := t.target_list(p, 'INTO')!
	if t.pos < t.tokens.len {
		return sqlstate_42601('procedure ${p.name}: expected FROM${t.near()}')
	}

	return targets
}

// target_list reads a list of <target specification>s (after INTO) or
// <using argument>s (after USING). Each one is a host parameter with an
// optional <indicator parameter>. A target after INTO is an output host
// parameter. It is also an input host parameter if a <value specification>
// also contains it. A target cannot be a column reference.
//
// ISO/IEC 9075-2:2023, 9.8, Host parameter mode determination, Syntax Rules, 3.b.iii and 3.b.iv
// ISO/IEC 9075-2:2023, 14.5, <fetch statement>, Syntax Rules, 1
fn (mut t ModuleTokens) target_list(p ExternallyInvokedProcedure, after string) ![]SelectTarget {
	mut targets := []SelectTarget{}
	for {
		if !t.accept(':') {
			return sqlstate_42601('procedure ${p.name}: expected a host parameter after ${after}${t.near()}')
		}
		parameter := p.reference(t.c_name('host parameter name')!)!

		mut indicator := ''
		if t.accept('INDICATOR') {
			t.expect(':')!
			indicator = t.c_name('indicator parameter')!
		} else if t.accept(':') {
			indicator = t.c_name('indicator parameter')!
		}
		targets << SelectTarget{parameter, indicator}

		if !t.accept(',') {
			break
		}
	}

	return targets
}
