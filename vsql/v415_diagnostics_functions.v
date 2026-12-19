module vsql

import math

// The diagnostics functions (V415-01 to V415-41) read the diagnostics area of
// the previous statement of the connection, like a
// <get diagnostics statement> in an SQL-client module. They are:
//
// - ROW_COUNT, TRANSACTION_ACTIVE, RETURNED_SQLSTATE and MESSAGE_TEXT.
// - DIAGNOSTICS, which reads each statement or condition information item by
//   its name.
//
// The statement that calls one replaces the diagnostics area when it
// finishes, so they are NOT DETERMINISTIC.
//
// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 7

// DiagnosticsArea is the diagnostics area of a statement. Each statement of
// the connection replaces it, but not a statement that another statement
// runs. The conditions are the exception condition (if the statement failed),
// and then the warnings. The warnings are no data (02000) first, and then the
// other warnings in the order that vsql raised them. ROW_COUNT is the same as
// SQLRowCount in libvsql.
//
// ISO/IEC 9075-2:2023, 4.38, Diagnostics area
// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2.a, 2.b, 2.f, 2.h, 2.i, 2.j and 3
struct DiagnosticsArea {
	command_function         string
	command_function_code    int
	row_count                i64
	transactions_committed   int
	transactions_rolled_back int
	transaction_active       bool
	conditions               []IError
	more                     bool
}

// StatementDiagnostics is the data that is necessary to make the diagnostics
// area of the statement that runs now. depth is the number of statements (or
// parts of one, such as Connection.direct) that run now. Thus, a statement
// that another statement runs does not replace the diagnostics area.
//
// vsql keeps the warnings (and more_conditions) of the connection from before
// the statement until the statement finishes. This is because
// Connection.warnings collects the warnings of each statement until
// clear_warnings. With -autofree, vsql does not move the warnings. Instead,
// first_warning is the position in Connection.warnings of the first warning of
// the statement. dropped_warnings is Connection.total_dropped_warnings when the
// statement started. When vsql drops warnings because of the limit, the
// position of the first warning of the statement goes down by the same number.
struct StatementDiagnostics {
mut:
	depth                 int
	warnings              []IError
	first_warning         int
	dropped_warnings      int
	more                  bool
	was_active            bool
	command_function      string
	command_function_code int
	has_command           bool
	is_rollback           bool
}

// vsql calls begin_diagnostics when a statement starts, and end_diagnostics
// when it finishes.
fn (mut conn Connection) begin_diagnostics() {
	if conn.statement_diagnostics.depth == 0 {
		$if autofree {
			conn.statement_diagnostics = StatementDiagnostics{
				first_warning:    conn.warnings.len
				dropped_warnings: conn.total_dropped_warnings
				was_active:       conn.in_transaction()
			}
		} $else {
			conn.statement_diagnostics = StatementDiagnostics{
				warnings:   conn.warnings
				more:       conn.more_conditions
				was_active: conn.in_transaction()
			}
			conn.warnings = []IError{}
			conn.more_conditions = false
		}
	}
	conn.statement_diagnostics.depth++
}

// set_command_function identifies the statement that runs now, for the
// COMMAND_FUNCTION of its diagnostics area.
fn (mut conn Connection) set_command_function(p PreparedStmt) {
	if !conn.statement_diagnostics.has_command {
		conn.statement_diagnostics.command_function, conn.statement_diagnostics.command_function_code = p.command_function()
		conn.statement_diagnostics.has_command = true
		// A local, because -autofree does not free a call result that is
		// compared.
		savepoint := p.rollback_savepoint()
		conn.statement_diagnostics.is_rollback = savepoint == ''
	}
}

// statement_failed replaces the diagnostics area for a statement that vsql
// could not parse or prepare, if it is not part of another statement.
fn (mut conn Connection) statement_failed(err IError) {
	if conn.statement_diagnostics.depth == 0 {
		conn.begin_diagnostics()
		conn.end_diagnostics(0, err)
	}
}

