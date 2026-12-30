module vsql

// api_test.v tests the remaining parts of the V API, and the parts of
// statements that the SQL tests cannot get to.

import os
import time

// new_numeric_value and new_decimal_value (for an application) also accept an
// exponent.
fn test_new_numeric_and_decimal_value() {
	assert new_numeric_value('1.5e3').str() == '1500'
	assert new_numeric_value('1.5E+3').str() == '1500'
	assert new_numeric_value('-15e-1').str() == '-1.5'
	assert new_numeric_value('1.5e-3').str() == '0.0015'
	assert new_numeric_value('0.5e1').str() == '5'
	assert new_numeric_value('1.2345e2').str() == '123.45'
	assert new_numeric_value('1e309').str() == '1' + '0'.repeat(309)
	assert new_numeric_value('1.00000000000000000001e0').str() == '1.00000000000000000001'
	assert new_decimal_value('1.5e-1').typ.str() == 'DECIMAL(3, 2)'
	assert new_numeric_value('1e1001').str() == '0'
	assert new_decimal_value('1.25').str() == '1.25'
	assert new_decimal_value('1.25').typ.str() == 'DECIMAL(3, 2)'
}

// A comment does not end a statement, even if it has a semicolon or a quote.
// split_statements does not return a statement that is only a comment.
fn test_split_statements_with_comments() {
	assert split_statements("VALUES 1; -- it's; done") == ['VALUES 1']
	assert split_statements('VALUES 1 -- a;b\n, 2;\n-- end') == ['VALUES 1 -- a;b\n, 2']
	assert split_statements("VALUES '--';VALUES 2") == ["VALUES '--'", 'VALUES 2']

	// A comment may also end the SQL without a new line.
	mut db := open(':memory:')!
	assert db.query('VALUES 1 -- one')!.rows[0].get_string('COL1')! == '1'
}

// A semicolon in a bracketed comment (which can contain other bracketed
// comments) also does not end a statement. The text after the last semicolon is
// the last statement, as it is, unless it has only white space and comments.
fn test_split_terminated_statements() {
	cases := {
		'VALUES 1 /* a; /* b; */ c; */;': ['VALUES 1 /* a; /* b; */ c; */', '']
		'VALUES 1; /* end */\n':          ['VALUES 1', '']
		'VALUES 1; VALUES\n':             ['VALUES 1', ' VALUES\n']
		"VALUES ';":                      ["VALUES ';"]
		'/* a; */ /* b;':                 ['/* a; */ /* b;']
	}
	for script, expected in cases {
		statements, rest := split_terminated_statements(script)
		assert [...statements, rest] == expected, script
	}
	assert split_statements('VALUES 1; VALUES 2 ') == ['VALUES 1', 'VALUES 2']
}

// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>
fn test_direct() {
	mut db := open(':memory:')!

	// A syntax error occurs if the text is not one statement that ends with a
	// semicolon, or if it has a parameter. The first ":" of a member of
	// JSON_OBJECT is not a parameter, but a second ":" is.
	for stmt in ['VALUES 1', 'VALUES 1; VALUES 2;', 'VALUES ?;', 'VALUES :x;',
		"VALUES JSON_OBJECT('a' : :x);"] {
		db.direct(stmt) or {
			assert sqlstate_from_int(err.code()) == '42601'
			continue
		}
		assert false, stmt
	}
	assert !db.in_transaction()
	assert db.direct("SELECT JSON_OBJECT('a' : 1, 'b':2, 'c' :x, ('d') :x, KEY 'e' VALUE x) FROM (VALUES 3) AS t (x);")!.rows[0].get_string('COL1')! == '{"a":1,"b":2,"c":3,"d":3,"e":3}'

	// A comment, string or delimited identifier that does not end hides the
	// semicolon. The error is the error from the lexer (issue #1910).
	for stmt, msg in {
		'VALUES 4/*2;':          'syntax error: unterminated comment: /*2'
		"VALUES 1; VALUES 'a; ": "syntax error: unterminated string: 'a"
		'VALUES "a;':            'syntax error: unterminated delimited identifier: "a'
	} {
		db.direct(stmt) or {
			assert err.msg() == msg
			continue
		}
		assert false, stmt
	}

	// SET CATALOG and SET SCHEMA do not start an SQL-transaction.
	db.direct("SET SCHEMA 'PUBLIC';")!
	assert !db.in_transaction()

	// All other statements start an SQL-transaction, which stays active until
	// a COMMIT.
	db.direct('CREATE TABLE t (x INT);')!
	assert db.in_transaction()
	db.direct('INSERT INTO t (x) VALUES (1);')!
	db.direct('COMMIT;')!
	assert !db.in_transaction()

	// An empty result of a query gives the condition no data (02000). A query
	// also starts an SQL-transaction, but the storage starts it only when a
	// statement changes data (direct_query_transaction).
	db.clear_warnings()
	assert db.direct('SELECT * FROM t WHERE x = 2;')!.rows.len == 0
	assert !db.in_transaction() && db.direct_query_transaction
	assert db.warnings.map(sqlstate_from_int(it.code())) == ['02000']
	db.clear_warnings()
	assert db.direct('SELECT * FROM t;')!.rows.len == 1
	assert db.warnings.len == 0
	assert db.direct('COMMIT;')!.msg == 'COMMIT'
	assert !db.direct_query_transaction
	db.direct('VALUES 1;')!
	db.direct('INSERT INTO t (x) VALUES (2);')!
	assert db.in_transaction() && !db.direct_query_transaction
	db.direct('COMMIT;')!
	db.direct('VALUES 1;')!

	// START TRANSACTION gives an error while an SQL-transaction is active.
	db.direct('START TRANSACTION;') or {
		assert sqlstate_from_int(err.code()) == '25001'
		assert db.direct('ROLLBACK;')!.msg == 'ROLLBACK'
		db.direct('START TRANSACTION;')!
		assert db.in_transaction()
		db.direct('ROLLBACK;')!

		// With autocommit, each statement commits on its own.
		db.direct('INSERT INTO t (x) VALUES (3);', autocommit: true)!
		assert !db.in_transaction() && !db.direct_query_transaction
		assert db.direct('SELECT * FROM t WHERE x = 3;', autocommit: true)!.rows.len == 1
		assert !db.in_transaction() && !db.direct_query_transaction

		// AND CHAIN does not start an SQL-transaction if there is no
		// SQL-transaction. The next SQL-transaction has the same
		// characteristics, also if a query started the last one.
		db.direct('COMMIT AND CHAIN;')!
		assert !db.is_active()
		db.direct('ROLLBACK AND CHAIN;')!
		assert !db.is_active()
		db.direct('VALUES 1;')!
		db.direct('COMMIT AND CHAIN;')!
		assert db.direct_query_transaction && !db.in_transaction()
		db.direct('ROLLBACK;')!
		assert !db.is_active()

		// A query starts an SQL-transaction. When a statement that writes
		// starts the SQL-transaction in the storage, the access mode does not
		// change.
		db.direct('SET TRANSACTION READ ONLY;')!
		db.direct('VALUES 1;')!
		assert db.direct_query_transaction
		db.direct('INSERT INTO t (x) VALUES (4);') or {
			assert sqlstate_from_int(err.code()) == '25006'
		}
		assert db.in_transaction() && !db.direct_query_transaction
		db.direct('ROLLBACK;')!
		assert !db.transaction_read_only() || !db.in_transaction()

		// SET TRANSACTION does not start an SQL-transaction. Its DIAGNOSTICS
		// SIZE is for the next SQL-transaction, also if a query starts it.
		db.direct('SET TRANSACTION DIAGNOSTICS SIZE 1;')!
		assert !db.is_active()
		db.direct('VALUES 1;')!
		db.direct('INSERT INTO t (x) VALUES (4);')!
		assert db.condition_area_limit == 1
		db.direct('SET TRANSACTION;') or { assert sqlstate_from_int(err.code()) == '25001' }
		db.direct('ROLLBACK;')!
		db.direct('SET TRANSACTION DIAGNOSTICS SIZE 2;')!
		db.direct('INSERT INTO t (x) VALUES (4);')!
		assert db.condition_area_limit == 2
		db.direct('ROLLBACK;')!
		return
	}
	assert false
}

// Each SQL-session starts with a condition area limit of 100. A SET
// TRANSACTION in a different SQL-session does not change it.
fn test_condition_area_limit_of_new_session() ! {
	mut db := open(':memory:')!
	assert db.condition_area_limit == 100
	db.direct('SET TRANSACTION DIAGNOSTICS SIZE 1;')!
	db.direct('VALUES 1;')!
	assert db.condition_area_limit == 1

	mut db2 := open(':memory:')!
	assert db2.condition_area_limit == 100
	db2.direct('VALUES 1;')!
	assert db2.condition_area_limit == 100
}

// EXPLAIN is transaction-initiating, as the statement that it explains is.
// Thus, without autocommit, EXPLAIN starts the SQL-transaction, and the SET
// TRANSACTION is then used. With autocommit, EXPLAIN does not start it,
// because EXPLAIN does not run the statement. The SET TRANSACTION then applies
// to the next statement.
//
// ISO/IEC 9075-2:2023, 22.1, <direct SQL statement>, General Rules, 2.c and 6.b.ii.1.B
fn test_direct_explain_transaction() ! {
	mut db := open(':memory:')!
	db.direct('CREATE TABLE t (x INT);', autocommit: true)!

	db.direct('SET TRANSACTION READ ONLY;')!
	db.direct('EXPLAIN SELECT * FROM t;')!
	assert db.direct_query_transaction && db.next_transaction == none
	db.direct('ROLLBACK;')!
	assert !db.is_active()

	db.direct('SET TRANSACTION READ ONLY;')!
	db.direct('EXPLAIN SELECT * FROM t;', autocommit: true)!
	assert !db.is_active() && db.next_transaction != none
	db.direct('INSERT INTO t (x) VALUES (1);', autocommit: true) or {
		assert sqlstate_from_int(err.code()) == '25006'
		return
	}
	assert false
}

// Only the C tests of libvsql call c_arm_fault.
fn test_c_arm_fault() {
	assert c_arm_fault(c'wal_write', 2) == 0
	assert fault_points.armed['wal_write'] == 2
	assert c_arm_fault(c'nothing', 1) == 1
	disarm_faults()
}

// agent_sqlstate gives the SQLSTATE of the error of a statement, or '' if the
// statement has no error.
fn agent_sqlstate(mut a Agent, stmt string) string {
	a.direct(stmt) or { return sqlstate_from_int(err.code()) }
	return ''
}

