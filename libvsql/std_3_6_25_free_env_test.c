#include "test.h"

/* 6.25 FreeEnv */

UTEST(libvsql, 6_25_free_env) {
  SQLHENV env;

  VSQL_ASSERT_SUCCESS(SQLAllocEnv(&env));
  VSQL_ASSERT_SUCCESS(SQLFreeEnv(env));
  VSQL_ASSERT_INVALID_HANDLE(SQLFreeEnv(env));
}

UTEST_F(env, 6_25_free_env_with_connections) {
  VSQL_ASSERT_ERROR(SQLFreeEnv(utest_fixture->env));
  VSQL_ASSERT_STATE(utest_fixture->env, "HY010");
}
