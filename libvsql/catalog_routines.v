module main

import vsql

// The catalog routines (such as Tables and Columns) return a result set from
// the INFORMATION_SCHEMA. Each routine implicitly calls ExecDirect with a query
// that the standard defines for it (see 4.1, "Introduction to SQL/CLI").
//
// Each name argument is a pattern for LIKE (with the escape character "\"),
// if the METADATA ID attribute of the statement is not TRUE. If it is TRUE,
// the name is an identifier, which is case insensitive if it has no quotes.
//
// There are no privileges, so feature C041 is not supported and every row of
// the INFORMATION_SCHEMA is described (for example ISO/IEC 9075-3:2003,
// 6.63, Tables, General Rules, 6.b.ii).

// The search pattern escape (see GetInfo).
const search_pattern_escape = '\\'

// The special values from Table 42, "Special parameter values".
const sql_all_catalogs = '%'
const sql_all_schemas = '%'
const sql_all_table_types = '%'

// CatalogArg is a name argument of a catalog routine.
struct CatalogArg {
	value string
}

// catalog_arg reads a name argument of NameLength octets (or SQL_NTS). A null
// pointer is a zero-length string.
fn catalog_arg(name &char, name_length i16) !CatalogArg {
	if name == unsafe { nil } {
		return CatalogArg{}
	}
	if name_length < 0 && name_length != sql_nts {
		return cli_error('HY090', 'invalid string length or buffer length')
	}

	return CatalogArg{
		value: vsql.c_input_string(name, i64(name_length))!
	}
}

// check_metadata_id_args raises an exception condition if the METADATA ID
// attribute is TRUE and an argument is a null pointer: CLI-specific condition
// — invalid use of null pointer. vsql supports catalog names, so the catalog
// cannot be a null pointer either. The null pointers are checked before the
// length of any argument is read.
fn check_metadata_id_args(stmt &Stmt, names []&char) ! {
	if stmt.metadata_id == sql_true && names.any(isnil(it)) {
		return cli_error('HY009', 'invalid use of null pointer')
	}
}

// check_table_name_arg raises an exception condition if the name of a table
// is a null pointer, and the routine needs the name. The condition is
// CLI-specific condition — invalid use of null pointer.
fn check_table_name_arg(name &char) ! {
	if isnil(name) {
		return cli_error('HY009', 'invalid use of null pointer')
	}
}

// name_predicate is the condition (followed by "AND") on a column for a name
// argument, or a zero-length string if the argument is a zero-length string.
// is_pattern is false for an argument that is compared exactly (the catalog).
fn name_predicate(stmt &Stmt, column string, arg CatalogArg, is_pattern bool) string {
	if arg.value == '' {
		return ''
	}

	if stmt.metadata_id == sql_true {
		trimmed := arg.value.trim(' ')
		if trimmed.len > 1 && trimmed.starts_with('"') && trimmed.ends_with('"') {
			return '${column} = ${sql_string(trimmed[1..trimmed.len - 1])} AND '
		}
		return 'UPPER(${column}) = UPPER(${sql_string(arg.value)}) AND '
	}

	if is_pattern {
		return '${column} LIKE ${sql_string(arg.value)} ESCAPE ${sql_string(search_pattern_escape)} AND '
	}

	return '${column} = ${sql_string(arg.value)} AND '
}

// sql_string is a <character string literal>.
fn sql_string(s string) string {
	return "'" + s.replace("'", "''") + "'"
}
