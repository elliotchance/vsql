#include "test.h"

/* 6.50 Prepare */

/* Prepare describes a query before it executes. */
UTEST_F(db, 6_50_prepare_describe) {
  SQLSMALLINT n = 0;
  struct column col;

  VSQL_ASSERT_SUCCESS(SQLPrepare(utest_fixture->stmt,
                                 (SQLCHAR *)"VALUES ROW(1, 'abc')", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLNumResultCols(utest_fixture->stmt, &n));
  EXPECT_EQ(n, 2);
  VSQL_ASSERT_SUCCESS(describe(utest_fixture->stmt, 2, &col));
  EXPECT_EQ(col.type, SQL_CHAR);

  /* But Fetch cannot fetch from it yet. */
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

/* The IPD describes each parameter. The position of the parameter in the
 * statement gives its type. */
UTEST_F(db, 6_50_prepare_describe_parameter) {
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);
  struct column col;

  VSQL_ASSERT_SUCCESS(
      SQLPrepare(utest_fixture->stmt,
                 (SQLCHAR *)"VALUES ROW(CAST(? AS BIGINT), "
                            "CAST(? AS VARCHAR(7)), "
                            "CAST(? AS NUMERIC(5, 2)), CAST(? AS DATE))",
                 SQL_NTS));
  EXPECT_EQ(desc_short(ipd, 0, SQL_DESC_COUNT), 4);
  EXPECT_EQ(desc_short(ipd, 0, SQL_DESC_TOP_LEVEL_COUNT), 4);
  for (SQLSMALLINT i = 1; i <= 4; i++) {
    EXPECT_EQ(desc_short(ipd, i, SQL_DESC_NULLABLE), SQL_NULLABLE);
    EXPECT_EQ(desc_short(ipd, i, SQL_DESC_UNNAMED), SQL_UNNAMED);
    EXPECT_EQ(desc_short(ipd, i, SQL_DESC_PARAMETER_MODE), SQL_PARAM_MODE_IN);
  }
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_TYPE), SQL_BIGINT);
  EXPECT_EQ(desc_short(ipd, 2, SQL_DESC_TYPE), SQL_VARCHAR);
  EXPECT_EQ(desc_int(ipd, 2, SQL_DESC_LENGTH), 7);
  EXPECT_EQ(desc_short(ipd, 3, SQL_DESC_TYPE), SQL_NUMERIC);
  EXPECT_EQ(desc_short(ipd, 3, SQL_DESC_PRECISION), 5);
  EXPECT_EQ(desc_short(ipd, 3, SQL_DESC_SCALE), 2);
  EXPECT_EQ(desc_short(ipd, 4, SQL_DESC_TYPE), SQL_DATETIME);
  EXPECT_EQ(desc_short(ipd, 4, SQL_DESC_DATETIME_INTERVAL_CODE), SQL_CODE_DATE);

  /* The IRD has the types of the parameters. */
  VSQL_ASSERT_SUCCESS(describe(utest_fixture->stmt, 1, &col));
  EXPECT_EQ(col.type, SQL_BIGINT);
}

/* The IPD has as many item descriptor areas as there are parameters. */
UTEST_F(db, 6_50_prepare_describe_parameter_count) {
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);
  SQLINTEGER x = 0;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 2,
                                       SQL_PARAM_MODE_IN, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &x, sizeof(x), NULL));
  EXPECT_EQ(desc_short(ipd, 0, SQL_DESC_COUNT), 2);
  VSQL_ASSERT_SUCCESS(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"VALUES 1", SQL_NTS));
  EXPECT_EQ(desc_short(ipd, 0, SQL_DESC_COUNT), 0);
  VSQL_ASSERT_SUCCESS(
      SQLPrepare(utest_fixture->stmt,
                 (SQLCHAR *)"VALUES ROW(1 = ?, 'a' = ?, ? = TRUE)", SQL_NTS));
  EXPECT_EQ(desc_short(ipd, 0, SQL_DESC_COUNT), 3);
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_TYPE), SQL_INTEGER);
  EXPECT_EQ(desc_short(ipd, 2, SQL_DESC_TYPE), SQL_CHAR);
  EXPECT_EQ(desc_int(ipd, 2, SQL_DESC_LENGTH), 1);
  EXPECT_EQ(desc_short(ipd, 3, SQL_DESC_TYPE), SQL_BOOLEAN);
}

/* A statement with a parameter can execute with only the APD, because Prepare
 * fills the IPD. Execute casts the value to the type of the parameter. */
UTEST_F(db, 6_50_prepare_populated_ipd) {
  SQLHDESC apd = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_PARAM_DESC);
  char s[] = "42";
  SQLINTEGER y = 0;

  VSQL_ASSERT_SUCCESS(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"VALUES 1 + ?", SQL_NTS));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(apd, 1, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_CHAR), 0));
  VSQL_ASSERT_SUCCESS(SQLSetDescField(apd, 1, SQL_DESC_DATA_POINTER, s, 0));
  VSQL_ASSERT_SUCCESS(SQLExecute(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_INTEGER, &y, 0, NULL));
  EXPECT_EQ(y, 43);
}

