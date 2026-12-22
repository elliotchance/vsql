module vsql

// c_routines_test.v tests the C side of custom functions and virtual tables
// (c_values.v and c_routines.v). The tests of
// libvsql (libvsql/*_test.c) also use this code, from C.

import math

// c_test_state is the SQLSTATE of an error from c_error.
fn c_test_state(err IError) string {
	return sqlstate_from_int(err.code())
}

// c_test_connection is a connection with a handle.
fn c_test_connection(handle i64) !&Connection {
	mut conn := open(':memory:')!
	conn.c_attach(handle, true)

	return conn
}

// c_test_value is the value of the first column of the first row, as a
// string, or the SQLSTATE of the error.
fn c_test_value(mut conn Connection, statement string) string {
	result := conn.query(statement) or { return c_test_state(err) }
	if result.rows[0].get_null('COL1') or { false } {
		return 'NULL'
	}

	return result.rows[0].get_string('COL1') or { 'no COL1' }
}

struct CTestType {
	typ         Type
	code        i16
	sql_type    i64
	concise     i64
	length      i64
	octets      i64
	precision   i64
	scale       i64
	column_size i64
	digits      i64
}

fn test_c_describe_type() {
	types := [
		CTestType{Type{ typ: .is_varchar, size: 10 }, 12, 12, 12, 10, 40, 0, 0, 40, 0},
		CTestType{Type{ typ: .is_character, size: 3 }, 1, 1, 1, 3, 12, 0, 0, 12, 0},
		CTestType{Type{ typ: .is_clob }, 40, 40, 40, max_i32, max_i32, 0, 0, max_i32, 0},
		CTestType{Type{ typ: .is_clob, size: 100 }, 40, 40, 40, 100, 400, 0, 0, 400, 0},
		CTestType{Type{ typ: .is_binary, size: 4 }, 60, 60, 60, 4, 4, 0, 0, 4, 0},
		CTestType{Type{ typ: .is_varbinary, size: 8 }, 61, 61, 61, 8, 8, 0, 0, 8, 0},
		CTestType{Type{ typ: .is_blob }, 30, 30, 30, max_i32, max_i32, 0, 0, max_i32, 0},
		CTestType{Type{ typ: .is_blob, size: 5 }, 30, 30, 30, 5, 5, 0, 0, 5, 0},
		// INTERVAL DAY(2) TO SECOND(3) and INTERVAL YEAR(2).
		CTestType{Type{ typ: .is_interval_day_time, size: 3602, scale: 3 }, 110, 10, 110, 16, 0, 3, 0, 16, 3},
		CTestType{Type{ typ: .is_interval_year_month, size: 1102 }, 101, 10, 101, 3, 0, 0, 0, 3, 0},
		CTestType{Type{ typ: .is_smallint }, 5, 5, 5, 0, 0, 16, 0, 5, 0},
		CTestType{Type{ typ: .is_integer }, 4, 4, 4, 0, 0, 32, 0, 10, 0},
		CTestType{Type{ typ: .is_bigint }, 25, 25, 25, 0, 0, 64, 0, 19, 0},
		CTestType{Type{ typ: .is_real }, 7, 7, 7, 0, 0, 24, 0, 7, 0},
		CTestType{Type{ typ: .is_double_precision }, 8, 8, 8, 0, 0, 53, 0, 15, 0},
		CTestType{Type{ typ: .is_numeric, size: 10, scale: 2 }, 2, 2, 2, 0, 0, 10, 2, 10, 2},
		CTestType{Type{ typ: .is_decimal }, 3, 3, 3, 0, 0, 1000, 0, 1000, 0},
		CTestType{Type{ typ: .is_decfloat, size: 16 }, 26, 26, 26, 0, 0, 16, 0, 16, 0},
		CTestType{Type{ typ: .is_date }, 91, 9, 91, 10, 0, 0, 0, 10, 0},
		CTestType{Type{ typ: .is_time_without_time_zone, size: 3 }, 92, 9, 92, 12, 0, 3, 0, 12, 3},
		CTestType{Type{ typ: .is_time_with_time_zone }, 94, 9, 94, 14, 0, 0, 0, 14, 0},
		CTestType{Type{ typ: .is_timestamp_without_time_zone }, 93, 9, 93, 19, 0, 0, 0, 19, 0},
		CTestType{Type{ typ: .is_timestamp_with_time_zone, size: 6 }, 95, 9, 95, 32, 0, 6, 0, 32, 6},
		CTestType{Type{ typ: .is_boolean }, 16, 16, 16, 0, 0, 0, 0, 5, 0},
		CTestType{Type{ typ: .is_json }, 65, 65, 65, 0, 0, 0, 0, 5, 0},
	]
	for t in types {
		d := c_describe_type(t.typ)
		assert c_data_type_code(t.typ) == t.code, t.typ.str()
		assert d.typ == t.sql_type, t.typ.str()
		assert c_concise_type_code(d.typ, d.datetime_interval_code) == t.concise, t.typ.str()
		assert d.length == t.length, t.typ.str()
		assert d.octet_length == t.octets, t.typ.str()
		assert d.precision == t.precision, t.typ.str()
		assert d.scale == t.scale, t.typ.str()
		assert d.column_size() == t.column_size, t.typ.str()
		assert d.decimal_digits() == t.digits, t.typ.str()
	}

	// The leading field precision of an interval, and an interval that has no
	// code in Table 9.
	assert c_describe_type(Type{ typ: .is_interval_day_time, size: 3602 }).datetime_interval_precision == 2
	assert c_interval_code(Type{ typ: .is_interval_day_time }) == 0
	assert c_datetime_length(Type{ typ: .is_integer }) == 0
}

