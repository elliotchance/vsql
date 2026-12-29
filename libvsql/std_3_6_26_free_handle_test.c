#include "test.h"

/* 6.26 FreeHandle */

UTEST_F(db, 6_26_free_handle_unknown_type) {
  VSQL_ASSERT_INVALID_HANDLE(SQLFreeHandle(7, utest_fixture->env));
}

UTEST_F(db, 6_26_free_handle_wrong_type) {
  VSQL_ASSERT_INVALID_HANDLE(SQLFreeHandle(SQL_HANDLE_DBC, utest_fixture->env));
  VSQL_ASSERT_INVALID_HANDLE(
      SQLFreeHandle(SQL_HANDLE_DESC, utest_fixture->stmt));
}

/* FreeHandle cannot free an environment that has connections. */
UTEST_F(db, 6_26_free_handle_env_with_connections) {
  VSQL_ASSERT_ERROR(SQLFreeHandle(SQL_HANDLE_ENV, utest_fixture->env));
  VSQL_ASSERT_STATE(utest_fixture->env, "HY010");
}

/* FreeHandle cannot free an established connection. */
UTEST_F(db, 6_26_free_handle_connected) {
  VSQL_ASSERT_ERROR(SQLFreeHandle(SQL_HANDLE_DBC, utest_fixture->dbc));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY010");
}

/* FreeHandle can free a statement that has an open cursor. */
UTEST_F(db, 6_26_free_handle_open_cursor) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, utest_fixture->stmt));
  VSQL_ASSERT_INVALID_HANDLE(
      SQLFreeHandle(SQL_HANDLE_STMT, utest_fixture->stmt));
}

UTEST(libvsql, 6_26_free_handle_env_twice) {
  SQLHENV env;

  VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &env));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_ENV, env));
  VSQL_ASSERT_INVALID_HANDLE(SQLFreeHandle(SQL_HANDLE_ENV, env));
}

/* A descriptor that was allocated with a statement is freed with it. */
UTEST_F(db, 6_26_free_handle_automatic_descriptor) {
  SQLHDESC ird = stmt_desc(utest_fixture->stmt, SQL_ATTR_IMP_ROW_DESC);

  VSQL_ASSERT_ERROR(SQLFreeHandle(SQL_HANDLE_DESC, ird));
  VSQL_ASSERT_STATE(ird, "HY017");
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, utest_fixture->stmt));
  VSQL_ASSERT_INVALID_HANDLE(SQLFreeHandle(SQL_HANDLE_DESC, ird));
}

/* A statement that used a freed descriptor goes back to its own. */
UTEST_F(db, 6_26_free_handle_descriptor_in_use) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);
  SQLHDESC desc;

  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_DESC, utest_fixture->dbc, &desc));
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC,
                                     HANDLE_VALUE(desc), 0));
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(
      utest_fixture->stmt, SQL_ATTR_APP_PARAM_DESC, HANDLE_VALUE(desc), 0));
  EXPECT_EQ(stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC), desc);
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_DESC, desc));
  EXPECT_EQ(stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC), ard);
  EXPECT_NE(stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_PARAM_DESC), desc);
}

/* FreeHandle cannot free a descriptor while it is the application parameter
 * descriptor of a statement that waits for a deferred parameter. */
UTEST_F(db, 6_26_free_handle_desc_deferred_parameter) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x = 1;
  SQLHDESC desc;

  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_DESC, utest_fixture->dbc, &desc));
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(
      utest_fixture->stmt, SQL_ATTR_APP_PARAM_DESC, INTEGER_VALUE(desc), 0));
  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_INTEGER, 0, 0, &x, sizeof(x), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"));
  VSQL_ASSERT_ERROR(SQLFreeHandle(SQL_HANDLE_DESC, desc));
  VSQL_ASSERT_STATE(desc, "HY010");
  VSQL_ASSERT_SUCCESS(SQLCancel(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_DESC, desc));
}
