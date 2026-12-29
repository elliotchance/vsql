#include "test.h"

/* 6.24 FreeConnect */

UTEST(libvsql, 6_24_free_connect) {
  SQLHENV env;
  SQLHDBC dbc;

  VSQL_ASSERT_SUCCESS(SQLAllocEnv(&env));
  VSQL_ASSERT_SUCCESS(SQLAllocConnect(env, &dbc));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc));
  VSQL_ASSERT_INVALID_HANDLE(SQLFreeConnect(dbc));
  VSQL_ASSERT_SUCCESS(SQLFreeEnv(env));
}

UTEST_F(db, 6_24_free_connect_connected) {
  VSQL_ASSERT_ERROR(SQLFreeConnect(utest_fixture->dbc));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY010");
}
