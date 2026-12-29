#include "test.h"

/* 6.31 GetDescField */

/* A column that gets its name from a column reference or an AS clause is not
 * UNNAMED. */
UTEST_F(db, 6_31_get_desc_field_ird_unnamed) {
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SELECT x, x + 1, x + 2 AS y FROM (VALUES 1) AS t (x)");
  EXPECT_EQ(desc_short(ird, 1, SQL_DESC_UNNAMED), SQL_NAMED);
  EXPECT_STREQ(desc_string(ird, 2, SQL_DESC_NAME), "COL2");
  EXPECT_EQ(desc_short(ird, 2, SQL_DESC_UNNAMED), SQL_UNNAMED);
  EXPECT_EQ(desc_short(ird, 3, SQL_DESC_UNNAMED), SQL_NAMED);
}

UTEST_F(row, 6_31_get_desc_field_ird) {
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);

  EXPECT_EQ(desc_short(ird, 0, SQL_DESC_COUNT), 6);
  EXPECT_EQ(desc_short(ird, 0, SQL_DESC_TOP_LEVEL_COUNT), 6);
  EXPECT_EQ(desc_short(ird, 0, SQL_DESC_ALLOC_TYPE), SQL_DESC_ALLOC_AUTO);
  EXPECT_EQ(desc_short(ird, 0, SQL_DESC_KEY_TYPE), 0);
  EXPECT_STREQ(desc_string(ird, 0, SQL_DESC_DYNAMIC_FUNCTION), "SELECT CURSOR");
  EXPECT_EQ(desc_int(ird, 0, SQL_DESC_DYNAMIC_FUNCTION_CODE),
            SQL_DIAG_SELECT_CURSOR);

  EXPECT_EQ(desc_short(ird, COL_VARCHAR, SQL_DESC_TYPE), SQL_VARCHAR);
  EXPECT_EQ(desc_int(ird, COL_VARCHAR, SQL_DESC_LENGTH), 20);
  EXPECT_EQ(desc_int(ird, COL_VARCHAR, SQL_DESC_OCTET_LENGTH), 80);
  EXPECT_STREQ(desc_string(ird, COL_VARCHAR, SQL_DESC_NAME), "COL2");
  EXPECT_EQ(desc_short(ird, COL_VARCHAR, SQL_DESC_UNNAMED), SQL_UNNAMED);
  EXPECT_EQ(desc_short(ird, COL_VARCHAR, SQL_DESC_NULLABLE), SQL_NULLABLE);
  EXPECT_EQ(desc_int(ird, COL_VARCHAR, SQL_DESC_LEVEL), 0);
  EXPECT_EQ(desc_short(ird, COL_VARCHAR, SQL_DESC_KEY_MEMBER), 0);
  EXPECT_STREQ(desc_string(ird, COL_VARCHAR, SQL_DESC_CHARACTER_SET_CATALOG),
               ":memory:");
  EXPECT_STREQ(desc_string(ird, COL_VARCHAR, SQL_DESC_CHARACTER_SET_SCHEMA),
               "INFORMATION_SCHEMA");
  EXPECT_STREQ(desc_string(ird, COL_VARCHAR, SQL_DESC_CHARACTER_SET_NAME),
               "UTF8");
  EXPECT_STREQ(desc_string(ird, COL_VARCHAR, SQL_DESC_COLLATION_SCHEMA),
               "INFORMATION_SCHEMA");
  EXPECT_STREQ(desc_string(ird, COL_VARCHAR, SQL_DESC_COLLATION_NAME),
               "UCS_BASIC");

  EXPECT_EQ(desc_short(ird, COL_NUMERIC, SQL_DESC_TYPE), SQL_NUMERIC);
  EXPECT_EQ(desc_short(ird, COL_NUMERIC, SQL_DESC_PRECISION), 5);
  EXPECT_EQ(desc_short(ird, COL_NUMERIC, SQL_DESC_SCALE), 2);
  EXPECT_EQ(desc_short(ird, COL_NULL, SQL_DESC_PRECISION), 32);
  EXPECT_EQ(desc_short(ird, COL_DOUBLE, SQL_DESC_PRECISION), 53);

  EXPECT_EQ(desc_short(ird, COL_DATE, SQL_DESC_TYPE), SQL_DATETIME);
  EXPECT_EQ(desc_short(ird, COL_DATE, SQL_DESC_DATETIME_INTERVAL_CODE),
            SQL_CODE_DATE);
  EXPECT_EQ(desc_int(ird, COL_DATE, SQL_DESC_LENGTH), 10);
  EXPECT_EQ(desc_short(ird, COL_DATE, SQL_DESC_PRECISION), 0);
}

/* GetDescField retrieves from the IRD only the fields in Table 22, and only
 * after a statement executes. */
UTEST_F(db, 6_31_get_desc_field_ird_not_executed) {
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);
  SQLSMALLINT count;
  SQLPOINTER p;

  VSQL_ASSERT_ERROR(SQLGetDescField(ird, 0, SQL_DESC_COUNT, &count, 0, NULL));
  VSQL_ASSERT_STATE(ird, "HY007");

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(
      SQLGetDescField(ird, 1, SQL_DESC_DATA_POINTER, &p, 0, NULL));
  VSQL_ASSERT_STATE(ird, "HY091");
  VSQL_ASSERT_ERROR(
      SQLGetDescField(ird, 0, SQL_DESC_ARRAY_SIZE, &count, 0, NULL));
  VSQL_ASSERT_STATE(ird, "HY091");
}

