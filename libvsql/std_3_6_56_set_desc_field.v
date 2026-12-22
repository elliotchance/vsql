module main

import encoding.utf8
import vsql

// ISO/IEC 9075-3:2003, 6.56, SetDescField
//
// This file contains SetDescField, which changes the value of one field of a
// CLI descriptor area.
//
// Value points to an INTEGER or SMALLINT field (see 5.1, "<CLI routine>"). A
// pointer field is set to Value itself.
//
// A descriptor that the application allocated is always an ARD (General Rules,
// 5.a), also when it is the current APD. This is possible because Table 21 has
// the same fields for the two. SetDescField checks all of the values before it
// sets a field, so an exception condition does not change the descriptor
// (General Rules, 12). Memory is not limited (General Rules, 13.a.i). There are
// no ROW, ARRAY or MULTISET types, so each LEVEL is 0 (zero) (General Rules,
// 14).
//
// When SetDescField sets the TYPE, it removes the length, precision, scale,
// character set and collation (General Rules, 19.a). When it sets the
// DATETIME_INTERVAL_CODE of a datetime, it sets only the PRECISION (General
// Rules, 20.a). The two are implementation-dependent. There are no
// implementation-defined data types (General Rules, 19.b.ix). The
// restrictions between the implementation and application descriptors
// (General Rules, 22) are those of 5.6 and 5.8.

@[export: 'SQLSetDescField']
fn sql_set_desc_field(descriptor_handle SQLInteger, record_number i16, field_identifier i16, value voidptr, buffer_length SQLInteger) i16 {
	entry := enter(sql_handle_desc, i64(descriptor_handle))
	defer {
		entry.leave()
	}
	mut desc := descs[i64(descriptor_handle)] or { return sql_invalid_handle }
	desc.diag.clear()

	// ISO/IEC 9075-3:2003, 5.2, <CLI routine> invocation, General Rules,
	// 3.b.ii
	desc.invoke() or { return desc.diag.error(err) }

	// See 5.11, "Deferred parameter check".
	check_desc_deferred(i64(descriptor_handle)) or { return desc.diag.error(err) }

	return set_desc_field(mut desc, record_number, field_identifier, value, i64(buffer_length)) or {
		desc.diag.error(err)
	}
}