fn test_agent() {
	// The first statement that is not a connection statement makes the
	// default SQL-connection. It attaches the other files as catalogs, and an
	// error when it attaches a file gives 08001.
	mut a := new_agent(':memory:', catalogs: [':memory:'])
	assert agent_sqlstate(mut a, 'VALUES 1;') == '08001'
	a = new_agent(':memory:')
	assert !a.in_transaction()
	for stmt in [';', '"";', 'VALUES;'] {
		assert agent_sqlstate(mut a, stmt) == '42601', stmt
	}
	a.direct('CREATE TABLE t (x INT);')!
	assert a.in_transaction()

	// You cannot disconnect an SQL-connection that has an active
	// SQL-transaction.
	assert agent_sqlstate(mut a, 'DISCONNECT CURRENT;') == '25001'
	a.direct('COMMIT;')!

	// A connection name must be an identifier. If there is no connection name,
	// the SQL-server name is the connection name.
	for name, code in {
		'':        '2E000'
		'x y':     '2E000'
		'x;':      '2E000'
		'1':       '2E000'
		'(':       '2E000'
		'"x':      '2E000'
		'DEFAULT': '2E000'
		'SELECT':  '2E000'
		'name':    ''
		' c ':     ''
		'"c"':     ''
		'C':       '08002'
	} {
		assert agent_sqlstate(mut a, "CONNECT TO ':memory:' AS '${name}';") == code, name
	}
	assert agent_sqlstate(mut a, "CONNECT TO ':memory:';") == '2E000'
	assert agent_sqlstate(mut a, "CONNECT TO ':memory:' USER 'bob';") == '2E000'
	assert agent_sqlstate(mut a, "CONNECT TO '/does/not/exist.vsql' AS 'd';") == '08001'
	assert agent_sqlstate(mut a, "CONNECT TO ':memory:' AS 'u' USER 'a b';") == '28000'
	assert agent_sqlstate(mut a, "CONNECT TO ':memory:' AS 'u' USER 'SELECT';") == '28000'
	assert agent_sqlstate(mut a, "CONNECT TO ':memory:' AS 'u' USER 'bob';") == ''
	assert agent_sqlstate(mut a, 'CONNECT TO :x;') == '42601'
	assert agent_sqlstate(mut a, 'CONNECT TO DEFAULT;') == '08002'

	// The connection is a different SQL-server. The SQL-transaction that the
	// query started is still active.
	assert agent_sqlstate(mut a, 'SELECT * FROM t;') == '42P01'
	a.direct('ROLLBACK;')!
	a.direct('SET CONNECTION DEFAULT;')!
	assert a.direct('SELECT * FROM t;')!.rows.len == 0
	assert a.warnings.map(sqlstate_from_int(it.code())) == ['02000']
	a.direct('ROLLBACK;')!
	assert agent_sqlstate(mut a, "SET CONNECTION 'nope';") == '08003'

	// You cannot prepare a connection statement.
	mut conn := a.current
	conn.query('CONNECT TO DEFAULT') or { assert sqlstate_from_int(err.code()) == '42601' }

	// After a connection statement, there is no implicit connection.
	a.direct('DISCONNECT DEFAULT;')!
	assert agent_sqlstate(mut a, 'SET CONNECTION DEFAULT;') == '08003'
	assert agent_sqlstate(mut a, 'DISCONNECT CURRENT;') == '08003'
	assert agent_sqlstate(mut a, 'VALUES 1;') == '08003'
	a.direct("SET CONNECTION 'Name';")!
	a.direct('DISCONNECT CURRENT;')!
	assert agent_sqlstate(mut a, "DISCONNECT 'name';") == '08003'
	a.direct('CONNECT TO DEFAULT;')!
	a.direct('DISCONNECT ALL;')!
	assert a.all_connections().len == 0

	// The end of the SQL-session commits, or rolls back.
	a.direct('CONNECT TO DEFAULT;')!
	a.direct('CREATE TABLE t (x INT);')!
	assert a.in_transaction()
	a.close(true)!
	assert !a.in_transaction() && a.all_connections().len == 0
	a.connect_default()!
	a.connect_default()!
	a.close(false)!
}

// The reserved words are sorted. The list does not include these words:
//
// - The non-reserved words, such as NAME.
// - The key words of vsql extensions, such as LIMIT and IF.
// - The names of the operator and literal tokens, and E.
// - Names that are not key words, such as SUBQUERY and IF_WORD.
fn test_reserved_words() {
	words := reserved_words()
	assert 'SELECT' in words
	assert 'FROM' in words
	assert 'NAME' !in words
	assert 'E' !in words
	assert 'ABORT' !in words
	assert 'LIMIT' !in words
	assert 'IF' !in words
	assert 'SUBQUERY' !in words
	assert 'IF_WORD' !in words
	assert !words.any(it.starts_with('OPERATOR_') || it.starts_with('LITERAL_'))
	mut sorted := words.clone()
	sorted.sort()
	assert words == sorted
}

// all_keywords has all of the key words (reserved or not), sorted and without
// duplicates.
fn test_all_keywords() {
	words := all_keywords()
	assert 'SELECT' in words
	assert 'NAME' in words
	assert 'SCHEMA' in words
	assert 'VACUUM' in words
	assert 'LIMIT' in words
	assert reserved_words().all(it in words)
	assert extension_keywords().all(it in words)
	mut sorted := words.clone()
	sorted.sort()
	assert words == sorted
	for i in 1 .. words.len {
		assert words[i] != words[i - 1]
	}
}

fn test_function_docs() {
	docs := function_docs()
	names := docs.map(it.name)
	assert 'ABS' in names
	assert 'SUBSTRING' in names
	mut sorted := names.clone()
	sorted.sort()
	assert names == sorted
	assert docs.all(it.category != '' && it.short_description != '' && it.long_description != '')
}

// An extension key word can be an identifier, so it cannot also be a reserved
// word.
fn test_extension_keywords() {
	words := extension_keywords()
	assert 'LIMIT' in words
	assert !words.any(it in reserved_words())
	mut sorted := words.clone()
	sorted.sort()
	assert words == sorted
}

// A DEFAULT can have the maximum length of a VARCHAR. Then its text (with the
// quotes) is too long for the COLUMN_DEFAULT of the COLUMNS view, which shows
// TRUNCATED.
fn test_information_schema_truncated_column_default() {
	column := Column{
		name:          Identifier{
			sub_entity_name: 'X'
		}
		typ:           new_type('CHARACTER VARYING', max_character_length, 0)
		default_value: new_ref(DefaultOption(new_varchar_value('a'.repeat(max_character_length))))
		default_text:  "'" + 'a'.repeat(max_character_length) + "'"
	}

	assert column_default(column).string_value() == 'TRUNCATED'
}

// A CHECK_CLAUSE that is too long for the INFORMATION_SCHEMA is NULL.
fn test_information_schema_truncated_check_clause() {
	row := check_constraints_view_row('C', 'S', 'T_CHECK_1', 'a'.repeat(max_character_length + 1))

	assert row[3].is_null
}

// Two parts of SQL_IMPLEMENTATION_INFO that the SQL tests cannot show:
//
// - The DATA SOURCE NAME and SERVER NAME are the path of the database, which
//   is different for each SQL test.
// - The DBMS VERSION and BUILD VERSION of a release. A test build is not a
//   release.
fn test_sql_implementation_info() ! {
	mut db := open(':memory:')!
	defer {
		db.close()
	}
	mut names := []string{}
	for row in db.query("SELECT character_value FROM information_schema.sql_implementation_info WHERE implementation_info_id IN ('2', '13')")! {
		names << row.get_string('CHARACTER_VALUE')!
	}
	assert names == [':memory:', ':memory:']

	// DEFAULT TRANSACTION ISOLATION is the isolation_level of the connection.
	mut options := default_connection_options()
	options.isolation_level = .read_committed
	mut rc := open_database(':memory:', options)!
	defer {
		rc.close()
	}
	row := rc.query("SELECT integer_value, comments FROM information_schema.sql_implementation_info WHERE implementation_info_id = '26'")!.rows[0]
	assert row.get_int('INTEGER_VALUE')! == 2
	assert row.get_string('COMMENTS')! == '2: READ COMMITTED.'

	assert dbms_version('') == '00.00.0000'
	assert dbms_version('v1.2.3') == '01.02.0003'
	assert dbms_version('v12') == '12.00.0000'
	assert release_info('') == none
	assert release_info('v1.2.3')? == 'v1.2.3'
}

// Only vorm uses column_names, so this test calls it directly.
fn test_table_column_names() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE t (x INTEGER, y INTEGER GENERATED ALWAYS AS (x + 1))')!
	tables := db.catalog().schema_tables('PUBLIC')!

	assert tables.len == 1
	assert tables[0].column_names() == ['X', 'Y']
}

// get_f64 works only for DOUBLE PRECISION and REAL. A datetime is not stored as
// an f64, so get_f64 returns an error for it, not a meaningless number.
fn test_get_f64_of_datetime() ! {
	mut db := open(':memory:')!
	row := db.query("VALUES (CAST(1.5 AS DOUBLE PRECISION), DATE '2024-03-01', TIMESTAMP '2024-03-01 12:00:00')")!.rows[0]

	assert row.get_f64('COL1')! == 1.5
	for name in ['COL2', 'COL3'] {
		row.get_f64(name) or {
			assert err.msg().starts_with("cannot use get_f64('${name}') when type is ")
			continue
		}
		assert false, name
	}
}

// The INFORMATION_SCHEMA and the other virtual tables are in the catalog, so
// you can list them as you list the other schemas and tables.
fn test_catalog_virtual_tables() ! {
	mut db := open(':memory:')!
	db.create_virtual_table('CREATE VIRTUAL TABLE v (x INTEGER)', fn (mut t VirtualTable) ! {
		t.done()
	})!
	mut catalog := db.catalog()

	schemas := catalog.schemas()!
	assert schemas.filter(it.name == 'PUBLIC').map(it.is_virtual) == [false]
	assert schemas.filter(it.name == 'INFORMATION_SCHEMA').map(it.is_virtual) == [true]

	mut public_tables := catalog.schema_tables('PUBLIC')!.map('${it.name.entity_name} ${it.is_virtual}')
	public_tables.sort()
	assert public_tables == ['V true']
	assert catalog.schema_tables('INFORMATION_SCHEMA')!.any(it.name.entity_name == 'TABLES'
		&& it.is_virtual)
}

fn test_current_catalog_name() {
	mut db := open(':memory:')!
	assert db.current_catalog_name() == ':memory:'
}

// Only a dynamic parameter can give a NULL to these statements.
fn test_set_session_names_null() ! {
	mut db := open(':memory:')!
	params := {
		'?1': new_null_value(.is_varchar)
	}
	for sql_text, sqlstate in {
		'SET NAMES ?':     '2C000'
		'SET SCHEMA ?':    '3F000'
		'SET CATALOG ?':   '3D000'
		'SET COLLATION ?': '2H000'
	} {
		mut stmt := db.prepare(sql_text)!
		stmt.query(params) or {
			assert sqlstate_from_int(err.code()) == sqlstate
			continue
		}
		assert false, sql_text
	}
}

// A $n is the parameter ?n. Thus, the count is the largest n, and a $n that
// the statement does not use has no type.
fn test_prepared_stmt_numbered_parameters() {
	mut db := open(':memory:')!
	mut stmt := db.prepare('VALUES ROW(CAST($3 AS INTEGER), $3 + 1, CAST($1 AS VARCHAR(1)))')!
	assert stmt.dynamic_parameter_count() == 3
	assert stmt.dynamic_parameter_type(1)?.str() == 'CHARACTER VARYING(1)'
	assert stmt.dynamic_parameter_type(2) == none
	assert stmt.dynamic_parameter_type(3)?.str() == 'INTEGER'
	assert stmt.features() == ['B031', 'F641', 'F661', 'T051', 'V304-01']

	result := stmt.query({
		'?1': new_varchar_value('a')
		'?2': new_varchar_value('unused')
		'?3': new_integer_value(7)
	})!
	for row in result {
		assert row.get_string('COL1')! == '7'
		assert row.get_string('COL2')! == '8'
		assert row.get_string('COL3')! == 'a'
	}
}

