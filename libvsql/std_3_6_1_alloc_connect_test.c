#include "test.h"

/* 6.1 AllocConnect */

UTEST_F(env, 6_1_alloc_connect) {
  SQLHDBC dbc;

  VSQL_ASSERT_SUCCESS(SQLAllocConnect(utest_fixture->env, &dbc));
  EXPECT_NE(dbc, utest_fixture->dbc);
  VSQL_ASSERT_SUCCESS(connect_memory(dbc));
  VSQL_ASSERT_SUCCESS(SQLDisconnect(dbc));
  VSQL_ASSERT_SUCCESS(SQLFreeConnect(dbc));
}

UTEST_F(env, 6_1_alloc_connect_invalid_handle) {
  SQLHDBC dbc = 123;

  VSQL_ASSERT_INVALID_HANDLE(SQLAllocConnect(utest_fixture->dbc, &dbc));
  EXPECT_EQ(dbc, 0);
}
