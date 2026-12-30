#include "test.h"

/* 6.30 GetData */

UTEST_F(db, 6_30_get_data_not_fetched) {
  SQLINTEGER i, ind;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", ROW_SQL);
  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, COL_BIGINT, SQL_INTEGER, &i, 0, &ind));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

UTEST_F(db, 6_30_get_data_bigint) {
  SQLBIGINT i = 0;
  SQLINTEGER ind;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 9223372036854775807");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_BIGINT, &i, 0, &ind));
  EXPECT_EQ(i, 9223372036854775807);
}

UTEST_F(row, 6_30_get_data_null) {
  SQLINTEGER i, ind;

  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, COL_NULL, SQL_INTEGER, &i, 0, &ind));
  EXPECT_EQ(ind, SQL_NULL_DATA);
}

UTEST_F(row, 6_30_get_data_null_needs_indicator) {
  SQLINTEGER i;

  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, COL_NULL, SQL_INTEGER, &i, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "22002");
}

/* GetData returns a character value that is too long in pieces. */
UTEST_F(row, 6_30_get_data_pieces) {
  char buf[6];
  SQLINTEGER ind;

  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLGetData(utest_fixture->stmt, COL_VARCHAR,
                                           SQL_CHAR, buf, sizeof(buf), &ind));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "01004");
  EXPECT_STREQ(buf, "hello");
  EXPECT_EQ(ind, 11);

  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLGetData(utest_fixture->stmt, COL_VARCHAR,
                                           SQL_CHAR, buf, sizeof(buf), &ind));
  EXPECT_STREQ(buf, " worl");
  EXPECT_EQ(ind, 6);

  VSQL_ASSERT_SUCCESS(SQLGetData(utest_fixture->stmt, COL_VARCHAR, SQL_CHAR,
                                 buf, sizeof(buf), &ind));
  EXPECT_STREQ(buf, "d");
  EXPECT_EQ(ind, 1);
}

/* After the last piece, it starts again. */
UTEST_F(row, 6_30_get_data_pieces_again) {
  char buf[16];
  SQLINTEGER ind;

  VSQL_ASSERT_SUCCESS(SQLGetData(utest_fixture->stmt, COL_VARCHAR, SQL_CHAR,
                                 buf, sizeof(buf), &ind));
  VSQL_ASSERT_SUCCESS(SQLGetData(utest_fixture->stmt, COL_VARCHAR, SQL_CHAR,
                                 buf, sizeof(buf), &ind));
  EXPECT_STREQ(buf, "hello world");
}

/* The next piece of a value must have the same type as the first piece. */
UTEST_F(row, 6_30_get_data_pieces_as_integer) {
  char buf[6];
  SQLINTEGER i, ind;

  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLGetData(utest_fixture->stmt, COL_VARCHAR,
                                           SQL_CHAR, buf, sizeof(buf), &ind));
  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, COL_VARCHAR, SQL_INTEGER, &i, 0, &ind));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07009");
}

UTEST_F(row, 6_30_get_data_zero_buffer_length) {
  char buf[6];
  SQLINTEGER ind;

  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, COL_VARCHAR, SQL_CHAR, buf, 0, &ind));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY090");
}

UTEST_F(row, 6_30_get_data_double) {
  SQLDOUBLE d;
  SQLINTEGER ind;

  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, COL_DOUBLE, SQL_DOUBLE, &d, 0, &ind));
  EXPECT_EQ(d, 4.56);
  EXPECT_EQ(ind, 0);
}

UTEST_F(row, 6_30_get_data_default) {
  SQLDOUBLE d;

  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, COL_DOUBLE, SQL_DEFAULT, &d, 0, NULL));
  EXPECT_EQ(d, 4.56);
}

UTEST_F(row, 6_30_get_data_real) {
  SQLREAL r;

  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, COL_DOUBLE, SQL_REAL, &r, 0, NULL));
  EXPECT_EQ(r, (SQLREAL)4.56);
}

UTEST_F(row, 6_30_get_data_double_as_char) {
  char big[32];

  VSQL_ASSERT_SUCCESS(SQLGetData(utest_fixture->stmt, COL_DOUBLE, SQL_CHAR, big,
                                 sizeof(big), NULL));
  EXPECT_STREQ(big, "4.56E0");
}

UTEST_F(row, 6_30_get_data_bigint_as_integer) {
  SQLINTEGER i;

  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, COL_BIGINT, SQL_INTEGER, &i, 0, NULL));
  EXPECT_EQ(i, 100000);
}

UTEST_F(row, 6_30_get_data_out_of_range) {
  SQLSMALLINT s;

  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, COL_BIGINT, SQL_SMALLINT, &s, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "22003");
}

