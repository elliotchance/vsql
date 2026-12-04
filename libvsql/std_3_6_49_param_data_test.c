#include "test.h"

/* 6.49 ParamData */

UTEST_F(db, 6_49_param_data) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x = 3, n = 0;
  char s[20];
  SQLPOINTER p = NULL;

  ASSERT_EQ(SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN,
                             SQL_CHAR, SQL_VARCHAR, 20, 0, s, sizeof(s),
                             &at_exec),
            SQL_SUCCESS);
  ASSERT_EQ(SQLBindParameter(utest_fixture->stmt, 2, SQL_PARAM_MODE_IN,
                             SQL_INTEGER, SQL_INTEGER, 0, 0, &x, sizeof(x),
                             NULL),
            SQL_SUCCESS);
  ASSERT_EQ(SQLBindParameter(utest_fixture->stmt, 3, SQL_PARAM_MODE_IN,
                             SQL_INTEGER, SQL_INTEGER, 0, 0, &n, sizeof(n),
                             &at_exec),
            SQL_SUCCESS);
  ASSERT_EQ(
      run_sql(utest_fixture->stmt,
              "VALUES ROW(CAST(? AS VARCHAR(20)), CAST(? AS INTEGER) + ?)"),
      SQL_NEED_DATA);

  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_NEED_DATA);
  EXPECT_TRUE(p == s);
  EXPECT_EQ(SQLPutData(utest_fixture->stmt, (SQLPOINTER) "hello", SQL_NTS),
            SQL_SUCCESS);
  EXPECT_EQ(SQLPutData(utest_fixture->stmt, (SQLPOINTER) " worldXYZ", 6),
            SQL_SUCCESS);

  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_NEED_DATA);
  EXPECT_TRUE(p == &n);
  n = 10;
  EXPECT_EQ(SQLPutData(utest_fixture->stmt, &n, 0), SQL_SUCCESS);

  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_SUCCESS);
  ASSERT_EQ(SQLFetch(utest_fixture->stmt), SQL_SUCCESS);
  EXPECT_EQ(SQLGetData(utest_fixture->stmt, 1, SQL_CHAR, s, sizeof(s), NULL),
            SQL_SUCCESS);
  EXPECT_STREQ(s, "hello world");
  EXPECT_EQ(SQLGetData(utest_fixture->stmt, 2, SQL_INTEGER, &x, 0, NULL),
            SQL_SUCCESS);
  EXPECT_EQ(x, 13);
}

UTEST_F(db, 6_49_param_data_not_deferred) {
  SQLPOINTER p;

  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");
}

/* While a parameter is deferred, you cannot use the other statement routines,
 * until Cancel cancels the statement. */
UTEST_F(db, 6_49_param_data_sequence) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x;
  SQLPOINTER p;
  SQLSMALLINT n;
  SQLHDESC ipd = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_PARAM_DESC);

  ASSERT_EQ(SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN,
                             SQL_INTEGER, SQL_INTEGER, 0, 0, &x, sizeof(x),
                             &at_exec),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"),
            SQL_NEED_DATA);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES 1"), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");
  EXPECT_EQ(SQLNumResultCols(utest_fixture->stmt, &n), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_STMT, utest_fixture->stmt), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");
  EXPECT_EQ(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "HY010");
  EXPECT_EQ(SQLGetDescField(ipd, 1, SQL_DESC_TYPE, &n, 0, NULL), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DESC, ipd, "HY010");

  /* PutData needs ParamData first. */
  EXPECT_EQ(SQLPutData(utest_fixture->stmt, &x, 0), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");
  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_NEED_DATA);
  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");

  /* An error does not end the statement. Only Cancel does. */
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES 1"), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");
  EXPECT_EQ(SQLCancel(utest_fixture->stmt), SQL_SUCCESS);
  ASSERT_EQ(SQLFreeStmt(utest_fixture->stmt, SQL_RESET_PARAMS), SQL_SUCCESS);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES 1"), SQL_SUCCESS);
}

UTEST_F(db, 6_49_param_data_cancel) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x;
  SQLPOINTER p;

  ASSERT_EQ(SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN,
                             SQL_INTEGER, SQL_INTEGER, 0, 0, &x, sizeof(x),
                             &at_exec),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"),
            SQL_NEED_DATA);
  EXPECT_EQ(SQLCancel(utest_fixture->stmt), SQL_SUCCESS);
  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");
  ASSERT_EQ(SQLFreeStmt(utest_fixture->stmt, SQL_RESET_PARAMS), SQL_SUCCESS);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES 1"), SQL_SUCCESS);
}

/* The value of a string from PutData does not end with a part of a
 * character. */
UTEST_F(db, 6_49_param_data_partial_character) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC;
  char s[10];
  SQLPOINTER p;

  ASSERT_EQ(SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN,
                             SQL_CHAR, SQL_VARCHAR, 10, 0, s, sizeof(s),
                             &at_exec),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES CAST(? AS VARCHAR(10))"),
            SQL_NEED_DATA);
  ASSERT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_NEED_DATA);
  EXPECT_EQ(SQLPutData(utest_fixture->stmt, (SQLPOINTER) "a\xe2\x82", 3),
            SQL_SUCCESS);
  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_SUCCESS);
  ASSERT_EQ(SQLFetch(utest_fixture->stmt), SQL_SUCCESS);
  EXPECT_EQ(SQLGetData(utest_fixture->stmt, 1, SQL_CHAR, s, sizeof(s), NULL),
            SQL_SUCCESS);
  EXPECT_STREQ(s, "a");
}

