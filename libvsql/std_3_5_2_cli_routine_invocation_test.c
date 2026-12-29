#include "test.h"

/* 5.2 <CLI routine> invocation */

/* A statement that fails has no effect, even though the SQL-transaction is
 * still active. */
UTEST_F(db, 5_2_failed_statement_has_no_effect) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (1)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "22012",
                   "INSERT INTO t (x) VALUES (2), (1 / 0)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT COUNT(*) FROM t");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 1");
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

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_INTEGER, 0, 0, &x, sizeof(x), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"));

  VSQL_ASSERT_ERROR(
      SQLGetDescRec(ipd, 1, name, sizeof(name), &n, &n, &n, &x, &n, &n, &n));
  VSQL_ASSERT_STATE(ipd, "HY010");
  VSQL_ASSERT_ERROR(
      SQLSetDescField(ipd, 1, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_INTEGER), 0));
  VSQL_ASSERT_STATE(ipd, "HY010");
  VSQL_ASSERT_ERROR(
      SQLSetDescRec(ipd, 1, SQL_INTEGER, 0, 4, 0, 0, NULL, NULL, NULL));
  VSQL_ASSERT_STATE(ipd, "HY010");
  VSQL_ASSERT_ERROR(SQLCopyDesc(ard, ipd));
  VSQL_ASSERT_STATE(ipd, "HY010");
  VSQL_ASSERT_ERROR(SQLNextResult(utest_fixture->stmt, stmt2));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");

  VSQL_ASSERT_SUCCESS(SQLCancel(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt2));
}
