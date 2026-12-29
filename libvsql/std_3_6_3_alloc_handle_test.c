#include "test.h"

/* 6.3 AllocHandle */

UTEST(libvsql, 6_3_alloc_handle_env) {
  SQLHENV env;

  VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_ENV, SQL_NULL_HANDLE, &env));
  EXPECT_NE(env, SQL_NULL_HANDLE);
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_ENV, env));
}

UTEST_F(env, 6_3_alloc_handle_dbc) {
  SQLHDBC dbc;

  VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_DBC, utest_fixture->env, &dbc));
  EXPECT_NE(dbc, utest_fixture->env);
  EXPECT_NE(dbc, utest_fixture->dbc);
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_DBC, dbc));
}

UTEST_F(env, 6_3_alloc_handle_unknown_type) {
  SQLINTEGER h = 123;

  VSQL_ASSERT_INVALID_HANDLE(SQLAllocHandle(7, utest_fixture->env, &h));
  EXPECT_EQ(h, 0);
}

UTEST_F(env, 6_3_alloc_handle_invalid_input_handle) {
  SQLINTEGER h = 123;

  VSQL_ASSERT_INVALID_HANDLE(
      SQLAllocHandle(SQL_HANDLE_DBC, utest_fixture->env + 1000, &h));
  EXPECT_EQ(h, 0);
}

UTEST_F(env, 6_3_alloc_handle_stmt_for_env) {
  SQLINTEGER h = 123;

  VSQL_ASSERT_INVALID_HANDLE(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->env, &h));
}

UTEST_F(env, 6_3_alloc_handle_null_output_handle) {
  VSQL_ASSERT_ERROR(SQLAllocHandle(SQL_HANDLE_DBC, utest_fixture->env, NULL));
  VSQL_ASSERT_STATE(utest_fixture->env, "HY009");
}

/* A statement needs an established connection. */
UTEST_F(env, 6_3_alloc_handle_stmt_not_connected) {
  SQLINTEGER h = 123;

  VSQL_ASSERT_ERROR(SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &h));
  EXPECT_EQ(h, 0);
  VSQL_ASSERT_STATE(utest_fixture->dbc, "08003");
}

UTEST_F(db, 6_3_alloc_handle_stmt) {
  SQLHSTMT stmt;

  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt));
  EXPECT_NE(stmt, utest_fixture->stmt);
}

/* A descriptor allocated by the application has an ALLOC_TYPE of USER. */
UTEST_F(db, 6_3_alloc_handle_desc) {
  SQLHDESC desc;
  SQLSMALLINT alloc_type = 0;

  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_DESC, utest_fixture->dbc, &desc));
  VSQL_ASSERT_SUCCESS(
      SQLGetDescField(desc, 0, SQL_DESC_ALLOC_TYPE, &alloc_type, 0, NULL));
  EXPECT_EQ(alloc_type, SQL_DESC_ALLOC_USER);
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_DESC, desc));
}

UTEST_F(env, 6_3_alloc_handle_desc_not_connected) {
  SQLINTEGER h = 123;

  VSQL_ASSERT_ERROR(SQLAllocHandle(SQL_HANDLE_DESC, utest_fixture->dbc, &h));
  EXPECT_EQ(h, 0);
  VSQL_ASSERT_STATE(utest_fixture->dbc, "08003");
}

/* A descriptor needs an allocated connection, otherwise the output handle is
 * zero. */
UTEST(libvsql, 6_3_alloc_handle_desc_unallocated_connection) {
  SQLHDESC desc = 1;

  VSQL_ASSERT_INVALID_HANDLE(SQLAllocHandle(SQL_HANDLE_DESC, 999999, &desc));
  EXPECT_EQ(desc, 0);
}

/* The OutputHandle of a statement cannot be a null pointer. */
UTEST_F(db, 6_3_alloc_handle_stmt_null_output_handle) {
  VSQL_ASSERT_ERROR(SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, NULL));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY009");
}
