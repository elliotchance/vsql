/* A positioned statement can raise an invalid cursor state. Then, its
 * SQL_DIAG_CURSOR_NAME is the cursor that is in the invalid state, not the
 * statement handle that executed it.
 *
 * ISO/IEC 9075-3:2003, 6.33, GetDiagField, General Rules, 12.i.iv */
#include "test.h"

/* The name is the one that SQLGetCursorName returns, not the one the engine
 * keeps (in upper case). */
UTEST_F(db, 6_33_get_diag_field_positioned_cursor_name) {
  SQLHSTMT stmt2;
  SQLCHAR name[32];
  SQLSMALLINT len;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");

  VSQL_ASSERT_EXEC(stmt2, "24000", "DELETE FROM t WHERE CURRENT OF c1");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, stmt2, SQL_DIAG_CURSOR_NAME), "c1");

  VSQL_ASSERT_EXEC(stmt2, "24000", "UPDATE t SET x = 2 WHERE CURRENT OF C1");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, stmt2, SQL_DIAG_CURSOR_NAME), "c1");

  /* The handle that raised it has its own implicit name. */
  VSQL_ASSERT_SUCCESS(SQLGetCursorName(stmt2, name, sizeof(name), &len));
  EXPECT_STRNE((const char *)name, "c1");

  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt2));
}

/* The implicit name of a cursor that was never given one. */
UTEST_F(db, 6_33_get_diag_field_positioned_cursor_implicit_name) {
  SQLHSTMT stmt2;
  SQLCHAR name[32];
  SQLSMALLINT len;
  char sql[128];

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(
      SQLGetCursorName(utest_fixture->stmt, name, sizeof(name), &len));

  snprintf(sql, sizeof(sql), "DELETE FROM t WHERE CURRENT OF %s", name);
  VSQL_ASSERT_EXEC(stmt2, "24000", sql);
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, stmt2, SQL_DIAG_CURSOR_NAME),
               (const char *)name);

  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt2));
}

/* The condition outlives the statement of the cursor, which only leaves the
 * name that the engine keeps. */
UTEST_F(db, 6_33_get_diag_field_positioned_cursor_freed) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");

  VSQL_ASSERT_EXEC(stmt2, "24000", "DELETE FROM t WHERE CURRENT OF c1");
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, utest_fixture->stmt));
  utest_fixture->stmt = stmt2;

  VSQL_ASSERT_STATE(stmt2, "24000");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, stmt2, SQL_DIAG_CURSOR_NAME), "C1");
}
