#include "test.h"

/* SQL_ATTR_AUTOCOMMIT (see SQLSetConnectAttr) */

#define ACTIVE(dbc) diag_int(SQL_HANDLE_DBC, dbc, SQL_DIAG_TRANSACTION_ACTIVE)

static SQLRETURN set_autocommit(SQLHDBC dbc, SQLINTEGER value) {
  return SQLSetConnectAttr(dbc, SQL_ATTR_AUTOCOMMIT, INTEGER_VALUE(value), 0);
}

static SQLINTEGER get_autocommit(SQLHDBC dbc) {
  SQLINTEGER value = -1;

  if (SQLGetConnectAttr(dbc, SQL_ATTR_AUTOCOMMIT, &value, 0, NULL) !=
      SQL_SUCCESS) {
    return -2;
  }

  return value;
}

/* It is off by default, so a statement starts a transaction that lasts until
 * SQLEndTran. */
UTEST_F(db, autocommit_off) {
  EXPECT_EQ(get_autocommit(utest_fixture->dbc), SQL_AUTOCOMMIT_OFF);
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);
}

/* A statement that is not a query is committed when it finishes. */
UTEST_F(db, autocommit_statement) {
  VSQL_ASSERT_SUCCESS(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_ON));
  EXPECT_EQ(get_autocommit(utest_fixture->dbc), SQL_AUTOCOMMIT_ON);
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (1)");
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt,
                     SQL_DIAG_TRANSACTIONS_COMMITTED),
            1);

  /* It was committed, so a rollback does not undo it. */
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT * FROM t");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "X: 1");
}

/* A query is committed when its cursor is closed, and only once every cursor
 * of the connection is closed. */
UTEST_F(db, autocommit_query) {
  SQLHSTMT stmt2;

  VSQL_ASSERT_SUCCESS(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_ON));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(utest_fixture->dbc, &stmt2));

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);
  VSQL_ASSERT_EXEC(stmt2, "00000", "VALUES 2");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);
  VSQL_ASSERT_SUCCESS(SQLFreeStmt(stmt2, SQL_CLOSE));
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);

  /* SQLFreeHandle of the statement, or SQLMoreResults, also closes it. */
  VSQL_ASSERT_EXEC(stmt2, "00000", "VALUES 2");
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt2));
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);
  VSQL_ASSERT_SUCCESS(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"VALUES 3", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLExecute(utest_fixture->stmt));
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);
  VSQL_ASSERT_NO_DATA(SQLMoreResults(utest_fixture->stmt));
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);

  /* You can disconnect a connection that has an open cursor. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
}

/* A statement that fails is rolled back. */
UTEST_F(db, autocommit_error) {
  VSQL_ASSERT_SUCCESS(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_ON));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01",
                   "INSERT INTO missing (x) VALUES (1)");
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);
}

/* A transaction that SQLStartTran starts continues until SQLEndTran. */
UTEST_F(db, autocommit_start_tran) {
  VSQL_ASSERT_SUCCESS(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_ON));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_READ_COMMITTED));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "INSERT INTO t (x) VALUES (1)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT COUNT(*) FROM t");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: 0");
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);
}

/* When you set it to on, it commits the active transaction. When you set it
 * to off, the transaction of an open cursor continues until SQLEndTran. */
UTEST_F(db, autocommit_set) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);
  VSQL_ASSERT_SUCCESS(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_ON));
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_OFF));
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);

  VSQL_ASSERT_ERROR(set_autocommit(utest_fixture->dbc, 2));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY024");
  VSQL_ASSERT_ERROR(
      SQLSetConnectAttr(utest_fixture->dbc, SQL_ATTR_AUTOCOMMIT, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY009");
}

/* An SQL-session statement does not start an SQL-transaction. Thus, the
 * application can disconnect after it. */
UTEST_F(env, session_statement_starts_no_transaction) {
  const char *statements[] = {
      "SET SCHEMA 'public'",
      "SET TIME ZONE LOCAL",
      "SET CONSTRAINTS ALL DEFERRED",
      "SET EXTENSIONS ENABLE 'options'",
      "SET SESSION CHARACTERISTICS AS TRANSACTION READ WRITE",
  };
  SQLHSTMT stmt;
  size_t i;

  for (i = 0; i < sizeof(statements) / sizeof(statements[0]); i++) {
    VSQL_ASSERT_SUCCESS(connect_memory(utest_fixture->dbc));
    VSQL_ASSERT_SUCCESS(
        SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt));
    VSQL_ASSERT_EXEC(stmt, "00000", statements[i]);
    VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
  }

  /* If it fails, there is no SQL-transaction to roll back. */
  VSQL_ASSERT_SUCCESS(connect_memory(utest_fixture->dbc));
  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt));
  VSQL_ASSERT_EXEC(stmt, "22023", "SET EXTENSIONS ENABLE 'missing'");
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, stmt, SQL_DIAG_TRANSACTIONS_ROLLED_BACK),
            0);
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
}

/* SET CONSTRAINTS is for the next SQL-transaction, also with AUTOCOMMIT. */
UTEST_F(db, autocommit_set_constraints) {
  VSQL_ASSERT_SUCCESS(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_ON));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "CREATE TABLE dc (x INTEGER, CONSTRAINT dcu UNIQUE (x) "
                   "DEFERRABLE)");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SET CONSTRAINTS dcu DEFERRED");

  /* The deferred constraint fails at the commit. */
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "40002",
                   "INSERT INTO dc VALUES (1), (1)");
}
