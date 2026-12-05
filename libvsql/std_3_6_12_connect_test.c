#include "test.h"

/* 6.12 Connect */

UTEST_F(env, 6_12_connect_invalid_handle) {
  EXPECT_EQ(SQLConnect(utest_fixture->env, NULL, 0, NULL, 0, NULL, 0),
            SQL_INVALID_HANDLE);
}

UTEST_F(env, 6_12_connect_negative_length) {
  EXPECT_EQ(SQLConnect(utest_fixture->dbc, (SQLCHAR *)":memory:", -5, NULL, 0,
                       NULL, 0),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "HY090");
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
  ASSERT_EQ(SQLConnect(utest_fixture->dbc, (SQLCHAR *)path, SQL_NTS, NULL, 0,
                       NULL, 0),
            SQL_SUCCESS);
  ASSERT_EQ(SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt),
            SQL_SUCCESS);
  EXPECT_EQ(run_sql(stmt, "CREATE TABLE t (x INT)"), SQL_SUCCESS);
  EXPECT_EQ(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT),
            SQL_SUCCESS);
  ASSERT_EQ(SQLFreeHandle(SQL_HANDLE_STMT, stmt), SQL_SUCCESS);
  EXPECT_EQ(SQLDisconnect(utest_fixture->dbc), SQL_SUCCESS);
  remove("libvsql_long_path.vsql");
  remove("libvsql_long_path.vsql.wal");
  remove("libvsql_long_path.vsql.session");
  remove("libvsql_long_path.vsql.isolation");
  remove("libvsql_long_path.vsql.isolation.queue");
}

/* The DEFAULT server cannot have a user name. */
UTEST_F(env, 6_12_connect_default_with_user_name) {
  EXPECT_EQ(SQLConnect(utest_fixture->dbc, NULL, 0, (SQLCHAR *)"bob", SQL_NTS,
                       NULL, 0),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "HY090");
}

/* A length is used instead of the null terminator. */
UTEST_F(env, 6_12_connect_length) {
  EXPECT_EQ(SQLConnect(utest_fixture->dbc, (SQLCHAR *)":memory:xyz", 8, NULL, 0,
                       NULL, 0),
            SQL_SUCCESS);
}

UTEST_F(env, 6_12_connect_already_connected) {
  EXPECT_EQ(connect_memory(utest_fixture->dbc), SQL_SUCCESS);
  EXPECT_EQ(connect_memory(utest_fixture->dbc), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "08002");
}

/* There can only be one DEFAULT connection in an environment. */
UTEST_F(env, 6_12_connect_second_default) {
  SQLHDBC dbc2;

  EXPECT_EQ(SQLAllocHandle(SQL_HANDLE_DBC, utest_fixture->env, &dbc2),
            SQL_SUCCESS);
  EXPECT_EQ(SQLConnect(utest_fixture->dbc, NULL, 0, NULL, 0, NULL, 0),
            SQL_SUCCESS);
  EXPECT_EQ(SQLConnect(dbc2, (SQLCHAR *)"", SQL_NTS, NULL, 0, NULL, 0),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc2, "08002");
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_DBC, dbc2), SQL_SUCCESS);
}

/* SQLConnect fails if it cannot open the file. */
UTEST_F(env, 6_12_connect_unable) {
  EXPECT_EQ(SQLConnect(utest_fixture->dbc,
                       (SQLCHAR *)"/nonexistent-vsql-dir/x.vsql", SQL_NTS, NULL,
                       0, NULL, 0),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "08001");
}
