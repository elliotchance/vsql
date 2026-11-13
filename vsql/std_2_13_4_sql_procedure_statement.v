module vsql

// ISO/IEC 9075-2:2023, 13.4, <SQL procedure statement>
//
// This file contains the list of the statements that an SQL-client module can
// have.
//
// The concepts are in:
//
// ISO/IEC 9075-1:2023, 4.13, SQL-statements
// ISO/IEC 9075-1:2023, 4.13.1, Classes of SQL-statements
// ISO/IEC 9075-1:2023, 4.13.2, SQL-statements classified by function

// ModuleStatement is the <SQL procedure statement> of a procedure, compiled to
// the body of its C function.
struct ModuleStatement {
	// sections are the parts of the C runtime that c uses.
	sections []string
	// parameters are the (upper case) names of the host parameters that c
	// uses.
	parameters []string
	c          string
}

// HostParameterReference is a <host parameter specification> in a statement.
// The indicator is empty when there is no <indicator parameter>. stored is true
// when the host parameter is all of the value of a store assignment.
struct HostParameterReference {
	name      string
	indicator string
mut:
	stored bool
}

// parse_module_statement compiles the statement of a procedure:
//
// - Some statements (such as CONNECT, GET DIAGNOSTICS, PREPARE and FETCH)
//   become a call to the C runtime (see module_statement).
// - START TRANSACTION uses SQLStartTran, and COMMIT and ROLLBACK use
//   SQLEndTran. ROLLBACK TO SAVEPOINT also has its own function in the C
//   runtime.
// - vsql parses each other statement when it compiles the module, so that a
//   syntax error comes at that time. The C function prepares and executes the
//   statement with libvsql, with a "?" for each host parameter.
//
// parse_module_statement also returns the names that the ModuleTokens read
// (not the grammar), for name_features.
fn parse_module_statement(text string, p ExternallyInvokedProcedure, cursors []ModuleCursor, prepared []string) !(ModuleStatement, []string) {
	tokens := tokenize(text) or { return procedure_error(p, err) }

	// A <dynamic parameter specification> can only be in a prepared statement.
	if tokens.any(it.token == token_operator_question_mark) {
		return sqlstate_42601('procedure ${p.name}: a module cannot contain a dynamic parameter (?), use a host parameter (:name)')
	}

	mut t := new_module_tokens(text)!
	statement := t.module_statement(text, p, cursors, prepared)!

	return statement, t.names
}

