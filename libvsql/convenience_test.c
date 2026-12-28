#include "test.h"

/* VSQLConnect, VSQLDisconnect, VSQLExecDirect, VSQLExecute and VSQLGetData,
 * which are simpler versions of the SQL/CLI routines. */

static SQLINTEGER count_rows(SQLHDBC dbc) {
  SQLINTEGER count = -1;

  VSQLGetData(dbc, "SELECT COUNT(*) FROM t", SQL_INTEGER, &count, 0, NULL);

  return count;
}

struct simple {
  SQLHDBC dbc;
};

UTEST_F_SETUP(simple) {
  ASSERT_EQ(VSQLConnect(&utest_fixture->dbc, ":memory:"), SQL_SUCCESS);
  ASSERT_EQ(VSQLExecDirect(utest_fixture->dbc,
                           "CREATE TABLE t (x INTEGER, s VARCHAR(5))", NULL),
            SQL_SUCCESS);
}

UTEST_F_TEARDOWN(simple) {
  EXPECT_EQ(VSQLDisconnect(utest_fixture->dbc), SQL_SUCCESS);
  EXPECT_EQ(VSQLDisconnect(utest_fixture->dbc), SQL_INVALID_HANDLE);
}

UTEST(convenience, connect_file_and_autocommit) {
  const char *path = "bin/convenience_test.vsql";
  SQLHDBC dbc;
  SQLINTEGER value = -1;

  remove(path);
  ASSERT_EQ(VSQLConnect(&dbc, path), SQL_SUCCESS);
  EXPECT_EQ(SQLGetConnectAttr(dbc, SQL_ATTR_AUTOCOMMIT, &value, 0, NULL),
            SQL_SUCCESS);
  EXPECT_EQ(value, SQL_AUTOCOMMIT_ON);
  EXPECT_EQ(VSQLExecDirect(dbc, "CREATE TABLE t (x INTEGER)", NULL),
            SQL_SUCCESS);
  EXPECT_EQ(VSQLExecDirect(dbc, "INSERT INTO t VALUES (1)", NULL), SQL_SUCCESS);
  EXPECT_EQ(VSQLDisconnect(dbc), SQL_SUCCESS);

  ASSERT_EQ(VSQLConnect(&dbc, path), SQL_SUCCESS);
  EXPECT_EQ(count_rows(dbc), 1);
  EXPECT_EQ(VSQLDisconnect(dbc), SQL_SUCCESS);
  remove(path);
}

UTEST(convenience, connect_errors) {
  SQLHDBC dbc = SQL_NULL_HANDLE;

  EXPECT_EQ(VSQLConnect(NULL, ":memory:"), SQL_ERROR);

  /* The connection has the error, and VSQLDisconnect frees it. */
  EXPECT_EQ(VSQLConnect(&dbc, "does/not/exist.vsql"), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "08001");
  EXPECT_EQ(VSQLExecDirect(dbc, "VALUES 1", NULL), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "08003");
  EXPECT_EQ(VSQLExecute(dbc, "VALUES 1", 0, NULL, NULL), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "08003");
  EXPECT_EQ(VSQLGetData(dbc, "VALUES 1", SQL_INTEGER, NULL, 0, NULL),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "08003");
  EXPECT_EQ(VSQLDisconnect(dbc), SQL_SUCCESS);

  /* Each null pointer is a different in-memory database. */
  ASSERT_EQ(VSQLConnect(&dbc, NULL), SQL_SUCCESS);
  EXPECT_EQ(VSQLDisconnect(dbc), SQL_SUCCESS);
}

UTEST(convenience, invalid_handle) {
  SQLHSTMT stmt = 123;

  EXPECT_EQ(VSQLDisconnect(SQL_NULL_HANDLE), SQL_INVALID_HANDLE);
  EXPECT_EQ(VSQLExecDirect(SQL_NULL_HANDLE, "VALUES 1", &stmt),
            SQL_INVALID_HANDLE);
  EXPECT_EQ(stmt, SQL_NULL_HANDLE);
  EXPECT_EQ(VSQLExecute(SQL_NULL_HANDLE, "VALUES 1", 0, NULL, NULL),
            SQL_INVALID_HANDLE);
  EXPECT_EQ(
      VSQLGetData(SQL_NULL_HANDLE, "VALUES 1", SQL_INTEGER, NULL, 0, NULL),
      SQL_INVALID_HANDLE);
}

/* The SQL/CLI routines can also close a connection from VSQLConnect. */
UTEST(convenience, disconnect_with_sql_cli) {
  SQLHDBC dbc;

  ASSERT_EQ(VSQLConnect(&dbc, ":memory:"), SQL_SUCCESS);
  EXPECT_EQ(SQLDisconnect(dbc), SQL_SUCCESS);
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_DBC, dbc), SQL_SUCCESS);
}

