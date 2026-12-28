#include "test.h"

/* VSQLTestValue, VSQLTestRow, VSQLTestRows and VSQLTestError, which give the
 * text that the VSQL_TEST_ macros compare. */

struct testing {
  SQLHDBC dbc;
};

UTEST_F_SETUP(testing) {
  ASSERT_EQ(VSQLConnect(&utest_fixture->dbc, ":memory:"), SQL_SUCCESS);
  ASSERT_EQ(VSQLExecDirect(utest_fixture->dbc,
                           "CREATE TABLE t (x INTEGER, y CHAR(3))", NULL),
            SQL_SUCCESS);
  ASSERT_EQ(VSQLExecDirect(utest_fixture->dbc,
                           "INSERT INTO t VALUES (1, 'a'), (2, NULL)", NULL),
            SQL_SUCCESS);
}

UTEST_F_TEARDOWN(testing) {
  EXPECT_EQ(VSQLDisconnect(utest_fixture->dbc), SQL_SUCCESS);
}

UTEST_F(testing, value) {
  SQLHDBC dbc = utest_fixture->dbc;

  VSQL_TEST_VALUE(dbc, "SELECT x FROM t WHERE x = 1", "1");
  VSQL_TEST_VALUE(dbc, "SELECT y FROM t WHERE x = 2", "NULL");
  EXPECT_STREQ(VSQLTestValue(dbc, "SELECT x FROM t"),
               "expected 1 row and 1 column, but there are 2 rows and 1 "
               "columns");
  EXPECT_STREQ(VSQLTestValue(dbc, "CREATE TABLE u (x INTEGER)"),
               "expected 1 row and 1 column, but there are 0 rows and 0 "
               "columns");
}

UTEST_F(testing, row) {
  SQLHDBC dbc = utest_fixture->dbc;

  VSQL_TEST_ROW(dbc, "SELECT x, y FROM t WHERE x = 2", "X: 2 Y: NULL");
  EXPECT_STREQ(VSQLTestRow(dbc, "SELECT x FROM t"),
               "expected 1 row, but there are 2 rows");
}

/* A statement that is not a query has no rows, also when it is SQL_NO_DATA. */
UTEST_F(testing, rows) {
  SQLHDBC dbc = utest_fixture->dbc;

  VSQL_TEST_ROWS(dbc, "SELECT y, x FROM t",
                 "Y: a   X: 1\n"
                 "Y: NULL X: 2");
  VSQL_TEST_ROWS(dbc, "SELECT x FROM t WHERE x = 5", "");
  VSQL_TEST_ROWS(dbc, "DELETE FROM t WHERE x = 5", "");
  VSQL_TEST_ROWS(dbc, "DELETE FROM t", "");
  VSQL_TEST_VALUE(dbc, "SELECT COUNT(*) FROM t", "0");
}

UTEST_F(testing, error) {
  SQLHDBC dbc = utest_fixture->dbc;
  const char *text = "error 42P01: no such table: \":memory:\".PUBLIC.MISSING";

  VSQL_TEST_ERROR(dbc, "SELECT * FROM missing", "42P01");
  EXPECT_STATE(SQL_HANDLE_DBC, dbc, "42P01");
  VSQL_TEST_ERROR(dbc, "SELECT * FROM t", "00000");
  VSQL_TEST_VALUE(dbc, "SELECT * FROM missing", text);
  VSQL_TEST_ROW(dbc, "SELECT * FROM missing", text);
  VSQL_TEST_ROWS(dbc, "SELECT * FROM missing", text);
  EXPECT_STREQ(VSQLTestError(dbc, NULL), "HY009");
}

/* A connection that is not established, and a handle that is not valid. */
UTEST_F(env, testing_not_connected) {
  VSQL_TEST_ERROR(utest_fixture->dbc, "VALUES 1", "08003");
  VSQL_TEST_VALUE(utest_fixture->dbc, "VALUES 1",
                  "error 08003: connection does not exist");
  VSQL_TEST_ERROR(SQL_NULL_HANDLE, "VALUES 1", "invalid connection handle");
  VSQL_TEST_VALUE(SQL_NULL_HANDLE, "VALUES 1", "invalid connection handle");
}