// module_statement compiles the statement of a procedure, see
// parse_module_statement.
fn (mut t ModuleTokens) module_statement(text string, p ExternallyInvokedProcedure, cursors []ModuleCursor, prepared []string) !ModuleStatement {
	match t.next_word() {
		'CONNECT' {
			return t.connect_statement(p)
		}
		'DISCONNECT' {
			return t.disconnect_statement(p)
		}
		'SET' {
			if t.accept('CONNECTION') {
				return t.set_connection_statement(p)
			}
			if t.accept_descriptor_keyword()! {
				t.pos--
				return t.set_descriptor_statement(p)
			}
		}
		'GET' {
			if t.accept('DIAGNOSTICS') {
				return t.get_diagnostics_statement(p)
			}
			return t.get_descriptor_statement(p)
		}
		'ALLOCATE' {
			return t.allocate_descriptor_statement(p)
		}
		'DEALLOCATE' {
			if t.accept('PREPARE') {
				return t.deallocate_prepared_statement(p, prepared)
			}
			return t.deallocate_descriptor_statement(p)
		}
		'PREPARE' {
			return t.prepare_statement(p)
		}
		'DESCRIBE' {
			return t.describe_statement(p, prepared)
		}
		'EXECUTE' {
			if t.accept('IMMEDIATE') {
				return t.execute_immediate_statement(p)
			}
			return t.execute_statement(p, prepared)
		}
		'OPEN' {
			return t.open_statement(p, cursors)
		}
		'FETCH' {
			return t.fetch_statement(p, cursors)
		}
		'CLOSE' {
			return t.close_statement(p, cursors)
		}
		else {}
	}

	// 14.7 <select statement: single row>.
	query, targets := split_select_into(text)!
	if targets != '' {
		return select_statement(query, targets, p)
	}

	text_sql, mut references := rewrite_host_parameters(text, p)!
	stmt := parse_tokens(tokenize(text_sql)!, text_sql) or { return procedure_error(p, err) }
	mark_stored_parameters(stmt, mut references)

	if stmt is RollbackStatement && stmt.savepoint != '' {
		if stmt.chain {
			return sqlstate_42601('procedure ${p.name}: AND CHAIN cannot be used with TO SAVEPOINT')
		}

		return ModuleStatement{['connection', 'rollback_to'], [], begin('ROLLBACK WORK', 62) +
			'  vsql_m_rollback_to(SQLSTATE, ${c_string(delimit_identifier(stmt.savepoint))});\n'}
	}

	return match stmt {
		QueryExpression {
			sqlstate_42601('procedure ${p.name}: a query is not an SQL procedure statement, use SELECT ... INTO')
		}
		StartTransactionStatement {
			start_transaction_statement(stmt, text_sql)
		}
		CommitStatement {
			ModuleStatement{['connection', 'end'], [], begin('COMMIT WORK', 11) +
				'  vsql_m_end(SQLSTATE, ${if stmt.chain {
					'SQL_COMMIT_AND_CHAIN'
				} else {
					'SQL_COMMIT'
				}});\n'}
		}
		RollbackStatement {
			ModuleStatement{['connection', 'end'], [], begin('ROLLBACK WORK', 62) +
				'  vsql_m_end(SQLSTATE, ${if stmt.chain {
					'SQL_ROLLBACK_AND_CHAIN'
				} else {
					'SQL_ROLLBACK'
				}});\n'}
		}
		DeclareCursor {
			sqlstate_42601('procedure ${p.name}: a cursor must be declared in the module, not in a procedure')
		}
		// The module must declare the cursor of a positioned DELETE or
		// UPDATE. The statement that the C function gives to the CLI has the
		// cursor name. A dynamic cursor is the same, but it has a different
		// COMMAND_FUNCTION. Thus, libvsql checks the statement against the
		// cursor (when it executes the statement), as for all other
		// positioned DELETE and UPDATE statements.
		//
		// ISO/IEC 9075-2:2023, 14.8, <delete statement: positioned>, Syntax Rules, 1
		// ISO/IEC 9075-2:2023, 14.13, <update statement: positioned>, Syntax Rules, 1
		// ISO/IEC 9075-2:2023, 20.23, <dynamic delete statement: positioned>, Syntax Rules, 2
		// ISO/IEC 9075-2:2023, 20.23, <dynamic delete statement: positioned>, General Rules, 1 to 6
		// ISO/IEC 9075-2:2023, 20.24, <dynamic update statement: positioned>, Syntax Rules, 2
		// ISO/IEC 9075-2:2023, 20.24, <dynamic update statement: positioned>, General Rules, 1 to 8
		DeleteStatementPositioned {
			cursor := find_module_cursor(cursors, stmt.cursor_name, p)!
			execute_statement(text_sql, references, p, if cursor.statement == '' {
				cursor.begin('DELETE CURSOR', 18)
			} else {
				cursor.begin('DYNAMIC DELETE CURSOR', 38)
			})!
		}
		UpdateStatementPositioned {
			cursor := find_module_cursor(cursors, stmt.cursor_name, p)!
			execute_statement(text_sql, references, p, if cursor.statement == '' {
				cursor.begin('UPDATE CURSOR', 81)
			} else {
				cursor.begin('DYNAMIC UPDATE CURSOR', 42)
			})!
		}
		else {
			execute_statement(text_sql, references, p, begin('', 0))!
		}
	}
}