fn test_prepared_stmt_dynamic_parameters() {
	mut db := open(':memory:')!
	mut stmt := db.prepare("VALUES ROW(CAST(? AS INTEGER), '?', CAST(? AS VARCHAR(1)))")!
	assert stmt.dynamic_parameter_count() == 2
	assert stmt.dynamic_parameter_type(1)?.str() == 'INTEGER'
	assert stmt.dynamic_parameter_type(2)?.str() == 'CHARACTER VARYING(1)'
	assert stmt.dynamic_parameter_type(3) == none

	// vsql casts each value to the type of its parameter.
	columns := stmt.columns({
		'?1': new_varchar_value('1')
		'?2': new_varchar_value('a')
	})!
	assert columns.map(it.typ.str()) == ['INTEGER', 'CHARACTER(1)', 'CHARACTER VARYING(1)']
	if _ := stmt.columns({
		'?1': new_varchar_value('x')
		'?2': new_varchar_value('a')
	})
	{
		assert false
	}

	// If parse cannot compile a statement (because the table does not exist
	// yet, which is an error for prepare), the statement does not know the
	// types of its parameters. Thus, the parameters have the types of their
	// values.
	mut insert := db.parse('INSERT INTO later (x) VALUES (?)')!
	assert insert.dynamic_parameter_type(1) == none
	db.query('CREATE TABLE later (x DOUBLE PRECISION)')!
	insert.query({
		'?1': new_integer_value(3)
	})!
	assert db.query('SELECT x FROM later')!.rows[0].get_f64('X')! == 3

	// Thus, a dynamic parameter that is the start position of a SUBSTRING must
	// only be a whole number (here, a DOUBLE PRECISION).
	mut substring := db.parse('SELECT SUBSTRING(s FROM ?) AS s FROM later2')!
	db.query('CREATE TABLE later2 (s VARCHAR(10))')!
	db.query("INSERT INTO later2 (s) VALUES ('hello')")!
	assert substring.query({
		'?1': new_double_precision_value(2)
	})!.rows[0].get_string('S')! == 'ello'

	// A statement that vsql prepares while a different statement runs keeps
	// the closures that find the types of its parameters.
	db.frame_active = true
	nested := db.prepare('VALUES CAST(? AS INTEGER)')!
	missing := db.parse('SELECT x FROM missing WHERE x = ?')!
	db.frame_active = false
	assert nested.dynamic_parameter_type(1)?.str() == 'INTEGER'
	assert missing.dynamic_parameter_type(1) == none

	// When vsql compiles a dynamic parameter to find its type, it does not use
	// the value. If it used the value, the value is the null value.
	assert parameter_result('', new_type('INTEGER', 0, 0)).eval(mut db, Row{}, map[string]Value{})!.is_null

	// A statement that does not return rows has no columns.
	mut create := db.prepare('CREATE TABLE t (x INT)')!
	assert create.columns({})!.len == 0

	mut explain := db.prepare('EXPLAIN VALUES 1')!
	assert explain.columns({})!.map(it.name.sub_entity_name) == ['STEP', 'DESCRIPTION']

	// The columns of a CALL are its OUT and INOUT parameters.
	db.query('CREATE TABLE t (x INT)')!
	db.query('CREATE PROCEDURE p(a INT, OUT b INT, INOUT c INT) READS SQL DATA SELECT x, x INTO b, c FROM t WHERE x = a')!
	mut call := db.prepare('CALL p(1, ?, ?)')!
	assert call.columns({})!.map(it.name.sub_entity_name) == ['B', 'C']
	db.query('DROP TABLE t CASCADE')!

	// SHOW CREATE returns one DEFINITION column.
	mut show_create := db.prepare('SHOW CREATE TABLE t')!
	assert show_create.columns({})!.map(it.name.sub_entity_name) == ['DEFINITION']

	// SHOW STORAGE returns a row for each object.
	mut show_storage := db.prepare('SHOW STORAGE')!
	assert show_storage.columns({})!.map(it.name.sub_entity_name) == ['OBJECT_NAME', 'OBJECT_TYPE',
		'ESTIMATED_ROWS', 'TOTAL_SIZE', 'UTILIZATION', 'RECLAIMABLE']
}

// A table or column that does not exist is an error when you prepare a
// statement (#651). vsql checks a schema statement only when it runs. Thus,
// you can use the table that it makes only in statements that you prepare
// after it runs.
fn test_prepare_resolves_names() ! {
	mut db := open(':memory:')!
	assert prepare_error(mut db, 'SELECT * FROM t') == '42P01 no such table: ":memory:".PUBLIC.T'
	assert prepare_error(mut db, 'INSERT INTO t (x) VALUES (1)') == '42P01 no such table: ":memory:".PUBLIC.T'
	assert prepare_error(mut db, 'SELECT * FROM nope.t') == '3F000 invalid schema name: NOPE'
	mut create := db.prepare('CREATE TABLE t (x INT)')!
	assert prepare_error(mut db, 'SELECT * FROM t') == '42P01 no such table: ":memory:".PUBLIC.T'
	create.query({})!

	// The table is empty, so these statements do not fail when they run.
	assert prepare_error(mut db, 'SELECT y FROM t') == '42703 no such column: ":memory:".PUBLIC.Y'
	assert prepare_error(mut db, 'INSERT INTO t (y) VALUES (?)') == '42703 no such column: Y'
	assert prepare_error(mut db, 'INSERT INTO t (x) SELECT y FROM t') == '42703 no such column: ":memory:".PUBLIC.Y'
	assert prepare_error(mut db, 'UPDATE t SET y = 1') == '42703 no such column: Y'
	assert prepare_error(mut db, 'UPDATE t SET x = y') == '42703 no such column: ":memory:".PUBLIC.Y'
	assert prepare_error(mut db, 'UPDATE t AS u SET x = t.x') == '42703 no such column: ":memory:".PUBLIC.T.X'
	assert prepare_error(mut db, 'DELETE FROM t WHERE y = 1') == '42703 no such column: ":memory:".PUBLIC.Y'
	assert prepare_error(mut db, 'DECLARE c CURSOR FOR SELECT y FROM t') == '42703 no such column: ":memory:".PUBLIC.Y'
	assert prepare_error(mut db, 'SELECT * FROM t AS a, t AS b WHERE x = 1') == '42702 ambiguous column: X'
	assert prepare_error(mut db, 'UPDATE t SET y = 1 WHERE CURRENT OF c') == '42703 no such column: Y'
	assert prepare_error(mut db, 'UPDATE t AS u SET x = u.x + ?') == ''
	assert prepare_error(mut db, 'UPDATE t SET x = DEFAULT') == ''
	assert prepare_error(mut db, 'DROP TABLE nope') == ''

	// The value of a "?" is not known when you prepare the statement. Thus, an
	// error that the value causes can occur only when the statement runs.
	mut stmt := db.prepare('SELECT ABS(CAST(? AS INTEGER)) AS y FROM t')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	assert stmt.query({
		'?1': new_integer_value(-2)
	})!.rows[0].get_int('Y')! == 2

	// vsql resolves the names again each time that the statement runs.
	db.query('DROP TABLE t')!
	mut failed := false
	stmt.query({
		'?1': new_integer_value(-2)
	}) or {
		failed = true
		assert err.msg() == 'no such table: ":memory:".PUBLIC.T'
	}
	assert failed
	db.query('CREATE TABLE t (x INT)')!
	assert stmt.query({
		'?1': new_integer_value(-2)
	})!.rows.len == 0
}

fn prepare_error(mut db Connection, sql_stmt string) string {
	db.prepare(sql_stmt) or { return '${sqlstate_from_int(err.code())} ${err.msg()}' }

	return ''
}

fn test_command_function() {
	mut db := open(':memory:')!
	for sql, want in {
		'ALTER DOMAIN d DROP DEFAULT':               'ALTER DOMAIN 3'
		'ALTER SEQUENCE s RESTART':                  'ALTER SEQUENCE 134'
		'ALTER TABLE t ADD COLUMN y INT':            'ALTER TABLE 4'
		'COMMIT':                                    'COMMIT WORK 11'
		'DELETE FROM t':                             'DELETE WHERE 19'
		'DROP SCHEMA s RESTRICT':                    'DROP SCHEMA 31'
		'DROP SEQUENCE s':                           'DROP SEQUENCE 135'
		'DROP TABLE t':                              'DROP TABLE 32'
		'INSERT INTO t (x) VALUES (1)':              'INSERT 50'
		'VALUES 1':                                  'SELECT CURSOR 85'
		'ROLLBACK':                                  'ROLLBACK WORK 62'
		'CREATE SCHEMA s':                           'CREATE SCHEMA 64'
		'CREATE SEQUENCE s':                         'CREATE SEQUENCE 133'
		'CREATE INDEX i ON t (x)':                   'CREATE INDEX -3'
		'COMMENT ON TABLE t IS NULL':                'COMMENT -10'
		'DROP INDEX i':                              'DROP INDEX -4'
		"SET CATALOG 'c'":                           'SET CATALOG 66'
		'SET CONSTRAINTS ALL DEFERRED':              'SET CONSTRAINT 68'
		"SET SCHEMA 's'":                            'SET SCHEMA 74'
		'SET TIME ZONE LOCAL':                       'SET TIME ZONE 71'
		'START TRANSACTION':                         'START TRANSACTION 111'
		'CREATE TABLE t (x INT)':                    'CREATE TABLE 77'
		'CREATE TYPE t AS INT':                      'CREATE TYPE 83'
		'DROP TYPE t':                               'DROP TYPE 35'
		'UPDATE t SET x = 1':                        'UPDATE WHERE 82'
		'CREATE CAST (INT AS CLOB) WITH FUNCTION f': 'CREATE CAST 52'
		'DROP CAST (INT AS CLOB)':                   'DROP CAST 78'
		'EXPLAIN VALUES 1':                          'EXPLAIN -1'
		'CALL p(1)':                                 'CALL 7'
		'CLOSE c':                                   'CLOSE CURSOR 9'
		'DECLARE c CURSOR FOR VALUES 1':             'DECLARE CURSOR -2'
		'DELETE FROM t WHERE CURRENT OF c':          'DELETE CURSOR 18'
		'FETCH c':                                   'FETCH 45'
		'OPEN c':                                    'OPEN 53'
		'UPDATE t SET x = 1 WHERE CURRENT OF c':     'UPDATE CURSOR 81'
		'DELETE FROM t u WHERE CURRENT OF c':        'DELETE CURSOR 18'
		'UPDATE t u SET x=1 WHERE CURRENT OF c':     'UPDATE CURSOR 81'
	} {
		stmt := db.parse(sql)!
		name, code := stmt.command_function()
		assert '${name} ${code}' == want, sql
	}
}

