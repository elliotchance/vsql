#include "test.h"

/* 6.13 CopyDesc */

UTEST_F(row, 6_13_copy_desc) {
  SQLHDESC desc;

  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_DESC, utest_fixture->dbc, &desc));
  VSQL_ASSERT_SUCCESS(
      SQLCopyDesc(stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC), desc));
  EXPECT_EQ(desc_short(desc, 0, SQL_DESC_COUNT), 6);
  EXPECT_EQ(desc_short(desc, COL_DOUBLE, SQL_DESC_TYPE), SQL_DOUBLE);
  EXPECT_STREQ(desc_string(desc, COL_VARCHAR, SQL_DESC_NAME), "COL2");
  EXPECT_EQ(desc_short(desc, 0, SQL_DESC_ALLOC_TYPE), SQL_DESC_ALLOC_USER);
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_DESC, desc));
}

/* The target replaces all of its records. */
UTEST_F(db, 6_13_copy_desc_replaces) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLHDESC desc;

  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_DESC, utest_fixture->dbc, &desc));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(desc, 3, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_INTEGER), 0));
  VSQL_ASSERT_SUCCESS(SQLCopyDesc(ard, desc));
  EXPECT_EQ(desc_short(desc, 0, SQL_DESC_COUNT), 0);
  EXPECT_EQ(desc_short(ard, 0, SQL_DESC_ALLOC_TYPE), SQL_DESC_ALLOC_AUTO);
}

UTEST_F(row, 6_13_copy_desc_to_ird) {
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);

  VSQL_ASSERT_ERROR(
      SQLCopyDesc(stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC), ird));
  VSQL_ASSERT_STATE(ird, "HY016");
}

UTEST_F(db, 6_13_copy_desc_invalid_handle) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);

  VSQL_ASSERT_INVALID_HANDLE(SQLCopyDesc(utest_fixture->stmt, ard));
  VSQL_ASSERT_INVALID_HANDLE(SQLCopyDesc(ard, utest_fixture->stmt));
}
