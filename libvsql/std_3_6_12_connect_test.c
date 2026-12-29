#include "test.h"

/* 6.12 Connect */

UTEST_F(env, 6_12_connect_invalid_handle) {
  VSQL_ASSERT_INVALID_HANDLE(
      SQLConnect(utest_fixture->env, NULL, 0, NULL, 0, NULL, 0));
}

UTEST_F(env, 6_12_connect_negative_length) {
  VSQL_ASSERT_ERROR(SQLConnect(utest_fixture->dbc, (SQLCHAR *)":memory:", -5,
                               NULL, 0, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY090");
}

/* A ServerName can be a path longer than 128 octets (#1917). */
UTEST_F(env, 6_12_connect_long_path) {
  char path[300] = "";
  SQLHSTMT stmt;
  int i;

  for (i = 0; i < 100; i++) {
    strcat(path, "./");
  }
  strcat(path, "libvsql_long_path.vsql");
  remove("libvsql_long_path.vsql");
  VSQL_ASSERT_SUCCESS(SQLConnect(utest_fixture->dbc, (SQLCHAR *)path, SQL_NTS,
                                 NULL, 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
  remove("libvsql_long_path.vsql");
  remove("libvsql_long_path.vsql.wal");
  remove("libvsql_long_path.vsql.session");
  remove("libvsql_long_path.vsql.isolation");
  remove("libvsql_long_path.vsql.isolation.queue");
}

/* The DEFAULT server cannot have a user name. */
UTEST_F(env, 6_12_connect_default_with_user_name) {
  VSQL_ASSERT_ERROR(SQLConnect(utest_fixture->dbc, NULL, 0, (SQLCHAR *)"bob",
                               SQL_NTS, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY090");
}

/* A length is used instead of the null terminator. */
UTEST_F(env, 6_12_connect_length) {
  VSQL_ASSERT_SUCCESS(SQLConnect(utest_fixture->dbc, (SQLCHAR *)":memory:xyz",
                                 8, NULL, 0, NULL, 0));
}

UTEST_F(env, 6_12_connect_already_connected) {
  VSQL_ASSERT_SUCCESS(connect_memory(utest_fixture->dbc));
  VSQL_ASSERT_ERROR(connect_memory(utest_fixture->dbc));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "08002");
}

/* There can only be one DEFAULT connection in an environment. */
UTEST_F(env, 6_12_connect_second_default) {
  SQLHDBC dbc2;

  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_DBC, utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(
      SQLConnect(utest_fixture->dbc, NULL, 0, NULL, 0, NULL, 0));
  VSQL_ASSERT_ERROR(SQLConnect(dbc2, (SQLCHAR *)"", SQL_NTS, NULL, 0, NULL, 0));
  VSQL_ASSERT_STATE(dbc2, "08002");
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_DBC, dbc2));
}

/* SQLConnect fails if it cannot open the file. */
UTEST_F(env, 6_12_connect_unable) {
  VSQL_ASSERT_ERROR(SQLConnect(utest_fixture->dbc,
                               (SQLCHAR *)"/nonexistent-vsql-dir/x.vsql",
                               SQL_NTS, NULL, 0, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "08001");
}