/* If Prepare cannot find the type of a parameter, it is a syntax error. */
UTEST_F(db, 6_50_prepare_undetermined_parameter) {
  VSQL_ASSERT_ERROR(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"VALUES ? + ?", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "42601");
}

/* The value of SET SCHEMA is a character string, whatever type the application
 * set. */
UTEST_F(db, 6_50_prepare_set_schema_parameter_type) {
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);
  SQLINTEGER x = 5;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_INTEGER,
                                       SQL_BIGINT, 0, 0, &x, sizeof(x), NULL));
  VSQL_ASSERT_SUCCESS(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"SET SCHEMA ?", SQL_NTS));
  EXPECT_EQ(desc_short(ipd, 0, SQL_DESC_COUNT), 1);
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_TYPE), SQL_VARCHAR);
}

UTEST_F(db, 6_50_prepare_syntax_error) {
  VSQL_ASSERT_ERROR(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"SELEC 1", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "42601");
  VSQL_ASSERT_ERROR(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"COMMIT", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "42000");
  VSQL_ASSERT_ERROR(SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY090");
}

/* These fail in Prepare, not in Execute. */
/* A table or column that does not exist is an error from Prepare. */
UTEST_F(db, 6_50_prepare_unknown_name) {
  VSQL_ASSERT_ERROR(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"SELECT * FROM bar", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "42P01");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE bar (x INT)");
  VSQL_ASSERT_ERROR(SQLPrepare(utest_fixture->stmt,
                               (SQLCHAR *)"INSERT INTO bar (y) VALUES (?)",
                               SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "42703");
  VSQL_ASSERT_ERROR(SQLPrepare(utest_fixture->stmt,
                               (SQLCHAR *)"SELECT x FROM bar WHERE y = ?",
                               SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "42703");
  VSQL_ASSERT_SUCCESS(SQLPrepare(utest_fixture->stmt,
                                 (SQLCHAR *)"SELECT x FROM bar WHERE x = ?",
                                 SQL_NTS));
}

UTEST_F(db, 6_50_prepare_not_preparable) {
  const char *statements[] = {
      "DECLARE c CURSOR FOR VALUES 1",
      "OPEN c",
      "FETCH NEXT FROM c",
      "CLOSE c",
      "CONNECT TO DEFAULT",
      "SET CONNECTION DEFAULT",
      "DISCONNECT CURRENT",
  };

  for (size_t i = 0; i < sizeof(statements) / sizeof(statements[0]); i++) {
    VSQL_ASSERT_ERROR(
        SQLPrepare(utest_fixture->stmt, (SQLCHAR *)statements[i], SQL_NTS));
    VSQL_ASSERT_STATE(utest_fixture->stmt, "42000");
  }
}

UTEST_F(db, 6_50_prepare_open_cursor) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"VALUES 2", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
}

/* The cursor of a positioned statement must exist. An error does not remove
 * the prepared statement that was there before. */
UTEST_F(db, 6_50_prepare_positioned_invalid_cursor) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt2, (SQLCHAR *)"VALUES 1", SQL_NTS));

  VSQL_ASSERT_ERROR(SQLPrepare(
      stmt2, (SQLCHAR *)"DELETE FROM t WHERE CURRENT OF c1", SQL_NTS));
  VSQL_ASSERT_STATE(stmt2, "34000");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, stmt2, SQL_DIAG_DYNAMIC_FUNCTION_CODE),
            54);
  VSQL_ASSERT_ERROR(SQLPrepare(
      stmt2, (SQLCHAR *)"UPDATE t SET x = 1 WHERE CURRENT OF c1", SQL_NTS));
  VSQL_ASSERT_STATE(stmt2, "34000");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, stmt2, SQL_DIAG_DYNAMIC_FUNCTION_CODE),
            55);

  /* A syntax error is the same. */
  VSQL_ASSERT_ERROR(SQLPrepare(stmt2, (SQLCHAR *)"SELEC 1", SQL_NTS));
  VSQL_ASSERT_STATE(stmt2, "42601");

  VSQL_ASSERT_SUCCESS(SQLExecute(stmt2));
  EXPECT_STREQ(fetch_strings(stmt2, 1), "1");
}

/* A prepared query that did not execute does not have a cursor yet. The
 * cursor must be of a different statement. */