/* ParamData casts a deferred parameter to the type in its implementation
 * parameter descriptor. */
UTEST_F(db, 6_49_param_data_cast) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x = 1;
  char s[10];
  SQLPOINTER p;

  /* A CAST cannot change an INTEGER to a DATE. */
  ASSERT_EQ(SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN,
                             SQL_INTEGER, SQL_TYPE_DATE, 0, 0, &x, sizeof(x),
                             &at_exec),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES CAST(? AS DATE)"),
            SQL_NEED_DATA);
  ASSERT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_NEED_DATA);
  EXPECT_EQ(SQLPutData(utest_fixture->stmt, &x, 0), SQL_SUCCESS);
  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "07006");
  EXPECT_EQ(SQLCancel(utest_fixture->stmt), SQL_SUCCESS);

  /* The cast of a string to an INTEGER can fail. */
  ASSERT_EQ(SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN,
                             SQL_CHAR, SQL_INTEGER, 0, 0, s, sizeof(s),
                             &at_exec),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"),
            SQL_NEED_DATA);
  ASSERT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_NEED_DATA);
  EXPECT_EQ(SQLPutData(utest_fixture->stmt, (SQLPOINTER) "abc", SQL_NTS),
            SQL_SUCCESS);
  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "22018");
}

/* An exception condition before the last deferred parameter is complete
 * keeps the deferred parameter number. Thus, the statement waits for the
 * parameter until Cancel cancels the statement. */
UTEST_F(db, 6_49_param_data_cast_failure_stays_deferred) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC;
  char s[10];
  SQLPOINTER p;
  SQLSMALLINT n;

  ASSERT_EQ(SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN,
                             SQL_CHAR, SQL_INTEGER, 0, 0, s, sizeof(s),
                             &at_exec),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"),
            SQL_NEED_DATA);
  ASSERT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_NEED_DATA);
  EXPECT_EQ(p, (SQLPOINTER)s);
  EXPECT_EQ(SQLPutData(utest_fixture->stmt, (SQLPOINTER) "abc", SQL_NTS),
            SQL_SUCCESS);
  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "22018");

  /* Other routines are a function sequence error. */
  EXPECT_EQ(SQLNumResultCols(utest_fixture->stmt, &n), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES 1"), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");

  /* The deferred parameter still has its parameter value. Thus, PutData
   * concatenates the next piece to it, and the cast fails again. */
  EXPECT_EQ(SQLPutData(utest_fixture->stmt, (SQLPOINTER) "1", SQL_NTS),
            SQL_SUCCESS);
  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "22018");

  EXPECT_EQ(SQLCancel(utest_fixture->stmt), SQL_SUCCESS);
  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");
  ASSERT_EQ(SQLFreeStmt(utest_fixture->stmt, SQL_RESET_PARAMS), SQL_SUCCESS);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES 1"), SQL_SUCCESS);
}

/* ParamData removes the deferred parameter number before it executes the
 * statement. Thus, an exception condition from the execution ends the
 * statement. */
UTEST_F(db, 6_49_param_data_execution_failure) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x = 0;
  SQLPOINTER p;

  ASSERT_EQ(SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN,
                             SQL_INTEGER, SQL_INTEGER, 0, 0, &x, sizeof(x),
                             &at_exec),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES 1 / ?"), SQL_NEED_DATA);
  ASSERT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_NEED_DATA);
  EXPECT_EQ(SQLPutData(utest_fixture->stmt, &x, 0), SQL_SUCCESS);
  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "22012");
  EXPECT_EQ(SQLParamData(utest_fixture->stmt, &p), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "HY010");
  ASSERT_EQ(SQLFreeStmt(utest_fixture->stmt, SQL_RESET_PARAMS), SQL_SUCCESS);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES 1"), SQL_SUCCESS);
}

/* A descriptor of one connection can be the APD of a statement of a different
 * connection. You can still use the descriptor. */
UTEST_F(db, 5_11_deferred_parameter_check_other_connection) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x;
  SQLSMALLINT n;
  SQLHDBC dbc2;
  SQLHSTMT stmt2;
  SQLHDESC desc, ipd2;

  ASSERT_EQ(SQLAllocConnect(utest_fixture->env, &dbc2), SQL_SUCCESS);
  ASSERT_EQ(connect_memory(dbc2), SQL_SUCCESS);
  ASSERT_EQ(SQLAllocStmt(dbc2, &stmt2), SQL_SUCCESS);
  ASSERT_EQ(SQLAllocHandle(SQL_HANDLE_DESC, utest_fixture->dbc, &desc),
            SQL_SUCCESS);
  ASSERT_EQ(
      SQLSetStmtAttr(stmt2, SQL_ATTR_APP_PARAM_DESC, HANDLE_VALUE(desc), 0),
      SQL_SUCCESS);
  ipd2 = stmt_desc(stmt2, SQL_ATTR_IMP_PARAM_DESC);
  ASSERT_EQ(SQLBindParameter(stmt2, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                             SQL_INTEGER, 0, 0, &x, sizeof(x), &at_exec),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(stmt2, "VALUES CAST(? AS INTEGER)"), SQL_NEED_DATA);

  EXPECT_EQ(SQLGetDescField(desc, 0, SQL_DESC_COUNT, &n, 0, NULL), SQL_SUCCESS);
  EXPECT_EQ(n, 1);

  /* The IPD of the other statement is still a descriptor of its connection. */
  EXPECT_EQ(SQLGetDescField(ipd2, 0, SQL_DESC_COUNT, &n, 0, NULL), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DESC, ipd2, "HY010");
}
