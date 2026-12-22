module libvsql

import vsql

// ISO/IEC 9075-3:2003, 6.49, ParamData
//
// This file contains ParamData, which returns the DATA_POINTER of the next
// deferred parameter of a statement. After the last deferred parameter, it
// executes the statement.
//
// After Execute (or ExecDirect) returns SQL_NEED_DATA, ParamData returns the
// DATA_POINTER of the deferred parameter in Value. Then, PutData gives the
// value of that parameter. The next ParamData moves to the next deferred
// parameter (and returns SQL_NEED_DATA). After the last deferred parameter,
// ParamData executes the statement.
//
// Execute (or ExecDirect) finds the deferred parameters (General Rules 3 to 5,
// see 5.6, "Implicit EXECUTE USING and OPEN USING clauses", General Rules 4.j).
// There is no maximum length for a character string or a large object, and
// there are no locators (General Rules 11.a.i.1.B, 11.a.i.2.B, 11.a.i.3.B and
// 14.a). The second cast, to the type of the dynamic parameter (General Rules
// 14.b.ii and 14.b.iii), occurs when the statement executes. This is the same
// as for all other dynamic parameters (5.6, General Rules 4.p.ii).
//
// An exception condition before the last deferred parameter is complete (such
// as a cast that fails) keeps the deferred parameter number. Thus, the
// statement still waits for its deferred parameters, and only Cancel,
// ParamData or PutData can operate on it (5.2, "<CLI routine> invocation",
// General Rules 3.b.i.6). ParamData removes the deferred parameter number only
// after the last deferred parameter (General Rules 17.a). Thus, an exception
// condition from the execution of the statement does not keep it.

@[export: 'SQLParamData']
fn sql_param_data(statement_handle SQLInteger, value &voidptr) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.i
	stmt.invoke(true) or { return stmt.diag.error(err) }

	return param_data(mut stmt, value) or { stmt.diag.error(err) }
}

fn param_data(mut stmt Stmt, value &voidptr) !i16 {
	// - 2. S must have a deferred parameter number (HY010, CLI-specific
	// condition — function sequence error).
	dpn := stmt.deferred()
	if dpn == 0 {
		return cli_error('HY010', 'function sequence error')
	}
	apd := cli_descs[stmt.apd] or { return cli_error('HY010', 'function sequence error') }
	ipd := cli_descs[stmt.ipd] or { return cli_error('HY010', 'function sequence error') }

	// - 7. If the parameter has no value yet, set Value to its DATA_POINTER,
	// and wait for PutData to give the value. ParamData returns the
	// DATA_POINTER only one time. The second time is an error (HY010,
	// CLI-specific condition — function sequence error).
	sv := stmt.deferred_value or {
		if stmt.deferred_data_pointer {
			return cli_error('HY010', 'function sequence error')
		}
		set_data_pointer(value, apd, dpn)
		stmt.deferred_data_pointer = true
		return sql_need_data
	}

	// - 11.a.i.1.A, 11.a.i.2.A. A character string (or CLOB) has only the
	// full characters in its octets. Thus, it does not end with a part of a
	// character. PutData checked that the other octets are valid UTF-8. A
	// binary string has all of its octets (11.a.i.3.A).
	v := if sv.typ.typ == .is_varchar && !sv.is_null {
		vsql.new_varchar_value(whole_characters(sv.string_value()))
	} else {
		sv
	}

	// - 11 to 14. The value is CAST ( V AS TDT ).
	deferred := stmt.deferred_stmt or { return cli_error('HY010', 'function sequence error') }
	stmt.deferred_params['?${dpn}'] = parameter_value(stmt, deferred, dpn, v, ipd_type(ipd,
		dpn))!

	// - 16. If there is one more deferred parameter, it becomes the deferred
	// parameter number, and ParamData returns its DATA_POINTER in Value.
	stmt.deferred_parameters.delete(0)
	stmt.deferred_value = none
	if stmt.deferred_parameters.len > 0 {
		set_data_pointer(value, apd, stmt.deferred())
		return sql_need_data
	}

	// - 17. If not, execute the statement, as ExecDirect does (see
	// run_statement).
	mut prepared := stmt.deferred_stmt or { return cli_error('HY010', 'function sequence error') }
	params := stmt.deferred_params.clone()
	stmt.cancel_deferred()

	return run_statement(mut stmt, mut prepared, params)
}

fn set_data_pointer(value &voidptr, apd &Desc, pn int) {
	if value != unsafe { nil } {
		unsafe {
			*value = voidptr(apd.record_int(pn, sql_desc_data_pointer))
		}
	}
}
