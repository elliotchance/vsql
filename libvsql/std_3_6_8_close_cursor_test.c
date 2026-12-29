#include "test.h"

/* 6.8 CloseCursor */

UTEST_F(db, 6_8_close_cursor) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
}

UTEST_F(db, 6_8_close_cursor_no_statement) {
  VSQL_ASSERT_ERROR(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

UTEST_F(db, 6_8_close_cursor_not_a_query) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "CREATE TABLE t (x INT)");
  VSQL_ASSERT_ERROR(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
}

UTEST_F(db, 6_8_close_cursor_already_closed) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_ERROR(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
}

UTEST_F(db, 6_8_close_cursor_then_fetch) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(utest_fixture->stmt));
  VSQL_ASSERT_ERROR(SQLFetch(utest_fixture->stmt));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
}

UTEST_F(db, 6_8_close_cursor_invalid_handle) {
  VSQL_ASSERT_INVALID_HANDLE(SQLCloseCursor(utest_fixture->stmt + 1000));
}
