module libvsql

import vsql

// ISO/IEC 9075-3:2003, 4.4.7, CLI descriptor areas
//
// A CLI descriptor area describes the dynamic parameters (the application and
// implementation parameter descriptors, APD and IPD) or the result columns
// (the application and implementation row descriptors, ARD and IRD) of a
// statement. Each statement has one of each, which vsql allocates
// automatically. The application can allocate more to use as the ARD or APD.
//
// The key of each stored field is its code (Table 20, "Codes used for SQL/CLI
// descriptor fields"). A field that is not stored is initially undefined.

// Codes from Table 20, "Codes used for SQL/CLI descriptor fields".
const sql_desc_array_size = i16(20)
const sql_desc_array_status_pointer = i16(21)
const sql_desc_datetime_interval_precision = i16(26)
const sql_desc_rows_processed_pointer = i16(34)
const sql_desc_count = i16(1001)
const sql_desc_type = i16(1002)
const sql_desc_length = i16(1003)
const sql_desc_octet_length_pointer = i16(1004)
const sql_desc_precision = i16(1005)
const sql_desc_scale = i16(1006)
const sql_desc_datetime_interval_code = i16(1007)
const sql_desc_nullable = i16(1008)
const sql_desc_indicator_pointer = i16(1009)
const sql_desc_data_pointer = i16(1010)
const sql_desc_name = i16(1011)
const sql_desc_unnamed = i16(1012)
const sql_desc_octet_length = i16(1013)
const sql_desc_collation_catalog = i16(1015)
const sql_desc_collation_schema = i16(1016)
const sql_desc_collation_name = i16(1017)
const sql_desc_character_set_catalog = i16(1018)
const sql_desc_character_set_schema = i16(1019)
const sql_desc_character_set_name = i16(1020)
const sql_desc_parameter_mode = i16(1021)
const sql_desc_parameter_ordinal_position = i16(1022)
const sql_desc_parameter_specific_catalog = i16(1023)
const sql_desc_parameter_specific_schema = i16(1024)
const sql_desc_parameter_specific_name = i16(1025)
const sql_desc_udt_catalog = i16(1026)
const sql_desc_udt_schema = i16(1027)
const sql_desc_udt_name = i16(1028)
const sql_desc_key_type = i16(1029)
const sql_desc_key_member = i16(1030)
const sql_desc_dynamic_function = i16(1031)
const sql_desc_dynamic_function_code = i16(1032)
const sql_desc_scope_catalog = i16(1033)
const sql_desc_scope_schema = i16(1034)
const sql_desc_scope_name = i16(1035)
const sql_desc_specific_type_catalog = i16(1036)
const sql_desc_specific_type_schema = i16(1037)
const sql_desc_specific_type_name = i16(1038)
const sql_desc_current_transform_group = i16(1039)
const sql_desc_cardinality = i16(1040)
const sql_desc_degree = i16(1041)
const sql_desc_level = i16(1042)
const sql_desc_returned_cardinality_pointer = i16(1043)
const sql_desc_top_level_count = i16(1044)
const sql_desc_user_defined_type_code = i16(1045)
const sql_desc_alloc_type = i16(1099)

// Codes from Table 26, "Miscellaneous codes used in CLI".
const sql_desc_alloc_auto = i16(1)
const sql_desc_alloc_user = i16(2)
const sql_unnamed = i16(1)
const sql_named = i16(0)

// Codes from Table 8, "Codes associated with datetime data types in SQL/CLI".
const sql_code_date = i16(1)
const sql_code_time = i16(2)
const sql_code_timestamp = i16(3)
const sql_code_time_zone = i16(4)
const sql_code_timestamp_zone = i16(5)

// The type of a descriptor. A descriptor that the application allocated is an
// .ard, but the application can also use it as an APD (the ARD and the APD
// have the same fields that you can set and retrieve).
enum DescType {
	ard
	ird
	apd
	ipd
}

// The value of a descriptor field. The value of a pointer is its address.
type DescValue = i64 | string

