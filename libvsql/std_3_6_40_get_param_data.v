module libvsql

// ISO/IEC 9075-3:2003, 6.40, GetParamData
//
// This file contains GetParamData, which gets the value of a dynamic output
// parameter.
//
// vsql has only procedures with IN parameters, so there are no dynamic output
// parameters. BindParameter accepts SQL_PARAM_MODE_OUT, but a statement with an
// output parameter does not execute (see parameter_values). Thus, the rules
// after General Rule 3 never apply. GetFunctions reports that vsql does not
// support this routine.

@[export: 'SQLGetParamData']
fn sql_get_param_data(statement_handle SQLInteger, parameter_number i16, target_type i16, target_value voidptr, buffer_length SQLInteger, str_len_or_ind &SQLInteger) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()
	stmt.invoke(false) or { return stmt.diag.error(err) }

	// - 2. S must have an executed statement (HY010, CLI-specific condition —
	// function sequence error).
	//
	// - 3. The executed statement must be a <call statement> (HY010).
	if stmt.executed && stmt.is_call {
		// - 7, 12. The parameter must exist, and it cannot be an IN parameter
		// (07009, dynamic SQL error — invalid descriptor index). vsql has only
		// IN parameters, so this is always an error.
		return stmt.diag.error(cli_error('07009', 'invalid descriptor index'))
	}

	return stmt.diag.error(cli_error('HY010', 'function sequence error'))
}
