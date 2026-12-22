module libvsql

// ISO/IEC 9075-3:2003, 6.57, SetDescRec
//
// This file contains SetDescRec, which sets the data type, size and pointer
// fields of an item descriptor area in one call.

@[export: 'SQLSetDescRec']
fn sql_set_desc_rec(descriptor_handle SQLInteger, record_number i16, type_ i16, sub_type i16, length SQLInteger, precision i16, scale i16, data voidptr, string_length &SQLInteger, indicator &SQLInteger) i16 {
	entry := enter(sql_handle_desc, i64(descriptor_handle))
	defer {
		entry.leave()
	}
	mut desc := cli_descs[i64(descriptor_handle)] or { return sql_invalid_handle }
	desc.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.ii
	desc.invoke() or { return desc.diag.error(err) }

	// ISO/IEC 9075-3:2003, 6.57, SetDescRec, General Rules, 1 and 2 (ISO/IEC
	// 9075-3:2003, 5.11, Deferred parameter check)
	check_desc_deferred(i64(descriptor_handle)) or { return desc.diag.error(err) }

	return set_desc_rec(mut desc, record_number, type_, sub_type, i64(length), precision,
		scale, data, string_length, indicator) or { desc.diag.error(err) }
}

fn set_desc_rec(mut desc Desc, rn int, type_ i16, sub_type i16, length i64, precision i16, scale i16, data voidptr, string_length &SQLInteger, indicator &SQLInteger) !i16 {
	// ISO/IEC 9075-3:2003, 6.57, SetDescRec, General Rules, 3: it cannot
	// be an implementation row descriptor.
	if desc.typ == .ird {
		// The standard does not give this condition an SQLSTATE (it is not in
		// Table 4, "SQLSTATE class and subclass values for SQL/CLI-specific
		// conditions"). Thus, it is HY016, the same as ODBC.
		return cli_error('HY016', 'cannot modify an implementation row descriptor')
	}

	// ISO/IEC 9075-3:2003, 6.57, SetDescRec, General Rules, 4 and 5: the
	// record number must be at least 1 (07009, dynamic SQL error — invalid
	// descriptor index).
	if rn < 1 {
		return cli_error('07009', 'invalid descriptor index')
	}

	// ISO/IEC 9075-3:2003, 6.57, SetDescRec, General Rules, 7 and 8: the
	// data type, precision, scale and datetime data type are set. The length
	// is in characters (or positions) for an IPD. If not, it is in octets.
	mut record := if rn <= desc.count() {
		desc.records[rn - 1].clone()
	} else {
		desc.default_record()
	}
	record[sql_desc_type] = i64(type_)
	record[sql_desc_datetime_interval_code] = i64(sub_type)
	record[sql_desc_precision] = i64(precision)
	record[sql_desc_scale] = i64(scale)
	record[if desc.typ == .ipd { int(sql_desc_length) } else { sql_desc_octet_length }] = length
	if string_length != unsafe { nil } {
		record[sql_desc_octet_length_pointer] = i64(voidptr(string_length))
	}
	record[sql_desc_data_pointer] = i64(data)
	if indicator != unsafe { nil } {
		record[sql_desc_indicator_pointer] = i64(voidptr(indicator))
	}

	// ISO/IEC 9075-3:2003, 6.57, SetDescRec, General Rules, 9 and 10: with
	// Data, the record must be consistent (ISO/IEC 9075-3:2003, 5.13,
	// Description of CLI item descriptor areas) (HY021, CLI-specific
	// condition — inconsistent descriptor information). When it is not
	// consistent, the descriptor (also its COUNT) does not change.
	if data != unsafe { nil } && !desc.is_consistent(record) {
		return cli_error('HY021', 'inconsistent descriptor information')
	}

	// ISO/IEC 9075-3:2003, 6.57, SetDescRec, General Rules, 6.b
	if rn > desc.count() {
		desc.set_count(rn)
	}
	desc.records[rn - 1] = record

	return sql_success
}