// An allocated CLI descriptor area.
struct Desc {
mut:
	diag Diagnostics
	dbc  i64
	typ  DescType
	// stmt is the statement that automatically allocated the descriptor, or 0
	// (zero) if the application allocated it.
	stmt    i64
	header  map[int]DescValue
	records []map[int]DescValue
}

enum DescFieldKind {
	smallint
	integer
	pointer
	string
}

// DescField describes a descriptor field. settable (from Table 21, "Ability
// to set SQL/CLI descriptor fields") and retrievable (from Table 22, "Ability
// to retrieve SQL/CLI descriptor fields") have a character for the ARD, IRD,
// APD and IPD (in that order): 'y' (yes), 'n' (no) or, for retrievable, 'p'
// (only when the IRD has a prepared or executed statement).
struct DescField {
	header      bool
	kind        DescFieldKind
	settable    string = 'ynyy'
	retrievable string = 'ypyy'
}

const desc_fields = {
	int(sql_desc_alloc_type):              DescField{
		header:   true
		kind:     .smallint
		settable: 'nnnn'
	}
	sql_desc_array_size:                   DescField{
		header:      true
		kind:        .integer
		settable:    'ynyn'
		retrievable: 'ynyn'
	}
	sql_desc_array_status_pointer:         DescField{
		header:      true
		kind:        .pointer
		settable:    'yyyy'
		retrievable: 'yyyy'
	}
	sql_desc_count:                        DescField{
		header: true
		kind:   .smallint
	}
	sql_desc_dynamic_function:             DescField{
		header:      true
		kind:        .string
		settable:    'nnnn'
		retrievable: 'nyny'
	}
	sql_desc_dynamic_function_code:        DescField{
		header:      true
		kind:        .integer
		settable:    'nnnn'
		retrievable: 'nyny'
	}
	sql_desc_key_type:                     DescField{
		header:      true
		kind:        .smallint
		settable:    'nnnn'
		retrievable: 'npnn'
	}
	sql_desc_rows_processed_pointer:       DescField{
		header:      true
		kind:        .pointer
		settable:    'nyny'
		retrievable: 'nyny'
	}
	sql_desc_top_level_count:              DescField{
		header: true
		kind:   .smallint
	}
	sql_desc_cardinality:                  DescField{
		kind:        .integer
		settable:    'nnny'
		retrievable: 'npny'
	}
	sql_desc_character_set_catalog:        DescField{
		kind: .string
	}
	sql_desc_character_set_schema:         DescField{
		kind: .string
	}
	sql_desc_character_set_name:           DescField{
		kind: .string
	}
	sql_desc_collation_catalog:            DescField{
		kind: .string
	}
	sql_desc_collation_schema:             DescField{
		kind: .string
	}
	sql_desc_collation_name:               DescField{
		kind: .string
	}
	sql_desc_current_transform_group:      DescField{
		kind:     .string
		settable: 'nnnn'
	}
	sql_desc_data_pointer:                 DescField{
		kind:        .pointer
		retrievable: 'ynyn'
	}
	sql_desc_datetime_interval_code:       DescField{
		kind: .smallint
	}
	sql_desc_datetime_interval_precision:  DescField{
		kind: .integer
	}
	sql_desc_degree:                       DescField{
		kind:        .integer
		settable:    'nnny'
		retrievable: 'npny'
	}
	sql_desc_indicator_pointer:            DescField{
		kind:        .pointer
		settable:    'ynyn'
		retrievable: 'ynyn'
	}
	sql_desc_key_member:                   DescField{
		kind:        .smallint
		settable:    'nnnn'
		retrievable: 'npnn'
	}
	sql_desc_length:                       DescField{
		kind: .integer
	}
	sql_desc_level:                        DescField{
		kind: .integer
	}
	sql_desc_name:                         DescField{
		kind: .string
	}
	sql_desc_nullable:                     DescField{
		kind: .smallint
	}
	sql_desc_octet_length:                 DescField{
		kind: .integer
	}
	sql_desc_octet_length_pointer:         DescField{
		kind:        .pointer
		settable:    'ynyn'
		retrievable: 'ynyn'
	}
	sql_desc_parameter_mode:               DescField{
		kind:        .smallint
		settable:    'nnny'
		retrievable: 'npny'
	}
	sql_desc_parameter_ordinal_position:   DescField{
		kind:        .smallint
		settable:    'nnny'
		retrievable: 'npny'
	}
	sql_desc_parameter_specific_catalog:   DescField{
		kind:        .string
		settable:    'nnny'
		retrievable: 'npny'
	}
	sql_desc_parameter_specific_schema:    DescField{
		kind:        .string
		settable:    'nnny'
		retrievable: 'npny'
	}
	sql_desc_parameter_specific_name:      DescField{
		kind:        .string
		settable:    'nnny'
		retrievable: 'npny'
	}
	sql_desc_precision:                    DescField{
		kind: .smallint
	}
	sql_desc_returned_cardinality_pointer: DescField{
		kind:        .pointer
		settable:    'ynyn'
		retrievable: 'ynyn'
	}
	sql_desc_scale:                        DescField{
		kind: .smallint
	}
	sql_desc_scope_catalog:                DescField{
		kind: .string
	}
	sql_desc_scope_schema:                 DescField{
		kind: .string
	}
	sql_desc_scope_name:                   DescField{
		kind: .string
	}
	sql_desc_specific_type_catalog:        DescField{
		kind:     .string
		settable: 'nnnn'
	}
	sql_desc_specific_type_schema:         DescField{
		kind:     .string
		settable: 'nnnn'
	}
	sql_desc_specific_type_name:           DescField{
		kind:     .string
		settable: 'nnnn'
	}
	sql_desc_type:                         DescField{
		kind: .smallint
	}
	sql_desc_unnamed:                      DescField{
		kind: .smallint
	}
	sql_desc_udt_catalog:                  DescField{
		kind: .string
	}
	sql_desc_udt_schema:                   DescField{
		kind: .string
	}
	sql_desc_udt_name:                     DescField{
		kind: .string
	}
	sql_desc_user_defined_type_code:       DescField{
		kind:     .smallint
		settable: 'nnnn'
	}
}

