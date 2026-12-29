#include "test.h"

/* 5.3 ImplicitSetConnection */

/* A routine on a different connection makes it the current connection. An
 * SQL-transaction can have a branch on each connection (ISO/IEC 9075-2:2023,
 * Feature T262). Thus, this also occurs when the current connection has an
 * active transaction. The statements of the other connection then start a
 * branch of that transaction. The end of the transaction on one of the
 * connections ends the two branches. */
UTEST_F(db, 5_3_implicit_set_connection) {
  SQLHDBC dbc2;
  SQLHSTMT stmt2;
  SQLHDESC desc2;
  SQLCHAR value[20];
  SQLSMALLINT supported;

  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc2, &stmt2));
  VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_DESC, dbc2, &desc2));

  VSQL_ASSERT_EXEC(stmt2, "00000", "CREATE TABLE u (y INT)");
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_COMMIT));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");

  /* The first connection has an active transaction, and each routine on the
   * second one still works. */
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO u (y) VALUES (2)");
  VSQL_ASSERT_SUCCESS(SQLNumResultCols(stmt2, &supported));
  VSQL_ASSERT_SUCCESS(
      SQLSetDescField(desc2, 0, SQL_DESC_COUNT, SMALLINT_VALUE(1), 0));
  VSQL_ASSERT_SUCCESS(
      SQLGetInfo(dbc2, SQL_DBMS_NAME, value, sizeof(value), NULL));
  VSQL_ASSERT_SUCCESS(SQLGetFunctions(dbc2, SQL_API_SQLFETCH, &supported));
  VSQL_ASSERT_SUCCESS(SQLGetFeatureInfo(dbc2, (SQLCHAR *)"FEATURE", SQL_NTS,
                                        (SQLCHAR *)"E011", SQL_NTS, NULL, 0,
                                        &supported));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (1)");
  EXPECT_EQ(diag_int(SQL_HANDLE_DBC, dbc2, SQL_DIAG_TRANSACTION_ACTIVE), 1);

  /* A commit of the second connection commits both branches. */
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_COMMIT));
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      0);
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT * FROM t");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "X: 1");
  VSQL_ASSERT_EXEC(stmt2, "00000", "SELECT * FROM u");
  VSQL_ASSERT_ROWS(stmt2, "Y: 2");

  /* A rollback of the first connection rolls back both branches. */
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO u (y) VALUES (3)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (3)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  EXPECT_EQ(diag_int(SQL_HANDLE_DBC, dbc2, SQL_DIAG_TRANSACTION_ACTIVE), 0);
  VSQL_ASSERT_EXEC(stmt2, "00000", "SELECT * FROM u");
  VSQL_ASSERT_ROWS(stmt2, "Y: 2");

  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_DESC, desc2));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc2));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc2));
}

/* The current connection can have an active transaction (T262). Then, you can
 * still allocate a statement or a descriptor on a different connection, and
 * make a different connection. */
UTEST_F(db, 5_3_implicit_set_connection_alloc_and_connect) {
  SQLHDBC dbc2, dbc3;
  SQLHSTMT stmt2 = 123;
  SQLHDESC desc2 = 123;

  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc3));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc2));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");

  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc2, &stmt2));
  VSQL_ASSERT_SUCCESS(SQLAllocHandle(SQL_HANDLE_DESC, dbc2, &desc2));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc3));

  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_DESC, desc2));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt2));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc3));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc2));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc3));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc2));
}

/* A branch on a different connection has the characteristics of the
 * SQL-transaction, unless SET LOCAL TRANSACTION changes them first. SET LOCAL
 * TRANSACTION cannot make the branch less strict (ISO/IEC 9075-2:2023, 17.2,
 * <set transaction statement>, General Rules, 1.b). A commit first checks the
 * deferred constraints of all of the branches. If one check fails, the commit
 * rolls back all of the branches. */
UTEST_F(db, 5_3_implicit_set_connection_branches) {
  SQLHDBC dbc2;
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc2, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000",
                   "CREATE TABLE d (z INT CHECK (z > 0) INITIALLY DEFERRED)");
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_COMMIT));

  /* Without an active SQL-transaction, there is no branch. */
  VSQL_ASSERT_EXEC(stmt2, "25005", "SET LOCAL TRANSACTION READ ONLY");

  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_REPEATABLE_READ));
  VSQL_ASSERT_ERROR(SQLStartTran(SQL_HANDLE_DBC, dbc2,
                                 SQL_TRANSACTION_READ_WRITE,
                                 SQL_TRANSACTION_SERIALIZABLE));
  VSQL_ASSERT_STATE(dbc2, "25001");
  VSQL_ASSERT_EXEC(stmt2, "25004",
                   "SET LOCAL TRANSACTION ISOLATION LEVEL READ COMMITTED");
  VSQL_ASSERT_EXEC(stmt2, "00000",
                   "SET LOCAL TRANSACTION ISOLATION LEVEL SERIALIZABLE");
  VSQL_ASSERT_EXEC(stmt2, "00000", "INSERT INTO d (z) VALUES (-1)");
  VSQL_ASSERT_EXEC(stmt2, "25002", "SET LOCAL TRANSACTION READ ONLY");

  VSQL_ASSERT_ERROR(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "23514");
  EXPECT_EQ(diag_int(SQL_HANDLE_DBC, dbc2, SQL_DIAG_TRANSACTION_ACTIVE), 0);
  VSQL_ASSERT_EXEC(stmt2, "00000", "SELECT * FROM d");
  VSQL_ASSERT_NO_ROWS(stmt2);

  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc2));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc2));
}

/* After a disconnect of the current connection, there is no current
 * connection. Thus, you can use any other connection. */
UTEST_F(db, 5_3_implicit_set_connection_disconnect) {
  SQLHDBC dbc2;
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc2));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc2, &stmt2));
  VSQL_ASSERT_EXEC(stmt2, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc2, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc2));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc2));
}

/* Each SQL-environment is its own SQL-agent, with its own current connection,
 * so connections in different environments can each have an active
 * transaction. */
UTEST_F(db, 5_3_implicit_set_connection_environments) {
  SQLHENV env2;
  SQLHDBC dbc2;
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(SQLAllocEnv(&env2));
  VSQL_ASSERT_SUCCESS(SQLAllocConnect(env2, &dbc2));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc2));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc2, &stmt2));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_EXEC(stmt2, "00000", "VALUES 1");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt,
                     SQL_DIAG_TRANSACTION_ACTIVE),
            1);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, stmt2, SQL_DIAG_TRANSACTION_ACTIVE), 1);

  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_ENV, env2, SQL_COMMIT));
  free_handles(env2, dbc2, stmt2);
}