/* VSQLDisconnect does not free an environment that the program allocated. */
UTEST_F(db, disconnect_keeps_environment) {
  EXPECT_EQ(VSQLDisconnect(utest_fixture->dbc), SQL_SUCCESS);
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_DBC, utest_fixture->dbc),
            SQL_INVALID_HANDLE);
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_ENV, utest_fixture->env), SQL_SUCCESS);
}

/* A connection from SQLConnect keeps its own AUTOCOMMIT, which is off. */
UTEST_F(db, exec_direct_without_autocommit) {
  EXPECT_EQ(
      VSQLExecDirect(utest_fixture->dbc, "CREATE TABLE t (x INTEGER)", NULL),
      SQL_SUCCESS);
  EXPECT_EQ(
      diag_int(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_DIAG_TRANSACTION_ACTIVE),
      1);
  EXPECT_EQ(SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK),
            SQL_SUCCESS);
  EXPECT_EQ(VSQLExecDirect(utest_fixture->dbc, "SELECT COUNT(*) FROM t", NULL),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "42P01");
}

UTEST_F(simple, transaction) {
  SQLHDBC dbc = utest_fixture->dbc;

  EXPECT_EQ(SQLStartTran(SQL_HANDLE_DBC, dbc, SQL_TRANSACTION_READ_WRITE,
                         SQL_TRANSACTION_SERIALIZABLE),
            SQL_SUCCESS);
  EXPECT_EQ(VSQLExecDirect(dbc, "INSERT INTO t VALUES (1, 'a')", NULL),
            SQL_SUCCESS);
  EXPECT_EQ(count_rows(dbc), 1);

  /* The connection stays open. */
  EXPECT_EQ(VSQLDisconnect(dbc), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "25001");
  EXPECT_EQ(SQLEndTran(SQL_HANDLE_DBC, dbc, SQL_ROLLBACK), SQL_SUCCESS);
  EXPECT_EQ(count_rows(dbc), 0);
}

UTEST_F(simple, exec_direct_statement) {
  SQLHDBC dbc = utest_fixture->dbc;
  SQLHSTMT stmt;
  SQLINTEGER rows = -1;

  ASSERT_EQ(
      VSQLExecDirect(dbc, "INSERT INTO t VALUES (1, 'a'), (2, 'b')", &stmt),
      SQL_SUCCESS);
  EXPECT_EQ(SQLRowCount(stmt, &rows), SQL_SUCCESS);
  EXPECT_EQ(rows, 2);
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_STMT, stmt), SQL_SUCCESS);

  ASSERT_EQ(VSQLExecDirect(dbc, "SELECT s FROM t", &stmt), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(stmt, 1), "a,b");
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_STMT, stmt), SQL_SUCCESS);

  /* SQL_NO_DATA is not an error, so there is a statement. */
  EXPECT_EQ(VSQLExecDirect(dbc, "DELETE FROM t WHERE x = 5", &stmt),
            SQL_NO_DATA);
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_STMT, stmt), SQL_SUCCESS);
}

UTEST_F(simple, exec_direct_errors) {
  SQLHDBC dbc = utest_fixture->dbc;
  SQLHSTMT stmt = 123;

  EXPECT_EQ(VSQLExecDirect(dbc, "SELECT * FROM missing", &stmt), SQL_ERROR);
  EXPECT_EQ(stmt, SQL_NULL_HANDLE);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "42P01");
  EXPECT_EQ(VSQLExecDirect(dbc, NULL, NULL), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "HY009");
  EXPECT_EQ(VSQLExecDirect(dbc, "VALUES CAST(? AS INTEGER)", NULL), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "07001");

  /* The next routine empties the diagnostics. */
  EXPECT_EQ(VSQLExecDirect(dbc, "VALUES 1", NULL), SQL_SUCCESS);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "");
}

UTEST_F(simple, execute) {
  SQLHDBC dbc = utest_fixture->dbc;
  SQLHSTMT stmt;
  const char *row[] = {"1", "it's"};
  const char *nulls[] = {NULL, ""};
  const char *name[] = {"it's"};

  EXPECT_EQ(VSQLExecute(dbc, "INSERT INTO t VALUES (?, ?)", 2, row, NULL),
            SQL_SUCCESS);
  EXPECT_EQ(VSQLExecute(dbc, "INSERT INTO t VALUES (?, ?)", 2, nulls, NULL),
            SQL_SUCCESS);
  ASSERT_EQ(VSQLExecute(dbc, "SELECT x FROM t WHERE s = ?", 1, name, &stmt),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(stmt, 1), "1");
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_STMT, stmt), SQL_SUCCESS);
  ASSERT_EQ(VSQLExecute(dbc, "SELECT x FROM t WHERE s = ''", 0, NULL, &stmt),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(stmt, 1), "NULL");
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_STMT, stmt), SQL_SUCCESS);
}