fn test_positioned_cursor() {
	mut db := open(':memory:')!
	for sql, want in {
		'DELETE FROM t':                             ''
		'DELETE FROM t WHERE CURRENT OF c':          'C'
		'UPDATE t SET x = 1 WHERE CURRENT OF "c 1"': 'c 1'
	} {
		stmt := db.parse(sql)!
		assert stmt.positioned_cursor() == want, sql
	}
}

fn test_features_of_routine_invocation() ! {
	mut db := open(':memory:')!
	db.create_function('CREATE FUNCTION twice(float) RETURNS float LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_double_precision_value(a[0].f64_value() * 2)
	})!

	assert db.prepare('VALUES twice(1)')!.features() == ['F641', 'F661']
	assert db.prepare('VALUES twice(?)')!.features() == ['B031', 'B033', 'F641', 'F661']
}

// A function that create_function registers is a routine of the VSQL schema
// (see tests/std_11_5_49_routines.sql). It is NO SQL and not deterministic,
// and vsql calls it also when an argument is NULL (IS_NULL_CALL is NO).
fn test_registered_function_is_routine() ! {
	mut db := open(':memory:')!
	db.create_function('CREATE FUNCTION twice(float) RETURNS float LANGUAGE C NO SQL EXTERNAL', fn (_ FunctionContext, a []Value) !Value {
		return new_double_precision_value(a[0].f64_value() * 2)
	})!

	row := db.query("SELECT specific_name, is_deterministic, sql_data_access, is_null_call FROM information_schema.routines WHERE routine_name = 'TWICE'")!.rows[0]
	assert row.get_string('SPECIFIC_NAME')! == 'TWICE_1'
	assert row.get_string('IS_DETERMINISTIC')! == 'NO'
	assert row.get_string('SQL_DATA_ACCESS')! == 'NO SQL'
	assert row.get_string('IS_NULL_CALL')! == 'NO'

	param := db.query("SELECT data_type FROM information_schema.parameters WHERE specific_name = 'TWICE_1'")!.rows[0]
	assert param.get_string('DATA_TYPE')! == 'DOUBLE PRECISION'

	assert db.query('VALUES VSQL.twice(3)')!.rows[0].get_string('COL1')! == '6e0'
}

// If vsql cannot read the catalog, it does not flag a rule that needs the
// catalog, and this is not an error (see
// tests/std_1_9_6_flagging_name_resolution.sql).
fn test_features_without_catalog() ! {
	dir := os.join_path(os.temp_dir(), 'vsql-features-${os.getpid()}')
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}

	mut db := open(os.join_path(dir, 'test.vsql'))!
	db.query('CREATE TABLE t (x INT NOT NULL)')!
	stmt := db.prepare('DELETE FROM t WHERE x IN (SELECT x FROM t)')!
	assert stmt.features() == ['F781']

	arm_fault('open', 1)!
	defer {
		disarm_faults()
	}
	assert stmt.features() == []
}

// A prepared statement has a new statement timestamp each time that it runs.
//
// ISO/IEC 9075-2:2023, 9.17, Executing an <SQL procedure statement>, General Rules, 5
fn test_prepared_statement_timestamp() ! {
	mut db := open(':memory:')!
	mut ticking := &SQLTestTickingClock{}
	db.now = ticking.now
	mut stmt := db.prepare('VALUES ROW(LOCALTIME, LOCALTIME)')!
	for want in ['14:05:03', '14:05:04'] {
		row := stmt.query(map[string]Value{})!.rows[0]
		assert row.get_string('COL1')! == want
		assert row.get_string('COL2')! == want
	}
}

// A connection keeps each statement that it parses (up to
// statement_cache_size of them), so it does not parse the same text again. A
// statement that runs again and again stays in the cache when many other
// statements run only once.
fn test_statement_cache() ! {
	mut db := open(':memory:')!
	db.query('VALUES 0')!
	for i in 1 .. statement_cache_size * 3 {
		db.query('VALUES ${i}')!
		db.query('VALUES 0')!
	}
	assert db.statement_cache.slots.len == statement_cache_size
	assert db.statement_cache.slot_of.len == statement_cache_size
	assert 'VALUES 0' in db.statement_cache.slot_of
	assert 'VALUES 1' !in db.statement_cache.slot_of
	assert 'VALUES ${statement_cache_size * 3 - 1}' in db.statement_cache.slot_of

	// The cache does not keep a statement that is too long.
	long := 'VALUES 0' + ' '.repeat(statement_cache_max_length)
	assert db.query(long)!.rows[0].get_int('COL1')! == 0
	assert long !in db.statement_cache.slot_of
}

fn test_cast() {
	mut db := open(':memory:')!
	assert db.cast(new_varchar_value('12'), new_type('INTEGER', 0, 0))!.int_value() == 12
	assert db.cast(new_null_value(.is_integer), new_type('DATE', 0, 0))!.is_null
	assert db.cast(new_varchar_value('2026-10-26'), new_type('DATE', 0, 0))!.str() == '2026-10-26'
	assert db.cast(new_varchar_value('abc'), new_type('CHARACTER VARYING', 2, 0))!.str() == 'ab'
	assert db.cast(new_varchar_value('true'), new_type('BOOLEAN', 0, 0))!.bool_value() == .is_true
	assert db.cast(new_boolean_value(true), new_type('CHARACTER VARYING', 10, 0))!.str() == 'TRUE'

	// A cast of a TIME to a TIMESTAMP uses the current date. The cast reads
	// the clock each time (it does not use the date of the last statement).
	db.now = sql_test_now
	db.query('VALUES 1')!
	db.now = fn () (time.Time, i16) {
		now, offset := sql_test_now()
		return now.add_days(1), offset
	}
	t := new_time_value('10:00:00')!
	assert db.cast(t, new_type('TIMESTAMP WITHOUT TIME ZONE', 0, 0))!.str() == '2022-07-05T10:00:00'
	assert db.store_assignment(t, new_type('TIMESTAMP WITHOUT TIME ZONE', 0, 0))!.str() == '2022-07-05T10:00:00'
	db.cast(new_varchar_value('a'), new_type('CHARACTER VARYING', max_character_length + 1,
		0)) or {
		assert err.code() != 0
		return
	}
	assert false
}

fn test_version() {
	// The tests do not run on a release build, and do not get the version from
	// git.
	assert build_version() == ''
	assert build_commit() == ''
	assert build_v_version().starts_with('0.')
	assert !build_v_version().contains(' ')
	assert build_v_commit() != ''
	assert build_date().len == 10
	assert build_c_compiler() != ''
	assert release_value('v0.34.0', 'v0.33.0-1-g1a2b3c4') == 'v0.34.0'
	assert release_value('MISSING_VERSION', 'v0.33.0-1-g1a2b3c4') == 'v0.33.0-1-g1a2b3c4'
}

// A result column is unnamed when the query does not give it a name (it has a
// name such as COL1).
fn test_column_unnamed() {
	mut db := open(':memory:')!
	result := db.query('SELECT x, x + 1, x + 2 AS y FROM (VALUES 1) AS t (x)')!
	assert result.columns.map(it.unnamed) == [false, true, false]

	values := db.query('VALUES ROW(1, 2)')!
	assert values.columns.map(it.unnamed) == [true, true]
}

// vsql knows the primary key or preferred candidate key of a result
// (Column.key_type) only for a query of one base table that is not grouped.
fn test_column_key_type() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE t (a INT, b INT NOT NULL, c INT NOT NULL, d INT, e INT NOT NULL, PRIMARY KEY (d, a), UNIQUE (b, c), UNIQUE (c), UNIQUE (e), UNIQUE (a), UNIQUE (b) DEFERRABLE)')!
	db.query('CREATE TABLE u (x INT NOT NULL, y INT NOT NULL, z INT NOT NULL, UNIQUE (y, z), UNIQUE (x, z))')!
	db.query('CREATE TABLE v (x INT NOT NULL, y INT NOT NULL, UNIQUE (x), UNIQUE (y))')!
	db.query('CREATE TABLE w (x INT NOT NULL, y INT NOT NULL, UNIQUE (y), UNIQUE (x))')!
	db.query('CREATE TABLE n (x INT)')!
	db.query('CREATE TABLE s (x INT NOT NULL, y INT NOT NULL, UNIQUE (y), UNIQUE (x, y))')!
	for sql, want in {
		'SELECT * FROM t':                                   [1, 0, 0, 1, 0]
		'SELECT d, a, d, a FROM t WHERE a > 0 ORDER BY b':   [1, 1, 0, 0]
		'SELECT DISTINCT t.* FROM t FETCH FIRST 1 ROW ONLY': [1, 0, 0, 1, 0]
		'SELECT x.d, a + 0, x.a AS z FROM t AS x':           [1, 0, 1]
		'SELECT q, p FROM t AS x (p, b, c, q, e)':           [1, 1]
		'SELECT a, b, c, e FROM t':                          [2, 0, 0, 0]
		'SELECT b, c FROM t':                                [0, 2]
		'SELECT e, b FROM t':                                [2, 0]
		'SELECT b, a, d FROM t AS d':                        [0, 1, 1]
		'SELECT z, y, x FROM u':                             [2, 2, 0]
		'SELECT y, x FROM v':                                [2, 0]
		'SELECT y, x FROM w':                                [2, 0]
		'SELECT x, y FROM s':                                [0, 2]
		'SELECT x FROM n':                                   [0]
		'SELECT d, a FROM t GROUP BY d, a':                  [0, 0]
		'SELECT COUNT(*) FROM t':                            [0]
		'SELECT * FROM t AS x JOIN n ON TRUE':               [0, 0, 0, 0, 0, 0]
		'SELECT * FROM (SELECT * FROM t) AS x':              [0, 0, 0, 0, 0]
		'SELECT 1':                                          [0]
		'VALUES 1':                                          [0]
		'SELECT d, a FROM t UNION SELECT d, a FROM t':       [0, 0]
	} {
		mut stmt := db.prepare(sql)!
		assert stmt.columns(map[string]Value{})!.map(it.key_type) == want, sql
	}

	// A table of the INFORMATION_SCHEMA is a view, which has no known keys.
	mut tables := db.query('SELECT * FROM information_schema.table_constraints')!
	assert tables.columns.all(it.key_type == 0)

	// A reference to a column of the outer query is not a counterpart.
	result := db.query('SELECT (SELECT t.d FROM t AS x) FROM t')!
	assert result.columns.map(it.key_type) == [0]
}

