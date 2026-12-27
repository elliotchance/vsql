module vsql

fn enable_nested_extension(mut conn Connection, name string) ! {
	conn.create_function('CREATE FUNCTION ${name}() RETURNS VARCHAR(20) LANGUAGE C NO SQL EXTERNAL',
		fn [name] (_ FunctionContext, _ []Value) !Value {
			return new_varchar_value(name)
		})!
}

// A function that runs SET EXTENSIONS is part of a different statement. The
// extension waits until that statement ends, and then its function stays.
fn test_set_extensions_in_a_function() ! {
	mut db := open(':memory:')!
	defer {
		db.close()
	}
	db.add_extension(ExtensionInfo{
		name:   'greeting'
		enable: enable_nested_extension
	})
	db.create_function('CREATE FUNCTION enable_it() RETURNS VARCHAR(5) LANGUAGE C NO SQL EXTERNAL',
		fn [mut db] (_ FunctionContext, _ []Value) !Value {
			db.query("SET EXTENSIONS ENABLE 'greeting'")!
			return new_varchar_value(db.extensions[0].is_enabled.str())
		})!

	assert db.query('VALUES enable_it()')!.rows[0].get_string('COL1')! == 'false'
	assert db.extensions[0].is_enabled
	for _ in 0 .. 100 {
		assert db.query('VALUES greeting()')!.rows[0].get_string('COL1')! == 'greeting'
	}
}