// The allocated CLI descriptor areas.
__global cli_descs = map[i64]&Desc{}

// new_desc allocates a CLI descriptor area with the default values from Table
// 23, "SQL/CLI descriptor field default values".
fn new_desc(dbc i64, typ DescType, stmt i64) i64 {
	h := new_handle()
	cli_descs[h] = &Desc{
		dbc:  dbc
		typ:  typ
		stmt: stmt
	}
	mut desc := cli_descs[h] or { return h }
	desc.reset()

	return h
}

// reset sets the fields of the descriptor to their default values.
fn (mut desc Desc) reset() {
	desc.records = []
	desc.header = {
		int(sql_desc_alloc_type):      DescValue(i64(if desc.stmt == 0 {
			sql_desc_alloc_user
		} else {
			sql_desc_alloc_auto
		}))
		sql_desc_array_status_pointer: i64(0)
		sql_desc_count:                i64(0)
		sql_desc_top_level_count:      i64(0)
	}
	if desc.is_application() {
		desc.header[sql_desc_array_size] = i64(1)
	} else {
		desc.header[sql_desc_rows_processed_pointer] = i64(0)
	}
}

fn (desc &Desc) is_application() bool {
	return desc.typ in [.ard, .apd]
}

// count is the COUNT field, the number of item descriptor areas.
fn (desc &Desc) count() int {
	return desc.records.len
}

// set_count changes the number of item descriptor areas. A new item descriptor
// area has the default values. There are no nested descriptor areas, so
// TOP_LEVEL_COUNT is always the same as COUNT.
fn (mut desc Desc) set_count(n int) {
	if n < desc.records.len {
		desc.records = desc.records[..n]
	}
	for desc.records.len < n {
		desc.records << desc.default_record()
	}
	desc.header[sql_desc_count] = i64(n)
	desc.header[sql_desc_top_level_count] = i64(n)
}