fn test_c_type() {
	assert c_type(1)? == .is_varchar
	assert c_type(40)? == .is_varchar
	assert c_type(30)? == .is_varbinary
	assert c_type(5)? == .is_smallint
	assert c_type(4)? == .is_integer
	assert c_type(25)? == .is_bigint
	assert c_type(7)? == .is_real
	assert c_type(8)? == .is_double_precision
	assert c_type(91) == none
	assert c_is_binary_string(.is_blob)
	assert !c_is_binary_string(.is_varchar)
}

fn test_c_strings() ! {
	assert c_input_string(unsafe { nil }, 5)! == ''
	assert c_input_string(&char(c'hello'), 2)! == 'he'
	assert c_input_string(&char(c'hello'), cli_nts)! == 'hello'
	if _ := c_input_string(&char(c'hello'), -7) {
		assert false
	} else {
		assert c_test_state(err) == 'HY090'
	}

	// A string that fits, with and without the null character. A string that
	// does not fit is truncated.
	mut buf := [8]u8{init: `x`}
	target := unsafe { &char(&buf[0]) }
	mut len := i32(0)
	mut short := i16(0)
	assert c_retrieve_string(true, target, 'abc', 8, &len, 4)!
	assert unsafe { cstring_to_vstring(target) } == 'abc'
	assert len == 3
	assert !c_retrieve_string(true, target, 'abcdef', 4, &short, 2)!
	assert unsafe { cstring_to_vstring(target) } == 'abc'
	assert short == 6
	assert c_retrieve_string(false, target, 'zz', 2, unsafe { nil }, 4)!
	assert unsafe { cstring_to_vstring(target) } == 'zzc'
	if _ := c_retrieve_string(true, target, 'abc', 0, &len, 4) {
		assert false
	} else {
		assert c_test_state(err) == 'HY090'
	}

	assert c_retrieve_octets(target, 'ab', 2, &len)!
	assert len == 2
	assert !c_retrieve_octets(target, 'abcd', 2, &len)!
	assert len == 4
	if _ := c_retrieve_octets(target, 'ab', 0, &len) {
		assert false
	} else {
		assert c_test_state(err) == 'HY090'
	}
}