fn set_desc_field(mut desc Desc, rn int, fi int, value voidptr, buffer_length i64) !i16 {
	// - 4. FieldIdentifier must be a code from Table 20 (HY091, CLI-specific
	// condition — invalid descriptor field identifier).
	info := desc_fields[fi] or { return cli_error('HY091', 'invalid descriptor field identifier') }

	// - 5, 6, 7. The application must be able to set the field for the type
	// of descriptor (Table 21, "Ability to set SQL/CLI descriptor fields")
	// (HY091, CLI-specific condition — invalid descriptor field identifier).
	if info.settable[desc.field_index()] == `n` {
		return cli_error('HY091', 'invalid descriptor field identifier')
	}

	// - 10. The record number of an item field must be at least 1 (one)
	// (07009, dynamic SQL error — invalid descriptor index).
	if !info.header && rn < 1 {
		return cli_error('07009', 'invalid descriptor index')
	}

	// - 12. The value is checked before anything is set, so that an exception
	// condition does not change the descriptor.
	//
	// Value points to an INTEGER or SMALLINT field (see 5.1, "<CLI routine>").
	// A pointer field gets Value itself, which is the address that Value
	// points to (13.c to 13.h).
	v := match info.kind {
		.string { DescValue(desc_string_value(mut desc.diag, fi, value, buffer_length)!) }
		.integer { DescValue(read_integer(value)!) }
		.smallint { DescValue(read_smallint(value)!) }
		.pointer { DescValue(i64(value)) }
	}
	n := if v is i64 { v } else { 0 }
	match fi {
		sql_desc_count {
			if n < 0 || n > 32767 {
				return cli_error('07008', 'invalid descriptor count')
			}
		}
		sql_desc_array_size {
			if n < 1 {
				return cli_error('HY024', 'invalid attribute value')
			}
		}
		sql_desc_level {
			// - 14. There are no ROW, ARRAY or MULTISET types, so the LEVEL
			// of each item descriptor area must be 0 (zero) (0700E, dynamic SQL
			// error — invalid LEVEL value).
			if n != 0 {
				return cli_error('0700E', 'invalid LEVEL value')
			}
		}
		sql_desc_type {
			// - 19.b.x. The TYPE must be a data type for the type of
			// descriptor (see check_desc_type).
			check_desc_type(desc, n)!
		}
		sql_desc_data_pointer {
			// - 17. A DATA_POINTER that is not a null pointer needs a
			// consistent item descriptor area (HY021, CLI-specific condition —
			// inconsistent descriptor information).
			if n != 0 {
				record := if rn <= desc.count() {
					desc.records[rn - 1]
				} else {
					desc.default_record()
				}
				if !desc.is_consistent(record) {
					return cli_error('HY021', 'inconsistent descriptor information')
				}
			}
		}
		else {}
	}

	// - 13. SetDescField sets the field.
	if info.header {
		if fi == sql_desc_count {
			desc.set_count(int(n))
		} else {
			desc.header[fi] = v
		}
		return desc.diag.result()
	}

	// - 15. A record number after the last item descriptor area makes the
	// COUNT larger, up to the record number.
	if rn > desc.count() {
		desc.set_count(rn)
	}
	desc.records[rn - 1][fi] = v

	// - 16. Setting the data type (or parameter) of the item also sets the
	// DATA_POINTER field of IDA to zero.
	if fi in [int(sql_desc_type), sql_desc_length, sql_desc_octet_length, sql_desc_precision,
		sql_desc_scale, sql_desc_datetime_interval_code, sql_desc_datetime_interval_precision,
		sql_desc_parameter_mode, sql_desc_parameter_ordinal_position,
		sql_desc_parameter_specific_catalog, sql_desc_parameter_specific_schema,
		sql_desc_parameter_specific_name, sql_desc_character_set_catalog,
		sql_desc_character_set_schema, sql_desc_character_set_name, sql_desc_udt_catalog,
		sql_desc_udt_schema, sql_desc_udt_name, sql_desc_scope_catalog, sql_desc_scope_schema,
		sql_desc_scope_name] && desc.typ != .ird {
		desc.records[rn - 1][sql_desc_data_pointer] = i64(0)
	}

	// - 19. Setting the TYPE sets the other fields to the defaults for the type.
	if fi == sql_desc_type {
		desc.set_type_defaults(rn, n)
	}

	// - 21. Setting the DATETIME_INTERVAL_CODE of an interval sets its
	// DATETIME_INTERVAL_PRECISION to 2, and its PRECISION to 6 if it ends with
	// SECOND.
	if fi == sql_desc_datetime_interval_code && desc.record_int(rn, sql_desc_type) == sql_interval {
		desc.records[rn - 1][sql_desc_datetime_interval_precision] = i64(2)
		desc.records[rn - 1][sql_desc_precision] = i64(if n in [i64(sql_code_second),
			sql_code_day_to_second, sql_code_hour_to_second, sql_code_minute_to_second] {
			6
		} else {
			0
		})
	}

	// - 20. Setting the DATETIME_INTERVAL_CODE of a datetime sets its
	// PRECISION.
	if fi == sql_desc_datetime_interval_code && desc.record_int(rn, sql_desc_type) == sql_datetime {
		desc.records[rn - 1][sql_desc_precision] = i64(if n in [
			i64(sql_code_timestamp),
			sql_code_timestamp_zone,
		] {
			6
		} else {
			0
		})
	}

	return desc.diag.result()
}