// vsql checks a positioned UPDATE that you prepare, as it checks all other
// positioned UPDATEs. PreparedStmt.open_cursor opens a dynamic cursor (for the
// SQL/CLI and a module). If such a cursor has no <updatability clause> and is
// ordered, it is not updatable. An UPDATE through a cursor cannot set a sort
// key column.
fn test_positioned_update_of_sort_key() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE t (x INTEGER, y INTEGER)')!
	db.query('INSERT INTO t (x, y) VALUES (1, 2)')!
	db.query('START TRANSACTION')!

	db.query('DECLARE c CURSOR FOR SELECT x, y FROM t ORDER BY x FOR UPDATE')!
	db.query('OPEN c')!
	db.query('FETCH NEXT FROM c')!
	mut update_x := db.prepare('UPDATE t SET x = 5 WHERE CURRENT OF c')!
	mut failed := false
	update_x.query({}) or {
		failed = true
		assert err.code() == sqlstate_to_int('42601')
	}
	assert failed
	mut update_y := db.prepare('UPDATE t SET y = 5 WHERE CURRENT OF c')!
	assert update_y.query({})!.msg == 'UPDATE 1'

	mut stmt := db.prepare('SELECT x, y FROM t ORDER BY x')!
	stmt.open_cursor('D', false, {})!
	db.position_cursor('D', 0)!
	failed = false
	db.query('UPDATE t SET x = 5 WHERE CURRENT OF d') or {
		failed = true
		assert err.code() == sqlstate_to_int('34000')
	}
	assert failed
}

// conflicting_cursor gives the cursor of the warning "cursor operation
// conflict". The SQL/CLI can position the cursor again on a row that it
// deleted, but it cannot change that row.
fn test_cursor_operation_conflict() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE t (x INTEGER)')!
	db.query('INSERT INTO t (x) VALUES (1), (2)')!
	db.query('START TRANSACTION')!

	mut stmt := db.prepare('SELECT x FROM t')!
	stmt.open_cursor('C', false, {})!
	db.position_cursor('C', 0)!
	db.query('DELETE FROM t WHERE CURRENT OF c')!
	db.position_cursor('C', 0)!
	db.query('DELETE FROM t WHERE CURRENT OF c') or {
		assert err.code() == sqlstate_to_int('24000')
		assert conflicting_cursor(err) == none
	}

	db.position_cursor('C', 1)!
	db.query('DELETE FROM t WHERE x = 2')!
	db.clear_warnings()
	db.query('DELETE FROM t WHERE CURRENT OF c')!
	assert conflicting_cursor(db.warnings[0])? == 'C'
}

// position_cursor sets the position of a cursor that PreparedStmt.open_cursor
// opened (for the SQL/CLI). Then a positioned DELETE can change its current
// row.
fn test_open_cursor() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE t (x INTEGER)')!
	db.query('INSERT INTO t (x) VALUES (1), (2), (0)')!
	db.query('START TRANSACTION')!

	mut stmt := db.prepare('SELECT x FROM t WHERE x > ?')!
	result := stmt.open_cursor('C', false, {
		'?1': new_integer_value(1)
	})!
	assert result.rows.map(it.get('X')!.int_value()) == [2]

	db.position_cursor('C', 1)!
	db.query('DELETE FROM t WHERE CURRENT OF c') or {
		assert err.code() == sqlstate_to_int('24000')
	}
	db.position_cursor('C', 0)!
	assert db.query('DELETE FROM t WHERE CURRENT OF c')!.msg == 'DELETE 1'

	// You cannot use the name again until you remove the cursor.
	stmt.open_cursor('C', false, {
		'?1': new_integer_value(1)
	}) or { assert err.code() == sqlstate_to_int('42P03') }
	db.remove_cursor('C')
	db.position_cursor('C', 0) or { assert err.code() == sqlstate_to_int('34000') }

	// If a cursor does not open, it is not declared.
	mut divide := db.prepare('SELECT 1 / x FROM t')!
	divide.open_cursor('C', false, {}) or { assert err.code() == sqlstate_to_int('22012') }
	mut all := db.prepare('SELECT x FROM t')!
	assert all.open_cursor('C', false, {})!.rows.len == 2

	// Outside of a transaction, the cursor closes when the statement ends,
	// unless it is a holdable cursor.
	db.query('COMMIT')!
	stmt.open_cursor('D', false, {
		'?1': new_integer_value(0)
	}) or { assert err.code() == sqlstate_to_int('24000') }
	assert all.open_cursor('D', true, {})!.rows.len == 2
}

// A query that PreparedStmt.open_cursor opens can have an
// <updatability clause>. Without a cursor, it is a syntax error.
fn test_open_cursor_updatability() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE t (x INTEGER, y INTEGER)')!
	db.query('INSERT INTO t (x, y) VALUES (1, 2)')!
	db.query('START TRANSACTION')!

	// A cursor that is FOR READ ONLY is not updatable, even if the query is
	// updatable.
	mut read_only := db.prepare('SELECT x, y FROM t FOR READ ONLY')!
	read_only.open_cursor('R', false, {})!
	db.position_cursor('R', 0)!
	mut failed := false
	db.query('DELETE FROM t WHERE CURRENT OF r') or {
		failed = true
		assert err.code() == sqlstate_to_int('34000')
	}
	assert failed

	// FOR UPDATE OF lets an UPDATE set only the columns in the list.
	mut update_y := db.prepare('SELECT x, y FROM t FOR UPDATE OF y')!
	update_y.open_cursor('U', false, {})!
	db.position_cursor('U', 0)!
	failed = false
	db.query('UPDATE t SET x = 5 WHERE CURRENT OF u') or {
		failed = true
		assert err.code() == sqlstate_to_int('42601')
	}
	assert failed
	assert db.query('UPDATE t SET y = 5 WHERE CURRENT OF u')!.msg == 'UPDATE 1'

	// FOR UPDATE makes an ordered query updatable (F833), but the query must
	// be simply updatable.
	mut ordered := db.prepare('SELECT x, y FROM t ORDER BY x FOR UPDATE')!
	ordered.open_cursor('O', false, {})!
	db.position_cursor('O', 0)!
	assert db.query('DELETE FROM t WHERE CURRENT OF o')!.msg == 'DELETE 1'
	mut grouped := db.prepare('SELECT x FROM t GROUP BY x FOR UPDATE')!
	failed = false
	grouped.open_cursor('G', false, {}) or {
		failed = true
		assert err.code() == sqlstate_to_int('42601')
	}
	assert failed

	for sql in ['SELECT x FROM t FOR READ ONLY', 'SELECT x FROM t FOR UPDATE'] {
		failed = false
		db.query(sql) or {
			failed = true
			assert err.msg() == 'syntax error: FOR READ ONLY and FOR UPDATE can only be used for a cursor'
		}
		assert failed
		failed = false
		db.direct(sql + ';') or {
			failed = true
			assert err.code() == sqlstate_to_int('42601')
		}
		assert failed
		failed = false
		direct_features(sql + ';') or {
			failed = true
			assert err.code() == sqlstate_to_int('42601')
		}
		assert failed
	}
}

// A closed cursor (of the SQL/CLI) is still declared until you remove it. A
// positioned DELETE then gives an invalid cursor state (24000), not an invalid
// cursor name (34000).
fn test_close_cursor() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE t (x INTEGER)')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	db.query('START TRANSACTION')!

	mut stmt := db.prepare('SELECT x FROM t')!
	stmt.open_cursor('C', false, {})!
	db.position_cursor('C', 0)!
	db.close_cursor('C')
	mut failed := false
	db.query('DELETE FROM t WHERE CURRENT OF c') or {
		failed = true
		assert err.code() == sqlstate_to_int('24000')
	}
	assert failed

	db.remove_cursor('C')
	db.close_cursor('C')
	failed = false
	db.query('DELETE FROM t WHERE CURRENT OF c') or {
		failed = true
		assert err.code() == sqlstate_to_int('34000')
	}
	assert failed
}

// constraint_violated gives the constraint that a statement violated.
fn constraint_violated(mut db Connection, stmt string) string {
	db.query(stmt) or {
		c := violated_constraint(err) or { return 'none' }
		return '${c.catalog_name}.${c.schema_name}.${c.entity_name}'
	}
	return 'ok'
}

fn test_violated_constraint() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE p (id INT PRIMARY KEY, x INT NOT NULL CONSTRAINT x_positive CHECK (x > 0))')!
	db.query('CREATE TABLE c (id INT CONSTRAINT fk REFERENCES p (id), y INT CONSTRAINT y_positive CHECK (y > 0) DEFERRABLE INITIALLY DEFERRED)')!
	db.query('INSERT INTO p (id, x) VALUES (1, 1)')!
	assert constraint_violated(mut db, 'INSERT INTO p (id, x) VALUES (2, NULL)') == ':memory:.PUBLIC.P_NOT_NULL_2'
	assert constraint_violated(mut db, 'INSERT INTO c (id, y) VALUES (2, 1)') == ':memory:.PUBLIC.FK'
	assert constraint_violated(mut db, 'INSERT INTO p (id, x) VALUES (1, 1)') == ':memory:.PUBLIC.P_PRIMARY_KEY'
	assert constraint_violated(mut db, 'INSERT INTO p (id, x) VALUES (2, 0)') == ':memory:.PUBLIC.X_POSITIVE'
	db.query('CREATE TABLE r (id INT CONSTRAINT rk REFERENCES p (id) ON DELETE RESTRICT)')!
	db.query('INSERT INTO r (id) VALUES (1)')!
	assert constraint_violated(mut db, 'DELETE FROM p') == ':memory:.PUBLIC.RK'
	db.query('START TRANSACTION')!
	db.query('INSERT INTO c (id, y) VALUES (1, 0)')!
	assert constraint_violated(mut db, 'COMMIT') == ':memory:.PUBLIC.Y_POSITIVE'
	assert constraint_violated(mut db, 'SELECT * FROM q') == 'none'
}

// table_of_condition gives the table (and column) that the condition of a
// statement identifies.
fn table_of_condition(mut db Connection, stmt string) string {
	db.query(stmt) or {
		t := condition_table(err) or { return 'none' }
		return '${t.catalog_name}.${t.schema_name}.${t.entity_name}.${t.sub_entity_name}'
	}
	return 'ok'
}

