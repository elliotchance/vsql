#include "test.h"

/* 6.52 PutData */

/* PutData cannot give a number in pieces. */
UTEST_F(db, 6_52_put_data_pieces) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x = 1;
  SQLPOINTER p;

  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_INTEGER, 0, 0, &x, sizeof(x), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"));
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(SQLPutData(utest_fixture->stmt, &x, 0));
  VSQL_ASSERT_ERROR(SQLPutData(utest_fixture->stmt, &x, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY019");
}

/* PutData can give a NULL, but not in pieces. */
UTEST_F(db, 6_52_put_data_null) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC;
  char s[10];
  SQLPOINTER p;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_CHAR, SQL_VARCHAR,
                                       10, 0, s, sizeof(s), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS VARCHAR(10)) IS NULL"));
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(SQLPutData(utest_fixture->stmt, NULL, SQL_NULL_DATA));
  VSQL_ASSERT_SUCCESS(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_CHAR, s, sizeof(s), NULL));
  EXPECT_STREQ(s, "TRUE");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));

  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS VARCHAR(10)) IS NULL"));
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(
      SQLPutData(utest_fixture->stmt, (SQLPOINTER) "a", SQL_NTS));
  VSQL_ASSERT_ERROR(SQLPutData(utest_fixture->stmt, NULL, SQL_NULL_DATA));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY020");
  VSQL_ASSERT_ERROR(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

UTEST_F(db, 6_52_put_data_not_deferred) {
  SQLINTEGER x = 1;

  VSQL_ASSERT_ERROR(SQLPutData(utest_fixture->stmt, &x, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

/* A piece can end with a part of a character, and the next piece completes
 * the character. But a string that is not valid UTF-8 is an error. */
UTEST_F(db, 6_52_put_data_partial_character) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC;
  char s[10];
  SQLPOINTER p;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_CHAR, SQL_VARCHAR,
                                       10, 0, s, sizeof(s), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS VARCHAR(10))"));
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(SQLPutData(utest_fixture->stmt, (SQLPOINTER) "a\xc3", 2));
  VSQL_ASSERT_SUCCESS(SQLPutData(utest_fixture->stmt, (SQLPOINTER) "\xa9", 1));
  VSQL_ASSERT_ERROR(SQLPutData(utest_fixture->stmt, (SQLPOINTER) "\xff", 1));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07001");
  VSQL_ASSERT_SUCCESS(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_CHAR, s, sizeof(s), NULL));
  EXPECT_STREQ(s, "a\xc3\xa9");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));

  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS VARCHAR(10))"));
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_ERROR(SQLPutData(utest_fixture->stmt, (SQLPOINTER) "\xff", 1));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07001");
}

/* PutData cannot add a string after a NULL. The length of a string cannot be
 * negative (but it can be SQL_NTS). */
UTEST_F(db, 6_52_put_data_after_null) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC;
  char s[10];
  SQLPOINTER p;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_CHAR, SQL_VARCHAR,
                                       10, 0, s, sizeof(s), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS VARCHAR(10))"));
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_ERROR(SQLPutData(utest_fixture->stmt, (SQLPOINTER) "a", -5));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY090");
  VSQL_ASSERT_SUCCESS(SQLPutData(utest_fixture->stmt, NULL, SQL_NULL_DATA));
  VSQL_ASSERT_ERROR(SQLPutData(utest_fixture->stmt, (SQLPOINTER) "a", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY020");
  VSQL_ASSERT_ERROR(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}
