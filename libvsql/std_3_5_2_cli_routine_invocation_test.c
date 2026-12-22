#include "test.h"

/* 5.2 <CLI routine> invocation */

/* A statement that fails has no effect, even though the SQL-transaction is
 * still active. */
UTEST_F(db, 5_2_failed_statement_has_no_effect) {
  SQLINTEGER count = 0;

  ASSERT_EQ(run_sql(utest_fixture->stmt, "CREATE TABLE t (x INT)"),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "INSERT INTO t (x) VALUES (1)"),
            SQL_SUCCESS);
  EXPECT_EQ(
      run_sql(utest_fixture->stmt, "INSERT INTO t (x) VALUES (2), (1 / 0)"),
      SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "22012");
  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT COUNT(*) FROM t"),
            SQL_SUCCESS);
  ASSERT_EQ(SQLFetch(utest_fixture->stmt), SQL_SUCCESS);
  EXPECT_EQ(SQLGetData(utest_fixture->stmt, 1, SQL_INTEGER, &count, 0, NULL),
            SQL_SUCCESS);
  EXPECT_EQ(count, 1);
}

/* 5.11 Deferred parameter check: a statement can wait for the value of a
 * deferred parameter. While it waits, a routine cannot use its APD or IPD, and
 * NextResult cannot use the statement. */
UTEST_F(db, 5_11_deferred_parameter_check) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x;
  SQLSMALLINT n;
  SQLCHAR name[8];
  SQLHSTMT stmt2;
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);

  ASSERT_EQ(SQLAllocStmt(utest_fixture->dbc, &stmt2), SQL_SUCCESS);
  ASSERT_EQ(SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN,
                             SQL_INTEGER, SQL_INTEGER, 0, 0, &x, sizeof(x),
                             &at_exec),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"),
            SQL_NEED_DATA);

  EXPECT_EQ(
      SQLGetDescRec(ipd, 1, name, sizeof(name), &n, &n, &n, &x, &n, &n, &n),
      SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DESC, ipd, "HY010");
  EXPECT_EQ(
      SQLSetDescField(ipd, 1, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_INTEGER), 0),
      SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DESC, ipd, "HY010");
  EXPECT_EQ(SQLSetDescRec(ipd, 1, SQL_INTEGER, 0, 4, 0, 0, NULL, NULL, NULL),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DESC, ipd, "HY010");
  EXPECT_EQ(SQLCopyDesc(ard, ipd), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DESC, ipd, "HY010");
  EXPECT_EQ(SQLNextResult(utest_fixture->stmt, stmt2), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");

  EXPECT_EQ(SQLCancel(utest_fixture->stmt), SQL_SUCCESS);
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_STMT, stmt2), SQL_SUCCESS);
}
