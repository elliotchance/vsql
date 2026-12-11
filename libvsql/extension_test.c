#include "test.h"

/* The extension is compiled into the test program (see extension.c), like a
 * program that ships an extension. */

SQLRETURN greeting_register(SQLHDBC ConnectionHandle);

UTEST_F(db, extension_function) {
  ASSERT_EQ(greeting_register(utest_fixture->dbc), SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES hello()"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "hello");
}

UTEST_F(db, extension_virtual_table) {
  ASSERT_EQ(greeting_register(utest_fixture->dbc), SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT price FROM produce"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "42");
}
