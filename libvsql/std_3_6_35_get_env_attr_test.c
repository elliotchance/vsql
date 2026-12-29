#include "test.h"

/* 6.35 GetEnvAttr */

UTEST_F(env, 6_35_get_env_attr) {
  SQLINTEGER value = 123;

  VSQL_ASSERT_SUCCESS(
      SQLGetEnvAttr(utest_fixture->env, SQL_ATTR_OUTPUT_NTS, &value, 0, NULL));
  EXPECT_EQ(value, SQL_TRUE);
}

UTEST_F(env, 6_35_get_env_attr_unknown) {
  SQLINTEGER value;

  VSQL_ASSERT_ERROR(SQLGetEnvAttr(utest_fixture->env, 123, &value, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->env, "HY092");
}

UTEST_F(env, 6_35_get_env_attr_null_value) {
  VSQL_ASSERT_ERROR(
      SQLGetEnvAttr(utest_fixture->env, SQL_ATTR_OUTPUT_NTS, NULL, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->env, "HY009");
}

UTEST_F(env, 6_35_get_env_attr_invalid_handle) {
  SQLINTEGER value;

  VSQL_ASSERT_INVALID_HANDLE(
      SQLGetEnvAttr(utest_fixture->dbc, SQL_ATTR_OUTPUT_NTS, &value, 0, NULL));
}
