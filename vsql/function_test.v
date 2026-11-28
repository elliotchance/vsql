module vsql

// function_test.v tests custom functions (register_function) and the clock.

import time

// A custom function that returns a NUMERIC has the type it's registered with,
// even if it has the name of a builtin numeric function, and it may return NULL.
fn test_custom_function_returns_numeric() ! {
	mut db := open(':memory:')!
	db.register_function('half(numeric) numeric', fn (_ FunctionContext, a []Value) !Value {
		return new_numeric_value('${a[0].numeric_value().f64() / 2}')
	})!
	db.register_function('abs(varchar) numeric', fn (_ FunctionContext, a []Value) !Value {
		return new_null_value(.is_numeric)
	})!

	assert db.query('VALUES half(5)')!.rows[0].get_string('COL1')! == '2.5'
	assert db.query("VALUES abs('x')")!.rows[0].get_null('COL1')!
}

// Builtin functions return NULL when any argument is NULL, but custom functions
// must still be called (CALLED ON NULL INPUT) so they can handle NULL
// themselves.
fn test_custom_function_receives_null() ! {
	mut db := open(':memory:')!
	db.register_function('is_missing(float) float', fn (_ FunctionContext, a []Value) !Value {
		return new_double_precision_value(if a[0].is_null { 1 } else { 0 })
	})!

	db.query('CREATE TABLE t (x FLOAT)')!
	db.query('INSERT INTO t (x) VALUES (NULL)')!
	db.query('INSERT INTO t (x) VALUES (1.5)')!

	mut results := []f64{}
	for row in db.query('SELECT is_missing(x) AS m FROM t')! {
		results << row.get_f64('M')!
	}

	assert results == [1.0, 0.0]
}

fn test_custom_function_with_two_arguments() ! {
	mut db := open(':memory:')!
	db.register_function('add_both(float, float) float', fn (_ FunctionContext, a []Value) !Value {
		return new_double_precision_value(a[0].f64_value() + a[1].f64_value())
	})!

	mut results := []f64{}
	for row in db.query('VALUES add_both(1.5, 2)')! {
		results << row.get_f64('COL1')!
	}

	assert results == [3.5]
}

// A custom function is NOT DETERMINISTIC, so it can't be used in a CHECK
// constraint.
fn test_custom_function_in_check_constraint() ! {
	mut db := open(':memory:')!
	db.register_function('double_it(integer) integer', fn (_ FunctionContext, a []Value) !Value {
		return new_integer_value(int(a[0].int_value() * 2))
	})!

	db.query('CREATE TABLE t (x INTEGER CHECK (double_it(x) > 0))') or {
		assert err.msg() == 'syntax error: non-deterministic function DOUBLE_IT cannot be used in a CHECK constraint'
		return
	}
	assert false
}

struct SQLTestCallCounter {
mut:
	calls int
}

// A custom function is NOT DETERMINISTIC, so a subquery that uses it is
// evaluated for each row, even though it doesn't refer to the outer query. A
// subquery without one is only evaluated once for the statement.
fn test_custom_function_in_subquery() ! {
	mut db := open(':memory:')!
	mut counter := &SQLTestCallCounter{}
	db.register_function('next_call(integer) integer', fn [mut counter] (_ FunctionContext, a []Value) !Value {
		counter.calls++
		return new_integer_value(counter.calls)
	})!

	db.query('CREATE TABLE t (x INTEGER)')!
	db.query('INSERT INTO t (x) VALUES (1), (2), (3)')!

	mut results := []int{}
	for row in db.query('SELECT x + (VALUES next_call(0)) AS c FROM t')! {
		results << row.get_int('C')!
	}
	assert results == [2, 4, 6]

	results = []
	for row in db.query('SELECT x + (SELECT MAX(x) FROM t) AS c FROM t')! {
		results << row.get_int('C')!
	}
	assert results == [4, 5, 6]
}

// A parameter can have a name before its type, which is shown by the PARAMETERS
// view. It's upper case unless it's quoted, and a parameter without a name is
// NULL.
//
// ISO/IEC 9075-11:2006, 6.31, PARAMETERS base table, Description, 7
fn test_custom_function_parameter_names() ! {
	mut db := open(':memory:')!
	db.register_function('named(amount double precision, "Places" integer, varchar) varchar', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('')
	})!
	db.register_function('unnamed(integer) integer', fn (_ FunctionContext, a []Value) !Value {
		return new_integer_value(0)
	})!

	mut names := []string{}
	for row in db.query("SELECT specific_name, parameter_name, data_type FROM information_schema.parameters WHERE specific_name IN ('NAMED_1', 'UNNAMED_1')")! {
		names << '${row.get_string('SPECIFIC_NAME')!} ${row.get_string('PARAMETER_NAME')!} ${row.get_string('DATA_TYPE')!}'
	}
	assert names == ['NAMED_1 AMOUNT DOUBLE PRECISION', 'NAMED_1 Places INTEGER',
		'NAMED_1 NULL CHARACTER VARYING', 'UNNAMED_1 NULL INTEGER']

	assert register_function_error(mut db, 'foo(n nosuchtype) integer') == '42601 syntax error: unknown type: NOSUCHTYPE'
	assert register_function_error(mut db, 'foo("n integer) integer') == '42601 syntax error: invalid function parameter: "n integer'
}