// start_transaction_statement starts an SQL-transaction with SQLStartTran,
// which has only an access mode and an isolation level:
//
// - A SET TRANSACTION first sets the <transaction characteristics>, so that
//   SQLStartTran uses its DIAGNOSTICS SIZE.
// - Without a DIAGNOSTICS SIZE, the size is the maximum number of conditions.
//   It is not the DIAGNOSTICS SIZE of a SET TRANSACTION before the START
//   TRANSACTION (NOTE 710).
// - Without an access mode, the access mode is READ WRITE, but READ ONLY for
//   READ UNCOMMITTED (17.3, <transaction characteristics>, Syntax Rules, 4).
//
// ISO/IEC 9075-2:2023, 17.1, <start transaction statement>, General Rules, 2 to 5
fn start_transaction_statement(stmt StartTransactionStatement, text_sql string) ModuleStatement {
	mut access := ''
	mut level := 'SQL_TRANSACTION_SERIALIZABLE'
	mut has_size := false
	for mode in stmt.modes {
		match mode {
			TransactionAccessMode {
				access = if mode == .read_only {
					'SQL_TRANSACTION_READ_ONLY'
				} else {
					'SQL_TRANSACTION_READ_WRITE'
				}
			}
			IsolationLevel { level = 'SQL_TRANSACTION_${mode.str().replace(' ', '_')}' }
			DiagnosticsSize { has_size = true }
		}
	}
	if access == '' {
		access = if level == 'SQL_TRANSACTION_READ_UNCOMMITTED' {
			'SQL_TRANSACTION_READ_ONLY'
		} else {
			'SQL_TRANSACTION_READ_WRITE'
		}
	}

	// The text_sql starts with START, because rewrite_host_parameters replaces
	// each comment with a space.
	mut sql := 'SET' + text_sql.trim_space()[5..]
	if !has_size {
		if stmt.modes.len > 0 {
			sql += ','
		}
		sql += ' DIAGNOSTICS SIZE ${max_conditions}'
	}

	return ModuleStatement{['connection', 'start'], [], begin('START TRANSACTION', 111) +
		'  vsql_m_start(SQLSTATE, ${access}, ${level}, ${c_string(sql)});\n'}
}

// begin empties the first diagnostics area for a statement that is not a
// <get diagnostics statement>. It also sets the COMMAND_FUNCTION and
// COMMAND_FUNCTION_CODE from Table 39, "SQL-statement codes". They are empty
// for a statement that libvsql executes, because libvsql sets them.
//
// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 7
fn begin(command_function string, code int) string {
	return '  vsql_m_begin(${c_string(command_function)}, ${code});\n'
}

fn procedure_error(p ExternallyInvokedProcedure, err IError) IError {
	return sqlstate_42601('procedure ${p.name}: ${err.msg().all_after('syntax error: ')}')
}

// execute_statement binds each host parameter to its "?" (in the
// struct vsql_m_param array) and executes the statement, after begin.
fn execute_statement(text_sql string, references []HostParameterReference, p ExternallyInvokedProcedure, begin string) !ModuleStatement {
	b := bind_parameters(['connection', 'exec', 'run', 'execute'], references, p)!

	return ModuleStatement{b.sections, b.used, begin + b.c +
		'  vsql_m_execute(SQLSTATE, ${c_string(text_sql.trim_space())}, ${b.args()});\n'}
}

// BoundParameters is the C that binds each host parameter of a statement to
// its "?".
struct BoundParameters {
mut:
	sections []string
	// used are the (upper case) names of the host parameters.
	used []string
	// c declares vsql_m_p, which has n elements, and checks the values.
	c string
	n int
}

// args are the C arguments for the vsql_m_param array.
fn (b BoundParameters) args() string {
	return if b.n == 0 { '0, NULL' } else { '${b.n}, vsql_m_p' }
}