// default_record is a new item descriptor area. Only the application
// descriptors have default values.
fn (desc &Desc) default_record() map[int]DescValue {
	if !desc.is_application() {
		return map[int]DescValue{}
	}

	return {
		int(sql_desc_data_pointer):            DescValue(i64(0))
		sql_desc_indicator_pointer:            i64(0)
		sql_desc_octet_length_pointer:         i64(0)
		sql_desc_returned_cardinality_pointer: i64(0)
		sql_desc_level:                        i64(0)
		sql_desc_type:                         i64(sql_default)
	}
}

// record_int is an integer (or pointer) field of the RN-th item descriptor
// area, or 0 (zero) if it does not exist or is undefined.
fn (desc &Desc) record_int(rn int, field int) i64 {
	if rn < 1 || rn > desc.records.len {
		return 0
	}
	value := desc.records[rn - 1][field] or { return 0 }

	return if value is i64 { value } else { 0 }
}

fn (desc &Desc) header_int(field int) i64 {
	value := desc.header[field] or { return 0 }

	return if value is i64 { value } else { 0 }
}

// field_index is the position of the descriptor type in the settable and
// retrievable columns of DescField.
fn (desc &Desc) field_index() int {
	return match desc.typ {
		.ard { 0 }
		.ird { 1 }
		.apd { 2 }
		.ipd { 3 }
	}
}

// describe sets the IRD and IPD of a statement after Prepare or an execution
// (ISO/IEC 9075-3:2003, 5.5, Implicit DESCRIBE USING clause). Only Prepare
// sets the item descriptor areas of the IPD (see describe_parameters). Thus,
// when the statement executes again, it uses the IPD that BindParameter set.
// There are no ROW, ARRAY or MULTISET types, so there are no nested
// descriptors. Thus, the item descriptor areas are the columns in order
// (General Rules, 5.b).
fn describe(stmt &Stmt, mut conn vsql.Connection, columns []vsql.Column) {
	mut ird := cli_descs[stmt.ird] or { return }
	mut ipd := cli_descs[stmt.ipd] or { return }

	// - 4. The value of DYNAMIC_FUNCTION and DYNAMIC_FUNCTION_CODE in IRD and
	// IPD identify the prepared statement.
	ipd.header[sql_desc_dynamic_function] = stmt.diag.dynamic_function
	ipd.header[sql_desc_dynamic_function_code] = i64(stmt.diag.dynamic_function_code)

	// - 5. The IRD describes the result columns, if any. A key of the result is
	// only known for some queries (see vsql.Column.key_type). KEY_TYPE is 1
	// (one) if the result has a primary key, 2 if it only has a preferred key,
	// and 0 (zero) otherwise (5.a.i.4). Each column of the key has a KEY_MEMBER
	// of 1 (one) (5.c.iii.1.C).
	// The application's ARRAY_STATUS_POINTER and ROWS_PROCESSED_POINTER are
	// kept.
	status_pointer := ird.header_int(sql_desc_array_status_pointer)
	rows_processed_pointer := ird.header_int(sql_desc_rows_processed_pointer)
	ird.reset()
	ird.header[sql_desc_array_status_pointer] = status_pointer
	ird.header[sql_desc_rows_processed_pointer] = rows_processed_pointer
	ird.header[sql_desc_dynamic_function] = stmt.diag.dynamic_function
	ird.header[sql_desc_dynamic_function_code] = i64(stmt.diag.dynamic_function_code)
	ird.header[sql_desc_key_type] = i64(0)
	for column in columns {
		if column.key_type > 0 {
			ird.header[sql_desc_key_type] = i64(column.key_type)
		}
	}
	ird.set_count(columns.len)
	for i, column in columns {
		ird.records[i] = describe_column(column, conn.current_catalog_name())
	}
}

