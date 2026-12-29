module libvsql

// ISO/IEC 9075-3:2003, 4.2, Return codes
//
// Every CLI routine returns one of these codes. When more than one applies, the
// later one in this list is returned. An error is returned as soon as it
// happens, otherwise any warning makes it SQL_SUCCESS_WITH_INFO (see
// Diagnostics.result).

const sql_success = i16(0)
const sql_success_with_info = i16(1)
const sql_need_data = i16(99)
const sql_no_data = i16(100)
const sql_error = i16(-1)
const sql_invalid_handle = i16(-2)

// VSQLReturnName returns the name of the constant for a return code, so that a
// failed assertion can show it (see "Testing" in libvsql.h). The names are
// static, so it does not allocate, and it does not use V's runtime.
@[export: 'VSQLReturnName']
@[markused]
fn vsql_return_name(return_code i16) &char {
	return match return_code {
		sql_success { c'SQL_SUCCESS' }
		sql_success_with_info { c'SQL_SUCCESS_WITH_INFO' }
		sql_need_data { c'SQL_NEED_DATA' }
		sql_no_data { c'SQL_NO_DATA' }
		sql_error { c'SQL_ERROR' }
		sql_invalid_handle { c'SQL_INVALID_HANDLE' }
		else { c'(unknown)' }
	}
}
