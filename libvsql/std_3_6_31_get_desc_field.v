module libvsql

// ISO/IEC 9075-3:2003, 6.31, GetDescField
//
// This file contains GetDescField, which returns the value of one field of a
// CLI descriptor area.
//
// The concept is in:
//
// ISO/IEC 9075-1:2023, 4.10.4, Descriptor areas
//
// There are no implementation-defined descriptor fields (General Rules, 14.c
// and 15.a).

@[export: 'SQLGetDescField']
fn sql_get_desc_field(descriptor_handle SQLInteger, record_number i16, field_identifier i16, value voidptr, buffer_length SQLInteger, string_length &SQLInteger) i16 {
	entry := enter(sql_handle_desc, i64(descriptor_handle))
	defer {
		entry.leave()
	}
	mut desc := cli_descs[i64(descriptor_handle)] or { return sql_invalid_handle }
	desc.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.ii
	desc.invoke() or { return desc.diag.error(err) }

	// - 3. FieldIdentifier must be a code from Table 20 (HY091, CLI-specific
	// condition — invalid descriptor field identifier).
	if int(field_identifier) !in desc_fields {
		return desc.diag.error(cli_error('HY091', 'invalid descriptor field identifier'))
	}

	// - 6. See 5.11, "Deferred parameter check".
	check_desc_deferred(i64(descriptor_handle)) or { return desc.diag.error(err) }

	v := desc_field_value(desc, record_number, field_identifier) or {
		return desc.diag.error(err)
	}

	write_desc_field(mut desc.diag, desc_null_termination(desc), field_identifier, v, value,
		buffer_length, string_length, 4, false) or { return desc.diag.error(err) }

	return desc.diag.result()
}

// desc_field_value is the value of a field of a descriptor (the header field,
// or the field of the RN-th item descriptor area), or NoData for an item
// descriptor area that does not exist.
fn desc_field_value(desc &Desc, rn int, fi int) !DescValue {
	// - 3. FieldIdentifier must be a code from Table 20 (HY091, CLI-specific
	// condition — invalid descriptor field identifier).
	info := desc_fields[fi] or { return cli_error('HY091', 'invalid descriptor field identifier') }

	// - 7. The record number of an item field must be at least 1 (07009,
	// dynamic SQL error — invalid descriptor index). A record number after
	// the last item descriptor area gives no data.
	if !info.header {
		if rn < 1 {
			return cli_error('07009', 'invalid descriptor index')
		}
		if rn > desc.count() {
			return no_data()
		}
	}

	// - 9, 10, 11. The field must be retrievable from the type of descriptor
	// (Table 22, "Ability to retrieve SQL/CLI descriptor fields").
	match info.retrievable[desc.field_index()] {
		`n` {
			return cli_error('HY091', 'invalid descriptor field identifier')
		}
		`p` {
			if !desc.has_prepared_or_executed() {
				return cli_error('HY007', 'associated statement is not prepared')
			}
		}
		else {}
	}

	// - 12. vsql does not store a field that is still undefined. Such a field
	// gives an error (HY091, CLI-specific condition — invalid descriptor field
	// identifier).
	fields := if info.header { desc.header } else { desc.records[rn - 1] }

	return fields[fi] or { return cli_error('HY091', 'invalid descriptor field identifier') }
}

// write_desc_field sets the output of GetDescField (or ColAttribute) to the
// value of a field. The General Rules of Subclause 5.9, "Character string
// retrieval", retrieve a string. If widen is true, write_desc_field writes a
// SMALLINT as an INTEGER.
fn write_desc_field(mut diag Diagnostics, nts bool, fi int, v DescValue, value voidptr, buffer_length i64, string_length voidptr, string_length_size int, widen bool) ! {
	if value == unsafe { nil } {
		return cli_error('HY009', 'invalid use of null pointer')
	}

	info := desc_fields[fi] or { return }
	match v {
		string {
			retrieve_string(mut diag, nts, value, v, buffer_length, string_length, string_length_size)!
		}
		i64 {
			unsafe {
				match info.kind {
					.smallint {
						if widen {
							*&SQLInteger(value) = SQLInteger(v)
						} else {
							*&i16(value) = i16(v)
						}
					}
					.pointer {
						*&voidptr(value) = voidptr(v)
					}
					else {
						*&SQLInteger(value) = SQLInteger(v)
					}
				}
			}
		}
	}
}

// desc_null_termination is the NULL TERMINATION of the SQL-environment of a
// descriptor.
fn desc_null_termination(desc &Desc) bool {
	return null_termination((cli_dbcs[desc.dbc] or { return true }).env)
}
