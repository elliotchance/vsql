#include "test.h"

/* 6.10 ColumnPrivileges */

/* There are no privileges, so valid arguments are an optional feature not
 * implemented. */
UTEST_F(db, 6_10_column_privileges) {
  VSQL_ASSERT_ERROR(SQLColumnPrivileges(utest_fixture->stmt, NULL, 0, NULL, 0,
                                        (SQLCHAR *)"T", SQL_NTS, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HYC00");
  VSQL_ASSERT_INVALID_HANDLE(
      SQLColumnPrivileges(-1, NULL, 0, NULL, 0, NULL, 0, NULL, 0));
}

UTEST_F(db, 6_10_column_privileges_invalid) {
  VSQL_ASSERT_ERROR(SQLColumnPrivileges(utest_fixture->stmt, NULL, 0, NULL, 0,
                                        NULL, 0, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
  VSQL_ASSERT_ERROR(SQLColumnPrivileges(utest_fixture->stmt, NULL, 0, NULL, 0,
                                        (SQLCHAR *)"T", SQL_NTS, (SQLCHAR *)"C",
                                        -5));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY090");
  VSQL_ASSERT_EXEC(utest_fixture->stmt, "00000", "VALUES 1");
  VSQL_ASSERT_ERROR(SQLColumnPrivileges(utest_fixture->stmt, NULL, 0, NULL, 0,
                                        (SQLCHAR *)"T", SQL_NTS, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "24000");
}

/* With the METADATA ID attribute, the catalog, schema and column names cannot
 * be null pointers, which is checked before any length is read. */
UTEST_F(db, 6_10_column_privileges_metadata_id) {
  VSQL_ASSERT_SUCCESS(SQLSetStmtAttr(utest_fixture->stmt, SQL_ATTR_METADATA_ID,
                                     INTEGER_VALUE(SQL_TRUE), 0));
  VSQL_ASSERT_ERROR(SQLColumnPrivileges(utest_fixture->stmt, (SQLCHAR *)"", -5,
                                        (SQLCHAR *)"public", SQL_NTS,
                                        (SQLCHAR *)"T", SQL_NTS, NULL, 0));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HY009");
  VSQL_ASSERT_ERROR(SQLColumnPrivileges(
      utest_fixture->stmt, (SQLCHAR *)"", SQL_NTS, (SQLCHAR *)"public", SQL_NTS,
      (SQLCHAR *)"T", SQL_NTS, (SQLCHAR *)"C", SQL_NTS));
  VSQL_ASSERT_STATE(utest_fixture->stmt, "HYC00");
}

UTEST_F(db, 6_10_column_privileges_implicit_set_connection) {
  SQLHDBC dbc2;
  SQLHSTMT stmt2;

  stmt2 = inactive_stmt(utest_fixture->env, utest_fixture->stmt, &dbc2);
  ASSERT_NE(stmt2, SQL_NULL_HANDLE);
  VSQL_ASSERT_ERROR(
      SQLColumnPrivileges(stmt2, NULL, 0, NULL, 0, NULL, 0, NULL, 0));
  EXPECT_STRNE(sqlstate(SQL_HANDLE_STMT, stmt2), "0A001");
  free_inactive_stmt(utest_fixture->dbc, dbc2, stmt2);
}