// describe_parameters sets the IPD of a statement after Prepare to an item
// descriptor area for each dynamic parameter, because POPULATE IPD is True
// (ISO/IEC 9075-3:2003, 5.5, Implicit DESCRIBE USING clause, General Rules,
// 7 and 8). Each dynamic parameter is at LEVEL 0 (zero). parameters are the SQL
// parameters of a CALL (see vsql.PreparedStmt.call_parameters). For some dynamic parameters, vsql knows the type only when the parameter has
// a value (see vsql.PreparedStmt.dynamic_parameter_type). Such a parameter
// keeps the item descriptor area that the application set, if any.
fn describe_parameters(stmt &Stmt, prepared vsql.PreparedStmt, parameters []vsql.CallParameter, catalog string) {
	mut ipd := cli_descs[stmt.ipd] or { return }

	// - 8.a, 8.b. COUNT and TOP_LEVEL_COUNT are the number of dynamic
	// parameters.
	ipd.set_count(prepared.dynamic_parameter_count())

	// - 8.c, 8.d. The i-th item descriptor area describes the i-th dynamic
	// parameter. Like a column, the fields that are not applicable to its
	// type are 0 (zero) or a zero-length string.
	for i in 1 .. prepared.dynamic_parameter_count() + 1 {
		typ := prepared.dynamic_parameter_type(i) or {
			if i > parameters.len {
				continue
			}
			parameters[i - 1].typ
		}

		// - 8.d.iii, 8.d.v. It is nullable, and it is unnamed.
		mut record := describe_type(typ, catalog)
		record[sql_desc_nullable] = i64(sql_nullable)
		record[sql_desc_name] = ''
		record[sql_desc_unnamed] = i64(sql_unnamed)

		// The mode, the ordinal position and the specific name are only for a
		// <call statement>. If not, the dynamic parameter is an input
		// parameter, and the others are 0 (zero) and zero-length strings (5.13,
		// Syntax Rules, 5.c.x).
		parameter := if i <= parameters.len {
			parameters[i - 1]
		} else {
			vsql.CallParameter{}
		}
		record[sql_desc_parameter_mode] = i64(parameter_mode_code(parameter.mode))
		record[sql_desc_parameter_ordinal_position] = i64(parameter.position)
		record[sql_desc_parameter_specific_catalog] = parameter.specific_catalog
		record[sql_desc_parameter_specific_schema] = parameter.specific_schema
		record[sql_desc_parameter_specific_name] = parameter.specific_name
		ipd.records[i - 1] = record
	}
}

// describe_column is the item descriptor area of an IRD for a column.
fn describe_column(column vsql.Column, catalog string) map[int]DescValue {
	mut record := describe_type(column.typ, catalog)

	// - 5.c.iii.1.B. UNNAMED is 1 (one) when vsql made the column name (such
	// as COL1 for an expression without an AS).
	record[sql_desc_nullable] = i64(if column.not_null { sql_no_nulls } else { sql_nullable })
	record[sql_desc_name] = column.name.sub_entity_name
	record[sql_desc_unnamed] = i64(if column.unnamed { sql_unnamed } else { sql_named })
	record[sql_desc_key_member] = i64(if column.key_type > 0 { 1 } else { 0 })

	return record
}