// end_diagnostics replaces the diagnostics area when the outermost statement
// finishes, with err when it failed. A COMMIT commits an SQL-transaction. A
// ROLLBACK (without TO SAVEPOINT), or an error that ends the SQL-transaction,
// rolls back an SQL-transaction. When there are more conditions than the
// DIAGNOSTICS SIZE, vsql keeps the most recent warnings.
fn (mut conn Connection) end_diagnostics(row_count i64, err ?IError) {
	conn.statement_diagnostics.depth--
	if conn.statement_diagnostics.depth > 0 {
		return
	}

	conn.replace_diagnostics(row_count, err)
	conn.statement_diagnostics = StatementDiagnostics{}
}

// replace_diagnostics replaces the diagnostics area with the area of the
// statement that finished (see end_diagnostics).
fn (mut conn Connection) replace_diagnostics(row_count i64, err ?IError) {
	s := &conn.statement_diagnostics
	$if autofree {
		// The warnings of the statement are at the end of conn.warnings (see
		// StatementDiagnostics). vsql makes the diagnostics area in an arena of
		// its own. The arena stays until the next statement replaces the
		// diagnostics area.
		dropped := conn.total_dropped_warnings - s.dropped_warnings
		first := math.max(0, s.first_warning - dropped)
		h, paused := kept_arena_begin()
		warnings := conn.warnings[first..].clone()
		area := diagnostics_area(s, warnings, dropped > s.first_warning, row_count, err,
			conn.condition_area_limit, conn.in_transaction())
		kept_arena_end(h, paused)
		$if !vsql_arena ? {
			// Without the arena, old frees the area that this one replaces.
			old := DiagnosticsAreaBox{unsafe { *(&conn.diagnostics) }}
			_ = old
		}
		conn.diagnostics = area
		conn.free_kept_arena(conn.diagnostics_arena)
		conn.diagnostics_arena = h
	} $else {
		warnings := conn.warnings
		more := conn.more_conditions
		conn.warnings = s.warnings
		conn.more_conditions = s.more || more
		for warning in warnings {
			conn.add_warning(warning)
		}
		conn.diagnostics = diagnostics_area(s, warnings, more, row_count, err, conn.condition_area_limit,
			conn.in_transaction())
	}
}

// DiagnosticsAreaBox holds a diagnostics area, so that -autofree frees it (see
// replace_diagnostics).
struct DiagnosticsAreaBox {
	area DiagnosticsArea
}

// diagnostics_area is the diagnostics area of the statement s, which has the
// warnings. more is true if vsql dropped warnings of the statement. With
// -autofree, the area has copies of err and of the warnings. limit is the
// DIAGNOSTICS SIZE, and active is true if an SQL-transaction is active now.
fn diagnostics_area(s &StatementDiagnostics, warnings []IError, more bool, row_count i64, err ?IError, limit int, active bool) DiagnosticsArea {
	mut conditions := []IError{}
	if e := err {
		conditions << copy_error(e)
	}
	// The indexes of the warnings, with no data (class 02) first. Indexes,
	// because filter() copies each error, and -autofree does not free the
	// result of filter() in a variable
	// (https://github.com/vlang/v/issues/33831).
	mut ordered := []int{cap: warnings.len}
	for no_data in [true, false] {
		for i in 0 .. warnings.len {
			sqlstate := sqlstate_from_int(warnings[i].code())
			if sqlstate.starts_with('02') == no_data {
				ordered << i
			}
		}
	}
	keep := math.min(ordered.len, limit - conditions.len)
	for i in ordered.len - keep .. ordered.len {
		conditions << copy_error(warnings[ordered[i]])
	}

	failed := err != none
	return DiagnosticsArea{
		command_function:         s.command_function.clone()
		command_function_code:    s.command_function_code
		row_count:                row_count
		transactions_committed:   if !failed && s.command_function_code == 11 { 1 } else { 0 }
		transactions_rolled_back: if (!failed && s.command_function_code == 62 && s.is_rollback)
			|| (failed && s.was_active && !active) {
			1
		} else {
			0
		}
		transaction_active:       active
		conditions:               conditions
		more:                     more || keep < ordered.len
	}
}

