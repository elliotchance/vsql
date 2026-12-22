module libvsql

// ISO/IEC 9075-3:2003, 6.62, TablePrivileges
//
// This file contains TablePrivileges, which would return a result set that
// describes the privileges of tables.
//
// vsql does not have privileges (or the TABLE_PRIVILEGES view). Thus, after
// TablePrivileges examines the arguments, it always fails (HYC00, CLI-specific
// condition — optional feature not implemented). GetFunctions also reports that
// vsql does not support this routine.

@[export: 'SQLTablePrivileges']
fn sql_table_privileges(statement_handle SQLInteger, catalog_name &char, name_length1 i16, schema_name &char, name_length2 i16, table_name &char, name_length3 i16) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()
	stmt.invoke(false) or { return stmt.diag.error(err) }

	return table_privileges(stmt, catalog_name, name_length1, schema_name, name_length2,
		table_name, name_length3) or { stmt.diag.error(err) }
}

fn table_privileges(stmt &Stmt, catalog_name &char, name_length1 i16, schema_name &char, name_length2 i16, table_name &char, name_length3 i16) !i16 {
	// - 2. S must not have an open cursor (24000, invalid cursor state).
	if stmt.cursor != none {
		return cli_error('24000', 'invalid cursor state')
	}

	// - 10. The null pointers.
	check_metadata_id_args(stmt, [catalog_name, schema_name, table_name])!

	// - 8, 9, 11 to 14. The arguments.
	catalog_arg(catalog_name, name_length1)!
	catalog_arg(schema_name, name_length2)!
	catalog_arg(table_name, name_length3)!

	// - 5 to 7, 15 to 18. TABLE_PRIVILEGES_QUERY needs privileges.
	return cli_error('HYC00', 'optional feature not implemented: privileges')
}
