module vsql

// CURRVAL and LASTVAL (V413-01 and V413-02) return the value that NEXT VALUE
// FOR last returned in this session, like PostgreSQL. You use them usually to
// get a generated key after an INSERT. The connection keeps the values (see
// Connection.sequence_currvals). Thus, other sessions do not change them, and
// a rollback does not change them, the same as for the sequences.
//
// A value changes with the statements that the session ran, so they are
// NOT DETERMINISTIC.

fn register_currval_lastval_funcs(mut conn Connection) ! {
	bigint := Type{ typ: SQLType.is_bigint }
	varchar := Type{ typ: SQLType.is_varchar }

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
// The name of the sequence is a string, like PostgreSQL. vsql reads it as an
// identifier, so 'seq1' is SEQ1 and '"seq1"' is seq1. It can have a schema
// name before it. A name without a schema is in the current schema.
fn func_currval(ctx FunctionContext, args []Value) !Value {
	mut conn := unsafe { ctx.conn }
	name := conn.resolve_catalog_identifier(new_table_identifier(args[0].string_value())!)!
	mut catalog := conn.catalog_for(name)
	// A local, because -autofree does not free an unused call result.
	sequence := catalog.storage.sequence(name)!
	_ = sequence

	value := conn.sequence_currvals[name.id()] or {
		return sqlstate_55000('currval of sequence ${name} is not yet defined in this session')
	}

	return new_bigint_value(value)
}

// LASTVAL() BIGINT
//
// The value can be from each sequence, also the sequence of an identity
// column.
fn func_lastval(ctx FunctionContext, _ []Value) !Value {
	value := ctx.conn.lastval or {
		return sqlstate_55000('lastval is not yet defined in this session')
	}

	return new_bigint_value(value)
}
