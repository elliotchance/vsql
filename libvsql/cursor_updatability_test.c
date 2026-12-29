#include "test.h"

/* A query can end with an <updatability clause>, which applies to the cursor
 * that it opens. A positioned statement cannot change a FOR READ ONLY cursor,
 * also when the query is simply updatable.
 *
 * ISO/IEC 9075-2:2023, 14.3, <cursor specification>, Syntax Rules, 6.b
 * ISO/IEC 9075-2:2023, 14.8, <delete statement: positioned>, Syntax Rules, 4
 */
UTEST_F(db, cursor_updatability_read_only) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER, y INTEGER)");
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO t (x, y) VALUES (1, 10)");
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SELECT x, y FROM t FOR READ ONLY");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_DYNAMIC_FUNCTION),
               "SELECT CURSOR");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));

  VSQL_ASSERT_EXEC(stmt2, "34000", "DELETE FROM t WHERE CURRENT OF c1");
  VSQL_ASSERT_EXEC(stmt2, "34000", "UPDATE t SET y = 1 WHERE CURRENT OF c1");
}

/* FOR UPDATE OF limits the columns that a positioned UPDATE can set. You can
 * prepare the query, and FOR UPDATE makes an ordered query updatable.
 *
 * ISO/IEC 9075-2:2023, 14.3, <cursor specification>, Syntax Rules, 6.a and 9
 */
UTEST_F(db, cursor_updatability_for_update_of) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER, y INTEGER)");
  VSQL_ASSERT_EXEC(stmt2, "00000",
                   "INSERT INTO t (x, y) VALUES (1, 10), (2, 20)");
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLPrepare(
      utest_fixture->stmt,
      (SQLCHAR *)"SELECT x, y FROM t ORDER BY x FOR UPDATE OF y", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLExecute(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));

  VSQL_ASSERT_EXEC(stmt2, "42601", "UPDATE t SET x = 5 WHERE CURRENT OF c1");
  VSQL_ASSERT_EXEC(stmt2, "00000", "UPDATE t SET y = 11 WHERE CURRENT OF c1");

  /* A query that is not simply updatable cannot be FOR UPDATE. */
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42601",
                   "SELECT x FROM t GROUP BY x FOR UPDATE");

  VSQL_ASSERT_EXEC(stmt2, "00000", "SELECT x, y FROM t ORDER BY x");
  EXPECT_STREQ(fetch_strings(stmt2, 2), "11,20");
}

/* A closed cursor exists until you free the statement (or change its cursor
 * name). Thus, a positioned statement is an invalid cursor state, not an
 * invalid cursor name. A query can then open the cursor again.
 *
 * ISO/IEC 9075-2:2023, 15.6, Effect of a positioned delete, General Rules, 6
 * ISO/IEC 9075-2:2023, 15.7, Effect of a positioned update, General Rules, 6
 */
UTEST_F(db, cursor_updatability_closed_cursor) {
  SQLHSTMT stmt2;
  SQLHSTMT stmt = utest_fixture->stmt;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO t (x) VALUES (1)");
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt, (SQLCHAR *)"SELECT x FROM t", SQL_NTS));

  VSQL_ASSERT_SUCCESS(SQLExecute(stmt));
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));
  VSQL_ASSERT_EXEC(stmt2, "24000", "DELETE FROM t WHERE CURRENT OF c1");

  VSQL_ASSERT_SUCCESS(SQLExecute(stmt));
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(stmt, SQL_CLOSE));
  VSQL_ASSERT_EXEC(stmt2, "24000", "UPDATE t SET x = 2 WHERE CURRENT OF c1");

  /* When you execute the statement again, it opens the cursor again. */
  VSQL_ASSERT_SUCCESS(SQLExecute(stmt));
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));
  VSQL_ASSERT_EXEC(stmt2, "00000", "UPDATE t SET x = 2 WHERE CURRENT OF c1");

  /* A new name destroys the cursor. */
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt, (SQLCHAR *)"c2", SQL_NTS));
  VSQL_ASSERT_EXEC(stmt2, "34000", "DELETE FROM t WHERE CURRENT OF c1");
}

/* The end of the SQL-transaction closes the cursor. Then, SQLExecDirect of a
 * positioned statement on the cursor is also an invalid cursor state. */
UTEST_F(db, cursor_updatability_closed_by_rollback) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO t (x) VALUES (1)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt,
                                     SQL_ATTR_CURSOR_HOLDABLE,
                                     INTEGER_VALUE(SQL_NONHOLDABLE), 0));
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));

  VSQL_ASSERT_EXEC(stmt2, "24000", "DELETE FROM t WHERE CURRENT OF c1");
}
