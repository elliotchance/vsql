#include "test.h"

/* 6.33 GetDiagField */

UTEST_F(db, 6_33_get_diag_field_number) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_NUMBER), 1);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_NUMBER), 0);
}

UTEST_F(row, 6_33_get_diag_field_returncode) {
  SQLSMALLINT rc = 123;
  SQLCHAR buf[3];
  SQLINTEGER ind;

  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLGetData(utest_fixture->stmt, COL_VARCHAR,
                                           SQL_CHAR, buf, sizeof(buf), &ind));
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 0,
                                      SQL_DIAG_RETURNCODE, &rc, 0, NULL));
  VSQL_ASSERT_SUCCESS_WITH_INFO(rc);

  VSQL_ASSERT_NO_DATA(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 0,
                                      SQL_DIAG_RETURNCODE, &rc, 0, NULL));
  VSQL_ASSERT_NO_DATA(rc);

  VSQL_ASSERT_INVALID_HANDLE(SQLFetch(utest_fixture->dbc));
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 0,
                                      SQL_DIAG_RETURNCODE, &rc, 0, NULL));
  VSQL_ASSERT_SUCCESS(rc);

  VSQL_ASSERT_ERROR(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 0,
                                      SQL_DIAG_RETURNCODE, &rc, 0, NULL));
  VSQL_ASSERT_ERROR(rc);
}

UTEST_F(db, 6_33_get_diag_field_row_count) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (1), (2)");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_ROW_COUNT),
            2);
}

/* The ROW_COUNT is only for a routine that executes a statement. */
UTEST_F(db, 6_33_get_diag_field_row_count_not_executed) {
  SQLINTEGER rows;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_ERROR(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 0,
                                    SQL_DIAG_ROW_COUNT, &rows, 0, NULL));
  VSQL_ASSERT_ERROR(SQLGetDiagField(SQL_HANDLE_DBC, utest_fixture->dbc, 0,
                                    SQL_DIAG_ROW_COUNT, &rows, 0, NULL));
}

/* A failed statement has a ROW_COUNT of 0. */
UTEST_F(db, 6_33_get_diag_field_row_count_error) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "DELETE FROM bar");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_ROW_COUNT),
            0);
}

UTEST_F(db, 6_33_get_diag_field_dynamic_function) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_DYNAMIC_FUNCTION),
               "CREATE TABLE");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt,
                     SQL_DIAG_DYNAMIC_FUNCTION_CODE),
            SQL_DIAG_CREATE_TABLE);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "insert into t (x) values (1)");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_DYNAMIC_FUNCTION),
               "INSERT");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt,
                     SQL_DIAG_DYNAMIC_FUNCTION_CODE),
            SQL_DIAG_INSERT);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT * FROM t");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_DYNAMIC_FUNCTION),
               "SELECT CURSOR");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt,
                     SQL_DIAG_DYNAMIC_FUNCTION_CODE),
            SQL_DIAG_SELECT_CURSOR);
}

/* Spaces and bracketed comments (which can contain other bracketed comments)
 * before the statement are skipped. */
UTEST_F(db, 6_33_get_diag_field_dynamic_function_comments) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01",
                   "  /* a /* nested */ comment */ UPDATE bar SET x = 1");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_DYNAMIC_FUNCTION),
               "UPDATE WHERE");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt,
                     SQL_DIAG_DYNAMIC_FUNCTION_CODE),
            SQL_DIAG_UPDATE_WHERE);
}

UTEST_F(db, 6_33_get_diag_field_dynamic_function_unknown) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42601", "FOO BAR");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_DYNAMIC_FUNCTION),
               "");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt,
                     SQL_DIAG_DYNAMIC_FUNCTION_CODE),
            SQL_DIAG_UNKNOWN_STATEMENT);
}

/* vsql identifies the statement only after it parses it, so a syntax error
 * does not have a DYNAMIC_FUNCTION. */
