#include "test.h"

/* 6.17 EndTran */

/* count_rows returns the number of rows in the table t. */
static SQLINTEGER count_rows(SQLHSTMT stmt) {
  SQLINTEGER count = -1;

  if (run_sql(stmt, "SELECT COUNT(*) FROM t") != SQL_SUCCESS ||
      SQLFetch(stmt) != SQL_SUCCESS ||
      SQLGetData(stmt, 1, SQL_INTEGER, &count, 0, NULL) != SQL_SUCCESS) {
    count = -2;
  }
  SQLCloseCursor(stmt);

  return count;
}

UTEST_F(db, 6_17_end_tran_commit) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (1)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (2)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  EXPECT_EQ(count_rows(utest_fixture->stmt), 1);
}

/* A rollback also undoes a CREATE TABLE. */
UTEST_F(db, 6_17_end_tran_rollback) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM t");
}

/* Every cursor is holdable, so a commit does not close it. */
UTEST_F(db, 6_17_end_tran_commit_keeps_cursor) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1, 2");
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(SQLFetch(utest_fixture->stmt));
}

UTEST_F(db, 6_17_end_tran_rollback_closes_cursor) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1, 2");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
}

/* AND CHAIN starts another transaction. */
UTEST_F(db, 6_17_end_tran_chain) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT_AND_CHAIN));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK_AND_CHAIN));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
  EXPECT_EQ(diag_int(SQL_HANDLE_DBC, utest_fixture->dbc,
                     SQL_DIAG_TRANSACTIONS_ROLLED_BACK),
            1);
}

/* The environment ends the transaction of its connections. Only one can be
 * active (see 5.3, "Implicit set connection"). */
UTEST_F(db, 6_17_end_tran_environment) {
  SQLHDBC dbc2;
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_DBC, utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_STMT, dbc2, &stmt2));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");

  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_ENV, utest_fixture->env, SQL_COMMIT));
  EXPECT_EQ(diag_int(SQL_HANDLE_ENV, utest_fixture->env,
                     SQL_DIAG_TRANSACTIONS_COMMITTED),
            1);
  VSQL_ASSERT_EXEC(stmt2, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_ENV, utest_fixture->env, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc2));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_DBC, dbc2));
}

/* There may not be an active transaction, or an established connection. */
UTEST_F(env, 6_17_end_tran_no_transaction) {
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(connect_memory(utest_fixture->dbc));
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  EXPECT_EQ(diag_int(SQL_HANDLE_DBC, utest_fixture->dbc,
                     SQL_DIAG_TRANSACTIONS_ROLLED_BACK),
            0);
}

UTEST_F(db, 6_17_end_tran_invalid_completion_type) {
  VSQL_ASSERT_ERROR(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, 3));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY012");
}

/* A savepoint that does not exist. */
UTEST_F(db, 6_17_end_tran_savepoint_missing) {
  VSQL_ASSERT_ERROR(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                               SQL_SAVEPOINT_NAME_ROLLBACK));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "3B001");
  VSQL_ASSERT_ERROR(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                               SQL_SAVEPOINT_NAME_RELEASE));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "3B001");
  VSQL_ASSERT_INVALID_HANDLE(SQLEndTran(SQL_HANDLE_ENV, utest_fixture->env,
                                        SQL_SAVEPOINT_NAME_ROLLBACK));

  /* It is not an identifier, or it is not a savepoint. */
  const char *names[] = {"a b", "a;b", "\"a\"b\"", "select", "1a"};
  for (int i = 0; i < 5; i++) {
    VSQL_ASSERT_SUCCESS(SQLSetConnectAttr(utest_fixture->dbc,
                                          SQL_ATTR_SAVEPOINT_NAME,
                                          (SQLPOINTER)names[i], SQL_NTS));
    VSQL_ASSERT_ERROR(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                 SQL_SAVEPOINT_NAME_ROLLBACK));
    VSQL_ASSERT_STATE(utest_fixture->dbc, "3B001");
    /* "select" is a valid delimited identifier, so the core engine reports
     * it, in upper case, as a savepoint that does not exist. */
    if (i == 3) {
      continue;
    }
    char message[64];
    snprintf(message, sizeof(message),
             "savepoint exception: invalid specification: %s", names[i]);
    EXPECT_STREQ(
        diag_string(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_MESSAGE_TEXT),
        message);
  }
}

