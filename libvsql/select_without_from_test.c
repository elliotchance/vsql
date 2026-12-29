#include "test.h"

/* You can prepare and describe a SELECT without a FROM clause (V201-01)
 * before you execute it. */
UTEST_F(db, select_without_from_prepare) {
  struct column col;
  SQLSMALLINT columns = 0;

  VSQL_ASSERT_SUCCESS(SQLPrepare(utest_fixture->stmt,
                                 (SQLCHAR *)"SELECT 1 + 2 AS x, 'a'", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLNumResultCols(utest_fixture->stmt, &columns));
  EXPECT_EQ(columns, 2);
  VSQL_ASSERT_SUCCESS(describe(utest_fixture->stmt, 1, &col));
  EXPECT_STREQ((char *)col.name, "X");
  VSQL_ASSERT_SUCCESS(describe(utest_fixture->stmt, 2, &col));
  EXPECT_STREQ((char *)col.name, "COL2");

  VSQL_ASSERT_SUCCESS(SQLExecute(utest_fixture->stmt));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 2), "a");
}

UTEST_F(db, select_without_from_parameter) {
  SQLINTEGER x = 7, y = 0;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &x, sizeof(x), NULL));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT ? + 1");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_INTEGER, &y, 0, NULL));
  EXPECT_EQ(y, 8);
  VSQL_ASSERT_NO_DATA(SQLFetch(utest_fixture->stmt));
}