UTEST_F(db, 6_33_get_diag_field_dynamic_function_syntax_error) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42601", "INSERT INTO");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_DYNAMIC_FUNCTION),
               "");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt,
                     SQL_DIAG_DYNAMIC_FUNCTION_CODE),
            SQL_DIAG_UNKNOWN_STATEMENT);
}

/* Every statement has a code, even if it is not in the header. */
UTEST_F(db, 6_33_get_diag_field_dynamic_function_set_constraints) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SET CONSTRAINTS ALL DEFERRED");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_DYNAMIC_FUNCTION),
               "SET CONSTRAINT");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt,
                     SQL_DIAG_DYNAMIC_FUNCTION_CODE),
            68);
}

/* A routine that does not execute a statement has no DYNAMIC_FUNCTION. */
UTEST_F(db, 6_33_get_diag_field_dynamic_function_fetch) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_DYNAMIC_FUNCTION),
               "");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt,
                     SQL_DIAG_DYNAMIC_FUNCTION_CODE),
            0);
}

UTEST_F(db, 6_33_get_diag_field_transactions) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt,
                     SQL_DIAG_TRANSACTION_ACTIVE),
            1);
  EXPECT_EQ(diag_int(SQL_HANDLE_DESC, ard, SQL_DIAG_TRANSACTION_ACTIVE), 1);
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
  EXPECT_EQ(
      diag_int(SQL_HANDLE_ENV, utest_fixture->env, SQL_DIAG_TRANSACTION_ACTIVE),
      1);

  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  EXPECT_EQ(diag_int(SQL_HANDLE_DBC, utest_fixture->dbc,
                     SQL_DIAG_TRANSACTIONS_COMMITTED),
            1);
  EXPECT_EQ(diag_int(SQL_HANDLE_DBC, utest_fixture->dbc,
                     SQL_DIAG_TRANSACTIONS_ROLLED_BACK),
            0);
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      0);

  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_ENV, utest_fixture->env, SQL_ROLLBACK));
  EXPECT_EQ(diag_int(SQL_HANDLE_ENV, utest_fixture->env,
                     SQL_DIAG_TRANSACTIONS_COMMITTED),
            0);
  EXPECT_EQ(diag_int(SQL_HANDLE_ENV, utest_fixture->env,
                     SQL_DIAG_TRANSACTIONS_ROLLED_BACK),
            1);
}

UTEST_F(db, 6_33_get_diag_field_more) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MORE), 0);
}

UTEST_F(db, 6_33_get_diag_field_record) {
  SQLINTEGER i = -1;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SQLSTATE),
      "42P01");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MESSAGE_TEXT),
      "no such table: \":memory:\".PUBLIC.BAR");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_CLASS_ORIGIN),
      "ISO 9075");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_SUBCLASS_ORIGIN),
               "vsql");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SERVER_NAME),
      ":memory:");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_CONNECTION_NAME),
               ":memory:");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_CONSTRAINT_NAME),
               "");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_CURSOR_NAME),
      "");

  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                      SQL_DIAG_CONDITION_NUMBER, &i, 0, NULL));
  EXPECT_EQ(i, 1);
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                      SQL_DIAG_NATIVE_CODE, &i, 0, NULL));
  EXPECT_EQ(i, 0);
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                      SQL_DIAG_ROW_NUMBER, &i, 0, NULL));
  EXPECT_EQ(i, 0);
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                      SQL_DIAG_COLUMN_NUMBER, &i, 0, NULL));
  EXPECT_EQ(i, 0);
}

UTEST_F(db, 6_33_get_diag_field_constraint) {
  VSQL_ASSERT_EXEC(
      utest_fixture->stmt, "00000",
      "CREATE TABLE baz (x INT CONSTRAINT positive CHECK (x > 0))");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "23514",
                   "INSERT INTO baz (x) VALUES (-1)");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SQLSTATE),
      "23514");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_CONSTRAINT_CATALOG),
               ":memory:");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_CONSTRAINT_SCHEMA),
               "PUBLIC");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_CONSTRAINT_NAME),
               "POSITIVE");
}