fn bind_parameters(sections []string, references []HostParameterReference, p ExternallyInvokedProcedure) !BoundParameters {
	mut b := BoundParameters{
		sections: sections
		n:        references.len
	}
	mut params := []string{}
	mut checks := ''
	for i, reference in references {
		// The procedure must declare each host parameter (see reference).
		parameter := p.reference(reference.name)!
		typ := parameter.typ or { HostParameterType{} }
		params << '    ${typ.c_parameter(parameter.name)}'
		b.used << parameter.name.to_upper()
		if typ.typ == .is_clob && 'clob' !in b.sections {
			b.sections << 'clob'
		}

		mut check := ''
		if typ.is_string() {
			check = 'if (!vsql_m_string(SQLSTATE, ${parameter.name}, ${typ.size()})) {\n    return;\n  }\n'
			if 'string' !in b.sections {
				b.sections << 'string'
			}
		}

		// An <indicator parameter> is an exact numeric, and a negative value is
		// NULL. The same goes for an <indicator variable> of embedded SQL, which
		// is an indicator parameter of the implied module. When the value is
		// stored, only -1 is NULL and anything less than -1 is an error.
		//
		// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target specification>, Syntax Rules, 1 and 9
		// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target specification>, General Rules, 4 and 19
		// ISO/IEC 9075-2:2023, 9.2, Store assignment, General Rules, 3.a.ii and 3.a.iii
		if reference.indicator != '' {
			indicator := p.indicator(reference.indicator)!
			b.used << indicator.name.to_upper()
			if reference.stored {
				checks += '  if (*${indicator.name} < -1) {\n    vsql_m_status(SQLSTATE, "22010");\n    return;\n  }\n'
			}
			checks += '  if (*${indicator.name} < 0) {\n    vsql_m_p[${i}].indicator = SQL_NULL_DATA;\n  }'
			checks += if check == '' { '\n' } else { ' else ${check}' }
		} else if check != '' {
			checks += '  ${check}'
		}
	}

	if params.len > 0 {
		b.c = '  struct vsql_m_param vsql_m_p[${params.len}] = {\n${params.join(',\n')}};\n' + checks
	}

	return b
}

// mark_stored_parameters finds the host parameters that are all of the value
// of a column in an INSERT or UPDATE. Only there is V of a store assignment a
// host parameter. Thus, in all other positions (such as a comparison, an
// expression or a CAST), the host parameter has the value of the
// <host parameter specification>. A value in parentheses is the same value.
// Also, the parser cannot tell a value in parentheses from a row with one
// value.
fn mark_stored_parameters(stmt Stmt, mut references []HostParameterReference) {
	mut sources := []ValueExpression{}
	match stmt {
		InsertStatement {
			for row in stmt.values {
				match row {
					[]ContextuallyTypedRowValueConstructorElement {
						for element in row {
							if element is ValueExpression {
								sources << ValueExpression(element)
							}
						}
					}
					CommonValueExpression {
						sources << ValueExpression(row)
					}
					BooleanValueExpression {
						sources << ValueExpression(row)
					}
					ContextuallyTypedValueSpecification {}
				}
			}
		}
		MergeStatement {
			for clause in stmt.clauses {
				sources << update_sources(clause.set)
				for element in clause.values {
					if element is ValueExpression {
						sources << element
					}
				}
			}
		}
		UpdateStatementSearched {
			sources << update_sources(stmt.set)
		}
		UpdateStatementPositioned {
			sources << update_sources(stmt.set)
		}
		else {}
	}

	for source in sources {
		if name := host_parameter_of(source) {
			references[name[1..].int() - 1].stored = true
		}
	}
}

fn update_sources(set []SetClause) []ValueExpression {
	mut sources := []ValueExpression{}
	for clause in set {
		if clause.source is ValueExpression {
			sources << ValueExpression(clause.source)
		}
	}

	return sources
}

// host_parameter_of returns the name of the "?" (such as "?1") of an expression
// that is only a host parameter, which rewrite_host_parameters wrote as
// CAST(? AS type). A CAST in the statement has this CAST as its operand instead.
fn host_parameter_of(e ValueExpression) ?string {
	if e is CommonValueExpression {
		if primary := common_primary_of(e) {
			if primary is ParenthesizedValueExpression {
				return host_parameter_of(*primary.e)
			}
		}
	}
	if e is BooleanValueExpression && is_parenthesized_boolean(e) {
		predicand := (*e.term.factor.expr) as BooleanPredicand

		return host_parameter_of(ValueExpression(predicand as BooleanValueExpression))
	}

	primary := value_primary_of(e) or { return none }
	if primary is CastSpecification {
		return cast_host_parameter_of(*primary.expr)
	}

	return none
}

// indicator is the host parameter of an <indicator parameter>, which must be
// an exact numeric.
//
// ISO/IEC 9075-2:2023, 6.4, <value specification> and <target specification>, Syntax Rules, 1
fn (p ExternallyInvokedProcedure) indicator(name string) !HostParameterDeclaration {
	indicator := p.reference(name)!
	indicator_type := indicator.typ or { HostParameterType{} }
	if !indicator_type.is_exact_numeric() {
		return sqlstate_42601('procedure ${p.name}: indicator parameter :${indicator.name} must be SMALLINT, INTEGER or BIGINT')
	}

	return indicator
}

