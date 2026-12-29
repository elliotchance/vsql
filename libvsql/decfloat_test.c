#include "test.h"

/*
 * DECFLOAT is not in SQL/CLI 2003, so its code is SQL_DECFLOAT (26), which is
 * the code of a DECFLOAT in dynamic SQL (Table 30 of Part 2). Its PRECISION is
 * in decimal digits, and is 16 or 34.
 */

UTEST_F(db, decfloat_describe_col) {
  struct column col;
  SQLHDESC ird;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a DECFLOAT(16), b DECFLOAT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT a, b FROM t");
  VSQL_ASSERT_SUCCESS(describe(utest_fixture->stmt, 1, &col));
  EXPECT_EQ(col.type, SQL_DECFLOAT);
  EXPECT_EQ(col.size, 16);
  EXPECT_EQ(col.digits, 0);
  VSQL_ASSERT_SUCCESS(describe(utest_fixture->stmt, 2, &col));
  EXPECT_EQ(col.type, SQL_DECFLOAT);
  EXPECT_EQ(col.size, 34);

  ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);
  EXPECT_EQ(desc_short(ird, 1, SQL_DESC_TYPE), SQL_DECFLOAT);
  EXPECT_EQ(desc_short(ird, 1, SQL_DESC_PRECISION), 16);
  EXPECT_EQ(desc_short(ird, 2, SQL_DESC_PRECISION), 34);
}

UTEST_F(db, decfloat_get_data) {
  SQLCHAR s[50];
  SQLDOUBLE d = 0;

  VSQL_ASSERT_EXEC(
      utest_fixture->stmt, "00000",
      "SELECT CAST(1.25 AS DECFLOAT(16)) FROM (VALUES 1) AS t (x)");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_CHAR, s, sizeof(s), NULL));
  EXPECT_STREQ((char *)s, "1.25");
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_DOUBLE, &d, 0, NULL));
  EXPECT_EQ(d, 1.25);
}

UTEST_F(db, decfloat_bind_parameter) {
  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_CHAR,
                       SQL_DECFLOAT, 16, 0, (SQLPOINTER) "1.5", 0, NULL));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SELECT CAST(? AS DECFLOAT) + 1 FROM (VALUES 1) AS t (x)");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 2.5");
}

UTEST_F(db, decfloat_ipd_type) {
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);

  /* Setting TYPE sets the default PRECISION, which is 34. */
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ipd, 1, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_DECFLOAT), 0));
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_PRECISION), 34);

  /* The PRECISION must be 16 or 34 when the DATA_POINTER is set. */
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ipd, 1, SQL_DESC_PRECISION, SMALLINT_VALUE(16), 0));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ipd, 1, SQL_DESC_DATA_POINTER, (SQLPOINTER) "1", 0));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ipd, 1, SQL_DESC_PRECISION, SMALLINT_VALUE(20), 0));
  VSQL_ASSERT_ERROR(
      SQLSetDescField(ipd, 1, SQL_DESC_DATA_POINTER, (SQLPOINTER) "1", 0));
  VSQL_ASSERT_STATE(ipd, "HY021");
}
