#include "test.h"

/* 6.58 SetEnvAttr */

UTEST(libvsql, 6_58_set_env_attr) {
  SQLHENV env;
  SQLINTEGER value;

  VSQL_ASSERT_SUCCESS(SQLAllocEnv(&env));
  VSQL_ASSERT_SUCCESS(
      SQLSetEnvAttr(env, SQL_ATTR_OUTPUT_NTS, INTEGER_VALUE(SQL_FALSE), 0));
  VSQL_ASSERT_SUCCESS(SQLGetEnvAttr(env, SQL_ATTR_OUTPUT_NTS, &value, 0, NULL));
  EXPECT_EQ(value, SQL_FALSE);
  VSQL_ASSERT_SUCCESS(
      SQLSetEnvAttr(env, SQL_ATTR_OUTPUT_NTS, INTEGER_VALUE(SQL_TRUE), 0));
  VSQL_ASSERT_SUCCESS(SQLGetEnvAttr(env, SQL_ATTR_OUTPUT_NTS, &value, 0, NULL));
  EXPECT_EQ(value, SQL_TRUE);
  VSQL_ASSERT_SUCCESS(SQLFreeEnv(env));
}

/* You can set the attributes only before you allocate a connection. */
UTEST_F(env, 6_58_set_env_attr_with_connection) {
  VSQL_ASSERT_ERROR(SQLSetEnvAttr(utest_fixture->env, SQL_ATTR_OUTPUT_NTS,
                                  INTEGER_VALUE(SQL_FALSE), 0));
  VSQL_ASSERT_STATE(utest_fixture->env, "HY011");
}

UTEST(libvsql, 6_58_set_env_attr_invalid) {
  SQLHENV env;

  VSQL_ASSERT_SUCCESS(SQLAllocEnv(&env));
  VSQL_ASSERT_ERROR(SQLSetEnvAttr(env, 123, INTEGER_VALUE(SQL_FALSE), 0));
  VSQL_ASSERT_STATE(env, "HY092");
  VSQL_ASSERT_ERROR(
      SQLSetEnvAttr(env, SQL_ATTR_OUTPUT_NTS, INTEGER_VALUE(2), 0));
  VSQL_ASSERT_STATE(env, "HY024");
  VSQL_ASSERT_INVALID_HANDLE(SQLSetEnvAttr(env + 1000, SQL_ATTR_OUTPUT_NTS,
                                           INTEGER_VALUE(SQL_FALSE), 0));
  VSQL_ASSERT_SUCCESS(SQLFreeEnv(env));
}

/* Without null termination, strings are returned without a null terminator,
 * and a value that fills the buffer is not truncated. */
UTEST(libvsql, 6_58_set_env_attr_no_null_termination) {
  SQLHENV env;
  SQLHDBC dbc;
  SQLHSTMT stmt;
  SQLCHAR buf[6];
  SQLINTEGER ind;

  VSQL_ASSERT_SUCCESS(SQLAllocEnv(&env));
  VSQL_ASSERT_SUCCESS(
      SQLSetEnvAttr(env, SQL_ATTR_OUTPUT_NTS, INTEGER_VALUE(SQL_FALSE), 0));
  VSQL_ASSERT_SUCCESS(SQLAllocConnect(env, &dbc));
  VSQL_ASSERT_SUCCESS(connect_memory(dbc));
  VSQL_ASSERT_SUCCESS(SQLAllocStmt(dbc, &stmt));

  VSQL_ASSERT_EXEC(stmt, "00000", "VALUES 'abc'");
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));
  memset(buf, 'x', sizeof(buf));
  VSQL_ASSERT_SUCCESS(SQLGetData(stmt, 1, SQL_CHAR, buf, 3, &ind));
  EXPECT_EQ(memcmp(buf, "abcxxx", 6), 0);
  EXPECT_EQ(ind, 3);

  /* When SQLGetData retrieves it in pieces, it uses the whole buffer each
 * time. */
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));
  VSQL_ASSERT_EXEC(stmt, "00000", "VALUES 'hello world'");
  VSQL_ASSERT_SUCCESS(SQLFetch(stmt));
  memset(buf, 'x', sizeof(buf));
  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLGetData(stmt, 1, SQL_CHAR, buf, 5, &ind));
  EXPECT_EQ(memcmp(buf, "hellox", 6), 0);
  EXPECT_EQ(ind, 11);
  VSQL_ASSERT_SUCCESS_WITH_INFO(SQLGetData(stmt, 1, SQL_CHAR, buf, 5, &ind));
  EXPECT_EQ(memcmp(buf, " worlx", 6), 0);
  VSQL_ASSERT_SUCCESS(SQLGetData(stmt, 1, SQL_CHAR, buf, 5, &ind));
  EXPECT_EQ(memcmp(buf, "dworlx", 6), 0);
  EXPECT_EQ(ind, 1);

  /* The SQLSTATE is 5 octets. */
  VSQL_ASSERT_SUCCESS(SQLCloseCursor(stmt));
  VSQL_ASSERT_EXEC(stmt, "42P01", "SELECT * FROM bar");
  memset(buf, 'x', sizeof(buf));
  VSQL_ASSERT_SUCCESS(
      SQLGetDiagRec(SQL_HANDLE_STMT, stmt, 1, buf, NULL, NULL, 0, NULL));
  EXPECT_EQ(memcmp(buf, "42P01x", 6), 0);

  /* A zero BufferLength is the same as a null pointer. */
  memset(buf, 'x', sizeof(buf));
  VSQL_ASSERT_SUCCESS(
      SQLGetDiagRec(SQL_HANDLE_STMT, stmt, 1, NULL, NULL, buf, 0, NULL));
  EXPECT_EQ(buf[0], 'x');

  /* A zero BufferLength is not an error (it is implementation-defined): nothing
   * is copied, and the length is returned with a warning. A null pointer is
   * still an error. */
  {
    SQLSMALLINT len = 0;

    VSQL_ASSERT_SUCCESS(SQLSetCursorName(stmt, (SQLCHAR *)"c1", SQL_NTS));
    memset(buf, 'x', sizeof(buf));
    VSQL_ASSERT_SUCCESS_WITH_INFO(SQLGetCursorName(stmt, buf, 0, &len));
    VSQL_ASSERT_STATE(stmt, "01004");
    EXPECT_EQ(buf[0], 'x');
    EXPECT_EQ(len, 2);
    VSQL_ASSERT_ERROR(SQLGetCursorName(stmt, NULL, 0, &len));
    VSQL_ASSERT_STATE(stmt, "HY009");
  }

  free_handles(env, dbc, stmt);
}

UTEST(libvsql, 6_58_set_env_attr_null_value) {
  SQLHENV env2;

  VSQL_ASSERT_SUCCESS(SQLAllocEnv(&env2));
  VSQL_ASSERT_ERROR(SQLSetEnvAttr(env2, SQL_ATTR_OUTPUT_NTS, NULL, 0));
  VSQL_ASSERT_STATE(env2, "HY009");
  VSQL_ASSERT_SUCCESS(SQLFreeEnv(env2));
}
