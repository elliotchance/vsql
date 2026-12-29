#include "test.h"

/* 6.49 ParamData */

UTEST_F(db, 6_49_param_data) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x = 3, n = 0;
  char s[20];
  SQLPOINTER p = NULL;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_CHAR, SQL_VARCHAR,
                                       20, 0, s, sizeof(s), &at_exec));
  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 2,
                                       SQL_PARAM_MODE_IN, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &x, sizeof(x), NULL));
  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 3, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_INTEGER, 0, 0, &n, sizeof(n), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt,
              "VALUES ROW(CAST(? AS VARCHAR(20)), CAST(? AS INTEGER) + ?)"));

  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  EXPECT_TRUE(p == s);
  VSQL_ASSERT_SUCCESS(
      SQLPutData(utest_fixture->stmt, (SQLPOINTER) "hello", SQL_NTS));
  VSQL_ASSERT_SUCCESS(
      SQLPutData(utest_fixture->stmt, (SQLPOINTER) " worldXYZ", 6));

  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  EXPECT_TRUE(p == &n);
  n = 10;
  VSQL_ASSERT_SUCCESS(SQLPutData(utest_fixture->stmt, &n, 0));

  VSQL_ASSERT_SUCCESS(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_CHAR, s, sizeof(s), NULL));
  EXPECT_STREQ(s, "hello world");
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 2, SQL_INTEGER, &x, 0, NULL));
  EXPECT_EQ(x, 13);
}

UTEST_F(db, 6_49_param_data_not_deferred) {
  SQLPOINTER p;

  VSQL_ASSERT_ERROR(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

/* While a parameter is deferred, you cannot use the other statement routines,
 * until Cancel cancels the statement. */
UTEST_F(db, 6_49_param_data_sequence) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x;
  SQLPOINTER p;
  SQLSMALLINT n;
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);

  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_INTEGER, 0, 0, &x, sizeof(x), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "HY010", "VALUES 1");
  VSQL_ASSERT_ERROR(SQLNumResultCols(utest_fixture->stmt, &n));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_ERROR(SQLFreeHandle(SQL_HANDLE_STMT, utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_ERROR(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY010");
  VSQL_ASSERT_ERROR(SQLGetDescField(ipd, 1, SQL_DESC_TYPE, &n, 0, NULL));
  VSQL_ASSERT_STATE(ipd, "HY010");

  /* PutData needs ParamData first. */
  VSQL_ASSERT_ERROR(SQLPutData(utest_fixture->stmt, &x, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_ERROR(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");

  /* An error does not end the statement. Only Cancel does. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "HY010", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLCancel(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_RESET_PARAMS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
}

UTEST_F(db, 6_49_param_data_cancel) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x;
  SQLPOINTER p;

  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_INTEGER, 0, 0, &x, sizeof(x), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"));
  VSQL_ASSERT_SUCCESS(SQLCancel(utest_fixture->stmt));
  VSQL_ASSERT_ERROR(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_RESET_PARAMS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
}

/* The value of a string from PutData does not end with a part of a
 * character. */
UTEST_F(db, 6_49_param_data_partial_character) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC;
  char s[10];
  SQLPOINTER p;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_CHAR, SQL_VARCHAR,
                                       10, 0, s, sizeof(s), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS VARCHAR(10))"));
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(
      SQLPutData(utest_fixture->stmt, (SQLPOINTER) "a\xe2\x82", 3));
  VSQL_ASSERT_SUCCESS(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLGetData(utest_fixture->stmt, 1, SQL_CHAR, s, sizeof(s), NULL));
  EXPECT_STREQ(s, "a");
}

/* ParamData casts a deferred parameter to the type in its implementation
 * parameter descriptor. */
UTEST_F(db, 6_49_param_data_cast) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x = 1;
  char s[10];
  SQLPOINTER p;

  /* A CAST cannot change an INTEGER to a DATE. */
  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_TYPE_DATE, 0, 0, &x, sizeof(x), &at_exec));
  VSQL_ASSERT_NEED_DATA(run_sql(utest_fixture->stmt, "VALUES CAST(? AS DATE)"));
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(SQLPutData(utest_fixture->stmt, &x, 0));
  VSQL_ASSERT_ERROR(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "07006");
  VSQL_ASSERT_SUCCESS(SQLCancel(utest_fixture->stmt));

  /* The cast of a string to an INTEGER can fail. */
  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_CHAR, SQL_INTEGER,
                                       0, 0, s, sizeof(s), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"));
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(
      SQLPutData(utest_fixture->stmt, (SQLPOINTER) "abc", SQL_NTS));
  VSQL_ASSERT_ERROR(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "22018");
}

/* An exception condition before the last deferred parameter is complete
 * keeps the deferred parameter number. Thus, the statement waits for the
 * parameter until Cancel cancels the statement. */
UTEST_F(db, 6_49_param_data_cast_failure_stays_deferred) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC;
  char s[10];
  SQLPOINTER p;
  SQLSMALLINT n;

  VSQL_ASSERT_SUCCESS(SQLBindParameter(utest_fixture->stmt, 1,
                                       SQL_PARAM_MODE_IN, SQL_CHAR, SQL_INTEGER,
                                       0, 0, s, sizeof(s), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"));
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  EXPECT_EQ(p, (SQLPOINTER)s);
  VSQL_ASSERT_SUCCESS(
      SQLPutData(utest_fixture->stmt, (SQLPOINTER) "abc", SQL_NTS));
  VSQL_ASSERT_ERROR(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "22018");

  /* Other routines are a function sequence error. */
  VSQL_ASSERT_ERROR(SQLNumResultCols(utest_fixture->stmt, &n));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "HY010", "VALUES 1");

  /* The deferred parameter still has its parameter value. Thus, PutData
   * concatenates the next piece to it, and the cast fails again. */
  VSQL_ASSERT_SUCCESS(
      SQLPutData(utest_fixture->stmt, (SQLPOINTER) "1", SQL_NTS));
  VSQL_ASSERT_ERROR(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "22018");

  VSQL_ASSERT_SUCCESS(SQLCancel(utest_fixture->stmt));
  VSQL_ASSERT_ERROR(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_RESET_PARAMS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
}

/* ParamData removes the deferred parameter number before it executes the
 * statement. Thus, an exception condition from the execution ends the
 * statement. */
UTEST_F(db, 6_49_param_data_execution_failure) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x = 0;
  SQLPOINTER p;

  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_INTEGER, 0, 0, &x, sizeof(x), &at_exec));
  VSQL_ASSERT_NEED_DATA(run_sql(utest_fixture->stmt, "VALUES 1 / ?"));
  VSQL_ASSERT_NEED_DATA(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_SUCCESS(SQLPutData(utest_fixture->stmt, &x, 0));
  VSQL_ASSERT_ERROR(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "22012");
  VSQL_ASSERT_ERROR(SQLParamData(utest_fixture->stmt, &p));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(utest_fixture->stmt, SQL_RESET_PARAMS));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
}

