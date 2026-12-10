#include <stdlib.h>

#include "test.h"

/* VSQLLoadExtension loads an extension from a shared library, which the
 * Makefile builds from extension.c (see libvsql-c-test). EXTENSION_LIBRARY is
 * the path of the library, which the Makefile sets for the test. */

UTEST_F(db, load_extension) {
  const char *path = getenv("EXTENSION_LIBRARY");

  if (path == NULL) {
    path = "bin/greeting.dll";
  }

  ASSERT_EQ(VSQLLoadExtension(utest_fixture->dbc, (SQLCHAR *)path, SQL_NTS),
            SQL_SUCCESS);

  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES hello()"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "hello");

  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT price FROM produce"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "42");
}

UTEST_F(db, load_extension_errors) {
  EXPECT_EQ(VSQLLoadExtension(utest_fixture->dbc, (SQLCHAR *)"nope", SQL_NTS),
            SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_DBC, utest_fixture->dbc, "01000");
}