fn test_c_host_values() ! {
	mut conn := open(':memory:')!
	defer {
		conn.close()
	}
	small := i16(7)
	integer := i32(-8)
	big := i64(9000000000)
	real := f32(1.5)
	double := f64(2.25)
	text := c'12'
	octets := [u8(1), 2, 0, 4]

	assert c_read_value(.is_smallint, &small, 0)!.int_value() == 7
	assert c_read_value(.is_integer, &integer, 0)!.int_value() == -8
	assert c_read_value(.is_bigint, &big, 0)!.int_value() == 9000000000
	assert c_read_value(.is_real, &real, 0)!.f64_value() == 1.5
	assert c_read_value(.is_double_precision, &double, 0)!.f64_value() == 2.25
	assert c_read_value(.is_varchar, text, cli_nts)!.string_value() == '12'
	assert c_read_value(.is_varbinary, octets.data, 4)!.string_value().len == 4
	assert c_read_value(.is_varbinary, octets.data, cli_nts)!.string_value().len == 2

	// SQL has no NaN or infinity.
	infinity := f32(math.inf(1))
	nan := math.nan()
	if _ := c_read_value(.is_real, &infinity, 0) {
		assert false
	} else {
		assert c_test_state(err) == '22003'
	}
	if _ := c_read_value(.is_double_precision, &nan, 0) {
		assert false
	} else {
		assert c_test_state(err) == '22003'
	}

	// A host variable becomes the type of its target.
	integer_type := Type{
		typ: .is_integer
	}
	assert c_host_value(mut conn, cli_char, text, cli_nts, integer_type)!.int_value() == 12
	assert c_host_value(mut conn, cli_smallint, &small, 0, integer_type)!.int_value() == 7
	errors := {
		'HY009': fn [mut conn, integer_type] () !Value {
			return c_host_value(mut conn, cli_char, unsafe { nil }, cli_nts, integer_type)
		}
		'HY003': fn [mut conn, integer_type, text] () !Value {
			return c_host_value(mut conn, cli_type_date, text, cli_nts, integer_type)
		}
		'HY090': fn [mut conn, integer_type, text] () !Value {
			return c_host_value(mut conn, cli_char, text, -7, integer_type)
		}
		'22021': fn [mut conn, integer_type] () !Value {
			return c_host_value(mut conn, cli_char, [u8(0xff), 0].data, cli_nts, integer_type)
		}
		// Only a character string can become a DATE, and only a binary string
		// can become a binary string.
		'07006': fn [mut conn, small] () !Value {
			return c_host_value(mut conn, cli_smallint, &small, 0, Type{ typ: .is_date })
		}
	}
	for state, f in errors {
		if _ := f() {
			assert false, state
		} else {
			assert c_test_state(err) == state
		}
	}

	// A value becomes the SQL type of the C data type of its target.
	assert c_cast_to_host_type(mut conn, new_integer_value(5), .is_integer, .is_varchar)!.string_value() == '5'
	if _ := c_cast_to_host_type(mut conn, new_boolean_value(true), .is_boolean, .is_integer) {
		assert false
	} else {
		assert c_test_state(err) == '07006'
	}

	mut out_small := i16(0)
	mut out_integer := i32(0)
	mut out_big := i64(0)
	mut out_real := f32(0)
	mut out_double := f64(0)
	c_assign_number(new_bigint_value(3), .is_smallint, &out_small)
	c_assign_number(new_bigint_value(4), .is_integer, &out_integer)
	c_assign_number(new_bigint_value(5), .is_bigint, &out_big)
	c_assign_number(new_double_precision_value(1.5), .is_real, &out_real)
	c_assign_number(new_double_precision_value(2.5), .is_double_precision, &out_double)
	assert out_small == 3 && out_integer == 4 && out_big == 5
	assert out_real == 1.5 && out_double == 2.5
}

