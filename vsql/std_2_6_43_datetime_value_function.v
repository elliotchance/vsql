module vsql

import strings

// ISO/IEC 9075-2:2023, 6.43, <datetime value function>
//
// This file contains the datetime functions, such as CURRENT_DATE and
// CURRENT_TIMESTAMP.

type DatetimeValueFunction = CurrentDate
	| CurrentTime
	| CurrentTimestamp
	| LocalTime
	| LocalTimestamp

fn (e DatetimeValueFunction) pstr(_ map[string]Value) string {
	return match e {
		CurrentDate { 'CURRENT_DATE' }
		CurrentTime { 'CURRENT_TIME(${e.prec})' }
		LocalTime { 'LOCALTIME(${e.prec})' }
		CurrentTimestamp { 'CURRENT_TIMESTAMP(${e.prec})' }
		LocalTimestamp { 'LOCALTIMESTAMP(${e.prec})' }
	}
}

// check_deterministic is a function of its own, because -autofree does not
// free a local before a return with a struct literal.
fn (e DatetimeValueFunction) check_deterministic(mut c Compiler) ! {
	text := e.pstr(c.params)
	c.check_deterministic(text)!
}

// compile gives each function its type. LOCALTIME and LOCALTIMESTAMP are
// CURRENT_TIME and CURRENT_TIMESTAMP without the time zone. They all return the
// statement timestamp (see set_statement_timestamp). vsql knows this timestamp
// only when it executes the statement. Thus, a prepared statement has a new
// time each time that vsql executes it.
//
// ISO/IEC 9075-2:2023, 6.43, <datetime value function>, Syntax Rules, 1-3
// ISO/IEC 9075-2:2023, 6.43, <datetime value function>, General Rules, 1-3
// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 5
fn (e DatetimeValueFunction) compile(mut c Compiler) !BoundExpr {
	e.check_deterministic(mut c)!

	match e {
		CurrentDate {
			return BoundExpr{
				eval_fn:      eval_current_date
				typ:          new_type('DATE', 0, 0)
				contains_agg: false
			}
		}
		CurrentTime {
			if e.prec > 6 {
				return sqlstate_42601('${DatetimeValueFunction(e).pstr(c.params)}: cannot have precision greater than 6')
			}

			return BoundExpr{
				eval_fn:      eval_current_time
				data:         DatetimeFunctionData{e.prec}
				typ:          new_type('TIME WITH TIME ZONE', e.prec, 0)
				contains_agg: false
			}
		}
		CurrentTimestamp {
			if e.prec > 6 {
				return sqlstate_42601('${DatetimeValueFunction(e).pstr(c.params)}: cannot have precision greater than 6')
			}

			return BoundExpr{
				eval_fn:      eval_current_timestamp
				data:         DatetimeFunctionData{e.prec}
				typ:          new_type('TIMESTAMP WITH TIME ZONE', e.prec, 0)
				contains_agg: false
			}
		}
		LocalTime {
			if e.prec > 6 {
				return sqlstate_42601('${DatetimeValueFunction(e).pstr(c.params)}: cannot have precision greater than 6')
			}

			return BoundExpr{
				eval_fn:      eval_localtime
				data:         DatetimeFunctionData{e.prec}
				typ:          new_type('TIME WITHOUT TIME ZONE', e.prec, 0)
				contains_agg: false
			}
		}
		LocalTimestamp {
			if e.prec > 6 {
				return sqlstate_42601('${DatetimeValueFunction(e).pstr(c.params)}: cannot have precision greater than 6')
			}

			return BoundExpr{
				eval_fn:      eval_localtimestamp
				data:         DatetimeFunctionData{e.prec}
				typ:          new_type('TIMESTAMP WITHOUT TIME ZONE', e.prec, 0)
				contains_agg: false
			}
		}
	}
}

// DatetimeFunctionData is the precision of a datetime function. These
// functions have no op, because the time changes for each statement.
struct DatetimeFunctionData {
	prec int
}

fn eval_current_date(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	return new_date_value(local_now(conn).strftime('%Y-%m-%d'))!
}

fn eval_current_time(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as DatetimeFunctionData)
	return new_time_value(time_value(conn, d.prec, true))!
}

fn eval_current_timestamp(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as DatetimeFunctionData)
	return timestamp_value(local_now(conn), d.prec, conn.statement_time_zone)
}

fn eval_localtime(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as DatetimeFunctionData)
	return new_time_value(time_value(conn, d.prec, false))!
}

fn eval_localtimestamp(mut conn Connection, e &BoundExpr, data Row, params map[string]Value) !Value {
	d := &(e.data as DatetimeFunctionData)
	return timestamp_value(local_now(conn), d.prec, none)
}

struct CurrentDate {}

struct CurrentTime {
	prec int
}

struct LocalTime {
	prec int
}

struct CurrentTimestamp {
	prec int
}

struct LocalTimestamp {
	prec int
}

fn time_value(conn &Connection, prec int, include_offset bool) string {
	now := local_now(conn)

	// A builder, because -autofree frees neither the old value of "+=" nor a
	// call result that is an argument or an operand.
	whole := now.strftime('%H:%M:%S')
	mut sb := strings.new_builder(32)
	sb.write_string(whole)
	if prec > 0 {
		// The first prec digits of the microseconds.
		mut fraction := i64(now.nanosecond / 1000)
		for _ in prec .. 6 {
			fraction /= 10
		}
		sb.write_u8(`.`)
		write_zpad(mut sb, fraction, prec)
	}
	if include_offset {
		offset := time_zone_str(conn.statement_time_zone)
		sb.write_string(offset)
	}

	return sb.str()
}

// is_datetime_value_function reports whether token starts a <datetime value
// function>.
fn is_datetime_value_function(token int) bool {
	return token in [token_current_date, token_current_time, token_current_timestamp, token_localtime,
		token_localtimestamp]
}

// datetime_value_function is a <datetime value function>. CURRENT_TIME and
// CURRENT_TIMESTAMP are flagged with F411, and a precision other than 0 (or 6
// for a timestamp) with F555.
//
// ISO/IEC 9075-2:2023, 6.43, <datetime value function>, Conformance Rules, 1-4
fn (mut p Parser) datetime_value_function() !DatetimeValueFunction {
	token := p.peek()
	p.pos++
	if token == token_current_date {
		return DatetimeValueFunction(CurrentDate{})
	}
	if token in [token_current_time, token_current_timestamp] {
		p.flag('F411')
	}

	if !p.accept(token_operator_left_paren) {
		return match token {
			token_current_time { DatetimeValueFunction(CurrentTime{default_time_precision}) }
			token_current_timestamp {
				DatetimeValueFunction(CurrentTimestamp{default_timestamp_precision})
			}
			token_localtime { DatetimeValueFunction(LocalTime{0}) }
			else { DatetimeValueFunction(LocalTimestamp{6}) }
		}
	}

	precision := p.unsigned_integer()!.int()
	p.expect(token_operator_right_paren)!
	if token in [token_current_time, token_localtime] {
		if precision != 0 {
			p.flag('F555')
		}
	} else if precision !in [0, 6] {
		p.flag('F555')
	}

	return match token {
		token_current_time { DatetimeValueFunction(CurrentTime{precision}) }
		token_current_timestamp { DatetimeValueFunction(CurrentTimestamp{precision}) }
		token_localtime { DatetimeValueFunction(LocalTime{precision}) }
		else { DatetimeValueFunction(LocalTimestamp{precision}) }
	}
}
