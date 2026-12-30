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
  VSQL_ASSERT_SUCCESS(VSQLConnect(&utest_fixture->dbc, ":memory:"));
  VSQL_ASSERT_SUCCESS(VSQLExecDirect(
      utest_fixture->dbc, "CREATE TABLE t (x INTEGER, s VARCHAR(5))", NULL));
}

UTEST_F_TEARDOWN(simple) {
  VSQL_ASSERT_SUCCESS(VSQLDisconnect(utest_fixture->dbc));
  VSQL_ASSERT_INVALID_HANDLE(VSQLDisconnect(utest_fixture->dbc));
}

UTEST(convenience, connect_file_and_autocommit) {
  const char *path = "bin/convenience_test.vsql";
  SQLHDBC dbc;
  SQLINTEGER value = -1;

  remove(path);
  VSQL_ASSERT_SUCCESS(VSQLConnect(&dbc, path));
  VSQL_ASSERT_SUCCESS(
      SQLGetConnectAttr(dbc, SQL_ATTR_AUTOCOMMIT, &value, 0, NULL));
  VSQL_ASSERT_EQ(SQL_AUTOCOMMIT_ON, value);
  VSQL_ASSERT_SUCCESS(VSQLExecDirect(dbc, "CREATE TABLE t (x INTEGER)", NULL));
  VSQL_ASSERT_SUCCESS(VSQLExecDirect(dbc, "INSERT INTO t VALUES (1)", NULL));
  VSQL_ASSERT_SUCCESS(VSQLDisconnect(dbc));

  VSQL_ASSERT_SUCCESS(VSQLConnect(&dbc, path));
  VSQL_ASSERT_EQ(1, count_rows(dbc));
  VSQL_ASSERT_SUCCESS(VSQLDisconnect(dbc));
  remove(path);
}

UTEST(convenience, connect_errors) {
  SQLHDBC dbc = SQL_NULL_HANDLE;

  VSQL_ASSERT_ERROR(VSQLConnect(NULL, ":memory:"));

  /* The connection has the error, and VSQLDisconnect frees it. */
  VSQL_ASSERT_ERROR(VSQLConnect(&dbc, "does/not/exist.vsql"));
  VSQL_ASSERT_STATE(dbc, "08001");
  VSQL_ASSERT_ERROR(VSQLExecDirect(dbc, "VALUES 1", NULL));
  VSQL_ASSERT_STATE(dbc, "08003");
  VSQL_ASSERT_ERROR(VSQLExecute(dbc, "VALUES 1", 0, NULL, NULL));
  VSQL_ASSERT_STATE(dbc, "08003");
  VSQL_ASSERT_ERROR(VSQLGetData(dbc, "VALUES 1", SQL_INTEGER, NULL, 0, NULL));
  VSQL_ASSERT_STATE(dbc, "08003");
  VSQL_ASSERT_SUCCESS(VSQLDisconnect(dbc));

  /* Each null pointer is a different in-memory database. */
  VSQL_ASSERT_SUCCESS(VSQLConnect(&dbc, NULL));
  VSQL_ASSERT_SUCCESS(VSQLDisconnect(dbc));
}

UTEST(convenience, invalid_handle) {
  SQLHSTMT stmt = 123;

  VSQL_ASSERT_INVALID_HANDLE(VSQLDisconnect(SQL_NULL_HANDLE));
  VSQL_ASSERT_INVALID_HANDLE(
      VSQLExecDirect(SQL_NULL_HANDLE, "VALUES 1", &stmt));
  VSQL_ASSERT_EQ(SQL_NULL_HANDLE, stmt);
  VSQL_ASSERT_INVALID_HANDLE(
      VSQLExecute(SQL_NULL_HANDLE, "VALUES 1", 0, NULL, NULL));
  VSQL_ASSERT_INVALID_HANDLE(
      VSQLGetData(SQL_NULL_HANDLE, "VALUES 1", SQL_INTEGER, NULL, 0, NULL));
}

/* The SQL/CLI routines can also close a connection from VSQLConnect. */
UTEST(convenience, disconnect_with_sql_cli) {
  SQLHDBC dbc;

  VSQL_ASSERT_SUCCESS(VSQLConnect(&dbc, ":memory:"));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_DBC, dbc));
}

/* VSQLDisconnect does not free an environment that the program allocated. */
UTEST_F(db, disconnect_keeps_environment) {
  VSQL_ASSERT_SUCCESS(VSQLDisconnect(utest_fixture->dbc));
  VSQL_ASSERT_INVALID_HANDLE(SQLFreeHandle(SQL_HANDLE_DBC, utest_fixture->dbc));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_ENV, utest_fixture->env));
}

/* A connection from SQLConnect keeps its own AUTOCOMMIT, which is off. */
UTEST_F(db, exec_direct_without_autocommit) {
  VSQL_ASSERT_SUCCESS(
      VSQLExecDirect(utest_fixture->dbc, "CREATE TABLE t (x INTEGER)", NULL));
  VSQL_ASSERT_EQ(1, diag_int(SQL_HANDLE_DBC, utest_fixture->dbc,
                             SQL_DIAG_TRANSACTION_ACTIVE));
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_ROLLBACK));
  VSQL_ASSERT_ERROR(
      VSQLExecDirect(utest_fixture->dbc, "SELECT COUNT(*) FROM t", NULL));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42P01");
}

