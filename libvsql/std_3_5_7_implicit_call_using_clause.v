module libvsql

import vsql

// ISO/IEC 9075-3:2003, 5.7, Implicit CALL USING clause
//
// This file contains call_using, which puts the values of the output parameters
// of a CALL into the bound targets of the APD.
//
// A bound target is an item descriptor area of the APD that has a DATA_POINTER.
// Its mode in the IPD is OUT or INOUT (see BindParameter). GetParamData gets the
// value of each other output parameter.
//
// COUNT cannot be negative (see SetDescField), so General Rules 3.a cannot
// occur. There are no locators or user-defined types (General Rules 3.i.i,
// 3.i.iii and 3.i.iv). A character string with a length of zero is not an
// exception condition, as in fetch_using.

// CallOutput has the result of a CALL. result has one row, with a column for
// each output parameter. parameters are the SQL parameters for the dynamic
// parameters (see vsql.PreparedStmt.call_parameters).
struct CallOutput {
	result     vsql.Result
	parameters []vsql.CallParameter
}

// column is the column of the result for a dynamic parameter (the first number
// is 1). It is none for an input parameter.
fn (output CallOutput) column(number int) ?vsql.Column {
	if number > output.parameters.len || output.parameters[number - 1].mode == .input {
		return none
	}

	mut index := 0
	for parameter in output.parameters[..number - 1] {
		if parameter.mode != .input {
			index++
		}
	}

	return output.result.columns[index]
}

// row is the only row of the result.
fn (output CallOutput) row() ?vsql.Row {
	mut result := output.result

	return result.next()
}

// parameter_mode_code is the code of a <parameter mode>.
//
// ISO/IEC 9075-3:2003, 5.15, SQL/CLI data type correspondences, Table 10, "Codes associated with <parameter mode> in SQL/CLI"
fn parameter_mode_code(mode vsql.ParameterMode) i16 {
	return match mode {
		.input { sql_param_mode_in }
		.output { sql_param_mode_out }
		.inout { sql_param_mode_inout }
	}
}

// call_using puts each output parameter of the CALL into its bound target. The
// rules for the value are the same as for a column of a row (see
// assign_target).
fn call_using(mut stmt Stmt) ! {
	output := stmt.output or { return }
	row := output.row() or { return }
	apd := cli_descs[stmt.apd] or { return cli_error('HY010', 'function sequence error') }
	ipd := cli_descs[stmt.ipd] or { return cli_error('HY010', 'function sequence error') }
	nts := stmt.null_termination()

	for i in 1 .. output.parameters.len + 1 {
		// - 3.b. Find the bound targets.
		column := output.column(i) or { continue }
		data_pointer := apd.record_int(i, sql_desc_data_pointer)
		if data_pointer == 0 || ipd.record_int(i, sql_desc_parameter_mode) == sql_param_mode_in {
			continue
		}

		// - 3.c. The bound target must have a C data type (07002, dynamic SQL
		// error — using clause does not match target specifications).
		typ := application_type(apd, ipd, i) or {
			return cli_error('07002', 'using clause does not match target specifications')
		}

		// - 3.d to 3.i.
		assign_target(mut stmt.diag, stmt, nts, BoundTarget{
			column_number:    i
			column:           column
			typ:              typ
			octet_length:     apd.record_int(i, sql_desc_octet_length)
			data_pointer:     voidptr(data_pointer)
			indicator:        voidptr(apd.record_int(i, sql_desc_indicator_pointer))
			length_indicator: voidptr(apd.record_int(i, sql_desc_octet_length_pointer))
		}, row, 0)!
	}
}
