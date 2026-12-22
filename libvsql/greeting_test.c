#include "test.h"

/* The extension is compiled into the test program (see greeting.c), so vsql
 * registers its objects on each connection when the program starts. The test
 * does not call anything. */

UTEST_F(db, greeting_function) {
  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES hello()"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "hello");
}

UTEST_F(db, greeting_virtual_table) {
  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT price FROM produce"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "42");
}

UTEST_F(db, greeting_show_extensions) {
  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "SELECT version || ' ' || description FROM "
                    "vsql.extensions WHERE name = 'greeting'"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "1.0.0 Adds hello() and the table produce");
}
