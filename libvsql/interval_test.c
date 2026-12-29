#include "test.h"

/*
 * An interval is SQL_INTERVAL (10) in a descriptor, with its
 * DATETIME_INTERVAL_CODE (SQL_CODE_YEAR, ...) and DATETIME_INTERVAL_PRECISION
 * (the leading field precision). Its concise code (such as the DataType of
 * SQLDescribeCol) is SQL_INTERVAL_YEAR, ... There is no C data type for an
 * interval, so it is retrieved (and bound) as a character string.
 */

UTEST_F(db, interval_describe_col) {
  struct column col;
  SQLHDESC ird;
  SQLINTEGER n = 0;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a INTERVAL YEAR TO MONTH, b INTERVAL "
                   "DAY(3) TO SECOND(2), c INTERVAL MINUTE(4), d INTERVAL "
                   "SECOND(2, 0))");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT a, b, c, d FROM t");
  VSQL_ASSERT_SUCCESS(describe(utest_fixture->stmt, 1, &col));
  EXPECT_EQ(col.type, SQL_INTERVAL_YEAR_TO_MONTH);
  EXPECT_EQ(col.size, 6);
  EXPECT_EQ(col.digits, 0);
  VSQL_ASSERT_SUCCESS(describe(utest_fixture->stmt, 2, &col));
  EXPECT_EQ(col.type, SQL_INTERVAL_DAY_TO_SECOND);
  EXPECT_EQ(col.size, 16);
  EXPECT_EQ(col.digits, 2);
  VSQL_ASSERT_SUCCESS(describe(utest_fixture->stmt, 3, &col));
  EXPECT_EQ(col.type, SQL_INTERVAL_MINUTE);
  EXPECT_EQ(col.size, 5);
  VSQL_ASSERT_SUCCESS(describe(utest_fixture->stmt, 4, &col));
  EXPECT_EQ(col.type, SQL_INTERVAL_SECOND);
  EXPECT_EQ(col.size, 3);
  VSQL_ASSERT_SUCCESS(SQLColAttribute(utest_fixture->stmt, 2, SQL_DESC_TYPE,
                                      NULL, 0, NULL, &n));
  EXPECT_EQ(n, SQL_INTERVAL_DAY_TO_SECOND);

  ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);
  EXPECT_EQ(desc_short(ird, 1, SQL_DESC_TYPE), SQL_INTERVAL);
  EXPECT_EQ(desc_short(ird, 1, SQL_DESC_DATETIME_INTERVAL_CODE),
            SQL_CODE_YEAR_TO_MONTH);
  EXPECT_EQ(desc_int(ird, 1, SQL_DESC_DATETIME_INTERVAL_PRECISION), 2);
  EXPECT_EQ(desc_int(ird, 1, SQL_DESC_LENGTH), 6);
  EXPECT_EQ(desc_short(ird, 2, SQL_DESC_DATETIME_INTERVAL_CODE),
            SQL_CODE_DAY_TO_SECOND);
  EXPECT_EQ(desc_int(ird, 2, SQL_DESC_DATETIME_INTERVAL_PRECISION), 3);
  EXPECT_EQ(desc_short(ird, 2, SQL_DESC_PRECISION), 2);
}