// desc_string_value is the string Value of BufferLength octets (or
// SQL_NTS). The CHARACTER_SET_CATALOG, CHARACTER_SET_SCHEMA and
// CHARACTER_SET_NAME must be an <identifier> (see 13.i).
fn desc_string_value(mut diag Diagnostics, fi int, value voidptr, buffer_length i64) !string {
	s := vsql.c_input_string(unsafe { &char(value) }, buffer_length)!
	if fi !in [int(sql_desc_character_set_catalog), sql_desc_character_set_schema,
		sql_desc_character_set_name] {
		return s
	}

	// - 13.i.iii. The string must not be empty (HY090, CLI-specific
	// condition — invalid string length or buffer length).
	if s.len == 0 {
		return cli_error('HY090', 'invalid string length or buffer length')
	}

	// - 13.i.v. The value is trimmed, and truncated to 128 characters with a
	// warning.
	mut fv := s.trim(' ')
	if fv.runes().len > 128 {
		fv = fv.runes()[..128].string()
		diag.warning('01004', 'string data, right truncation')
	}

	// - 13.i.vi. FV must conform to the Format and Syntax Rules of an
	// <identifier>.
	if !is_identifier(fv) {
		return match fi {
			sql_desc_character_set_catalog { cli_error('3D000', 'invalid catalog name') }
			sql_desc_character_set_schema { cli_error('3F000', 'invalid schema name') }
			else { cli_error('2C000', 'invalid character set name') }
		}
	}

	return fv
}

// is_identifier is true for a <regular identifier> or a
// <delimited identifier>. It must be valid UTF-8 (so it cannot end with part
// of a character).
fn is_identifier(s string) bool {
	if !utf8.validate_str(s) {
		return false
	}
	if s.len > 1 && s[0] == `"` && s[s.len - 1] == `"` {
		return s[1..s.len - 1].replace('""', '').count('"') == 0
	}

	return s.len > 0 && (s[0].is_letter() || s[0] > 127)
		&& s.bytes().all(it.is_letter() || it.is_digit() || it == `_` || it > 127)
}

// check_desc_type returns an error if the code is not a data type for the
// type of descriptor. The data types for an ARD and APD are the application
// data types (Table 7) and DEFAULT. The data types for an IPD are the
// implementation data types (Table 6).
fn check_desc_type(desc &Desc, code i64) ! {
	supported := if desc.is_application() {
		[i64(sql_default), sql_char, sql_numeric, sql_decimal, sql_integer, sql_smallint, sql_float,
			sql_real, sql_double, sql_bigint, sql_binary, sql_varbinary, sql_clob, sql_blob]
	} else {
		[i64(sql_char), sql_numeric, sql_decimal, sql_integer, sql_smallint, sql_float, sql_real,
			sql_double, sql_datetime, sql_varchar, sql_boolean, sql_bigint, sql_decfloat, sql_binary,
			sql_varbinary, sql_clob, sql_blob, sql_interval]
	}
	if code in supported {
		return
	}

	// The other data types in Table 6 and Table 7 (locators, user-defined,
	// reference, row, array and multiset types) are types that vsql does not
	// support.
	if code in [i64(17), 18, 19, 20, 31, 41, 50, 51, 55, 56] {
		return cli_error('HYC00', 'optional feature not implemented')
	}

	return cli_error('HY004', 'invalid data type')
}

// set_type_defaults sets the fields of the RN-th item descriptor area after its
// TYPE is set (see 6.56, "SetDescField", General Rule 19).
fn (mut desc Desc) set_type_defaults(rn int, code i64) {
	mut record := desc.records[rn - 1].clone()
	defer {
		desc.records[rn - 1] = record
	}
	for field in [int(sql_desc_length), sql_desc_octet_length, sql_desc_precision, sql_desc_scale,
		sql_desc_datetime_interval_code, sql_desc_datetime_interval_precision,
		sql_desc_character_set_catalog, sql_desc_character_set_schema, sql_desc_character_set_name,
		sql_desc_collation_catalog, sql_desc_collation_schema, sql_desc_collation_name] {
		record.delete(field)
	}

	match code {
		sql_char, sql_varchar, sql_clob {
			// - 19.b.i. The default character set and the maximum length.
			mut catalog := ''
			if dbc := dbcs[desc.dbc] {
				if mut conn := dbc.conn {
					catalog = conn.current_catalog_name()
				}
			}
			record[sql_desc_character_set_catalog] = catalog
			record[sql_desc_character_set_schema] = 'INFORMATION_SCHEMA'
			record[sql_desc_character_set_name] = 'UTF8'
			record[sql_desc_length] = if code == sql_clob {
				vsql.c_max_lob_length
			} else {
				i64(10485760)
			}
		}
		sql_binary, sql_varbinary {
			// The maximum length of a binary string, the same as a character
			// string.
			record[sql_desc_length] = i64(10485760)
		}
		sql_blob {
			// - 19.b.ii. The maximum length of a BINARY LARGE OBJECT.
			record[sql_desc_length] = vsql.c_max_lob_length
		}
		sql_datetime {
			record[sql_desc_precision] = i64(0)
		}
		sql_interval {
			// - 19.b.iv. The default leading field precision.
			record[sql_desc_datetime_interval_precision] = i64(2)
		}
		sql_numeric, sql_decimal, sql_smallint, sql_integer, sql_bigint {
			// - 19.b.v, 19.b.vi. The default precision of a NUMERIC or DECIMAL is
			// the maximum precision.
			record[sql_desc_scale] = i64(0)
			record[sql_desc_precision] = i64(match code {
				sql_smallint { 16 }
				sql_integer { 32 }
				sql_bigint { 64 }
				else { 1000 }
			})
		}
		sql_float, sql_double {
			record[sql_desc_precision] = i64(53)
		}
		sql_real {
			record[sql_desc_precision] = i64(24)
		}
		sql_decfloat {
			// The default precision of a DECFLOAT.
			record[sql_desc_precision] = i64(34)
		}
		else {}
	}
}