// A function is identified by its name and argument types, so another function
// with the same ones can't be registered, even if it returns a different type.
fn test_custom_function_already_exists() ! {
	mut db := open(':memory:')!
	db.register_function('foo(integer) integer', fn (_ FunctionContext, a []Value) !Value {
		return new_integer_value(1)
	})!

	assert register_function_error(mut db, 'foo(integer) varchar') == '42723 duplicate function: FOO(INTEGER)'

	// The same for a builtin function, and for CHARACTER, which is the same as
	// CHARACTER VARYING.
	assert register_function_error(mut db, 'abs(double precision) double precision') == '42723 duplicate function: ABS(DOUBLE PRECISION)'
	assert register_function_error(mut db, 'char_length(character) integer') == '42723 duplicate function: CHAR_LENGTH(CHARACTER)'

	// A function with the same name and different argument types is fine.
	db.register_function('foo(varchar) varchar', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('three')
	})!

	assert db.query('VALUES foo(5)')!.rows[0].get_string('COL1')! == '1'
	assert db.query("VALUES foo('x')")!.rows[0].get_string('COL1')! == 'three'
}

fn register_function_error(mut db Connection, prototype string) string {
	db.register_function(prototype, fn (_ FunctionContext, a []Value) !Value {
		return new_integer_value(0)
	}) or { return '${sqlstate_from_int(err.code())} ${err.msg()}' }

	return ''
}

// A prototype that can't be parsed, or has a type that doesn't exist, is an
// error.
fn test_custom_function_bad_prototype() ! {
	mut db := open(':memory:')!
	assert register_function_error(mut db, 'foo(nosuchtype) integer') == '42601 syntax error: unknown type: NOSUCHTYPE'
	assert register_function_error(mut db, 'foo(integer) nosuchtype') == '42601 syntax error: unknown type: NOSUCHTYPE'
	assert register_function_error(mut db, 'foo') == '42601 syntax error: invalid function prototype: foo'
	assert register_function_error(mut db, 'foo(integer)') == '42601 syntax error: invalid function prototype: foo(integer)'
	assert register_function_error(mut db, 'foo integer) integer') == '42601 syntax error: invalid function prototype: foo integer) integer'
	assert register_function_error(mut db, '(integer) integer') == '42601 syntax error: invalid function prototype: (integer) integer'
	assert register_function_error(mut db, 'a.b.c.d(integer) integer') == '42602 invalid identifier: a.b.c.d'
	assert register_function_error(mut db, '"foo(integer) integer') == '42602 invalid identifier chain: "foo'
}

// A CHARACTER or BINARY parameter is the same as a CHARACTER VARYING or BINARY
// VARYING parameter when choosing the function, so it can be called.
fn test_custom_function_character_parameter() ! {
	mut db := open(':memory:')!
	db.register_function('fixed(s character(5), b binary(2)) integer', fn (_ FunctionContext, a []Value) !Value {
		return new_integer_value(a[0].string_value().len + a[1].string_value().len)
	})!
	result := db.query("VALUES fixed('ab', X'0102'), fixed(CAST('ab' AS CHARACTER(5)), CAST(X'01' AS BINARY(2)))")!
	assert result.rows.map(it.get_int('COL1')!) == [i64(4), 7]
}

// A type in a prototype can have a size, such as NUMERIC(5,2), including the
// return type.
fn test_custom_function_sized_types() ! {
	mut db := open(':memory:')!
	db.register_function('pad(s varchar(10), n numeric(5,2)) varchar(20)', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value(a[0].string_value() + '!')
	})!
	param_types, return_type := prototype_types('pad(s varchar(10), n numeric(5,2)) varchar(20)')!
	assert param_types.map(it.str()) == ['CHARACTER VARYING(10)', 'NUMERIC(5, 2)']
	assert return_type.str() == 'CHARACTER VARYING(20)'
	result := db.query("VALUES pad('a', 1.5)")!
	assert result.rows[0].get_string('COL1')! == 'a!'
	assert register_function_error(mut db, 'foo(numeric(5,2) integer') == '42601 syntax error: invalid function prototype: foo(numeric(5,2) integer'
}

