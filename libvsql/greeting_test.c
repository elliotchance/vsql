#include "test.h"

/* The extension is compiled into the test program (see greeting.c), but it is
 * not enabled when a connection starts. SET EXTENSIONS enables it. */

#define ENABLE_GREETING "SET EXTENSIONS ENABLE 'greeting'"

UTEST_F(db, greeting_not_enabled) {
  EXPECT_EQ(run_sql(utest_fixture->stmt, "VALUES hello()"), SQL_ERROR);
  EXPECT_STATE(SQL_HANDLE_STMT, utest_fixture->stmt, "42883");
}

UTEST_F(db, greeting_function) {
  ASSERT_EQ(run_sql(utest_fixture->stmt, ENABLE_GREETING), SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "VALUES hello()"), SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "hello");
}

UTEST_F(db, greeting_virtual_table) {
  ASSERT_EQ(run_sql(utest_fixture->stmt, ENABLE_GREETING), SQL_SUCCESS);
  ASSERT_EQ(run_sql(utest_fixture->stmt, "SELECT price FROM produce"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1), "42");
}

UTEST_F(db, greeting_show_extensions) {
  ASSERT_EQ(run_sql(utest_fixture->stmt,
                    "SELECT version || ' ' || description || ' ' || is_enabled "
                    "FROM vsql.extensions WHERE name = 'greeting'"),
            SQL_SUCCESS);
  EXPECT_STREQ(fetch_strings(utest_fixture->stmt, 1),
               "1.0.0 Adds hello() and the table produce NO");
}