// describe_type is an item descriptor area (of an IRD or IPD) for a data type,
// at LEVEL 0 (zero). describe_column and describe_parameters set the fields
// for a column or dynamic parameter.
fn describe_type(typ vsql.Type, catalog string) map[int]DescValue {
	// Fields that are not applicable to the data type are implementation-
	// dependent values (zero, or a zero-length string).
	mut record := map[int]DescValue{}
	for field, info in desc_fields {
		if !info.header && info.retrievable[1] == `p` {
			record[field] = if info.kind == .string { DescValue('') } else { DescValue(i64(0)) }
		}
	}

	record[sql_desc_level] = i64(0)
	record[sql_desc_type] = i64(implementation_type_code(typ))
	record[sql_desc_key_member] = i64(0)

	// - 5.c.iv. Other fields depend on the TYPE.
	match typ.typ {
		.is_character, .is_varchar {
			// Character strings are UTF-8, which uses up to 4 octets for each
			// character (the same as the INFORMATION_SCHEMA).
			record[sql_desc_length] = i64(typ.size)
			record[sql_desc_octet_length] = i64(typ.size) * 4
			record[sql_desc_character_set_catalog] = catalog
			record[sql_desc_character_set_schema] = 'INFORMATION_SCHEMA'
			record[sql_desc_character_set_name] = 'UTF8'
			collation_schema, collation_name := typ.collation_name()
			record[sql_desc_collation_catalog] = catalog
			record[sql_desc_collation_schema] = collation_schema
			record[sql_desc_collation_name] = collation_name
		}
		.is_clob {
			// A CHARACTER LARGE OBJECT without a length has the maximum length.
			length := lob_length(typ)
			record[sql_desc_length] = length
			record[sql_desc_octet_length] = if length > max_lob_length / 4 {
				max_lob_length
			} else {
				length * 4
			}
			record[sql_desc_character_set_catalog] = catalog
			record[sql_desc_character_set_schema] = 'INFORMATION_SCHEMA'
			record[sql_desc_character_set_name] = 'UTF8'
			collation_schema, collation_name := typ.collation_name()
			record[sql_desc_collation_catalog] = catalog
			record[sql_desc_collation_schema] = collation_schema
			record[sql_desc_collation_name] = collation_name
		}
		.is_binary, .is_varbinary {
			// The length of a binary string is in octets.
			record[sql_desc_length] = i64(typ.size)
			record[sql_desc_octet_length] = i64(typ.size)
		}
		.is_blob {
			// - 5.c.iv.2. The length of a BINARY LARGE OBJECT is in octets.
			record[sql_desc_length] = lob_length(typ)
			record[sql_desc_octet_length] = lob_length(typ)
		}
		.is_interval_year_month, .is_interval_day_time {
			// - 5.c.iv.6. The length in positions, the code from Table 9, the
			// leading field precision and the fractional seconds precision.
			record[sql_desc_length] = i64(interval_length(typ))
			record[sql_desc_datetime_interval_code] = i64(interval_code(typ))
			record[sql_desc_datetime_interval_precision] = i64(typ.size % 100)
			record[sql_desc_precision] = i64(typ.scale)
		}
		.is_smallint, .is_integer, .is_bigint, .is_decimal, .is_numeric, .is_real,
		.is_double_precision {
			record[sql_desc_precision] = i64(numeric_precision_of(typ))
			record[sql_desc_scale] = i64(typ.scale)
		}
		.is_date, .is_time_without_time_zone, .is_time_with_time_zone,
		.is_timestamp_without_time_zone, .is_timestamp_with_time_zone {
			record[sql_desc_length] = i64(datetime_length(typ))
			record[sql_desc_datetime_interval_code] = i64(datetime_interval_code(typ))
			record[sql_desc_precision] = i64(typ.size)
		}
		.is_decfloat {
			// The precision is in decimal digits (16 or 34).
			record[sql_desc_precision] = i64(typ.size)
		}
		.is_boolean, .is_json {}
	}

	return record
}

// implementation_type_code is the code for the data type of a column from
// Table 6, "Codes used for implementation data types in SQL/CLI". Unlike
// data_type_code, each datetime type is DATETIME and each interval type is
// INTERVAL.
fn implementation_type_code(typ vsql.Type) i16 {
	if typ.typ in [.is_interval_year_month, .is_interval_day_time] {
		return sql_interval
	}

	return if datetime_interval_code(typ) > 0 { sql_datetime } else { data_type_code(typ) }
}

