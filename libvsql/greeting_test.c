#include "test.h"

/* The extension is compiled into the test program (see greeting.c), but it is
 * not enabled when a connection starts. SET EXTENSIONS enables it. */

UTEST(greeting, not_enabled) {
  SQLHDBC dbc;
  ASSERT_EQ(VSQLConnect(&dbc, ":memory:"), SQL_SUCCESS);

  VSQL_TEST_ERROR(dbc, "VALUES hello()", "42883");
  VSQL_TEST_ROW(
      dbc,
      "SELECT version, description, is_enabled FROM vsql.extensions "
      "WHERE name = 'greeting'",
      "VERSION: 1.0.0 DESCRIPTION: Adds hello() and the table produce "
      "IS_ENABLED: NO");

  EXPECT_EQ(VSQLDisconnect(dbc), SQL_SUCCESS);
}

UTEST(greeting, enabled) {
  SQLHDBC dbc;
  ASSERT_EQ(VSQLConnect(&dbc, ":memory:"), SQL_SUCCESS);
  ASSERT_EQ(VSQLExecDirect(dbc, "SET EXTENSIONS ENABLE 'greeting'", NULL),
            SQL_SUCCESS);

  VSQL_TEST_VALUE(dbc, "VALUES hello()", "hello");
  VSQL_TEST_ROWS(dbc, "SELECT price FROM produce", "PRICE: 42");

  EXPECT_EQ(VSQLDisconnect(dbc), SQL_SUCCESS);
}