// reference returns the host parameter for a <host parameter name> in the
// statement. The procedure must declare the host parameter.
//
// ISO/IEC 9075-2:2023, 13.3, <externally-invoked procedure>, Syntax Rules, 3
fn (p ExternallyInvokedProcedure) reference(name string) !HostParameterDeclaration {
	return p.parameter(name) or {
		return sqlstate_42601('procedure ${p.name}: host parameter :${name} is not declared')
	}
}

// rewrite_host_parameters replaces each <host parameter specification> (a
// host parameter name, and an optional indicator parameter) with a "?" that
// has the declared type of the host parameter. It also replaces each comment
// with a space. Each host parameter is an input host parameter (and also an
// output host parameter if it is also a target).
//
// ISO/IEC 9075-2:2023, 9.8, Host parameter mode determination, Syntax Rules, 3.b.ii and 3.b.iv
fn rewrite_host_parameters(text string, p ExternallyInvokedProcedure) !(string, []HostParameterReference) {
	return replace_host_parameters(text, fn [p] (name string) !string {
		typ := p.reference(name)!.typ or { HostParameterType{} }
		return 'CAST(? AS ${typ.sql()})'
	})
}

// replace_host_parameters replaces each <host parameter specification> with
// the SQL that replacement returns for the host parameter name, and each
// comment with a space. The ":" of a member of JSON_OBJECT is not a host
// parameter (see json_separator_colons).
fn replace_host_parameters(text string, replacement fn (string) !string) !(string, []HostParameterReference) {
	cs := text.runes()
	separators := json_separator_runes(text)!
	mut text_sql := ''
	mut references := []HostParameterReference{}
	mut i := 0
	for i < cs.len {
		if is_comment(cs, i) {
			i = skip_comment(cs, i)!
			text_sql += ' '
		} else if cs[i] == `'` {
			_, end, _ := read_string_literal(cs, i)!
			text_sql += cs[i..end].string()
			i = end
		} else if cs[i] == `"` {
			end := int_min(skip_delimited_identifier(cs, i), cs.len)
			text_sql += cs[i..end].string()
			i = end
		} else if cs[i] == `:` && i !in separators {
			name, end := read_host_parameter_name(cs, i)!
			i = end

			// <indicator parameter> ::= [ INDICATOR ] <host parameter name>
			mut indicator := ''
			mut j := skip_spaces(cs, i)
			if j + 9 < cs.len && cs[j..j + 9].string().to_upper() == 'INDICATOR'
				&& !is_identifier_char(cs[j + 9], true) {
				j = skip_spaces(cs, j + 9)
				if j >= cs.len || cs[j] != `:` {
					return sqlstate_42601('expected an indicator parameter after INDICATOR')
				}
			}
			if j < cs.len && cs[j] == `:` && j !in separators {
				indicator, i = read_host_parameter_name(cs, j)!
			}

			references << HostParameterReference{
				name:      name
				indicator: indicator
			}
			text_sql += replacement(name)!
		} else {
			text_sql += cs[i].str()
			i++
		}
	}

	return text_sql, references
}

// json_separator_runes returns each ":" in text that is the separator of a
// member of JSON_OBJECT (see json_separator_colons). Such a ":" is not a host
// parameter. The result is the positions of the runes, not of the bytes.
fn json_separator_runes(text string) ![]int {
	return json_separator_colons(tokenize(text)!).map(text[..it].runes().len)
}

// read_host_parameter_name reads ":name" at cs[i], and returns the name and
// the position after it.
fn read_host_parameter_name(cs []rune, i int) !(string, int) {
	mut j := i + 1
	for j < cs.len && is_identifier_char(cs[j], j > i + 1) {
		j++
	}
	if j == i + 1 {
		return sqlstate_42601('expected a host parameter name after :')
	}

	return cs[i + 1..j].string(), j
}

fn skip_spaces(cs []rune, i int) int {
	mut j := i
	for j < cs.len && cs[j].str().trim_space() == '' {
		j++
	}

	return j
}