/* NULL can be the value of a parameter of each type. */
UTEST_F(simple, execute_null_types) {
  SQLHDBC dbc = utest_fixture->dbc;
  const char *null[] = {NULL};

  EXPECT_EQ(VSQLExecDirect(dbc,
                           "CREATE TABLE n (b VARBINARY(5), d DATE, "
                           "f BOOLEAN, i INTERVAL YEAR)",
                           NULL),
            SQL_SUCCESS);
  EXPECT_EQ(VSQLExecute(dbc, "INSERT INTO n (b) VALUES (?)", 1, null, NULL),
            SQL_SUCCESS);
  EXPECT_EQ(VSQLExecute(dbc, "INSERT INTO n (d) VALUES (?)", 1, null, NULL),
            SQL_SUCCESS);
  EXPECT_EQ(VSQLExecute(dbc, "INSERT INTO n (f) VALUES (?)", 1, null, NULL),
            SQL_SUCCESS);
  EXPECT_EQ(VSQLExecute(dbc, "INSERT INTO n (i) VALUES (?)", 1, null, NULL),
            SQL_SUCCESS);
}

/* The statement does not keep the pointers to the strings. */
UTEST_F(simple, execute_unbinds_parameters) {
  SQLHDBC dbc = utest_fixture->dbc;
  SQLHSTMT stmt;
  const char *row[] = {"1"};

  ASSERT_EQ(VSQLExecute(dbc, "INSERT INTO t (x) VALUES (?)", 1, row, &stmt),
            SQL_SUCCESS);
  EXPECT_EQ(SQLExecute(stmt), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, stmt, "07001");
  EXPECT_EQ(SQLFreeHandle(SQL_HANDLE_STMT, stmt), SQL_SUCCESS);
  EXPECT_EQ(count_rows(dbc), 1);
}

UTEST_F(simple, execute_errors) {
  SQLHDBC dbc = utest_fixture->dbc;
  SQLHSTMT stmt = 123;
  const char *bad[] = {"abc"};
  const char *not_utf8[] = {"\xff"};
  const char *two[] = {"1", NULL};

  EXPECT_EQ(VSQLExecute(dbc, "INSERT INTO t (x) VALUES (?)", 1, bad, &stmt),
            SQL_ERROR);
  EXPECT_EQ(stmt, SQL_NULL_HANDLE);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "22018");
  EXPECT_EQ(VSQLExecute(dbc, "INSERT INTO t (x) VALUES (?)", 0, bad, NULL),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "07001");
  EXPECT_EQ(VSQLExecute(dbc, "INSERT INTO t (x) VALUES (?)", 1, NULL, NULL),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "07001");
  EXPECT_EQ(VSQLExecute(dbc, "INSERT INTO t (x) VALUES (?)", 2, two, NULL),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "07001");
  EXPECT_EQ(VSQLExecute(dbc, "SELECT * FROM missing", 0, NULL, NULL),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "42P01");
  EXPECT_EQ(VSQLExecute(dbc, "INSERT INTO t (s) VALUES (?)", 1, not_utf8, NULL),
            SQL_ERROR);
  EXPECT_EQ(VSQLExecute(dbc, "VALUES CAST(? AS VARBINARY(5))", 1, bad, NULL),
            SQL_ERROR);
  EXPECT_EQ(count_rows(dbc), 0);
}

UTEST_F(simple, get_data) {
  SQLHDBC dbc = utest_fixture->dbc;
  SQLINTEGER x = -1, ind = -1;
  char s[4];

  EXPECT_EQ(VSQLGetData(dbc, "VALUES (1, 2), (3, 4)", SQL_INTEGER, &x, 0, NULL),
            SQL_SUCCESS);
  EXPECT_EQ(x, 1);
  EXPECT_EQ(VSQLGetData(dbc, "VALUES 'hello'", SQL_CHAR, s, sizeof(s), &ind),
            SQL_SUCCESS_WITH_INFO);
  EXPECT_STREQ(s, "hel");
  EXPECT_EQ(ind, 5);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "01004");

  EXPECT_EQ(VSQLGetData(dbc, "SELECT x FROM t", SQL_INTEGER, &x, 0, NULL),
            SQL_NO_DATA);
  EXPECT_EQ(VSQLGetData(dbc, "VALUES CAST(NULL AS INTEGER)", SQL_INTEGER, &x, 0,
                        &ind),
            SQL_SUCCESS);
  EXPECT_EQ(ind, SQL_NULL_DATA);
  EXPECT_EQ(VSQLGetData(dbc, "VALUES CAST(NULL AS INTEGER)", SQL_INTEGER, &x, 0,
                        NULL),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "22002");
  EXPECT_EQ(VSQLGetData(dbc, "VALUES 'x'", SQL_INTEGER, &x, 0, NULL),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "22018");

  /* A statement that is not a query executes, but it has no value. */
  EXPECT_EQ(VSQLGetData(dbc, "INSERT INTO t VALUES (1, 'a')", SQL_INTEGER, &x,
                        0, NULL),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "24000");
  EXPECT_EQ(count_rows(dbc), 1);
}