// condition_table gives the table that contains a violated constraint, and
// the table (and column) that caused a syntax error or access rule
// violation.
fn test_condition_table() ! {
	mut db := open(':memory:')!
	db.query('CREATE SCHEMA s')!
	db.query('CREATE TABLE s.p (id INT PRIMARY KEY, x INT NOT NULL CONSTRAINT x_positive CHECK (x > 0), u INT UNIQUE)')!
	db.query('CREATE TABLE c (id INT CONSTRAINT fk REFERENCES s.p (id), y INT CONSTRAINT y_positive CHECK (y > 0) DEFERRABLE INITIALLY DEFERRED)')!
	db.query('CREATE UNIQUE INDEX ci ON c (id)')!
	db.query('INSERT INTO s.p (id, x, u) VALUES (1, 1, 1)')!
	db.query('INSERT INTO c (id, y) VALUES (1, 1)')!

	// An integrity constraint violation identifies the table that contains the
	// constraint (or the UNIQUE index).
	assert table_of_condition(mut db, 'INSERT INTO s.p (id, x) VALUES (2, NULL)') == ':memory:.S.P.'
	assert table_of_condition(mut db, 'INSERT INTO c (id, y) VALUES (2, 1)') == ':memory:.PUBLIC.C.'
	assert table_of_condition(mut db, 'INSERT INTO s.p (id, x) VALUES (1, 1)') == ':memory:.S.P.'
	assert table_of_condition(mut db, 'INSERT INTO s.p (id, x, u) VALUES (2, 1, 1)') == ':memory:.S.P.'
	assert table_of_condition(mut db, 'INSERT INTO s.p (id, x) VALUES (2, 0)') == ':memory:.S.P.'
	assert table_of_condition(mut db, 'INSERT INTO c (id, y) VALUES (1, 1)') == ':memory:.PUBLIC.C.'
	db.query('CREATE TABLE r (id INT REFERENCES s.p (u) ON UPDATE RESTRICT)')!
	db.query('INSERT INTO r (id) VALUES (1)')!
	assert table_of_condition(mut db, 'UPDATE s.p SET u = 2') == ':memory:.PUBLIC.R.'
	db.query('START TRANSACTION')!
	db.query('INSERT INTO c (id, y) VALUES (NULL, 0)')!
	assert table_of_condition(mut db, 'COMMIT') == ':memory:.PUBLIC.C.'

	// No such table.
	assert table_of_condition(mut db, 'SELECT * FROM q') == ':memory:.PUBLIC.Q.'
	assert table_of_condition(mut db, 'DELETE FROM s.q') == ':memory:.S.Q.'
	assert table_of_condition(mut db, 'SELECT q.* FROM c') == ':memory:.PUBLIC.Q.'
	assert table_of_condition(mut db, 'UPDATE c SET y = q.y') == ':memory:.PUBLIC.Q.'

	// No such column identifies a table only if vsql looked for the column in
	// one table.
	assert table_of_condition(mut db, 'INSERT INTO s.p (id, z) VALUES (3, 1)') == ':memory:.S.P.Z'
	assert table_of_condition(mut db, 'UPDATE c SET z = 1') == ':memory:.PUBLIC.C.Z'
	assert table_of_condition(mut db, 'SELECT c.z FROM s.p, c') == ':memory:.PUBLIC.C.Z'
	assert table_of_condition(mut db, 'SELECT z FROM c') == '...Z'
	assert table_of_condition(mut db, 'SELECT q.z FROM c') == '...Z'
	assert table_of_condition(mut db, 'SELECT d.z FROM (SELECT id FROM c) AS d') == '...Z'
	assert table_of_condition(mut db, 'SELECT * FROM c JOIN s.p USING (z)') == '...Z'
	assert table_of_condition(mut db, 'SELECT id FROM c GROUP BY z') == '...Z'

	// A duplicate table, or a syntax error in the definition of a table,
	// identifies the table that the statement defines (or changes).
	assert table_of_condition(mut db, 'CREATE TABLE s.p (x INT)') == ':memory:.S.P.'
	assert table_of_condition(mut db, 'CREATE TABLE u (a INT, a INT)') == ':memory:.PUBLIC.U.'
	assert table_of_condition(mut db, 'ALTER TABLE s.p ADD COLUMN x INT') == ':memory:.S.P.'
	assert table_of_condition(mut db, 'CREATE TABLE u (a INT, PRIMARY KEY (b))') == ':memory:.PUBLIC.U.B'

	// A with check option violation identifies the view.
	db.query('CREATE VIEW s.v AS SELECT * FROM p WHERE x > 5 WITH CHECK OPTION')!
	assert table_of_condition(mut db, 'INSERT INTO s.v (id, x) VALUES (5, 1)') == ':memory:.S.V.'

	// The other conditions do not identify a table.
	assert table_of_condition(mut db, 'CREATE UNIQUE INDEX ci ON c (y)') == 'none'
	assert table_of_condition(mut db, 'SELECT NEXT VALUE FOR q FROM c') == 'none'
	assert table_of_condition(mut db, 'VALUES NEXT VALUE FOR q') == 'none'
	assert table_of_condition(mut db, 'SELECT 1 / 0 FROM c') == 'none'
}

fn test_invalid_cursor() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE t (x INT)')!
	db.query('DECLARE c1 CURSOR FOR SELECT x FROM t')!

	mut name := ''
	db.query('FETCH NEXT FROM c1') or { name = invalid_cursor(err) or { 'none' } }
	assert name == 'C1'

	db.query('SELECT * FROM q') or { name = invalid_cursor(err) or { 'none' } }
	assert name == 'none'
}

