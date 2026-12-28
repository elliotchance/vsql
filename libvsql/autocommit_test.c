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
  EXPECT_EQ(run_sql(utest_fixture->stmt, "CREATE TABLE t (x INT)"),
            SQL_SUCCESS);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);
}

/* A statement that is not a query is committed when it finishes. */
UTEST_F(db, autocommit_statement) {
  ASSERT_EQ(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_ON), SQL_SUCCESS);
  EXPECT_EQ(get_autocommit(utest_fixture->dbc), SQL_AUTOCOMMIT_ON);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "CREATE TABLE t (x INT)"),
            SQL_SUCCESS);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "INSERT INTO t (x) VALUES (1)"),
            SQL_SUCCESS);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, utest_fixture->stmt,
                     SQL_DIAG_TRANSACTIONS_COMMITTED),
            1);

  /* It was committed, so a rollback does not undo it. */
  EXPECT_EQ(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK),
            SQL_SUCCESS);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "SELECT * FROM t"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "1");
}

/* A query is committed when its cursor is closed, and only once every cursor
 * of the connection is closed. */
UTEST_F(db, autocommit_query) {
  SQLHSTMT stmt2;

  ASSERT_EQ(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_ON), SQL_SUCCESS);
  ASSERT_EQ(SQLAllocStmt(utest_fixture->dbc, &stmt2), SQL_SUCCESS);

  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES 1"), SQL_SUCCESS);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);
  EXPECT_EQ(run_sql(stmt2, "VALUES 2"), SQL_SUCCESS);
  EXPECT_EQ(SQLCloseCursor(utest_fixture->stmt), SQL_SUCCESS);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);
  EXPECT_EQ(SQLFreeStmt(stmt2, SQL_CLOSE), SQL_SUCCESS);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);

  /* SQLFreeHandle of the statement, or SQLMoreResults, also closes it. */
  EXPECT_EQ(run_sql(stmt2, "VALUES 2"), SQL_SUCCESS);
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_STMT, stmt2), SQL_SUCCESS);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);
  EXPECT_EQ(SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"VALUES 3", SQL_NTS),
            SQL_SUCCESS);
  EXPECT_EQ(SQLExecute(utest_fixture->stmt), SQL_SUCCESS);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);
  EXPECT_EQ(SQLMoreResults(utest_fixture->stmt), SQL_NO_DATA);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);

  /* You can disconnect a connection that has an open cursor. */
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES 1"), SQL_SUCCESS);
  EXPECT_EQ(SQLDisconnect(utest_fixture->dbc), SQL_SUCCESS);
}

/* A statement that fails is rolled back. */
UTEST_F(db, autocommit_error) {
  ASSERT_EQ(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_ON), SQL_SUCCESS);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "INSERT INTO missing (x) VALUES (1)"),
            SQL_ERROR);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);
}

/* A transaction that SQLStartTran starts continues until SQLEndTran. */
UTEST_F(db, autocommit_start_tran) {
  ASSERT_EQ(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_ON), SQL_SUCCESS);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "CREATE TABLE t (x INT)"),
            SQL_SUCCESS);
  EXPECT_EQ(SQLStartTran(SQL_HANDLE_DBC, utest_fixture->dbc,
                         SQL_TRANSACTION_READ_WRITE,
                         SQL_TRANSACTION_READ_COMMITTED),
            SQL_SUCCESS);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "INSERT INTO t (x) VALUES (1)"),
            SQL_SUCCESS);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES 1"), SQL_SUCCESS);
  EXPECT_EQ(SQLCloseCursor(utest_fixture->stmt), SQL_SUCCESS);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);
  EXPECT_EQ(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK),
            SQL_SUCCESS);
  EXPECT_EQ(run_sql(utest_fixture->stmt, "SELECT COUNT(*) FROM t"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "0");
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);
}

/* When you set it to on, it commits the active transaction. When you set it
 * to off, the transaction of an open cursor continues until SQLEndTran. */
UTEST_F(db, autocommit_set) {
  EXPECT_EQ(run_sql(utest_fixture->stmt, "CREATE TABLE t (x INT)"),
            SQL_SUCCESS);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);
  EXPECT_EQ(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_ON), SQL_SUCCESS);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 0);

  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES 1"), SQL_SUCCESS);
  EXPECT_EQ(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_OFF),
            SQL_SUCCESS);
  EXPECT_EQ(SQLCloseCursor(utest_fixture->stmt), SQL_SUCCESS);
  EXPECT_EQ(ACTIVE(utest_fixture->dbc), 1);

  EXPECT_EQ(set_autocommit(utest_fixture->dbc, 2), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "HY024");
  EXPECT_EQ(SQLSetConnectAttr(utest_fixture->dbc, SQL_ATTR_AUTOCOMMIT, NULL, 0),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "HY009");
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
    ASSERT_EQ(connect_memory(utest_fixture->dbc), SQL_SUCCESS);
    ASSERT_EQ(SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt),
              SQL_SUCCESS);
    EXPECT_EQ(run_sql(stmt, statements[i]), SQL_SUCCESS);
    ASSERT_EQ(SQLDisconnect(utest_fixture->dbc), SQL_SUCCESS);
  }

  /* If it fails, there is no SQL-transaction to roll back. */
  ASSERT_EQ(connect_memory(utest_fixture->dbc), SQL_SUCCESS);
  ASSERT_EQ(SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt),
            SQL_SUCCESS);
  EXPECT_EQ(run_sql(stmt, "SET EXTENSIONS ENABLE 'missing'"), SQL_ERROR);
  EXPECT_EQ(diag_int(SQL_HANDLE_STMT, stmt, SQL_DIAG_TRANSACTIONS_ROLLED_BACK),
            0);
  ASSERT_EQ(SQLDisconnect(utest_fixture->dbc), SQL_SUCCESS);
}

/* SET CONSTRAINTS is for the next SQL-transaction, also with AUTOCOMMIT. */
UTEST_F(db, autocommit_set_constraints) {
  ASSERT_EQ(set_autocommit(utest_fixture->dbc, SQL_AUTOCOMMIT_ON), SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "CREATE TABLE dc (x INTEGER, CONSTRAINT dcu UNIQUE (x) "
                    "DEFERRABLE)"),
            SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "SET CONSTRAINTS dcu DEFERRED"),
            SQL_SUCCESS);

  /* The deferred constraint fails at the commit. */
  EXPECT_EQ(run_sql(utest_fixture->stmt, "INSERT INTO dc VALUES (1), (1)"),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "40002");
}