/* An interval is retrieved as its literal, and only as a character string. */
UTEST_F(db, interval_get_data) {
  char s[50];
  SQLINTEGER n = 0;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES (INTERVAL '1-2' YEAR TO MONTH, INTERVAL -'3' DAY)");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_CHAR, s, sizeof(s), NULL));
  EXPECT_STREQ(s, "INTERVAL '1-02' YEAR(2) TO MONTH");
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 2, SQL_CHAR, s, sizeof(s), NULL));
  EXPECT_STREQ(s, "INTERVAL '-3' DAY(2)");

  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, 1, SQL_INTEGER, &n, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07006");
  VSQL_ASSERT_ERROR(
      SQLGetData(utest_fixture->stmt, 1, SQL_DEFAULT, s, sizeof(s), NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07002");
}

/* The leading field precision of an interval parameter comes from its length
 * in positions (ColumnSize). libvsql subtracts the positions of the other
 * fields, the fractional seconds (DecimalDigits and a period) and the sign (if
 * the value has one). */
UTEST_F(db, interval_bind_parameter) {
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_CHAR,
                                       SQL_INTERVAL_DAY_TO_SECOND, 15, 2,
                                       (SQLPOINTER) "3 04:05:06.7", 50, NULL));
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_TYPE), SQL_INTERVAL);
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_DATETIME_INTERVAL_CODE),
            SQL_CODE_DAY_TO_SECOND);
  EXPECT_EQ(desc_int(ipd, 1, SQL_DESC_LENGTH), 15);
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_PRECISION), 2);
  EXPECT_EQ(desc_int(ipd, 1, SQL_DESC_DATETIME_INTERVAL_PRECISION), 3);
  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 2, SQL_PARAM_MODE_IN, SQL_CHAR,
                       SQL_INTERVAL_YEAR, 3, 0, (SQLPOINTER) "-12", 50, NULL));
  EXPECT_EQ(desc_int(ipd, 2, SQL_DESC_DATETIME_INTERVAL_PRECISION), 2);
  EXPECT_EQ(desc_short(ipd, 2, SQL_DESC_PRECISION), 0);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "VALUES (CAST(? AS INTERVAL DAY(3) TO SECOND(2)), CAST(? "
                   "AS INTERVAL YEAR))");
  VSQL_ASSERT_ROWS(utest_fixture->stmt,
                   "COL1: INTERVAL '3 04:05:06.70' DAY(3) TO SECOND(2) "
                   "COL2: INTERVAL '-12' YEAR(2)");

  /* A number cannot be an interval. */
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_UNBIND_PARAMETERS));
  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_INTERVAL_YEAR, 3, 0, INTEGER_VALUE(1), 0, NULL));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "07006",
                   "VALUES CAST(? AS INTERVAL YEAR)");
}

UTEST_F(db, interval_set_desc_field) {
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);
  SQLHDESC apd = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_PARAM_DESC);

  /* Setting TYPE sets the leading field precision to 2. */
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(ipd, 1, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_INTERVAL), 0));
  EXPECT_EQ(desc_int(ipd, 1, SQL_DESC_DATETIME_INTERVAL_PRECISION), 2);

  /* Setting the DATETIME_INTERVAL_CODE sets the PRECISION to 6 if it has
   * seconds, otherwise 0 (zero). */
  VSQL_ASSERT_SUCCESS(SQLSetDescField(
      ipd, 1, SQL_DESC_DATETIME_INTERVAL_PRECISION, INTEGER_VALUE(5), 0));
  VSQL_ASSERT_SUCCESS(SQLSetDescField(ipd, 1, SQL_DESC_DATETIME_INTERVAL_CODE,
                                      SMALLINT_VALUE(SQL_CODE_HOUR_TO_SECOND),
                                      0));
  EXPECT_EQ(desc_int(ipd, 1, SQL_DESC_DATETIME_INTERVAL_PRECISION), 2);
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_PRECISION), 6);
  VSQL_ASSERT_SUCCESS(SQLSetDescField(ipd, 1, SQL_DESC_DATETIME_INTERVAL_CODE,
                                      SMALLINT_VALUE(SQL_CODE_MONTH), 0));
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_PRECISION), 0);

  /* The leading field precision must be 1 to 8 when the DATA_POINTER is
   * set. */
  VSQL_ASSERT_SUCCESS(SQLSetDescField(
      ipd, 1, SQL_DESC_DATETIME_INTERVAL_PRECISION, INTEGER_VALUE(9), 0));
  VSQL_ASSERT_ERROR(
      SQLSetDescField(ipd, 1, SQL_DESC_DATA_POINTER, (SQLPOINTER) "1", 0));
  VSQL_ASSERT_STATE(ipd, "HY021");

  /* An interval is not an application data type. */
  VSQL_ASSERT_ERROR(
      SQLSetDescField(apd, 1, SQL_DESC_TYPE, SMALLINT_VALUE(SQL_INTERVAL), 0));
  VSQL_ASSERT_STATE(apd, "HY004");
}

