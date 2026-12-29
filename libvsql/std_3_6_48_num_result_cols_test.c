#include "test.h"

/* 6.48 NumResultCols */

UTEST_F(db, 6_48_num_result_cols) {
  SQLSMALLINT columns = 123;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (x INT, y INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT * FROM t");
  VSQL_ASSERT_SUCCESS(SQLNumResultCols(utest_fixture->stmt, &columns));
  EXPECT_EQ(columns, 2);
}

UTEST_F(db, 6_48_num_result_cols_no_statement) {
  SQLSMALLINT columns = 123;

  VSQL_ASSERT_ERROR(SQLNumResultCols(utest_fixture->stmt, &columns));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

UTEST_F(db, 6_48_num_result_cols_not_a_query) {
  SQLSMALLINT columns = 123;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (x INT, y INT)");
  VSQL_ASSERT_SUCCESS(SQLNumResultCols(utest_fixture->stmt, &columns));
  EXPECT_EQ(columns, 0);
}

UTEST_F(db, 6_48_num_result_cols_null_column_count) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (x INT, y INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT * FROM t");
  VSQL_ASSERT_ERROR(SQLNumResultCols(utest_fixture->stmt, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}

/* The IRD still describes the columns after the cursor is closed. */
UTEST_F(row, 6_48_num_result_cols_closed_cursor) {
  SQLSMALLINT columns = 0;

  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLNumResultCols(utest_fixture->stmt, &columns));
  EXPECT_EQ(columns, 6);
}
