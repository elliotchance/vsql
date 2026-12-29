#include "test.h"

/* These are tests of the macros in the "Testing" section of libvsql.h. */

UTEST_F(db, testing_exec_parameters) {
  SQLHSTMT stmt = utest_fixture->stmt;

  VSQL_ASSERT_EXEC(stmt, "00000",
                   "CREATE TABLE t (x INT, y VARCHAR(10), d DATE, b BOOLEAN)");
  VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t VALUES (?, ?, ?, ?)", "1",
                   "it's", "2026-01-02", "TRUE");
  VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t (x, y) VALUES (?, ?)", "2",
                   NULL);
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT * FROM t WHERE x < ? ORDER BY x",
                   "3");
  VSQL_ASSERT_ROWS(stmt, "X: 1 Y: it's D: DATE '2026-01-02' B: TRUE",
                   "X: 2 Y: NULL D: NULL B: NULL");
  VSQL_ASSERT_EXEC(stmt, "02000", "DELETE FROM t WHERE x = ?", "3");
}

UTEST_F(db, testing_exec_parameters_incorrect) {
  SQLHSTMT stmt = utest_fixture->stmt;

  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_EXEC(stmt, "07001", "INSERT INTO t VALUES (?)");
  VSQL_ASSERT_EXEC(stmt, "07001", "INSERT INTO t VALUES (?)", "1", "2");
  VSQL_ASSERT_EXEC(stmt, "22018", "INSERT INTO t VALUES (?)", "a");
}

UTEST_F(db, testing_exec_warnings) {
  SQLHSTMT stmt = utest_fixture->stmt;

  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t VALUES (1), (NULL)");
  VSQL_ASSERT_EXEC(stmt, "01003 01004",
                   "SELECT COUNT(x) AS n, CAST('abc' AS CHAR(1)) AS c FROM t");
  VSQL_ASSERT_ROWS(stmt, "N: 1 C: a");
}

UTEST_F(db, testing_exec_open_cursor) {
  SQLHSTMT stmt = utest_fixture->stmt;

  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_EXEC(stmt, "24000", "SELECT x FROM t");
  VSQL_ASSERT_NO_ROWS(stmt);
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_NO_ROWS(stmt);
}

/* A failure of VSQL_ASSERT_EXEC shows the message and the SQL. */
UTEST_F(db, testing_exec_failure_text) {
  SQLHSTMT stmt = utest_fixture->stmt;
  const char *missing[] = {"SELECT * FROM missing"};
  const char *create[] = {"CREATE TABLE t (x INT)"};
  char text[VSQL_TEST_TEXT_];

  EXPECT_STREQ(VSQLExecuteText_(text, stmt, "42P01", missing, 1), "42P01");
  EXPECT_STREQ(VSQLExecuteText_(text, stmt, "00000", missing, 1),
               "42P01 (no such table: \":memory:\".PUBLIC.MISSING): "
               "SELECT * FROM missing");
  EXPECT_STREQ(VSQLExecuteText_(text, stmt, "42P01", create, 1),
               "00000: CREATE TABLE t (x INT)");
  EXPECT_STREQ(VSQLExecuteText_(text, SQL_NULL_HANDLE, "00000", create, 1),
               "(invalid handle): CREATE TABLE t (x INT)");
}

UTEST_F(db, testing_eq) {
  SQLINTEGER x = 0;
  char y[10] = "";

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES (42, 'apple')");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_INTEGER, &x, sizeof(x), NULL));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 2, SQL_CHAR, y, sizeof(y), NULL));
  VSQL_ASSERT_EQ(42, x);
  VSQL_ASSERT_STREQ("apple", y);
}

UTEST(testing, return_name) {
  EXPECT_STREQ(VSQLReturnName(SQL_SUCCESS), "SQL_SUCCESS");
  EXPECT_STREQ(VSQLReturnName(SQL_SUCCESS_WITH_INFO), "SQL_SUCCESS_WITH_INFO");
  EXPECT_STREQ(VSQLReturnName(SQL_NEED_DATA), "SQL_NEED_DATA");
  EXPECT_STREQ(VSQLReturnName(SQL_NO_DATA), "SQL_NO_DATA");
  EXPECT_STREQ(VSQLReturnName(SQL_ERROR), "SQL_ERROR");
  EXPECT_STREQ(VSQLReturnName(SQL_INVALID_HANDLE), "SQL_INVALID_HANDLE");
  EXPECT_STREQ(VSQLReturnName(7), "(unknown)");
}