/* 12.i.ii.2.A: The table that contains the violated table constraint. */
UTEST_F(db, 6_33_get_diag_field_constraint_table) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE SCHEMA s");
  VSQL_ASSERT_EXEC(
      utest_fixture->stmt, "00000",
      "CREATE TABLE s.qux (x INT CONSTRAINT positive CHECK (x > 0))");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "23514",
                   "INSERT INTO s.qux (x) VALUES (-1)");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SQLSTATE),
      "23514");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_CATALOG_NAME),
      ":memory:");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SCHEMA_NAME),
      "S");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_TABLE_NAME),
      "QUX");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_COLUMN_NAME),
      "");
}

/* 12.i.iii: The table (and column) that caused a syntax error or access rule
 * violation. */
UTEST_F(db, 6_33_get_diag_field_syntax_error_table) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_CATALOG_NAME),
      ":memory:");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SCHEMA_NAME),
      "PUBLIC");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_TABLE_NAME),
      "BAR");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_COLUMN_NAME),
      "");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE qux (x INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42703",
                   "INSERT INTO qux (y) VALUES (1)");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SQLSTATE),
      "42703");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_TABLE_NAME),
      "QUX");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_COLUMN_NAME),
      "Y");

  /* An unknown column that is not qualified with a table. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42703", "SELECT y FROM qux");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SQLSTATE),
      "42703");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_TABLE_NAME),
      "");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_COLUMN_NAME),
      "Y");
}

/* 12.i.v: The view that caused a with check option violation. */
UTEST_F(db, 6_33_get_diag_field_check_option_view) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE qux (x INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE VIEW quux AS SELECT x FROM qux WHERE x > 0 "
                   "WITH CHECK OPTION");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "44000", "INSERT INTO quux VALUES (0)");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SQLSTATE),
      "44000");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_CATALOG_NAME),
      ":memory:");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SCHEMA_NAME),
      "PUBLIC");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_TABLE_NAME),
      "QUUX");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_COLUMN_NAME),
      "");
}

/* 12.i.iii.1: The table that already exists, and the table that has a
 * duplicate column. */
UTEST_F(db, 6_33_get_diag_field_duplicate_table) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE qux (x INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P07", "CREATE TABLE qux (y INT)");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SQLSTATE),
      "42P07");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_CATALOG_NAME),
      ":memory:");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SCHEMA_NAME),
      "PUBLIC");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_TABLE_NAME),
      "QUX");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42601",
                   "CREATE TABLE u (a INT, a INT)");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SQLSTATE),
      "42601");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_TABLE_NAME),
      "U");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_COLUMN_NAME),
      "");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42601",
                   "ALTER TABLE qux ADD COLUMN x INT");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SQLSTATE),
      "42601");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_TABLE_NAME),
      "QUX");
}

/* The CLI-specific SQLSTATEs are from the standard. */
UTEST_F(db, 6_33_get_diag_field_origin) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "HY090", "");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_CLASS_ORIGIN),
      "ISO 9075");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_SUBCLASS_ORIGIN),
               "ISO 9075");
}

/* The message length is in characters, and the octet length is in octets. */
UTEST_F(db, 6_33_get_diag_field_message_length) {
  SQLINTEGER chars, octets;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01",
                   "SELECT * FROM \"h\xc3\xa9llo\"");
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                      SQL_DIAG_MESSAGE_LENGTH, &chars, 0,
                                      NULL));
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                      SQL_DIAG_MESSAGE_OCTET_LENGTH, &octets, 0,
                                      NULL));
  EXPECT_EQ(octets, chars + 1);
}

/* A string is truncated without a warning, and StringLength is the length of
 * the whole string. */