// is_consistent is true if an item descriptor area of an ARD or APD has a data
// type that C can use (ISO/IEC 9075-3:2003, 5.13, Description of CLI item
// descriptor areas, Syntax Rules, 7). NUMERIC, DECIMAL and FLOAT do not have a
// C data type (Table 45), so they are never consistent (7.b.iii). An
// item descriptor area of an IPD must be valid (Syntax Rules, 5). A DATE has no
// <time precision> or <timestamp precision>, so its PRECISION is always 0
// (zero) (5.c.viii and General Rules, 20). There are no nested descriptor
// areas, since every LEVEL is 0 (zero) (Syntax Rules, 2 to 4, 5.b, 5.c.xii and
// 5.c.xiii).
fn (desc &Desc) is_consistent(record map[int]DescValue) bool {
	typ := record[sql_desc_type] or { return false }
	code := if typ is i64 { typ } else { return false }

	if desc.is_application() {
		return code == sql_default || vsql.c_type(i16(code)) != none
	}

	int_field := fn [record] (field int) i64 {
		v := record[field] or { return -1 }
		return if v is i64 { v } else { -1 }
	}

	return match code {
		sql_char, sql_varchar, sql_binary, sql_varbinary, sql_clob, sql_blob {
			int_field(sql_desc_length) > 0
		}
		sql_interval {
			// The code must be in Table 9, and the leading field precision 1 to
			// 8. The fractional seconds precision (0 to 6) is only for an
			// interval that ends with SECOND.
			dic := int_field(sql_desc_datetime_interval_code)
			lp := int_field(sql_desc_datetime_interval_precision)
			p := int_field(sql_desc_precision)
			dic >= sql_code_year && dic <= sql_code_minute_to_second && lp >= 1 && lp <= 8
				&& (dic !in [i64(sql_code_second), sql_code_day_to_second, sql_code_hour_to_second,
					sql_code_minute_to_second] || (p >= 0 && p <= 6))
		}
		sql_numeric, sql_decimal {
			p := int_field(sql_desc_precision)
			s := int_field(sql_desc_scale)
			p >= 1 && p <= 1000 && s >= 0 && s <= p
		}
		sql_float {
			p := int_field(sql_desc_precision)
			p >= 1 && p <= 53
		}
		sql_decfloat {
			int_field(sql_desc_precision) in [i64(16), 34]
		}
		sql_datetime {
			p := int_field(sql_desc_precision)
			dic := int_field(sql_desc_datetime_interval_code)
			if dic == sql_code_date {
				p == 0
			} else {
				dic in [i64(sql_code_time), sql_code_timestamp, sql_code_time_zone,
					sql_code_timestamp_zone] && p >= 0 && p <= 6
			}
		}
		sql_smallint, sql_integer, sql_bigint, sql_real, sql_double, sql_boolean {
			true
		}
		else {
			false
		}
	}
}
