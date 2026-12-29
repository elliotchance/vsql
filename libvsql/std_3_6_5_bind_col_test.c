#include "test.h"

/* 6.5 BindCol */

UTEST_F(db, 6_5_bind_col) {
  SQLINTEGER x, ind;
  char s[10];
  SQLINTEGER len;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES ROW(1, 'a'), ROW(2, 'bc')");
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 1, SQL_INTEGER, &x, sizeof(x), &ind));
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 2, SQL_CHAR, s, sizeof(s), &len));

  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  EXPECT_EQ(x, 1);
  EXPECT_EQ(ind, 0);
  EXPECT_STREQ(s, "a ");
  EXPECT_EQ(len, 2);

  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  EXPECT_EQ(x, 2);
  EXPECT_STREQ(s, "bc");
  EXPECT_EQ(len, 2);

  VSQL_ASSERT_NO_DATA(SQLFetch(utest_fixture->stmt));
}

/* BindCol sets the record of the column in the ARD. */
UTEST_F(db, 6_5_bind_col_ard) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLDOUBLE d;
  SQLINTEGER ind;
  SQLPOINTER p;

  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 3, SQL_DOUBLE, &d, sizeof(d), &ind));
  EXPECT_EQ(desc_short(ard, 0, SQL_DESC_COUNT), 3);
  EXPECT_EQ(desc_short(ard, 3, SQL_DESC_TYPE), SQL_DOUBLE);
  EXPECT_EQ(desc_int(ard, 3, SQL_DESC_OCTET_LENGTH), (SQLINTEGER)sizeof(d));
  VSQL_ASSERT_SUCCESS(
      SQLGetDescField(ard, 3, SQL_DESC_DATA_POINTER, &p, 0, NULL));
  EXPECT_TRUE(p == &d);
  VSQL_ASSERT_SUCCESS(
      SQLGetDescField(ard, 3, SQL_DESC_INDICATOR_POINTER, &p, 0, NULL));
  EXPECT_TRUE(p == &ind);
  VSQL_ASSERT_SUCCESS(
      SQLGetDescField(ard, 3, SQL_DESC_OCTET_LENGTH_POINTER, &p, 0, NULL));
  EXPECT_TRUE(p == &ind);

  /* A null TargetValue unbinds the column. */
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 3, SQL_DOUBLE, NULL, sizeof(d), NULL));
  VSQL_ASSERT_SUCCESS(
      SQLGetDescField(ard, 3, SQL_DESC_DATA_POINTER, &p, 0, NULL));
  EXPECT_TRUE(p == NULL);
}

UTEST_F(db, 6_5_bind_col_invalid) {
  SQLINTEGER x;

  VSQL_ASSERT_ERROR(
      SQLBindCol(utest_fixture->stmt, 0, SQL_INTEGER, &x, sizeof(x), NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07009");
  VSQL_ASSERT_ERROR(
      SQLBindCol(utest_fixture->stmt, 1, SQL_NUMERIC, &x, sizeof(x), NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY003");
  VSQL_ASSERT_ERROR(
      SQLBindCol(utest_fixture->stmt, 1, SQL_VARCHAR, &x, sizeof(x), NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY003");
  VSQL_ASSERT_ERROR(
      SQLBindCol(utest_fixture->stmt, 1, SQL_INTEGER, &x, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY090");
  VSQL_ASSERT_INVALID_HANDLE(
      SQLBindCol(utest_fixture->dbc, 1, SQL_INTEGER, &x, 4, NULL));
}

/* SQL_DEFAULT is the type of the column, which needs a C type. */
UTEST_F(db, 6_5_bind_col_default) {
  SQLDOUBLE d = 0;
  char s[10];

  VSQL_ASSERT_EXEC(
      utest_fixture->stmt, "00000",
      "VALUES ROW(CAST(1.5 AS DOUBLE PRECISION), DATE '2026-10-26'), "
      "ROW(CAST(2.5 AS DOUBLE PRECISION), DATE '2026-10-27')");
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 1, SQL_DEFAULT, &d, sizeof(d), NULL));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  EXPECT_EQ(d, 1.5);

  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 2, SQL_DEFAULT, s, sizeof(s), NULL));
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07002");
}

/* A bound column after the last column of the cursor. */
UTEST_F(db, 6_5_bind_col_after_last) {
  SQLINTEGER x;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(
      SQLBindCol(utest_fixture->stmt, 2, SQL_INTEGER, &x, sizeof(x), NULL));
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07009");
}
