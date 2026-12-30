module vsql

// function_test.v tests custom functions (create_function) and the clock.

import time

// A custom function that returns a NUMERIC has the type that you register it
// with. This is also true if it has the name of a builtin numeric function. It
// can return NULL.
fn test_custom_function_returns_numeric() ! {
	mut db := open(':memory:')!
	db.create_function('CREATE FUNCTION half(numeric) RETURNS numeric LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_numeric_value('${a[0].numeric_value().f64() / 2}')
	})!
	db.create_function('CREATE FUNCTION "ABS"(varchar) RETURNS numeric LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_null_value(.is_numeric)
	})!

	assert db.query('VALUES half(5)')!.rows[0].get_string('COL1')! == '2.5'
	assert db.query("VALUES abs('x')")!.rows[0].get_null('COL1')!
}

// A builtin function returns NULL when an argument is NULL. vsql calls a
// custom function also when an argument is NULL (CALLED ON NULL INPUT), so the
// function can do the applicable operation for NULL.
fn test_custom_function_receives_null() ! {
	mut db := open(':memory:')!
	db.create_function('CREATE FUNCTION is_missing(float) RETURNS float LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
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
	db.create_function('CREATE FUNCTION add_both(float, float) RETURNS float LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_double_precision_value(a[0].f64_value() + a[1].f64_value())
	})!

	mut results := []f64{}
	for row in db.query('VALUES add_both(1.5, 2)')! {
		results << row.get_f64('COL1')!
	}

	assert results == [3.5]
}