// CTestCall has what the C function of a test did with its call.
@[heap]
struct CTestCall {
mut:
	codes  []i16
	text   string
	number i64
	null   bool
}

fn test_c_function() ! {
	mut conn := c_test_connection(7001)!
	mut state := c_routines()
	// The handle of a call starts from 1 again after the largest handle.
	state.last_routine = max_i32

	// The function gets its arguments in the C data types, and sets its result.
	mut seen := &CTestCall{}
	c_create_function(7001, c'CREATE FUNCTION c_test_add(a INTEGER, b VARCHAR(10), c DATE, d VARBINARY(4)) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL',
		cli_nts, fn [mut seen] (call i32, argument_count i16, user_data voidptr) i16 {
			mut a := i32(0)
			mut ind := i32(-5)
			mut text := [16]u8{}
			mut data_type := i16(0)
			mut size := i32(0)
			mut digits := i16(0)
			seen.codes = []
			seen.codes << c_get_argument(call, 1, cli_integer, &a, 0, &ind)
			seen.codes << c_get_argument(call, 1, cli_default, &a, 0, unsafe { nil })
			seen.codes << c_get_argument(call, 2, cli_char, &text[0], 16, &ind)
			seen.text = unsafe { cstring_to_vstring(&char(&text[0])) }
			// A string that does not fit is truncated with a warning.
			seen.codes << c_get_argument(call, 2, cli_char, &text[0], 2, &ind)
			seen.codes << c_get_argument(call, 4, cli_varbinary, &text[0], 16, &ind)
			seen.codes << c_get_argument(call, 4, cli_varbinary, &text[0], 1, &ind)
			seen.codes << c_describe_argument(call, 1, &data_type, &size, &digits)
			seen.number = i64(data_type) * 1000 + size
			// The errors do not stop the function.
			seen.codes << c_get_argument(call, 9, cli_integer, &a, 0, &ind)
			seen.codes << c_get_argument(call, 1, cli_integer, unsafe { nil }, 0, &ind)
			seen.codes << c_get_argument(call, 1, cli_type_date, &a, 0, &ind)
			seen.codes << c_get_argument(call, 3, cli_default, &a, 0, &ind)
			seen.codes << c_get_argument(call, 3, cli_integer, &a, 0, &ind)
			seen.codes << c_describe_argument(call, 9, &data_type, &size, &digits)
			seen.codes << c_describe_argument(call, 1, unsafe { nil }, &size, &digits)
			seen.null = user_data == unsafe { nil } && argument_count == 4
			result := i32(a + 1)

			return c_set_result(call, cli_integer, &result, 0)
		}, unsafe { nil })!
	assert c_test_value(mut conn, "VALUES c_test_add(41, 'hello', DATE '2026-01-02', X'0102')") == '42'
	assert seen.codes == [i16(0), 0, 0, 1, 0, 1, 0, -1, -1, -1, -1, -1, -1, -1]
	assert seen.text == 'hello'
	assert seen.number == 4010
	assert seen.null

	// A NULL argument needs an indicator. A function that does not set its
	// result returns NULL, and so does a result that is SQL_NULL_DATA.
	c_create_function(7001, c'CREATE FUNCTION c_test_null(a INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL',
		cli_nts, fn [mut seen] (call i32, argument_count i16, user_data voidptr) i16 {
			mut a := i32(0)
			mut ind := i32(0)
			seen.codes = [c_get_argument(call, 1, cli_integer, &a, 0, &ind)]
			seen.number = ind
			if ind == cli_null_data {
				return c_get_argument(call, 1, cli_integer, &a, 0, unsafe { nil })
			}
			if a == 1 {
				return c_set_result(call, cli_integer, unsafe { nil }, cli_null_data)
			}
			if a == 2 {
				return c_set_result(call, cli_integer, unsafe { nil }, 0)
			}
			if a == 3 {
				return cli_error
			}

			return cli_success_with_info
		}, unsafe { nil })!
	// 22002 is null value, no indicator parameter. HY009 is the null pointer of
	// the result. 38000 is the external routine exception of a function that
	// fails without an exception condition.
	assert c_test_value(mut conn, 'VALUES c_test_null(CAST(NULL AS INTEGER))') == '22002'
	assert seen.number == cli_null_data
	assert c_test_value(mut conn, 'VALUES c_test_null(1)') == 'NULL'
	assert c_test_value(mut conn, 'VALUES c_test_null(2)') == 'HY009'
	assert c_test_value(mut conn, 'VALUES c_test_null(3)') == '38000'
	assert c_test_value(mut conn, 'VALUES c_test_null(4)') == 'NULL'

	// The function raises an exception condition.
	c_create_function(7001, c'CREATE FUNCTION c_test_raise(a INTEGER) RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL',
		cli_nts, fn [mut seen] (call i32, argument_count i16, user_data voidptr) i16 {
			seen.codes = [
				c_set_error(call, unsafe { nil }, c'no', cli_nts),
				c_set_error(call, c'0100', c'no', cli_nts),
				c_set_error(call, c'01000', c'no', cli_nts),
				c_set_error(call, c'4500a', c'no', cli_nts),
				c_set_error(call, c'45000', c'no', -7),
				c_set_error(call, c'45001', c'stop', cli_nts),
			]

			return cli_error
		}, unsafe { nil })!
	assert c_test_value(mut conn, 'VALUES c_test_raise(1)') == '45001'
	assert seen.codes == [i16(-1), -1, -1, -1, -1, 0]

	// The errors of the registration.
	func := fn (call i32, argument_count i16, user_data voidptr) i16 {
		return cli_success
	}
	errors := {
		'08003': fn [func] () ! {
			c_create_function(7999, c'CREATE FUNCTION f() RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL',
				cli_nts, func, unsafe { nil })!
		}
		'HY009': fn [func] () ! {
			c_create_function(7001, unsafe { nil }, cli_nts, func, unsafe { nil })!
		}
		'HY090': fn [func] () ! {
			c_create_function(7001, c'CREATE', -7, func, unsafe { nil })!
		}
		'42601': fn [func] () ! {
			c_create_function(7001, c'CREATE FUNCTION', cli_nts, func, unsafe { nil })!
		}
	}
	for sqlstate, f in errors {
		f() or {
			assert c_test_state(err) == sqlstate
			continue
		}
		assert false, sqlstate
	}

	// A handle that is not the handle of a call that runs now.
	assert c_get_argument(0, 1, cli_integer, unsafe { nil }, 0, unsafe { nil }) == cli_invalid_handle
	assert c_describe_argument(0, 1, unsafe { nil }, unsafe { nil }, unsafe { nil }) == cli_invalid_handle
	assert c_set_result(0, cli_integer, unsafe { nil }, 0) == cli_invalid_handle
	assert c_set_error(0, c'45000', c'no', cli_nts) == cli_invalid_handle

	// The connection does not have its handle after it closes.
	conn.close()
	assert conn.c_handle == 0
	conn.c_detach()
	if _, _ := c_connection(7001) {
		assert false
	} else {
		assert c_test_state(err) == '08003'
	}
}

