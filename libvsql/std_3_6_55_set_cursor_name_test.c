#include "test.h"

/* 6.55 SetCursorName */

UTEST_F(db, 6_55_set_cursor_name) {
  SQLCHAR name[200];

  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"  c1  ", SQL_NTS));
  VSQL_ASSERT_SUCCESS(
      SQLGetCursorName(utest_fixture->stmt, name, sizeof(name), NULL));
  EXPECT_STREQ((char *)name, "c1");

  VSQL_ASSERT_SUCCESS(SQLSetCursorName(utest_fixture->stmt,
                                       (SQLCHAR *)"\"my cursor\"", SQL_NTS));
  VSQL_ASSERT_SUCCESS(
      SQLGetCursorName(utest_fixture->stmt, name, sizeof(name), NULL));
  EXPECT_STREQ((char *)name, "\"my cursor\"");
}

/* Two statements cannot have the same name (regular identifiers are case
 * insensitive). */
UTEST_F(db, 6_55_set_cursor_name_duplicate) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_ERROR(SQLSetCursorName(stmt2, (SQLCHAR *)"C1", SQL_NTS));
  VSQL_ASSERT_STATE(stmt2, "34000");
  VSQL_ASSERT_ERROR(SQLSetCursorName(stmt2, (SQLCHAR *)"\"C1\"", SQL_NTS));
  VSQL_ASSERT_STATE(stmt2, "34000");
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt2, (SQLCHAR *)"\"c1\"", SQL_NTS));

  /* The same statement can use its own name again. */
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
}

UTEST_F(db, 6_55_set_cursor_name_invalid) {
  VSQL_ASSERT_ERROR(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"1abc", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "34000");
  VSQL_ASSERT_ERROR(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"SQL_CUR1", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "34000");
  VSQL_ASSERT_ERROR(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"SQLCUR", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "34000");
  VSQL_ASSERT_ERROR(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY090");

  /* An incomplete UTF-8 character. */
  VSQL_ASSERT_ERROR(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"a\xc3\xa9", 2));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "34000");
}

/* Only a name that you write with SQL_CUR or SQLCUR at the start is reserved.
 * Thus, a name in lower case or a delimited identifier can look like a
 * generated name. A statement without a name then gets a different generated
 * name. */
UTEST_F(db, 6_55_set_cursor_name_generated_prefix) {
  SQLHSTMT stmt2, stmt3;
  SQLCHAR name[200], expected[200];

  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"sql_curx", SQL_NTS));
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"sqlcur", SQL_NTS));

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt3));

  snprintf((char *)name, sizeof(name), "sql_cur%d", (int)stmt2);
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(utest_fixture->stmt, name, SQL_NTS));
  snprintf((char *)name, sizeof(name), "\"SQL_CUR%d_\"", (int)stmt2);
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt3, name, SQL_NTS));

  VSQL_ASSERT_SUCCESS(SQLGetCursorName(stmt2, name, sizeof(name), NULL));
  snprintf((char *)expected, sizeof(expected), "SQL_CUR%d__", (int)stmt2);
  EXPECT_STREQ((char *)name, (char *)expected);

  /* The generated name is now in use. */
  snprintf((char *)name, sizeof(name), "sql_cur%d__", (int)stmt2);
  VSQL_ASSERT_ERROR(SQLSetCursorName(stmt3, name, SQL_NTS));
  VSQL_ASSERT_STATE(stmt3, "34000");
}

UTEST_F(db, 6_55_set_cursor_name_open_cursor) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
}

/* A positioned UPDATE or DELETE of a different statement changes the current
 * row of the cursor with the name. */
