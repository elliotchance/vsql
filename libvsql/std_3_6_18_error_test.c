#include "test.h"

/* 6.18 Error */

UTEST_F(db, 6_18_error_statement) {
  SQLCHAR state[6], msg[100];
  SQLINTEGER native = 123;
  SQLSMALLINT len;

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  VSQL_ASSERT_SUCCESS(SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE,
                               utest_fixture->stmt, state, &native, msg,
                               sizeof(msg), &len));
  EXPECT_STREQ((char *)state, "42P01");
  EXPECT_EQ(native, 0);
  EXPECT_EQ(len, (SQLSMALLINT)strlen((char *)msg));
}

/* Each record is only returned once. */
UTEST_F(db, 6_18_error_no_more_records) {
  SQLCHAR state[6];

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  VSQL_ASSERT_SUCCESS(SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE,
                               utest_fixture->stmt, state, NULL, NULL, 0,
                               NULL));
  VSQL_ASSERT_NO_DATA(SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE,
                               utest_fixture->stmt, state, NULL, NULL, 0,
                               NULL));
  EXPECT_STREQ((char *)state, "00000");
}

/* Error does not change the diagnostics area, so GetDiagRec can still read the
 * records. */
UTEST_F(db, 6_18_error_then_get_diag_rec) {
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  VSQL_ASSERT_SUCCESS(SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE,
                               utest_fixture->stmt, NULL, NULL, NULL, 0, NULL));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "42P01");
}

/* SQLError can read the records of the next routine again. */
UTEST_F(db, 6_18_error_next_routine) {
  SQLCHAR state[6];

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  VSQL_ASSERT_SUCCESS(SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE,
                               utest_fixture->stmt, state, NULL, NULL, 0,
                               NULL));
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "HY090", "");
  VSQL_ASSERT_SUCCESS(SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE,
                               utest_fixture->stmt, state, NULL, NULL, 0,
                               NULL));
  EXPECT_STREQ((char *)state, "HY090");
}

UTEST_F(db, 6_18_error_no_records) {
  SQLCHAR state[6];

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_NO_DATA(SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE,
                               utest_fixture->stmt, state, NULL, NULL, 0,
                               NULL));
  EXPECT_STREQ((char *)state, "00000");
}

/* The connection is used when there is no statement. */
UTEST_F(db, 6_18_error_connection) {
  SQLCHAR state[6];

  VSQL_ASSERT_ERROR(connect_memory(utest_fixture->dbc));
  VSQL_ASSERT_SUCCESS(SQLError(utest_fixture->env, utest_fixture->dbc,
                               SQL_NULL_HANDLE, state, NULL, NULL, 0, NULL));
  EXPECT_STREQ((char *)state, "08002");
}

/* The environment is used when there is no connection. */
UTEST_F(db, 6_18_error_environment) {
  SQLCHAR state[6];

  VSQL_ASSERT_ERROR(SQLFreeEnv(utest_fixture->env));
  VSQL_ASSERT_SUCCESS(SQLError(utest_fixture->env, SQL_NULL_HANDLE,
                               SQL_NULL_HANDLE, state, NULL, NULL, 0, NULL));
  EXPECT_STREQ((char *)state, "HY010");
}

UTEST_F(db, 6_18_error_invalid_handle) {
  VSQL_ASSERT_INVALID_HANDLE(SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE,
                                      utest_fixture->dbc, NULL, NULL, NULL, 0,
                                      NULL));
  VSQL_ASSERT_INVALID_HANDLE(SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE,
                                      SQL_NULL_HANDLE, NULL, NULL, NULL, 0,
                                      NULL));
}

/* SQLError does not mark a record as read if it cannot read it. */
UTEST_F(db, 6_18_error_zero_buffer_length) {
  SQLCHAR state[6], msg[100];

  VSQL_ASSERT_EXEC(utest_fixture->stmt, "42P01", "SELECT * FROM bar");
  VSQL_ASSERT_ERROR(SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE,
                             utest_fixture->stmt, state, NULL, msg, 0, NULL));
  VSQL_ASSERT_SUCCESS(SQLError(SQL_NULL_HANDLE, SQL_NULL_HANDLE,
                               utest_fixture->stmt, state, NULL, msg,
                               sizeof(msg), NULL));
  EXPECT_STREQ((char *)state, "42P01");
}