// ConnectionArguments are the host parameters that a connection statement
// uses.
struct ConnectionArguments {
mut:
	sections   []string
	parameters []string
	checks     string
}

// connect_statement compiles a <connect statement> (18.1), after CONNECT.
fn (mut t ModuleTokens) connect_statement(p ExternallyInvokedProcedure) !ModuleStatement {
	t.expect('TO')!
	mut a := ConnectionArguments{
		sections: ['name', 'switch', 'connect']
	}
	mut args := ['NULL', 'NULL', 'NULL']
	if !t.accept('DEFAULT') {
		args[0] = t.connection_value(p, mut a)!
		if t.accept('AS') {
			args[1] = t.connection_value(p, mut a)!
		}
		if t.accept('USER') {
			args[2] = t.connection_value(p, mut a)!
		}
	}

	return t.connection_statement(a, begin('CONNECT', 13), 'vsql_m_connect(SQLSTATE, ${args.join(', ')})')
}

// set_connection_statement compiles a <set connection statement> (18.2), after
// SET CONNECTION.
fn (mut t ModuleTokens) set_connection_statement(p ExternallyInvokedProcedure) !ModuleStatement {
	mut a := ConnectionArguments{
		sections: ['name', 'switch', 'set_connection']
	}
	name := if t.accept('DEFAULT') { 'NULL' } else { t.connection_value(p, mut a)! }

	return t.connection_statement(a, begin('SET CONNECTION', 67), 'vsql_m_set_connection(SQLSTATE, ${name})')
}

// disconnect_statement compiles a <disconnect statement> (18.3), after
// DISCONNECT.
fn (mut t ModuleTokens) disconnect_statement(p ExternallyInvokedProcedure) !ModuleStatement {
	mut a := ConnectionArguments{
		sections: ['name', 'disconnect']
	}
	mut args := ''
	if t.accept('DEFAULT') {
		args = "'D', NULL"
	} else if t.accept('ALL') {
		args = "'A', NULL"
	} else if t.accept('CURRENT') {
		args = "'C', NULL"
	} else {
		args = "'n', ${t.connection_value(p, mut a)!}"
	}

	return t.connection_statement(a, begin('DISCONNECT', 22), 'vsql_m_disconnect(SQLSTATE, ${args})')
}

fn (t ModuleTokens) connection_statement(a ConnectionArguments, begin string, call string) !ModuleStatement {
	if t.pos < t.tokens.len {
		return sqlstate_42601('unexpected${t.near()}')
	}

	return ModuleStatement{a.sections, a.parameters, '${begin}${a.checks}  ${call};\n'}
}

// connection_value returns the C value of a connection name, SQL-server name or
// user name. It is a <simple value specification>: a character string literal,
// or a host parameter that is a CHARACTER or CHARACTER VARYING.
fn (mut t ModuleTokens) connection_value(p ExternallyInvokedProcedure, mut a ConnectionArguments) !string {
	if tok := t.peek() {
		if tok.kind == .literal {
			t.pos++
			return c_string(tok.text)
		}
	}

	if t.accept(':') {
		parameter := p.reference(t.c_name('host parameter name')!)!
		typ := parameter.typ or { HostParameterType{} }
		if !typ.is_string() {
			return sqlstate_42601('procedure ${p.name}: host parameter :${parameter.name} must be CHARACTER or CHARACTER VARYING')
		}
		a.parameters << parameter.name.to_upper()
		a.checks += '  if (!vsql_m_string(SQLSTATE, ${parameter.name}, ${typ.size()})) {\n    return;\n  }\n'
		a.sections << 'string'

		return parameter.name
	}

	return sqlstate_42601('procedure ${p.name}: expected a string or a host parameter${t.near()}')
}

// cast_host_parameter_of returns the name of the "?" (such as "?1") that is
// the operand of a CAST. rewrite_host_parameters writes each host parameter as
// such a CAST, for example ":x" becomes "CAST(? AS INTEGER)".
fn cast_host_parameter_of(operand CastOperand) ?string {
	if operand is ValueExpression {
		return dynamic_parameter_of(ValueExpression(operand))?.name
	}

	return none
}
