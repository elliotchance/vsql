module libvsql

// ISO/IEC 9075-3:2003, 6.63, Tables
//
// This file contains Tables, which returns a result set that describes the
// tables, from the INFORMATION_SCHEMA.
//
// A base table is a 'TABLE' and a view of the INFORMATION_SCHEMA is a 'SYSTEM
// TABLE'. vsql does not have other views. INFORMATION_SCHEMA.TABLES does not
// describe the virtual tables that the V API registers, so Tables does not
// return them. There are no temporary tables (General Rules, 7.c.iii).
//
// REMARKS is implementation-defined (General Rules, 7.d). It is the comment of
// the table (see VSQL.OBJECT_PROPERTIES), or the null value. A comment that is longer
// than 254 characters is truncated.

// tables_query is TABLES_QUERY (General Rules 5 to 7).
const tables_query = '(SELECT
		CAST(TABLE_CATALOG AS VARCHAR(128)) AS TABLE_CAT,
		CAST(TABLE_SCHEMA AS VARCHAR(128)) AS TABLE_SCHEM,
		CAST(TABLE_NAME AS VARCHAR(128)) AS TABLE_NAME,
		CAST(CASE
			WHEN TABLE_TYPE = \'BASE TABLE\' THEN \'TABLE\'
			WHEN TABLE_SCHEMA = \'INFORMATION_SCHEMA\' THEN \'SYSTEM TABLE\'
			ELSE TABLE_TYPE
		END AS VARCHAR(254)) AS TABLE_TYPE,
		CAST((SELECT SUBSTRING(P.CHARACTER_VALUE FROM 1 FOR 254) FROM VSQL.OBJECT_PROPERTIES AS P
			WHERE P.PROPERTY_NAME = \'COMMENT\' AND P.OBJECT_TYPE = \'TABLE\' AND P.OBJECT_NAME = \'"\' || REPLACE(T.TABLE_SCHEMA, \'"\', \'""\')
			|| \'"."\' || REPLACE(T.TABLE_NAME, \'"\', \'""\') || \'"\') AS VARCHAR(254)) AS REMARKS,
		CAST(SELF_REFERENCING_COLUMN_NAME AS VARCHAR(128)) AS SELF_REF_COLUMN,
		CAST(REFERENCE_GENERATION AS VARCHAR(254)) AS REF_GENERATION,
		CAST(USER_DEFINED_TYPE_CATALOG AS VARCHAR(128)) AS UDT_CAT,
		CAST(USER_DEFINED_TYPE_SCHEMA AS VARCHAR(128)) AS UDT_SCHEM,
		CAST(USER_DEFINED_TYPE_NAME AS VARCHAR(128)) AS UDT_NAME
	FROM INFORMATION_SCHEMA.TABLES AS T) AS TABLES_QUERY'

@[export: 'SQLTables']
fn sql_tables(statement_handle SQLInteger, catalog_name &char, name_length1 i16, schema_name &char, name_length2 i16, table_name &char, name_length3 i16, table_type &char, name_length4 i16) i16 {
	entry := enter(sql_handle_stmt, i64(statement_handle))
	defer {
		entry.leave()
	}
	mut stmt := cli_stmts[i64(statement_handle)] or { return sql_invalid_handle }
	stmt.diag.clear()
	stmt.invoke(false) or { return stmt.diag.error(err) }

	return tables(mut stmt, catalog_name, name_length1, schema_name, name_length2, table_name,
		name_length3, table_type, name_length4) or { stmt.diag.error(err) }
}

fn tables(mut stmt Stmt, catalog_name &char, name_length1 i16, schema_name &char, name_length2 i16, table_name &char, name_length3 i16, table_type &char, name_length4 i16) !i16 {
	// - 2. S must not have an open cursor (24000, invalid cursor state).
	if stmt.cursor != none {
		return cli_error('24000', 'invalid cursor state')
	}

	// - 10. The null pointers.
	check_metadata_id_args(stmt, [catalog_name, schema_name, table_name])!

	// - 11 to 15. The arguments.
	cat := catalog_arg(catalog_name, name_length1)!
	sch := catalog_arg(schema_name, name_length2)!
	tbl := catalog_arg(table_name, name_length3)!
	typ := catalog_arg(table_type, name_length4)!

	null := 'CAST(NULL AS VARCHAR(128))'
	null254 := 'CAST(NULL AS VARCHAR(254))'

	// - 19.a, 19.b, 19.c. The catalogs, schemas or table types.
	if cat.value == sql_all_catalogs && sch.value == '' && tbl.value == '' {
		return exec_direct_text(mut stmt, 'SELECT DISTINCT TABLE_CAT, ${null} AS TABLE_SCHEM, ${null} AS TABLE_NAME, ${null254} AS TABLE_TYPE, ${null254} AS REMARKS FROM ${tables_query} ORDER BY TABLE_CAT')
	}
	if sch.value == sql_all_schemas && cat.value == '' && tbl.value == '' {
		return exec_direct_text(mut stmt, 'SELECT DISTINCT ${null} AS TABLE_CAT, TABLE_SCHEM, ${null} AS TABLE_NAME, ${null254} AS TABLE_TYPE, ${null254} AS REMARKS FROM ${tables_query} ORDER BY TABLE_SCHEM')
	}
	if typ.value == sql_all_table_types && cat.value == '' && sch.value == '' && tbl.value == '' {
		return exec_direct_text(mut stmt, 'SELECT DISTINCT ${null} AS TABLE_CAT, ${null} AS TABLE_SCHEM, ${null} AS TABLE_NAME, TABLE_TYPE, ${null254} AS REMARKS FROM ${tables_query} ORDER BY TABLE_TYPE')
	}

	// - 16, 17, 18. The predicate. TableType is a comma-separated list of
	// types, and each type can have quotes.
	mut pred := name_predicate(stmt, 'TABLE_CAT', cat, false) +
		name_predicate(stmt, 'TABLE_SCHEM', sch, true) +
		name_predicate(stmt, 'TABLE_NAME', tbl, true)
	if typ.value != '' {
		types := typ.value.split(',').map('TABLE_TYPE = ${sql_string(it.trim(' ').trim("'"))}')
		pred += '(${types.join(' OR ')}) AND '
	}

	// - 19.d, 20. Tables calls ExecDirect implicitly with the query.
	return exec_direct_text(mut stmt, 'SELECT * FROM ${tables_query} WHERE ${pred}1 = 1 ORDER BY TABLE_TYPE, TABLE_CAT, TABLE_SCHEM, TABLE_NAME')
}