/* A statement that is not a query has no columns. */
UTEST_F(db, 6_31_get_desc_field_ird_not_a_query) {
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  EXPECT_EQ(desc_short(ird, 0, SQL_DESC_COUNT), 0);
  EXPECT_STREQ(desc_string(ird, 0, SQL_DESC_DYNAMIC_FUNCTION), "CREATE TABLE");
}

/* The defaults from Table 23 for an ARD. */
UTEST_F(db, 6_31_get_desc_field_ard_defaults) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLPOINTER p = &p;
  SQLINTEGER i;

  EXPECT_EQ(desc_short(ard, 0, SQL_DESC_ALLOC_TYPE), SQL_DESC_ALLOC_AUTO);
  EXPECT_EQ(desc_int(ard, 0, SQL_DESC_ARRAY_SIZE), 1);
  EXPECT_EQ(desc_short(ard, 0, SQL_DESC_COUNT), 0);
  EXPECT_EQ(desc_short(ard, 0, SQL_DESC_TOP_LEVEL_COUNT), 0);
  VSQL_ASSERT_SUCCESS(
      SQLGetDescField(ard, 0, SQL_DESC_ARRAY_STATUS_POINTER, &p, 0, NULL));
  EXPECT_TRUE(p == NULL);

  /* A record that does not exist yet. */
  VSQL_ASSERT_NO_DATA(SQLGetDescField(ard, 1, SQL_DESC_TYPE, &i, 0, NULL));

  /* A new record has the defaults. */
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ard, 0, SQL_DESC_COUNT, SMALLINT_VALUE(1), 0));
  EXPECT_EQ(desc_short(ard, 1, SQL_DESC_TYPE), SQL_DEFAULT);
  EXPECT_EQ(desc_int(ard, 1, SQL_DESC_LEVEL), 0);
  VSQL_ASSERT_SUCCESS(
      SQLGetDescField(ard, 1, SQL_DESC_INDICATOR_POINTER, &p, 0, NULL));
  EXPECT_TRUE(p == NULL);
}

/* A field that was never set is undefined. */
UTEST_F(db, 6_31_get_desc_field_undefined) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);
  SQLINTEGER i;

  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ard, 0, SQL_DESC_COUNT, SMALLINT_VALUE(1), 0));
  VSQL_ASSERT_ERROR(SQLGetDescField(ard, 1, SQL_DESC_LENGTH, &i, 0, NULL));
  VSQL_ASSERT_STATE(ard, "HY091");

  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ipd, 1, SQL_DESC_NAME, (SQLPOINTER) "p", SQL_NTS));
  EXPECT_STREQ(desc_string(ipd, 1, SQL_DESC_NAME), "p");
  VSQL_ASSERT_ERROR(SQLGetDescField(ipd, 1, SQL_DESC_TYPE, &i, 0, NULL));
  VSQL_ASSERT_STATE(ipd, "HY091");
}

UTEST_F(db, 6_31_get_desc_field_dynamic_function) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  EXPECT_STREQ(desc_string(ipd, 0, SQL_DESC_DYNAMIC_FUNCTION), "CREATE TABLE");
  EXPECT_STREQ(desc_string(ard, 0, SQL_DESC_DYNAMIC_FUNCTION), "(error)");
  VSQL_ASSERT_STATE(ard, "HY091");
}

UTEST_F(row, 6_31_get_desc_field_invalid) {
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);
  SQLINTEGER i;

  VSQL_ASSERT_ERROR(SQLGetDescField(ird, 1, 9999, &i, 0, NULL));
  VSQL_ASSERT_STATE(ird, "HY091");
  VSQL_ASSERT_ERROR(SQLGetDescField(ird, 0, SQL_DESC_TYPE, &i, 0, NULL));
  VSQL_ASSERT_STATE(ird, "07009");
  VSQL_ASSERT_NO_DATA(SQLGetDescField(ird, 7, SQL_DESC_TYPE, &i, 0, NULL));
  VSQL_ASSERT_ERROR(SQLGetDescField(ird, 1, SQL_DESC_TYPE, NULL, 0, NULL));
  VSQL_ASSERT_STATE(ird, "HY009");
  VSQL_ASSERT_INVALID_HANDLE(
      SQLGetDescField(utest_fixture->stmt, 1, SQL_DESC_TYPE, &i, 0, NULL));
}

UTEST_F(row, 6_31_get_desc_field_truncated) {
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);
  SQLCHAR name[3];
  SQLINTEGER len;

  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLGetDescField(ird, COL_VARCHAR, SQL_DESC_NAME,
                                                name, sizeof(name), &len));
  VSQL_ASSERT_STATE(ird, "01004");
  EXPECT_STREQ((char *)name, "CO");
  EXPECT_EQ(len, 4);
}

/* FieldIdentifier is checked before the deferred parameter check. */
UTEST_F(db, 6_31_get_desc_field_identifier_before_deferred) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x;
  SQLSMALLINT n;
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);

  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_INTEGER, 0, 0, &x, sizeof(x), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"));
  VSQL_ASSERT_ERROR(SQLGetDescField(ipd, 1, 9999, &n, 0, NULL));
  VSQL_ASSERT_STATE(ipd, "HY091");
  VSQL_ASSERT_ERROR(SQLGetDescField(ipd, 1, SQL_DESC_TYPE, &n, 0, NULL));
  VSQL_ASSERT_STATE(ipd, "HY010");
}
