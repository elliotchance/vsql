module libvsql

// ISO/IEC 9075-3:2003, 6.13, CopyDesc
//
// This file contains CopyDesc, which copies the fields of one CLI descriptor
// area to a different CLI descriptor area.

@[export: 'SQLCopyDesc']
fn sql_copy_desc(source_desc_handle SQLInteger, target_desc_handle SQLInteger) i16 {
	entry := enter(sql_handle_desc, i64(target_desc_handle))
	defer {
		entry.leave()
	}
	// ISO/IEC 9075-3:2003, 6.13, CopyDesc, General Rules, 1 and 2: the two
	// handles must identify allocated CLI descriptor areas. If not, CopyDesc
	// returns SQL_INVALID_HANDLE.
	source := cli_descs[i64(source_desc_handle)] or { return sql_invalid_handle }
	mut target := cli_descs[i64(target_desc_handle)] or { return sql_invalid_handle }
	target.diag.clear()

	// ISO/IEC 9075-3:2003, 6.13, CopyDesc, General Rules, 3 and 4 (ISO/IEC
	// 9075-3:2003, 5.11, Deferred parameter check)
	check_desc_deferred(i64(source_desc_handle)) or { return target.diag.error(err) }
	check_desc_deferred(i64(target_desc_handle)) or { return target.diag.error(err) }

	// ISO/IEC 9075-3:2003, 6.13, CopyDesc, General Rules, 5: the target
	// cannot be an implementation row descriptor.
	if target.typ == .ird {
		// The standard does not give this condition an SQLSTATE (it is not in
		// Table 4, "SQLSTATE class and subclass values for SQL/CLI-specific
		// conditions"). Thus, it is HY016, the same as ODBC.
		return target.diag.error(cli_error('HY016', 'cannot modify an implementation row descriptor'))
	}

	// ISO/IEC 9075-3:2003, 6.13, CopyDesc, General Rules, 6-8: a copy of the
	// contents of SD replaces the contents of TD, but TD keeps its
	// ALLOC_TYPE.
	alloc_type := target.header[sql_desc_alloc_type] or { DescValue(i64(sql_desc_alloc_user)) }
	target.header = source.header.clone()
	target.header[sql_desc_alloc_type] = alloc_type
	target.records = source.records.map(it.clone())

	return sql_success
}