// max_lob_length is the length of a CHARACTER LARGE OBJECT (in characters) or
// BINARY LARGE OBJECT (in octets) without a length. It is also the largest
// length that a descriptor shows, because a length is an SQLINTEGER. This is
// the same as the INFORMATION_SCHEMA.
const max_lob_length = i64(max_i32)

// lob_length is the length of a large object type. If the type does not
// specify a length, or the length is larger than an SQLINTEGER (such as
// CLOB(1T)), it is max_lob_length.
fn lob_length(typ vsql.Type) i64 {
	return if typ.size == 0 || typ.size > max_lob_length { max_lob_length } else { i64(typ.size) }
}

// The codes from Table 9, "Codes associated with <interval qualifier> in
// SQL/CLI" (ISO/IEC 9075-3:2003, 5.13, Description of CLI item descriptor
// areas, General Rules, 4), and Table 41, "Concise codes used with interval
// data types in SQL/CLI" (each is the code plus 100).
const sql_code_year = i16(1)
const sql_code_month = i16(2)
const sql_code_day = i16(3)
const sql_code_hour = i16(4)
const sql_code_minute = i16(5)
const sql_code_second = i16(6)
const sql_code_year_to_month = i16(7)
const sql_code_day_to_hour = i16(8)
const sql_code_day_to_minute = i16(9)
const sql_code_day_to_second = i16(10)
const sql_code_hour_to_minute = i16(11)
const sql_code_hour_to_second = i16(12)
const sql_code_minute_to_second = i16(13)
const sql_interval_year = i16(101)
const sql_interval_month = i16(102)
const sql_interval_day = i16(103)
const sql_interval_hour = i16(104)
const sql_interval_minute = i16(105)
const sql_interval_second = i16(106)
const sql_interval_year_to_month = i16(107)
const sql_interval_day_to_hour = i16(108)
const sql_interval_day_to_minute = i16(109)
const sql_interval_day_to_second = i16(110)
const sql_interval_hour_to_minute = i16(111)
const sql_interval_hour_to_second = i16(112)
const sql_interval_minute_to_second = i16(113)

// interval_codes is the code from Table 9 for the start field and end field of
// an interval (1 to 6 for YEAR to SECOND, see vsql.IntervalField), as
// start * 10 + end.
const interval_codes = {
	11: sql_code_year
	22: sql_code_month
	33: sql_code_day
	44: sql_code_hour
	55: sql_code_minute
	66: sql_code_second
	12: sql_code_year_to_month
	34: sql_code_day_to_hour
	35: sql_code_day_to_minute
	36: sql_code_day_to_second
	45: sql_code_hour_to_minute
	46: sql_code_hour_to_second
	56: sql_code_minute_to_second
}

// interval_fields is the start field and end field of an interval type, which
// are part of its size (see vsql.new_interval_type).
fn interval_fields(typ vsql.Type) (int, int) {
	return typ.size / 1000, typ.size / 100 % 10
}

// interval_code is the code from Table 9 for an interval type.
fn interval_code(typ vsql.Type) i16 {
	start, end := interval_fields(typ)

	return interval_codes[start * 10 + end] or { 0 }
}

// new_interval_type is the interval type for a code from Table 9, with its
// leading field precision and fractional seconds precision. A code that is
// not in Table 9 is a DAY TO SECOND.
fn new_interval_type(code i64, leading_precision int, fractional_precision int) vsql.Type {
	mut fields := 36
	for f, c in interval_codes {
		if c == code {
			fields = f
		}
	}

	return vsql.Type{
		typ:   if fields / 10 <= 2 { .is_interval_year_month } else { .is_interval_day_time }
		size:  fields / 10 * 1000 + fields % 10 * 100 + leading_precision
		scale: i16(if fields % 10 == 6 { fractional_precision } else { 0 })
	}
}