UTEST_F(db, interval_columns) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a INTERVAL YEAR(3) TO MONTH, b INTERVAL "
                   "HOUR TO SECOND(3), c INTERVAL DAY)");

#define COLUMNS(column)                                                        \
  (SQLColumns(utest_fixture->stmt, NULL, 0, NULL, 0, (SQLCHAR *)"T", SQL_NTS,  \
              NULL, 0) == SQL_SUCCESS                                          \
       ? fetch_strings(utest_fixture->stmt, column)                            \
       : "(error)")

  EXPECT_STREQ(COLUMNS(5), "107,112,103");
  EXPECT_STREQ(COLUMNS(6), "INTERVAL,INTERVAL,INTERVAL");
  EXPECT_STREQ(COLUMNS(7), "7,13,3");
  EXPECT_STREQ(COLUMNS(9), "0,3,0");
  EXPECT_STREQ(COLUMNS(14), "10,10,10");
  EXPECT_STREQ(COLUMNS(15), "7,12,3");
#undef COLUMNS
}

UTEST_F(db, interval_get_type_info) {
  VSQL_ASSERT_SUCCESS(
      SQLGetTypeInfo(utest_fixture->stmt, SQL_INTERVAL_DAY_TO_SECOND));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "INTERVAL DAY TO SECOND");
  VSQL_ASSERT_SUCCESS(
      SQLGetTypeInfo(utest_fixture->stmt, SQL_INTERVAL_DAY_TO_SECOND));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 3), "25");
  VSQL_ASSERT_SUCCESS(
      SQLGetTypeInfo(utest_fixture->stmt, SQL_INTERVAL_DAY_TO_SECOND));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 5), "' DAY TO SECOND");
  VSQL_ASSERT_SUCCESS(SQLGetTypeInfo(utest_fixture->stmt, SQL_INTERVAL_YEAR));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 16), "10");
  VSQL_ASSERT_SUCCESS(SQLGetTypeInfo(utest_fixture->stmt, SQL_INTERVAL_YEAR));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 17), "1");
  VSQL_ASSERT_SUCCESS(SQLGetTypeInfo(utest_fixture->stmt, SQL_INTERVAL_YEAR));
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 19), "8");
}

UTEST_F(db, interval_special_columns) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a INTERVAL DAY(3) TO SECOND(1) PRIMARY "
                   "KEY)");

#define SPECIAL(column)                                                        \
  (SQLSpecialColumns(utest_fixture->stmt, SQL_BEST_ROWID, NULL, 0, NULL, 0,    \
                     (SQLCHAR *)"T", SQL_NTS, SQL_SCOPE_CURROW,                \
                     SQL_NO_NULLS) == SQL_SUCCESS                              \
       ? fetch_strings(utest_fixture->stmt, column)                            \
       : "(error)")

  EXPECT_STREQ(SPECIAL(3), "110");
  EXPECT_STREQ(SPECIAL(5), "15");
#undef SPECIAL
}

/* The IPD of a dynamic parameter has the interval type of the column. */
UTEST_F(db, interval_prepare) {
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE t (a INTERVAL HOUR(4) TO MINUTE)");
  VSQL_ASSERT_SUCCESS(SQLPrepare(
      utest_fixture->stmt, (SQLCHAR *)"INSERT INTO t (a) VALUES (?)", SQL_NTS));
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_TYPE), SQL_INTERVAL);
  EXPECT_EQ(desc_short(ipd, 1, SQL_DESC_DATETIME_INTERVAL_CODE),
            SQL_CODE_HOUR_TO_MINUTE);
  EXPECT_EQ(desc_int(ipd, 1, SQL_DESC_DATETIME_INTERVAL_PRECISION), 4);
  EXPECT_EQ(desc_int(ipd, 1, SQL_DESC_LENGTH), 8);
}
