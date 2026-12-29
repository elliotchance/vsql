#include "test.h"

/* 6.54 SetConnectAttr */

UTEST_F(env, 6_54_set_connect_attr_savepoint_name) {
  SQLCHAR name[10];
  SQLINTEGER len;

  VSQL_ASSERT_SUCCESS(SQLSetConnectAttr(utest_fixture->dbc,
                                        SQL_ATTR_SAVEPOINT_NAME,
                                        (SQLPOINTER) "sp1", SQL_NTS));
  VSQL_ASSERT_SUCCESS(SQLGetConnectAttr(
      utest_fixture->dbc, SQL_ATTR_SAVEPOINT_NAME, name, sizeof(name), &len));
  EXPECT_STREQ((char *)name, "sp1");
  EXPECT_EQ(len, 3);

  VSQL_ASSERT_SUCCESS(SQLSetConnectAttr(
      utest_fixture->dbc, SQL_ATTR_SAVEPOINT_NAME, (SQLPOINTER) "abcdef", 2));
  VSQL_ASSERT_SUCCESS(SQLGetConnectAttr(
      utest_fixture->dbc, SQL_ATTR_SAVEPOINT_NAME, name, sizeof(name), &len));
  EXPECT_STREQ((char *)name, "ab");
}

/* A name that does not fit is truncated with a warning. */
UTEST_F(env, 6_54_set_connect_attr_savepoint_name_truncated) {
  SQLCHAR name[3];
  SQLINTEGER len;

  VSQL_ASSERT_SUCCESS(SQLSetConnectAttr(utest_fixture->dbc,
                                        SQL_ATTR_SAVEPOINT_NAME,
                                        (SQLPOINTER) "sp1", SQL_NTS));
  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLGetConnectAttr(
      utest_fixture->dbc, SQL_ATTR_SAVEPOINT_NAME, name, sizeof(name), &len));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "01004");
  EXPECT_STREQ((char *)name, "sp");
  EXPECT_EQ(len, 3);
}

UTEST_F(env, 6_54_set_connect_attr_negative_length) {
  VSQL_ASSERT_ERROR(SQLSetConnectAttr(
      utest_fixture->dbc, SQL_ATTR_SAVEPOINT_NAME, (SQLPOINTER) "sp1", -5));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY090");
}

/* You cannot set POPULATE IPD. */
UTEST_F(db, 6_54_set_connect_attr_auto_ipd) {
  VSQL_ASSERT_ERROR(SQLSetConnectAttr(utest_fixture->dbc, SQL_ATTR_AUTO_IPD,
                                      (SQLPOINTER)SQL_TRUE, 0));
  VSQL_ASSERT_STATE(utest_fixture->dbc, "HY092");
}

UTEST_F(env, 6_54_set_connect_attr_invalid_handle) {
  VSQL_ASSERT_INVALID_HANDLE(SQLSetConnectAttr(utest_fixture->env,
                                               SQL_ATTR_SAVEPOINT_NAME,
                                               (SQLPOINTER) "sp1", SQL_NTS));
}