/* A descriptor of one connection can be the APD of a statement of a different
 * connection. You can still use the descriptor. */
UTEST_F(db, 5_11_deferred_parameter_check_other_connection) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x;
  SQLSMALLINT n;
  SQLHDBC dbc2;
  SQLHSTMT stmt2;
  SQLHDESC desc, ipd2;

  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc2, &stmt2));
  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_DESC, utest_fixture->dbc, &desc));
  VSQL_ASSERT_SUCCESS(
      SQLSetStmtAttr(stmt2, SQL_ATTR_APP_PARAM_DESC, HANDLE_VALUE(desc), 0));
  ipd2 = stmt_desc(stmt2, SQL_ATTR_IMP_PARAM_DESC);
  VSQL_ASSERT_SUCCESS(SQLBindParameter(stmt2, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                                       SQL_INTEGER, 0, 0, &x, sizeof(x),
                                       &at_exec));
  VSQL_ASSERT_NEED_DATA(run_sql(stmt2, "VALUES CAST(? AS INTEGER)"));

  VSQL_ASSERT_SUCCESS(SQLGetDescField(desc, 0, SQL_DESC_COUNT, &n, 0, NULL));
  EXPECT_EQ(n, 1);

  /* The IPD of the other statement is still a descriptor of its connection. */
  VSQL_ASSERT_ERROR(SQLGetDescField(ipd2, 0, SQL_DESC_COUNT, &n, 0, NULL));
  VSQL_ASSERT_STATE(ipd2, "HY010");
}
