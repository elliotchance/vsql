#include "test.h"

/* 6.39 GetLength */

/* There are no large object locators, so a locator is never valid. */
UTEST_F(db, 6_39_get_length) {
  SQLINTEGER length, indicator;

  VSQL_ASSERT_ERROR(SQLGetLength(utest_fixture->stmt, SQL_CLOB_LOCATOR, 1,
                                 &length, &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "0F001");
  VSQL_ASSERT_ERROR(SQLGetLength(utest_fixture->stmt, SQL_BLOB_LOCATOR, 1,
                                 &length, &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "0F001");
  VSQL_ASSERT_INVALID_HANDLE(
      SQLGetLength(-1, SQL_CLOB_LOCATOR, 1, &length, &indicator));
}

UTEST_F(db, 6_39_get_length_invalid_locator_type) {
  SQLINTEGER length, indicator;

  VSQL_ASSERT_ERROR(
      SQLGetLength(utest_fixture->stmt, SQL_CHAR, 1, &length, &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY024");
}

/* The statement handle must not have a prepared or executed statement. */
UTEST_F(db, 6_39_get_length_prepared) {
  SQLINTEGER length, indicator;

  VSQL_ASSERT_SUCCESS(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"VALUES 1", SQL_NTS));
  VSQL_ASSERT_ERROR(
      SQLGetLength(utest_fixture->stmt, SQL_CHAR, 1, &length, &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(SQLGetLength(utest_fixture->stmt, SQL_CLOB_LOCATOR, 1,
                                 &length, &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

UTEST_F(db, 6_39_get_length_implicit_set_connection) {
  SQLHDBC dbc2;
  SQLHSTMT stmt2;
  SQLINTEGER length, indicator;

  stmt2 = inactive_stmt(utest_fixture->env, utest_fixture->stmt, &dbc2);
  ASSERT_NE(stmt2, SQL_NULL_HANDLE);
  VSQL_ASSERT_ERROR(SQLGetLength(stmt2, SQL_CHAR, 1, &length, &indicator));
  EXPECT_STRNE(sqlstate(SQL_HANDLE_STMT, stmt2), "0A001");
  free_inactive_stmt(utest_fixture->dbc, dbc2, stmt2);
}
