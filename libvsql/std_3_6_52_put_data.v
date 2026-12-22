module libvsql

import vsql

// ISO/IEC 9075-3:2003, 6.52, PutData
//
// This file contains PutData, which gives the value (or a piece of the value)
// of a deferred parameter.
//
// To give a string in pieces, call PutData again for the same parameter. A
// CHARACTER LARGE OBJECT (SQL_CLOB) is the same as a CHARACTER (General Rules,
// 8.b). A binary string (SQL_BINARY or SQL_VARBINARY, which are not in SQL/CLI
// 2003) is the same as a BINARY LARGE OBJECT (General Rules 7, 8.c and
// 10.b).

@[export: 'SQLPutData']
fn sql_put_data(statement_handle SQLInteger, data voidptr, str_len_or_ind SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.i
	stmt.invoke(true) or { return stmt.diag.error(err) }

	return put_data(mut stmt, data, i64(str_len_or_ind)) or { stmt.diag.error(err) }
}

fn put_data(mut stmt Stmt, data voidptr, iv i64) !i16 {
	// - 2, 3. There must be a deferred parameter number, and ParamData must
	// already return its DATA_POINTER (HY010, CLI-specific condition —
	// function sequence error).
	dpn := stmt.deferred()
	if dpn == 0 || !stmt.deferred_data_pointer {
		return cli_error('HY010', 'function sequence error')
	}
	apd := cli_descs[stmt.apd] or { return cli_error('HY010', 'function sequence error') }
	ipd := cli_descs[stmt.ipd] or { return cli_error('HY010', 'function sequence error') }

	// - 5. PT is the type of the parameter in the APD. If it is DEFAULT, PT is
	// the type in the IPD.
	typ := application_type(apd, ipd, dpn) or { return using_clause_error() }

	// - 7. Only a string can have more than one piece (HY019, CLI-specific
	// condition — non-string data cannot be sent in pieces).
	if stmt.deferred_value != none && typ !in [.is_varchar, .is_varbinary] {
		return cli_error('HY019', 'non-string data cannot be sent in pieces')
	}

	// - 8. V is the null value, a string of IV octets (or SQL_NTS), or the
	// value of Data.
	v := if iv == sql_null_data {
		vsql.new_null_value(.is_varchar)
	} else {
		if data == unsafe { nil } {
			return cli_error('HY009', 'invalid use of null pointer')
		}

		// - 8.c.i.2. The length of a binary string cannot be negative (HY024,
		// CLI-specific condition — invalid attribute value).
		if typ == .is_varbinary && iv < 0 {
			return cli_error('HY024', 'invalid attribute value')
		}
		read_c_value(typ, data, iv)!
	}

	// - 10, 11. Concatenate the value to the previous pieces. A piece cannot
	// be a null value if there is more than one piece (HY020, CLI-specific
	// condition — attempt to concatenate a null value).
	pv := stmt.deferred_value or {
		check_piece(typ, v)!
		stmt.deferred_value = v
		return sql_success
	}
	if v.is_null || pv.is_null {
		stmt.cancel_deferred()
		return cli_error('HY020', 'attempt to concatenate a null value')
	}
	nv := if typ == .is_varbinary {
		vsql.new_binary_value((pv.string_value() + v.string_value()).bytes())
	} else {
		vsql.new_varchar_value(pv.str() + v.str())
	}
	check_piece(typ, nv)!
	stmt.deferred_value = nv

	return sql_success
}

// check_piece returns the error 07001 if a string is not valid UTF-8 (dynamic
// SQL error — using clause does not match dynamic parameter specifications)
// (General Rules, 9). PutData concatenates the octets of the pieces (General
// Rules, 11.b.ii.2). Thus, the previous pieces can end with a part of a
// character, and the next piece completes it. ParamData removes an incomplete
// character at the end (6.49, General Rules, 11.a.i.1.A).
fn check_piece(typ vsql.SQLType, v vsql.Value) ! {
	if typ == .is_varchar && !v.is_null {
		character_value(v, true) or { return using_clause_error() }
	}
}