UTEST_F(db, 6_50_prepare_positioned_no_cursor_yet) {
  SQLHSTMT stmt2;
  SQLHSTMT stmt = utest_fixture->stmt;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt, (SQLCHAR *)"SELECT x FROM t", SQL_NTS));
  VSQL_ASSERT_ERROR(SQLPrepare(
      stmt2, (SQLCHAR *)"DELETE FROM t WHERE CURRENT OF c1", SQL_NTS));
  VSQL_ASSERT_STATE(stmt2, "34000");

  VSQL_ASSERT_SUCCESS(SQLExecute(stmt));
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));
  VSQL_ASSERT_ERROR(SQLPrepare(
      stmt, (SQLCHAR *)"DELETE FROM t WHERE CURRENT OF c1", SQL_NTS));
  VSQL_ASSERT_STATE(stmt, "34000");
}

/* You can execute a prepared positioned statement on each row. It stays
 * prepared when the cursor closes and opens again. */
UTEST_F(db, 6_50_prepare_positioned) {
  SQLHSTMT stmt2, stmt3;
  SQLHSTMT stmt = utest_fixture->stmt;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt3));
  VSQL_ASSERT_EXEC(stmt3, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(stmt3, "00000", "INSERT INTO t (x) VALUES (1), (2)");
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt, (SQLCHAR *)"C1", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt, (SQLCHAR *)"SELECT x FROM t", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLExecute(stmt));

  VSQL_ASSERT_SUCCESS(SQLPrepare(
      stmt2, (SQLCHAR *)"UPDATE t SET x = x + 10 WHERE CURRENT OF c1",
      SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));
  VSQL_ASSERT_SUCCESS(SQLExecute(stmt2));

  /* A closed cursor is not removed. Thus, a statement can still refer to
   * it. */
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));
  VSQL_ASSERT_SUCCESS(SQLPrepare(
      stmt3, (SQLCHAR *)"DELETE FROM t WHERE CURRENT OF c1", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLExecute(stmt));
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));
  VSQL_ASSERT_SUCCESS(SQLExecute(stmt2));
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));
  VSQL_ASSERT_SUCCESS(SQLExecute(stmt3));
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));

  VSQL_ASSERT_SUCCESS(SQLExecute(stmt));
  EXPECT_STREQ(fetch_strings(stmt, 1), "21");
}

/* Prepare of a different statement on the handle removes the cursor, and the
 * prepared statements that refer to it. They do not use a later cursor with
 * the same name. */
UTEST_F(db, 6_50_prepare_positioned_destroyed) {
  SQLHSTMT stmt2, stmt3;
  SQLHSTMT stmt = utest_fixture->stmt;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt3));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO t (x) VALUES (1), (2)");
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(SQLPrepare(
      stmt2, (SQLCHAR *)"DELETE FROM t WHERE CURRENT OF c1", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt3, (SQLCHAR *)"VALUES 1", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));

  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt, (SQLCHAR *)"SELECT x FROM t", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLExecute(stmt));
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));
  VSQL_ASSERT_ERROR(SQLExecute(stmt2));
  VSQL_ASSERT_STATE(stmt2, "HY010");

  /* A statement that does not refer to it stays prepared. */
  VSQL_ASSERT_SUCCESS(SQLExecute(stmt3));

  /* The row is not deleted. */
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));
  VSQL_ASSERT_SUCCESS(SQLExecute(stmt));
  EXPECT_STREQ(fetch_strings(stmt, 1), "1,2");
}

/* These also remove a cursor: a new allocation of its statement, a free of
 * its statement, or a different name. */
UTEST_F(db, 6_50_prepare_positioned_destroyed_free) {
  SQLHSTMT stmt2, stmt3;
  SQLHSTMT stmt = utest_fixture->stmt;
  const char *sql = "DELETE FROM t WHERE CURRENT OF c1";

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INTEGER)");
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt2, (SQLCHAR *)sql, SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(stmt, SQL_REALLOCATE));
  VSQL_ASSERT_ERROR(SQLExecute(stmt2));
  VSQL_ASSERT_STATE(stmt2, "HY010");

  /* The same name does not remove it. */
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt2, (SQLCHAR *)sql, SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt, (SQLCHAR *)"C1", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt2, (SQLCHAR *)sql, SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt, (SQLCHAR *)"c2", SQL_NTS));
  VSQL_ASSERT_ERROR(SQLExecute(stmt2));
  VSQL_ASSERT_STATE(stmt2, "HY010");
  VSQL_ASSERT_ERROR(SQLPrepare(stmt2, (SQLCHAR *)sql, SQL_NTS));
  VSQL_ASSERT_STATE(stmt2, "34000");

  /* A free of a statement. */
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt3));
  VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt3, (SQLCHAR *)"c1", SQL_NTS));
  VSQL_ASSERT_EXEC(stmt3, "00000", "SELECT x FROM t");
  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt2, (SQLCHAR *)sql, SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt3));
  VSQL_ASSERT_ERROR(SQLExecute(stmt2));
  VSQL_ASSERT_STATE(stmt2, "HY010");
}
