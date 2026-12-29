#include "test.h"

/* Each statement runs in an SQL-transaction, which does not lock or change the
 * file until a statement changes something (#672). Thus, you can query a file
 * that needs a newer version of vsql for changes. */
UTEST_F(env, read_only_database_query) {
  SQLHSTMT stmt;
  FILE *f;

  remove("libvsql_read_only.vsql");
  VSQL_ASSERT_SUCCESS(SQLConnect(utest_fixture->dbc,
                                 (SQLCHAR *)"libvsql_read_only.vsql", SQL_NTS,
                                 NULL, 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_EXEC(stmt, "00000", "INSERT INTO t (x) VALUES (1)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));
  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));

  /* A new connection copies the log into the file, so that the log does not
   * put the header back. Then, the test makes the write version (at offset 10)
   * newer than this version of vsql. */
  VSQL_ASSERT_SUCCESS(SQLConnect(utest_fixture->dbc,
                                 (SQLCHAR *)"libvsql_read_only.vsql", SQL_NTS,
                                 NULL, 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
  f = fopen("libvsql_read_only.vsql", "r+b");
  ASSERT_TRUE(f != NULL);
  fseek(f, 10, SEEK_SET);
  fputc(0xff, f);
  fputc(0xff, f);
  fclose(f);

  VSQL_ASSERT_SUCCESS(SQLConnect(utest_fixture->dbc,
                                 (SQLCHAR *)"libvsql_read_only.vsql", SQL_NTS,
                                 NULL, 0, NULL, 0));
  VSQL_ASSERT_SUCCESS(
      SQLAllocHandle(SQL_HANDLE_STMT, utest_fixture->dbc, &stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "SELECT CAST(x AS VARCHAR(10)) FROM t");
  VSQL_ASSERT_ROWS(stmt, "COL1: 1");
  VSQL_ASSERT_EXEC(stmt, "25006", "INSERT INTO t (x) VALUES (2)");
  VSQL_ASSERT_SUCCESS(
      SQLEndTran(SQL_HANDLE_DBC, utest_fixture->dbc, SQL_COMMIT));

  VSQL_ASSERT_SUCCESS(SQLFreeHandle(SQL_HANDLE_STMT, stmt));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(utest_fixture->dbc));
  remove("libvsql_read_only.vsql");
  remove("libvsql_read_only.vsql.wal");
  remove("libvsql_read_only.vsql.session");
  remove("libvsql_read_only.vsql.isolation");
  remove("libvsql_read_only.vsql.isolation.queue");
}