// diagnostics_arg_names are the names of the parameters of the functions in
// this file (see builtin_arg_names).
const diagnostics_arg_names = {
	'MESSAGE_TEXT':      ['N']
	'RETURNED_SQLSTATE': ['N']
}

fn register_diagnostics_funcs(mut conn Connection) ! {
	bigint := Type{SQLType.is_bigint, 0, 0, false, false}
	varchar := Type{SQLType.is_varchar, 0, 0, false, false}

	conn.register_func(Func{'ROW_COUNT', [], false, func_row_count, bigint, false, false, [
		vsql_row_count,
	], [], false})!
	conn.register_func(Func{'TRANSACTION_ACTIVE', [], false, func_transaction_active, bigint, false, false, [
		vsql_transaction_active,
	], [], false})!
	// arg_lists is a local, because -autofree does not free the arrays in an
	// array literal that a for loop iterates.
	arg_lists := [[]Type{}, [bigint]]
	for args in arg_lists {
		conn.register_func(Func{'RETURNED_SQLSTATE', args, false, func_returned_sqlstate, varchar, false, false, [
			vsql_returned_sqlstate,
		], [], false})!
		conn.register_func(Func{'MESSAGE_TEXT', args, false, func_message_text, varchar, false, false, [
			vsql_message_text,
		], [], false})!
	}
}

// DiagnosticsFunction is DIAGNOSTICS(item) for a statement information item,
// or DIAGNOSTICS(item, n) for a condition information item. The item is its
// name in a <get diagnostics statement>. The SQL Flagger flags each item with
// its own code, from V415-05 (see vsql_diagnostics_items).
struct DiagnosticsFunction {
	item   string
	number ?ValueExpression
}

// diagnostics_function is DIAGNOSTICS(item) or DIAGNOSTICS(item, n) (V415-05
// to V415-41). It reads an item of the diagnostics area of the previous
// statement, by its name in a <get diagnostics statement>. The item is a name,
// not an expression, so vsql knows its type (see new_diagnostics_function).
fn (mut p Parser) diagnostics_function() !DiagnosticsFunction {
	p.expect(token_diagnostics)!
	p.expect(token_operator_left_paren)!
	item := p.identifier()!
	mut number := ?ValueExpression(none)
	if p.accept(token_operator_comma) {
		number = p.value_expression()!
	}
	p.expect(token_operator_right_paren)!

	return new_diagnostics_function(mut p, item, number)!
}

// new_diagnostics_function is a syntax error when:
//
// - The item is not the name of a statement or condition information item.
// - The item is a statement information item with a condition number, or a
//   condition information item without a condition number.
//
// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, Format
fn new_diagnostics_function(mut p Parser, item IdentifierChain, number ?ValueExpression) !DiagnosticsFunction {
	name := item.identifier.to_upper()
	index := vsql_diagnostics_items.index(name)
	if index < 0 {
		return sqlstate_42601('DIAGNOSTICS has no item ${item.identifier}')
	}
	is_statement := name in statement_information_items
	if is_statement && number != none {
		return sqlstate_42601('DIAGNOSTICS(${name}) is a statement information item, so it cannot have a condition number')
	}
	if !is_statement && number == none {
		return sqlstate_42601('DIAGNOSTICS(${name}, n) is a condition information item, so it needs a condition number')
	}
	p.flag('V415-${index + 5:02}')

	return DiagnosticsFunction{name, number}
}

fn (e DiagnosticsFunction) pstr(params map[string]Value) string {
	if number := e.number {
		return 'DIAGNOSTICS(${e.item}, ${number.pstr(params)})'
	}

	return 'DIAGNOSTICS(${e.item})'
}

