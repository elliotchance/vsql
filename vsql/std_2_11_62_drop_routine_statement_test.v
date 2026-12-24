module vsql

import os

// A table can call a function that create_function registers. A connection that
// did not register it cannot compile the CHECK constraint or the generated
// column, but it can still drop an SQL function.
fn test_drop_function_with_a_function_that_is_not_registered() ! {
	path := os.join_path(os.temp_dir(), 'vsql_drop_function_${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
	}

	mut db := open(path)!
	db.create_function('CREATE FUNCTION plus_one(x INTEGER) RETURNS INTEGER LANGUAGE C NO SQL DETERMINISTIC EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_integer_value(int(a[0].int_value()) + 1)
	})!
	db.query('CREATE FUNCTION f() RETURNS INTEGER CONTAINS SQL DETERMINISTIC RETURN 1')!
	db.query('CREATE TABLE t (x INTEGER CHECK (plus_one(x) < 5), y INTEGER GENERATED ALWAYS AS (plus_one(x)))')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	assert db.query('SELECT y FROM t')!.rows[0].get_int('Y')! == 2
	db.close()

	mut other := open(path)!
	other.query('DROP FUNCTION f RESTRICT')!
	other.query('INSERT INTO t (x) VALUES (1)') or {
		assert err.msg() == 'function does not exist: PLUS_ONE(INTEGER)'
		other.close()
		return
	}
	assert false
}