UTEST_F(db, 6_33_get_diag_field_truncated) {
  SQLCHAR state[4];
  SQLSMALLINT len;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                      SQL_DIAG_SQLSTATE, state, sizeof(state),
                                      &len));
  EXPECT_STREQ((char *)state, "42P");
  EXPECT_EQ(len, 5);
}

UTEST_F(db, 6_33_get_diag_field_zero_buffer_length) {
  SQLCHAR state[6];

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  VSQL_ASSERT_ERROR(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                    SQL_DIAG_SQLSTATE, state, 0, NULL));
}

/* The column number is the column that GetData tried to retrieve. */
UTEST_F(row, 6_33_get_diag_field_column_number) {
  SQLCHAR buf[3];
  SQLINTEGER ind, column;

  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLGetData(utest_fixture->stmt, COL_VARCHAR,
                                           SQL_CHAR, buf, sizeof(buf), &ind));
  VSQL_ASSERT_SUCCESS(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 1,
                                      SQL_DIAG_COLUMN_NUMBER, &column, 0,
                                      NULL));
  EXPECT_EQ(column, COL_VARCHAR);
}

UTEST_F(db, 6_33_get_diag_field_record_number) {
  SQLCHAR state[6];

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  VSQL_ASSERT_ERROR(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 0,
                                    SQL_DIAG_SQLSTATE, state, sizeof(state),
                                    NULL));
  VSQL_ASSERT_NO_DATA(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 2,
                                      SQL_DIAG_SQLSTATE, state, sizeof(state),
                                      NULL));
}

UTEST_F(db, 6_33_get_diag_field_unknown_field) {
  SQLINTEGER i;

  VSQL_ASSERT_ERROR(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 0,
                                    999, &i, 0, NULL));
  VSQL_ASSERT_ERROR(
      SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 1, 0, &i, 0, NULL));
}

UTEST_F(db, 6_33_get_diag_field_invalid_handle) {
  SQLINTEGER i;

  VSQL_ASSERT_INVALID_HANDLE(SQLGetDiagField(
      SQL_HANDLE_STMT, utest_fixture->dbc, 0, SQL_DIAG_NUMBER, &i, 0, NULL));
  VSQL_ASSERT_INVALID_HANDLE(
      SQLGetDiagField(7, utest_fixture->dbc, 0, SQL_DIAG_NUMBER, &i, 0, NULL));
}

/* The server name of a connection is its ServerName, or "DEFAULT". */
UTEST_F(env, 6_33_get_diag_field_server_name) {
  VSQL_ASSERT_ERROR(SQLConnect(utest_fixture->dbc, NULL, 0, (SQLCHAR *)"user",
                               SQL_NTS, NULL, 0));
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_SERVER_NAME),
      "DEFAULT");
}

/* GetDiagField does not change the diagnostics area. */
UTEST_F(db, 6_33_get_diag_field_unchanged) {
  SQLINTEGER i;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  VSQL_ASSERT_ERROR(SQLGetDiagField(SQL_HANDLE_STMT, utest_fixture->stmt, 3,
                                    999, &i, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "42P01");
}

/* The CURSOR_NAME of an invalid cursor state. */
UTEST_F(db, 6_33_get_diag_field_cursor_name) {
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "24000", "VALUES 2");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_CURSOR_NAME),
      "c1");
}

/* The SERVER_NAME of a statement is of its own connection, even when that is
 * the dormant connection. */
UTEST_F(db, 6_33_get_diag_field_server_name_dormant) {
  SQLHDBC dbc2;
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(connect_default(dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc2, &stmt2));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  VSQL_ASSERT_EXEC(stmt2, "42P01", "SELECT * FROM bar");
  EXPECT_STREQ(
      diag_string(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_SERVER_NAME),
      ":memory:");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, stmt2, SQL_DIAG_SERVER_NAME),
               "DEFAULT");

  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_ROLLBACK));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc2));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc2));
}
