#include "test.h"

/* A warning: cursor operation conflict has the name of the cursor that caused
 * it. The positioned statement or a searched statement can raise it. */
UTEST_F(db, cursor_operation_conflict) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER, y INTEGER)");
  VSQL_ASSERT_EXEC(stmt2, "00000",
                   "INSERT INTO t (x, y) VALUES (1, 10), (2, 20)");
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT * FROM t");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));

  /* There is no conflict the first time. */
  VSQL_ASSERT_EXEC(stmt2, "00000", "UPDATE t SET y = 11 WHERE CURRENT OF c1");

  /* A searched statement changes a row changed by the positioned statement. */
  VSQL_ASSERT_EXEC(stmt2, "01001", "UPDATE t SET y = 12 WHERE x = 1");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, stmt2, SQL_DIAG_CURSOR_NAME), "C1");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, stmt2, SQL_DIAG_ROW_COUNT), 1);

  /* The positioned statement changes a row that was changed. */
  VSQL_ASSERT_EXEC(stmt2, "01001", "UPDATE t SET y = 13 WHERE CURRENT OF c1");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, stmt2, SQL_DIAG_CURSOR_NAME), "C1");

  /* A searched DELETE removes the row first. Then, the positioned DELETE is a
   * conflict, not no data. */
  VSQL_ASSERT_EXEC(stmt2, "01001", "DELETE FROM t WHERE x = 1");
  VSQL_ASSERT_EXEC(stmt2, "01001", "DELETE FROM t WHERE CURRENT OF c1");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, stmt2, SQL_DIAG_ROW_COUNT), 0);

  /* Another warning from an earlier statement of the connection is not raised
   * again. */
  VSQL_ASSERT_EXEC(stmt2, "00000", "UPDATE t SET y = 21 WHERE x = 2");
}

/* The cursor can scroll back to a row that it deleted, but it cannot change
 * that row. */
UTEST_F(db, cursor_operation_conflict_scrolled_back) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO t (x) VALUES (1), (2)");
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt,
                                     SQL_ATTR_CURSOR_SCROLLABLE,
                                     INTEGER_VALUE(SQL_SCROLLABLE), 0));
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(stmt2, "00000", "DELETE FROM t WHERE CURRENT OF c1");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLFetchScroll(utest_fixture->stmt, SQL_FETCH_PRIOR, 0));

  VSQL_ASSERT_EXEC(stmt2, "24000", "DELETE FROM t WHERE CURRENT OF c1");
}