UTEST_F(simple, transaction) {
  SQLHDBC dbc = utest_fixture->dbc;

  VSQL_ASSERT_SUCCESS(SQLStartTran(SQL_HANDLE_DBC, dbc,
                                   SQL_TRANSACTION_READ_WRITE,
                                   SQL_TRANSACTION_SERIALIZABLE));
  VSQL_ASSERT_SUCCESS(
      VSQLExecDirect(dbc, "INSERT INTO t VALUES (1, 'a')", NULL));
  VSQL_ASSERT_EQ(1, count_rows(dbc));

  /* The connection stays open. */
  VSQL_ASSERT_ERROR(VSQLDisconnect(dbc));
  VSQL_ASSERT_STATE(dbc, "25001");
  VSQL_ASSERT_SUCCESS(SQLEndTran(SQL_HANDLE_DBC, dbc, SQL_ROLLBACK));
  VSQL_ASSERT_EQ(0, count_rows(dbc));
}

UTEST_F(simple, exec_direct_statement) {
  SQLHDBC dbc = utest_fixture->dbc;
  SQLHSTMT stmt;
  SQLINTEGER rows = -1;

  VSQL_ASSERT_SUCCESS(
      VSQLExecDirect(dbc, "INSERT INTO t VALUES (1, 'a'), (2, 'b')", &stmt));
  VSQL_ASSERT_SUCCESS(SQLRowCount(stmt, &rows));
  VSQL_ASSERT_EQ(2, rows);
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt));

  VSQL_ASSERT_SUCCESS(VSQLExecDirect(dbc, "SELECT s FROM t", &stmt));
  VSQL_ASSERT_ROWS(stmt, "S: a", "S: b");
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt));

  /* SQL_NO_DATA is not an error, so there is a statement. */
  VSQL_ASSERT_NO_DATA(VSQLExecDirect(dbc, "DELETE FROM t WHERE x = 5", &stmt));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt));
}

UTEST_F(simple, exec_direct_errors) {
  SQLHDBC dbc = utest_fixture->dbc;
  SQLHSTMT stmt = 123;

  VSQL_ASSERT_ERROR(VSQLExecDirect(dbc, "SELECT * FROM missing", &stmt));
  VSQL_ASSERT_EQ(SQL_NULL_HANDLE, stmt);
  VSQL_ASSERT_STATE(dbc, "42P01");
  VSQL_ASSERT_ERROR(VSQLExecDirect(dbc, NULL, NULL));
  VSQL_ASSERT_STATE(dbc, "HY009");
  VSQL_ASSERT_ERROR(VSQLExecDirect(dbc, "VALUES CAST(? AS INTEGER)", NULL));
  VSQL_ASSERT_STATE(dbc, "07001");

  /* The next routine empties the diagnostics. */
  VSQL_ASSERT_SUCCESS(VSQLExecDirect(dbc, "VALUES 1", NULL));
  VSQL_ASSERT_STATE(dbc, "");
}

UTEST_F(simple, execute) {
  SQLHDBC dbc = utest_fixture->dbc;
  SQLHSTMT stmt;
  const char *row[] = {"1", "it's"};
  const char *nulls[] = {NULL, ""};
  const char *name[] = {"it's"};

  VSQL_ASSERT_SUCCESS(
      VSQLExecute(dbc, "INSERT INTO t VALUES (?, ?)", 2, row, NULL));
  VSQL_ASSERT_SUCCESS(
      VSQLExecute(dbc, "INSERT INTO t VALUES (?, ?)", 2, nulls, NULL));
  VSQL_ASSERT_SUCCESS(
      VSQLExecute(dbc, "SELECT x FROM t WHERE s = ?", 1, name, &stmt));
  VSQL_ASSERT_ROWS(stmt, "X: 1");
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt));
  VSQL_ASSERT_SUCCESS(
      VSQLExecute(dbc, "SELECT x FROM t WHERE s = ''", 0, NULL, &stmt));
  VSQL_ASSERT_ROWS(stmt, "X: NULL");
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt));
}

/* NULL can be the value of a parameter of each type. */
UTEST_F(simple, execute_null_types) {
  SQLHDBC dbc = utest_fixture->dbc;
  const char *null[] = {NULL};

  VSQL_ASSERT_SUCCESS(VSQLExecDirect(dbc,
                                     "CREATE TABLE n (b VARBINARY(5), d DATE, "
                                     "f BOOLEAN, i INTERVAL YEAR)",
                                     NULL));
  VSQL_ASSERT_SUCCESS(
      VSQLExecute(dbc, "INSERT INTO n (b) VALUES (?)", 1, null, NULL));
  VSQL_ASSERT_SUCCESS(
      VSQLExecute(dbc, "INSERT INTO n (d) VALUES (?)", 1, null, NULL));
  VSQL_ASSERT_SUCCESS(
      VSQLExecute(dbc, "INSERT INTO n (f) VALUES (?)", 1, null, NULL));
  VSQL_ASSERT_SUCCESS(
      VSQLExecute(dbc, "INSERT INTO n (i) VALUES (?)", 1, null, NULL));
}