/* 13, 15: roll back to a savepoint, then release it. */
UTEST_F(db, 6_17_end_tran_savepoint) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (1)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SAVEPOINT s1");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (2)");
  VSQL_ASSERT_SUCCESS(SQLSetConnectAttr(
      utest_fixture->dbc, SQL_ATTR_SAVEPOINT_NAME, (SQLPOINTER) "s1", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                 SQL_SAVEPOINT_NAME_ROLLBACK));

  /* It is still the same transaction, and you can use the savepoint again. */
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                 SQL_SAVEPOINT_NAME_ROLLBACK));

  /* A delimited name is the name as it is stored. */
  VSQL_ASSERT_SUCCESS(SQLSetConnectAttr(utest_fixture->dbc,
                                        SQL_ATTR_SAVEPOINT_NAME,
                                        (SQLPOINTER) "\"S1\"", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                 SQL_SAVEPOINT_NAME_RELEASE));
  VSQL_ASSERT_ERROR(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                               SQL_SAVEPOINT_NAME_RELEASE));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "3B001");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));

  /* Only the first row was kept. A DELETE that finds no rows is no data. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "02000", "DELETE FROM t WHERE x = 2");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "DELETE FROM t WHERE x = 1");
}

UTEST_F(db, 6_17_end_tran_statement) {
  VSQL_ASSERT_ERROR(
      SQLEndTran(SQL_HANDLE_STMT, utest_fixture->stmt, SQL_COMMIT));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY092");
}

UTEST_F(db, 6_17_end_tran_invalid_handle) {
  VSQL_ASSERT_INVALID_HANDLE(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->stmt, SQL_COMMIT));
  VSQL_ASSERT_INVALID_HANDLE(SQLEndTran(7, utest_fixture->dbc, SQL_COMMIT));
}

/* A commit closes a cursor that is not holdable. */
UTEST_F(db, 6_17_end_tran_commit_nonholdable) {
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt,
                                     SQL_ATTR_CURSOR_HOLDABLE,
                                     INTEGER_VALUE(SQL_NONHOLDABLE), 0));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1, 2");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
}

UTEST_F(db, 6_17_end_tran_descriptor) {
  SQLHDESC ard = stmt_desc(utest_fixture->stmt, SQL_ATTR_APP_ROW_DESC);

  VSQL_ASSERT_ERROR(SQLEndTran(SQL_HANDLE_DESC, ard, SQL_COMMIT));
  VSQL_ASSERT_STATE(ard, "HY092");
}

/* A handle that is not allocated is invalid, for each type of handle. */
UTEST(libvsql, 6_17_end_tran_unallocated_handle) {
  VSQL_ASSERT_INVALID_HANDLE(SQLEndTran(SQL_HANDLE_STMT, 999999, SQL_COMMIT));
  VSQL_ASSERT_INVALID_HANDLE(SQLEndTran(SQL_HANDLE_DESC, 999999, SQL_COMMIT));
  VSQL_ASSERT_INVALID_HANDLE(SQLEndTran(SQL_HANDLE_ENV, 999999, SQL_COMMIT));
}

/* A COMMIT that fails with an I/O error (not a constraint that is not
 * satisfied) is rolled back, so there is nothing to commit. The rollback
 * closes a holdable cursor, the same as all other rollbacks. General Rules
 * 12.d.iii. */
