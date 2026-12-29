#include "test.h"

/* 6.20 Execute */

UTEST_F(db, 6_20_execute_not_prepared) {
  VSQL_ASSERT_ERROR(SQLExecute(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");

  /* ExecDirect does not keep a prepared statement. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_ERROR(SQLExecute(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

UTEST_F(db, 6_20_execute_open_cursor) {
  VSQL_ASSERT_SUCCESS(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"VALUES 1", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLExecute(utest_fixture->stmt));
  VSQL_ASSERT_ERROR(SQLExecute(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLExecute(utest_fixture->stmt));
}

/* The DYNAMIC_FUNCTION and ROW_COUNT are from the prepared statement. */
UTEST_F(db, 6_20_execute_diagnostics) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(SQLPrepare(utest_fixture->stmt,
                                 (SQLCHAR *)"INSERT INTO t (x) VALUES (1), (2)",
                                 SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLExecute(utest_fixture->stmt));
  EXPECT_STREQ(diag_string(SQL_HANDLE_STMT, utest_fixture->stmt,
                           SQL_DIAG_DYNAMIC_FUNCTION),
               "INSERT");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_ROW_COUNT),
            2);
}

/* Execute finds the table again. Thus, if a table is dropped after Prepare,
 * Execute returns an error. */
UTEST_F(db, 6_20_execute_error) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE bar (x INT)");
  VSQL_ASSERT_SUCCESS(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"SELECT * FROM bar", SQL_NTS));
  VSQL_ASSERT_EXEC(stmt2, "00000", "DROP TABLE bar");
  VSQL_ASSERT_ERROR(SQLExecute(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "42P01");
}

/* An execution that fails does not replace the executed statement. Thus,
   there is still a row count (of the statement that failed, which has no
   rows). */
UTEST_F(db, 6_20_execute_failed_keeps_executed) {
  SQLINTEGER rows = 123;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (x INT PRIMARY KEY)");
  VSQL_ASSERT_SUCCESS(SQLPrepare(
      utest_fixture->stmt, (SQLCHAR *)"INSERT INTO t (x) VALUES (1)", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLExecute(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLRowCount(utest_fixture->stmt, &rows));
  EXPECT_EQ(rows, 1);

  VSQL_ASSERT_ERROR(SQLExecute(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLRowCount(utest_fixture->stmt, &rows));
  EXPECT_EQ(rows, 0);
}

/* Before the execution that failed, no statement executed. Thus, there is no
   row count. */
UTEST_F(db, 6_20_execute_failed_first) {
  SQLINTEGER rows;

  VSQL_ASSERT_SUCCESS(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"VALUES 1 / 0", SQL_NTS));
  VSQL_ASSERT_ERROR(SQLExecute(utest_fixture->stmt));
  VSQL_ASSERT_ERROR(SQLRowCount(utest_fixture->stmt, &rows));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}