/* The statement does not keep the pointers to the strings. */
UTEST_F(simple, execute_unbinds_parameters) {
  SQLHDBC dbc = utest_fixture->dbc;
  SQLHSTMT stmt;
  const char *row[] = {"1"};

  VSQL_ASSERT_SUCCESS(
      VSQLExecute(dbc, "INSERT INTO t (x) VALUES (?)", 1, row, &stmt));
  VSQL_ASSERT_ERROR(SQLExecute(stmt));
  VSQL_ASSERT_STATE(stmt, "07001");
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt));
  VSQL_ASSERT_EQ(1, count_rows(dbc));
}

UTEST_F(simple, execute_errors) {
  SQLHDBC dbc = utest_fixture->dbc;
  SQLHSTMT stmt = 123;
  const char *bad[] = {"abc"};
  const char *not_utf8[] = {"\xff"};
  const char *two[] = {"1", NULL};

  VSQL_ASSERT_ERROR(
      VSQLExecute(dbc, "INSERT INTO t (x) VALUES (?)", 1, bad, &stmt));
  VSQL_ASSERT_EQ(SQL_NULL_HANDLE, stmt);
  VSQL_ASSERT_STATE(dbc, "22018");
  VSQL_ASSERT_ERROR(
      VSQLExecute(dbc, "INSERT INTO t (x) VALUES (?)", 0, bad, NULL));
  VSQL_ASSERT_STATE(dbc, "07001");
  VSQL_ASSERT_ERROR(
      VSQLExecute(dbc, "INSERT INTO t (x) VALUES (?)", 1, NULL, NULL));
  VSQL_ASSERT_STATE(dbc, "07001");
  VSQL_ASSERT_ERROR(
      VSQLExecute(dbc, "INSERT INTO t (x) VALUES (?)", 2, two, NULL));
  VSQL_ASSERT_STATE(dbc, "07001");
  VSQL_ASSERT_ERROR(VSQLExecute(dbc, "SELECT * FROM missing", 0, NULL, NULL));
  VSQL_ASSERT_STATE(dbc, "42P01");
  VSQL_ASSERT_ERROR(
      VSQLExecute(dbc, "INSERT INTO t (s) VALUES (?)", 1, not_utf8, NULL));
  VSQL_ASSERT_STATE(dbc, "07001");
  VSQL_ASSERT_ERROR(
      VSQLExecute(dbc, "VALUES CAST(? AS VARBINARY(5))", 1, bad, NULL));
  VSQL_ASSERT_STATE(dbc, "07006");
  VSQL_ASSERT_EQ(0, count_rows(dbc));
}

UTEST_F(simple, get_data) {
  SQLHDBC dbc = utest_fixture->dbc;
  SQLINTEGER x = -1, ind = -1;
  char s[4];

  VSQL_ASSERT_SUCCESS(
      VSQLGetData(dbc, "VALUES (1, 2), (3, 4)", SQL_INTEGER, &x, 0, NULL));
  VSQL_ASSERT_EQ(1, x);
  VSQL_ASSERT_SUCCESS_WITH_INFO(
      VSQLGetData(dbc, "VALUES 'hello'", SQL_CHAR, s, sizeof(s), &ind));
  VSQL_ASSERT_STREQ("hel", s);
  VSQL_ASSERT_EQ(5, ind);
  VSQL_ASSERT_STATE(dbc, "01004");

  VSQL_ASSERT_NO_DATA(
      VSQLGetData(dbc, "SELECT x FROM t", SQL_INTEGER, &x, 0, NULL));
  VSQL_ASSERT_SUCCESS(VSQLGetData(dbc, "VALUES CAST(NULL AS INTEGER)",
                                  SQL_INTEGER, &x, 0, &ind));
  VSQL_ASSERT_EQ(SQL_NULL_DATA, ind);
  VSQL_ASSERT_ERROR(VSQLGetData(dbc, "VALUES CAST(NULL AS INTEGER)",
                                SQL_INTEGER, &x, 0, NULL));
  VSQL_ASSERT_STATE(dbc, "22002");
  VSQL_ASSERT_ERROR(VSQLGetData(dbc, "VALUES 'x'", SQL_INTEGER, &x, 0, NULL));
  VSQL_ASSERT_STATE(dbc, "22018");

  /* A statement that is not a query executes, but it has no value. */
  VSQL_ASSERT_ERROR(VSQLGetData(dbc, "INSERT INTO t VALUES (1, 'a')",
                                SQL_INTEGER, &x, 0, NULL));
  VSQL_ASSERT_STATE(dbc, "24000");
  VSQL_ASSERT_EQ(1, count_rows(dbc));
}
