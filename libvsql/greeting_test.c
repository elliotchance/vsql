#include "test.h"

/* The extension is compiled into the test program (see greeting.c), but it is
 * not enabled when a connection starts. SET EXTENSIONS enables it. */

#define ENABLE_GREETING "SET EXTENSIONS ENABLE 'greeting'"

UTEST_F(db, greeting_not_enabled) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42883", "VALUES hello()");
}

UTEST_F(db, greeting_function) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", ENABLE_GREETING);
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES hello()");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "COL1: hello");
}

UTEST_F(db, greeting_virtual_table) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", ENABLE_GREETING);
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "SELECT price FROM produce");
  VSQL_ASSERT_ROWS(utest_fixture->stmt, "PRICE: 42");
}

UTEST_F(db, greeting_show_extensions) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000",
                   "SELECT version || ' ' || description || ' ' || is_enabled "
                   "FROM vsql.extensions WHERE name = 'greeting'");
  VSQL_ASSERT_ROWS(utest_fixture->stmt,
                   "COL1: 1.0.0 Adds hello() and the table produce NO");
}
