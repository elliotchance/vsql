#include "test.h"

/* 6.46 MoreResults */

/* A query has only one result set, which is closed. */
UTEST_F(db, 6_46_more_results) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_NO_DATA(SQLMoreResults(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "02001");
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
}

UTEST_F(db, 6_46_more_results_not_executed) {
  VSQL_ASSERT_NO_DATA(SQLMoreResults(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "02001");
}

UTEST_F(db, 6_46_more_results_not_a_query) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_ERROR(SQLMoreResults(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}
