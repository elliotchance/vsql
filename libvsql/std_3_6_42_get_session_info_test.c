#include "test.h"

/* 6.42 GetSessionInfo */

UTEST_F(db, 6_42_get_session_info) {
  SQLCHAR value[32];
  SQLSMALLINT length;

  /* vsql does not support CURRENT_USER yet, so the SELECT of it is a syntax
   * error, which SQLGetSessionInfo returns on the connection handle. */
  VSQL_ASSERT_ERROR(SQLGetSessionInfo(utest_fixture->dbc, SQL_CURRENT_USER,
                                      value, sizeof(value), &length));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "42601");
}

UTEST_F(db, 6_42_get_session_info_invalid) {
  SQLCHAR value[32];

  VSQL_ASSERT_ERROR(
      SQLGetSessionInfo(utest_fixture->dbc, 123, value, sizeof(value), NULL));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY096");
  VSQL_ASSERT_INVALID_HANDLE(
      SQLGetSessionInfo(-1, SQL_CURRENT_USER, value, sizeof(value), NULL));
}

UTEST_F(env, 6_42_get_session_info_not_connected) {
  SQLCHAR value[32];

  VSQL_ASSERT_ERROR(SQLGetSessionInfo(utest_fixture->dbc, SQL_CURRENT_USER,
                                      value, sizeof(value), NULL));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "08003");
}
