#include "test.h"

/* 6.2 AllocEnv */

UTEST(libvsql, 6_2_alloc_env) {
  SQLHENV env;

  VSQL_ASSERT_SUCCESS(SQLAllocEnv(&env));
  EXPECT_NE(env, SQL_NULL_HANDLE);
  VSQL_ASSERT_SUCCESS(SQLFreeEnv(env));
}

UTEST(libvsql, 6_2_alloc_env_null_output_handle) {
  VSQL_ASSERT_ERROR(SQLAllocEnv(NULL));
}
