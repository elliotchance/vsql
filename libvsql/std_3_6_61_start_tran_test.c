#include "test.h"

/* 6.61 StartTran */

UTEST_F(db, 6_61_start_tran) {
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_READ_COMMITTED));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
}

/* READ COMMITTED satisfies READ UNCOMMITTED, which is always READ ONLY. */
UTEST_F(db, 6_61_start_tran_read_uncommitted) {
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_ENV, utest_fixture->env,
                                   SQL_TRANSACTION_READ_ONLY,
                                   SQL_TRANSACTION_READ_UNCOMMITTED));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
}

UTEST_F(db, 6_61_start_tran_read_uncommitted_read_write) {
  VSQL_ASSERT_ERROR(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                 SQL_TRANSACTION_READ_WRITE,
                                 SQL_TRANSACTION_READ_UNCOMMITTED));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42601");
}

UTEST_F(db, 6_61_start_tran_active) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                 SQL_TRANSACTION_READ_WRITE,
                                 SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "25001");
}

/* A READ ONLY transaction cannot change the database, and AND CHAIN keeps
 * READ ONLY. */
UTEST_F(db, 6_61_start_tran_read_only) {
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                   SQL_TRANSACTION_READ_ONLY,
                                   SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "25006", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT_AND_CHAIN));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "25006", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
}

/* SERIALIZABLE and REPEATABLE READ can both be started. */
UTEST_F(db, 6_61_start_tran_serializable) {
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_SERIALIZABLE));
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_REPEATABLE_READ));
}

UTEST_F(db, 6_61_start_tran_invalid) {
  VSQL_ASSERT_ERROR(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc, 3,
                                 SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY092");
  VSQL_ASSERT_ERROR(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                 SQL_TRANSACTION_READ_WRITE, 3));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY092");
  VSQL_ASSERT_ERROR(SQLStartTran(SQL_HANDLE_STMT, utest_fixture->stmt,
                                 SQL_TRANSACTION_READ_WRITE,
                                 SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY092");
  VSQL_ASSERT_INVALID_HANDLE(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->env,
                                          SQL_TRANSACTION_READ_WRITE,
                                          SQL_TRANSACTION_READ_COMMITTED));
}

UTEST_F(env, 6_61_start_tran_not_connected) {
  VSQL_ASSERT_ERROR(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                 SQL_TRANSACTION_READ_WRITE,
                                 SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "08003");

  /* An environment without established connections still starts one, which
   * is started in the first connection that executes a statement. EndTran
   * does not end it, since none of the connections is active. */
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_ENV, utest_fixture->env,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_READ_COMMITTED));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_ENV, utest_fixture->env, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_ENV, utest_fixture->env, SQL_ROLLBACK));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_ENV, utest_fixture->env, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
}

/* An environment with more than one connection starts the transaction, but
 * the transaction is not in a connection, because none of them is active. The
 * first connection that executes a statement starts it. After that, you cannot
 * use the other connections until it ends (#747). */