fn test_c_virtual_table() ! {
	mut conn := c_test_connection(7002)!
	defer {
		conn.close()
	}

	// The C function adds two rows in each of two batches, and then ends the
	// table. A column that it does not set is NULL.
	mut seen := &CTestCall{}
	c_create_virtual_table(7002, c'CREATE VIRTUAL TABLE c_test_rows (n INTEGER, s VARCHAR(10))',
		cli_nts, fn [mut seen] (table i32, batch i32, user_data voidptr) i16 {
			if batch == 2 {
				return c_end_table(table)
			}
			n := i32(batch * 10)
			seen.codes = [
				c_set_column(table, 1, cli_integer, &n, 0),
				c_set_column(table, 2, cli_char, c'x', cli_nts),
				c_add_row(table),
				c_set_column(table, 1, cli_integer, unsafe { nil }, cli_null_data),
				c_add_row(table),
				// The errors do not stop the read.
				c_set_column(table, 3, cli_integer, &n, 0),
				c_set_column(table, 1, cli_integer, unsafe { nil }, 0),
			]

			return cli_success
		}, unsafe { nil })!
	mut rows := []string{}
	for row in conn.query('SELECT * FROM c_test_rows')! {
		n := if row.get_null('N')! { 'NULL' } else { row.get_string('N')! }
		s := if row.get_null('S')! { 'NULL' } else { row.get_string('S')! }
		rows << '${n} ${s}'
	}
	assert rows == ['0 x', 'NULL NULL', '10 x', 'NULL NULL']
	assert seen.codes == [i16(0), 0, 0, 0, 0, -1, -1]
	// The next read starts from the first batch again.
	assert conn.query('SELECT * FROM c_test_rows')!.rows.len == 4

	// The C function raises an exception condition, or fails without one.
	c_create_virtual_table(7002, c'CREATE VIRTUAL TABLE c_test_fails (n INTEGER)', cli_nts,
		fn [mut seen] (table i32, batch i32, user_data voidptr) i16 {
			seen.number++
			if seen.number == 1 {
				seen.codes = [
					c_set_error(table, c'0100', c'no', cli_nts),
					c_set_error(table, c'45002', c'stop', cli_nts),
				]
			}

			return cli_error
		}, unsafe { nil })!
	assert c_test_value(mut conn, 'SELECT * FROM c_test_fails') == '45002'
	assert seen.codes == [i16(-1), 0]
	assert c_test_value(mut conn, 'SELECT * FROM c_test_fails') == '38000'

	// The errors of the registration.
	func := fn (table i32, batch i32, user_data voidptr) i16 {
		return cli_success
	}
	errors := {
		'08003': fn [func] () ! {
			c_create_virtual_table(7999, c'CREATE VIRTUAL TABLE t (n INTEGER)', cli_nts,
				func, unsafe { nil })!
		}
		'HY009': fn () ! {
			c_create_virtual_table(7002, c'CREATE VIRTUAL TABLE t (n INTEGER)', cli_nts,
				unsafe { nil }, unsafe { nil })!
		}
		'HY090': fn [func] () ! {
			c_create_virtual_table(7002, c'CREATE', -7, func, unsafe { nil })!
		}
		'42601': fn [func] () ! {
			c_create_virtual_table(7002, c'CREATE VIRTUAL TABLE', cli_nts, func, unsafe { nil })!
		}
	}
	for sqlstate, f in errors {
		f() or {
			assert c_test_state(err) == sqlstate
			continue
		}
		assert false, sqlstate
	}

	// A handle that is not the handle of a read that runs now.
	assert c_set_column(0, 1, cli_integer, unsafe { nil }, 0) == cli_invalid_handle
	assert c_add_row(0) == cli_invalid_handle
	assert c_end_table(0) == cli_invalid_handle
}

fn test_c_attach() ! {
	mut conn := open(':memory:')!
	assert conn.c_handle == 0
	conn.c_attach(7003, false)
	assert conn.c_handle == 7003
	// A connection has one handle.
	conn.c_attach(7004, false)
	if _, _ := c_connection(7003) {
		assert false
	} else {
		assert c_test_state(err) == '08003'
	}
	_, nts := c_connection(7004)!
	assert !nts
	// close removes the handle.
	conn.close()
	if _, _ := c_connection(7004) {
		assert false
	} else {
		assert c_test_state(err) == '08003'
	}
}