// A custom function is NOT DETERMINISTIC, so you cannot use it in a CHECK
// constraint.
fn test_custom_function_in_check_constraint() ! {
	mut db := open(':memory:')!
	db.create_function('CREATE FUNCTION double_it(integer) RETURNS integer LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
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

// A custom function is NOT DETERMINISTIC. Thus, vsql evaluates a subquery
// that uses it for each row, also when the subquery does not refer to the
// outer query. vsql evaluates a subquery without one only one time for the
// statement.
fn test_custom_function_in_subquery() ! {
	mut db := open(':memory:')!
	mut counter := &SQLTestCallCounter{}
	db.create_function('CREATE FUNCTION next_call(integer) RETURNS integer LANGUAGE C NO SQL EXTERNAL', fn [mut counter] (_ FunctionContext, a []Value) !Value {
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

// A parameter can have a name before its type, which the PARAMETERS view
// shows. The name is upper case if it is not a delimited identifier. The name
// of a parameter without a name is NULL.
//
// ISO/IEC 9075-11:2006, 6.31, PARAMETERS base table, Description, 7
fn test_custom_function_parameter_names() ! {
	mut db := open(':memory:')!
	db.create_function('CREATE FUNCTION named(amount double precision, "Places" integer, varchar) RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('')
	})!
	db.create_function('CREATE FUNCTION unnamed(integer) RETURNS integer LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_integer_value(0)
	})!

	mut names := []string{}
	for row in db.query("SELECT specific_name, parameter_name, data_type FROM information_schema.parameters WHERE specific_name IN ('NAMED_1', 'UNNAMED_1')")! {
		names << '${row.get_string('SPECIFIC_NAME')!} ${row.get_string('PARAMETER_NAME')!} ${row.get_string('DATA_TYPE')!}'
	}
	assert names == ['NAMED_1 AMOUNT DOUBLE PRECISION', 'NAMED_1 Places INTEGER',
		'NAMED_1 NULL CHARACTER VARYING', 'UNNAMED_1 NULL INTEGER']

	assert create_function_error(mut db, 'CREATE FUNCTION foo(n nosuchtype) RETURNS integer LANGUAGE C NO SQL EXTERNAL') == '42704 no such data type: NOSUCHTYPE'
}

// The name and the argument types identify a function. Thus, you cannot
// register another function with the same name and argument types, also if it
// returns a different type.
fn test_custom_function_already_exists() ! {
	mut db := open(':memory:')!
	db.create_function('CREATE FUNCTION foo(integer) RETURNS integer LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_integer_value(1)
	})!

	assert create_function_error(mut db, 'CREATE FUNCTION foo(integer) RETURNS varchar LANGUAGE C NO SQL EXTERNAL') == '42723 duplicate function: FOO(INTEGER)'

	// The function gets and returns values of predefined types.
	db.query('CREATE TYPE d AS INTEGER')!
	assert create_function_error(mut db, 'CREATE FUNCTION bar(d) RETURNS integer LANGUAGE C NO SQL EXTERNAL') == '0A000 a distinct type is only supported for a function with RETURN: D'
	assert create_function_error(mut db, 'CREATE FUNCTION bar(integer) RETURNS d LANGUAGE C NO SQL EXTERNAL') == '0A000 a distinct type is only supported for a function with RETURN: D'

	// The same for a builtin function, and for CHARACTER, which is the same as
	// CHARACTER VARYING.
	assert create_function_error(mut db, 'CREATE FUNCTION "ABS"(double precision) RETURNS double precision LANGUAGE C NO SQL EXTERNAL') == '42723 duplicate function: ABS(DOUBLE PRECISION)'
	assert create_function_error(mut db, 'CREATE FUNCTION "CHAR_LENGTH"(character) RETURNS integer LANGUAGE C NO SQL EXTERNAL') == '42723 duplicate function: CHAR_LENGTH(CHARACTER(1))'

	// A function with the same name and different argument types is fine.
	db.create_function('CREATE FUNCTION foo(varchar) RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('three')
	})!

	assert db.query('VALUES foo(5)')!.rows[0].get_string('COL1')! == '1'
	assert db.query("VALUES foo('x')")!.rows[0].get_string('COL1')! == 'three'
}

// create_function cannot replace a function, because OR REPLACE is only for a
// function with RETURN (see tests/v122_01_create_or_replace_function.sql).
fn test_custom_function_or_replace() ! {
	mut db := open(':memory:')!
	assert create_function_error(mut db, 'CREATE OR REPLACE FUNCTION foo(integer) RETURNS integer LANGUAGE C NO SQL EXTERNAL') == '0A000 CREATE OR REPLACE FUNCTION is only supported for a function with RETURN'
	assert create_function_error(mut db, 'CREATE TEMPORARY FUNCTION foo(integer) RETURNS integer LANGUAGE C NO SQL EXTERNAL') == '0A000 CREATE TEMPORARY FUNCTION is only supported for a function with RETURN'
}

// create_function_error is the error from create_function for the statement,
// or an empty string.
fn create_function_error(mut db Connection, statement string) string {
	db.create_function(statement, fn (_ FunctionContext, a []Value) !Value {
		return new_integer_value(0)
	}) or { return '${sqlstate_from_int(err.code())} ${err.msg()}' }

	return ''
}

// prototype_error is the error of the prototypes of the PostgreSQL functions
// (see register_flagged_function), or an empty string.
fn prototype_error(mut db Connection, prototype string) string {
	db.register_flagged_function(prototype, fn (_ FunctionContext, a []Value) !Value {
		return new_integer_value(0)
	}, []) or { return '${sqlstate_from_int(err.code())} ${err.msg()}' }

	return ''
}

// A prototype of a PostgreSQL function (see register_flagged_function) that
// vsql cannot parse, or that has a type that does not exist, is an error.
fn test_custom_function_bad_prototype() ! {
	mut db := open(':memory:')!
	assert prototype_error(mut db, 'foo(nosuchtype) integer') == '42601 syntax error: unknown type: NOSUCHTYPE'
	assert prototype_error(mut db, 'foo(integer) nosuchtype') == '42601 syntax error: unknown type: NOSUCHTYPE'
	assert prototype_error(mut db, 'foo') == '42601 syntax error: invalid function prototype: foo'
	assert prototype_error(mut db, 'foo(integer)') == '42601 syntax error: invalid function prototype: foo(integer)'
	assert prototype_error(mut db, 'foo integer) integer') == '42601 syntax error: invalid function prototype: foo integer) integer'
	assert prototype_error(mut db, '(integer) integer') == '42601 syntax error: invalid function prototype: (integer) integer'
	assert prototype_error(mut db, 'a.b.c.d(integer) integer') == '42602 invalid identifier: a.b.c.d'
	assert prototype_error(mut db, '"foo(integer) integer') == '42602 invalid identifier chain: "foo'
}

// When vsql finds the function to call, a CHARACTER or BINARY parameter is
// the same as a CHARACTER VARYING or BINARY VARYING parameter. Thus, vsql can
// call a function with a CHARACTER or BINARY parameter. The function gets each
// argument with the length of its parameter.
fn test_custom_function_character_parameter() ! {
	mut db := open(':memory:')!
	db.create_function('CREATE FUNCTION fixed(s character(5), b binary(2)) RETURNS integer LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_integer_value(a[0].string_value().len + a[1].string_value().len)
	})!
	result := db.query("VALUES fixed('ab', X'0102'), fixed(CAST('ab' AS CHARACTER(5)), CAST(X'01' AS BINARY(2)))")!
	assert result.rows.map(it.get_int('COL1')!) == [i64(7), 7]
}

