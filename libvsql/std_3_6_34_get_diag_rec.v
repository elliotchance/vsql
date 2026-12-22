module main

import vsql

// ISO/IEC 9075-3:2003, 6.34, GetDiagRec
//
// This file contains GetDiagRec, which reads the fields of a status record that
// programs use most (the SQLSTATE, native error and message) from a CLI
// diagnostics area.
//
// GetDiagRec does not make diagnostic information, so its own exception
// conditions only return SQL_ERROR. The NativeError is always 0.

@[export: 'SQLGetDiagRec']
fn sql_get_diag_rec(handle_type i16, handle SQLInteger, record_number i16, sqlstate &char, native_error &SQLInteger, message_text &char, buffer_length i16, text_length &i16) i16 {
	entry := enter(handle_type, i64(handle))
	defer {
		entry.leave()
	}
	// - 2, 3. The handle must be an allocated resource of type HT.
	diag := handle_diagnostics(handle_type, i64(handle)) or { return sql_invalid_handle }

	// - 6. RN must be 1 or more. GetDiagRec does not make diagnostics, so it
	//   returns SQL_ERROR without a status record.
	if record_number < 1 {
		return sql_error
	}

	// - 7. If RN is more than the number of status records, GetDiagRec returns
	//   no data.
	if record_number > diag.records.len {
		return sql_no_data
	}

	record := diag.records[record_number - 1]

	nts := null_termination(handle_env(handle_type, i64(handle)))

	// - 9.a. Sqlstate is a CHARACTER(5), and the null terminator when null
	// termination is True.
	if sqlstate != unsafe { nil } {
		vsql.c_copy_string(sqlstate, record.sqlstate, 6, nts)
	}

	if native_error != unsafe { nil } {
		unsafe {
			*native_error = 0
		}
	}

	// - 9.c.i. If null termination is False and BL is zero, GetDiagRec does not
	//   copy the message.
	//
	// - 9.c.ii. Otherwise, BL must be greater than zero (SQL_ERROR, because
	//   GetDiagRec does not make diagnostics). GetDiagRec truncates the message
	//   without a warning.
	if message_text != unsafe { nil } && (nts || buffer_length != 0) {
		if buffer_length <= 0 {
			return sql_error
		}
		vsql.c_set_length(text_length, 2, record.msg.len)
		vsql.c_copy_string(message_text, record.msg, buffer_length, nts)
	}

	return sql_success
}