// compile gives the result the type of the item: BIGINT for an exact numeric
// item, and CHARACTER VARYING for the others. The condition number must be
// exact numeric with a scale of 0 (zero). It is NOT DETERMINISTIC, like the
// other diagnostics functions.
//
// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, Syntax Rules, 1 and 3
fn (e DiagnosticsFunction) compile(mut c Compiler) !BoundExpr {
	c.check_deterministic('non-deterministic function DIAGNOSTICS')!
	c.conn.vary_subqueries(0)

	mut number := BoundExpr{
		eval_fn:      eval_diagnostics_no_number
		typ:          Type{.is_bigint, 0, 0, false, false}
		contains_agg: false
	}
	if n := e.number {
		number = n.compile(mut c)!
		if number.typ.typ !in [.is_smallint, .is_integer, .is_bigint, .is_numeric, .is_decimal]
			|| number.typ.scale != 0 {
			return sqlstate_42804('in the condition number of DIAGNOSTICS(${e.item}, n)',
				'SMALLINT, INTEGER or BIGINT', number.typ.str())
		}
	}

	item := e.item
	typ := if item in exact_numeric_diagnostics_items {
		Type{.is_bigint, 0, 0, false, false}
	} else {
		Type{.is_varchar, 0, 0, false, false}
	}

	return BoundExpr{
		eval_fn:      eval_diagnostics
		args:         [number]
		data:         DiagnosticsData{item, typ}
		typ:          typ
		contains_agg: number.contains_agg
	}
}

// DiagnosticsData is the BoundData of DIAGNOSTICS.
struct DiagnosticsData {
	item string
	typ  Type
}

fn eval_diagnostics_no_number(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	return new_bigint_value(0)
}

fn eval_diagnostics(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as DiagnosticsData)
	n := e.args[0].eval(mut conn, data, params)!
	if n.is_null {
		return new_null_value(d.typ.typ)
	}

	return diagnostics_item(conn, d.item, n.as_int())
}

// condition_number is the number of the condition (from the last argument, or
// 1 when there is no argument). It is 0 (zero) when the diagnostics area does
// not have that condition. A number less than 1 is never a condition.
//
// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 3
fn condition_number(conn &Connection, args []Value) !int {
	n := if args.len > 0 { args.last().int_value() } else { 1 }
	if n < 1 {
		return sqlstate_35000()
	}

	return if n > conn.diagnostics.conditions.len { 0 } else { int(n) }
}

// ROW_COUNT() BIGINT
fn func_row_count(ctx FunctionContext, _ []Value) !Value {
	return new_bigint_value(ctx.conn.diagnostics.row_count)
}

// TRANSACTION_ACTIVE() BIGINT
fn func_transaction_active(ctx FunctionContext, _ []Value) !Value {
	return new_bigint_value(if ctx.conn.diagnostics.transaction_active { 1 } else { 0 })
}

// RETURNED_SQLSTATE([n]) CHARACTER VARYING
fn func_returned_sqlstate(ctx FunctionContext, args []Value) !Value {
	n := condition_number(ctx.conn, args)!
	if n == 0 {
		return new_null_value(.is_varchar)
	}

	return new_varchar_value(sqlstate_from_int(ctx.conn.diagnostics.conditions[n - 1].code()))
}

// MESSAGE_TEXT([n]) CHARACTER VARYING
fn func_message_text(ctx FunctionContext, args []Value) !Value {
	n := condition_number(ctx.conn, args)!
	if n == 0 {
		return new_null_value(.is_varchar)
	}

	return message_text_value(ctx.conn.diagnostics.conditions[n - 1])
}

// message_text_value is the message of condition as a VARCHAR. msg() returns a
// copy (see SQLState.msg), and -autofree does not free it, even in a local.
// new_varchar_value copies it again, thus it is freed here.
@[manualfree]
fn message_text_value(condition IError) Value {
	msg := condition.msg()
	value := new_varchar_value(msg)
	$if autofree {
		$if !vsql_arena ? {
			unsafe { msg.free() }
		}
	}
	return value
}

// message_length is the length of the message of condition, in characters or
// octets. It frees the copy of msg() (see message_text_value).
@[manualfree]
fn message_length(condition IError, octets bool) int {
	msg := condition.msg()
	length := if octets { msg.len } else { msg.len_utf8() }
	$if autofree {
		$if !vsql_arena ? {
			unsafe { msg.free() }
		}
	}
	return length
}

