module vsql

// HookCounts counts the calls of the hooks of test_connection_hooks.
@[heap]
struct HookCounts {
mut:
	opened int
	closed int
}

// test_connection_hooks checks these items:
// - open_database runs the open hook on the new connection.
// - close runs the close hook.
// - When the open hook of a connection fails, the connection is closed and is
//   not returned.
fn test_connection_hooks() {
	mut counts := &HookCounts{}
	defer {
		clear_connection_hooks()
	}

	set_connection_hooks(fn [mut counts] (mut conn Connection) ! {
		counts.opened++
		conn.create_function('CREATE FUNCTION hooked() RETURNS INTEGER LANGUAGE C NO SQL EXTERNAL',
			fn (_ FunctionContext, _ []Value) !Value {
				return new_integer_value(7)
			})!
	}, fn [mut counts] (mut conn Connection) ! {
		counts.closed++
	})
	mut conn := open(':memory:')!
	result := conn.query('VALUES hooked()')!
	assert result.rows[0].get_int('COL1')! == 7
	conn.close()
	assert counts.opened == 1
	assert counts.closed == 1

	set_connection_hooks(fn (mut conn Connection) ! {
		return error('no')
	}, fn [mut counts] (mut conn Connection) ! {
		counts.closed++
	})
	open(':memory:') or {
		assert err.msg() == 'no'
		assert counts.closed == 2
		return
	}
	assert false
}
