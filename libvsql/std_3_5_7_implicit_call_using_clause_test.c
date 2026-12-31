#include "test.h"

/* 5.7 Implicit CALL USING clause */

#define CREATE_SALES "CREATE TABLE sales (region VARCHAR(10), amount INTEGER)"
#define INSERT_SALES                                                           \
  "INSERT INTO sales (region, amount) VALUES ('EU', 10), ('EU', 20)"
#define CREATE_TOTAL                                                           \
  "CREATE PROCEDURE total(IN r VARCHAR(10), OUT t INTEGER, OUT name "          \
  "VARCHAR(10)) READS SQL DATA "                                               \
  "SELECT SUM(amount), MAX(region) INTO t, name FROM sales WHERE region = r"

/* A CALL puts its output parameters into the bound variables, for ExecDirect
 * and for each Execute. */
UTEST_F(db, 5_7_call_using_out) {
  SQLHSTMT stmt = utest_fixture->stmt;
  SQLINTEGER total = -1, total_ind = -1, name_ind = -1;
  char region[10] = "EU", name[10] = "";
  SQLSMALLINT columns = -1;

  VSQL_ASSERT_EXEC(stmt, "00000", CREATE_SALES);
  VSQL_ASSERT_EXEC(stmt, "00000", INSERT_SALES);
  VSQL_ASSERT_EXEC(stmt, "00000", CREATE_TOTAL);
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 1, SQL_PARAM_MODE_IN, SQL_CHAR,
                                       SQL_VARCHAR, 10, 0, region,
                                       sizeof(region), NULL));
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 2, SQL_PARAM_MODE_OUT, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &total, sizeof(total),
                                       &total_ind));
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 3, SQL_PARAM_MODE_OUT, SQL_CHAR,
                                       SQL_VARCHAR, 10, 0, name, sizeof(name),
                                       &name_ind));
  VSQL_ASSERT_EXEC(stmt, "00000", "CALL total(?, ?, ?)");
  EXPECT_EQ(total, 30);
  EXPECT_STREQ(name, "EU");
  EXPECT_EQ(name_ind, 2);

  /* The output parameters are not result columns. */
  VSQL_ASSERT_SUCCESS(SQLNumResultCols(stmt, &columns));
  EXPECT_EQ(columns, 0);
  VSQL_ASSERT_ERROR(SQLFetch(stmt));

  /* GetParamData cannot get a bound parameter. */
  VSQL_ASSERT_ERROR(
      SQLGetParamData(stmt, 2, SQL_INTEGER, &total, 0, &total_ind));
  VSQL_ASSERT_STATE(stmt, "07009");

  VSQL_ASSERT_SUCCESS(
      SQLPrepare(stmt, (SQLCHAR *)"CALL total(?, ?, ?)", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLNumResultCols(stmt, &columns));
  EXPECT_EQ(columns, 0);
  total = -1;
  VSQL_ASSERT_SUCCESS(SQLExecute(stmt));
  EXPECT_EQ(total, 30);
  EXPECT_EQ(total_ind, 0);
  strcpy(region, "XX");
  VSQL_ASSERT_SUCCESS(SQLExecute(stmt));
  EXPECT_EQ(total_ind, SQL_NULL_DATA);
  EXPECT_EQ(name_ind, SQL_NULL_DATA);
}

/* An INOUT parameter uses the same variable for its input and its output. */
UTEST_F(db, 5_7_call_using_inout) {
  SQLHSTMT stmt = utest_fixture->stmt;
  SQLINTEGER x = 5;

  VSQL_ASSERT_EXEC(stmt, "00000", CREATE_SALES);
  VSQL_ASSERT_EXEC(stmt, "00000", INSERT_SALES);
  VSQL_ASSERT_EXEC(stmt, "00000",
                   "CREATE PROCEDURE add_total(INOUT x INTEGER) READS SQL DATA "
                   "SELECT add_total.x + SUM(amount) INTO x FROM sales");
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 1, SQL_PARAM_MODE_INOUT,
                                       SQL_INTEGER, SQL_INTEGER, 0, 0, &x,
                                       sizeof(x), NULL));
  VSQL_ASSERT_EXEC(stmt, "00000", "CALL add_total(?)");
  EXPECT_EQ(x, 35);
  VSQL_ASSERT_EXEC(stmt, "00000", "CALL add_total(?)");
  EXPECT_EQ(x, 65);

  /* A parameter with the mode IN gives its value, but does not get one. */
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &x, sizeof(x), NULL));
  VSQL_ASSERT_EXEC(stmt, "00000", "CALL add_total(?)");
  EXPECT_EQ(x, 65);

  /* An INOUT parameter must have a value. */
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 1, SQL_PARAM_MODE_OUT, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &x, sizeof(x), NULL));
  VSQL_ASSERT_EXEC(stmt, "07001", "CALL add_total(?)");
}

/* A value that cannot go into its variable is an error, and AUTOCOMMIT rolls
 * back the CALL. */
UTEST_F(db, 5_7_call_using_errors) {
  SQLHSTMT stmt = utest_fixture->stmt;
  SQLHDESC apd = stmt_desc(stmt, SQL_ATTR_APP_PARAM_DESC);
  SQLINTEGER total;
  char none[10] = "XX", name[10];

  VSQL_ASSERT_EXEC(stmt, "00000", CREATE_SALES);
  VSQL_ASSERT_EXEC(stmt, "00000", CREATE_TOTAL);
  VSQL_ASSERT_EXEC(stmt, "00000",
                   "CREATE PROCEDURE add_sale(OUT o INTEGER) MODIFIES SQL DATA "
                   "INSERT INTO sales (region, amount) VALUES ('US', 1)");
  VSQL_ASSERT_SUCCESS(SQLSetConnectAttr(utest_fixture->dbc, SQL_ATTR_AUTOCOMMIT,
                                        INTEGER_VALUE(SQL_AUTOCOMMIT_ON), 0));

  /* A NULL without an indicator. */
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 1, SQL_PARAM_MODE_OUT, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &total, sizeof(total),
                                       NULL));
  VSQL_ASSERT_EXEC(stmt, "22002", "CALL add_sale(?)");
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(stmt, SQL_UNBIND_PARAMETERS));
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT COUNT(*) FROM sales");
  VSQL_ASSERT_ROWS(stmt, "COL1: 0");

  /* A variable without a C data type. */
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 1, SQL_PARAM_MODE_IN, SQL_CHAR,
                                       SQL_VARCHAR, 10, 0, none, sizeof(none),
                                       NULL));
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 2, SQL_PARAM_MODE_OUT, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, NULL, sizeof(total),
                                       NULL));
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 3, SQL_PARAM_MODE_OUT, SQL_DEFAULT,
                                       SQL_TYPE_DATE, 10, 0, name, sizeof(name),
                                       NULL));
  VSQL_ASSERT_EXEC(stmt, "07002", "CALL total(?, ?, ?)");
  EXPECT_EQ(desc_short(apd, 0, SQL_DESC_COUNT), 3);

  /* Only a CALL has output parameters. */
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(stmt, SQL_UNBIND_PARAMETERS));
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt, 1, SQL_PARAM_MODE_OUT, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &total, sizeof(total),
                                       NULL));
  VSQL_ASSERT_EXEC(stmt, "07001", "VALUES CAST(? AS INTEGER)");
}
