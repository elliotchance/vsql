#include "test.h"

/* 6.51 PrimaryKeys */

UTEST_F(db, 6_51_primary_keys) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a INT, b INT, PRIMARY KEY (b, a))");
  VSQL_ASSERT_SUCCESS(SQLPrimaryKeys(utest_fixture->stmt, NULL, 0, NULL, 0,
                                     (SQLCHAR *)"T", SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 4), "B,A");
  VSQL_ASSERT_SUCCESS(SQLPrimaryKeys(utest_fixture->stmt, NULL, 0, NULL, 0,
                                     (SQLCHAR *)"T", SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 5), "1,2");
  VSQL_ASSERT_SUCCESS(
      SQLPrimaryKeys(utest_fixture->stmt, (SQLCHAR *)":memory:", SQL_NTS,
                     (SQLCHAR *)"PUBLIC", SQL_NTS, (SQLCHAR *)"T", SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 6),
               "T_PRIMARY_KEY,T_PRIMARY_KEY");
}

/* The name is not a pattern, and a table without a PRIMARY KEY has no rows. */
UTEST_F(db, 6_51_primary_keys_none) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a INT PRIMARY KEY)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE u (a INT UNIQUE)");
  VSQL_ASSERT_SUCCESS(SQLPrimaryKeys(utest_fixture->stmt, NULL, 0, NULL, 0,
                                     (SQLCHAR *)"%", SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 4), "");
  VSQL_ASSERT_SUCCESS(SQLPrimaryKeys(utest_fixture->stmt, NULL, 0, NULL, 0,
                                     (SQLCHAR *)"U", SQL_NTS));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 4), "");
}

UTEST_F(db, 6_51_primary_keys_null_table) {
  VSQL_ASSERT_ERROR(
      SQLPrimaryKeys(utest_fixture->stmt, NULL, 0, NULL, 0, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}

/* The null pointers are checked before any length is read. */
UTEST_F(db, 6_51_primary_keys_null_pointer_before_length) {
  VSQL_ASSERT_ERROR(SQLPrimaryKeys(utest_fixture->stmt, NULL, 0, (SQLCHAR *)"A",
                                   -5, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");

  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_METADATA_ID,
                                     INTEGER_VALUE(SQL_TRUE), 0));
  VSQL_ASSERT_ERROR(SQLPrimaryKeys(utest_fixture->stmt, NULL, 0, (SQLCHAR *)"A",
                                   -5, (SQLCHAR *)"T", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}
