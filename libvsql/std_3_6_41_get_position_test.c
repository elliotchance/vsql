#include "test.h"

/* 6.41 GetPosition */

/* There are no large object locators, so a locator is never valid. */
UTEST_F(db, 6_41_get_position) {
  SQLINTEGER located_at, indicator;

  VSQL_ASSERT_ERROR(SQLGetPosition(utest_fixture->stmt, SQL_CLOB_LOCATOR, 1, 0,
                                   (SQLCHAR *)"a", 1, 1, &located_at,
                                   &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "0F001");
  VSQL_ASSERT_ERROR(SQLGetPosition(utest_fixture->stmt, SQL_BLOB_LOCATOR, 1, 2,
                                   NULL, 0, 1, &located_at, &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "0F001");
  VSQL_ASSERT_INVALID_HANDLE(SQLGetPosition(-1, SQL_CLOB_LOCATOR, 1, 0,
                                            (SQLCHAR *)"a", 1, 1, &located_at,
                                            &indicator));
}

/* For GetPosition, it is an invalid attribute identifier (for GetLength and
 * GetSubString, it is an invalid attribute value). */
UTEST_F(db, 6_41_get_position_invalid_locator_type) {
  SQLINTEGER located_at, indicator;

  VSQL_ASSERT_ERROR(SQLGetPosition(utest_fixture->stmt, SQL_CHAR, 1, 0,
                                   (SQLCHAR *)"a", 1, 1, &located_at,
                                   &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY092");
}

/* The statement handle must not have a prepared or executed statement. */
UTEST_F(db, 6_41_get_position_prepared) {
  SQLINTEGER located_at, indicator;

  VSQL_ASSERT_SUCCESS(
      SQLPrepare(utest_fixture->stmt, (SQLCHAR *)"VALUES 1", SQL_NTS));
  VSQL_ASSERT_ERROR(SQLGetPosition(utest_fixture->stmt, SQL_CHAR, 1, 0,
                                   (SQLCHAR *)"a", 1, 1, &located_at,
                                   &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(SQLGetPosition(utest_fixture->stmt, SQL_CLOB_LOCATOR, 1, 0,
                                   (SQLCHAR *)"a", 1, 1, &located_at,
                                   &indicator));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY010");
}

UTEST_F(db, 6_41_get_position_implicit_set_connection) {
  SQLHDBC dbc2;
  SQLHSTMT stmt2;
  SQLINTEGER located_at, indicator;

  stmt2 = inactive_stmt(utest_fixture->env, utest_fixture->stmt, &dbc2);
  ASSERT_NE(stmt2, SQL_NULL_HANDLE);
  VSQL_ASSERT_ERROR(SQLGetPosition(stmt2, SQL_CHAR, 1, 0, (SQLCHAR *)"a", 1, 1,
                                   &located_at, &indicator));
  EXPECT_STRNE(sqlstate(SQL_HANDLE_STMT, stmt2), "0A001");
  free_inactive_stmt(utest_fixture->dbc, dbc2, stmt2);
}