// An SQL argument of a routine invocation that's a dynamic parameter needs
// B033, as well as B031 for the dynamic parameter itself (see
// tests/std_1_9_6_flagging.sql).
// NOW() is always CURRENT_TIMESTAMP. A function with that name is called by
// quoting it.
// NOW() is a builtin function, so another one with the same arguments is a
// duplicate.
fn test_registered_now_function() ! {
	mut db := open(':memory:')!
	assert register_function_error(mut db, 'now() float') == '42723 duplicate function: NOW()'
	assert db.query('VALUES NOW()')!.columns[0].typ.str() == 'TIMESTAMP(6) WITH TIME ZONE'
}

// NOW() reads the wall clock each time it's called, while CURRENT_TIMESTAMP is
// the time that the statement started.
fn test_now_reads_the_clock() ! {
	mut db := open(':memory:')!
	mut counter := &SQLTestCallCounter{}
	db.now = fn [mut counter] () (time.Time, i16) {
		counter.calls++
		now, offset := sql_test_now()
		return now.add_seconds(counter.calls), offset
	}

	row := db.query('VALUES (NOW(), NOW(), CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)')!.rows[0]
	assert row.get_string('COL1')! != row.get_string('COL2')!
	assert row.get_string('COL1')! > row.get_string('COL3')!
	assert row.get_string('COL2')! > row.get_string('COL3')!
	assert row.get_string('COL3')! == row.get_string('COL4')!
}

// A function gets the statement, session and database values from its
// FunctionContext.
fn test_function_context() ! {
	mut db := open(':memory:')!
	db.now = sql_test_now
	db.register_function('context_values() varchar', fn (ctx FunctionContext, _ []Value) !Value {
		now, offset := ctx.statement_timestamp()
		return new_varchar_value('${ctx.current_timestamp()!.str()} ${now.unix()} ${offset} ${ctx.current_catalog()} ${ctx.current_schema()} ${ctx.in_transaction()} ${ctx.version() == build_version()}')
	})!

	now, offset := sql_test_now()
	expected := '${db.query('VALUES CURRENT_TIMESTAMP')!.rows[0].get_string('COL1')!} ${now.unix()} ${offset} :memory: PUBLIC'
	assert db.query('VALUES context_values()')!.rows[0].get_string('COL1')! == '${expected} false true'
	db.query('START TRANSACTION')!
	assert db.query('VALUES context_values()')!.rows[0].get_string('COL1')! == '${expected} true true'
}

// TIMESTAMP is in the type precedence list of DATE (F054), so a DATE argument
// can be passed to a TIMESTAMP parameter, and is cast to a TIMESTAMP. A
// function with a DATE parameter is still preferred, and a TIMESTAMP is never
// passed to a DATE parameter.
fn test_custom_function_date_to_timestamp() ! {
	mut db := open(':memory:')!
	db.register_function('describe_ts(timestamp) varchar', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('${a[0].typ} ${a[0].str()}')
	})!
	db.register_function('describe_tstz(timestamp with time zone) varchar', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('${a[0].typ} ${a[0].str()}')
	})!
	db.register_function('pick(date) varchar', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('date')
	})!
	db.register_function('pick(timestamp) varchar', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('timestamp')
	})!
	db.register_function('only_date(date) varchar', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('date')
	})!

	assert db.query("VALUES describe_ts(DATE '2024-03-15')")!.rows[0].get_string('COL1')! == 'TIMESTAMP(0) WITHOUT TIME ZONE 2024-03-15T00:00:00'
	assert db.query("SET TIME ZONE INTERVAL '+05:00' HOUR TO MINUTE")!.rows.len == 0
	assert db.query("VALUES describe_tstz(DATE '2024-03-15')")!.rows[0].get_string('COL1')! == 'TIMESTAMP(0) WITH TIME ZONE 2024-03-15T00:00:00+0500'
	assert db.prepare("VALUES describe_ts(DATE '2024-03-15')")!.features() == ['F054', 'F641',
		'F661']
	assert db.prepare("VALUES pick(DATE '2024-03-15')")!.features() == ['F641', 'F661']
	assert db.query("VALUES pick(DATE '2024-03-15')")!.rows[0].get_string('COL1')! == 'date'
	assert db.query("VALUES pick(TIMESTAMP '2024-03-15 10:00:00')")!.rows[0].get_string('COL1')! == 'timestamp'
	db.query("VALUES only_date(TIMESTAMP '2024-03-15 10:00:00')") or {
		assert err.msg() == 'function does not exist: ONLY_DATE(TIMESTAMP(0) WITHOUT TIME ZONE)'
		return
	}
	assert false
}