// CHARACTER LARGE OBJECT is in the type precedence list of the other
// character strings. Thus, you can give a character string to a
// CHARACTER LARGE OBJECT parameter, and vsql assigns it to the large object. A
// string that is longer than the large object is an error. The same rule
// applies to binary strings. vsql selects a function with a CHARACTER VARYING
// or BINARY VARYING parameter before the large object.
fn test_custom_function_large_object_parameter() ! {
	mut db := open(':memory:')!
	db.create_function('CREATE FUNCTION describe_clob(clob(2)) RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('${a[0].typ} ${a[0].str()}')
	})!
	db.create_function('CREATE FUNCTION describe_blob(blob) RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('${a[0].typ} ${a[0].str()}')
	})!
	db.create_function('CREATE FUNCTION pick(clob) RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('clob')
	})!
	db.create_function('CREATE FUNCTION pick(varchar) RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('varchar')
	})!
	db.create_function('CREATE FUNCTION only_varchar(varchar) RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('varchar')
	})!

	assert db.query("VALUES describe_clob('xy')")!.rows[0].get_string('COL1')! == 'CHARACTER LARGE OBJECT(2) xy'
	assert db.query("VALUES describe_clob(CAST('xy' AS VARCHAR(10)))")!.rows[0].get_string('COL1')! == 'CHARACTER LARGE OBJECT(2) xy'
	if _ := db.query("VALUES describe_clob('xyz')") {
		assert false
	} else {
		assert err.msg() == 'string data right truncation for CHARACTER LARGE OBJECT(2)'
	}
	assert db.query("VALUES describe_blob(X'0304')")!.rows[0].get_string('COL1')! == 'BINARY LARGE OBJECT(2) 0304'
	assert db.query("VALUES describe_blob(CAST(X'0304' AS VARBINARY(5)))")!.rows[0].get_string('COL1')! == 'BINARY LARGE OBJECT(2) 0304'
	assert db.query("VALUES pick('xyz')")!.rows[0].get_string('COL1')! == 'varchar'
	assert db.query("VALUES pick(CAST('xyz' AS CLOB))")!.rows[0].get_string('COL1')! == 'clob'
	db.query("VALUES only_varchar(CAST('xyz' AS CLOB))") or {
		assert err.msg() == 'function does not exist: ONLY_VARCHAR(CHARACTER LARGE OBJECT)'
		return
	}
	assert false
}

// A type can have a size, such as NUMERIC(5,2). This is also true for the
// return type.
fn test_custom_function_sized_types() ! {
	mut db := open(':memory:')!
	f := db.create_function('CREATE FUNCTION pad(s varchar(10), n numeric(5,2)) RETURNS varchar(20) LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value(a[0].string_value() + '!')
	})!
	assert f.parameter_names == ['S', 'N']
	assert f.parameter_types.map(it.str()) == ['CHARACTER VARYING(10)', 'NUMERIC(5, 2)']
	assert f.return_type.str() == 'CHARACTER VARYING(20)'
	result := db.query("VALUES pad('a', 1.5)")!
	assert result.rows[0].get_string('COL1')! == 'a!'
}

// NOW() is a builtin function (V402-01), so another function with the same
// arguments is a duplicate. It returns a TIMESTAMP WITH TIME ZONE.
fn test_registered_now_function() ! {
	mut db := open(':memory:')!
	assert create_function_error(mut db, 'CREATE FUNCTION now() RETURNS float LANGUAGE C NO SQL EXTERNAL') == '42723 duplicate function: NOW()'
	assert db.query('VALUES NOW()')!.columns[0].typ.str() == 'TIMESTAMP(6) WITH TIME ZONE'
}