UTEST_F(db, 6_55_set_cursor_name_positioned) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO t (x) VALUES (1), (2), (3)");

  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");

  /* Before the first fetch, the cursor is not on a row. */
  VSQL_ASSERT_EXEC(stmt2, "24000", "DELETE FROM t WHERE CURRENT OF c1");

  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(stmt2, "00000", "UPDATE t SET x = 10 WHERE CURRENT OF c1");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, stmt2, SQL_DIAG_DYNAMIC_FUNCTION),
               "PREPARABLE DYNAMIC UPDATE CURSOR");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, stmt2, SQL_DIAG_DYNAMIC_FUNCTION_CODE),
            55);

  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(stmt2, "00000", "DELETE FROM t WHERE CURRENT OF c1");
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, stmt2, SQL_DIAG_DYNAMIC_FUNCTION),
               "PREPARABLE DYNAMIC DELETE CURSOR");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, stmt2, SQL_DIAG_DYNAMIC_FUNCTION_CODE),
            54);

  /* After the last row, the cursor is not on a row. */
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_NO_DATA(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(stmt2, "24000", "DELETE FROM t WHERE CURRENT OF c1");

  /* You cannot use a closed cursor, but it still exists. You can execute the
   * query again. */
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(stmt2, "24000", "DELETE FROM t WHERE CURRENT OF c1");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "X: 10", "X: 3");
}

/* A cursor without a name from SetCursorName has the generated name. */
UTEST_F(db, 6_55_set_cursor_name_positioned_generated_name) {
  SQLHSTMT stmt2;
  SQLCHAR name[200];
  char sql[300];

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO t (x) VALUES (1), (2)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));

  VSQL_ASSERT_SUCCESS(
      SQLGetCursorName(utest_fixture->stmt, name, sizeof(name), NULL));
  snprintf(sql, sizeof(sql), "DELETE FROM t WHERE CURRENT OF %s", name);
  VSQL_ASSERT_EXEC(stmt2, "00000", sql);

  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "X: 2");
}

/* The current row is the CURRENT OF POSITION row of the rowset. */
UTEST_F(db, 6_55_set_cursor_name_positioned_rowset) {
  SQLHSTMT stmt2;
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO t (x) VALUES (1), (2), (3)");
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ard, 0, SQL_DESC_ARRAY_SIZE, INTEGER_VALUE(2), 0));
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt,
                                     SQL_ATTR_CURSOR_SCROLLABLE,
                                     INTEGER_VALUE(SQL_SCROLLABLE), 0));
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(
      utest_fixture->stmt, SQL_ATTR_CURRENT_OF_POSITION, INTEGER_VALUE(2), 0));
  VSQL_ASSERT_EXEC(stmt2, "00000", "DELETE FROM t WHERE CURRENT OF c1");

  /* The last rowset has only one row, so there is no second row. */
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(stmt2, "00000", "UPDATE t SET x = 30 WHERE CURRENT OF c1");
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(
      utest_fixture->stmt, SQL_ATTR_CURRENT_OF_POSITION, INTEGER_VALUE(2), 0));
  VSQL_ASSERT_EXEC(stmt2, "24000", "UPDATE t SET x = 40 WHERE CURRENT OF c1");

  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ard, 0, SQL_DESC_ARRAY_SIZE, INTEGER_VALUE(1), 0));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "X: 1", "X: 30");
}

/* A holdable cursor stays open after a commit. But you must fetch again before
 * you can change its current row. */
UTEST_F(db, 6_55_set_cursor_name_positioned_holdable) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO t (x) VALUES (1), (2)");
  VSQL_ASSERT_SUCCESS(
      SQLSetCursorName(utest_fixture->stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));

  VSQL_ASSERT_EXEC(stmt2, "24000", "DELETE FROM t WHERE CURRENT OF c1");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(stmt2, "00000", "DELETE FROM t WHERE CURRENT OF c1");

  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "X: 1");
}

/* A name longer than 128 characters is truncated, with a warning. */
UTEST_F(db, 6_55_set_cursor_name_truncated) {
  SQLCHAR name[200], got[200];

  memset(name, 'c', sizeof(name));
  VSQL_ASSERT_SUCCESS_WITH_INFO(
      SQLSetCursorName(utest_fixture->stmt, name, 130));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "01004");
  VSQL_ASSERT_SUCCESS(
      SQLGetCursorName(utest_fixture->stmt, got, sizeof(got), NULL));
  EXPECT_EQ(strlen((char *)got), 128);
}