UTEST_F(db, testing_return_codes) {
  SQLHSTMT stmt = utest_fixture->stmt;
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC;
  char buf[10];

  VSQL_ASSERT_INVALID_HANDLE(SQLFetch(SQL_NULL_HANDLE));

  VSQL_ASSERT_EXEC(stmt, "00000", "VALUES 'abc'");
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));
  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLGetData(stmt, 1, SQL_CHAR, buf, 2, NULL));
  VSQL_ASSERT_STATE(stmt, "01004");
  VSQL_ASSERT_NO_DATA(SQLFetch(stmt));
  VSQL_ASSERT_STATE(stmt, "");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));

  VSQL_ASSERT_ERROR(SQLSetCursorName(stmt, NULL, 0));
  VSQL_ASSERT_STATE(stmt, "HY009");

  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(
      SQLPrepare(stmt, (SQLCHAR *)"INSERT INTO t (x) VALUES (?)", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 1, SQL_PARAM_MODE_IN, SQL_CHAR,
                                       SQL_VARCHAR, 10, 0, (SQLPOINTER)1, 0,
                                       &at_exec));
  VSQL_ASSERT_NEED_DATA(SQLExecute(stmt));
  VSQL_ASSERT_SUCCESS(SQLCancel(stmt));
}

/* A failure of VSQL_ASSERT_STATE shows the message. It works with each type of
 * handle. */
UTEST_F(db, testing_state_failure_text) {
  SQLHSTMT stmt = utest_fixture->stmt;
  char text[VSQL_TEST_TEXT_];

  VSQL_ASSERT_EXEC(stmt, "01004 01004",
                   "SELECT CAST('abc' AS CHAR(1)) FROM (VALUES 1, 2) AS t (x)");
  EXPECT_STREQ(VSQLHandleText_(text, stmt, "01004 01004"), "01004 01004");
  EXPECT_STREQ(VSQLHandleText_(text, stmt, "01004"),
               "01004 01004 (string data, right truncation)");
  EXPECT_STREQ(VSQLHandleText_(text, utest_fixture->dbc, ""), "");
  EXPECT_STREQ(VSQLHandleText_(text, utest_fixture->env, ""), "");
  EXPECT_STREQ(
      VSQLHandleText_(text, stmt_desc(stmt, SQL_ATTR_IMP_ROW_DESC), ""), "");
  EXPECT_STREQ(VSQLHandleText_(text, SQL_NULL_HANDLE, ""), "(invalid handle)");
}

/* States can be the class of the SQLSTATE, or NULL for any result. */
UTEST_F(db, testing_exec_less_specific) {
  SQLHSTMT stmt = utest_fixture->stmt;
  const char *missing[] = {"SELECT * FROM missing"};
  const char *insert[] = {"INSERT INTO t (x) VALUES (?)", "1"};
  char text[VSQL_TEST_TEXT_];

  VSQL_ASSERT_EXEC(stmt, NULL, "DROP TABLE t");
  VSQL_ASSERT_EXEC(stmt, "00", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_EXEC(stmt, NULL, "INSERT INTO t (x) VALUES (?), (?)", "1", "2");
  VSQL_ASSERT_EXEC(stmt, "02", "DELETE FROM t WHERE x = 9");
  VSQL_ASSERT_EXEC(stmt, "42", "SELECT * FROM missing");
  VSQL_ASSERT_EXEC(stmt, "01", "SELECT CAST('abc' AS CHAR(1)) FROM t");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));

  EXPECT_STREQ(VSQLExecuteText_(text, stmt, "00", missing, 1),
               "42P01 (no such table: \":memory:\".PUBLIC.MISSING): "
               "SELECT * FROM missing");
  EXPECT_STREQ(VSQLExecuteText_(text, stmt, "01", insert, 2),
               "00000: INSERT INTO t (x) VALUES (?)");
  /* A part of an SQLSTATE that is not the class. */
  EXPECT_STREQ(VSQLExecuteText_(text, stmt, "0000", insert, 2),
               "00000: INSERT INTO t (x) VALUES (?)");
}