UTEST_F(row, 6_30_get_data_numeric_as_double) {
  SQLDOUBLE d;

  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, COL_NUMERIC, SQL_DOUBLE, &d, 0, NULL));
  EXPECT_EQ(d, 12.5);
}

/* GetData returns a DATE only as a string. */
UTEST_F(row, 6_30_get_data_date) {
  char big[32];
  SQLINTEGER ind;

  VSQL_ASSERT_SUCCESS(SQLGetData(utest_fixture->stmt, COL_DATE, SQL_CHAR, big,
                                 sizeof(big), &ind));
  EXPECT_STREQ(big, "DATE '2026-10-25'");
  EXPECT_EQ(ind, 17);
}

UTEST_F(row, 6_30_get_data_date_as_integer) {
  SQLINTEGER i;

  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, COL_DATE, SQL_INTEGER, &i, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07006");
}

/* A DATE does not have a C type. */
UTEST_F(row, 6_30_get_data_date_as_default) {
  SQLINTEGER i;

  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, COL_DATE, SQL_DEFAULT, &i, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07002");
}

/* Neither does a CHARACTER VARYING (only a CHARACTER). */
UTEST_F(row, 6_30_get_data_varchar_as_default) {
  char buf[20];

  VSQL_ASSERT_ERROR(SQLGetData(utest_fixture->stmt, COL_VARCHAR, SQL_DEFAULT,
                               buf, sizeof(buf), NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07002");
}

/* NUMERIC has no C data type. */
UTEST_F(row, 6_30_get_data_as_numeric) {
  SQLDOUBLE d;

  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, COL_NUMERIC, SQL_NUMERIC, &d, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY003");
}

UTEST_F(row, 6_30_get_data_column_after_last) {
  SQLINTEGER i;

  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, 7, SQL_INTEGER, &i, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07009");
}

UTEST_F(row, 6_30_get_data_null_target) {
  SQLINTEGER ind;

  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, COL_BIGINT, SQL_INTEGER, NULL, 0, &ind));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
}

/* There is no row after the last row. */
UTEST_F(row, 6_30_get_data_after_last_row) {
  SQLINTEGER i, ind;

  VSQL_ASSERT_NO_DATA(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_NO_DATA(
      SQLGetData(utest_fixture->stmt, COL_BIGINT, SQL_INTEGER, &i, 0, &ind));
}

/* SQL_ARD_TYPE uses the TYPE of the column in the ARD. */
UTEST_F(row, 6_30_get_data_ard_type) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLDOUBLE d = 0;

  VSQL_ASSERT_SUCCESS(SQLSetDescField(ard, COL_BIGINT, SQL_DESC_TYPE,
                                      SMALLINT_VALUE(SQL_DOUBLE), 0));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, COL_BIGINT, SQL_ARD_TYPE, &d, 0, NULL));
  EXPECT_EQ(d, 100000.0);
}

/* Without a record in the ARD, SQL_ARD_TYPE is SQL_DEFAULT. */
UTEST_F(row, 6_30_get_data_ard_type_no_record) {
  SQLDOUBLE d = 0;

  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, COL_DOUBLE, SQL_ARD_TYPE, &d, 0, NULL));
  EXPECT_EQ(d, 4.56);
}

/* A NUMERIC TYPE in the ARD does not have a C type. */
UTEST_F(row, 6_30_get_data_ard_type_numeric) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLDOUBLE d;

  VSQL_ASSERT_SUCCESS(SQLSetDescField(ard, COL_NUMERIC, SQL_DESC_TYPE,
                                      SMALLINT_VALUE(SQL_NUMERIC), 0));
  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, COL_NUMERIC, SQL_ARD_TYPE, &d, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07002");
}

/* The TargetType becomes the TYPE of the column in the ARD. */
UTEST_F(row, 6_30_get_data_sets_ard_type) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLINTEGER i;

  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ard, 0, SQL_DESC_COUNT, SMALLINT_VALUE(6), 0));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, COL_BIGINT, SQL_INTEGER, &i, 0, NULL));
  EXPECT_EQ(desc_short(ard, COL_BIGINT, SQL_DESC_TYPE), SQL_INTEGER);
}

/* GetData cannot get a bound column. */
UTEST_F(row, 6_30_get_data_bound_column) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLINTEGER i;

  VSQL_ASSERT_SUCCESS(SQLSetDescField(ard, COL_BIGINT, SQL_DESC_TYPE,
                                      SMALLINT_VALUE(SQL_INTEGER), 0));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ard, COL_BIGINT, SQL_DESC_DATA_POINTER, &i, 0));
  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, COL_BIGINT, SQL_INTEGER, &i, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07009");

  /* GetData can still get the columns before it. */
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, COL_DOUBLE, SQL_INTEGER, &i, 0, NULL));
}