UTEST_F(env, 6_17_end_tran_commit_fails) {
  SQLHSTMT stmt;

  remove("libvsql_end_tran.vsql");
  VSQL_ASSERT_SUCCESS(SQLConnect(utest_fixture->dbc,
                                 (SQLCHAR *)"libvsql_end_tran.vsql", SQL_NTS,
                                 NULL, 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t (x) VALUES (1)");

  VSQL_ASSERT_EXEC(stmt, "00000", "VALUES 1, 2");
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));

  ASSERT_EQ(vsql_arm_fault("wal_write", 1), 0);
  VSQL_ASSERT_ERROR(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "40V01");
  EXPECT_EQ(diag_int(SQL_HANDLE_DBC, utest_fixture->dbc,
                     SQL_DIAG_TRANSACTIONS_ROLLED_BACK),
            1);
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      0);
  VSQL_ASSERT_ERROR(SQLFetch(stmt));
  VSQL_ASSERT_STATE(stmt, "24000");
  EXPECT_EQ(count_rows(stmt), 0);

  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
  remove("libvsql_end_tran.vsql");
  remove("libvsql_end_tran.vsql.wal");
  remove("libvsql_end_tran.vsql.session");
}

/* If the rollback of a COMMIT that failed also fails, then the SQL-transaction
 * is still active, and you can commit it again. */
UTEST_F(env, 6_17_end_tran_commit_and_rollback_fail) {
  SQLHSTMT stmt;

  remove("libvsql_end_tran_fail.vsql");
  VSQL_ASSERT_SUCCESS(SQLConnect(utest_fixture->dbc,
                                 (SQLCHAR *)"libvsql_end_tran_fail.vsql",
                                 SQL_NTS, NULL, 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t (x) VALUES (1)");

  ASSERT_EQ(vsql_arm_fault("read_page", 1), 0);
  ASSERT_EQ(vsql_arm_fault("wal_write", 1), 0);
  VSQL_ASSERT_ERROR(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "58030");
  EXPECT_EQ(diag_int(SQL_HANDLE_DBC, utest_fixture->dbc,
                     SQL_DIAG_TRANSACTIONS_ROLLED_BACK),
            0);
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  EXPECT_EQ(count_rows(stmt), 1);

  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
  remove("libvsql_end_tran_fail.vsql");
  remove("libvsql_end_tran_fail.vsql.wal");
  remove("libvsql_end_tran_fail.vsql.session");
}

/* A statement that fails with a transaction rollback (40001) rolls back its
 * transaction. Thus, a commit after it fails with the same SQLSTATE, and does
 * not succeed without a commit. A rollback succeeds, and you can commit the
 * next transaction. The second connection is in its own
 * environment, so it is not part of the same transaction. */
UTEST_F(env, 6_17_end_tran_commit_after_rollback) {
  SQLHENV env2;
  SQLHDBC dbc2;
  SQLHSTMT stmt, stmt2;

  remove("libvsql_end_tran_test.vsql");
  VSQL_ASSERT_SUCCESS(SQLConnect(utest_fixture->dbc,
                                 (SQLCHAR *)"libvsql_end_tran_test.vsql",
                                 SQL_NTS, NULL, 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t (x) VALUES (1)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));

  VSQL_ASSERT_SUCCESS(SQLAllocEnv(&env2));
  VSQL_ASSERT_SUCCESS(SQLAllocConnect(env2, &dbc2));
  VSQL_ASSERT_SUCCESS(SQLConnect(dbc2, (SQLCHAR *)"libvsql_end_tran_test.vsql",
                                 SQL_NTS, NULL, 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc2, &stmt2));

  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_EXEC(stmt, "00000", "UPDATE t SET x = 2");
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_DBC, dbc2,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_EXEC(stmt2, "40001", "UPDATE t SET x = 3");

  VSQL_ASSERT_ERROR(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_COMMIT));
  VSQL_ASSERT_STATE(dbc2, "40001");
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_COMMIT));

  VSQL_ASSERT_EXEC(stmt2, "40001", "UPDATE t SET x = 3");
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_ROLLBACK));
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_COMMIT));

  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_EXEC(stmt2, "00000", "UPDATE t SET x = 3");
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_COMMIT));

  free_handles(env2, dbc2, stmt2);
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
  remove("libvsql_end_tran_test.vsql");
}

#define BRANCH_ACTIVE(dbc)                                                     \
  diag_int(SQL_HANDLE_DBC, dbc, SQL_DIAG_TRANSACTION_ACTIVE)