// CREATE INDEX waits up to create_index_timeout for a transaction of another
// connection that has changes to the table, and then stops. All versions can
// change a new file until it has an index, which raises its Write Version.
fn test_create_index_waits() ! {
	path := os.join_path(os.temp_dir(), 'vsql-sql-test-index-${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm(session_path(path)) or {}
		os.rm(path + '.wal') or {}
	}

	mut options := default_connection_options()
	options.create_index_timeout = 30 * time.millisecond
	mut db1 := open_database(path, options)!
	defer {
		db1.close()
	}
	mut db2 := open_database(path, options)!
	defer {
		db2.close()
	}
	db1.query('CREATE TABLE t (a INT, b VARCHAR(10))')!
	mut file := os.open(path)!
	mut header := read_header(mut file)!
	file.close()
	assert header.read_version == 1 && header.write_version == 1 && header.index_id == 0

	// With a SERIALIZABLE transaction, CREATE INDEX waits for the transaction
	// to end (see Storage.prepare_commit), so this test uses READ COMMITTED.
	db2.query('START TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	db2.query('INSERT INTO t (a) VALUES (1)')!
	t := start_timer()
	if _ := db1.query('CREATE INDEX t_a ON t (a)') {
		assert false, 'created an index while another transaction has changes'
	} else {
		assert '${sqlstate_from_int(err.code())} ${err.msg()}' == '55P03 cannot create index T_A while another transaction has changes to T'
	}
	assert t.elapsed() >= 30 * time.millisecond
	db2.query('COMMIT')!

	db1.query('CREATE INDEX t_b ON t (b DESC, a)')!
	db1.query('CREATE INDEX t_a ON t (a)')!
	file = os.open(path)!
	header = read_header(mut file)!
	file.close()
	assert header.read_version == 1 && header.write_version == 2 && header.index_id == 2

	db1.query('CREATE TABLE s (x INT)')!
	db1.query('CREATE INDEX s_x ON s (x)')!
	assert db1.catalog().indexes('PUBLIC')!.map(it.str()) == [
		'CREATE INDEX "S_X" ON "PUBLIC"."S" ("X");',
		'CREATE INDEX "T_A" ON "PUBLIC"."T" ("A");',
		'CREATE INDEX "T_B" ON "PUBLIC"."T" ("B" DESC, "A");',
	]

	// When you drop the last index, the Write Version does not change.
	db1.query('DROP TABLE s RESTRICT')!
	db1.query('DROP INDEX t_a')!
	assert db1.catalog().indexes('NOSUCH')!.len == 0
	db1.query('DROP INDEX t_b')!
	file = os.open(path)!
	header = read_header(mut file)!
	file.close()
	assert header.write_version == 2
}

// A table with a column of a type from data_types_file_format_version raises
// the Read Version and the Write Version, because an older version cannot
// read its rows. A table without such a column does not, and a type that is
// only a different name for an older type (such as NCHAR) also does not.
fn test_data_types_raise_file_format_version() ! {
	path := os.join_path(os.temp_dir(), 'vsql-sql-test-data-types-${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm(session_path(path)) or {}
		os.rm(path + '.wal') or {}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (a INT, b NCHAR(2))')!
	db.close()
	mut file := os.open(path)!
	mut header := read_header(mut file)!
	file.close()
	assert header.read_version == 1 && header.write_version == 1

	db = open(path)!
	db.query('ALTER TABLE t ADD COLUMN c INTERVAL DAY')!
	db.query("INSERT INTO t (a, c) VALUES (1, INTERVAL '2' DAY)")!
	db.close()
	file = os.open(path)!
	header = read_header(mut file)!
	file.close()
	assert header.read_version == data_types_file_format_version
		&& header.write_version == data_types_file_format_version

	// The test reads the values from the file again.
	db = open(path)!
	defer {
		db.close()
	}
	result := db.query('SELECT c FROM t')!
	for row in result {
		assert row.get_string('C')! == '2'
	}
}

// CREATE CHARACTER SET raises only the Write Version. An older version cannot
// parse a table or view that uses the character set, so that raises the Read
// Version too. The character set can be in a column type, a CHECK, a DEFAULT
// or a view query.
fn test_character_set_raises_file_format_version() ! {
	for i, statements in [
		['CREATE TABLE t (a INT)', 'ALTER TABLE t ADD COLUMN b VARCHAR(3) CHARACTER SET public.latin'],
		["CREATE TABLE t (a VARCHAR(3) DEFAULT _public.latin'a')"],
		["CREATE VIEW v AS SELECT _public.latin'a' AS x FROM (VALUES 1) AS t (y)"],
	] {
		path := os.join_path(os.temp_dir(), 'vsql-sql-test-character-set-${i}-${os.getpid()}.vsql')
		defer {
			os.rm(path) or {}
			os.rm(session_path(path)) or {}
			os.rm(path + '.wal') or {}
		}

		mut db := open(path)!
		db.query('CREATE CHARACTER SET latin GET utf8')!
		db.query('CREATE TABLE u (a VARCHAR(3) CHARACTER SET sql_text)')!
		db.close()
		mut file := os.open(path)!
		mut header := read_header(mut file)!
		file.close()
		assert header.read_version == 1
			&& header.write_version == character_set_file_format_version

		// The first statement after the file opens uses the character set
		// (also when SET NAMES names it).
		db = open(path)!
		db.query("SET NAMES 'public.latin'")!
		db.close()
		db = open(path)!
		for statement in statements {
			db.query(statement)!
		}
		// The Read Version is already raised.
		db.query('CREATE TABLE w (a VARCHAR(3) CHARACTER SET public.latin)')!
		db.close()
		file = os.open(path)!
		header = read_header(mut file)!
		file.close()
		assert header.read_version == character_set_file_format_version
			&& header.write_version == character_set_file_format_version
	}
}

// A schema with a DEFAULT CHARACTER SET other than UTF8 raises the Write
// Version to 12, because versions 10 and 11 ignore the default. It raises the Read
// Version to 10, which is the first version that can parse it. UTF8 does not
// raise them. The default is read from the file again.
fn test_schema_character_set_raises_file_format_version() ! {
	path := os.join_path(os.temp_dir(), 'vsql-sql-test-schema-character-set-${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm(session_path(path)) or {}
		os.rm(path + '.wal') or {}
	}

	mut db := open(path)!
	db.query('CREATE SCHEMA s DEFAULT CHARACTER SET utf8')!
	db.close()
	mut file := os.open(path)!
	mut header := read_header(mut file)!
	file.close()
	assert header.read_version == 1 && header.write_version == 1

	db = open(path)!
	db.query('CREATE SCHEMA s2 DEFAULT CHARACTER SET sql_character')!
	db.close()
	file = os.open(path)!
	header = read_header(mut file)!
	file.close()
	assert header.read_version == character_set_file_format_version
		&& header.write_version == schema_character_set_file_format_version

	db = open(path)!
	db.query('CREATE TABLE s2.t (a VARCHAR(3))')!
	if _ := db.query("INSERT INTO s2.t (a) VALUES ('é')") {
		assert false
	}
	db.close()
}

// The first CREATE CAST raises only the Write Version, because an older vsql can
// read the file without the cast. The cast is there when the file is opened
// again.
fn test_cast_raises_write_version() ! {
	path := os.join_path(os.temp_dir(), 'vsql-sql-test-cast-${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm(session_path(path)) or {}
		os.rm(path + '.wal') or {}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	db.close()
	mut file := os.open(path)!
	mut header := read_header(mut file)!
	file.close()
	assert header.read_version == 1 && header.write_version == 1

	db = open(path)!
	db.query('CREATE CAST (CHARACTER VARYING AS INTEGER) WITH FUNCTION "CHAR_LENGTH"')!
	db.close()
	file = os.open(path)!
	header = read_header(mut file)!
	file.close()
	assert header.read_version == 1 && header.write_version == casts_file_format_version

	db = open(path)!
	defer {
		db.close()
	}
	result := db.query("VALUES CAST('abcd' AS INTEGER)")!
	assert result.rows.map(it.get_string('COL1')!) == ['4']
}

// The first view raises the Write Version, because an older version ignores
// the view (and can create a table with the same name). An older version can
// still read the file. The test reads the view from the file again.
fn test_view_raises_write_version() ! {
	path := os.join_path(os.temp_dir(), 'vsql-sql-test-view-${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm(session_path(path)) or {}
		os.rm(path + '.wal') or {}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1), (2)')!
	db.close()
	mut file := os.open(path)!
	mut header := read_header(mut file)!
	file.close()
	assert header.read_version == 1 && header.write_version == 1

	db = open(path)!
	db.query('CREATE VIEW v (y) AS SELECT x * 10 FROM t -- tens\n')!
	db.close()
	file = os.open(path)!
	header = read_header(mut file)!
	file.close()
	assert header.read_version == 1 && header.write_version == view_file_format_version

	db = open(path)!
	defer {
		db.close()
	}
	result := db.query('SELECT y FROM v')!
	assert result.rows.map(it.get_string('Y')!) == ['10', '20']
}

// The first index with a JSON column raises the Read Version and the Write
// Version, because an older version writes a different key for a JSON. A
// PRIMARY KEY does not need an index.
fn test_json_index_raises_file_format_version() ! {
	path := os.join_path(os.temp_dir(), 'vsql-sql-test-json-index-${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm(session_path(path)) or {}
		os.rm(path + '.wal') or {}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (a INT, j JSON PRIMARY KEY)')!
	db.query('CREATE INDEX i ON t (a)')!
	db.close()
	mut file := os.open(path)!
	mut header := read_header(mut file)!
	file.close()
	assert header.read_version == json_file_format_version
		&& header.write_version == json_file_format_version

	db = open(path)!
	db.query('CREATE INDEX k ON t (a, j)')!
	db.close()
	file = os.open(path)!
	header = read_header(mut file)!
	file.close()
	assert header.read_version == json_index_file_format_version
		&& header.write_version == json_index_file_format_version
}

// The first table with a JSON column raises the Read Version and the Write
// Version, because an older version cannot read its values. The test reads the
// values from the file again.
fn test_json_raises_file_format_version() ! {
	path := os.join_path(os.temp_dir(), 'vsql-sql-test-json-${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm(session_path(path)) or {}
		os.rm(path + '.wal') or {}
	}

	mut db := open(path)!
	db.query('CREATE TABLE t (a INT, b CLOB)')!
	db.close()
	mut file := os.open(path)!
	mut header := read_header(mut file)!
	file.close()
	assert header.read_version == data_types_file_format_version
		&& header.write_version == data_types_file_format_version

	db = open(path)!
	db.query('CREATE TABLE j (a INT, b CLOB, c JSON)')!
	db.query('INSERT INTO j (a, c) VALUES (1, JSON(\'{"x": [1, 2.50, 3e1, "y"], "z": null}\'))')!
	db.close()
	file = os.open(path)!
	header = read_header(mut file)!
	file.close()
	assert header.read_version == json_file_format_version
		&& header.write_version == json_file_format_version

	db = open(path)!
	defer {
		db.close()
	}
	result := db.query('SELECT c FROM j')!
	assert result.rows.map(it.get_string('C')!) == ['{"x":[1,2.50,30.0e0,"y"],"z":null}']

	// A long JSON is a large value, which is read back the same.
	long := '["${'x'.repeat(5000)}",{"k":true}]'
	db.query("INSERT INTO j (a, c) VALUES (2, JSON('${long}'))")!
	long_result := db.query('SELECT c FROM j WHERE a = 2')!
	assert long_result.rows.map(it.get_string('C')!) == [long]
	if _ := long_result.rows[0].get_lob('C') {
		assert false, 'a JSON is not a LOB'
	} else {
		assert err.msg() == "cannot use get_lob('C') when type is JSON"
	}
}

// The first JSON value with an SQL/JSON datetime in a row raises the file
// format version. A JSON without a datetime does not raise it.
fn test_json_datetime_raises_file_format_version() ! {
	path := os.join_path(os.temp_dir(), 'vsql-sql-test-json-datetime-${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm(session_path(path)) or {}
		os.rm(path + '.wal') or {}
	}

	mut db := open(path)!
	db.query('CREATE TABLE j (a INT, c JSON)')!
	db.query('INSERT INTO j (a, c) VALUES (1, JSON(\'["2024-01-02"]\'))')!
	db.close()
	mut file := os.open(path)!
	mut header := read_header(mut file)!
	file.close()
	assert header.read_version == json_file_format_version
		&& header.write_version == json_file_format_version

	db = open(path)!
	db.query('INSERT INTO j (a, c) VALUES (2, JSON_QUERY(JSON(\'["2024-01-02"]\'), \'lax $[*].datetime()\' WITH WRAPPER))')!
	db.close()
	file = os.open(path)!
	header = read_header(mut file)!
	file.close()
	assert header.read_version == json_datetime_file_format_version
		&& header.write_version == json_datetime_file_format_version

	db = open(path)!
	defer {
		db.close()
	}
	result := db.query("SELECT JSON_VALUE(c, 'lax $[0].type()') AS t FROM j")!
	assert result.rows.map(it.get_string('T')!) == ['string', 'date']
}

// A connection that a different thread uses (not the thread that opened it)
// still releases the closures of each statement (see PreparedStmt.query).
fn test_query_from_another_thread() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE t (x INT)')!
	t := spawn fn (mut db Connection) !int {
		db.query('INSERT INTO t (x) VALUES (1)')!
		db.query('INSERT INTO t (x) VALUES (2)')!

		return db.query('SELECT * FROM t')!.rows.len
	}(mut db)
	assert t.wait()! == 2
	assert db.query('SELECT * FROM t')!.rows.len == 2
}

// cancel stops a statement that runs on a different thread. If no statement
// runs, cancel does nothing.
fn test_cancel() ! {
	mut db := open(':memory:')!
	assert !db.cancel()
	db.query('CREATE TABLE t (x INT)')!
	db.query('INSERT INTO t (x) VALUES (1)')!
	for _ in 0 .. 10 {
		db.query('INSERT INTO t SELECT x FROM t')!
	}
	assert !db.cancel()

	t := spawn fn (mut db Connection) string {
		return query_error(mut db, 'SELECT COUNT(*) FROM t AS a JOIN t AS b ON a.x + b.x < 0')
	}(mut db)
	for !db.cancel() {
		time.sleep(time.millisecond)
	}
	assert t.wait() == '57014 query canceled'

	// The cancel does not stop the next statement.
	assert !db.cancel()
	assert db.query('SELECT * FROM t')!.rows.len == 1024
}

// Agent.cancel stops the statement that runs on the current SQL-connection.
fn test_agent_cancel() ! {
	mut a := new_agent(':memory:')
	assert !a.cancel()
	a.connect_default()!
	assert !a.cancel()

	t := spawn fn (mut a Agent) string {
		return agent_sqlstate(mut a, 'VALUES SLEEP(60);')
	}(mut a)
	for !a.cancel() {
		time.sleep(time.millisecond)
	}
	assert t.wait() == '57014'
	assert !a.cancel()
}

// SLEEP stops soon after a cancel of its statement. It does not wait for all
// of its seconds.
fn test_cancel_sleep() ! {
	mut db := open(':memory:')!
	sw := time.new_stopwatch()
	t := spawn fn (mut db Connection) string {
		return query_error(mut db, 'VALUES SLEEP(60)')
	}(mut db)
	for !db.cancel() {
		time.sleep(time.millisecond)
	}
	assert t.wait() == '57014 query canceled'
	assert sw.elapsed() < 30 * time.second
}

// A test cannot get to the maximum length of the result of LISTAGG, so this
// test of ON OVERFLOW uses a much smaller length.
fn test_listagg_overflow() ! {
	values := ['aa', 'bb', 'cc', 'dd']
	error := ListaggOverflow{}
	without_count := ListaggOverflow{
		truncate: true
	}
	with_count := ListaggOverflow{
		truncate:   true
		with_count: true
	}

	assert listagg_result(values, ',', error, 11)! == 'aa,bb,cc,dd'
	if _ := listagg_result(values, ',', error, 10) {
		assert false
	} else {
		assert sqlstate_from_int(err.code()) == '22001'
		assert err.msg() == 'string data right truncation for CHARACTER VARYING(10)'
	}

	// All of the values that fit with the filler, and the count of the other
	// values.
	assert listagg_result(values, ',', without_count, 10)! == 'aa,bb,...'
	assert listagg_result(values, ',', with_count, 10)! == 'aa,...(3)'
	assert listagg_result(values, ', ', ListaggOverflow{
		truncate:   true
		filler:     new_varchar_value('~')
		with_count: true
	}, 10)! == 'aa, ~(3)'

	// The first value also does not fit.
	assert listagg_result(values, ',', with_count, 8)! == ',...(4)'
	assert listagg_result(values, ',', with_count, 6)! == '...(4)'
	assert listagg_result(values, ',', without_count, 5)! == ',...'
	assert listagg_result(values, ',', without_count, 3)! == '...'
	assert listagg_result(['aaaaaaaaaaaa'], ',', with_count, 10)! == ',...(1)'

	// The length is in characters, not bytes.
	assert listagg_result(['é', 'é'], '', error, 2)! == 'éé'
	assert listagg_result(['é', 'é', 'é', 'é', 'é'], '', without_count, 4)! == 'é...'
}

fn test_listagg_literal_too_long() ! {
	check_listagg_literal(new_varchar_value('a'.repeat(max_character_length)))!
	if _ := check_listagg_literal(new_varchar_value('a'.repeat(max_character_length + 1))) {
		assert false
	} else {
		assert sqlstate_from_int(err.code()) == '42601'
	}
}

// An SQL-transaction can have a branch on each SQL-connection (T262). A branch
// has the same characteristics, unless SET LOCAL TRANSACTION changes them. A
// COMMIT or ROLLBACK on one branch ends all of the branches.
//
// ISO/IEC 9075-2:2023, 4.43.7.2, Encompassing transaction belonging to the SQL-agent
// ISO/IEC 9075-2:2023, 17.2, <set transaction statement>, General Rules, 1.b
// ISO/IEC 9075-2:2023, 18.1, <connect statement>, General Rules, 1
// ISO/IEC 9075-2:2023, 18.2, <set connection statement>, General Rules, 1
fn test_agent_multiple_server_transactions() ! {
	mut a := new_agent(':memory:')
	a.direct('CREATE TABLE t (x INT);')!
	a.direct('COMMIT;')!

	// A COMMIT on one of the two SQL-connections commits the two branches.
	a.direct('START TRANSACTION ISOLATION LEVEL REPEATABLE READ;')!
	a.direct('INSERT INTO t (x) VALUES (1);')!
	a.direct("CONNECT TO ':memory:' AS 'b';")!
	assert agent_sqlstate(mut a, 'START TRANSACTION;') == '25001'
	assert agent_sqlstate(mut a, 'SET TRANSACTION READ ONLY;') == '25001'
	a.direct('CREATE TABLE u (y INT);')!
	assert a.current.isolation_level == .repeatable_read
	assert a.in_transaction()
	a.direct('SET CONNECTION DEFAULT;')!
	a.direct('COMMIT;')!
	assert !a.in_transaction()
	a.direct("SET CONNECTION 'B';")!
	assert a.direct('SELECT * FROM u;')!.rows.len == 0
	a.direct('COMMIT;')!

	// A ROLLBACK rolls back the two branches.
	a.direct('SET CONNECTION DEFAULT;')!
	a.direct('INSERT INTO t (x) VALUES (2);')!
	a.direct("SET CONNECTION 'B';")!
	a.direct('INSERT INTO u (y) VALUES (2);')!
	a.direct('ROLLBACK;')!
	assert !a.in_transaction()
	assert a.direct('SELECT * FROM u;')!.rows.len == 0
	a.direct('COMMIT;')!
	a.direct('SET CONNECTION DEFAULT;')!
	assert a.direct('SELECT * FROM t;')!.rows.len == 1
	a.direct('COMMIT;')!

	// SET LOCAL TRANSACTION sets the characteristics of a branch before the
	// branch starts. They cannot be less strict than the characteristics of
	// the SQL-transaction.
	assert agent_sqlstate(mut a, 'SET LOCAL TRANSACTION READ ONLY;') == '25005'
	a.direct('START TRANSACTION READ ONLY, ISOLATION LEVEL REPEATABLE READ;')!
	a.direct('SELECT * FROM t;')!
	assert agent_sqlstate(mut a, 'SET LOCAL TRANSACTION READ ONLY;') == '25002'
	a.direct("SET CONNECTION 'B';")!
	assert agent_sqlstate(mut a, 'SET LOCAL TRANSACTION READ WRITE;') == '25003'
	assert agent_sqlstate(mut a, 'SET LOCAL TRANSACTION ISOLATION LEVEL READ COMMITTED;') == '25004'
	a.direct('SET LOCAL TRANSACTION ISOLATION LEVEL SERIALIZABLE;')!
	a.direct('SELECT * FROM u;')!
	assert a.current.isolation_level == .serializable
	assert a.current.read_only
	assert agent_sqlstate(mut a, 'INSERT INTO u (y) VALUES (3);') == '25006'
	a.direct('ROLLBACK;')!
	assert !a.in_transaction()

	// If a deferred constraint of a branch is not satisfied, all of the
	// branches roll back.
	a.direct('CREATE TABLE d (z INT CHECK (z > 0) INITIALLY DEFERRED);')!
	a.direct('COMMIT;')!
	a.direct('INSERT INTO d (z) VALUES (-1);')!
	a.direct('SET CONNECTION DEFAULT;')!
	a.direct('INSERT INTO t (x) VALUES (4);')!
	assert agent_sqlstate(mut a, 'COMMIT;') == '23514'
	assert !a.in_transaction()
	assert a.direct('SELECT * FROM t;')!.rows.len == 1
	a.direct('COMMIT;')!

	// If a deferred constraint of the current branch is not satisfied, all of
	// the branches also roll back.
	a.direct('INSERT INTO t (x) VALUES (6);')!
	a.direct("SET CONNECTION 'B';")!
	a.direct('INSERT INTO d (z) VALUES (-1);')!
	assert agent_sqlstate(mut a, 'COMMIT;') == '40002'
	assert !a.in_transaction()
	a.direct('SET CONNECTION DEFAULT;')!
	assert a.direct('SELECT * FROM t;')!.rows.len == 1
	a.direct('COMMIT;')!

	// Only one COMMIT or ROLLBACK ends all of the branches. All other text
	// (such as more than one statement, or a syntax error) runs on the current
	// branch.
	a.direct('INSERT INTO t (x) VALUES (7);')!
	a.direct("SET CONNECTION 'B';")!
	a.direct('SELECT * FROM u;')!
	for stmt in ['SELECT 1; SELECT 2;', 'SELECT "";', 'SELEC 1;'] {
		assert agent_sqlstate(mut a, stmt) == '42601', stmt
		assert a.in_transaction(), stmt
	}
	a.direct('ROLLBACK;')!
	assert !a.in_transaction()
	a.direct('SET CONNECTION DEFAULT;')!

	// When the SQL-agent closes, it commits all of the branches.
	a.direct('INSERT INTO t (x) VALUES (5);')!
	a.direct("SET CONNECTION 'B';")!
	a.direct('INSERT INTO u (y) VALUES (5);')!
	a.close(true)!
}

// With autocommit, a statement on a different SQL-connection also starts a
// branch of an active SQL-transaction. Autocommit does not commit it.
//
// ISO/IEC 9075-2:2023, 4.43.7.2, Encompassing transaction belonging to the SQL-agent
fn test_agent_autocommit_branch() ! {
	mut a := new_agent(':memory:')
	a.direct('START TRANSACTION;', autocommit: true)!
	a.direct("CONNECT TO ':memory:' AS 'b';", autocommit: true)!
	a.direct('CREATE TABLE t (x INT);', autocommit: true)!
	assert a.current.is_active()
	a.direct('SET CONNECTION DEFAULT;', autocommit: true)!
	a.direct('ROLLBACK;', autocommit: true)!
	assert !a.in_transaction()

	// Without an active SQL-transaction, autocommit commits the statement.
	a.direct("SET CONNECTION 'B';", autocommit: true)!
	a.direct('CREATE TABLE t (x INT);', autocommit: true)!
	assert !a.current.is_active()
	a.close(false)!
}

// An error that rolls back a branch of an SQL-transaction, such as a
// serialization failure, also rolls back the other branches.
//
// ISO/IEC 9075-2:2023, 4.43.7.2, Encompassing transaction belonging to the SQL-agent
fn test_agent_branch_serialization_failure() ! {
	path := os.join_path(os.temp_dir(), 'vsql-agent-branch-${os.getpid()}.vsql')
	defer {
		os.rm(path) or {}
		os.rm(session_path(path)) or {}
		os.rm(path + '.wal') or {}
	}

	mut db := open(path)!
	defer {
		db.close()
	}
	db.query('CREATE TABLE r (x INT)')!
	db.query('INSERT INTO r (x) VALUES (1)')!
	db.query('START TRANSACTION ISOLATION LEVEL READ COMMITTED')!
	db.query('UPDATE r SET x = 2')!

	mut a := new_agent(':memory:')
	a.direct('CREATE TABLE t (x INT);')!
	a.direct('COMMIT;')!
	a.direct('START TRANSACTION ISOLATION LEVEL READ COMMITTED;')!
	a.direct('INSERT INTO t (x) VALUES (1);')!
	a.direct("CONNECT TO '${path}' AS 'f';")!
	a.direct('INSERT INTO r (x) VALUES (3);')!
	assert agent_sqlstate(mut a, 'UPDATE r SET x = 3;') == '40001'
	assert !a.in_transaction()
	a.direct('SET CONNECTION DEFAULT;')!
	assert !a.in_transaction()
	assert a.direct('SELECT * FROM t;')!.rows.len == 0
	a.close(true)!
	db.query('COMMIT')!
}

// A kept plan runs again with the new values of the parameters. A part of the
// plan that compiles while it runs, such as the rows of VALUES, also gets them
// (see PlanCache.running).
fn test_kept_plan_new_parameters() ! {
	mut db := open(':memory:')!
	for sql in ['VALUES CAST(? AS INTEGER)', 'SELECT * FROM (VALUES CAST(? AS INTEGER)) AS t (x)'] {
		for v in [1, 2, 3] {
			mut stmt := db.prepare(sql)!
			result := stmt.query({
				'?1': new_integer_value(v)
			})!
			mut values := []int{}
			for row in result {
				values << row.get_int(result.columns[0].name.sub_entity_name)!
			}
			assert values == [v], sql
		}
	}
}

// The constructors of the values that have no SQL literal in a V program.
fn test_new_values_of_text_and_octets() {
	assert new_varbinary_value([u8(1), 0]).typ.str() == 'BINARY VARYING(2)'
	assert new_varbinary_value([u8(1), 0]).string_value().bytes() == [u8(1), 0]
	assert new_blob_value([u8(1), 0]).typ.str() == 'BINARY LARGE OBJECT(2)'
	assert new_decfloat_value(' -1.50 ')!.str() == '-1.50'
	assert new_decfloat_value('1')!.typ.str() == 'DECFLOAT(34)'
	interval := new_interval_value(" interval -'1-2' year to month ")!
	assert interval.str() == '-1-02'
	assert interval.typ.str() == 'INTERVAL YEAR(2) TO MONTH'
	assert new_json_value('{"a": [1, null]}')!.str() == '{"a":[1,null]}'

	for x in ['', '1.2.3', 'nan'] {
		new_decfloat_value(x) or {
			assert err.code() == sqlstate_to_int('22018')
			continue
		}
		assert false, x
	}
	for x in ['1-2', 'INTERVAL 1 DAY', "INTERVAL '1' FOO", "INTERVAL 'x' DAY"] {
		new_interval_value(x) or {
			assert err.code() == sqlstate_to_int('22006')
			continue
		}
		assert false, x
	}
	new_json_value('{') or {
		assert err.code() == sqlstate_to_int('22032')
		return
	}
	assert false
}

// call_parameters has the SQL parameter for each "?" of a CALL.
fn test_prepared_call_parameters() ! {
	mut db := open(':memory:')!
	db.query('CREATE TABLE t (x INTEGER)')!
	db.query('CREATE PROCEDURE p(IN a INTEGER, OUT b SMALLINT, INOUT c INTEGER) SPECIFIC p_modes READS SQL DATA SELECT x, x INTO b, c FROM t WHERE x = a')!

	mut call := db.prepare('CALL p(CAST(? AS INTEGER) + ?, ?, ?)')!
	parameters := call.call_parameters()!
	assert parameters.map(it.mode) == [ParameterMode.input, .input, .output, .inout]
	assert parameters.map(it.position) == [1, 1, 2, 3]
	assert parameters[2].typ.str() == 'SMALLINT'
	assert parameters[2].specific_schema == 'PUBLIC'
	assert parameters[2].specific_name == 'P_MODES'

	mut without := db.prepare('CALL p(1, 2, 3)')!
	assert without.call_parameters()!.len == 0
	mut query := db.prepare('VALUES 1 + ?')!
	assert query.call_parameters()!.len == 0
	mut missing := db.parse('CALL missing(?)')!
	if _ := missing.call_parameters() {
		assert false
	} else {
		assert err.msg().contains('procedure does not exist')
	}
}
