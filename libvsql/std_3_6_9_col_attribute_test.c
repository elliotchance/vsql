#include "test.h"

/* 6.9 ColAttribute */

UTEST_F(row, 6_9_col_attribute) {
  SQLCHAR name[32];
  SQLSMALLINT len;
  SQLINTEGER value = -1;

  VSQL_ASSERT_SUCCESS(SQLColAttribute(utest_fixture->stmt, COL_VARCHAR,
                                      SQL_DESC_NAME, name, sizeof(name), &len,
                                      NULL));
  EXPECT_STREQ((char *)name, "COL2");
  EXPECT_EQ(len, 4);

  VSQL_ASSERT_SUCCESS(SQLColAttribute(utest_fixture->stmt, COL_VARCHAR,
                                      SQL_DESC_LENGTH, NULL, 0, NULL, &value));
  EXPECT_EQ(value, 20);

  /* A SMALLINT field is returned as an SQLINTEGER. */
  value = -1;
  VSQL_ASSERT_SUCCESS(SQLColAttribute(utest_fixture->stmt, COL_NUMERIC,
                                      SQL_DESC_SCALE, NULL, 0, NULL, &value));
  EXPECT_EQ(value, 2);
}

/* The TYPE of a datetime is the concise code, like DescribeCol. */
UTEST_F(row, 6_9_col_attribute_type) {
  SQLINTEGER value = -1;

  VSQL_ASSERT_SUCCESS(SQLColAttribute(utest_fixture->stmt, COL_DATE,
                                      SQL_DESC_TYPE, NULL, 0, NULL, &value));
  EXPECT_EQ(value, SQL_TYPE_DATE);
  VSQL_ASSERT_SUCCESS(SQLColAttribute(utest_fixture->stmt, COL_DATE,
                                      SQL_DESC_DATETIME_INTERVAL_CODE, NULL, 0,
                                      NULL, &value));
  EXPECT_EQ(value, SQL_CODE_DATE);
}

/* A header field needs a column number, but ColAttribute does not use it. */
UTEST_F(row, 6_9_col_attribute_header) {
  SQLINTEGER value = -1;

  VSQL_ASSERT_SUCCESS(SQLColAttribute(utest_fixture->stmt, 1, SQL_DESC_COUNT,
                                      NULL, 0, NULL, &value));
  EXPECT_EQ(value, 6);
}

UTEST_F(row, 6_9_col_attribute_column_number) {
  SQLINTEGER value;

  VSQL_ASSERT_ERROR(SQLColAttribute(utest_fixture->stmt, 0, SQL_DESC_TYPE, NULL,
                                    0, NULL, &value));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07009");
  VSQL_ASSERT_NO_DATA(SQLColAttribute(utest_fixture->stmt, 7, SQL_DESC_TYPE,
                                      NULL, 0, NULL, &value));
}

UTEST_F(row, 6_9_col_attribute_invalid_field) {
  SQLINTEGER value;

  VSQL_ASSERT_ERROR(
      SQLColAttribute(utest_fixture->stmt, 1, 9999, NULL, 0, NULL, &value));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY091");

  /* ColAttribute cannot retrieve the DATA_POINTER from an IRD. */
  VSQL_ASSERT_ERROR(SQLColAttribute(
      utest_fixture->stmt, 1, SQL_DESC_DATA_POINTER, NULL, 0, NULL, &value));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY091");
}

UTEST_F(row, 6_9_col_attribute_truncated) {
  SQLCHAR name[3];
  SQLSMALLINT len;

  VSQL_ASSERT_SUCCESS_WITH_INFO(
      SQLColAttribute(utest_fixture->stmt, COL_VARCHAR, SQL_DESC_NAME, name,
                      sizeof(name), &len, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "01004");
  EXPECT_STREQ((char *)name, "CO");
  EXPECT_EQ(len, 4);
}

UTEST_F(db, 6_9_col_attribute_no_statement) {
  SQLINTEGER value;

  VSQL_ASSERT_ERROR(SQLColAttribute(utest_fixture->stmt, 1, SQL_DESC_TYPE, NULL,
                                    0, NULL, &value));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

UTEST_F(db, 6_9_col_attribute_not_a_query) {
  SQLINTEGER value;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_ERROR(SQLColAttribute(utest_fixture->stmt, 1, SQL_DESC_TYPE, NULL,
                                    0, NULL, &value));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07005");
}