// NOW() reads the wall clock each time that vsql calls it. CURRENT_TIMESTAMP
// is the time that the statement started.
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
	db.create_function('CREATE FUNCTION context_values() RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (ctx FunctionContext, _ []Value) !Value {
		now, offset := ctx.statement_timestamp()
		return new_varchar_value('${ctx.current_timestamp()!.str()} ${now.unix()} ${offset} ${ctx.current_catalog()} ${ctx.current_schema()} ${ctx.in_transaction()} ${ctx.version() == build_version()}')
	})!

	now, offset := sql_test_now()
	expected := '${db.query('VALUES CURRENT_TIMESTAMP')!.rows[0].get_string('COL1')!} ${now.unix()} ${offset} :memory: PUBLIC'
	assert db.query('VALUES context_values()')!.rows[0].get_string('COL1')! == '${expected} false true'
	db.query('START TRANSACTION')!
	assert db.query('VALUES context_values()')!.rows[0].get_string('COL1')! == '${expected} true true'
}

// TIMESTAMP is in the type precedence list of DATE (F054). Thus, you can give
// a DATE argument to a TIMESTAMP parameter, and vsql casts it to a TIMESTAMP.
// vsql selects a function with a DATE parameter first, and never gives a
// TIMESTAMP to a DATE parameter.
fn test_custom_function_date_to_timestamp() ! {
	mut db := open(':memory:')!
	db.create_function('CREATE FUNCTION describe_ts(timestamp(0)) RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('${a[0].typ} ${a[0].str()}')
	})!
	db.create_function('CREATE FUNCTION describe_tstz(timestamp(0) with time zone) RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('${a[0].typ} ${a[0].str()}')
	})!
	db.create_function('CREATE FUNCTION pick(date) RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('date')
	})!
	db.create_function('CREATE FUNCTION pick(timestamp) RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_varchar_value('timestamp')
	})!
	db.create_function('CREATE FUNCTION only_date(date) RETURNS varchar LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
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

// vsql trusts the DETERMINISTIC of a custom function. Thus, it calculates a
// call with constant arguments when it compiles the statement (Q101), and not
// for each row. Thus, 6 rows do not need more calls than 3 rows.
fn test_deterministic_custom_function_with_constant_arguments() ! {
	mut db := open(':memory:')!
	mut counter := &SQLTestCallCounter{}
	db.create_function('CREATE FUNCTION ten(integer) RETURNS integer LANGUAGE C NO SQL DETERMINISTIC EXTERNAL', fn [mut counter] (_ FunctionContext, a []Value) !Value {
		counter.calls++
		return new_integer_value(10)
	})!

	db.query('CREATE TABLE t (x INTEGER)')!
	db.query('INSERT INTO t (x) VALUES (1), (2), (3)')!
	assert db.query('SELECT x + ten(1) AS y FROM t')!.rows.len == 3
	calls_for_3_rows := counter.calls

	db.query('INSERT INTO t (x) VALUES (4), (5), (6)')!
	counter.calls = 0
	assert db.query('SELECT x + ten(1) AS y FROM t')!.rows.len == 6
	assert counter.calls > 0
	assert counter.calls <= calls_for_3_rows

	// An argument that is not a constant needs a call for each row.
	counter.calls = 0
	assert db.query('SELECT ten(x) AS y FROM t')!.rows.len == 6
	assert counter.calls == 6
}

// Two calls of a DETERMINISTIC custom function with the same arguments are the
// same expression, also when the text is different. Thus, vsql calculates the
// two SUMs as one aggregate function, with one call for each row.
fn test_deterministic_custom_function_is_same_expression() ! {
	mut db := open(':memory:')!
	mut counter := &SQLTestCallCounter{}
	db.create_function('CREATE FUNCTION one_more(integer) RETURNS integer LANGUAGE C NO SQL DETERMINISTIC EXTERNAL', fn [mut counter] (_ FunctionContext, a []Value) !Value {
		counter.calls++
		return new_integer_value(int(a[0].int_value() + 1))
	})!
	db.create_function('CREATE FUNCTION two_more(integer) RETURNS integer LANGUAGE C NO SQL EXTERNAL', fn [mut counter] (_ FunctionContext, a []Value) !Value {
		counter.calls++
		return new_integer_value(int(a[0].int_value() + 2))
	})!

	db.query('CREATE TABLE t (x INTEGER)')!
	db.query('INSERT INTO t (x) VALUES (1), (2), (3)')!

	mut row := db.query('SELECT SUM(one_more(x)) AS a, SUM(one_more(t.x)) AS b FROM t')!.rows[0]
	assert row.get_int('A')! == 9
	assert row.get_int('B')! == 9
	assert counter.calls == 3

	// vsql does not know this for a function that is NOT DETERMINISTIC.
	counter.calls = 0
	row = db.query('SELECT SUM(two_more(x)) AS a, SUM(two_more(t.x)) AS b FROM t')!.rows[0]
	assert row.get_int('A')! == 12
	assert row.get_int('B')! == 12
	assert counter.calls == 6
}

// vsql keeps the results of a DETERMINISTIC custom function for the statement
// (Q104-01). Thus, it calls the function one time for each set of values of
// the arguments. All of the calls in the statement use the results. NULL is a
// value.
fn test_deterministic_custom_function_keeps_results() ! {
	mut db := open(':memory:')!
	mut counter := &SQLTestCallCounter{}
	db.create_function('CREATE FUNCTION one_more(integer) RETURNS integer LANGUAGE C NO SQL DETERMINISTIC EXTERNAL', fn [mut counter] (_ FunctionContext, a []Value) !Value {
		counter.calls++
		if a[0].is_null {
			return new_integer_value(0)
		}
		return new_integer_value(int(a[0].int_value() + 1))
	})!

	db.query('CREATE TABLE t (x INTEGER)')!
	db.query('INSERT INTO t (x) VALUES (1), (2), (1), (NULL), (2), (NULL)')!

	mut total := 0
	for row in db.query('SELECT one_more(x) AS a, one_more(x) + 10 AS b FROM t')! {
		total += row.get_int('A')! + row.get_int('B')!
	}
	assert total == 80
	assert counter.calls == 3

	// The next statement calculates the function again.
	counter.calls = 0
	assert db.query('SELECT one_more(x) AS a FROM t')!.rows.len == 6
	assert counter.calls == 3

	// Without the optimization, each row is a call.
	db.query("SET OPTIMIZATIONS DISABLE 'Q104-01'")!
	counter.calls = 0
	assert db.query('SELECT one_more(x) AS a FROM t')!.rows.len == 6
	assert counter.calls == 6
}

// A statement keeps at most max_function_results results of a function. T has
// 1,000 rows with the value 0, and then 11,000 rows with different values. The
// query reads T two times:
//
// - The first read calls the function for each of the 11,001 values, and vsql
//   keeps the first 10,000 results.
// - The second read calls the function only for the 1,001 values that have no
//   result.
fn test_deterministic_custom_function_results_limit() ! {
	mut db := open(':memory:')!
	mut counter := &SQLTestCallCounter{}
	db.create_function('CREATE FUNCTION same(integer) RETURNS integer LANGUAGE C NO SQL DETERMINISTIC EXTERNAL', fn [mut counter] (_ FunctionContext, a []Value) !Value {
		counter.calls++
		return a[0]
	})!

	db.query('CREATE TABLE t (id INTEGER PRIMARY KEY, x INTEGER)')!
	db.query('INSERT INTO t (id, x) SELECT n, CASE WHEN n <= 1000 THEN 0 ELSE n END FROM GENERATE_SERIES(1, 12000) AS g (n)')!

	rows := db.query('SELECT COUNT(same(x)) AS c FROM (SELECT x FROM t UNION ALL SELECT x FROM t) AS u')!.rows
	assert rows[0].get_int('C')! == 24000
	assert counter.calls == 11001 + 1001
}

// If almost every row has different values of the arguments, vsql stops
// keeping the results of the function after function_results_trial calls.
// Thus, the second read of T calls the function again for each row.
fn test_deterministic_custom_function_results_trial() ! {
	mut db := open(':memory:')!
	mut counter := &SQLTestCallCounter{}
	db.create_function('CREATE FUNCTION same(integer) RETURNS integer LANGUAGE C NO SQL DETERMINISTIC EXTERNAL', fn [mut counter] (_ FunctionContext, a []Value) !Value {
		counter.calls++
		return a[0]
	})!

	db.query('CREATE TABLE t (id INTEGER PRIMARY KEY, x INTEGER)')!
	db.query('INSERT INTO t (id, x) SELECT n, n FROM GENERATE_SERIES(1, 2000) AS g (n)')!

	rows := db.query('SELECT COUNT(same(x)) AS c FROM (SELECT x FROM t UNION ALL SELECT x FROM t) AS u')!.rows
	assert rows[0].get_int('C')! == 4000
	assert counter.calls == 4000
}