/* A commit of more than one branch skips a connection that does not have an
 * active branch. */
UTEST_F(env, 6_17_end_tran_commit_inactive_connection) {
  SQLHDBC dbc2, dbc3;
  SQLHSTMT stmt2, stmt3;

  VSQL_ASSERT_SUCCESS(connect_memory(utest_fixture->dbc));
  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc3));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc2));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc3));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc2, &stmt2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc3, &stmt3));
  VSQL_ASSERT_EXEC(stmt2, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt2));
  VSQL_ASSERT_EXEC(stmt3, "00000", "VALUES 1");

  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  EXPECT_EQ(BRANCH_ACTIVE(dbc2), 0);
  EXPECT_EQ(BRANCH_ACTIVE(dbc3), 0);

  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt3));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt2));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc3));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc2));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc3));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc2));
}

/* A serialization failure rolls back the other branches too, and a commit of
 * any of them raises it. It is not remembered for an SQL-transaction that
 * AUTOCOMMIT started. */
UTEST_F(env, 6_17_end_tran_serialization_failure_branches) {
  SQLHENV env2;
  SQLHDBC dbc2, dbc3;
  SQLHSTMT stmt, stmt2, stmt3, cursor;

  remove("libvsql_end_tran_branches.vsql");
  VSQL_ASSERT_SUCCESS(SQLConnect(utest_fixture->dbc,
                                 (SQLCHAR *)"libvsql_end_tran_branches.vsql",
                                 SQL_NTS, NULL, 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t (x) VALUES (1)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));

  VSQL_ASSERT_SUCCESS(SQLAllocEnv(&env2));
  VSQL_ASSERT_SUCCESS(SQLAllocConnect(env2, &dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocConnect(env2, &dbc3));
  VSQL_ASSERT_SUCCESS(
      SQLSetConnectAttr(dbc2, SQL_ATTR_VSQL_LOCK_TIMEOUT, INTEGER_VALUE(0), 0));
  VSQL_ASSERT_SUCCESS(
      SQLSetConnectAttr(dbc2, SQL_ATTR_VSQL_ISOLATION_LEVEL,
                        INTEGER_VALUE(SQL_TRANSACTION_READ_COMMITTED), 0));
  VSQL_ASSERT_SUCCESS(SQLConnect(dbc2,
                                 (SQLCHAR *)"libvsql_end_tran_branches.vsql",
                                 SQL_NTS, NULL, 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc3));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc2, &stmt2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc2, &cursor));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc3, &stmt3));

  /* The branch on dbc3 is rolled back with the branch on dbc2. */
  VSQL_ASSERT_EXEC(stmt, "00000", "UPDATE t SET x = 2");
  VSQL_ASSERT_EXEC(stmt2, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt2));
  VSQL_ASSERT_EXEC(stmt3, "00000", "VALUES 1");
  VSQL_ASSERT_EXEC(stmt2, "40001", "UPDATE t SET x = 3");
  EXPECT_EQ(BRANCH_ACTIVE(dbc3), 0);
  VSQL_ASSERT_ERROR(SQLEndTran(SQL_HANDLE_DBC, dbc3, SQL_COMMIT));
  VSQL_ASSERT_STATE(dbc3, "40001");
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_ENV, env2, SQL_ROLLBACK));

  /* With AUTOCOMMIT, an open cursor keeps the SQL-transaction active. */
  VSQL_ASSERT_SUCCESS(SQLSetConnectAttr(dbc2, SQL_ATTR_AUTOCOMMIT,
                                        INTEGER_VALUE(SQL_AUTOCOMMIT_ON), 0));
  VSQL_ASSERT_EXEC(cursor, "00000", "SELECT x FROM t");
  VSQL_ASSERT_EXEC(stmt2, "40001", "UPDATE t SET x = 3");
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_COMMIT));

  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, cursor));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt3));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc3));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc3));
  free_handles(env2, dbc2, stmt2);
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
  remove("libvsql_end_tran_branches.vsql");
  remove("libvsql_end_tran_branches.vsql.wal");
  remove("libvsql_end_tran_branches.vsql.session");
}
