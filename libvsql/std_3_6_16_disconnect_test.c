#include "test.h"

/* 6.16 Disconnect */

/* You must end an active transaction first. */
UTEST_F(db, 6_16_disconnect_active_transaction) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(SQLDisconnect(utest_fixture->dbc));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "25001");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
}

UTEST_F(db, 6_16_disconnect_frees_statements) {
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
  VSQL_ASSERT_INVALID_HANDLE(SQLFetch(utest_fixture->stmt));
}

UTEST_F(db, 6_16_disconnect_not_connected) {
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
  VSQL_ASSERT_ERROR(SQLDisconnect(utest_fixture->dbc));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "08003");
}

/* You can open a file database again after you disconnect it. */
UTEST_F(env, 6_16_disconnect_reopen_file) {
  SQLHSTMT stmt;
  SQLDOUBLE x;

  remove("libvsql_test.vsql");
  VSQL_ASSERT_SUCCESS(SQLConnect(utest_fixture->dbc,
                                 (SQLCHAR *)"libvsql_test.vsql", SQL_NTS, NULL,
                                 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x DOUBLE PRECISION)");
  VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t (x) VALUES (1.5)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));

  VSQL_ASSERT_SUCCESS(SQLConnect(utest_fixture->dbc,
                                 (SQLCHAR *)"libvsql_test.vsql", SQL_NTS, NULL,
                                 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT * FROM t");
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));
  VSQL_ASSERT_SUCCESS(SQLGetData(stmt, 1, SQL_DOUBLE, &x, 0, NULL));
  EXPECT_EQ(x, 1.5);
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));

  remove("libvsql_test.vsql");
}

UTEST_F(db, 6_16_disconnect_frees_descriptors) {
  SQLHDESC desc;

  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_DESC, utest_fixture->dbc, &desc));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
  VSQL_ASSERT_INVALID_HANDLE(SQLFreeHandle(SQL_HANDLE_DESC, desc));
}

/* A deferred parameter does not stop a disconnect when there is no active
 * transaction. */
UTEST_F(db, 6_16_disconnect_deferred_parameter) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x;

  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_INTEGER, 0, 0, &x, sizeof(x), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
  VSQL_ASSERT_INVALID_HANDLE(SQLFetch(utest_fixture->stmt));
}

/* With an active transaction, a deferred parameter is the first error. */
UTEST_F(db, 6_16_disconnect_deferred_parameter_active_transaction) {
  SQLINTEGER at_exec = SQL_DATA_AT_EXEC, x;
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(
      SQLBindParameter(utest_fixture->stmt, 1, SQL_PARAM_MODE_IN, SQL_INTEGER,
                       SQL_INTEGER, 0, 0, &x, sizeof(x), &at_exec));
  VSQL_ASSERT_NEED_DATA(
      run_sql(utest_fixture->stmt, "VALUES CAST(? AS INTEGER)"));
  VSQL_ASSERT_ERROR(SQLDisconnect(utest_fixture->dbc));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY010");

  VSQL_ASSERT_SUCCESS(SQLCancel(utest_fixture->stmt));
  VSQL_ASSERT_ERROR(SQLDisconnect(utest_fixture->dbc));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "25001");
}
