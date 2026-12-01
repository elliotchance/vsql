module vsql

// CURRVAL and LASTVAL (V413-01 and V413-02) return the value that NEXT VALUE
// FOR last returned in this session, like PostgreSQL. They're mostly used to
// get a generated key back after an INSERT. The values are kept by the
// connection (see Connection.sequence_currvals), so other sessions don't change
// them, and they aren't rolled back, the same as the sequences.
//
// A value depends on what the session has done, so they're NOT DETERMINISTIC.

fn register_currval_lastval_funcs(mut conn Connection) ! {
	bigint := Type{SQLType.is_bigint, 0, 0, false, false}
	varchar := Type{SQLType.is_varchar, 0, 0, false, false}

	conn.register_func(Func{'CURRVAL', [varchar], false, func_currval, bigint, false, false, [
		vsql_currval,
	], [], false})!
	conn.register_func(Func{'LASTVAL', [], false, func_lastval, bigint, false, false, [
		vsql_lastval,
	], [], false})!
}

// currval_lastval_arg_names are the names of the parameters of the functions in
// this file (see builtin_arg_names).
const currval_lastval_arg_names = {
	'CURRVAL': ['NAME']
}

// CURRVAL(CHARACTER VARYING) BIGINT
//
// The name of the sequence is a string, like PostgreSQL, which is read as an
// identifier: 'seq1' is SEQ1, '"seq1"' is seq1, and it can be qualified by a
// schema. A name without a schema is in the current schema.
fn func_currval(ctx FunctionContext, args []Value) !Value {
	mut conn := unsafe { ctx.conn }
	name := conn.resolve_catalog_identifier(new_table_identifier(args[0].string_value())!)!
	mut catalog := conn.catalog_for(name)
	catalog.storage.sequence(name)!

	value := conn.sequence_currvals[name.id()] or {
		return sqlstate_55000('currval of sequence ${name} is not yet defined in this session')
	}

	return new_bigint_value(value)
}

// LASTVAL() BIGINT
//
// The value can be from any sequence, including the sequence of an identity
// column.
fn func_lastval(ctx FunctionContext, _ []Value) !Value {
	value := ctx.conn.lastval or {
		return sqlstate_55000('lastval is not yet defined in this session')
	}

	return new_bigint_value(value)
}
