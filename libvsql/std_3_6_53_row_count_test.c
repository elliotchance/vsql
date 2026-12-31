#include "test.h"

/* 6.53 RowCount */

UTEST_F(db, 6_53_row_count) {
  SQLINTEGER rows = 123;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(SQLRowCount(utest_fixture->stmt, &rows));
  EXPECT_EQ(rows, 0);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (1), (2), (3)");
  VSQL_ASSERT_SUCCESS(SQLRowCount(utest_fixture->stmt, &rows));
  EXPECT_EQ(rows, 3);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "UPDATE t SET x = 4 WHERE x > 1");
  VSQL_ASSERT_SUCCESS(SQLRowCount(utest_fixture->stmt, &rows));
  EXPECT_EQ(rows, 2);

  /* One row matches, and one is new. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "MERGE INTO t USING (VALUES 1, 5) AS s (x) ON t.x = s.x "
                   "WHEN MATCHED THEN DELETE "
                   "WHEN NOT MATCHED THEN INSERT VALUES (s.x)");
  VSQL_ASSERT_SUCCESS(SQLRowCount(utest_fixture->stmt, &rows));
  EXPECT_EQ(rows, 2);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "DELETE FROM t");
  VSQL_ASSERT_SUCCESS(SQLRowCount(utest_fixture->stmt, &rows));
  EXPECT_EQ(rows, 3);
}

/* The row count of a query is 0, no matter how many rows it has. */
UTEST_F(db, 6_53_row_count_query) {
  SQLINTEGER rows = 123;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1, 2");
  VSQL_ASSERT_SUCCESS(SQLRowCount(utest_fixture->stmt, &rows));
  EXPECT_EQ(rows, 0);
}

UTEST_F(db, 6_53_row_count_no_statement) {
  SQLINTEGER rows;

  VSQL_ASSERT_ERROR(SQLRowCount(utest_fixture->stmt, &rows));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

UTEST_F(db, 6_53_row_count_null_row_count) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(SQLRowCount(utest_fixture->stmt, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}

UTEST_F(db, 6_53_row_count_invalid_handle) {
  SQLINTEGER rows;

  VSQL_ASSERT_INVALID_HANDLE(SQLRowCount(utest_fixture->dbc, &rows));
}