// interval_length is the length in positions of an interval type. It is the
// sum of:
//
// - 1 for the sign.
// - The digits of the leading field.
// - 3 for each other field (2 digits and a separator).
// - The fractional seconds and the period before them, if any.
//
// ISO/IEC 9075-2:2023, 10.1, <interval qualifier>, General Rules, 4
fn interval_length(typ vsql.Type) int {
	start, end := interval_fields(typ)
	mut length := 1 + typ.size % 100 + 3 * (end - start)
	if end == 6 && typ.scale > 0 {
		length += int(typ.scale) + 1
	}

	return length
}

// datetime_interval_code is the code from Table 8, "Codes associated with
// datetime data types in SQL/CLI", or 0 (zero) if the type is not a
// datetime.
fn datetime_interval_code(typ vsql.Type) i16 {
	return match typ.typ {
		.is_date { sql_code_date }
		.is_time_without_time_zone { sql_code_time }
		.is_timestamp_without_time_zone { sql_code_timestamp }
		.is_time_with_time_zone { sql_code_time_zone }
		.is_timestamp_with_time_zone { sql_code_timestamp_zone }
		else { 0 }
	}
}

// numeric_precision_of is the precision of a numeric type, which is in bits for
// SMALLINT, INTEGER, BIGINT, REAL and DOUBLE PRECISION (the same as the
// INFORMATION_SCHEMA).
fn numeric_precision_of(typ vsql.Type) int {
	return match typ.typ {
		.is_smallint { 16 }
		.is_integer { 32 }
		.is_bigint { 64 }
		.is_real { 24 }
		.is_double_precision { 53 }
		else {
			if typ.size == 0 { 1000 } else { typ.size }
		}
	}
}

// concise_type_code converts a TYPE (and DATETIME_INTERVAL_CODE) to the code
// that DescribeCol and ColAttribute use. In these codes, each datetime type has
// its own code from Table 40, "Concise codes used with datetime data types in
// SQL/CLI". Each interval type has its own code from Table 41, "Concise codes
// used with interval data types in SQL/CLI".
fn concise_type_code(typ i64, datetime_interval_code i64) i64 {
	return if typ == sql_datetime {
		90 + datetime_interval_code
	} else if typ == sql_interval {
		100 + datetime_interval_code
	} else {
		typ
	}
}

// free_desc frees a descriptor that the application allocated. Each statement
// that used it as its ARD or APD goes back to its automatically allocated
// descriptor (see 6.26, FreeHandle, General Rules 3.d.ix and 3.d.x). Such a
// statement can be a statement of a different connection.
fn free_desc(h i64) {
	for sh in desc_statements(h) {
		mut stmt := cli_stmts[sh] or { continue }
		if stmt.ard == h {
			stmt.ard = stmt.auto_ard
		}
		if stmt.apd == h {
			stmt.apd = stmt.auto_apd
		}
	}

	cli_descs.delete(h)
}

// desc_statements is the statements for which the descriptor is the current
// ARD or APD.
fn desc_statements(h i64) []i64 {
	mut result := []i64{}
	for sh, stmt in cli_stmts {
		if stmt.ard == h || stmt.apd == h {
			result << sh
		}
	}
	result.sort()

	return result
}

// has_prepared_or_executed is true if the IRD belongs to a statement that is
// prepared or executed (for the fields that are "PS" in Table 22).
fn (desc &Desc) has_prepared_or_executed() bool {
	stmt := cli_stmts[desc.stmt] or { return false }

	return stmt.executed || stmt.prepared != none
}

// check_desc_deferred raises an exception condition if the descriptor is the
// current APD, or the IPD, of a statement that has a deferred parameter number.
// The condition is CLI-specific condition — function sequence error (ISO/IEC
// 9075-3:2003, 5.11, Deferred parameter check). It checks only the statements
// of the connection of the descriptor (General Rules, 3).
fn check_desc_deferred(h i64) ! {
	dbc := cli_descs[h] or { return }.dbc
	for _, stmt in cli_stmts {
		if stmt.dbc == dbc && (stmt.apd == h || stmt.ipd == h) && stmt.deferred() > 0 {
			return cli_error('HY010', 'function sequence error')
		}
	}
}