// diagnostics_item is an item of the diagnostics area, the same as
// GET DIAGNOSTICS in an SQL-client module. A condition information item is an
// item of the condition with the number in number. These items are always
// empty:
//
// - The routine, trigger and parameter items, because vsql does not have them.
// - CONNECTION_NAME and SERVER_NAME, because a connection does not know its
//   name.
//
// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 2 and 4
fn diagnostics_item(conn &Connection, item string, number i64) !Value {
	da := conn.diagnostics
	is_number := item in exact_numeric_diagnostics_items
	if item in statement_information_items {
		return match item {
			'NUMBER' { new_bigint_value(da.conditions.len) }
			'MORE' { new_varchar_value(if da.more { 'Y' } else { 'N' }) }
			'COMMAND_FUNCTION' { new_varchar_value(da.command_function) }
			'COMMAND_FUNCTION_CODE' { new_bigint_value(da.command_function_code) }
			'ROW_COUNT' { new_bigint_value(da.row_count) }
			'TRANSACTIONS_COMMITTED' { new_bigint_value(da.transactions_committed) }
			'TRANSACTIONS_ROLLED_BACK' { new_bigint_value(da.transactions_rolled_back) }
			'TRANSACTION_ACTIVE' { new_bigint_value(if da.transaction_active { 1 } else { 0 }) }
			// DYNAMIC_FUNCTION and DYNAMIC_FUNCTION_CODE, because the statement
			// is not dynamic SQL.
			else {
				if is_number { new_bigint_value(0) } else { new_varchar_value('') }
			}
		}
	}

	n := condition_number(conn, [new_bigint_value(number)])!
	if n == 0 {
		return new_null_value(if is_number { .is_bigint } else { .is_varchar })
	}
	condition := da.conditions[n - 1]
	sqlstate := sqlstate_from_int(condition.code())
	constraint := violated_constraint(condition) or { Identifier{} }
	table := condition_table(condition) or { Identifier{} }

	return match item {
		'RETURNED_SQLSTATE' { new_varchar_value(sqlstate) }
		'MESSAGE_TEXT' { message_text_value(condition) }
		'MESSAGE_LENGTH' { new_bigint_value(message_length(condition, false)) }
		'MESSAGE_OCTET_LENGTH' { new_bigint_value(message_length(condition, true)) }
		'CONDITION_NUMBER' { new_bigint_value(n) }
		'CLASS_ORIGIN' { new_varchar_value(sqlstate_origin(sqlstate[0])) }
		'SUBCLASS_ORIGIN' { new_varchar_value(sqlstate_origin(sqlstate[2])) }
		'CONSTRAINT_CATALOG' { new_varchar_value(constraint.catalog_name) }
		'CONSTRAINT_SCHEMA' { new_varchar_value(constraint.schema_name) }
		'CONSTRAINT_NAME' { new_varchar_value(constraint.entity_name) }
		'CATALOG_NAME' { new_varchar_value(table.catalog_name) }
		'SCHEMA_NAME' { new_varchar_value(table.schema_name) }
		'TABLE_NAME' { new_varchar_value(table.entity_name) }
		'COLUMN_NAME' { new_varchar_value(table.sub_entity_name) }
		'CURSOR_NAME' {
			new_varchar_value(invalid_cursor(condition) or { conflicting_cursor(condition) or { '' } })
		}
		// The routine, trigger and parameter items, CONNECTION_NAME and
		// SERVER_NAME.
		else {
			if is_number { new_bigint_value(0) } else { new_varchar_value('') }
		}
	}
}

// sqlstate_origin is the CLASS_ORIGIN (or SUBCLASS_ORIGIN) of an SQLSTATE that
// starts with c. The standard defines a class (or subclass) that starts with 0
// to 4 or A to H. vsql defines all of the other classes.
//
// ISO/IEC 9075-2:2023, 23.1, <get diagnostics statement>, General Rules, 4.b and 4.c
fn sqlstate_origin(c u8) string {
	return if c in '01234ABCDEFGH'.bytes() { 'ISO 9075' } else { 'vsql' }
}