UTEST_F(db, 6_61_start_tran_multiple_connections) {
  SQLHDBC dbc2;
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc2, &stmt2));

  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_ENV, utest_fixture->env,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_READ_COMMITTED));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_ENV, utest_fixture->env, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
  EXPECT_EQ(diag_int(SQL_HANDLE_DBC, dbc2, SQL_DIAG_TRANSACTION_ACTIVE), 1);

  /* None of the connections is active, so another StartTran for the
   * environment replaces it. */
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_ENV, utest_fixture->env,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_SERIALIZABLE));

  /* It is started in the second connection. AUTOCOMMIT does not end it. A
   * statement on the first connection starts a branch of it (T262). */
  VSQL_ASSERT_SUCCESS(SQLSetConnectAttr(dbc2, SQL_ATTR_AUTOCOMMIT,
                                        INTEGER_VALUE(SQL_AUTOCOMMIT_ON), 0));
  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE t (x INT)");
  EXPECT_EQ(diag_int(SQL_HANDLE_DBC, dbc2, SQL_DIAG_TRANSACTION_ACTIVE), 1);
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));

  /* Now that the second connection is active, StartTran is 25001. */
  VSQL_ASSERT_ERROR(SQLStartTran(SQL_HANDLE_ENV, utest_fixture->env,
                                 SQL_TRANSACTION_READ_WRITE,
                                 SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_STATE(utest_fixture->env, "25001");

  /* EndTran for the environment ends it in the second connection. */
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_ENV, utest_fixture->env, SQL_ROLLBACK));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_ENV, utest_fixture->env, SQL_DIAG_TRANSACTION_ACTIVE),
      0);
  VSQL_ASSERT_EXEC(stmt2, "42P01", "SELECT * FROM t");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_ENV, utest_fixture->env, SQL_ROLLBACK));

  /* A StartTran for a connection replaces a StartTran for the environment
   * that no connection started yet, and it starts in that connection. */
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_ENV, utest_fixture->env,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_READ_COMMITTED));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
  VSQL_ASSERT_ERROR(SQLStartTran(SQL_HANDLE_DBC, dbc2,
                                 SQL_TRANSACTION_READ_WRITE,
                                 SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_STATE(dbc2, "25001");
  VSQL_ASSERT_EXEC(stmt2, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt2));
  VSQL_ASSERT_ERROR(SQLStartTran(SQL_HANDLE_ENV, utest_fixture->env,
                                 SQL_TRANSACTION_READ_WRITE,
                                 SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_STATE(utest_fixture->env, "25001");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_ENV, utest_fixture->env, SQL_COMMIT));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_ENV, utest_fixture->env, SQL_DIAG_TRANSACTION_ACTIVE),
      0);

  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc2));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc2));
}

/* The isolation level comes from the StartTran, not from a SET TRANSACTION.
 * You cannot execute SET TRANSACTION while the transaction is active. */
UTEST_F(db, 6_61_start_tran_environment_set_transaction) {
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_ENV, utest_fixture->env,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_SERIALIZABLE));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "25001",
                   "SET TRANSACTION ISOLATION LEVEL READ COMMITTED");
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);

  /* No connection is active, so EndTran leaves it, with or without AND
   * CHAIN. */
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_ENV, utest_fixture->env, SQL_COMMIT_AND_CHAIN));
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_ENV, utest_fixture->env, SQL_COMMIT));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);

  /* After the connection started it, EndTran ends it. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_ENV, utest_fixture->env, SQL_COMMIT));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      0);
}

/* A handle that is not allocated is invalid, for each type of handle, and a
 * statement or descriptor cannot start an SQL-transaction. */
UTEST_F(db, 6_61_start_tran_handle_types) {
  SQLHDESC apd = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_PARAM_DESC);

  VSQL_ASSERT_INVALID_HANDLE(SQLStartTran(7, utest_fixture->dbc,
                                          SQL_TRANSACTION_READ_WRITE,
                                          SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_INVALID_HANDLE(SQLStartTran(SQL_HANDLE_STMT, 999999,
                                          SQL_TRANSACTION_READ_WRITE,
                                          SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_INVALID_HANDLE(SQLStartTran(SQL_HANDLE_DESC, 999999,
                                          SQL_TRANSACTION_READ_WRITE,
                                          SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_INVALID_HANDLE(SQLStartTran(SQL_HANDLE_ENV, 999999,
                                          SQL_TRANSACTION_READ_WRITE,
                                          SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_ERROR(SQLStartTran(SQL_HANDLE_DESC, apd,
                                 SQL_TRANSACTION_READ_WRITE,
                                 SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_STATE(apd, "HY092");
}

/* The DIAGNOSTICS SIZE of a SET TRANSACTION is kept, since StartTran does not
 * have one. */
UTEST_F(db, 6_61_start_tran_diagnostics_size) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SET TRANSACTION DIAGNOSTICS SIZE 1");
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "01004",
                   "SELECT CAST('abc' AS CHAR(1)) AS a, "
                   "CAST('xyz' AS CHAR(1)) AS b FROM (VALUES 1) AS t (x)");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_NUMBER), 1);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_DIAG_MORE), 1);
}
