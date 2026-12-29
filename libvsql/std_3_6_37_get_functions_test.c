#include "test.h"

/* 6.37 GetFunctions */

UTEST_F(db, 6_37_get_functions) {
  SQLSMALLINT supported = -1;

  VSQL_ASSERT_SUCCESS(
      SQLGetFunctions(utest_fixture->dbc, SQL_API_SQLFETCHSCROLL, &supported));
  EXPECT_EQ(supported, 1);
  VSQL_ASSERT_SUCCESS(
      SQLGetFunctions(utest_fixture->dbc, SQL_API_SQLGETFUNCTIONS, &supported));
  EXPECT_EQ(supported, 1);
  VSQL_ASSERT_SUCCESS(
      SQLGetFunctions(utest_fixture->dbc, SQL_API_SQLGETSUBSTRING, &supported));
  EXPECT_EQ(supported, 0);
}

UTEST_F(db, 6_37_get_functions_invalid) {
  SQLSMALLINT supported;

  VSQL_ASSERT_ERROR(SQLGetFunctions(utest_fixture->dbc, 9999, &supported));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY095");
}

UTEST_F(env, 6_37_get_functions_not_connected) {
  SQLSMALLINT supported;

  VSQL_ASSERT_ERROR(
      SQLGetFunctions(utest_fixture->dbc, SQL_API_SQLFETCH, &supported));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "08003");
}

/* Supported cannot be a null pointer. */
UTEST_F(db, 6_37_get_functions_null_supported) {
  VSQL_ASSERT_ERROR(
      SQLGetFunctions(utest_fixture->dbc, SQL_API_SQLALLOCHANDLE, NULL));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY009");
}
