#include "test.h"

/* 6.47 NextResult */

UTEST_F(db, 6_47_next_result) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_NO_DATA(SQLNextResult(utest_fixture->stmt, stmt2));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_NO_DATA(SQLNextResult(utest_fixture->stmt, stmt2));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "02001");

  /* The first cursor stays open. */
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));

  VSQL_ASSERT_SUCCESS(SQLPrepare(stmt2, (SQLCHAR *)"VALUES 2", SQL_NTS));
  VSQL_ASSERT_ERROR(SQLNextResult(utest_fixture->stmt, stmt2));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_INVALID_HANDLE(
      SQLNextResult(utest_fixture->stmt, utest_fixture->dbc));
}
